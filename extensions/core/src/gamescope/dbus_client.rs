use std::sync::mpsc::{channel, Receiver, Sender, TryRecvError};
use std::time::Duration;

use futures_util::StreamExt;
use godot::classes::{Resource, ResourceLoader};
use godot::prelude::*;
use zbus::blocking;

use crate::dbus::gamescope::primary::{PrimaryProxy, PrimaryProxyBlocking};
use crate::dbus::gamescope::xwayland::{XWaylandProxy, XWaylandProxyBlocking};
use crate::dbus::RunError;
use crate::{get_dbus_session, get_dbus_session_blocking, RUNTIME};

/// Object path prefix for the per-display XWayland objects published by the
/// gamescope-dbus daemon.
const OBJECT_PATH_PREFIX: &str = "/org/shadowblip/Gamescope/XWayland";

/// Maximum number of XWayland displays to scan when resolving a display name
/// to a D-Bus object path. Gamescope setups stay well under this.
const MAX_DISPLAYS: u32 = 8;

/// Returns the display names of every Gamescope XWayland object published by
/// the gamescope-dbus daemon on the session bus.
pub fn discover_dbus_displays() -> Vec<String> {
    let Ok(conn) = get_dbus_session_blocking() else {
        log::warn!("Failed to connect to the D-Bus session bus; no Gamescope displays found");
        return Vec::new();
    };

    let mut displays = Vec::new();
    for index in 0..MAX_DISPLAYS {
        let path = format!("{OBJECT_PATH_PREFIX}{index}");
        let Some(proxy) = XWaylandProxyBlocking::builder(&conn)
            .path(path.clone())
            .ok()
            .and_then(|builder| builder.build().ok())
        else {
            continue;
        };

        match proxy.name() {
            Ok(name) => displays.push(name),
            Err(e) => log::debug!("Failed to get display name at {path}: {e:?}"),
        }
    }

    displays
}

/// Signals that can be emitted
#[derive(Debug)]
enum Signal {
    WindowCreated {
        window_id: u32,
    },
    WindowDestroyed {
        window_id: u32,
    },
    WindowPropertyChanged {
        window_id: u32,
        property: String,
    },
    WindowChildCreated {
        parent: u32,
        child: u32,
    },
    PropertyChanged {
        property: String,
    },

    /// Daemon restarted or display appeared. Rebuild proxies and cached state.
    Reconnected,
}

/// Well-known bus name of the gamescope-dbus daemon.
const DBUS_SERVICE: &str = "org.shadowblip.Gamescope";

/// A single Gamescope XWayland display, backed by the gamescope-dbus daemon
/// instead of a direct X11 connection. In typical setups there are two
/// XWayland displays: one for the overlay and one for the running game.
/// The primary display has extra information about what window is in focus,
/// etc.
#[derive(GodotClass)]
#[class(no_init, base=Resource)]
pub struct GamescopeDBusXWayland {
    base: Base<Resource>,
    xwayland: Option<XWaylandProxyBlocking<'static>>,
    primary: Option<PrimaryProxyBlocking<'static>>,
    rx: Receiver<Signal>,

    /// The name of the XWayland display (e.g. ":0")
    #[var]
    name: GString,
    /// Returns true if this [GamescopeDBusXWayland] is the primary instance
    #[var]
    is_primary: bool,
    /// Returns the root window id of the [GamescopeDBusXWayland] instance
    #[var]
    root_window_id: u32,
    /// List of windows currently being watched for property changes
    #[var(get = get_watched_windows)]
    watched_windows: PackedInt64Array,
    /// List of focusable apps
    #[var(get = get_focusable_apps)]
    focusable_apps: PackedInt64Array,
    /// List of focusable windows
    #[var(get = get_focusable_windows)]
    focusable_windows: PackedInt64Array,
    /// List of focusable window names
    #[var(get = get_focusable_window_names)]
    focusable_window_names: PackedStringArray,
    /// Currently focused window id
    #[var(get = get_focused_window)]
    focused_window: u32,
    /// Currently focused app id
    #[var(get = get_focused_app)]
    focused_app: u32,
    /// Currently focused gfx app id
    #[var(get = get_focused_app_gfx)]
    focused_app_gfx: u32,
    /// Whether or not the overlay window is currently focused
    #[var(get = get_overlay_focused)]
    overlay_focused: bool,
    /// Current Gamescope FPS limit
    #[var(get = get_fps_limit, set = set_fps_limit)]
    fps_limit: u32,
    /// Gamescope blur mode (0 - off, 1 - cond, 2 - always)
    #[var(get = get_blur_mode, set = set_blur_mode)]
    blur_mode: u32,
    /// Gamescope blur radius
    #[var(get = get_blur_radius, set = set_blur_radius)]
    blur_radius: u32,
    /// Whether or not Gamescope should be allowed to screen tear
    #[var(get = get_allow_tearing, set = set_allow_tearing)]
    allow_tearing: bool,
    /// Current manually focused window
    #[var(get = get_baselayer_window, set = set_baselayer_window)]
    baselayer_window: u32,
    /// Current manually focused app
    #[var(get = get_baselayer_app, set = set_baselayer_app)]
    baselayer_app: u32,
    /// Current manually focused app(s)
    #[var(get = get_baselayer_apps, set = set_baselayer_apps)]
    baselayer_apps: PackedInt64Array,
}

#[godot_api]
impl GamescopeDBusXWayland {
    #[constant]
    const BLUR_MODE_OFF: u32 = 0;
    #[constant]
    const BLUR_MODE_COND: u32 = 1;
    #[constant]
    const BLUR_MODE_ALWAYS: u32 = 2;

    #[signal]
    fn window_created(window_id: u32);

    #[signal]
    fn window_destroyed(window_id: u32);

    #[signal]
    fn window_property_updated(window_id: u32, property: GString);

    #[signal]
    fn focused_app_updated(from: u32, to: u32);

    #[signal]
    fn focused_app_gfx_updated(from: u32, to: u32);

    #[signal]
    fn focusable_apps_updated(from: PackedInt64Array, to: PackedInt64Array);

    #[signal]
    fn focused_window_updated(from: u32, to: u32);

    #[signal]
    fn focusable_windows_updated(from: PackedInt64Array, to: PackedInt64Array);

    #[signal]
    fn baselayer_window_updated(from: u32, to: u32);

    #[signal]
    fn baselayer_app_updated(from: u32, to: u32);

