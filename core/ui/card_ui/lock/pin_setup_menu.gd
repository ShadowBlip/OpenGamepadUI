extends Control
class_name PinSetupMenu

## Full-screen dialog for changing or removing the device PIN.
##
## Opened from the settings menu and displayed over the whole screen. When a
## PIN already exists the user must enter it correctly before any change can
## be made. For MODE_CHANGE the new code is then entered twice to confirm;
## for MODE_REMOVE the lock is cleared as soon as the current code matches.
## The dialog can be dismissed at any time with the cancel button, the
## gamepad B button, or the Escape key, which leaves the previous
## configuration untouched. In privacy mode B types backspace instead, so
## holding it for B_HOLD_CANCEL_MS cancels the dialog.

## Asking for a new code (enter + confirm).
const MODE_CHANGE := 0
## Removing the stored code after verifying it.
const MODE_REMOVE := 1
## How long B must be held in privacy mode to cancel the dialog.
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
# Time the privacy-mode B press started; on release a short press deletes a
# digit and a long one cancels the dialog. See _privacy_back and _process.
var _back_press_ms := 0
# The numpad key the focus ring was on before touch/mouse/keyboard input
# hid it; see the matching logic in the lock menu.
var _ring_key: Control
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
	_context = KeyboardContext.new(KeyboardContext.TYPE.GODOT, pin_field, false)
	_context.submitted.connect(_on_submitted)
	keyboard_instance.set_context(_context)
	logger.info("Setup dialog opened")
	# Privacy mode visuals, same as the lock menu: button glyphs on the keys,
	# no focus highlight while typing. B deletes instead of closing, so the
	# on-screen Cancel button advertises the long press that still does.
	var privacy := PinLock.privacy_mode()
	osk.set_joypad_glyphs_visible(privacy)
	osk.set_focus_highlight_visible(not privacy)
	# Privacy mode: the keyboard's global Y-as-backspace shortcut must not
	# edit the field behind the PIN mapping, same rule as the lock menu.
	osk.y_backspace_enabled = not privacy
	if privacy:
		cancel_button.text = "Cancel (hold B)"
	osk.open()


func _exit_tree() -> void:
	osk.y_backspace_enabled = true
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
			return

	# Privacy mode takes over all controller input before the back check:
	# mapped buttons type (B deletes, or cancels when held), so Escape and
	# the Cancel button are the only other ways out of the dialog.
	if PinLock.privacy_mode() and _privacy_input(event):
		return

	# Outside privacy mode the ring and keys still need navigation and
	# activation, but no other controller input may leak to the settings
	# menu behind or to global shortcuts (ogui_search rides a lone north,
	# the quick bar rides a south with the guide modifier). Guide stays
	# alive. Same rule as the lock menu.
	if not PinLock.privacy_mode() and _swallow_controller_event(event):
		return

	# B / Escape / the on-screen Cancel button dismiss the dialog. The event
	# is swallowed so the settings menu behind does not also go back.
	if _is_back(event):
		get_viewport().set_input_as_handled()
		_close()
		return

	# Same focus-ring behaviour as the lock menu: arrows and the dpad keep
	# (or restore) the ring, typing and touching hide it while remembering
	# where the last used key was. Direction events are checked first:
	# is_action_pressed() matches both InputPlumber's ui_* actions from the
	# dpad and the arrow InputEventKeys of a physical keyboard, so both take
	# the identical path and continue from the last typed number.
	if event.is_action_pressed("ui_left"):
		_navigate_or_swallow("left")
		return
	if event.is_action_pressed("ui_right"):
		_navigate_or_swallow("right")
		return
	if event.is_action_pressed("ui_up"):
		_navigate_or_swallow("up")
		return
	if event.is_action_pressed("ui_down"):
		_navigate_or_swallow("down")
		return

	if event is InputEventKey and event.pressed and not event.echo:
		var key_event := event as InputEventKey
		# Enter presses the selected pad button, like A on a controller.
		if key_event.keycode == KEY_ENTER or key_event.keycode == KEY_KP_ENTER:
			_press_selected_key_or_submit()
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

	if event is InputEventScreenTouch or event is InputEventMouseButton:
		_hide_focus_ring()
		return


# Enter behaves like the controller A button: it presses whatever button the
# focus ring is currently on (including Cancel). When nothing is selected it
# falls back to the on-screen submit behaviour. Mirrors the lock menu.
func _press_selected_key_or_submit() -> void:
	get_viewport().set_input_as_handled()
	if _busy:
		return
	var focused := get_viewport().gui_get_focus_owner()
	if focused is Button and is_instance_valid(focused) and focused.is_visible_in_tree():
		(focused as Button).pressed.emit()
		if is_instance_valid(focused):
			(focused as Button).button_up.emit()
		return
	_on_submitted()


