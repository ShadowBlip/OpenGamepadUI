class_name HuesyncClient
extends Node

## Client for the HueSync decky plugin backend.
##
## HueSync runs as a Decky Loader plugin and controls the controller LEDs of
## many handhelds. This wrapper speaks to it through DeckyClient using the
## same positional arguments as the HueSync browser frontend:
## set_color(mode, r, g, b, r2, g2, b2, init, brightness, speed,
## brightness_level, zone_colors, zone_enabled, persist).

## Emitted when the HueSync service becomes reachable (true) or lost (false)
signal state_changed(online: bool)
## Emitted after the device's modes and capabilities have been fetched
signal capabilities_loaded()

## Speed names accepted by the backend, matching the decky frontend
const SPEED_NAMES := ["low", "medium", "high"]

## RGB modes supported by the device, keyed by mode name, each value
## describing which controls the mode supports (color, speed, brightness)
var modes := {}
## Device capabilities (zones, power_led, suspend_mode, device_type)
var device := {}
## Modes the controller hardware itself renders, in the plugin's reported
## order. Empty when the installed HueSync does not report them, which
## means every mode in [member modes] is usable
var hardware_modes: PackedStringArray = PackedStringArray()

var _decky := DeckyClient.new()


func _ready() -> void:
	add_child(_decky)
	_decky.connection_state_changed.connect(_on_connection_state)


func is_online() -> bool:
	return _decky.is_online()


## Retries connecting right away, or reloads the capabilities when the
## service is already connected
func retry() -> void:
	if _decky.is_online():
		refresh_capabilities()
	else:
		_decky.retry_now()


## Reports the last mode/colour the device confirmed writing, as
## {"mode": String, "color": Array}. Empty when the installed HueSync build
## cannot report it, which means changes cannot be verified
func get_led_state() -> Dictionary:
	var state: Variant = await _decky.call_method("HueSync", "get_led_state")
	if state is Dictionary:
		return state
	return {}


## Requests a fresh capabilities read from the backend
func refresh_capabilities() -> void:
	var capabilities: Variant = await _decky.call_method("HueSync", "get_mode_capabilities")
	if capabilities is Dictionary:
		modes = capabilities
	var device_capabilities: Variant = await _decky.call_method("HueSync", "get_device_capabilities")
	if device_capabilities is Dictionary:
		device = device_capabilities
	# Only present in HueSync builds that expose it; empty means unknown
	var supported: Variant = await _decky.call_method("HueSync", "get_hardware_supported_modes")
	if supported is Array and not supported.is_empty():
		hardware_modes = PackedStringArray(supported)
	else:
		hardware_modes = PackedStringArray()
	capabilities_loaded.emit()


## Applies a lighting state. Colour and speed are only used by the modes
## that support them; the backend decides what to do with the rest.
## Returns whether the backend accepted the change.
func set_state(mode: String, color: Color, speed_index: int, brightness: int) -> bool:
	var speed: String = SPEED_NAMES[clampi(speed_index, 0, SPEED_NAMES.size() - 1)]
	var result: Variant = await _decky.call_method("HueSync", "set_color", [
		mode,
		int(round(color.r * 255.0)),
		int(round(color.g * 255.0)),
		int(round(color.b * 255.0)),
		null, null, null, # secondary colour, unused here
		false, # init
		brightness,
		speed,
		null, # brightness_level, unused here
		null, null, # zone colours and toggles, single zone device
		true, # persist
	])
	return result == true


## Whether the device supports power button LED control, per the backend's
## reported capabilities
func supports_power_led() -> bool:
	return bool(device.get("power_led", false))


## Turns the power button LED on or off. Returns whether the backend
## accepted the change
func set_power_light(enabled: bool) -> bool:
	var result: Variant = await _decky.call_method("HueSync", "set_power_light", [enabled])
	return result == true


## Reads the power button LED state from the hardware; null when the device
## cannot report it
func get_power_light() -> Variant:
	return await _decky.call_method("HueSync", "get_power_light")


func _on_connection_state(online: bool) -> void:
	# Always refetch on (re)connect: the service may have restarted, changed
	# devices, or our cached modes may be stale
	if online:
		refresh_capabilities()
	state_changed.emit(online)