    /// The daemon restarted: window subscriptions are gone and consumers must
    /// re-scan and re-watch everything they track.
    #[signal]
    fn reconnected();

    /// Create a new [GamescopeDBusXWayland] for the display with the given
    /// name (e.g. ":0"). The name is resolved against the
    /// `org.shadowblip.Gamescope` service on the session bus.
    pub fn from_name(name: GString) -> Gd<Self> {
        log::debug!("Gamescope D-Bus XWayland created with name: {name}");
        let (tx, rx) = channel();

        // Find the D-Bus object path that publishes this display name
        let display_name: String = name.clone().into();
        let conn = get_dbus_session_blocking().ok();
        let path = conn
            .as_ref()
            .and_then(|conn| find_object_path_blocking(conn, &display_name));

        // Build blocking proxies for the display (and the primary interface
        // if this display is the primary one)
        let (xwayland, primary, is_primary, root_window_id) = match (conn.as_ref(), path.clone()) {
            (Some(conn), Some(path)) => build_proxies(conn, path),
            _ => (None, None, false, 0),
        };

        if path.is_none() {
            log::debug!("No gamescope-dbus object found for display '{name}'");
        }

        // Spawn a task to listen for D-Bus signals on this display
        let dbus_name: String = name.clone().into();
        RUNTIME.spawn(async move {
            if let Err(e) = run(tx, dbus_name).await {
                log::error!("Failed to run Gamescope XWayland task: {e:?}");
            }
        });

        // Setup the initial state
        Gd::from_init_fn(|base| Self {
            base,
            xwayland,
            primary,
            rx,
            name,
            is_primary,
            root_window_id,
            watched_windows: Default::default(),
            focusable_apps: Default::default(),
            focusable_windows: Default::default(),
            focusable_window_names: Default::default(),
            focused_window: Default::default(),
            focused_app: Default::default(),
            focused_app_gfx: Default::default(),
            overlay_focused: Default::default(),
            fps_limit: Default::default(),
            blur_mode: Default::default(),
            blur_radius: Default::default(),
            allow_tearing: Default::default(),
            baselayer_window: Default::default(),
            baselayer_app: Default::default(),
            baselayer_apps: Default::default(),
        })
    }

    /// Rebuild the blocking proxies after a daemon restart or late display.
    fn reconnect(&mut self) {
        let Ok(conn) = get_dbus_session_blocking() else {
            return;
        };
        let display_name: String = self.name.clone().into();
        let Some(path) = find_object_path_blocking(&conn, &display_name) else {
            log::debug!(
                "No gamescope-dbus object found for display '{display_name}' during reconnect"
            );
            return;
        };
        let (xwayland, primary, is_primary, root_window_id) = build_proxies(&conn, path);
        self.xwayland = xwayland;
        self.primary = primary;
        self.is_primary = is_primary;
        self.root_window_id = root_window_id;
    }

    /// Get or create a [GamescopeDBusXWayland] with the given name. If an
    /// instance already exists with the given path, then it will be loaded
    /// from the resource cache.
    pub fn new(name: &str) -> Gd<Self> {
        let res_path = format!("gamescope-dbus://xwayland/{name}");

        // Check to see if a resource already exists for this display
        let mut resource_loader = ResourceLoader::singleton();
        if resource_loader.exists(res_path.as_str()) {
            if let Some(res) = resource_loader.load(res_path.as_str()) {
                log::debug!("Resource already exists with path '{res_path}', loading that instead");
                let display: Gd<GamescopeDBusXWayland> = res.cast();
                display
            } else {
                let mut display = GamescopeDBusXWayland::from_name(name.into());
                display.take_over_path(res_path.as_str());
                display
            }
        } else {
            let mut display = GamescopeDBusXWayland::from_name(name.into());
            display.take_over_path(res_path.as_str());
            display
        }
    }

    /// Returns the value of the Gamescope input counter. This is useful to detect
    /// whether or not Gamescope has been receiving mouse or keyboard inputs.
    #[func]
    pub fn get_input_counter(&self) -> u32 {
        if !self.is_primary {
            log::debug!("XWayland instance is not primary!");
            return 0;
        }
        let Some(primary) = self.primary.as_ref() else {
            return 0;
        };
        match primary.get_input_counter() {
            Ok(counter) => counter,
            Err(e) => {
                log::trace!("No input counter found: {e}");
                0
            }
        }
    }

    /// Returns the list of currently watched windows.
    #[func]
    pub fn get_watched_windows(&mut self) -> PackedInt64Array {
        let Some(xwayland) = self.xwayland.as_ref() else {
            return Default::default();
        };
        let windows = match xwayland.watched_windows() {
            Ok(windows) => windows,
            Err(e) => {
                log::debug!("Failed to get watched windows: {e:?}");
                return Default::default();
            }
        };
        let windows: Vec<i64> = windows.into_iter().map(|id| id as i64).collect();
        self.watched_windows = windows.into();
        self.watched_windows.clone()
    }

    /// Start watching the given window. The [WindowPropertyChanged] signal
    /// will fire whenever a window property changes on the window. Use
    /// [unwatch_window] to stop watching the given window.
    #[func]
    pub fn watch_window(&self, window_id: u32) -> i32 {
        let Some(xwayland) = self.xwayland.as_ref() else {
            return -1;
        };
        if let Err(e) = xwayland.watch_window(window_id) {
            log::debug!("Failed to watch window properties for window '{window_id}': {e:?}");
            return -1;
        }
        0
    }

    /// Stop watching the given window. The [WindowPropertyChanged] signal will
    /// no longer fire for the given window.
    #[func]
    pub fn unwatch_window(&self, window_id: u32) -> i32 {
        let Some(xwayland) = self.xwayland.as_ref() else {
            return -1;
        };
        if let Err(e) = xwayland.unwatch_window(window_id) {
            log::debug!("Failed to unwatch window '{window_id}': {e:?}");
            return -1;
        }
        0
    }

    /// Discover the process IDs that are associated with the given window
    #[func]
    pub fn get_pids_for_window(&self, window_id: u32) -> PackedInt64Array {
        let Some(xwayland) = self.xwayland.as_ref() else {
            return PackedInt64Array::new();
        };
        let pids = match xwayland.get_pids_for_window(window_id) {
            Ok(pids) => pids,
            Err(e) => {
                log::debug!("Failed to get pids for window '{window_id}': {e:?}");
                return PackedInt64Array::new();
            }
        };
        let pids: Vec<i64> = pids.into_iter().map(|pid| pid as i64).collect();

        pids.into()
    }

