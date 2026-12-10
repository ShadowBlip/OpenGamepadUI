@tool
@icon("res://assets/editor-icons/keyboard.svg")
extends Control
class_name OnScreenKeyboard

signal layout_changed
signal mode_shifted(mode: MODE_SHIFT)
signal opened
signal closed

const key_scene := preload("res://core/ui/components/button.tscn")

var gamescope := load("res://core/systems/gamescope/gamescope.tres") as GamescopeInstance
var inputplumber := load("res://core/systems/input/input_plumber.tres") as InputPlumberInstance
var state_machine := load("res://assets/state/state_machines/global_state_machine.tres") as StateMachine
## State machine to use to switch menu states in response to input events.
var popup_state_machine := (
	preload("res://assets/state/state_machines/popup_state_machine.tres") as StateMachine
)
var in_game_state := load("res://assets/state/states/in_game.tres") as State
var osk_state := preload("res://assets/state/states/osk.tres") as State
var input_icons := load("res://core/systems/input/input_icon_manager.tres") as InputIconManager

# A touchscreen tap reaches Godot twice per tap: the raw touch plus the
# core-pointer event X reports alongside it. Both activate the key button, so
# one tap would type two characters. The echoes of one tap land within a
# frame or two of each other; swallow a re-activation of the same key that
# fast. Physical key repeat is exempt because it is an intentional stream.
var _last_press_token := ""
var _last_press_msec := 0

# Different states of mode shift (i.e. when the user presses "shift" or "caps")
enum MODE_SHIFT {
	OFF,
	ON,
	ONE_SHOT,
}

@export var layout: KeyboardLayout
@export var instance: KeyboardInstance = preload("res://core/global/keyboard_instance.tres")
## Whether the user can close the keyboard (e.g. by pressing B). Set to
## [code]false[/code] for keyboards which must stay on screen, like the PIN
## entry lock keypad.
@export var closable := true

## Whether a Y button release acts as backspace for the focused text field
## while the keyboard is open. The PIN lock keypad disables this in privacy
## mode, where every controller press belongs to the PIN mapping and the
## field must not be edited behind the user's back.
@export var y_backspace_enabled := true
var _mode_shift: MODE_SHIFT = MODE_SHIFT.OFF
var _last_input_focus: int
# Whether this keyboard is logically open. Visibility is driven by the
# opened/closed signals, so the flag keeps closes idempotent when an explicit
# close and the osk_state removal race each other.
var _is_open := false
# Whether key buttons advertise their joypad glyph instead of their shortcut
# icon (see set_joypad_glyphs_visible).
var _joypad_glyphs_visible := false
# Shared stylebox used to hide the focus highlight of keys (PIN privacy mode).
var _empty_focus := StyleBoxEmpty.new()
var logger := Log.get_logger("OSK", Log.LEVEL.INFO)

@onready var rows_container := $%KeyboardRowsContainer as VBoxContainer

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	# Don't run in the editor
	if Engine.is_editor_hint():
		return
	if not layout:
		logger.warn("No keyboard layout was defined")
		return
	instance.keyboard_opened.connect(open)
	instance.keyboard_closed.connect(close)
	# Another popup (e.g. the quick bar opened by guide or its meta-key
	# equivalent) can replace the osk_state without closing the keyboard.
	# Treat the state going away as a close so the keyboard can never linger
	# on screen as a ghost that is visible but no longer owns input focus.
	osk_state.state_removed.connect(close)
	# Keep the key glyphs pointing at the mapping of the controller in use.
	input_icons.input_type_changed.connect(_refresh_key_icons)
	populate_keyboard()


