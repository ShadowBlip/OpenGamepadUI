extends Control
class_name PinSetupMenu

## Full-screen dialog for choosing a new device PIN.
##
## Opened from the settings menu and displayed over the whole screen. The
## user enters a new 6-digit code, then enters it a second time to confirm.
## On success the code is stored and the PIN lock is enabled. The dialog can
## be dismissed at any time with the cancel button, the gamepad B button, or
## the Escape key, which leaves the previous configuration untouched.

var keyboard_instance := load("res://core/global/keyboard_instance.tres") as KeyboardInstance

# The keyboard context routing numpad input into the PIN field.
var _context: KeyboardContext
# 1 = entering the new PIN, 2 = confirming it.
var _stage := 1
var _first_pin := ""
# Set once the PIN has been saved; blocks input during the goodbye message.
var _done := false
# Set while the "PINs did not match" message is displayed.
var _busy := false
# The numpad key the focus ring was on before touch/mouse/keyboard input
# hid it; see the matching logic in the lock menu.
var _ring_key: Control
var logger := Log.get_logger("PinSetupMenu", Log.LEVEL.INFO)

@onready var osk := $%Keyboard as OnScreenKeyboard
@onready var pin_field := $%PinInput as LineEdit
@onready var msg_label := $%MsgLabel as Label
@onready var title_label := $%TitleLabel as Label
@onready var cancel_button := $%CancelButton as Button


func _ready() -> void:
	pin_field.text_changed.connect(_on_pin_text_changed)
	cancel_button.pressed.connect(_close)
	# Take input away from the settings menu behind this dialog and route
	# the numpad into the PIN field, exactly like the lock menu does.
	get_viewport().gui_release_focus()
	_context = KeyboardContext.new(KeyboardContext.TYPE.GODOT, pin_field, false)
	_context.submitted.connect(_on_submitted)
	keyboard_instance.set_context(_context)
	logger.info("Setup dialog opened")
	osk.open()


func _exit_tree() -> void:
	if keyboard_instance.context == _context:
		keyboard_instance.set_context(null)


func _close() -> void:
	if _done:
		return
	logger.info("Setup dialog cancelled")
	queue_free()


# Automatically advance once all 6 digits have been entered.
func _on_pin_text_changed(new_text: String) -> void:
	if not _busy and not _done:
		msg_label.text = ""
	if new_text.length() >= 6:
		_advance()


func _on_submitted() -> void:
	if not _done and not _busy and pin_field.text.length() < 6:
		msg_label.text = "PIN must be 6 digits"


func _advance() -> void:
	if _done or _busy:
		return
	if _stage == 1:
		_first_pin = pin_field.text
		_stage = 2
		pin_field.text = ""
		title_label.text = "Enter the PIN again"
		return

	if pin_field.text == _first_pin:
		_done = true
		PinLock.set_pin(_first_pin, PinLock.generate_salt())
		PinLock.set_enabled(true)
		title_label.text = "PIN saved!"
		msg_label.text = ""
		logger.info("New PIN configured, lock enabled")
		if keyboard_instance.context == _context:
			keyboard_instance.set_context(null)
		await get_tree().create_timer(1.0).timeout
		queue_free()
		return

	# Mismatch: shake the keypad and start over.
	_busy = true
	msg_label.text = "The PINs did not match. Start again."
	logger.info("PIN confirmation mismatch")
	var tween := create_tween()
	var origin := osk.position
	tween.tween_property(osk, "position:x", origin.x + 18.0, 0.05)
	tween.tween_property(osk, "position:x", origin.x - 18.0, 0.05)
	tween.tween_property(osk, "position:x", origin.x + 12.0, 0.05)
	tween.tween_property(osk, "position:x", origin.x - 12.0, 0.05)
	tween.tween_property(osk, "position:x", origin.x, 0.05)

	await get_tree().create_timer(1.2).timeout
	_stage = 1
	_first_pin = ""
	pin_field.text = ""
	title_label.text = "Set a new 6-digit PIN"
	msg_label.text = ""
	_busy = false


func _input(event: InputEvent) -> void:
	if _done:
		return

	# B / Escape / the on-screen Cancel button dismiss the dialog. The event
	# is swallowed so the settings menu behind does not also go back.
	if _is_back(event):
		get_viewport().set_input_as_handled()
		_close()
		return

	# Keep the controller focus ring hidden while touch/mouse/keyboard is
	# being used; the ring returns as soon as the controller is used again.
	if event is InputEventScreenTouch or event is InputEventMouseButton \
			or event is InputEventKey:
		var focused := get_viewport().gui_get_focus_owner()
		if focused and osk.is_ancestor_of(focused):
			_ring_key = focused
			focused.release_focus()
	elif event is InputEventJoypadButton or event is InputEventJoypadMotion:
		if is_instance_valid(_ring_key) and get_viewport().gui_get_focus_owner() == null:
			_ring_key.grab_focus()


func _is_back(event: InputEvent) -> bool:
	if event is InputEventKey and event.pressed and not event.echo:
		return event.keycode == KEY_ESCAPE
	if event is InputEventJoypadButton and event.pressed:
		return event.button_index == JOY_BUTTON_B
	if event is InputEventAction and event.pressed:
		return event.action == "ui_cancel"
	return false


# Let a physical keyboard type the PIN directly into the field, matching the
# lock menu.
func _unhandled_input(event: InputEvent) -> void:
	if _done or _busy or not (event is InputEventKey and event.pressed and not event.echo):
		return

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
