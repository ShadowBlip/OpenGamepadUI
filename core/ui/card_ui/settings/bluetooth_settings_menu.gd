extends Control

## Reference to the bluetooth service instance
var bluetooth := load("res://core/systems/bluetooth/bluetooth_manager.tres") as BluezInstance
## List of discovered bluetooth adapters
var adapters := bluetooth.get_adapters() # TODO: allow choosing adapter
## Currently used bluetooth adapter
var adapter: BluetoothAdapter
## Map of DBus path of bluetooth device to its row in the device list.
## E.g. {"/org/bluez/hci0/dev_XX_XX_XX_XX_XX": <BluetoothDeviceRow>}
var device_rows := {}
var logger := Log.get_logger("BluetoothMenu")

const DEVICE_ROW_SCENE := preload("res://core/ui/card_ui/settings/bluetooth_device_row.tscn")

@onready var enabled_toggle := $%EnableToggle as Toggle
@onready var discover_toggle := $%DiscoverToggle as Toggle
@onready var device_list := $%DeviceList as VBoxContainer
@onready var container_avail := $%AvailableContainer as Control
@onready var container_unavail := $%UnavailableContainer as Control

## Device with a pairing attempt in flight, if any. The pairing_finished
## signal fires on the device, not the menu, so this identifies whose result
## is being handled.
var _pairing_device: BluetoothDevice = null

## Device with a connect attempt in flight, if any (see _pairing_device).
var _pending_connect: BluetoothDevice = null

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	# Configure menu when bluetooth starts up or stops
	bluetooth.started.connect(_on_bluetooth_started)
	bluetooth.stopped.connect(_on_bluetooth_stopped)

	# Configure the initial menu state
	if _supports_bluetooth():
		_on_bluetooth_started()
	else:
		_on_bluetooth_stopped()

	# Connect signals
	visibility_changed.connect(_on_visibility_changed)
	enabled_toggle.toggled.connect(_on_enable)
	discover_toggle.toggled.connect(_on_discover)


## Returns whether or not the bluez service is running and bluetooth adapters are found
func _supports_bluetooth() -> bool:
	if not bluetooth.is_running():
		return false
	if bluetooth.get_adapters().size() == 0:
		return false
	return true


## Invoked whenever the bluetooth service has started
func _on_bluetooth_started() -> void:
	logger.info("Bluetooth started")
	adapters = bluetooth.get_adapters()
	if not adapters.is_empty():
		adapter = adapters[0] as BluetoothAdapter

	# Listen for devices being added/removed
	if not bluetooth.device_added.is_connected(_on_device_added):
		bluetooth.device_added.connect(_on_device_added)
	if not bluetooth.device_removed.is_connected(_on_device_removed):
		bluetooth.device_removed.connect(_on_device_removed)

	# Set the initial toggled states
	if adapter:
		enabled_toggle.button_pressed = adapter.powered
		discover_toggle.button_pressed = adapter.discovering
	else:
		enabled_toggle.button_pressed = false
		discover_toggle.button_pressed = false

	# Perform initial device discovery
	var devices := bluetooth.get_discovered_devices()
	for device in devices:
		_on_device_added(device)

	_on_visibility_changed()


## Invoked whenever the bluetooth service has stopped
func _on_bluetooth_stopped() -> void:
	logger.info("Bluetooth stopped")
	adapters.clear()
	adapter = null
	for row in device_rows.values():
		device_list.remove_child(row)
	device_rows.clear()

	# Disconnect signals
	if bluetooth.device_added.is_connected(_on_device_added):
		bluetooth.device_added.disconnect(_on_device_added)
	if bluetooth.device_removed.is_connected(_on_device_removed):
		bluetooth.device_removed.disconnect(_on_device_removed)

	_on_visibility_changed()


## Invoked when the menu becomes visible
func _on_visibility_changed():
	if not is_visible_in_tree():
		# Disable discovery if not visible
		if adapter and discover_toggle.button_pressed:
			adapter.stop_discovery()
		return

	# Show/hide parts of the menu if bluetooth is available
	var supports_bluetooth := _supports_bluetooth()
	container_unavail.visible = not supports_bluetooth
	container_avail.visible = supports_bluetooth
	if not supports_bluetooth:
		return

	if adapter:
		enabled_toggle.button_pressed = adapter.powered
		discover_toggle.button_pressed = adapter.discovering