# Populate the keyboard based on the selected layout
func populate_keyboard() -> void:
	# Clear the current layout
	for child in rows_container.get_children():
		rows_container.remove_child(child)
		child.queue_free()
	
	# Populate the keyboard keys based on the given layout
	var idx := 0
	var button_rows: Array[Array] = []
	for r in (layout as KeyboardLayout).rows:
		var row := r as KeyboardRow
		button_rows.append([])
		
		# Create an HBox Container for the row
		var container := HBoxContainer.new()
		container.size_flags_vertical = HBoxContainer.SIZE_EXPAND_FILL
		rows_container.add_child(container)
		
		# Loop through the layout and create key buttons for each key
		for k in row.entries:
			var key := k as KeyboardKeyConfig
			if not key:
				continue

			# Create a button instance for this key
			var button := key_scene.instantiate() as Button
			button.size_flags_stretch_ratio = key.stretch_ratio

			# Get the text to display for this key
			var display := key.get_text()
			button.text = display
			
			# Remember the controller shortcut and the advertised glyph for
			# this key. _refresh_key_icons() resolves those paths into icons
			# and re-resolves them when the active controller changes.
			if key.input:
				var shortcut := ""
				if key.input.keycode == KEY_BACKSPACE:
					shortcut = "joypad/x"
				if key.input.keycode == KEY_SHIFT:
					shortcut = "joypad/lt"
				if key.input.keycode == KEY_ENTER:
					shortcut = "joypad/rt"
				if shortcut != "":
					button.set_meta("shortcut_glyph", shortcut)
			if key.joypad_glyph != "":
				button.set_meta("joypad_glyph", key.joypad_glyph)
			
			# Connect the keyboard key to a method to handle key presses.
			# Activation happens on press, not release: the raw touch and the
			# core-pointer echo fire at different phases (the echo completes
			# its press and release the moment the finger lands, the touch
			# releases when it lifts), so on button_up a hold longer than the
			# dedup window below would type the key twice.
			button.button_down.connect(_on_key_pressed.bind(key))
			
			# Create a callback when the keyboard mode changes (i.e. shift is pressed)
			var on_mode_shift := func _on_mode_shift(mode: MODE_SHIFT) -> void:
				if mode > MODE_SHIFT.OFF:
					button.text = key.get_text(true)
					return
				button.text = key.get_text()
			mode_shifted.connect(on_mode_shift)
			
			container.add_child(button)
			button_rows[idx].append(button)
		idx += 1
		
	# Add the hide button before wiring focus so the top row can point at it.
	var hide_button := _add_hide_button()

	# Loop through all created buttons and setup focus
	for y in range(button_rows.size()):
		for x in range(button_rows[y].size()):
			var row := button_rows[y]
			var button := button_rows[y][x] as Button

			# LEFT
			button.focus_neighbor_left = (row[x-1] as Button).get_path()

			# UP
			if y == 0 and hide_button:
				button.focus_neighbor_top = hide_button.get_path()
			else:
				var row_above := button_rows[y-1]
				var top := _nearest_neighbor(x, row.size(), row_above.size())
				button.focus_neighbor_top = (row_above[top] as Button).get_path()

			# RIGHT
			var right := x+1
			if right >= button_rows[y].size():
				right = 0
			button.focus_neighbor_right = (row[right] as Button).get_path()

			# BOTTOM
			var bottom_y := y+1
			if bottom_y >= button_rows.size():
				bottom_y = 0
			var row_below := button_rows[bottom_y]
			var bottom := _nearest_neighbor(x, row.size(), row_below.size())
			button.focus_neighbor_bottom = (row_below[bottom] as Button).get_path()

			button.focus_next = button.focus_neighbor_right
			button.focus_previous = button.focus_neighbor_left

	# The hide button sits above the top row, right-aligned: down and left
	# land on the key under it, up and right dead-end on itself so focus
	# cannot escape to the controls behind the keyboard.
	if hide_button and not button_rows.is_empty() and not button_rows[0].is_empty():
		var top_row: Array = button_rows[0]
		var below := top_row[top_row.size() - 1] as Button
		hide_button.focus_neighbor_bottom = below.get_path()
		hide_button.focus_neighbor_left = below.get_path()
		hide_button.focus_neighbor_top = hide_button.get_path()
		hide_button.focus_neighbor_right = hide_button.get_path()

	_refresh_key_icons()
	instance.keyboard_populated.emit()