    /// Returns the window id(s) for the given process ID.
    #[func]
    pub fn get_windows_for_pid(&self, pid: u32) -> PackedInt64Array {
        let Some(xwayland) = self.xwayland.as_ref() else {
            return PackedInt64Array::new();
        };
        let windows = match xwayland.get_windows_for_pid(pid) {
            Ok(windows) => windows,
            Err(e) => {
                log::debug!("Failed to get windows for pid '{pid}': {e:?}");
                return PackedInt64Array::new();
            }
        };
        let windows: Vec<i64> = windows.into_iter().map(|id| id as i64).collect();

        windows.into()
    }

    /// Returns the window name of the given window
    #[func]
    fn get_window_name(&self, window_id: u32) -> GString {
        let Some(xwayland) = self.xwayland.as_ref() else {
            return "".into();
        };
        let name = match xwayland.get_window_name(window_id) {
            Ok(name) => name,
            Err(e) => {
                log::debug!("Failed to get window name for window '{window_id}': {e:?}");
                return "".into();
            }
        };

        name.as_str().into()
    }

    /// Returns true if the given window still exists on this instance
    #[func]
    pub fn has_window(&self, window_id: u32) -> bool {
        let Some(xwayland) = self.xwayland.as_ref() else {
            return false;
        };
        match xwayland.has_window(window_id) {
            Ok(exists) => exists,
            Err(e) => {
                log::debug!("Failed to check if window '{window_id}' exists: {e:?}");
                false
            }
        }
    }

    /// Returns the window x and y position for the given window. Returns (-1, -1)
    /// if the window geometry is not found.
    #[func]
    pub fn get_window_position(&self, window_id: u32) -> Vector2i {
        let Some((_, _, x, y)) = self.get_geometry_for_window(window_id) else {
            return Vector2i::new(-1, -1);
        };
        Vector2i::new(x as i32, y as i32)
    }

    /// Returns the window width and height for the given window. Returns (-1, -1)
    /// if the window geometry is not found.
    #[func]
    pub fn get_window_size(&self, window_id: u32) -> Vector2i {
        let Some((width, height, _, _)) = self.get_geometry_for_window(window_id) else {
            return Vector2i::new(-1, -1);
        };
        Vector2i::new(width as i32, height as i32)
    }

    /// Returns the window sizes for the given list of window ids. Returns (-1, -1)
    /// if the geometry for a window is not found.
    #[func]
    pub fn get_window_sizes(&self, window_ids: PackedInt64Array) -> Array<Vector2i> {
        let mut array = Array::new();
        for window_id in window_ids.as_slice() {
            if *window_id <= 0 {
                array.push(Vector2i::new(-1, -1));
                continue;
            }
            let size = self.get_window_size(*window_id as u32);
            array.push(size);
        }

        array
    }

    /// Returns the window depth. Always returns -1.
    /// shortcut: the daemon's GetGeometryForWindow returns no depth; returns
    /// -1 until the daemon exposes one.
    #[func]
    pub fn get_window_depth(&self, _window_id: u32) -> i32 {
        -1
    }

    /// Returns the window root. Returns 0 if the window is not found. Every
    /// window on an XWayland display shares that display's root window.
    /// shortcut: the daemon's GetGeometryForWindow returns no root field; the
    /// display's RootWindowId property is used instead.
    #[func]
    pub fn get_window_root(&self, window_id: u32) -> u32 {
        if self.has_window(window_id) {
            return self.root_window_id;
        }
        0
    }

    /// Returns the window geometry (width, height, x, y) for the given window
    fn get_geometry_for_window(&self, window_id: u32) -> Option<(u16, u16, i16, i16)> {
        let xwayland = self.xwayland.as_ref()?;
        let geometry = match xwayland.get_geometry_for_window(window_id) {
            Ok(geometry) => geometry,
            Err(e) => {
                log::debug!("Failed to get geometry for window '{window_id}': {e:?}");
                return None;
            }
        };
        let fields = geometry.0.fields();
        if fields.len() != 4 {
            log::debug!("Unexpected geometry struct for window '{window_id}'");
            return None;
        }
        let width = u16::try_from(&fields[0]).ok()?;
        let height = u16::try_from(&fields[1]).ok()?;
        let x = i16::try_from(&fields[2]).ok()?;
        let y = i16::try_from(&fields[3]).ok()?;

        Some((width, height, x, y))
    }

    /// Returns the window ids of the children of the given window
    #[func]
    fn get_window_children(&self, window_id: u32) -> PackedInt64Array {
        let Some(xwayland) = self.xwayland.as_ref() else {
            return PackedInt64Array::new();
        };
        let windows = match xwayland.get_window_children(window_id) {
            Ok(windows) => windows,
            Err(e) => {
                log::debug!("Failed to get window children for window '{window_id}': {e:?}");
                return PackedInt64Array::new();
            }
        };
        let windows: Vec<i64> = windows.into_iter().map(|id| id as i64).collect();

        windows.into()
    }

    /// Recursively returns all child windows of the given window id
    #[func]
    fn get_all_windows(&self, window_id: u32) -> PackedInt64Array {
        let Some(xwayland) = self.xwayland.as_ref() else {
            return PackedInt64Array::new();
        };
        let windows = match xwayland.get_all_windows(window_id) {
            Ok(windows) => windows,
            Err(e) => {
                log::debug!("Failed to get all window children for window '{window_id}': {e:?}");
                return PackedInt64Array::new();
            }
        };
        let windows: Vec<i64> = windows.into_iter().map(|id| id as i64).collect();

        windows.into()
    }

    /// Returns the currently set app ID on the given window. Returns zero if no
    /// app id was found.
    #[func]
    fn get_app_id(&self, window_id: u32) -> u32 {
        let Some(xwayland) = self.xwayland.as_ref() else {
            return 0;
        };
        match xwayland.get_app_id(window_id) {
            Ok(app_id) => app_id,
            Err(e) => {
                log::debug!("Failed to get app id for window '{window_id}': {e:?}");
                0
            }
        }
    }

