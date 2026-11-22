extends VBoxContainer
class_name ControllerLightingMenu

## Quick bar card for the controller LED lights, driven by HueSync.
##
## Talks to the HueSync decky plugin through DeckyClient instead of touching
## the LEDs directly, so every handheld HueSync supports works without any
## device specific code. The mode list and which controls apply (colour,
## speed, brightness) are read from the device's reported capabilities. The
## chosen state is stored in OGUI settings and re-applied on boot, and the
## backend also persists it on the device.

var settings_manager := load("res://core/global/settings_manager.tres") as SettingsManager

## Preset colours offered in the colour dropdown, Custom is appended after
const PRESETS := {
	"White": Color(1.0, 1.0, 1.0),
	"Red": Color(0.9, 0.05, 0.05),
	"Orange": Color(1.0, 0.45, 0.0),
	"Yellow": Color(1.0, 0.9, 0.0),
	"Green": Color(0.1, 0.9, 0.1),
	"Cyan": Color(0.0, 0.9, 1.0),
	"Blue": Color(0.05, 0.3, 1.0),
	"Purple": Color(0.6, 0.1, 0.9),
	"Pink": Color(1.0, 0.3, 0.7),
}
# Dropdown index of the Custom option, which reveals the colour sliders
var custom_index: int = PRESETS.size()

const SETTINGS_SECTION := "controller_lighting"

var huesync := HuesyncClient.new()

# True while values are being restored, so loaders do not write to the LEDs
var _loading := false
# Mode names matching the dropdown indexes, in the device's reported order
var _modes: PackedStringArray = PackedStringArray()
# Whether the saved state has been pushed to the device once
var _boot_applied := false
# Count of consecutive rejected LED writes, used to cap the auto re-sends
var _apply_attempts: int = 0
# Bumped by every user change so stale re-sends can detect they were
# superseded while awaiting
var _apply_generation: int = 0

@onready var focus_group := $%FocusGroup as FocusGroup
@onready var status_label := $%StatusLabel as Label
@onready var refresh_button := $%RefreshButton as CardButton
@onready var effect_dropdown := $%EffectDropdown as Dropdown
@onready var colour_dropdown := $%ColourDropdown as Dropdown
@onready var color_preview := $%ColorPreview as ColorRect
@onready var red_slider := $%RedSlider as ValueSlider
@onready var green_slider := $%GreenSlider as ValueSlider
@onready var blue_slider := $%BlueSlider as ValueSlider
@onready var speed_slider := $%SpeedSlider as ValueSlider
@onready var brightness_slider := $%BrightnessSlider as ValueSlider
@onready var apply_timer := $ApplyTimer as Timer
@onready var offline_timer := $OfflineTimer as Timer

# Controls shown only once the device capabilities have arrived
var _controls: Array[Control] = []


func _ready() -> void:
	add_child(huesync)
	# The dropdown scene ships with a placeholder item, drop it first
	colour_dropdown.clear()
	for preset_name in PRESETS:
		colour_dropdown.add_item(preset_name)
	colour_dropdown.add_item("Custom")
	_controls = [
		effect_dropdown, colour_dropdown, color_preview,
		red_slider, green_slider, blue_slider, speed_slider, brightness_slider,
	]

	# Hidden controls are dropped from the focus chain entirely
	color_preview.focus_mode = Control.FOCUS_NONE

	huesync.state_changed.connect(_on_service_state)
	huesync.capabilities_loaded.connect(_on_capabilities_loaded)

	effect_dropdown.item_selected.connect(_on_mode_selected)
	colour_dropdown.item_selected.connect(_on_colour_selected)
	red_slider.value_changed.connect(_on_control_input)
	green_slider.value_changed.connect(_on_control_input)
	blue_slider.value_changed.connect(_on_control_input)
	speed_slider.value_changed.connect(_on_control_input)
	brightness_slider.value_changed.connect(_on_control_input)
	apply_timer.timeout.connect(_on_apply_timer)
	refresh_button.pressed.connect(_on_refresh_pressed)
	offline_timer.timeout.connect(_on_offline_timer)

	_show_status("Searching for HueSync...")
	offline_timer.start()


# The service never answered within the grace period, offer a manual retry
func _on_offline_timer() -> void:
	if _modes.is_empty() and not huesync.is_online():
		_show_status("HueSync service is not running", true)


# Manual retry while the service is down; the status updates itself either
# when the connection comes up or when this attempt fails
func _on_refresh_pressed() -> void:
	status_label.text = "Searching for HueSync..."
	refresh_button.text = "Searching..."
	refresh_button.disabled = true
	huesync.retry()


# Whether the Custom colour option is selected
func _is_custom_colour() -> bool:
	return colour_dropdown.selected == custom_index