# Adds the button that hides the keyboard, above the keys. It is rebuilt with
# the layout because populate_keyboard() frees every child of the container.
# Keyboards that must stay on screen, like the PIN entry keypad, get none.
func _add_hide_button() -> Button:
	if not closable:
		return null
	var button := Button.new()
	button.text = "Hide keyboard"
	button.size_flags_horizontal = Control.SIZE_SHRINK_END
	# Close through the keyboard instance like the B button does: that path
	# also returns focus to the target field. OSK.close() alone would leave
	# the target with FOCUS_NONE and focus stranded on this (now hidden)
	# button, so nothing could open the keyboard again.
	button.pressed.connect(instance.close)
	rows_container.add_child(button)
	rows_container.move_child(button, 0)
	return button



# Returns the index that closest matches how far the given index is in an array 
# of the given size in comparision to the given 'to_size'. 
# E.g. 
#   var a := [1, 2, 3]
#   var b := [1, 2, 3, 4, 5, 6]
#   _nearest_neighbor(2, a.size(), b.size())
# Returns index in 'b' array: 4
func _nearest_neighbor(idx: int, from_size: int, to_size: int) -> int:
	var factor := float(to_size) / float(from_size)
	return int(roundf(idx * factor))


# Opens the OSK with the given context. The keyboard context determines where
# keyboard inputs should go, and how to handle submits.
func open() -> void:
	_is_open = true
	# Grab focus on the first key in the first row. This is deferred and
	# visibility-checked: every keyboard in the tree shares the global
	# keyboard instance and receives "opened", so a keyboard that is not
	# on screen (e.g. another menu's keypad) must not pull focus away from
	# the one being shown. Focus on an invisible key makes gamepad
	# navigation leave the keyboard on the very first button press.
	_grab_first_key_focus.call_deferred()

	# Try to scroll any scroll containers to the target node
	var target := instance.context.target
	if target:
		# TODO: Find a better way to scroll to the focused element after grow
		# effect finishes
		var timer := Timer.new()
		timer.wait_time = 0.2 # must be set to the grow time
		timer.one_shot = true
		timer.autostart = false
		add_child(timer)

		var scroll_containers := _find_scroll_containers(target)
		var on_timeout := func():
			for container in scroll_containers:
				container.ensure_control_visible(target)
			timer.queue_free()
		timer.timeout.connect(on_timeout, CONNECT_ONE_SHOT)
		timer.start()

	# If the keyboard is configured to send input to the game, set gamescope accordinly
	if instance.context.type == instance.context.TYPE.X11:
		var xwayland := gamescope.get_xwayland(gamescope.XWAYLAND_TYPE_OGUI)
		var pid := OS.get_process_id()
		var ogui_windows := xwayland.get_windows_for_pid(pid)
		if not ogui_windows.is_empty():
			var overlay_window_id := ogui_windows[0]
			xwayland.set_input_focus(overlay_window_id, 2)

	opened.emit()


# Grabs focus on the first key, unless this keyboard is not on screen. See
# open() for why the visibility check matters.
func _grab_first_key_focus() -> void:
	if not is_visible_in_tree():
		return
	for r in rows_container.get_children():
		var row := r as HBoxContainer
		if row == null:
			continue
		for k in row.get_children():
			var key := k as Button
			key.grab_focus()
			return


# Closes the OSK
func close() -> void:
	# Idempotent: close() removes the osk_state below, and the state's
	# state_removed signal routes back here. Only the first caller acts.
	if not _is_open:
		return
	_is_open = false

	# Remove the OSK state
	popup_state_machine.remove_state(osk_state)

	# If the keyboard is configured to send input to the game, set gamescope accordinly
	var xwayland := gamescope.get_xwayland(gamescope.XWAYLAND_TYPE_OGUI)
	if xwayland:
		var pid := OS.get_process_id()
		var ogui_windows := xwayland.get_windows_for_pid(pid)
		if not ogui_windows.is_empty():
			var overlay_window_id := ogui_windows[0]
			if state_machine.current_state() == in_game_state:
				xwayland.set_input_focus(overlay_window_id, 0)
			else:
				xwayland.set_input_focus(overlay_window_id, 1)

	closed.emit()