    /// Sets the app ID on the given window. Returns zero if operation succeeds.
    #[func]
    fn set_app_id(&self, window_id: u32, app_id: u32) -> i32 {
        let Some(xwayland) = self.xwayland.as_ref() else {
            return -1;
        };
        if let Err(e) = xwayland.set_app_id(window_id, app_id) {
            log::debug!("Failed to set app id {app_id} on window '{window_id}': {e:?}");
            return -1;
        }
        0
    }

    /// Removes the app ID on the given window. Returns zero if operation succeeds.
    #[func]
    fn remove_app_id(&self, window_id: u32) -> i32 {
        let Some(xwayland) = self.xwayland.as_ref() else {
            return -1;
        };
        if let Err(e) = xwayland.remove_app_id(window_id) {
            log::debug!("Failed to remove app id from window '{window_id}': {e:?}");
            return -1;
        }
        0
    }

    /// Returns whether or not the given window has an app ID set
    #[func]
    fn has_app_id(&self, window_id: u32) -> bool {
        let Some(xwayland) = self.xwayland.as_ref() else {
            return false;
        };
        match xwayland.has_app_id(window_id) {
            Ok(v) => v,
            Err(e) => {
                log::debug!("Failed to check window '{window_id}' for app id: {e:?}");
                false
            }
        }
    }

    /// Returns whether or not a notification is currently shown on the given
    /// window (a non-zero STEAM_NOTIFICATION value).
    /// shortcut: the old class checked property *existence*; the daemon only
    /// returns the value, so a property set to 0 now reads as no notification.
    #[func]
    fn has_notification(&self, window_id: u32) -> bool {
        self.get_notification(window_id) != 0
    }

    /// Get the notification status for the given window
    fn get_notification(&self, window_id: u32) -> u32 {
        if !self.is_primary {
            log::debug!("XWayland instance is not primary!");
            return 0;
        }
        let Some(primary) = self.primary.as_ref() else {
            return 0;
        };
        match primary.get_notification(window_id) {
            Ok(value) => value,
            Err(e) => {
                log::debug!("Failed to get notification for window '{window_id}': {e:?}");
                0
            }
        }
    }

    /// Returns whether or not the given window currently has input focus
    #[func]
    pub fn has_input_focus(&self, window_id: u32) -> bool {
        let Some(xwayland) = self.xwayland.as_ref() else {
            return false;
        };
        match xwayland.has_input_focus(window_id) {
            Ok(value) => value,
            Err(e) => {
                log::debug!("Failed to check input focus for window '{window_id}': {e:?}");
                false
            }
        }
    }

    /// Returns whether or not the given window has the STEAM_OVERLAY property
    /// (a non-zero overlay value).
    #[func]
    fn has_overlay(&self, window_id: u32) -> bool {
        self.get_overlay(window_id) != 0
    }

    // --- XWayland Primary ---

    /// Return a list of focusable apps
    #[func]
    fn get_focusable_apps(&mut self) -> PackedInt64Array {
        if !self.is_primary {
            log::debug!("XWayland instance is not primary!");
            return Default::default();
        }
        let Some(primary) = self.primary.as_ref() else {
            return Default::default();
        };
        let value = match primary.focusable_apps() {
            Ok(value) => value,
            Err(e) => {
                log::debug!("Failed to get focusable apps: {e:?}");
                return Default::default();
            }
        };
        let focusable: Vec<i64> = value.into_iter().map(|v| v as i64).collect();
        self.focusable_apps = focusable.into();
        self.focusable_apps.clone()
    }

    /// Return a list of focusable windows
    #[func]
    fn get_focusable_windows(&mut self) -> PackedInt64Array {
        if !self.is_primary {
            log::debug!("XWayland instance is not primary!");
            return Default::default();
        }
        let Some(primary) = self.primary.as_ref() else {
            return Default::default();
        };
        let value = match primary.focusable_windows() {
            Ok(value) => value,
            Err(e) => {
                log::debug!("Failed to get focusable windows: {e:?}");
                return Default::default();
            }
        };
        let focusable: Vec<i64> = value.into_iter().map(|v| v as i64).collect();
        self.focusable_windows = focusable.into();
        self.focusable_windows.clone()
    }

    /// Returns a list of focusable window names
    #[func]
    fn get_focusable_window_names(&mut self) -> PackedStringArray {
        if !self.is_primary {
            log::debug!("XWayland instance is not primary!");
            return Default::default();
        }
        let Some(primary) = self.primary.as_ref() else {
            return Default::default();
        };
        let value = match primary.focusable_window_names() {
            Ok(value) => value,
            Err(e) => {
                log::debug!("Failed to get focusable windows: {e:?}");
                return Default::default();
            }
        };
        let value: Vec<GString> = value
            .into_iter()
            .map(|v| GString::from(v.as_str()))
            .collect();
        self.focusable_window_names = value.into();
        self.focusable_window_names.clone()
    }

    /// Return the currently focused window id.
    #[func]
    fn get_focused_window(&mut self) -> u32 {
        if !self.is_primary {
            log::debug!("XWayland instance is not primary!");
            return Default::default();
        }
        let Some(primary) = self.primary.as_ref() else {
            return Default::default();
        };
        let value = match primary.focused_window() {
            Ok(value) => value,
            Err(e) => {
                log::debug!("Failed to get focused window: {e:?}");
                return Default::default();
            }
        };

        self.focused_window = value;
        self.focused_window
    }

    /// Return the currently focused app id.
    #[func]
    fn get_focused_app(&mut self) -> u32 {
        if !self.is_primary {
            log::debug!("XWayland instance is not primary!");
            return Default::default();
        }
        let Some(primary) = self.primary.as_ref() else {
            return Default::default();
        };
        let value = match primary.focused_app() {
            Ok(value) => value,
            Err(e) => {
                log::debug!("Failed to get focused app: {e:?}");
                return Default::default();
            }
        };

        self.focused_app = value;
        self.focused_app
    }

    /// Return the currently focused gfx app id.
    #[func]
    fn get_focused_app_gfx(&mut self) -> u32 {
        if !self.is_primary {
            log::debug!("XWayland instance is not primary!");
            return Default::default();
        }
        let Some(primary) = self.primary.as_ref() else {
            return Default::default();
        };
        let value = match primary.focused_app_gfx() {
            Ok(value) => value,
            Err(e) => {
                log::debug!("Failed to get focused app gfx: {e:?}");
                return Default::default();
            }
        };

        self.focused_app_gfx = value;
        self.focused_app_gfx
    }

