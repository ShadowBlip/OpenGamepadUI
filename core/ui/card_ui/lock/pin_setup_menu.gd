extends Control
class_name PinSetupMenu

## Full-screen dialog for changing or removing the device PIN.
##
## Opened from the settings menu and displayed over the whole screen. When a
## PIN already exists the user must enter it correctly before any change can
## be made. For MODE_CHANGE the new code is then entered twice to confirm;
## for MODE_REMOVE the lock is cleared as soon as the current code matches.
## The dialog can be dismissed at any time with the cancel button or the
## Escape key, which leaves the previous configuration untouched. The gamepad
## B button types backspace instead, so holding it for B_HOLD_CANCEL_MS
## cancels the dialog.

## Asking for a new code (enter + confirm).
const MODE_CHANGE := 0
## Removing the stored code after verifying it.
const MODE_REMOVE := 1
## How long B must be held to cancel the dialog.
const B_HOLD_CANCEL_MS := 600

## Which operation this dialog performs. Must be set before adding the
## dialog to the tree (in _ready it is read to build the first stage).
var mode := MODE_CHANGE

var keyboard_instance := load("res://core/global/keyboard_instance.tres") as KeyboardInstance
var input_plumber := load("res://core/systems/input/input_plumber.tres") as InputPlumberInstance

# The keyboard context routing numpad input into the PIN field.
var _context: KeyboardContext
# 0 = verifying the current PIN, 1 = entering a new PIN, 2 = confirming it.
# Stage 0 is skipped when no PIN is stored yet.
var _stage := 0
var _first_pin := ""
# Set once the operation completed; blocks input during the goodbye message.
var _done := false
# Set while an error message is displayed and input is paused.
var _busy := false
# Time the B press started; on release a short press deletes a digit and a
# long one cancels the dialog. See _pad_back and _process.
var _back_press_ms := 0
# Set once closed: the dialog hides itself and keeps swallowing ogui_east
# events for a moment before freeing (see _close_and_linger).
var _closed := false
var logger := Log.get_logger("PinSetupMenu", Log.LEVEL.INFO)

@onready var osk := $%Keyboard as OnScreenKeyboard
@onready var pin_field := $%PinInput as LineEdit
@onready var msg_label := $%MsgLabel as Label
@onready var title_label := $%TitleLabel as Label
@onready var cancel_button := $%CancelButton as CardButton
@onready var input_manager := get_tree().get_first_node_in_group("input_manager") as InputManager


func _ready() -> void:
	pin_field.text_changed.connect(_on_pin_text_changed)
	cancel_button.pressed.connect(_close)
	# Decide the first stage: existing PINs must be verified before anything
	# can be changed or removed.
	if PinLock.has_pin():
		_stage = 0
		title_label.text = "Enter current PIN"
	else:
		_stage = 1
		title_label.text = "Set a new 6-digit PIN"
	if mode == MODE_REMOVE:
		if PinLock.has_pin():
			title_label.text = "Enter current PIN to remove it"
		else:
			title_label.text = "No PIN is set"
			msg_label.text = "Cancel this dialog to go back"
	# Take input away from the settings menu behind this dialog and route
	# the numpad into the PIN field, exactly like the lock menu does.
	get_viewport().gui_release_focus()
	# Show the typed digits when the user opted in; masked by default.
	pin_field.secret = not PinLock.show_pin()
	_context = KeyboardContext.new(KeyboardContext.TYPE.GODOT, pin_field, false)
	_context.submitted.connect(_on_submitted)
	keyboard_instance.set_context(_context)
	logger.info("Setup dialog opened")
	# Same as the lock menu: button glyphs advertise the controller typing
	# mapping and there is no focus highlight. B deletes instead of closing,
	# so the on-screen Cancel button advertises the long press that still
	# does, and the keyboard's global Y-as-backspace shortcut must not edit
	# the field behind the PIN mapping.
	osk.set_joypad_glyphs_visible(true)
	osk.set_focus_highlight_visible(false)
	osk.y_backspace_enabled = false
	cancel_button.text = ""
	_build_cancel_hint()
	osk.open()


func _exit_tree() -> void:
	osk.y_backspace_enabled = true
	if keyboard_instance.context == _context:
		keyboard_instance.set_context(null)