# Sets the given keyboard layout and re-populates the keyboard
func set_layout(key_layout: KeyboardLayout) -> void:
	layout = key_layout
	populate_keyboard()
	layout_changed.emit()


## Shows a controller button glyph on every key whose layout defines a
## [member KeyboardKeyConfig.joypad_glyph], hiding the shortcut icon those
## keys normally carry. The PIN keypad uses this to advertise its controller
## mapping.
func set_joypad_glyphs_visible(show_glyphs: bool) -> void:
	_joypad_glyphs_visible = show_glyphs
	_refresh_key_icons()


## Re-resolves every key's controller glyph or shortcut icon against the
## mapping of the controller in use. Runs on layout rebuilds and whenever the
## active input device changes, so the keyboard never shows another pad's
## face buttons.
func _refresh_key_icons(_input_type: InputIconManager.InputType = InputIconManager.InputType.GAMEPAD) -> void:
	for key_button in _all_keys():
		var path := ""
		if _joypad_glyphs_visible:
			path = key_button.get_meta("joypad_glyph", "") as String
		if path == "":
			path = key_button.get_meta("shortcut_glyph", "") as String
		if path == "":
			key_button.icon = null
			continue
		var textures := input_icons.parse_path(path, "", InputIconManager.InputType.GAMEPAD)
		if textures.is_empty():
			continue
		key_button.icon = textures[0]
		key_button.expand_icon = true
		key_button.icon_alignment = HORIZONTAL_ALIGNMENT_RIGHT


## Hides the controller/keyboard focus highlight on all keys. Pointer hover
## and press feedback stay, but keyboard or controller input can no longer
## reveal which key holds focus. Used by the PIN keypad's privacy mode.
func set_focus_highlight_visible(show_highlight: bool) -> void:
	for key_button in _all_keys():
		if show_highlight:
			key_button.remove_theme_stylebox_override("focus")
		else:
			key_button.add_theme_stylebox_override("focus", _empty_focus)


# Every key button of the populated keyboard, in layout order.
func _all_keys() -> Array[Button]:
	var buttons: Array[Button] = []
	# The hide button lives in the rows container too but is not a key row.
	for row in rows_container.get_children():
		var hbox := row as HBoxContainer
		if hbox == null:
			continue
		for child in hbox.get_children():
			buttons.append(child as Button)
	return buttons


# Sets the keyboard mode shift (i.e. pressing the "shift" key)
func set_mode_shift(mode: MODE_SHIFT) -> void:
	_mode_shift = mode
	mode_shifted.emit(mode)


# Handle gamepad keyboard shortcuts
func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	# Block propagation of any input if guide is held, avoids conflicts.
	if Input.is_action_pressed("ogui_guide"):
		return
	# A physical keyboard stays usable while the OSK is shown: the target field
	# gave up focus to the keys, so forward real key presses into it directly.
	if event is InputEventKey and event.pressed and event.physical \
			and instance.context \
			and instance.context.type == KeyboardContext.TYPE.GODOT:
		_handle_physical_key(event as InputEventKey)
		return
	if event.is_action_released("ogui_east"):
		get_viewport().set_input_as_handled()
		if not closable:
			return
		instance.close()
		return 
	if y_backspace_enabled and event.is_action_released("ogui_north"):
		var key := KeyboardKeyConfig.new()
		key.input = InputEventKey.new()
		key.input.keycode = KEY_BACKSPACE
		_on_key_pressed(key)
		get_viewport().set_input_as_handled()
		return
	if event.is_action("ogui_left_trigger"):
		if event.get_action_strength("ogui_left_trigger") > 0.5:
			if _mode_shift != MODE_SHIFT.ON:
				set_mode_shift(MODE_SHIFT.ON)
		else:
			if _mode_shift != MODE_SHIFT.OFF:
				set_mode_shift(MODE_SHIFT.OFF)
		return
	if event.is_action("ogui_right_trigger"):
		if event.get_action_strength("ogui_right_trigger") < 0.5:
			return
		var key := KeyboardKeyConfig.new()
		key.input = InputEventKey.new()
		key.input.keycode = KEY_ENTER
		_on_key_pressed(key)
		return