    /// Returns whether or not the overlay window is currently focused
    #[func]
    fn get_overlay_focused(&mut self) -> bool {
        if !self.is_primary {
            log::debug!("XWayland instance is not primary!");
            return Default::default();
        }
        let Some(primary) = self.primary.as_ref() else {
            return Default::default();
        };
        let focused = match primary.overlay_focused() {
            Ok(value) => value,
            Err(e) => {
                log::debug!("Failed to get overlay focused: {e:?}");
                Default::default()
            }
        };
        self.overlay_focused = focused;
        self.overlay_focused
    }

    /// The current Gamescope FPS limit
    #[func]
    fn get_fps_limit(&mut self) -> u32 {
        if !self.is_primary {
            log::debug!("XWayland instance is not primary!");
            return Default::default();
        }
        let Some(primary) = self.primary.as_ref() else {
            return Default::default();
        };
        let value = match primary.fps_limit() {
            Ok(value) => value,
            Err(e) => {
                log::debug!("Failed to get fps limit: {e:?}");
                return Default::default();
            }
        };

        self.fps_limit = value;
        self.fps_limit
    }

    /// Sets the current Gamescope FPS limit
    #[func]
    fn set_fps_limit(&mut self, fps: u32) {
        if !self.is_primary {
            log::debug!("XWayland instance is not primary!");
            return;
        }
        let Some(primary) = self.primary.as_ref() else {
            return;
        };
        if let Err(e) = primary.set_fps_limit(fps) {
            log::debug!("Failed to set FPS limit to {fps}: {e:?}");
        }
        self.fps_limit = fps;
    }

    /// The Gamescope blur mode (0 - off, 1 - cond, 2 - always)
    #[func]
    fn get_blur_mode(&mut self) -> u32 {
        if !self.is_primary {
            log::debug!("XWayland instance is not primary!");
            return Default::default();
        }
        let Some(primary) = self.primary.as_ref() else {
            return Default::default();
        };
        let value = match primary.blur_mode() {
            Ok(value) => value,
            Err(e) => {
                log::debug!("Failed to get blur mode: {e:?}");
                return Default::default();
            }
        };

        self.blur_mode = value;
        self.blur_mode
    }

    /// Sets the Gamescope blur mode
    #[func]
    fn set_blur_mode(&mut self, mode: u32) {
        if !self.is_primary {
            log::debug!("XWayland instance is not primary!");
            return;
        }
        let Some(primary) = self.primary.as_ref() else {
            return;
        };
        if let Err(e) = primary.set_blur_mode(mode) {
            log::debug!("Failed to set blur mode to: {mode}: {e:?}");
        }
        self.blur_mode = mode;
    }

    /// The blur radius size
    #[func]
    fn get_blur_radius(&mut self) -> u32 {
        if !self.is_primary {
            log::debug!("XWayland instance is not primary!");
            return Default::default();
        }
        let Some(primary) = self.primary.as_ref() else {
            return Default::default();
        };
        let value = match primary.blur_radius() {
            Ok(value) => value,
            Err(e) => {
                log::debug!("Failed to get blur radius: {e:?}");
                return Default::default();
            }
        };

        self.blur_radius = value;
        self.blur_radius
    }

    /// Sets the blur radius size
    #[func]
    fn set_blur_radius(&mut self, radius: u32) {
        if !self.is_primary {
            log::debug!("XWayland instance is not primary!");
            return;
        }
        let Some(primary) = self.primary.as_ref() else {
            return;
        };
        if let Err(e) = primary.set_blur_radius(radius) {
            log::debug!("Failed to set blur radius to: {radius}: {e:?}");
        }
        self.blur_radius = radius;
    }

    /// Whether or not Gamescope should be allowed to screen tear
    #[func]
    fn get_allow_tearing(&mut self) -> bool {
        if !self.is_primary {
            log::debug!("XWayland instance is not primary!");
            return Default::default();
        }
        let Some(primary) = self.primary.as_ref() else {
            return Default::default();
        };
        let value = match primary.allow_tearing() {
            Ok(value) => value,
            Err(e) => {
                log::debug!("Failed to get allow tearing: {e:?}");
                return Default::default();
            }
        };

        self.allow_tearing = value;
        self.allow_tearing
    }

    /// Sets whether or not Gamescope should be allowed to screen tear
    #[func]
    fn set_allow_tearing(&mut self, allow: bool) {
        if !self.is_primary {
            log::debug!("XWayland instance is not primary!");
            return;
        }
        let Some(primary) = self.primary.as_ref() else {
            return;
        };
        if let Err(e) = primary.set_allow_tearing(allow) {
            log::debug!("Failed to set allow tearing to: {allow}: {e:?}");
        }
        self.allow_tearing = allow;
    }

    /// Returns true if the window with the given window ID exists in focusable apps
    #[func]
    fn is_focusable_app(&self, window_id: u32) -> bool {
        if !self.is_primary {
            log::debug!("XWayland instance is not primary!");
            return Default::default();
        }
        let Some(primary) = self.primary.as_ref() else {
            return Default::default();
        };
        match primary.is_focusable_app(window_id) {
            Ok(is_focusable) => is_focusable,
            Err(e) => {
                log::debug!("Failed to check if window '{window_id}' is focusable app: {e:?}");
                Default::default()
            }
        }
    }

    /// Sets the given window as the main launcher app. This will set an X window
    /// property called STEAM_GAME to 769 (Steam), which will make Gamescope
    /// treat the window as the main overlay.
    #[func]
    fn set_main_app(&self, window_id: u32) -> i32 {
        if !self.is_primary {
            log::debug!("XWayland instance is not primary!");
            return Default::default();
        }
        let Some(primary) = self.primary.as_ref() else {
            return -1;
        };
        if let Err(e) = primary.set_main_app(window_id) {
            log::debug!("Failed to set window '{window_id}' as main app: {e:?}");
            return -1;
        }
        0
    }

    /// Set the given window as the primary overlay input focus. This should be set to
    /// "1" whenever the overlay wants to intercept input from a game.
    #[func]
    fn set_input_focus(&self, window_id: u32, value: u32) -> i32 {
        if !self.is_primary {
            log::debug!("XWayland instance is not primary!");
            return Default::default();
        }
        let Some(primary) = self.primary.as_ref() else {
            return -1;
        };
        if let Err(e) = primary.set_input_focus(window_id, value) {
            log::debug!("Failed to set input focus on '{window_id}' to '{value}': {e:?}");
            return -1;
        }
        0
    }