# The cancel button reads "Cancel (hold <B>)" where the B is the glyph of the
# B-equivalent button on the controller in use (see InputIcon), not a letter.
func _build_cancel_hint() -> void:
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cancel_button.add_child(center)

	var hint := HBoxContainer.new()
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint.add_theme_constant_override("separation", 6)
	center.add_child(hint)

	hint.add_child(_cancel_hint_label("Cancel (hold"))
	var icon := InputIcon.new()
	# Force the controller icon: the hold-to-cancel gesture is pad-only.
	icon.force_type = 2
	icon.path = "joypad/b"
	icon.max_width = cancel_button.get_theme_font_size("font_size") + 10
	hint.add_child(icon)
	hint.add_child(_cancel_hint_label(")"))


func _cancel_hint_label(hint_text: String) -> Label:
	var label := Label.new()
	label.text = hint_text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", cancel_button.get_theme_font_size("font_size"))
	return label


func _close() -> void:
	if _done or _closed:
		return
	logger.info("Setup dialog cancelled")
	_close_and_linger()


# Closing fires on the injected button-release action, and the raw SDL event
# mirroring the same button-up arrives frames later - after a dialog freed
# here would be gone. Menus behind react to that raw release: the settings
# menu pops the General submenu on an ogui_east release and drops the user
# to the top level. So stay in the tree, invisible, swallowing ogui_east
# events until the raw release echo is over.
func _close_and_linger() -> void:
	_closed = true
	visible = false
	var timer := get_tree().create_timer(0.4)
	timer.timeout.connect(queue_free)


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
	# The lockout is shared with the lock screen: verifying the current PIN
	# here is the same attack surface.
	var left := PinLock.lockout_seconds_left()
	if left > 0:
		msg_label.text = "Too many attempts. Try again in %s" % PinLock.format_lockout(left)
		return

	if _stage == 0:
		# Verify the existing code before allowing any change.
		if not PinLock.verify(pin_field.text):
			var locked_for := PinLock.register_failure()
			if locked_for > 0:
				await _show_error("Too many attempts. Try again in %s" % PinLock.format_lockout(locked_for))
			else:
				await _show_error("That PIN is not correct")
			return
		PinLock.reset_failures()
		pin_field.text = ""
		if mode == MODE_REMOVE:
			_done = true
			PinLock.clear_pin()
			PinLock.sync_sleep_guard()
			title_label.text = "PIN removed"
			msg_label.text = ""
			logger.info("PIN removed, lock disabled")
			await get_tree().create_timer(1.0).timeout
			queue_free()
			return
		_stage = 1
		title_label.text = "Set a new 6-digit PIN"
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
		PinLock.sync_sleep_guard()
		title_label.text = "PIN saved!"
		msg_label.text = ""
		logger.info("New PIN configured, lock enabled")
		if keyboard_instance.context == _context:
			keyboard_instance.set_context(null)
		await get_tree().create_timer(1.0).timeout
		queue_free()
		return

	# Mismatch: shake the keypad and start over.
	await _show_error("The PINs did not match. Start again.")
	_stage = 1
	_first_pin = ""
	pin_field.text = ""
	title_label.text = "Set a new 6-digit PIN"


# Shake the keypad, show an error for a moment, then clear the field.
func _show_error(message: String) -> void:
	_busy = true
	msg_label.text = message
	logger.info("Setup error: " + message)
	var tween := create_tween()
	var origin := osk.position
	tween.tween_property(osk, "position:x", origin.x + 18.0, 0.05)
	tween.tween_property(osk, "position:x", origin.x - 18.0, 0.05)
	tween.tween_property(osk, "position:x", origin.x + 12.0, 0.05)
	tween.tween_property(osk, "position:x", origin.x - 12.0, 0.05)
	tween.tween_property(osk, "position:x", origin.x, 0.05)

	await get_tree().create_timer(1.2).timeout
	pin_field.text = ""
	msg_label.text = ""
	_busy = false


