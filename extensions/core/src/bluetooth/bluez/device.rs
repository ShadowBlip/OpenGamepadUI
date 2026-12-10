use std::sync::mpsc::{channel, Receiver, Sender, TryRecvError};
use std::time::Duration;

use futures_util::StreamExt;
use godot::prelude::*;

use godot::classes::{Resource, ResourceLoader};

use crate::dbus::bluez::device1::{Device1Proxy, Device1ProxyBlocking};
use crate::dbus::RunError;
use crate::{get_dbus_system, get_dbus_system_blocking, RUNTIME};

use super::BLUEZ_BUS;

/// Signals that can be emitted
#[derive(Debug)]
enum Signal {
    Updated,
    ConnectedChanged { value: bool },
    PairedChanged { value: bool },
    PairingFinished { success: bool, error: String },
    ConnectFinished { success: bool, error: String },
}

#[derive(GodotClass)]
#[class(no_init, base=Resource)]
pub struct BluetoothDevice {
    base: Base<Resource>,
    rx: Receiver<Signal>,
    tx: Sender<Signal>,
    proxy: Option<Device1ProxyBlocking<'static>>,

    #[allow(dead_code)]
    #[var(get = get_dbus_path)]
    dbus_path: GString,
    #[allow(dead_code)]
    #[var(get = get_adapter)]
    adapter: GString,
    #[allow(dead_code)]
    #[var(get = get_address)]
    address: GString,
    #[allow(dead_code)]
    #[var(get = get_address_type)]
    address_type: GString,
    #[allow(dead_code)]
    #[var(get = get_alias, set = set_alias)]
    alias: GString,
    #[allow(dead_code)]
    #[var(get = get_appearance)]
    appearance: u16,
    #[allow(dead_code)]
    #[var(get = get_blocked, set = set_blocked)]
    blocked: bool,
    #[allow(dead_code)]
    #[var(get = get_bonded)]
    bonded: bool,
    #[allow(dead_code)]
    #[var(get = get_class)]
    class: u32,
    #[allow(dead_code)]
    #[var(get = get_connected)]
    connected: bool,
    #[allow(dead_code)]
    #[var(get = get_icon)]
    icon: GString,
    #[allow(dead_code)]
    #[var(get = get_legacy_pairing)]
    legacy_pairing: bool,
    #[allow(dead_code)]
    #[var(get = get_modalias)]
    modalias: GString,
    #[allow(dead_code)]
    #[var(get = get_name)]
    name: GString,
    #[allow(dead_code)]
    #[var(get = get_paired)]
    paired: bool,
    #[allow(dead_code)]
    #[var(get = get_rssi)]
    rssi: i16,
    #[allow(dead_code)]
    #[var(get = get_services_resolved)]
    services_resolved: bool,
    #[allow(dead_code)]
    #[var(get = get_trusted, set = set_trusted)]
    trusted: bool,
    #[allow(dead_code)]
    #[var(get = get_tx_power)]
    tx_power: i16,
    #[allow(dead_code)]
    #[var(get = get_uuids)]
    uuids: PackedStringArray,
    #[allow(dead_code)]
    #[var(get = get_wake_allowed, set = set_wake_allowed)]
    wake_allowed: bool,
}

#[godot_api]
impl BluetoothDevice {
    #[signal]
    fn updated();

    #[signal]
    fn connected_changed(value: bool);

    #[signal]
    fn paired_changed(value: bool);

    /// Emitted when an asynchronous pairing attempt finishes
    #[signal]
    fn pairing_finished(success: bool, error: GString);

    /// Emitted when an asynchronous connect attempt finishes
    #[signal]
    fn connect_finished(success: bool, error: GString);

    /// Create a new [BluetoothDevice] with the given DBus path
    pub fn from_path(path: GString) -> Gd<Self> {
        // Create a channel to communicate with the signals task
        log::debug!("BluetoothDevice created with path: {path}");
        let (tx, rx) = channel();
        let dbus_path = path.clone().into();
        let class_tx = tx.clone();

        // Spawn a task using the shared tokio runtime to listen for signals
        RUNTIME.spawn(async move {
            if let Err(e) = run(tx, dbus_path).await {
                log::error!("Failed to run BluetoothDevice task: ${e:?}");
            }
        });

        Gd::from_init_fn(|base| {
            // Create a connection to DBus
            let conn = get_dbus_system_blocking().ok();

            // Get a proxy instance to the device
            let proxy = if let Some(conn) = conn.as_ref() {
                Device1ProxyBlocking::builder(conn)
                    .path(path.to_string())
                    .ok()
                    .and_then(|builder| builder.build().ok())
            } else {
                None
            };

            // Accept a base of type Base<Resource> and directly forward it.
            Self {
                base,
                rx,
                tx: class_tx,
                proxy,
                dbus_path: path,
                adapter: Default::default(),
                address: Default::default(),
                address_type: Default::default(),
                alias: Default::default(),
                appearance: Default::default(),
                blocked: Default::default(),
                bonded: Default::default(),
                class: Default::default(),
                connected: Default::default(),
                icon: Default::default(),
                legacy_pairing: Default::default(),
                modalias: Default::default(),
                name: Default::default(),
                paired: Default::default(),
                rssi: Default::default(),
                services_resolved: Default::default(),
                trusted: Default::default(),
                tx_power: Default::default(),
                uuids: Default::default(),
                wake_allowed: Default::default(),
            }
        })
    }