# Runs _navigate_from_ring for the given direction and consumes the event when
# it acted, so the global input manager cannot grab an unrelated control.
func _navigate_or_swallow(direction: String) -> void:
	if _navigate_from_ring(direction):
		get_viewport().set_input_as_handled()


# Moves the controller focus one key in the requested direction, always
# continuing from the last used key: the pad button that currently holds
# focus, or the key remembered in _ring_key when typing or touch has hidden
# the ring. Mirrors the helper in the lock menu.
func _navigate_from_ring(direction: String) -> bool:
	var origin := _ring_key
	var focused := get_viewport().gui_get_focus_owner()
	if focused and osk.is_ancestor_of(focused):
		origin = focused
	if not is_instance_valid(origin):
		return false
	var next: NodePath
	match direction:
		"left":
			next = origin.focus_neighbor_left
		"right":
			next = origin.focus_neighbor_right
		"up":
			next = origin.focus_neighbor_top
		"down":
			next = origin.focus_neighbor_bottom
	if next.is_empty():
		return false
	origin.grab_focus()
	var target := origin.get_node_or_null(next) as Control
	if target == null or not target.is_visible_in_tree():
		return true
	target.grab_focus()
	# Deferred re-assert so our grab lands after the global input manager's
	# deferred _find_focus grab, which it queues when nothing is focused.
	# Mirrors the helper in the lock menu.
	target.grab_focus.call_deferred()
	_ring_key = target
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


# Privacy mode controller input, mirroring the lock menu: mapped buttons type
# (backspace deletes), Enter acts as the on-screen submit, and A or any
# navigation event is eaten so the focus ring cannot move or highlight.
# Returns true when the event was consumed.
func _privacy_input(event: InputEvent) -> bool:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER:
			get_viewport().set_input_as_handled()
			if not _busy:
				_on_submitted()
			return true
		# Other keys keep using the normal typing paths.
		return false
	var privacy_key := PinLock.privacy_key_for(event)
	if privacy_key != "":
		get_viewport().set_input_as_handled()
		if privacy_key == "back":
			_privacy_back(event)
		elif event.pressed:
			_privacy_type(privacy_key)
		return true
	# Privacy mode: eat every remaining controller event so nothing disturbs
	# the dialog behind the PIN field - notably the ogui_search the input
	# manager injects alongside a plain north press. Guide stays alive.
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


# Eats every controller event this dialog does not need, presses and releases
# alike, so no global shortcut can fire over it: the input manager injects
# ogui_search alongside a lone north press and the quick bar alongside a
# south pressed with the guide modifier. The ui_* navigation and activation
# actions and Guide are kept. Same rule as the lock menu.
func _swallow_controller_event(event: InputEvent) -> bool:
	if not (
		event.has_meta("dbus_path")
		or event is InputEventJoypadButton
		or event is InputEventJoypadMotion
	):
		return false
	if (
		event.is_action("ui_left")
		or event.is_action("ui_right")
		or event.is_action("ui_up")
		or event.is_action("ui_down")
		or event.is_action("ui_accept")
		or event.is_action("ui_cancel")
		or event.is_action("ogui_guide")
	):
		return false
	get_viewport().set_input_as_handled()
	return true


# Types a mapped button's digit, mirroring the physical keyboard path in
# _unhandled_input.
func _privacy_type(key: String) -> void:
	if _busy or _done:
		return
	if pin_field.text.length() < 6:
		pin_field.insert_text_at_caret(key)
		pin_field.text_changed.emit(pin_field.text)


# B in privacy mode: the press is remembered, the release decides.
func _privacy_back(event: InputEvent) -> void:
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
	if input_manager.actions_pressed.get(PinLock.PRIVACY_BACK_ACTION, false):
		return
	_finish_back_press()


func _is_back(event: InputEvent) -> bool:
	if event is InputEventKey and event.pressed and not event.echo:
		return event.keycode == KEY_ESCAPE
	if event is InputEventJoypadButton and event.pressed:
		return event.button_index == JOY_BUTTON_B
	if event is InputEventAction and event.pressed:
		# InputPlumber injects the B button as ogui_east (not ui_cancel).
		return event.action == "ui_cancel" or event.action == "ogui_east"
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
