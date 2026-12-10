extends Control

var network_manager := load("res://core/systems/network/network_manager.tres") as NetworkManagerInstance

## Map of SSID to its row in the wireless network list.
var network_rows := {}
var connecting := false
var logger := Log.get_logger("NetworkMenu")

const NETWORK_ROW_SCENE := preload("res://core/ui/common/settings/wifi_network_row.tscn")

@onready var no_net_label := $%NoNetworkLabel
@onready var network_list := $%NetworkList as VBoxContainer
@onready var wireless_toggle := $%WirelessEnableToggle as Toggle
@onready var wifi_label := $%WifiLabel
@onready var password_button := $%WifiPasswordButton
@onready var cancel_button := $%WifiPasswordCancelButton
@onready var password_input := $%WifiPasswordTextInput
@onready var password_popup := $%PopupContainer
@onready var connection_status_text := $%ConnectionStatusText as SelectableText
@onready var ip_text := $%IPAddressText as SelectableText
@onready var mask_text := $%SubnetText as SelectableText
@onready var gateway_text := $%GatewayText as SelectableText

## What to invoke with the typed password once the popup is submitted, and
## the network the prompt belongs to (for restoring focus on cancel).
var _pending_password_callback := Callable()
var _pending_password_ssid := ""


# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	# Display label if no networking is available
	var on_networking_available := func():
		no_net_label.visible = not network_manager.is_running()
	network_manager.started.connect(on_networking_available)
	network_manager.stopped.connect(on_networking_available)
	on_networking_available.call()

	# Connect the wireless enable toggle
	var wireless_enabled := network_manager.wireless_enabled
	wireless_toggle.button_pressed = wireless_enabled
	wifi_label.visible = wireless_enabled
	network_list.visible = wireless_enabled
	var on_wireless_toggled := func(enabled: bool):
		network_manager.wireless_enabled = enabled
		wifi_label.visible = enabled
		network_list.visible = enabled
		if enabled:
			await get_tree().create_timer(4.0).timeout
			refresh_networks()
	wireless_toggle.toggled.connect(on_wireless_toggled)

	# Fill out the connection details
	var connection := network_manager.primary_connection
	_on_connection_changed(connection)
	network_manager.primary_connection_changed.connect(_on_connection_changed)

	# Connect visibility and password dialog signals
	visibility_changed.connect(_on_visible_changed)
	password_button.pressed.connect(_on_password_submitted)
	cancel_button.pressed.connect(_on_password_cancelled)

	# Configure the OSK with the password input box
	var password_context := password_input.keyboard_context as KeyboardContext
	var on_submit := func():
		password_button.pressed.emit()
	password_context.submitted.connect(on_submit)
	password_context.close_on_submit = true

	# Tapping the text field brings the OSK back up if it was dismissed
	password_input.line_edit.gui_input.connect(_on_password_field_clicked)


func _on_connection_changed(connection: NetworkActiveConnection) -> void:
	await get_tree().create_timer(3.0).timeout
	var status := "Not connected"
	var ip := "0.0.0.0"
	var prefix := "0"
	var gateway := "0.0.0.0"
	if connection and not connection.devices.is_empty():
		var device := connection.devices[0]
		var info := device.ip4_config
		if info and not info.addresses.is_empty():
			status = _connection_name(device)
			var address := info.addresses[0]
			if "address" in address:
				ip = address["address"]
			if "prefix" in address:
				prefix = str(address["prefix"])
			if not info.gateway.is_empty():
				gateway = info.gateway
	connection_status_text.text = status
	ip_text.text = ip
	mask_text.text = prefix
	gateway_text.text = gateway

	# The active network loses its Connect button, so redraw the list
	refresh_networks()


## Returns the name to show for the connected device: the SSID for wireless,
## a generic label otherwise.
func _connection_name(device: NetworkDevice) -> String:
	if device.wireless and device.wireless.active_access_point:
		return device.wireless.active_access_point.ssid
	return "Connected"


func _on_visible_changed() -> void:
	_on_connection_changed(network_manager.primary_connection)
	refresh_networks()
	_close_password_prompt()