func _on_colour_selected(index: int) -> void:
	if _loading or index < 0:
		return
	if index < custom_index:
		var colour: Color = PRESETS[PRESETS.keys()[index]]
		red_slider.value = round(colour.r * 255.0)
		green_slider.value = round(colour.g * 255.0)
		blue_slider.value = round(colour.b * 255.0)
	_update_mode_visibility()
	_apply_attempts = 0
	_apply_generation += 1
	apply_timer.wait_time = 0.4
	apply_timer.start()


## The colour currently set on the sliders
func _current_colour() -> Color:
	return Color(red_slider.value / 255.0, green_slider.value / 255.0, blue_slider.value / 255.0)


## The mode name matching the dropdown selection, empty when nothing chosen
func _current_mode() -> String:
	if effect_dropdown.selected >= 0 and effect_dropdown.selected < _modes.size():
		return _modes[effect_dropdown.selected]
	return ""


func _show_status(text: String, show_refresh: bool = false) -> void:
	status_label.text = text
	status_label.visible = true
	for control in _controls:
		_set_control_visible(control, false)
	refresh_button.visible = show_refresh
	refresh_button.focus_mode = Control.FOCUS_ALL if show_refresh else Control.FOCUS_NONE
	refresh_button.text = "Refresh"
	refresh_button.disabled = false
	focus_group.focus_neighbor_bottom = null
	focus_group.recalculate_focus()


# Shows or hides a control and keeps it out of the focus chain while hidden,
# so navigation never dead-ends on an invisible control
func _set_control_visible(control: Control, visible: bool) -> void:
	control.visible = visible
	if control != color_preview:
		control.focus_mode = Control.FOCUS_ALL if visible else Control.FOCUS_NONE


func _show_controls() -> void:
	offline_timer.stop()
	status_label.visible = false
	refresh_button.visible = false
	refresh_button.focus_mode = Control.FOCUS_NONE
	# The mode dropdown is always available; the rest is per capability below
	_set_control_visible(effect_dropdown, true)
	_update_mode_visibility()
	_update_preview()


## Pushes the current controls to HueSync and stores them. The backend can
## report success for a write that silently failed while it reopened the LED
## device after a controller reconnect, so the device's confirmed state is
## read back and the change re-sent until it agrees.
## Returns whether the device accepted the change.
func _apply_state() -> bool:
	var mode := _current_mode()
	if mode == "" or not huesync.is_online():
		return false
	# Snapshot the controls; the user may have moved on while awaiting
	var generation := _apply_generation
	var colour := _current_colour()
	var speed: int = int(speed_slider.value)
	var brightness: int = int(brightness_slider.value)
	var accepted: bool = false
	var previous: Dictionary = await huesync.get_led_state()
	for _attempt in 3:
		accepted = await huesync.set_state(mode, colour, speed, brightness)
		_save_settings()
		if not _still_current(generation, mode) or not huesync.is_online():
			break
		if mode == "battery":
			# Battery colouring runs as a backend effect painting through
			# its own periodic writes; give it a moment and then confirm
			# something new actually reached the hardware
			await get_tree().create_timer(1.0).timeout
			if not _still_current(generation, mode):
				break
			var painted: Dictionary = await huesync.get_led_state()
			if painted.is_empty() or painted != previous:
				accepted = true
				break
		else:
			var state: Dictionary = await huesync.get_led_state()
			if state.is_empty() and _boot_applied:
				# Nothing written since boot and an older HueSync build cannot
				# report state, so there is nothing to verify against
				break
			if _state_matches(state, mode, colour):
				accepted = true
				break
		# The backend needs a moment to reopen the LED device before a
		# re-send can succeed
		await get_tree().create_timer(1.0).timeout
	if accepted:
		_boot_applied = true
	return accepted


func _still_current(generation: int, mode: String) -> bool:
	return _apply_generation == generation and _current_mode() == mode


# Compares the device's confirmed state against what was just requested
func _state_matches(state: Dictionary, mode: String, colour: Color) -> bool:
	if str(state.get("mode", "")) != mode:
		return false
	var written: Variant = state.get("color", null)
	if not written is Array or written.size() < 3:
		return false
	var expected: Array[int] = [
		int(round(colour.r * 255.0)), int(round(colour.g * 255.0)), int(round(colour.b * 255.0)),
	]
	for i in 3:
		if absi(int(written[i]) - expected[i]) > 2:
			return false
	return true


