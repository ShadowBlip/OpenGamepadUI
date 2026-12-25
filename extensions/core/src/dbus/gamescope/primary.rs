//! # D-Bus interface proxy for: `org.shadowblip.Gamescope.XWayland.Primary`
//!
//! Adapted from `zbus-xmlgen` output and the gamescope-dbus daemon
//! implementation. Exposed only on the primary display's object path
//! (`/org/shadowblip/Gamescope/XWayland{N}`), so no default path is set.
use zbus::proxy;

#[proxy(
    interface = "org.shadowblip.Gamescope.XWayland.Primary",
    default_service = "org.shadowblip.Gamescope",
    assume_defaults = true
)]
pub trait Primary {
    /// BaselayerAppIdUpdated signal
    #[zbus(signal)]
    fn baselayer_app_id_updated(&self) -> zbus::Result<()>;

    /// BaselayerWindowUpdated signal
    #[zbus(signal)]
    fn baselayer_window_updated(&self) -> zbus::Result<()>;

    /// WindowCreated signal (deprecated by the daemon in favor of the
    /// `org.shadowblip.Gamescope.XWayland` WindowLifecycle signal)
    #[zbus(signal)]
    fn window_created(&self, window_id: u32) -> zbus::Result<()>;

    /// IsFocusableApp method
    fn is_focusable_app(&self, window_id: u32) -> zbus::Result<bool>;

    /// SetMainApp method
    fn set_main_app(&self, window_id: u32) -> zbus::Result<()>;

    /// SetInputFocus method
    fn set_input_focus(&self, window_id: u32, value: u32) -> zbus::Result<()>;

    /// GetOverlay method
    fn get_overlay(&self, window_id: u32) -> zbus::Result<u32>;

    /// SetOverlay method
    fn set_overlay(&self, window_id: u32, value: u32) -> zbus::Result<()>;

    /// SetWindowState method
    fn set_window_state(&self, window_id: u32, input_focus: u32, overlay: u32) -> zbus::Result<()>;

    /// GetInputCounter method
    fn get_input_counter(&self) -> zbus::Result<u32>;

    /// GetNotification method
    fn get_notification(&self, window_id: u32) -> zbus::Result<u32>;

    /// SetNotification method
    fn set_notification(&self, window_id: u32, value: u32) -> zbus::Result<()>;

    /// SetExternalOverlay method
    fn set_external_overlay(&self, window_id: u32, value: u32) -> zbus::Result<()>;

    /// GetBaselayerAppId method
    fn get_baselayer_app_id(&self) -> zbus::Result<u32>;

    /// SetBaselayerAppId method
    fn set_baselayer_app_id(&self, app_id: u32) -> zbus::Result<()>;

    /// RemoveBaselayerAppId method
    fn remove_baselayer_app_id(&self) -> zbus::Result<()>;

    /// GetBaselayerAppIds method
    fn get_baselayer_app_ids(&self) -> zbus::Result<Vec<u32>>;

    /// SetBaselayerAppIds method
    fn set_baselayer_app_ids(&self, app_ids: Vec<u32>) -> zbus::Result<()>;

    /// GetBaselayerWindow method
    fn get_baselayer_window(&self) -> zbus::Result<u32>;

    /// SetBaselayerWindow method
    fn set_baselayer_window(&self, window_id: u32) -> zbus::Result<()>;

    /// RemoveBaselayerWindow method
    fn remove_baselayer_window(&self) -> zbus::Result<()>;

    /// RequestScreenshot method
    fn request_screenshot(&self) -> zbus::Result<()>;

    /// SetModeControl method (present in the daemon implementation, missing
    /// from the published D-Bus XML)
    fn set_mode_control(
        &self,
        xwayland_id: u32,
        width: u32,
        height: u32,
        super_res: u32,
    ) -> zbus::Result<()>;

    /// AllowTearing property
    #[zbus(property)]
    fn allow_tearing(&self) -> zbus::Result<bool>;
    #[zbus(property)]
    fn set_allow_tearing(&self, value: bool) -> zbus::Result<()>;

    /// BlurMode property
    #[zbus(property)]
    fn blur_mode(&self) -> zbus::Result<u32>;
    #[zbus(property)]
    fn set_blur_mode(&self, value: u32) -> zbus::Result<()>;

    /// BlurRadius property
    #[zbus(property)]
    fn blur_radius(&self) -> zbus::Result<u32>;
    #[zbus(property)]
    fn set_blur_radius(&self, value: u32) -> zbus::Result<()>;

    /// FocusableApps property
    #[zbus(property)]
    fn focusable_apps(&self) -> zbus::Result<Vec<u32>>;

    /// FocusableWindowNames property
    #[zbus(property)]
    fn focusable_window_names(&self) -> zbus::Result<Vec<String>>;

    /// FocusableWindows property
    #[zbus(property)]
    fn focusable_windows(&self) -> zbus::Result<Vec<u32>>;

    /// FocusedApp property
    #[zbus(property)]
    fn focused_app(&self) -> zbus::Result<u32>;

    /// FocusedAppGfx property
    #[zbus(property)]
    fn focused_app_gfx(&self) -> zbus::Result<u32>;

    /// FocusedWindow property
    #[zbus(property)]
    fn focused_window(&self) -> zbus::Result<u32>;

    /// FpsLimit property
    #[zbus(property)]
    fn fps_limit(&self) -> zbus::Result<u32>;
    #[zbus(property)]
    fn set_fps_limit(&self, value: u32) -> zbus::Result<()>;

    /// OverlayFocused property
    #[zbus(property)]
    fn overlay_focused(&self) -> zbus::Result<bool>;

    /// HdrSupported property
    #[zbus(property)]
    fn hdr_supported(&self) -> zbus::Result<bool>;

    /// HdrEnabled property (the daemon also exposes a setter, which the XML
    /// marks as read-only)
    #[zbus(property)]
    fn hdr_enabled(&self) -> zbus::Result<bool>;
    #[zbus(property)]
    fn set_hdr_enabled(&self, value: bool) -> zbus::Result<()>;

    /// IsDisplayExternal property
    #[zbus(property)]
    fn is_display_external(&self) -> zbus::Result<bool>;

    /// DisplayRefreshRate property
    #[zbus(property)]
    fn display_refresh_rate(&self) -> zbus::Result<u32>;

    /// VrrSupported property
    #[zbus(property)]
    fn vrr_supported(&self) -> zbus::Result<bool>;

    /// VrrEnabled property (the daemon also exposes a setter, which the XML
    /// marks as read-only)
    #[zbus(property)]
    fn vrr_enabled(&self) -> zbus::Result<bool>;
    #[zbus(property)]
    fn set_vrr_enabled(&self, value: bool) -> zbus::Result<()>;
}