    /// Get or create a [BluetoothDevice] with the given DBus path. If an instance
    /// already exists with the given path, then it will be loaded from the resource
    /// cache.
    pub fn new(path: &str) -> Gd<Self> {
        let res_path = format!("dbus://{BLUEZ_BUS}{path}");

        // Check to see if a resource already exists for this device
        let mut resource_loader = ResourceLoader::singleton();
        if resource_loader.exists(res_path.as_str()) {
            if let Some(res) = resource_loader.load(res_path.as_str()) {
                log::debug!("Resource already exists with path '{res_path}', loading that instead");
                let device: Gd<BluetoothDevice> = res.cast();
                device
            } else {
                let mut device = BluetoothDevice::from_path(path.into());
                device.take_over_path(res_path.as_str());
                device
            }
        } else {
            let mut device = BluetoothDevice::from_path(path.into());
            device.take_over_path(res_path.as_str());
            device
        }
    }

    /// Return the DBus path to the device
    #[func]
    pub fn get_dbus_path(&self) -> GString {
        self.dbus_path.clone()
    }

    #[func]
    pub fn cancel_pairing(&self) {
        let Some(proxy) = self.proxy.as_ref() else {
            return Default::default();
        };
        proxy.cancel_pairing().unwrap_or_default()
    }

    #[func]
    pub fn connect_to(&self) {
        let Some(proxy) = self.proxy.as_ref() else {
            return Default::default();
        };
        proxy.connect().unwrap_or_default()
    }

    #[func]
    pub fn connect_to_profile(&self, uuid: GString) {
        let Some(proxy) = self.proxy.as_ref() else {
            return Default::default();
        };
        let uuid = uuid.to_string();
        proxy.connect_profile(uuid.as_str()).unwrap_or_default()
    }

    #[func]
    pub fn disconnect_from(&self) {
        let Some(proxy) = self.proxy.as_ref() else {
            return Default::default();
        };
        proxy.disconnect().unwrap_or_default()
    }

    #[func]
    pub fn disconnect_from_profile(&self, uuid: GString) {
        let Some(proxy) = self.proxy.as_ref() else {
            return Default::default();
        };
        let uuid = uuid.to_string();
        proxy.disconnect_profile(uuid.as_str()).unwrap_or_default()
    }

    #[func]
    pub fn pair(&self) {
        let Some(proxy) = self.proxy.as_ref() else {
            return Default::default();
        };
        proxy.pair().unwrap_or_default()
    }

    /// Start pairing with the device without blocking the engine. Pairing
    /// requests are answered non-interactively by this extension's bluetooth
    /// pairing agent. The pairing_finished signal reports the outcome.
    #[func]
    pub fn pair_async(&self) {
        let path = self.dbus_path.to_string();
        let tx = self.tx.clone();
        RUNTIME.spawn(async move {
            let result = device_call(path, |proxy| async move { proxy.pair().await }).await;
            let (success, error) = match result {
                Ok(()) => (true, String::new()),
                Err(e) => {
                    log::error!("Bluetooth pairing failed: {e}");
                    (false, e)
                }
            };
            let _ = tx.send(Signal::PairingFinished { success, error });
        });
    }

    /// Connect to the device without blocking the engine. Bluez can stall
    /// for a long time on devices that ignore HID setup, so the engine must
    /// never wait on Connect(); the connect_finished signal reports whether
    /// the attempt succeeded.
    #[func]
    pub fn connect_async(&self) {
        let path = self.dbus_path.to_string();
        let tx = self.tx.clone();
        RUNTIME.spawn(async move {
            let result = device_call(path, |proxy| async move { proxy.connect().await }).await;
            let (success, error) = match result {
                Ok(()) => (true, String::new()),
                Err(e) => {
                    log::error!("Bluetooth connect failed: {e}");
                    (false, e)
                }
            };
            let _ = tx.send(Signal::ConnectFinished { success, error });
        });
    }