## Invoked when the enabled toggle is toggled
func _on_enable(toggled: bool) -> void:
	if not adapter:
		return
	adapter.powered = toggled


## Invoked when the discover toggle is toggled
func _on_discover(toggled: bool) -> void:
	if not adapter:
		logger.warn("No bluetooth adapter found to start discovery")
		return
	if toggled:
		adapter.start_discovery()
		return
	adapter.stop_discovery()


## Invoked when a button on a device row is pressed. The row decides which
## action applies to its device's current state.
func _on_row_action(action: String, device: BluetoothDevice) -> void:
	var row := _row_for_device(device)
	match action:
		"pair":
			# Unpaired devices need to be paired first; trusting and
			# connecting follow once pairing_finished reports success.
			logger.info("Pairing with " + device.address)
			if row:
				row.set_busy("Pairing")
			if not device.pairing_finished.is_connected(_on_pairing_finished):
				device.pairing_finished.connect(_on_pairing_finished)
			_pairing_device = device
			device.pair_async()
		"connect":
			if row:
				row.set_busy("Connecting")
			_connect_device(device)
		"disconnect":
			if row:
				row.set_busy("Disconnecting")
			device.disconnect_from()
		"forget":
			logger.info("Unpairing " + device.address)
			adapter.remove_device(device)


## Invoked when a new bluetooth device is discovered
func _on_device_added(device: BluetoothDevice) -> void:
	var address := device.address
	var dbus_path := device.dbus_path
	logger.debug("Discovered device:", address)

	# Skip this device if it already has a row
	if dbus_path in device_rows:
		return

	# Skip this device if it has no name
	if device.name == "":
		return

	# Create the row; assigning the device after it enters the tree lets
	# the row subscribe to updates and fill itself in.
	var row := DEVICE_ROW_SCENE.instantiate() as BluetoothDeviceRow
	row.action_pressed.connect(_on_row_action)
	device_list.add_child(row)
	row.device = device
	device_rows[dbus_path] = row


## Invoked whenever a bluetooth device has been removed
func _on_device_removed(dbus_path: String) -> void:
	if not dbus_path in device_rows:
		return
	var row := device_rows[dbus_path] as BluetoothDeviceRow
	device_list.remove_child(row)
	device_rows.erase(dbus_path)


## Starts a non-blocking connect and watches for its result. Blocking would
## freeze the whole UI: bluez can stall for a minute on devices that ignore
## HID setup.
func _connect_device(device: BluetoothDevice) -> void:
	if not device.connect_finished.is_connected(_on_connect_finished):
		device.connect_finished.connect(_on_connect_finished)
	_pending_connect = device
	device.connect_async()


## Invoked when an asynchronous connect attempt finishes (see BluetoothDevice)
func _on_connect_finished(success: bool, error: String) -> void:
	var device := _pending_connect
	_pending_connect = null
	if device == null or success:
		return
	logger.error("Connecting to %s failed: %s" % [device.address, error])
	var row := _row_for_device(device)
	if row:
		row.show_result("Connect failed")


## Invoked when an asynchronous pairing attempt finishes (see BluetoothDevice)
func _on_pairing_finished(success: bool, error: String) -> void:
	var device := _pairing_device
	_pairing_device = null
	if device == null:
		return
	var row := _row_for_device(device)
	if not success:
		logger.error("Pairing with %s failed: %s" % [device.address, error])
		if row:
			row.show_result("Pairing failed")
		return
	logger.info("Paired with " + device.address)
	# A trusted device is what lets gamepads reconnect on their own.
	device.trusted = true
	if row:
		row.set_busy("Connecting")
	_connect_device(device)


## Returns the row showing the given device, if any
func _row_for_device(device: BluetoothDevice) -> BluetoothDeviceRow:
	return device_rows.get(device.dbus_path) as BluetoothDeviceRow