    /// Set the input focus and overlay atoms for the given window in a single
    /// daemon request, so a toggle can never be split across two writes.
    #[func]
    fn set_window_state(&self, window_id: u32, input_focus: u32, overlay: u32) -> i32 {
        if !self.is_primary {
            log::debug!("XWayland instance is not primary!");
            return Default::default();
        }
        let Some(primary) = self.primary.as_ref() else {
            return -1;
        };
        if let Err(e) = primary.set_window_state(window_id, input_focus, overlay) {
            log::debug!("Failed to set window state for '{window_id}': {e:?}");
            return -1;
        }
        0
    }

    /// Get the overlay status for the given window
    #[func]
    fn get_overlay(&self, window_id: u32) -> u32 {
        if !self.is_primary {
            log::debug!("XWayland instance is not primary!");
            return Default::default();
        }
        let Some(primary) = self.primary.as_ref() else {
            return 0;
        };
        match primary.get_overlay(window_id) {
            Ok(value) => value,
            Err(e) => {
                log::debug!("Failed to get overlay status for window '{window_id}': {e:?}");
                0
            }
        }
    }

    /// Set the given window as the main overlay window
    #[func]
    fn set_overlay(&self, window_id: u32, value: u32) -> i32 {
        if !self.is_primary {
            log::debug!("XWayland instance is not primary!");
            return Default::default();
        }
        let Some(primary) = self.primary.as_ref() else {
            return -1;
        };
        if let Err(e) = primary.set_overlay(window_id, value) {
            log::debug!("Failed to set overlay on '{window_id}' to '{value}': {e:?}");
            return -1;
        }
        0
    }

    /// Set the given window as a notification. This should be set to "1" when some
    /// UI wants to be shown but not intercept input.
    #[func]
    fn set_notification(&self, window_id: u32, value: u32) -> i32 {
        if !self.is_primary {
            log::debug!("XWayland instance is not primary!");
            return Default::default();
        }
        let Some(primary) = self.primary.as_ref() else {
            return -1;
        };
        if let Err(e) = primary.set_notification(window_id, value) {
            log::debug!("Failed to set notification on '{window_id}' to '{value}': {e:?}");
            return -1;
        }
        0
    }

    /// Set the given window as an external overlay window
    #[func]
    fn set_external_overlay(&self, window_id: u32, value: u32) -> i32 {
        if !self.is_primary {
            log::debug!("XWayland instance is not primary!");
            return Default::default();
        }
        let Some(primary) = self.primary.as_ref() else {
            return -1;
        };
        if let Err(e) = primary.set_external_overlay(window_id, value) {
            log::debug!("Failed to set external overlay on '{window_id}' to '{value}': {e:?}");
            return -1;
        }
        0
    }

    /// Returns the currently set manual focus
    #[func]
    fn get_baselayer_window(&mut self) -> u32 {
        if !self.is_primary {
            log::debug!("XWayland instance is not primary!");
            return Default::default();
        }
        let Some(primary) = self.primary.as_ref() else {
            return Default::default();
        };
        let value = match primary.get_baselayer_window() {
            Ok(value) => value,
            Err(e) => {
                log::debug!("Failed to get baselayer window: {e:?}");
                return Default::default();
            }
        };

        self.baselayer_window = value;
        self.baselayer_window
    }

    /// Focuses the given window
    #[func]
    fn set_baselayer_window(&mut self, window_id: u32) {
        if !self.is_primary {
            log::debug!("XWayland instance is not primary!");
            return;
        }
        let Some(primary) = self.primary.as_ref() else {
            return;
        };
        if let Err(e) = primary.set_baselayer_window(window_id) {
            log::debug!("Failed to set baselayer window to {window_id}: {e:?}");
        }
        self.baselayer_window = window_id;
    }

    /// Removes the baselayer property to un-focus windows
    #[func]
    fn remove_baselayer_window(&mut self) {
        let Some(primary) = self.primary.as_ref() else {
            return;
        };
        if let Err(e) = primary.remove_baselayer_window() {
            log::debug!("Failed to remove baselayer window: {e:?}");
        }
        self.baselayer_window = 0;
    }

    /// Returns the app id of the currently manually focused app
    #[func]
    fn get_baselayer_app(&mut self) -> u32 {
        if !self.is_primary {
            log::debug!("XWayland instance is not primary!");
            return Default::default();
        }
        let Some(primary) = self.primary.as_ref() else {
            return Default::default();
        };
        let value = match primary.get_baselayer_app_id() {
            Ok(value) => value,
            Err(e) => {
                log::debug!("Failed to get baselayer app id: {e:?}");
                return Default::default();
            }
        };

        self.baselayer_app = value;
        self.baselayer_app
    }

    /// Focuses the app with the given app id
    #[func]
    fn set_baselayer_app(&mut self, app_id: u32) {
        if !self.is_primary {
            log::debug!("XWayland instance is not primary!");
            return;
        }
        let Some(primary) = self.primary.as_ref() else {
            return;
        };
        if let Err(e) = primary.set_baselayer_app_id(app_id) {
            log::debug!("Failed to set baselayer app id to {app_id}: {e:?}");
        }
        self.baselayer_app = app_id;
    }

    /// Removes the baselayer property to un-focus apps
    #[func]
    fn remove_baselayer_app(&mut self) {
        let Some(primary) = self.primary.as_ref() else {
            return;
        };
        if let Err(e) = primary.remove_baselayer_app_id() {
            log::debug!("Failed to remove baselayer app: {e:?}");
        }
        self.baselayer_app = 0;
        self.baselayer_apps = Default::default();
    }

    /// Returns the app id(s) of the currently manually focused app
    #[func]
    fn get_baselayer_apps(&mut self) -> PackedInt64Array {
        let Some(primary) = self.primary.as_ref() else {
            log::debug!("XWayland instance is not primary!");
            return Default::default();
        };
        let app_ids = match primary.get_baselayer_app_ids() {
            Ok(value) => value,
            Err(e) => {
                log::debug!("Failed to get baselayer app ids: {e:?}");
                return Default::default();
            }
        };
        let app_ids: Vec<i64> = app_ids.into_iter().map(|v| v as i64).collect();
        self.baselayer_apps = app_ids.into();
        self.baselayer_apps.clone()
    }

