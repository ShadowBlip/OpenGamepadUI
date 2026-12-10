use zbus::fdo::ObjectManagerProxy;
use zbus::names::BusName;
use zbus::zvariant::ObjectPath;
use zbus::{interface, Connection};

use crate::dbus::bluez::agent_manager1::AgentManager1Proxy;

use super::BLUEZ_BUS;

/// DBus path the pairing agent object is exported on
const AGENT_PATH: &str = "/org/opengamepadui/bluetooth/agent";

/// Bluez pairing agent (org.bluez.Agent1) that answers every pairing
/// request without user interaction: PIN code prompts get "000000",
/// passkeys and authorization requests are auto-confirmed. Gamepads and
/// headsets have no display or keypad of their own, so there is nothing the
/// user could read or type here anyway.
pub struct PairingAgent;

#[interface(name = "org.bluez.Agent1")]
impl PairingAgent {
    async fn request_pin_code(&self, device: ObjectPath<'_>) -> zbus::fdo::Result<String> {
        log::info!("Bluetooth pairing: sending default PIN code to {device}");
        Ok("000000".to_string())
    }

    async fn request_passkey(&self, _device: ObjectPath<'_>) -> zbus::fdo::Result<u32> {
        Ok(0)
    }

    async fn request_confirmation(
        &self,
        device: ObjectPath<'_>,
        passkey: u32,
    ) -> zbus::fdo::Result<()> {
        log::info!("Bluetooth pairing: auto-confirmed passkey {passkey:06} for {device}");
        Ok(())
    }

    async fn display_pin_code(&self, device: ObjectPath<'_>, pin: String) -> zbus::fdo::Result<()> {
        log::info!("Bluetooth pairing: {device} displays PIN code {pin}");
        Ok(())
    }

    async fn display_passkey(
        &self,
        device: ObjectPath<'_>,
        passkey: u32,
        _entered: u16,
    ) -> zbus::fdo::Result<()> {
        log::info!("Bluetooth pairing: {device} displays passkey {passkey:06}");
        Ok(())
    }

    async fn request_authorization(&self, device: ObjectPath<'_>) -> zbus::fdo::Result<()> {
        log::info!("Bluetooth pairing: auto-authorized pairing with {device}");
        Ok(())
    }

    async fn authorize_service(
        &self,
        device: ObjectPath<'_>,
        service: String,
    ) -> zbus::fdo::Result<()> {
        log::info!("Bluetooth pairing: auto-authorized service {service} on {device}");
        Ok(())
    }

    fn release(&self) {}

    async fn cancel(&self) {}
}

/// Export the pairing agent object on the system bus. Must be called once
/// before [register_pairing_agent].
pub async fn export_pairing_agent(conn: &Connection) -> zbus::Result<()> {
    conn.object_server().at(AGENT_PATH, PairingAgent).await?;
    Ok(())
}

/// Register the exported agent and claim the default agent role so bluez
/// routes pairing requests to it. Safe to call in a loop: an already-active
/// registration answers AlreadyExists, and after a bluez restart the first
/// successful call takes the role again.
pub async fn register_pairing_agent(conn: &Connection) -> Result<(), String> {
    let agent_path = ObjectPath::try_from(AGENT_PATH).map_err(|e| e.to_string())?;
    let bus = BusName::from_static_str(BLUEZ_BUS).map_err(|e| e.to_string())?;
    let object_manager = ObjectManagerProxy::builder(conn)
        .destination(bus)
        .and_then(|builder| builder.path("/"))
        .map_err(|e| e.to_string())?
        .build()
        .await
        .map_err(|e| e.to_string())?;
    let objects = object_manager
        .get_managed_objects()
        .await
        .map_err(|e| e.to_string())?;

    // Bluez >= 5.81 exposes AgentManager1 once at the manager root, older
    // releases expose it on each adapter. Try every location and succeed if
    // any of them accepts the agent.
    let mut manager_paths: Vec<String> = vec!["/org/bluez".to_string()];
    manager_paths.extend(
        objects
            .iter()
            .filter(|(_, ifaces)| {
                ifaces
                    .keys()
                    .any(|iface| iface.as_str() == "org.bluez.Adapter1")
            })
            .map(|(path, _)| path.to_string()),
    );

    let mut last_error = "No bluetooth agent manager found".to_string();
    for path in manager_paths {
        let result = register_at_manager(conn, path.as_str(), agent_path.clone()).await;
        if result.is_ok() {
            return Ok(());
        }
        last_error = result.unwrap_err();
    }
    Err(last_error)
}

/// Register with the AgentManager1 exposed at the given path
async fn register_at_manager(
    conn: &Connection,
    path: &str,
    agent_path: ObjectPath<'static>,
) -> Result<(), String> {
    let manager = AgentManager1Proxy::builder(conn)
        .path(path)
        .map_err(|e| e.to_string())?
        .build()
        .await
        .map_err(|e| e.to_string())?;

    // Repeated RegisterAgent calls are expected from the recovery loop
    if let Err(e) = manager
        .register_agent(agent_path.clone(), "KeyboardDisplay")
        .await
    {
        if !e.to_string().contains("AlreadyExists") {
            return Err(e.to_string());
        }
    }

    // Re-request the default role on every pass: another agent (e.g. the
    // desktop bluetooth applet) may have claimed it since the last time.
    manager
        .request_default_agent(agent_path)
        .await
        .map_err(|e| e.to_string())
}