func _save_settings() -> void:
	settings_manager.set_value(SETTINGS_SECTION, "mode", _current_mode(), false)
	var preset_name := ""
	if not _is_custom_colour() and colour_dropdown.selected >= 0:
		preset_name = PRESETS.keys()[colour_dropdown.selected]
	settings_manager.set_value(SETTINGS_SECTION, "colour_preset", preset_name, false)
	settings_manager.set_value(SETTINGS_SECTION, "red", int(red_slider.value), false)
	settings_manager.set_value(SETTINGS_SECTION, "green", int(green_slider.value), false)
	settings_manager.set_value(SETTINGS_SECTION, "blue", int(blue_slider.value), false)
	settings_manager.set_value(SETTINGS_SECTION, "speed", int(speed_slider.value), false)
	settings_manager.set_value(SETTINGS_SECTION, "brightness", int(brightness_slider.value), false)
	settings_manager.save()


# Fills the controls with the saved state, matched to the device's modes
func _restore_settings() -> void:
	var saved_mode: String = settings_manager.get_value(SETTINGS_SECTION, "mode", "disabled")
	var index := _modes.find(saved_mode)
	if index < 0:
		index = _modes.find("disabled")
	if index >= 0:
		effect_dropdown.select(index)

	red_slider.value = settings_manager.get_value(SETTINGS_SECTION, "red", 255)
	green_slider.value = settings_manager.get_value(SETTINGS_SECTION, "green", 255)
	blue_slider.value = settings_manager.get_value(SETTINGS_SECTION, "blue", 255)
	speed_slider.value = settings_manager.get_value(SETTINGS_SECTION, "speed", 1)
	brightness_slider.value = settings_manager.get_value(SETTINGS_SECTION, "brightness", 100)

	var preset_name: String = settings_manager.get_value(SETTINGS_SECTION, "colour_preset", "White")
	if PRESETS.has(preset_name):
		colour_dropdown.select(PRESETS.keys().find(preset_name))
	else:
		colour_dropdown.select(custom_index)


# Shows only the controls the selected mode supports; sliders only for Custom
func _update_mode_visibility() -> void:
	var mode := _current_mode()
	var capabilities: Dictionary = huesync.modes.get(mode, {})
	var show_colour := bool(capabilities.get("color", false))
	var show_sliders := show_colour and _is_custom_colour()
	_set_control_visible(colour_dropdown, show_colour)
	_set_control_visible(color_preview, show_colour)
	_set_control_visible(red_slider, show_sliders)
	_set_control_visible(green_slider, show_sliders)
	_set_control_visible(blue_slider, show_sliders)
	_set_control_visible(speed_slider, bool(capabilities.get("speed", false)))
	_set_control_visible(brightness_slider, bool(capabilities.get("brightness", false)))
	focus_group.recalculate_focus()


func _update_preview() -> void:
	color_preview.color = _current_colour()


func _on_service_state(online: bool) -> void:
	if not online:
		_show_status("HueSync service is not running", true)


func _on_capabilities_loaded() -> void:
	_modes.clear()
	for mode_name in huesync.modes.keys():
		# Custom RGB needs an animation editor, leave it to the decky UI
		if mode_name == "custom":
			continue
		# Drop software-emulated modes, battery colouring excepted: the
		# backend drives it from the battery level so it works everywhere
		if mode_name != "battery" and not huesync.hardware_modes.is_empty() \
				and not huesync.hardware_modes.has(mode_name):
			continue
		_modes.append(mode_name)
	effect_dropdown.clear()
	for mode_name in _modes:
		effect_dropdown.add_item(mode_name.capitalize())
	if _modes.is_empty():
		_show_status("HueSync reports no LED modes", true)
		return

	_loading = true
	_restore_settings()
	_loading = false
	_show_controls()

	# Apply the saved state after boot, the hardware starts blank. Failures
	# (the LEDs may still be initialising) are retried by the apply timer
	if not _boot_applied:
		_apply_attempts = 0
		apply_timer.wait_time = 0.4
		apply_timer.start()


func _on_mode_selected(index: int) -> void:
	if _loading or index < 0 or index >= _modes.size():
		return
	_update_mode_visibility()
	_update_preview()
	_apply_attempts = 0
	_apply_generation += 1
	apply_timer.wait_time = 0.4
	apply_timer.start()


# Slider drags are debounced so the LEDs are not written on every step
func _on_control_input(_value: float) -> void:
	if _loading:
		return
	_update_preview()
	_apply_attempts = 0
	_apply_generation += 1
	apply_timer.wait_time = 0.4
	apply_timer.start()


func _on_apply_timer() -> void:
	var accepted: bool = await _apply_state()
	if accepted:
		_apply_attempts = 0
		return
	# HueSync can hold a stale LED device handle right after the controller
	# reconnects; its next call recovers, so re-send instead of making the
	# user press twice, but give up eventually on modes it truly rejects
	_apply_attempts += 1
	if _apply_attempts <= 10:
		apply_timer.wait_time = 1.0
		apply_timer.start()