    #[func]
    pub fn get_wake_allowed(&self) -> bool {
        let Some(proxy) = self.proxy.as_ref() else {
            return Default::default();
        };
        proxy.wake_allowed().unwrap_or_default()
    }

    #[func]
    pub fn set_wake_allowed(&self, allowed: bool) {
        let Some(proxy) = self.proxy.as_ref() else {
            return Default::default();
        };
        proxy.set_wake_allowed(allowed).unwrap_or_default()
    }

    #[func]
    pub fn get_uuids(&self) -> PackedStringArray {
        let Some(proxy) = self.proxy.as_ref() else {
            return Default::default();
        };
        let values: Vec<GString> = proxy
            .uuids()
            .unwrap_or_default()
            .into_iter()
            .map(|v| v.to_godot())
            .collect();
        values.into()
    }

    #[func]
    pub fn get_tx_power(&self) -> i16 {
        let Some(proxy) = self.proxy.as_ref() else {
            return Default::default();
        };
        proxy.tx_power().unwrap_or_default()
    }

    #[func]
    pub fn get_trusted(&self) -> bool {
        let Some(proxy) = self.proxy.as_ref() else {
            return Default::default();
        };
        proxy.trusted().unwrap_or_default()
    }

    #[func]
    pub fn set_trusted(&self, value: bool) {
        let Some(proxy) = self.proxy.as_ref() else {
            return Default::default();
        };
        proxy.set_trusted(value).unwrap_or_default()
    }

    #[func]
    pub fn get_services_resolved(&self) -> bool {
        let Some(proxy) = self.proxy.as_ref() else {
            return Default::default();
        };
        proxy.services_resolved().unwrap_or_default()
    }

    #[func]
    pub fn get_rssi(&self) -> i16 {
        let Some(proxy) = self.proxy.as_ref() else {
            return Default::default();
        };
        proxy.rssi().unwrap_or_default()
    }

    #[func]
    pub fn get_paired(&self) -> bool {
        let Some(proxy) = self.proxy.as_ref() else {
            return Default::default();
        };
        proxy.paired().unwrap_or_default()
    }

    #[func]
    pub fn get_name(&self) -> GString {
        let Some(proxy) = self.proxy.as_ref() else {
            return Default::default();
        };
        proxy.name().unwrap_or_default().as_str().into()
    }

    #[func]
    pub fn get_modalias(&self) -> GString {
        let Some(proxy) = self.proxy.as_ref() else {
            return Default::default();
        };
        proxy.modalias().unwrap_or_default().as_str().into()
    }

    #[func]
    pub fn get_legacy_pairing(&self) -> bool {
        let Some(proxy) = self.proxy.as_ref() else {
            return Default::default();
        };
        proxy.legacy_pairing().unwrap_or_default()
    }

    #[func]
    pub fn get_icon(&self) -> GString {
        let Some(proxy) = self.proxy.as_ref() else {
            return Default::default();
        };
        proxy.icon().unwrap_or_default().as_str().into()
    }

    #[func]
    pub fn get_connected(&self) -> bool {
        let Some(proxy) = self.proxy.as_ref() else {
            return Default::default();
        };
        proxy.connected().unwrap_or_default()
    }

    #[func]
    pub fn get_class(&self) -> u32 {
        let Some(proxy) = self.proxy.as_ref() else {
            return Default::default();
        };
        proxy.class().unwrap_or_default()
    }

    #[func]
    pub fn get_bonded(&self) -> bool {
        let Some(proxy) = self.proxy.as_ref() else {
            return Default::default();
        };
        proxy.bonded().unwrap_or_default()
    }

    #[func]
    pub fn get_blocked(&self) -> bool {
        let Some(proxy) = self.proxy.as_ref() else {
            return Default::default();
        };
        proxy.blocked().unwrap_or_default()
    }

    #[func]
    pub fn set_blocked(&self, value: bool) {
        let Some(proxy) = self.proxy.as_ref() else {
            return Default::default();
        };
        proxy.set_blocked(value).unwrap_or_default()
    }

    #[func]
    pub fn get_appearance(&self) -> u16 {
        let Some(proxy) = self.proxy.as_ref() else {
            return Default::default();
        };
        proxy.appearance().unwrap_or_default()
    }

    #[func]
    pub fn get_alias(&self) -> GString {
        let Some(proxy) = self.proxy.as_ref() else {
            return Default::default();
        };
        proxy.alias().unwrap_or_default().as_str().into()
    }

