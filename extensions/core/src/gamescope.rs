pub mod dbus_client;

use std::collections::HashMap;
use std::env;
use std::time::{Duration, Instant};

use dbus_client::{discover_dbus_displays, GamescopeDBusXWayland};

use godot::prelude::*;

use godot::classes::{Engine, Resource};

#[derive(GodotClass)]
#[class(base=Resource)]
pub struct GamescopeInstance {
    base: Base<Resource>,
    xwaylands: HashMap<String, Gd<GamescopeDBusXWayland>>,
    xwayland_primary: String,
    xwayland_ogui: String,
    xwayland_game: String,
    last_scan: Instant,
    // A display found while this resource was still under construction cannot
    // emit a signal, so the announcement waits for the first processed frame.
    pending_announce: bool,
}

#[godot_api]
impl GamescopeInstance {
    /// Emitted when [rescan] discovers a display that was not known before.
    /// Consumers that cached a null XWayland at load time connect this to
    /// fetch again instead of polling every frame.
    #[signal]
    fn displays_updated();

    /// Primary Gamescope xwayland instance
    #[constant]
    const XWAYLAND_TYPE_PRIMARY: u32 = 0;

    /// Xwayland instance that OpenGamepadUI is running on
    #[constant]
    const XWAYLAND_TYPE_OGUI: u32 = 1;

    /// Xwayland instance where games run
    #[constant]
    const XWAYLAND_TYPE_GAME: u32 = 2;

    /// Gamescope is hard-coded to look for STEAM_GAME=769 to determine if it is the
    /// overlay app.
    #[constant]
    const OVERLAY_GAME_ID: u32 = 769;

    /// Steam sets this unknown value as a baselayer app id
    #[constant]
    const EXTRA_UNKNOWN_GAME_ID: u32 = 413091;

    /// Return the Gamescope XWayland of the given type. Re-discovers
    /// displays when the requested one is not known yet, at most once a
    /// second, so consumers that loaded before gamescope appeared recover on
    /// their own.
    #[func]
    pub fn get_xwayland(&mut self, kind: u32) -> Option<Gd<GamescopeDBusXWayland>> {
        let missing = match kind {
            GamescopeInstance::XWAYLAND_TYPE_PRIMARY => self.xwayland_primary.is_empty(),
            GamescopeInstance::XWAYLAND_TYPE_OGUI => self.xwayland_ogui.is_empty(),
            GamescopeInstance::XWAYLAND_TYPE_GAME => self.xwayland_game.is_empty(),
            _ => false,
        };

        if missing && self.last_scan.elapsed() >= Duration::from_secs(1) {
            self.rescan();
        }

        let name = match kind {
            GamescopeInstance::XWAYLAND_TYPE_PRIMARY => &self.xwayland_primary,
            GamescopeInstance::XWAYLAND_TYPE_OGUI => &self.xwayland_ogui,
            GamescopeInstance::XWAYLAND_TYPE_GAME => &self.xwayland_game,
            _ => return None,
        };

        self.xwaylands.get(name).cloned()
    }

    /// Return all known XWayland instances
    #[func]
    pub fn get_xwaylands(&self) -> Array<Gd<GamescopeDBusXWayland>> {
        let mut xwaylands = array![];
        for xwayland in self.xwaylands.values() {
            xwaylands.push(xwayland);
        }

        xwaylands
    }

    /// Returns the XWayland display with the given name (e.g. ":0")
    #[func]
    pub fn get_xwayland_by_name(&self, name: GString) -> Option<Gd<GamescopeDBusXWayland>> {
        let name: String = name.into();
        self.xwaylands.get(&name).cloned()
    }

    /// Discover XWayland displays published by the gamescope-dbus daemon and
    /// add any that were not known when this instance was created. Returns the
    /// number of known displays.
    #[func]
    pub fn rescan(&mut self) -> u32 {
        if self.scan() {
            self.base_mut().emit_signal("displays_updated", &[]);
        }

        self.xwaylands.len() as u32
    }

    /// Discovers new displays without announcing them. Safe to call while the
    /// object is still under construction, where base_mut() would panic.
    fn scan(&mut self) -> bool {
        self.last_scan = Instant::now();

        let mut discovered = false;
        let ogui_display = env::var("DISPLAY").unwrap_or(":0".into());
        for display in discover_dbus_displays() {
            if self.xwaylands.contains_key(&display) {
                continue;
            }
            discovered = true;

            log::debug!("Discovered XWayland display: {display}");
            let xwayland = GamescopeDBusXWayland::new(display.as_str());

            // Categorize the discovered displays
            if display == ogui_display {
                self.xwayland_ogui = display.clone();
            }
            if xwayland.bind().get_is_primary() {
                self.xwayland_primary = display.clone();
            } else {
                self.xwayland_game = display.clone();
            }

            self.xwaylands.insert(display, xwayland);
        }

        discovered
    }

    /// Process Gamescope signals and emit them as Godot signals. This method
    /// should be called every frame in the "_process" loop of a node.
    #[func]
    pub fn process(&mut self) {
        if self.pending_announce {
            self.pending_announce = false;
            log::debug!("Announcing displays found during construction");
            self.base_mut().emit_signal("displays_updated", &[]);
        }

        for (_, xwayland) in self.xwaylands.iter_mut() {
            xwayland.bind_mut().process();
        }
    }
}

#[godot_api]
impl IResource for GamescopeInstance {
    /// Called upon object initialization in the engine
    fn init(base: Base<Self::Base>) -> Self {
        log::debug!("Initializing Gamescope instance");

        // Don't run in the editor
        let engine = Engine::singleton();
        if engine.is_editor_hint() {
            return Self {
                base,
                xwaylands: Default::default(),
                xwayland_primary: Default::default(),
                xwayland_ogui: Default::default(),
                xwayland_game: Default::default(),
                last_scan: Instant::now(),
                pending_announce: false,
            };
        }

        // Create a new Gamescope instance and discover any gamescope instances
        // through the gamescope-dbus daemon
        let mut instance = Self {
            base,
            xwaylands: HashMap::new(),
            xwayland_primary: Default::default(),
            xwayland_ogui: Default::default(),
            xwayland_game: Default::default(),
            last_scan: Instant::now(),
            pending_announce: false,
        };
        // Discover silently. Emitting a signal from init() panics because the
        // object is not fully constructed yet, and the panic leaves the
        // GamescopeInstance class unloadable, which took the whole overlay
        // scene down with it when gamescope was already up at start.
        instance.pending_announce = instance.scan();

        instance
    }
}