## Invoked when one of a row's buttons is pressed. The row decides which
## action applies to its network's current state.
func _on_row_action(action: String, ssid: String) -> void:
	match action:
		"connect":
			_connect_to_network("", ssid)
		"disconnect":
			_disconnect_from_network(ssid)
		"forget":
			_forget_network(ssid)


## Takes the network down. The saved profile stays, so it can be joined again.
func _disconnect_from_network(ssid: String) -> void:
	var row := _row_for(ssid)
	var connection := network_manager.primary_connection
	if connection == null:
		if row:
			row.show_result("No active connection")
		return
	if row:
		row.set_busy("Disconnecting")
	network_manager.deactivate_connection(connection)
	# The primary_connection_changed handler usually refreshes the list;
	# refresh as a fallback so the row cannot stay stuck on Disconnecting.
	await get_tree().create_timer(4.0).timeout
	refresh_networks()


## Deletes the saved profile for a network, disconnecting first if it is the
## network in use.
func _forget_network(ssid: String) -> void:
	var row := _row_for(ssid)
	if network_manager.primary_connection and _active_ssid() == ssid:
		network_manager.deactivate_connection(network_manager.primary_connection)
	if network_manager.delete_wireless_connection(ssid):
		logger.info("Removed saved network " + ssid)
		refresh_networks()
		return
	if row:
		row.show_result("Failed to remove")


## Connects to the given wireless network, prompting for the password of a
## secured network first and retrying with it when NetworkManager rejects
## the initial attempt.
func _connect_to_network(password: String, ssid: String) -> void:
	if connecting:
		logger.info("Already trying to connect")
		return
	var device := _wifi_device()
	if device == null:
		return
	var access_point := _access_point_for_ssid(device, ssid)
	if access_point == null:
		return

	# Secured networks need a password before the connection attempt; the
	# prompt callback re-enters this function with it.
	if password == "" and _requires_password(access_point):
		_prompt_password(ssid, _connect_to_network.bind(ssid))
		return

	logger.info("Connecting to SSID: " + ssid)
	connecting = true
	var row := _row_for(ssid)
	access_point.connect(device, password)

	# Watch the device state until the attempt resolves. Blocking would
	# freeze the UI, so poll between short waits.
	for i in range(60):
		logger.info("Device state: " + str(device.state))
		match device.state:
			device.NM_DEVICE_STATE_ACTIVATED:
				logger.info("Successfully connected to " + ssid)
				connecting = false
				await refresh_networks()
				return
			device.NM_DEVICE_STATE_NEED_AUTH:
				logger.info("Authentication required")
				connecting = false
				if row:
					row.show_result("Authentication required")
				_prompt_password(ssid, _connect_to_network.bind(ssid))
				return
			device.NM_DEVICE_STATE_CONFIG:
				if row:
					row.set_busy("Connecting")
			device.NM_DEVICE_STATE_IP_CONFIG:
				if row:
					row.set_busy("Acquiring IP address")
			device.NM_DEVICE_STATE_DEACTIVATING:
				if row:
					row.set_busy("Deactivating connection")
			device.NM_DEVICE_STATE_DISCONNECTED:
				logger.info("Disconnected")
				connecting = false
				if row:
					row.show_result("Disconnected")
				return
			device.NM_DEVICE_STATE_FAILED:
				logger.info("Failed to connect")
				connecting = false
				if row:
					row.show_result("Failed to connect")
				return
		await get_tree().create_timer(0.5).timeout
		if not is_inside_tree():
			connecting = false
			return

	connecting = false
	logger.info("Timed out waiting to connect")
	if row:
		row.show_result("Failed to connect")


## Shows the password dialog with the on-screen keyboard up. The callback is
## invoked with the entered password when the dialog is submitted.
func _prompt_password(ssid: String, callback: Callable) -> void:
	_pending_password_ssid = ssid
	_pending_password_callback = callback
	password_input.text = ""
	password_popup.visible = true
	password_input.grab_focus.call_deferred()
	# The on-screen keyboard is the only text entry path without a physical
	# keyboard, so bring it up together with the dialog.
	password_input.keyboard.open(password_input.keyboard_context)