# Handle input when the keyboard is open and focused
func _gui_input(event: InputEvent) -> void:
	if event.is_action_released("ogui_east"):
		get_viewport().set_input_as_handled()
		if not closable:
			return
		instance.close()


# Route a physical key press into the target field using the same handlers as
# the on-screen keys. Modifiers alone are ignored (shift+letter already arrives
# with the shifted unicode), as are keys the field handlers do not understand.
func _handle_physical_key(event: InputEventKey) -> void:
	match event.keycode:
		KEY_ENTER, KEY_KP_ENTER, KEY_BACKSPACE, KEY_LEFT, KEY_RIGHT:
			pass
		_:
			if event.unicode <= 0:
				return
	
	var key := KeyboardKeyConfig.new()
	key.input = event
	get_viewport().set_input_as_handled()
	_on_key_pressed(key)


# Handle all kinds of key presses. Key inputs get processed depending on the
# currently set keyboard context.
func _on_key_pressed(key: KeyboardKeyConfig) -> void:
	if not instance.context:
		logger.warn("Keyboard context not set, nowhere to send key input.")
		return
	if not key.input.echo:
		var token := "%d:%d" % [key.input.keycode, key.input.unicode]
		var now := Time.get_ticks_msec()
		if token == _last_press_token and now - _last_press_msec < 90:
			return
		_last_press_token = token
		_last_press_msec = now

	match instance.context.type:
		KeyboardContext.TYPE.GODOT:
			_handle_native(key)
			return
		KeyboardContext.TYPE.DBUS:
			_handle_input_map(key)
			return
		KeyboardContext.TYPE.X11:
			_handle_x11(key)
			return


# Handle sending key presses to an xwayland instance
func _handle_x11(key: KeyboardKeyConfig) -> void:
	# Check for shift or capslock inputs 
	if key.input.keycode in [KEY_SHIFT, KEY_CAPSLOCK]:
		_handle_native_action(key)
		return

	# Get the input event based on mode shift
	var event := key.input
	if _mode_shift > MODE_SHIFT.OFF and key.mode_shift_input:
		event = key.mode_shift_input

	# Convert the keycode into an InputPlumber virtual keyboard event
	var virtual_key := InputPlumberEvent.virtual_key_from_keycode(event.keycode)

	# Find an InputPlumber keyboard to send the event
	var virtual_keyboard: KeyboardDevice
	for device in inputplumber.get_composite_devices():
		var target_devices := device.get_target_devices()
		for target_device in target_devices:
			if target_device is KeyboardDevice:
				virtual_keyboard = target_device
				break

	# Check to see if a keyboard was found
	if not virtual_keyboard:
		logger.error("Unable to find virtual InputPlumber keyboard to send input")
		return

	# Send a shift keypress if mode shifted
	if _mode_shift > MODE_SHIFT.OFF:
		virtual_keyboard.send_key("KEY_LEFTSHIFT", true)

	virtual_keyboard.send_key(virtual_key, true)
	virtual_keyboard.send_key(virtual_key, false)

	if _mode_shift > MODE_SHIFT.OFF:
		virtual_keyboard.send_key("KEY_LEFTSHIFT", false)

	# Reset the modeshift if this was a one shot
	if _mode_shift == MODE_SHIFT.ONE_SHOT:
		set_mode_shift(MODE_SHIFT.OFF)


func _find_scroll_containers(child: Node) -> Array[ScrollContainer]:
	var scroll_containers: Array[ScrollContainer]

	if child is ScrollContainer:
		scroll_containers.append(child)
	var parent := child.get_parent()

	# Break at the top-level node
	if parent == get_tree().root:
		return scroll_containers

	scroll_containers.append_array(_find_scroll_containers(parent))
	return scroll_containers