    /// Focuses the app with the given app id(s)
    #[func]
    fn set_baselayer_apps(&mut self, app_ids: PackedInt64Array) {
        let Some(primary) = self.primary.as_ref() else {
            log::debug!("XWayland instance is not primary!");
            return;
        };
        let ids = app_ids.to_vec().iter().map(|v| *v as u32).collect();
        if let Err(e) = primary.set_baselayer_app_ids(ids) {
            log::debug!("Failed to set baselayer app ids to {app_ids:?}: {e:?}");
        }
        self.baselayer_apps = app_ids;
    }

    /// Request a screenshot from Gamescope
    #[func]
    fn request_screenshot(&self) {
        if !self.is_primary {
            log::debug!("XWayland instance is not primary!");
            return;
        }
        let Some(primary) = self.primary.as_ref() else {
            return;
        };
        if let Err(e) = primary.request_screenshot() {
            log::debug!("Failed to request screenshot: {e:?}");
        }
    }

    /// Dispatches signals, called by [GamescopeInstance]
    pub fn process(&mut self) {
        // Drain all messages from the channel to process them
        loop {
            let signal = match self.rx.try_recv() {
                Ok(value) => value,
                Err(e) => match e {
                    TryRecvError::Empty => break,
                    TryRecvError::Disconnected => {
                        log::debug!("Backend thread is not running!");
                        return;
                    }
                },
            };
            self.process_signal(signal);
        }
    }

    /// Process and dispatch the given signal
    fn process_signal(&mut self, signal: Signal) {
        match signal {
            Signal::Reconnected => {
                log::debug!("gamescope-dbus connection re-established");
                self.reconnect();
                // The new daemon has no window subscriptions of its own, so
                // consumers must re-scan and re-watch everything they track.
                self.base_mut().emit_signal("reconnected", &[]);
            }
            Signal::WindowCreated { window_id } => {
                self.base_mut()
                    .emit_signal("window_created", &[window_id.to_variant()]);
            }
            Signal::WindowDestroyed { window_id } => {
                self.base_mut()
                    .emit_signal("window_destroyed", &[window_id.to_variant()]);
            }
            Signal::WindowPropertyChanged {
                window_id,
                property,
            } => {
                self.base_mut().emit_signal(
                    "window_property_updated",
                    &[window_id.to_variant(), property.to_godot().to_variant()],
                );
            }
            Signal::WindowChildCreated { parent, child } => {
                self.base_mut().emit_signal(
                    "window_child_created",
                    &[parent.to_variant(), child.to_variant()],
                );
            }
            Signal::PropertyChanged { property } => match property.as_str() {
                "FocusedApp" => {
                    let from = self.focused_app;
                    let to = self.get_focused_app();
                    self.base_mut()
                        .emit_signal("focused_app_updated", &[from.to_variant(), to.to_variant()]);
                }
                "FocusedAppGfx" => {
                    let from = self.focused_app_gfx;
                    let to = self.get_focused_app_gfx();
                    self.base_mut().emit_signal(
                        "focused_app_gfx_updated",
                        &[from.to_variant(), to.to_variant()],
                    );
                }
                "FocusableApps" => {
                    let from = self.focusable_apps.clone();
                    let to = self.get_focusable_apps();
                    self.base_mut().emit_signal(
                        "focusable_apps_updated",
                        &[from.to_variant(), to.to_variant()],
                    );
                }
                "FocusedWindow" => {
                    let from = self.focused_window;
                    let to = self.get_focused_window();
                    self.base_mut().emit_signal(
                        "focused_window_updated",
                        &[from.to_variant(), to.to_variant()],
                    );
                }
                "FocusableWindows" => {
                    let from = self.focusable_windows.clone();
                    let to = self.get_focusable_windows();
                    self.base_mut().emit_signal(
                        "focusable_windows_updated",
                        &[from.to_variant(), to.to_variant()],
                    );
                }
                "BaselayerWindow" => {
                    let from = self.baselayer_window;
                    let to = self.get_baselayer_window();
                    self.base_mut().emit_signal(
                        "baselayer_window_updated",
                        &[from.to_variant(), to.to_variant()],
                    );
                }
                "BaselayerAppId" => {
                    let from = self.baselayer_app;
                    let to = self.get_baselayer_app();
                    self.base_mut().emit_signal(
                        "baselayer_app_updated",
                        &[from.to_variant(), to.to_variant()],
                    );
                }
                _ => {
                    // Unknown prop changed
                }
            },
        }
    }
}

#[godot_api]
impl IResource for GamescopeDBusXWayland {
    fn to_string(&self) -> GString {
        format!("<GamescopeDBusXWayland#{}>", self.name)
            .as_str()
            .into()
    }
}

/// Builds the blocking proxies for the display at the given object path.
fn build_proxies(
    conn: &blocking::Connection,
    path: String,
) -> (
    Option<XWaylandProxyBlocking<'static>>,
    Option<PrimaryProxyBlocking<'static>>,
    bool,
    u32,
) {
    let xwayland = XWaylandProxyBlocking::builder(conn)
        .path(path.clone())
        .ok()
        .and_then(|builder| builder.build().ok());
    let is_primary = xwayland
        .as_ref()
        .and_then(|proxy| proxy.primary().ok())
        .unwrap_or_default();
    let root_window_id = xwayland
        .as_ref()
        .and_then(|proxy| proxy.root_window_id().ok())
        .unwrap_or_default();
    let primary = if is_primary {
        PrimaryProxyBlocking::builder(conn)
            .path(path)
            .ok()
            .and_then(|builder| builder.build().ok())
    } else {
        None
    };
    (xwayland, primary, is_primary, root_window_id)
}

/// Returns the D-Bus object path of the XWayland display with the given name
fn find_object_path_blocking(conn: &blocking::Connection, name: &str) -> Option<String> {
    for index in 0..MAX_DISPLAYS {
        let path = format!("{OBJECT_PATH_PREFIX}{index}");
        let Some(proxy) = XWaylandProxyBlocking::builder(conn)
            .path(path.clone())
            .ok()
            .and_then(|builder| builder.build().ok())
        else {
            continue;
        };
        if proxy.name().map(|display| display == name).unwrap_or(false) {
            return Some(path);
        }
    }

    None
}

