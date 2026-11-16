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

	# Navigation from any source. A physical keyboard sends arrow keys as
	# InputEventKey while the controller dpad arrives as ui_* InputEventAction
	# events translated by InputPlumber; both must keep moving the controller
	# focus ring from the last used key even after typing or touch hid it.
	if event is InputEventKey and event.pressed and not event.echo:
		var key_event := event as InputEventKey
		match key_event.keycode:
			KEY_LEFT:
				_navigate_or_swallow("left")
				return
			KEY_RIGHT:
				_navigate_or_swallow("right")
				return
			KEY_UP:
				_navigate_or_swallow("up")
				return
			KEY_DOWN:
				_navigate_or_swallow("down")
				return
		var typed := _pad_button_for_text(String.chr(key_event.unicode))
		if typed != null:
			# Remember the typed digit as the ring position and drop focus
			# without letting _hide_focus_ring overwrite it with the key that
			# merely still held focus from before.
			_ring_key = typed
			var focused_typed := get_viewport().gui_get_focus_owner()
			if focused_typed and osk.is_ancestor_of(focused_typed):
				focused_typed.release_focus()
		else:
			var focused_key := get_viewport().gui_get_focus_owner()
			if focused_key and osk.is_ancestor_of(focused_key):
				_ring_key = focused_key
		_hide_focus_ring()
		return

	# Touch or mouse use hides the controller ring like the keyboard does.
	if event is InputEventScreenTouch or event is InputEventMouseButton:
		_hide_focus_ring()
		return

	if event.is_action_pressed("ui_left"):
		_navigate_or_swallow("left")
	elif event.is_action_pressed("ui_right"):
		_navigate_or_swallow("right")
	elif event.is_action_pressed("ui_up"):
		_navigate_or_swallow("up")
	elif event.is_action_pressed("ui_down"):
		_navigate_or_swallow("down")


# Runs _navigate_from_ring for the given direction ("left", "right", "up" or
# "down") and consumes the event when it acted. Consuming prevents the global
# input manager from grabbing an unrelated control when the pad has no focus.
func _navigate_or_swallow(direction: String) -> void:
	if _navigate_from_ring(direction):
		get_viewport().set_input_as_handled()


# Moves the controller focus from the remembered pad key in the requested
# direction when nothing on the pad currently holds focus: the ring was hidden
# by touch, mouse or keyboard typing and the arrow press both reveals it and
# moves it. Returns true when the event was acted upon. Godot's built-in
# navigation would otherwise need the key to already be focused, which would
# silently eat the first arrow press after any touch or typing.
func _navigate_from_ring(direction: String) -> bool:
	if not is_instance_valid(_ring_key) or get_viewport().gui_get_focus_owner() != null:
		return false
	var next: NodePath
	match direction:
		"left":
			next = _ring_key.focus_neighbor_left
		"right":
			next = _ring_key.focus_neighbor_right
		"up":
			next = _ring_key.focus_neighbor_top
		"down":
			next = _ring_key.focus_neighbor_bottom
	if next.is_empty():
		return false
	_ring_key.grab_focus()
	var target := _ring_key.get_node_or_null(next) as Control
	if target == null or not target.is_visible_in_tree():
		return true
	target.grab_focus()
	# Re-assert after the current event finishes: the global input manager,
	# which sees the same event earlier, queues its own deferred grab_focus
	# when nothing is focused. Queued first, it would otherwise win. Ours is
	# queued now, so it runs last and the ring lands where the user expects.
	target.grab_focus.call_deferred()
	return true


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