func _input(event: InputEvent) -> void:
	if _done:
		return
	if _closed:
		# Swallow the raw release echoes of the button that closed the
		# dialog so they cannot reach the watchers behind (see
		# _close_and_linger).
		if event.is_action("ogui_east"):
			get_viewport().set_input_as_handled()
		return

	# This dialog is added at the scene root, above the input manager, so it
	# receives every raw SDL gamepad event too. While InputPlumber is running
	# each press arrives a second time as the injected ui_* action it sends,
	# and acting on both copies moves the focus ring two cells per press.
	# Ignore the raw ones (they carry no dbus_path meta, unlike InputPlumber's
	# events) and pass them along untouched so the input manager swallows
	# them. Without InputPlumber the raw events are all there is, so they
	# still work. Same rule as InputManager._input.
	if (event is InputEventJoypadButton or event is InputEventJoypadMotion) and not event.has_meta("dbus_path"):
		if input_plumber.is_running():
			# Consume raw button-up events. The injected copy is the only one
			# the dialog needs, and menus behind react to the raw release:
			# the settings menu pops the General submenu on an ogui_east
			# (B) release and would drop the user to the top level.
			if not event.is_pressed():
				get_viewport().set_input_as_handled()
			return

	# The controller types through the PIN mapping (B deletes, or cancels
	# when held) and every other controller event is eaten so nothing can
	# leak to the settings menu behind or trip a global shortcut; Escape and
	# the Cancel button are the only other ways out of the dialog.
	if _pad_input(event):
		return

	# Escape dismisses the dialog on release, and the release is consumed:
	# Escape is bound to ogui_east as well, so letting it through would make
	# the settings menu behind pop the General submenu and drop the user to
	# the top level.
	if event.is_action_released("ogui_east"):
		get_viewport().set_input_as_handled()
		if event is InputEventKey and event.physical_keycode == KEY_ESCAPE:
			_close()
		return


# Controller input, mirroring the lock menu: mapped buttons type (backspace
# deletes, or cancels when held), Enter acts as the on-screen submit, and
# every other controller event is eaten. Returns true when consumed.
func _pad_input(event: InputEvent) -> bool:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER:
			get_viewport().set_input_as_handled()
			if not _busy:
				_on_submitted()
			return true
		# Other keys keep using the normal typing paths.
		return false
	var pin_key := PinLock.pin_key_for(event)
	if pin_key != "":
		get_viewport().set_input_as_handled()
		if pin_key == "back":
			_pad_back(event)
		elif event.pressed:
			_pad_type(pin_key)
		return true
	# Eat every remaining controller event so nothing disturbs the dialog
	# behind the PIN field - notably the ogui_search the input manager
	# injects alongside a plain north press. Guide stays alive.
	if (
		(
			event.has_meta("dbus_path")
			or event is InputEventJoypadButton
			or event is InputEventJoypadMotion
		)
		and not event.is_action("ogui_guide")
	) or (
		event.is_action_pressed("ui_accept")
		or event.is_action_pressed("ogui_south")
		or event.is_action_pressed("ui_left")
		or event.is_action_pressed("ui_right")
		or event.is_action_pressed("ui_up")
		or event.is_action_pressed("ui_down")
	):
		get_viewport().set_input_as_handled()
		return true
	return false


# Types a mapped button's digit, mirroring the physical keyboard path in
# _unhandled_input.
func _pad_type(key: String) -> void:
	if _busy or _done:
		return
	if pin_field.text.length() < 6:
		pin_field.insert_text_at_caret(key)
		pin_field.text_changed.emit(pin_field.text)


# B: the press is remembered, the release decides.
func _pad_back(event: InputEvent) -> void:
	if event.pressed:
		_back_press_ms = Time.get_ticks_msec()
		return
	_finish_back_press()


# Short press deletes a digit; holding past B_HOLD_CANCEL_MS cancels the
# dialog. Deciding on release means a long press to cancel never also
# deletes. Also called from _process for the case where the release event
# is never dispatched to the dialog.
func _finish_back_press() -> void:
	if _back_press_ms == 0:
		return
	var held := Time.get_ticks_msec() - _back_press_ms
	_back_press_ms = 0
	if held >= B_HOLD_CANCEL_MS:
		_close()
		return
	if not _busy and not _done:
		pin_field.delete_char_at_caret()


# Godot can drop the injected button-release action InputPlumber sends before
# it reaches _input, so when InputPlumber is running the dialog also watches
# the input manager's pressed-actions table, which sees every release.
func _process(_delta: float) -> void:
	if _back_press_ms == 0 or not input_plumber.is_running():
		return
	if input_manager == null:
		return
	if input_manager.actions_pressed.get(PinLock.PIN_BACK_ACTION, false):
		return
	_finish_back_press()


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
