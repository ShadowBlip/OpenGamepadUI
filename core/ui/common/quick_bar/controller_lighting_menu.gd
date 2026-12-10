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
## How long a lighting change keeps being re-sent before giving up
const APPLY_TIMEOUT_MS := 10000

var huesync := HuesyncClient.new()

# True while values are being restored, so loaders do not write to the LEDs
var _loading := false
# Mode names matching the dropdown indexes, in the device's reported order
var _modes: PackedStringArray = PackedStringArray()
# Whether the saved state has been pushed to the device once
var _boot_applied := false
# Bumped by every user change so stale re-sends can detect they were
# superseded while awaiting
var _apply_generation: int = 0
# Power button LED: own generation counter and once-per-boot init, since it
# is verified through its own hardware readback rather than the ring state
var _power_led_generation: int = 0
var _power_led_boot_done := false
# True while mirroring a state into the toggle, so the programmatic set
# does not trigger an apply
var _syncing_power_led := false

@onready var focus_group := $%FocusGroup as FocusGroup
@onready var status_label := $%StatusLabel as Label
@onready var effect_dropdown := $%EffectDropdown as Dropdown
@onready var colour_dropdown := $%ColourDropdown as Dropdown
@onready var color_preview := $%ColorPreview as ColorRect
@onready var red_slider := $%RedSlider as ValueSlider
@onready var green_slider := $%GreenSlider as ValueSlider
@onready var blue_slider := $%BlueSlider as ValueSlider
@onready var speed_slider := $%SpeedSlider as ValueSlider
@onready var brightness_slider := $%BrightnessSlider as ValueSlider
@onready var power_led_toggle := $%PowerLedToggle as Toggle
@onready var apply_timer := $ApplyTimer as Timer
@onready var retry_timer := $RetryTimer as Timer
@onready var reexpand_timer := $ReexpandTimer as Timer

# The quick bar card hosting this menu, used to watch expansion and drive
# the retry cycle while the service is unreachable
var card: QuickBarCard
# True while the card is cycling collapse/re-expand because the service
# never came up
var _retrying := false
# True while our own code is collapsing the card, so the collapse is not
# mistaken for the user closing it
var _collapsing := false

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
		power_led_toggle, effect_dropdown, colour_dropdown, color_preview,
		red_slider, green_slider, blue_slider, speed_slider, brightness_slider,
	]

	# Hidden controls are dropped from the focus chain entirely
	color_preview.focus_mode = Control.FOCUS_NONE

	huesync.state_changed.connect(_on_service_state)
	huesync.capabilities_loaded.connect(_on_capabilities_loaded)

	effect_dropdown.item_selected.connect(_on_mode_selected)
	colour_dropdown.item_selected.connect(_on_colour_selected)
	power_led_toggle.toggled.connect(_on_power_led_toggled)
	red_slider.value_changed.connect(_on_control_input)
	green_slider.value_changed.connect(_on_control_input)
	blue_slider.value_changed.connect(_on_control_input)
	speed_slider.value_changed.connect(_on_control_input)
	brightness_slider.value_changed.connect(_on_control_input)
	apply_timer.timeout.connect(_on_apply_timer)
	retry_timer.timeout.connect(_on_retry_timeout)
	reexpand_timer.timeout.connect(_on_reexpand_timeout)

	# The menu is hosted inside a quick bar card; find it to watch for
	# expansion and drive the retry cycle while the service is down
	var node: Node = get_parent()
	while node and not node is QuickBarCard:
		node = node.get_parent()
	card = node
	if card:
		card.toggled_on.connect(_on_card_toggled_on)
		card.toggled_off.connect(_on_card_toggled_off)

	_show_status("Searching for HueSync...")


# The card just expanded: refresh the service state, and if it is still
# unreachable, collapse and re-expand the card to keep retrying
func _on_card_toggled_on() -> void:
	# Opening the card should land focus on its first control, not wherever
	# it was left last time; the grab at the end of the expand animation
	# reuses current_focus when it is set
	focus_group.current_focus = null
	if not _modes.is_empty() and huesync.is_online():
		return
	_retrying = true
	_show_status("Searching for HueSync...")
	huesync.retry()
	retry_timer.start()