/// Returns the D-Bus object path of the XWayland display with the given name
async fn find_object_path(conn: &zbus::Connection, name: &str) -> Option<String> {
    for index in 0..MAX_DISPLAYS {
        let path = format!("{OBJECT_PATH_PREFIX}{index}");
        let Ok(builder) = XWaylandProxy::builder(conn).path(path.clone()) else {
            continue;
        };
        let Ok(proxy) = builder.build().await else {
            continue;
        };
        if proxy
            .name()
            .await
            .map(|display| display == name)
            .unwrap_or(false)
        {
            return Some(path);
        }
    }

    None
}

/// Runs signal listeners for the display with the given name in Tokio and
/// sends them over the given channel so they can be processed during each
/// engine frame.
async fn run(tx: Sender<Signal>, name: String) -> Result<(), RunError> {
    // Establish a connection to the session bus
    let conn = get_dbus_session().await?;

    // Tell the Godot side to rebuild proxies when the bus name changes.
    // shortcut: assumes the display keeps its object path across restarts.
    let dbus = zbus::fdo::DBusProxy::builder(&conn).build().await?;
    let signals_tx = tx.clone();
    RUNTIME.spawn(async move {
        let Ok(mut owner_changed) = dbus.receive_name_owner_changed().await else {
            log::debug!(
                "Failed to listen for NameOwnerChanged; daemon restarts will not reconnect"
            );
            return;
        };
        while let Some(event) = owner_changed.next().await {
            let Ok(args) = event.args() else { continue };
            if args.name().as_str() != DBUS_SERVICE {
                continue;
            }
            if signals_tx.send(Signal::Reconnected).is_err() {
                break;
            }
        }
    });

    // Wait for the gamescope-dbus service to publish this display
    let path = loop {
        if let Some(path) = find_object_path(&conn, &name).await {
            break path;
        }
        tokio::time::sleep(Duration::from_secs(2)).await;
    };

    // Let the Godot side build proxies now that the display exists.
    if tx.send(Signal::Reconnected).is_err() {
        return Ok(());
    }

    let xwayland = XWaylandProxy::builder(&conn)
        .path(path.clone())?
        .build()
        .await?;

    let signals_tx = tx.clone();
    let mut lifecycle = xwayland.receive_window_lifecycle().await?;
    RUNTIME.spawn(async move {
        while let Some(event) = lifecycle.next().await {
            let Ok(args) = event.args() else {
                continue;
            };
            let signal = match args.event.as_str() {
                "Created" => Signal::WindowCreated {
                    window_id: args.window_id,
                },
                "Destroyed" => Signal::WindowDestroyed {
                    window_id: args.window_id,
                },
                _ => continue,
            };
            if signals_tx.send(signal).is_err() {
                break;
            }
        }
    });

    let signals_tx = tx.clone();
    let mut property_changed = xwayland.receive_window_property_changed().await?;
    RUNTIME.spawn(async move {
        while let Some(event) = property_changed.next().await {
            let Ok(args) = event.args() else {
                continue;
            };
            let signal = Signal::WindowPropertyChanged {
                window_id: args.window,
                property: args.prop.to_string(),
            };
            if signals_tx.send(signal).is_err() {
                break;
            }
        }
    });

    let signals_tx = tx.clone();
    let mut child_created = xwayland.receive_window_child_created().await?;
    RUNTIME.spawn(async move {
        while let Some(event) = child_created.next().await {
            let Ok(args) = event.args() else {
                continue;
            };
            let signal = Signal::WindowChildCreated {
                parent: args.parent,
                child: args.child,
            };
            if signals_tx.send(signal).is_err() {
                break;
            }
        }
    });

    // The Primary interface is only published on the primary display
    if !xwayland.primary().await.unwrap_or_default() {
        return Ok(());
    }
    let primary = PrimaryProxy::builder(&conn).path(path)?.build().await?;

    // Property changes on the Primary interface map 1:1 onto GDScript signals
    let signals_tx = tx.clone();
    let mut focused_app = primary.receive_focused_app_changed().await;
    RUNTIME.spawn(async move {
        while focused_app.next().await.is_some() {
            let signal = Signal::PropertyChanged {
                property: "FocusedApp".into(),
            };
            if signals_tx.send(signal).is_err() {
                break;
            }
        }
    });

    let signals_tx = tx.clone();
    let mut focused_app_gfx = primary.receive_focused_app_gfx_changed().await;
    RUNTIME.spawn(async move {
        while focused_app_gfx.next().await.is_some() {
            let signal = Signal::PropertyChanged {
                property: "FocusedAppGfx".into(),
            };
            if signals_tx.send(signal).is_err() {
                break;
            }
        }
    });

    let signals_tx = tx.clone();
    let mut focusable_apps = primary.receive_focusable_apps_changed().await;
    RUNTIME.spawn(async move {
        while focusable_apps.next().await.is_some() {
            let signal = Signal::PropertyChanged {
                property: "FocusableApps".into(),
            };
            if signals_tx.send(signal).is_err() {
                break;
            }
        }
    });

    let signals_tx = tx.clone();
    let mut focused_window = primary.receive_focused_window_changed().await;
    RUNTIME.spawn(async move {
        while focused_window.next().await.is_some() {
            let signal = Signal::PropertyChanged {
                property: "FocusedWindow".into(),
            };
            if signals_tx.send(signal).is_err() {
                break;
            }
        }
    });

    let signals_tx = tx.clone();
    let mut focusable_windows = primary.receive_focusable_windows_changed().await;
    RUNTIME.spawn(async move {
        while focusable_windows.next().await.is_some() {
            let signal = Signal::PropertyChanged {
                property: "FocusableWindows".into(),
            };
            if signals_tx.send(signal).is_err() {
                break;
            }
        }
    });

    // Baselayer changes arrive as manual signals, not property changes
    let signals_tx = tx.clone();
    let mut baselayer_window = primary.receive_baselayer_window_updated().await?;
    RUNTIME.spawn(async move {
        while baselayer_window.next().await.is_some() {
            let signal = Signal::PropertyChanged {
                property: "BaselayerWindow".into(),
            };
            if signals_tx.send(signal).is_err() {
                break;
            }
        }
    });

    let signals_tx = tx;
    let mut baselayer_app = primary.receive_baselayer_app_id_updated().await?;
    RUNTIME.spawn(async move {
        while baselayer_app.next().await.is_some() {
            let signal = Signal::PropertyChanged {
                property: "BaselayerAppId".into(),
            };
            if signals_tx.send(signal).is_err() {
                break;
            }
        }
    });

    Ok(())
}
