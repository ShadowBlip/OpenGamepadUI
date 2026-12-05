use std::os::fd::{AsRawFd, OwnedFd};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{channel, Receiver, Sender, TryRecvError};
use std::sync::Arc;
use std::time::{Duration, Instant};

use godot::classes::Resource;
use godot::prelude::*;
use nix::errno::Errno;
use nix::fcntl::{open, OFlag};
use nix::sys::stat::Mode;
use nix::unistd::read;

/// The evdev event type for key events.
const EV_KEY: u16 = 0x01;
/// The evdev code for the PrintScreen key (KEY_SYSRQ). All keyboards report
/// PrintScreen with this code.
const KEY_SYSRQ: u16 = 99;
/// The directory containing all evdev device nodes.
const EVDEV_DIR: &str = "/dev/input";
/// How often to rescan the evdev directory for newly connected devices, in
/// milliseconds.
const RESCAN_INTERVAL_MS: i32 = 5_000;

/// A raw Linux input event, matching the kernel's `struct input_event`.
#[repr(C)]
#[derive(Clone, Copy)]
struct InputEvent {
    time_sec: i64,
    time_usec: i64,
    ev_type: u16,
    code: u16,
    value: i32,
}

/// An open evdev device node.
struct EvdevDevice {
    fd: OwnedFd,
    path: PathBuf,
}

/// A hotkey state change reported by the watcher thread.
struct HotkeyEvent {
    pressed: bool,
}

/// Watches keyboard hotkeys directly at the evdev level.
///
/// Keyboard input follows X input focus: while a game window is focused, keys
/// like PrintScreen are delivered to the game and never reach OpenGamepadUI.
/// This class reads all readable `/dev/input/event*` nodes in a background
/// thread and emits [signal hotkey] whenever the PrintScreen key changes
/// state, no matter which window has focus.[br][br]
/// Only state changes are reported, so key autorepeat does not produce
/// duplicate events. The [method process] method must be called from the main
/// thread (e.g. from `_process`) to drain pending events and emit signals.
#[derive(GodotClass)]
#[class(no_init, base=Resource)]
pub struct EvdevHotkeyWatcher {
    base: Base<Resource>,
    /// Receiver for hotkey events reported by the watcher thread.
    rx: Receiver<HotkeyEvent>,
    /// Flag telling the watcher thread to stop.
    stop: Arc<AtomicBool>,
}

#[godot_api]
impl EvdevHotkeyWatcher {
    /// Emitted when the PrintScreen key is pressed or released.
    #[signal]
    fn hotkey(pressed: bool);

    /// Create a new watcher and start watching for hotkey events.
    #[func]
    pub fn create() -> Gd<Self> {
        let (tx, rx) = channel();
        let stop = Arc::new(AtomicBool::new(false));
        let thread_stop = Arc::clone(&stop);
        std::thread::spawn(move || run(tx, thread_stop));
        Gd::from_init_fn(|base| Self { base, rx, stop })
    }

    /// Drain pending hotkey events and emit [signal hotkey] for each one.
    /// Must be called from the main thread.
    #[func]
    pub fn process(&mut self) {
        loop {
            let event = match self.rx.try_recv() {
                Ok(event) => event,
                Err(TryRecvError::Empty) => return,
                Err(TryRecvError::Disconnected) => return,
            };
            self.base_mut()
                .emit_signal("hotkey", &[event.pressed.to_variant()]);
        }
    }
}

impl Drop for EvdevHotkeyWatcher {
    fn drop(&mut self) {
        self.stop.store(true, Ordering::Relaxed);
        log::debug!("EvdevHotkeyWatcher destroyed, stopping watcher thread");
    }
}