func _on_card_toggled_off() -> void:
	if _collapsing:
		# Our own collapse as part of the retry cycle: re-expand to retry
		_collapsing = false
		reexpand_timer.start()
		return
	# The user closed the card: stop retrying
	_retrying = false
	_collapsing = false
	retry_timer.stop()
	reexpand_timer.stop()


# The grace period after expanding elapsed without the service coming up;
# collapse the card so it does not sit empty, the re-expand timer retries
func _on_retry_timeout() -> void:
	if not _modes.is_empty():
		_finish_retry()
		return
	if huesync.is_online():
		# Connected with the capability refresh in flight; let it finish
		# and reveal the card instead of collapsing
		return
	if not card or not card.is_visible_in_tree():
		_finish_retry()
		return
	_collapsing = true
	card.is_toggled = false


func _on_reexpand_timeout() -> void:
	if not _retrying:
		return
	if not card or not card.is_visible_in_tree():
		_finish_retry()
		return
	card.is_toggled = true


# Stop the collapse/re-expand retry cycle, the service state is now known
func _finish_retry() -> void:
	_retrying = false
	_collapsing = false
	retry_timer.stop()
	reexpand_timer.stop()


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


func _show_status(text: String) -> void:
	status_label.text = text
	status_label.visible = true
	for control in _controls:
		_set_control_visible(control, false)
	focus_group.focus_neighbor_bottom = null
	focus_group.recalculate_focus()


# Shows or hides a control and keeps it out of the focus chain while hidden,
# so navigation never dead-ends on an invisible control
func _set_control_visible(control: Control, visible: bool) -> void:
	control.visible = visible
	if control != color_preview:
		control.focus_mode = Control.FOCUS_ALL if visible else Control.FOCUS_NONE


func _show_controls() -> void:
	status_label.visible = false
	# The mode dropdown is always available; the rest is per capability below
	_set_control_visible(effect_dropdown, true)
	_update_mode_visibility()
	_update_preview()


## Pushes the current controls to HueSync and stores them. The backend can
## report success for a write that silently failed while it reopened the LED
## device after a controller reconnect, so the change is re-sent in a loop
## until the device confirms it or the deadline passes.
## Returns whether the device accepted the change.
func _apply_state() -> bool:
	var mode := _current_mode()
	if mode == "":
		return false
	# Snapshot the controls; the user may have moved on while awaiting
	var generation := _apply_generation
	var colour := _current_colour()
	var speed: int = int(speed_slider.value)
	var brightness: int = int(brightness_slider.value)
	var previous: Dictionary = await huesync.get_led_state()
	var deadline := Time.get_ticks_msec() + APPLY_TIMEOUT_MS
	while Time.get_ticks_msec() < deadline:
		var accepted: bool = await huesync.set_state(mode, colour, speed, brightness)
		_save_settings()
		if not _still_current(generation, mode):
			return false
		if mode == "battery":
			# Battery colouring runs as a backend effect painting through
			# its own periodic writes; give it a moment and then confirm
			# something new actually reached the hardware
			await get_tree().create_timer(1.0).timeout
			if not _still_current(generation, mode):
				return false
			var painted: Dictionary = await huesync.get_led_state()
			if accepted and (painted.is_empty() or painted != previous):
				_boot_applied = true
				return true
		else:
			var state: Dictionary = await huesync.get_led_state()
			if _state_matches(state, mode, colour):
				_boot_applied = true
				return true
			if state.is_empty() and accepted:
				# The installed HueSync cannot report the device state, so
				# the backend accepting the write is the only confirmation
				# available; keep re-sending while it keeps failing
				_boot_applied = true
				return true
		# The backend needs a moment to reopen the LED device before a
		# re-send can succeed
		await get_tree().create_timer(1.0).timeout
	return false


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


