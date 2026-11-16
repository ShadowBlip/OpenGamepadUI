extends Control
class_name PinLockMenu

## Full-screen PIN entry lock menu.
##
## Displays an always-visible numeric keypad which can be operated with a
## controller, touch, mouse, or a physical keyboard. The menu is shown by a
## [VisibilityManager] when the pin lock state is pushed onto the menu state
## machine; entering the correct PIN pops the state to unlock the device.

## Emitted when the correct PIN has been entered and the lock is dismissed.
signal unlocked

## The [State] which causes this menu to be displayed.
@export var state: State

var menu_state_machine := preload("res://assets/state/state_machines/menu_state_machine.tres") as StateMachine
var keyboard_instance := load("res://core/global/keyboard_instance.tres") as KeyboardInstance

# The keyboard context routing numpad input into the PIN field.
var _context: KeyboardContext
# Whether entry is temporarily paused after a wrong PIN.
var _cooldown := false
# The numpad key the controller focus ring was on before it got hidden by
# touch, mouse, or keyboard input; the ring returns to it on controller use.
var _ring_key: Control
var logger := Log.get_logger("PinLockMenu", Log.LEVEL.INFO)

@onready var osk := $%Keyboard as OnScreenKeyboard
@onready var pin_field := $%PinInput as LineEdit
@onready var error_label := $%ErrorLabel as Label


func _ready() -> void:
	pin_field.text_changed.connect(_on_pin_text_changed)


func _exit_tree() -> void:
	# Release the keyboard context if we are being removed while locking.
	if keyboard_instance.context == _context:
		keyboard_instance.set_context(null)


## Called when the menu becomes visible (the lock state was entered).
func _on_entered() -> void:
	logger.info("Lock menu entered")
	pin_field.text = ""
	error_label.text = ""
	# Route keypad input into the PIN field. The keyboard must not close when
	# the submit key is pressed: it is the only way to enter a new PIN after
	# an incorrect one.
	_context = KeyboardContext.new(KeyboardContext.TYPE.GODOT, pin_field, false)
	_context.submitted.connect(_on_submitted)
	keyboard_instance.set_context(_context)
	logger.info("Context set, target:", _context.target)
	# Grab focus on the first key of the numpad.
	osk.open()


## Called when the menu is hidden (the lock state was popped).
func _on_exited() -> void:
	logger.info("Lock menu exited")
	if keyboard_instance.context == _context:
		keyboard_instance.set_context(null)


# Automatically submit once all 6 digits have been entered.
func _on_pin_text_changed(new_text: String) -> void:
	# Don't wipe the "Incorrect PIN" message while the wrong-PIN clear of the
	# field re-triggers this signal during the cooldown.
	if not _cooldown:
		error_label.text = ""
	if new_text.length() >= 6:
		_try_submit()


func _on_submitted() -> void:
	_try_submit()


func _try_submit() -> void:
	if _cooldown:
		return
	# Submitting early (fewer than 6 digits) only shows an error: the field is
	# kept so the user can finish entering.
	if pin_field.text.length() < 6:
		error_label.text = "PIN must be 6 digits"
		return
	if PinLock.verify(pin_field.text):
		_unlock()
		return
	_on_wrong_pin()


func _unlock() -> void:
	logger.info("Unlock submitted, popping lock state")
	menu_state_machine.remove_state(state)
	unlocked.emit()


# Show an error, shake the keypad, and briefly ignore input.
func _on_wrong_pin() -> void:
	logger.info("Wrong PIN, starting cooldown")
	_cooldown = true
	pin_field.text = ""
	error_label.text = "Incorrect PIN, try again"
	# Deaden the keypad for the duration of the cooldown.
	if keyboard_instance.context == _context:
		keyboard_instance.set_context(null)

	var tween := create_tween()
	var origin := osk.position
	tween.tween_property(osk, "position:x", origin.x + 18.0, 0.05)
	tween.tween_property(osk, "position:x", origin.x - 18.0, 0.05)
	tween.tween_property(osk, "position:x", origin.x + 12.0, 0.05)
	tween.tween_property(osk, "position:x", origin.x - 12.0, 0.05)
	tween.tween_property(osk, "position:x", origin.x, 0.05)

	# Re-enable entry after the cooldown if we are still the visible menu.
	await get_tree().create_timer(1.5).timeout
	_cooldown = false
	error_label.text = ""
	logger.info("Cooldown done, input re-enabled")
	if is_visible_in_tree() and keyboard_instance.context != _context:
		keyboard_instance.set_context(_context)
		osk.open()


# Hide the controller focus ring when input arrives from touch, mouse, or the
# physical keyboard, and bring it back when the controller is used again.
# Arrow keys navigate the pad exactly like the dpad does, so they restore the
# ring instead of hiding it. Typing a digit keeps the (hidden) reference key
# pointing at the pad button for that digit, so the next arrow press
# continues from the last typed number instead of jumping to the corner.
func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return

	if event is InputEventKey and event.pressed and not event.echo:
		var key_event := event as InputEventKey
		if key_event.keycode in [KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT]:
			if get_viewport().gui_get_focus_owner() == null and is_instance_valid(_ring_key):
				_ring_key.grab_focus()
			return
		var typed := _pad_button_for_text(String.chr(key_event.unicode))
		if typed != null:
			_ring_key = typed
		else:
			var focused_key := get_viewport().gui_get_focus_owner()
			if focused_key and osk.is_ancestor_of(focused_key):
				_ring_key = focused_key
		_hide_focus_ring()
		return

	if event is InputEventScreenTouch or event is InputEventMouseButton:
		_hide_focus_ring()
		return

	if event is InputEventJoypadButton or event is InputEventJoypadMotion:
		if is_instance_valid(_ring_key) and get_viewport().gui_get_focus_owner() == null:
			_ring_key.grab_focus()


# Removes the focus ring, remembering which pad key held it.
func _hide_focus_ring() -> void:
	var focused := get_viewport().gui_get_focus_owner()
	if focused and osk.is_ancestor_of(focused):
		_ring_key = focused
		focused.release_focus()


# Returns the numpad button whose label is the given character, if any.
func _pad_button_for_text(char: String) -> Button:
	if char.length() != 1:
		return null
	for button in osk.find_children("*", "Button", true, false):
		if (button as Button).text == char:
			return button as Button
	return null


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return

	# Swallow any clicks or touches outside the keypad: the lock can only be
	# dismissed by entering the correct PIN.
	if event is InputEventScreenTouch or (event is InputEventMouseButton and event.pressed):
		get_viewport().set_input_as_handled()
		return

	# Let a physical keyboard type the PIN directly into the field.
	if _cooldown or not (event is InputEventKey and event.pressed and not event.echo):
		return

	# Handle digit keys (both the top row and the numpad).
	if event.unicode >= 48 and event.unicode <= 57:
		get_viewport().set_input_as_handled()
		if pin_field.text.length() < 6:
			pin_field.insert_text_at_caret(String.chr(event.unicode))
			pin_field.text_changed.emit(pin_field.text)
		return

	match event.keycode:
		KEY_BACKSPACE:
			get_viewport().set_input_as_handled()
			pin_field.delete_char_at_caret()
		KEY_ENTER, KEY_KP_ENTER:
			get_viewport().set_input_as_handled()
			_try_submit()
