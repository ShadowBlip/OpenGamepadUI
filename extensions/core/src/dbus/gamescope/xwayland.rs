//! # D-Bus interface proxy for: `org.shadowblip.Gamescope.XWayland`
//!
//! Adapted from `zbus-xmlgen` output and the gamescope-dbus daemon
//! implementation. The object path varies per display
//! (`/org/shadowblip/Gamescope/XWayland{N}`), so no default path is set.
use zbus::proxy;
use zbus::zvariant::OwnedStructure;

#[proxy(
    interface = "org.shadowblip.Gamescope.XWayland",
    default_service = "org.shadowblip.Gamescope",
    assume_defaults = true
)]
pub trait XWayland {
    /// WindowPropertyChanged signal
    #[zbus(signal)]
    fn window_property_changed(&self, window: u32, prop: String) -> zbus::Result<()>;

    /// WindowChildCreated signal
    #[zbus(signal)]
    fn window_child_created(&self, parent: u32, child: u32) -> zbus::Result<()>;

    /// WindowLifecycle signal. `event` is either "Created" or "Destroyed".
    #[zbus(signal)]
    fn window_lifecycle(&self, event: String, window_id: u32, is_primary: bool)
        -> zbus::Result<()>;

    /// WatchWindow method
    fn watch_window(&self, window_id: u32) -> zbus::Result<()>;

    /// UnwatchWindow method
    fn unwatch_window(&self, window_id: u32) -> zbus::Result<()>;

    /// GetPidsForWindow method
    fn get_pids_for_window(&self, window_id: u32) -> zbus::Result<Vec<u32>>;

    /// GetWindowsForPid method
    fn get_windows_for_pid(&self, pid: u32) -> zbus::Result<Vec<u32>>;

    /// GetWindowName method
    fn get_window_name(&self, window_id: u32) -> zbus::Result<String>;

    /// GetGeometryForWindow method. Returns a struct with the fields
    /// `width: u16, height: u16, x: i16, y: i16`.
    fn get_geometry_for_window(&self, window_id: u32) -> zbus::Result<OwnedStructure>;

    /// GetWindowChildren method
    fn get_window_children(&self, window_id: u32) -> zbus::Result<Vec<u32>>;

    /// GetAllWindows method
    fn get_all_windows(&self, window_id: u32) -> zbus::Result<Vec<u32>>;

    /// HasWindow method
    fn has_window(&self, window_id: u32) -> zbus::Result<bool>;

    /// HasInputFocus method
    fn has_input_focus(&self, window_id: u32) -> zbus::Result<bool>;

    /// GetExternalOverlay method
    fn get_external_overlay(&self, window_id: u32) -> zbus::Result<u32>;

    /// GetAppId method
    fn get_app_id(&self, window_id: u32) -> zbus::Result<u32>;

    /// SetAppId method
    fn set_app_id(&self, window_id: u32, app_id: u32) -> zbus::Result<()>;

    /// RemoveAppId method
    fn remove_app_id(&self, window_id: u32) -> zbus::Result<()>;

    /// HasAppId method
    fn has_app_id(&self, window_id: u32) -> zbus::Result<bool>;

    /// Name property
    #[zbus(property)]
    fn name(&self) -> zbus::Result<String>;

    /// Primary property
    #[zbus(property)]
    fn primary(&self) -> zbus::Result<bool>;

    /// RootWindowId property
    #[zbus(property)]
    fn root_window_id(&self) -> zbus::Result<u32>;

    /// WatchedWindows property
    #[zbus(property)]
    fn watched_windows(&self) -> zbus::Result<Vec<u32>>;
}