/// The watcher thread. Polls all evdev devices and reports PrintScreen state
/// changes until `stop` is set.
fn run(tx: Sender<HotkeyEvent>, stop: Arc<AtomicBool>) {
    let mut devices: Vec<EvdevDevice> = Vec::new();
    scan_devices(&mut devices);
    log::info!("EvdevHotkeyWatcher: watching {} device(s)", devices.len());

    let mut last_rescan = Instant::now();
    let mut last_pressed: Option<bool> = None;

    while !stop.load(Ordering::Relaxed) {
        if devices.is_empty() {
            std::thread::sleep(Duration::from_millis(RESCAN_INTERVAL_MS as u64));
            last_rescan = Instant::now();
            scan_devices(&mut devices);
            continue;
        }

        let mut pollfds: Vec<nix::libc::pollfd> = devices
            .iter()
            .map(|device| nix::libc::pollfd {
                fd: device.fd.as_raw_fd(),
                events: nix::libc::POLLIN,
                revents: 0,
            })
            .collect();

        let ready = unsafe {
            nix::libc::poll(
                pollfds.as_mut_ptr(),
                pollfds.len() as nix::libc::nfds_t,
                RESCAN_INTERVAL_MS,
            )
        };

        if ready > 0 {
            let mut failed: Vec<usize> = Vec::new();
            for index in 0..pollfds.len() {
                let revents = pollfds[index].revents;
                if revents & nix::libc::POLLIN != 0 {
                    if let Err(e) = read_device(&devices[index].fd, &tx, &mut last_pressed) {
                        log::warn!(
                            "EvdevHotkeyWatcher: failed to read {}: {e}",
                            devices[index].path.display()
                        );
                        failed.push(index);
                    }
                } else if revents & (nix::libc::POLLERR | nix::libc::POLLHUP | nix::libc::POLLNVAL)
                    != 0
                {
                    log::warn!(
                        "EvdevHotkeyWatcher: device error on {}",
                        devices[index].path.display()
                    );
                    failed.push(index);
                }
            }
            // Remove in reverse order so the remaining indices stay valid.
            for index in failed.into_iter().rev() {
                devices.remove(index);
            }
        }

        if last_rescan.elapsed() >= Duration::from_millis(RESCAN_INTERVAL_MS as u64) {
            last_rescan = Instant::now();
            scan_devices(&mut devices);
        }
    }

    log::debug!("EvdevHotkeyWatcher: watcher thread stopped");
}

/// Read all pending events from a device and report PrintScreen state
/// changes. Returns an error if the device can no longer be read.
fn read_device(
    fd: &OwnedFd,
    tx: &Sender<HotkeyEvent>,
    last_pressed: &mut Option<bool>,
) -> Result<(), Errno> {
    let mut buf = [0u8; std::mem::size_of::<InputEvent>()];
    loop {
        let count = match read(fd, &mut buf) {
            Ok(count) => count,
            Err(Errno::EAGAIN) => return Ok(()),
            Err(e) => return Err(e),
        };
        if count != std::mem::size_of::<InputEvent>() {
            return Ok(());
        }

        let event: InputEvent = unsafe { std::ptr::read_unaligned(buf.as_ptr().cast()) };
        if event.ev_type != EV_KEY || event.code != KEY_SYSRQ {
            continue;
        }

        // A value of 0 means released, 1 means pressed, and 2 means the key
        // is autorepeating, which is already tracked as pressed.
        let pressed = match event.value {
            0 => Some(false),
            1 => Some(true),
            _ => None,
        };
        let Some(pressed) = pressed else {
            continue;
        };
        if Some(pressed) == *last_pressed {
            continue;
        }

        *last_pressed = Some(pressed);
        log::debug!(
            "EvdevHotkeyWatcher: PrintScreen {}",
            if pressed { "pressed" } else { "released" }
        );
        if tx.send(HotkeyEvent { pressed }).is_err() {
            return Ok(());
        }
    }
}

/// Scan the evdev directory and open all readable event nodes. Devices that
/// disappeared are closed and removed from the list.
fn scan_devices(devices: &mut Vec<EvdevDevice>) {
    let Ok(entries) = std::fs::read_dir(EVDEV_DIR) else {
        log::warn!("EvdevHotkeyWatcher: unable to read {EVDEV_DIR}");
        return;
    };

    for entry in entries.flatten() {
        let file_name = entry.file_name();
        let Some(name) = file_name.to_str() else {
            continue;
        };
        if !name.starts_with("event") {
            continue;
        }
        let path = Path::new(EVDEV_DIR).join(name);
        if devices.iter().any(|device| device.path == path) {
            continue;
        }
        match open(
            path.as_path(),
            OFlag::O_RDONLY | OFlag::O_NONBLOCK,
            Mode::empty(),
        ) {
            Ok(fd) => {
                log::debug!("EvdevHotkeyWatcher: watching {}", path.display());
                devices.push(EvdevDevice { fd, path });
            }
            Err(_) => {
                // Not permitted to open this device, skip it.
            }
        }
    }

    devices.retain(|device| {
        if device.path.exists() {
            return true;
        }
        log::debug!(
            "EvdevHotkeyWatcher: device disappeared: {}",
            device.path.display()
        );
        false
    });
}