# Handles normal character inputs
func _handle_native(key: KeyboardKeyConfig) -> void:
	if instance.context.target == null:
		logger.warn("Keyboard target not set, nowhere to send key input.")
		return
	var target = instance.context.target
	logger.debug("Found target:", target)

	# Get the input event based on mode shift
	var event := key.input
	if _mode_shift > MODE_SHIFT.OFF and key.mode_shift_input:
		event = key.mode_shift_input

	# Get the character to send to the target
	var character := String.chr(event.unicode)
	logger.debug("Found character to send:", character)
	if _mode_shift == MODE_SHIFT.ONE_SHOT:
		set_mode_shift(MODE_SHIFT.OFF)
	
	# If no character was found for the key, then it is a special character
	# like shift, alt, etc.
	if event.unicode == 0 or character == "":
		_handle_native_action(key)
		return

	# Update the target text with the given character
	if target is TextEdit:
		var text_edit := instance.context.target as TextEdit
		text_edit.insert_text_at_caret(character)
		return
	
	if target is LineEdit:
		var line_edit := instance.context.target as LineEdit
		line_edit.insert_text_at_caret(character)
		line_edit.text_changed.emit(line_edit.text) # insert_text doesn't fire this signal
		return

	logger.warn("Keyboard target is not a supported type. Can't send key input.")


# Handles action key inputs like shift, alt, ctrl, etc.
func _handle_native_action(key: KeyboardKeyConfig) -> void:
	if not instance.context:
		return
	var target = instance.context.target
	match key.input.keycode:
		KEY_LEFT:
			if target != null and target is LineEdit:
				var line_edit := target as LineEdit
				if line_edit.caret_column > 0:
					line_edit.caret_column -= 1
		KEY_RIGHT:
			if target != null and target is LineEdit:
				var line_edit := target as LineEdit
				if line_edit.caret_column < line_edit.text.length():
					line_edit.caret_column += 1
		KEY_SHIFT:
			if _mode_shift > MODE_SHIFT.OFF:
				set_mode_shift(MODE_SHIFT.OFF)
				return
			set_mode_shift(MODE_SHIFT.ONE_SHOT)
			return
		KEY_CAPSLOCK:
			if _mode_shift > MODE_SHIFT.OFF:
				set_mode_shift(MODE_SHIFT.OFF)
				return
			set_mode_shift(MODE_SHIFT.ON)
			return
		KEY_BACKSPACE:
			if target != null and target is TextEdit:
				var text_edit := target as TextEdit
				text_edit.backspace()
			if target != null and target is LineEdit:
				var line_edit := target as LineEdit
				line_edit.delete_char_at_caret()
				# Upon delete, the LineEdit grabs focus
			return
		KEY_ENTER:
			instance.context.submitted.emit()
			if instance.context.close_on_submit:
				instance.close()
			return


# Handle special keys that are not part of a real keyboard
func _handle_special(key: KeyboardKeyConfig) -> void:
	if key.action == key.ACTION.CLOSE_KEYBOARD:
		instance.close()
		return


# Handle cases where the KeyboardContext is set to INPUT_MAPPING
func _handle_input_map(key: KeyboardKeyConfig) -> void:
	# Get the input event based on mode shift
	var event := key.input
	if _mode_shift > MODE_SHIFT.OFF and key.mode_shift_input:
		event = key.mode_shift_input

	# Handle cases where the user wants to select a mode-shifted key. 
	# If the user selects SHIFT twice, select shift as the input
	if event.keycode == KEY_SHIFT and _mode_shift == MODE_SHIFT.OFF:
		set_mode_shift(MODE_SHIFT.ONE_SHOT)
		return

	# Create an InputPlumber event for the selected key
	var input_plumber_event := InputPlumberEvent.from_event(event)
	set_mode_shift(MODE_SHIFT.OFF)
	instance.context.keymap_input_selected.emit(input_plumber_event)
	instance.close()