## Once per boot: reveal the power LED row on capable devices and make the
## light match the saved preference. Without a saved preference the toggle
## just mirrors the hardware state
func _init_power_led() -> void:
	if _power_led_boot_done or not huesync.supports_power_led():
		return
	_power_led_boot_done = true
	# Go through the helper so focus_mode is restored; the row was locked to
	# FOCUS_NONE while hidden and stays unreachable by controller otherwise
	_set_control_visible(power_led_toggle, true)
	focus_group.recalculate_focus()
	var generation := _power_led_generation
	# -1 sentinel: ConfigFile logs an error for a missing key with a null default
	var saved: Variant = settings_manager.get_value(SETTINGS_SECTION, "power_led", -1)
	var hardware: Variant = await huesync.get_power_light()
	if _power_led_generation != generation:
		# The user already acted while the hardware state was being read
		return
	if not (saved is bool):
		# No saved preference yet: just mirror the hardware state
		if hardware is bool:
			_set_power_led_toggle(hardware)
		return
	var enabled: bool = saved
	_set_power_led_toggle(enabled)
	if hardware != enabled:
		_power_led_generation += 1
		_apply_power_led(enabled)


## Mirrors a state into the toggle without triggering the apply handler
func _set_power_led_toggle(pressed: bool) -> void:
	_syncing_power_led = true
	power_led_toggle.button_pressed = pressed
	_syncing_power_led = false


## Pushes the power LED state until the hardware confirms it or the deadline
## passes. Unlike the rings this LED can be read back, so the change is
## verified against the device itself
func _apply_power_led(enabled: bool) -> void:
	var generation := _power_led_generation
	var deadline := Time.get_ticks_msec() + APPLY_TIMEOUT_MS
	while Time.get_ticks_msec() < deadline:
		if _power_led_generation != generation:
			return
		var accepted: bool = await huesync.set_power_light(enabled)
		if accepted:
			var state: Variant = await huesync.get_power_light()
			if state == enabled:
				return
			if state == null:
				# The device cannot report its state; the backend having
				# accepted the write is the best available signal
				return
		await get_tree().create_timer(1.0).timeout


func _on_power_led_toggled(pressed: bool) -> void:
	if _syncing_power_led or _loading:
		return
	settings_manager.set_value(SETTINGS_SECTION, "power_led", pressed, false)
	settings_manager.save()
	_power_led_generation += 1
	_apply_power_led(pressed)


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
		_show_status("HueSync service is not running")


func _on_capabilities_loaded() -> void:
	var was_retrying := _retrying
	_finish_retry()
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
		_show_status("HueSync reports no LED modes")
		return

	_loading = true
	_restore_settings()
	_loading = false
	_show_controls()

	_init_power_led()

	# Apply the saved state after boot, the hardware starts blank. Failures
	# (the LEDs may still be initialising) are retried by the apply timer
	if not _boot_applied:
		apply_timer.wait_time = 0.4
		apply_timer.start()

	if was_retrying:
		_reveal_open_card()


# With the controls now visible, make sure focus lands inside the card:
# re-open it if it was collapsed while retrying, or grab the first control
# if it was already open when the capabilities arrived (the focus grab at
# the end of the expansion animation found nothing to focus then)
func _reveal_open_card() -> void:
	if not card:
		return
	if not card.is_toggled:
		card.is_toggled = true
		return
	var owner := get_viewport().gui_get_focus_owner()
	if owner != null and owner != card:
		return
	focus_group.current_focus = null
	focus_group.grab_focus.call_deferred()


func _on_mode_selected(index: int) -> void:
	if _loading or index < 0 or index >= _modes.size():
		return
	_update_mode_visibility()
	_update_preview()
	_apply_generation += 1
	apply_timer.wait_time = 0.4
	apply_timer.start()


# Slider drags are debounced so the LEDs are not written on every step
func _on_control_input(_value: float) -> void:
	if _loading:
		return
	_update_preview()
	_apply_generation += 1
	apply_timer.wait_time = 0.4
	apply_timer.start()


func _on_apply_timer() -> void:
	# _apply_state re-sends on its own until the change is confirmed or the
	# deadline passes, so a single call covers the whole retry cycle
	await _apply_state()
