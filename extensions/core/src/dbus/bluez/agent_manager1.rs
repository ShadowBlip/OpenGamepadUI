//! # D-Bus interface proxy for: `org.bluez.AgentManager1`
//!
//! This code was adapted from `zbus-xmlgen` `4.1.0` output from D-Bus
//! introspection data. Bluez >= 5.81 exposes this interface at /org/bluez;
//! older releases exposed it on each adapter (/org/bluez/hci0).
use zbus::proxy;
#[proxy(
    interface = "org.bluez.AgentManager1",
    default_service = "org.bluez",
    default_path = "/org/bluez"
)]
pub trait AgentManager1 {
    /// RegisterAgent method
    fn register_agent(
        &self,
        agent: zbus::zvariant::ObjectPath<'_>,
        capability: &str,
    ) -> zbus::Result<()>;

    /// RequestDefaultAgent method
    fn request_default_agent(&self, agent: zbus::zvariant::ObjectPath<'_>) -> zbus::Result<()>;

    /// UnregisterAgent method
    fn unregister_agent(&self, agent: zbus::zvariant::ObjectPath<'_>) -> zbus::Result<()>;

    /// SetDefaultCapability method
    fn set_default_capability(&self, capability: &str) -> zbus::Result<()>;
}