## Invoked when the password dialog is submitted by the button or the OSK
func _on_password_submitted() -> void:
	var callback := _pending_password_callback
	var password := password_input.text as String
	var row := network_rows.get(_pending_password_ssid) as WifiNetworkRow
	_close_password_prompt()
	if row:
		row.primary_button.grab_focus.call_deferred()
	if callback.is_valid():
		callback.call(password)


## Invoked when the password dialog is cancelled
func _on_password_cancelled() -> void:
	var row := network_rows.get(_pending_password_ssid) as WifiNetworkRow
	_close_password_prompt()
	if row:
		row.primary_button.grab_focus.call_deferred()


## Hides the password dialog and dismisses the on-screen keyboard
func _close_password_prompt() -> void:
	password_popup.visible = false
	password_input.text = ""
	password_input.keyboard.close()
	_pending_password_callback = Callable()
	_pending_password_ssid = ""


func _on_password_field_clicked(event: InputEvent) -> void:
	if not password_popup.visible:
		return
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		password_input.keyboard.open(password_input.keyboard_context)


## Refreshes the list of visible wifi networks
func refresh_networks() -> void:
	logger.info("Refreshing wifi networks")
	var device := _wifi_device()
	if device == null:
		return

	# Request a scan
	device.wireless.request_scan()
	await get_tree().create_timer(0.5).timeout
	if not is_inside_tree():
		return

	var active_ap := device.wireless.active_access_point
	var saved_ssids := network_manager.get_saved_wireless_ssids()
	var seen := []
	for ap in device.wireless.access_points:
		# Spread out the sync D-Bus fetching
		await get_tree().create_timer(0.1).timeout
		if not is_inside_tree():
			return

		var ssid := ap.ssid
		if ssid == "":
			continue
		seen.append(ssid)

		var row := network_rows.get(ssid) as WifiNetworkRow
		if row == null:
			row = NETWORK_ROW_SCENE.instantiate() as WifiNetworkRow
			row.action_pressed.connect(_on_row_action)
			network_list.add_child(row)
			network_rows[ssid] = row

		var connected := active_ap != null and active_ap.ssid == ssid
		row.set_network(ap, connected, saved_ssids.has(ssid))

	# Remove any rows for networks that are no longer visible
	for ssid in network_rows.keys():
		if ssid in seen:
			continue
		var row := network_rows[ssid] as WifiNetworkRow
		network_list.remove_child(row)
		network_rows.erase(ssid)


## Returns the SSID of the network currently joined, if any
func _active_ssid() -> String:
	var device := _wifi_device()
	if device and device.wireless and device.wireless.active_access_point:
		return device.wireless.active_access_point.ssid
	return ""


## Returns the first wireless network device, if any
func _wifi_device() -> NetworkDevice:
	var devices := network_manager.get_devices()
	var wifi_devices := devices.filter(func(device: NetworkDevice): return device.wireless != null)
	if wifi_devices.is_empty():
		logger.warn("No wifi devices found")
		return null
	return wifi_devices[0] as NetworkDevice


## Returns the access point broadcasting the given SSID, if any
func _access_point_for_ssid(device: NetworkDevice, ssid: String) -> NetworkAccessPoint:
	var matches := device.wireless.access_points.filter(func(ap: NetworkAccessPoint): return ap.ssid == ssid)
	if matches.is_empty():
		logger.warn("Unable to find access point with SSID: " + ssid)
		return null
	return matches[0] as NetworkAccessPoint


## Returns whether the access point is protected by a password
func _requires_password(access_point: NetworkAccessPoint) -> bool:
	return access_point.flags > access_point.NM_802_11_AP_SEC_NONE


## Returns the row showing the given network, if any
func _row_for(ssid: String) -> WifiNetworkRow:
	return network_rows.get(ssid) as WifiNetworkRow


# Intercept back input when the password dialog is open
func _input(event: InputEvent) -> void:
	if not visible:
		return
	if not password_popup.visible:
		return
	if not event.is_action("ogui_east"):
		return
	password_input.grab_focus.call_deferred()
	get_viewport().set_input_as_handled()