    #[func]
    pub fn set_alias(&self, value: GString) {
        let Some(proxy) = self.proxy.as_ref() else {
            return Default::default();
        };
        proxy
            .set_alias(value.to_string().as_str())
            .unwrap_or_default()
    }

    #[func]
    pub fn get_address_type(&self) -> GString {
        let Some(proxy) = self.proxy.as_ref() else {
            return Default::default();
        };
        proxy.address_type().unwrap_or_default().as_str().into()
    }

    #[func]
    pub fn get_address(&self) -> GString {
        let Some(proxy) = self.proxy.as_ref() else {
            return Default::default();
        };
        proxy.address().unwrap_or_default().as_str().into()
    }

    #[func]
    pub fn get_adapter(&self) -> GString {
        let Some(proxy) = self.proxy.as_ref() else {
            return Default::default();
        };
        proxy.adapter().unwrap_or_default().as_str().into()
    }

    /// Dispatches signals
    pub fn process(&mut self) {
        // Drain all messages from the channel to process them
        loop {
            let signal = match self.rx.try_recv() {
                Ok(value) => value,
                Err(e) => match e {
                    TryRecvError::Empty => break,
                    TryRecvError::Disconnected => {
                        log::error!("Backend thread is not running!");
                        return;
                    }
                },
            };
            self.process_signal(signal);
        }
    }

    /// Process and dispatch the given signal
    fn process_signal(&mut self, signal: Signal) {
        log::trace!("Got signal: {signal:?}");
        match signal {
            Signal::Updated => {
                self.base_mut().emit_signal("updated", &[]);
            }
            Signal::ConnectedChanged { value } => {
                self.base_mut()
                    .emit_signal("connected_changed", &[value.to_variant()]);
            }
            Signal::PairedChanged { value } => {
                self.base_mut()
                    .emit_signal("paired_changed", &[value.to_variant()]);
            }
            Signal::PairingFinished { success, error } => {
                self.base_mut().emit_signal(
                    "pairing_finished",
                    &[success.to_variant(), error.to_variant()],
                );
            }
            Signal::ConnectFinished { success, error } => {
                self.base_mut().emit_signal(
                    "connect_finished",
                    &[success.to_variant(), error.to_variant()],
                );
            }
        }
    }
}

impl Drop for BluetoothDevice {
    fn drop(&mut self) {
        log::trace!("BluetoothDevice '{}' is being destroyed!", self.dbus_path);
    }
}

/// Run the signals task
async fn run(tx: Sender<Signal>, path: String) -> Result<(), RunError> {
    // Establish a connection to the system bus
    let conn = get_dbus_system().await?;
    let proxy = Device1Proxy::builder(&conn).path(path)?.build().await?;

    let signals_tx = tx.clone();
    let mut events = proxy.receive_connected_changed().await;
    RUNTIME.spawn(async move {
        while let Some(event) = events.next().await {
            let value = event.get().await.unwrap_or_default();
            let signal = Signal::ConnectedChanged { value };
            if signals_tx.send(signal).is_err() {
                break;
            }
            let signal = Signal::Updated;
            if signals_tx.send(signal).is_err() {
                break;
            }
        }
    });

    let signals_tx = tx.clone();
    let mut events = proxy.receive_paired_changed().await;
    RUNTIME.spawn(async move {
        while let Some(event) = events.next().await {
            let value = event.get().await.unwrap_or_default();
            let signal = Signal::PairedChanged { value };
            if signals_tx.send(signal).is_err() {
                break;
            }
            let signal = Signal::Updated;
            if signals_tx.send(signal).is_err() {
                break;
            }
        }
    });

    Ok(())
}

/// Call a bluez method on the device at the given DBus path, bounding the
/// call so a device that stalls or vanishes mid-operation cannot hang the
/// attempt forever.
async fn device_call<F, Fut>(path: String, call: F) -> Result<(), String>
where
    F: FnOnce(Device1Proxy<'static>) -> Fut,
    Fut: std::future::Future<Output = zbus::Result<()>>,
{
    let conn = get_dbus_system().await.map_err(|e| e.to_string())?;
    let proxy = Device1Proxy::builder(&conn)
        .path(path)
        .map_err(|e| e.to_string())?
        .build()
        .await
        .map_err(|e| e.to_string())?;
    match tokio::time::timeout(Duration::from_secs(90), call(proxy)).await {
        Ok(Ok(())) => Ok(()),
        Ok(Err(e)) => Err(e.to_string()),
        Err(_) => Err("Bluetooth call timed out".to_string()),
    }
}
