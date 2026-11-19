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
var gamescope := load("res://core/systems/gamescope/gamescope.tres") as GamescopeInstance
var input_plumber := load("res://core/systems/input/input_plumber.tres") as InputPlumberInstance
var global_state_machine := preload("res://assets/state/state_machines/global_state_machine.tres") as StateMachine
var in_game_state := preload("res://assets/state/states/in_game.tres") as State
var popup_state_machine := preload("res://assets/state/state_machines/popup_state_machine.tres") as StateMachine
var osk_state := preload("res://assets/state/states/osk.tres") as State

# The keyboard context routing numpad input into the PIN field.
var _context: KeyboardContext
# Whether entry is temporarily paused after a wrong PIN.
var _cooldown := false
# Whether the wrong-attempt lockout is running: the keypad stays dead and
# the error label counts down. See PinLock.register_failure.
var _locked := false
# Last lockout second written to the error label, to redraw it once a second
# instead of every frame.
var _lock_shown_sec := -1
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
	_close_ui_osk()
	pin_field.text = ""
	error_label.text = ""
	# Show the typed digits when the user opted in; masked by default.
	pin_field.secret = not PinLock.show_pin()
	# Route keypad input into the PIN field. The keyboard must not close when
	# the submit key is pressed: it is the only way to enter a new PIN after
	# an incorrect one.
	_context = KeyboardContext.new(KeyboardContext.TYPE.GODOT, pin_field, false)
	_context.submitted.connect(_on_submitted)
	keyboard_instance.set_context(_context)
	logger.info("Context set, target:", _context.target)
	# Privacy mode: advertise the controller mapping with button glyphs and
	# hide the focus highlight so typing reveals nothing; normal mode keeps
	# the focus ring and default key icons.
	var privacy := PinLock.privacy_mode()
	# In privacy mode every controller press belongs to the PIN mapping, so
	# the keyboard's global Y-as-backspace shortcut must stay out of the
	# field: without this the press that types 0 (reported as north by
	# Xbox-style pads) would delete its own digit on release.
	osk.y_backspace_enabled = not privacy
	osk.set_joypad_glyphs_visible(privacy)
	osk.set_focus_highlight_visible(not privacy)
	# Grab focus on the first key of the numpad.
	osk.open()
	# Take controller input from a running game so the keypad is usable.
	_route_input_to_lock(true)
	# A lockout recorded before a restart takes effect immediately.
	if PinLock.lockout_seconds_left() > 0:
		_enter_lockout()


## Called when the menu is hidden (the lock state was popped).
func _on_exited() -> void:
	logger.info("Lock menu exited")
	_route_input_to_lock(false)
	osk.y_backspace_enabled = true
	if keyboard_instance.context == _context:
		keyboard_instance.set_context(null)


# Closes the card UI's on-screen keyboard before the lock is shown. It renders
# with a high z-index above every menu, so an open keyboard would cover the
# keypad, and one left open across a suspend stays on screen after resume as a
# dead, input-transparent ghost over the whole UI. Hiding it synchronously
# matters: the animated close runs its fade/slide tweens, and a suspend that
# fires right after the lock is pushed (the sleep-hook case) freezes those
# mid-flight with the keyboard still visible.
func _close_ui_osk() -> void:
	popup_state_machine.remove_state(osk_state)
	for node in get_tree().get_nodes_in_group("osk"):
		var keyboard := node as OnScreenKeyboard
		if keyboard == null or keyboard == osk:
			continue
		keyboard.visible = false
		# The fade effect animates the root's alpha; reset it so the keyboard
		# cannot reappear half-faded.
		keyboard.modulate = Color.WHITE
		var panel := keyboard.get_node_or_null("MarginContainer/PanelContainer") as CanvasItem
		if panel != null:
			panel.visible = false


# Over a running game, InputPlumber passes gamepad events to the game and
# gamescope keeps X11 input focus off our window, so the lock would see no
# controller input. Repeat the handoff the card UI performs when leaving the
# in-game state: take the full intercept and the input focus while shown,
# hand both back when hidden. If the game exited while the lock was up, the
# card UI already restored its own routing and the same values are applied
# again here, which is exactly what that state wants.
func _route_input_to_lock(grab: bool) -> void:
	if not global_state_machine.has_state(in_game_state):
		return
	input_plumber.set_intercept_mode(
		InputPlumberInstance.INTERCEPT_MODE_ALL if grab
		else InputPlumberInstance.INTERCEPT_MODE_PASS
	)
	var xwayland := gamescope.get_xwayland(gamescope.XWAYLAND_TYPE_OGUI)
	if xwayland == null:
		return
	var ogui_windows := xwayland.get_windows_for_pid(OS.get_process_id())
	if ogui_windows.is_empty():
		return
	xwayland.set_input_focus(ogui_windows[0], 1 if grab else 0)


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
	if _cooldown or _locked:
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
	PinLock.reset_failures()
	menu_state_machine.remove_state(state)
	unlocked.emit()


# Show an error, shake the keypad, and briefly ignore input. Once the free
# attempts are used up the failure also starts a lockout which replaces the
# brief cooldown.
func _on_wrong_pin() -> void:
	var locked_for := PinLock.register_failure()
	logger.info("Wrong PIN, lockout=%d s" % locked_for)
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
	if PinLock.lockout_seconds_left() > 0:
		_enter_lockout()
		return
	error_label.text = ""
	logger.info("Cooldown done, input re-enabled")
	if is_visible_in_tree() and keyboard_instance.context != _context:
		keyboard_instance.set_context(_context)
		osk.open()


# Keeps the keypad dead for the wrong-attempt lockout, counting the remaining
# time down in the error label.
func _enter_lockout() -> void:
	logger.info("Lockout started, %d s left" % PinLock.lockout_seconds_left())
	_locked = true
	_lock_shown_sec = -1
	pin_field.text = ""
	if keyboard_instance.context == _context:
		keyboard_instance.set_context(null)
	set_process(true)
	_tick_lockout()


func _process(_delta: float) -> void:
	if _locked:
		_tick_lockout()


func _tick_lockout() -> void:
	var left := PinLock.lockout_seconds_left()
	if left <= 0:
		_locked = false
		set_process(false)
		error_label.text = ""
		logger.info("Lockout expired, input re-enabled")
		if is_visible_in_tree() and keyboard_instance.context != _context:
			keyboard_instance.set_context(_context)
			osk.open()
		return
	if left != _lock_shown_sec:
		_lock_shown_sec = left
		error_label.text = "Too many attempts. Try again in %s" % PinLock.format_lockout(left)


# Hide the controller focus ring when input arrives from touch, mouse, or the
# physical keyboard, and bring it back when the dpad or arrow keys are used
# again. Navigation is unified across every input source so the ring always
# continues from the last key used, whether it was pressed on the pad or
# typed on a keyboard. Enter acts like the controller A button: it presses
# the button the ring is on, or submits the PIN when nothing is selected.
func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return

	# Privacy mode takes over all controller input first: mapped buttons type
	# digits, everything that could move or reveal the focus ring is eaten.
	if PinLock.privacy_mode() and _privacy_input(event):
		return

	# Outside privacy mode the ring and the on-screen keys still need their
	# navigation and activation events, but nothing else may leak past the
	# lock: the input manager injects global shortcuts alongside plain
	# presses (ogui_search rides a lone north, the quick bar rides a south
	# pressed with the guide modifier) and those would act on the menus
	# behind. Guide stays alive, it opens the quick menu like anywhere else.
	if not PinLock.privacy_mode() and _swallow_controller_event(event):
		return

	# Direction navigation comes first. is_action_pressed() matches both the
	# ui_* action events InputPlumber delivers for the controller dpad and
	# the arrow InputEventKeys a physical keyboard sends, because the InputMap
	# maps both to the same actions. Keyboard arrows therefore take the exact
	# same path as the dpad and continue from the last typed number.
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

	# Touch or mouse use hides the controller ring like the keyboard does.
	if event is InputEventScreenTouch or event is InputEventMouseButton:
		_hide_focus_ring()
		return


# Enter behaves like the controller A button: it presses whatever button the
# focus ring is currently on. When nothing is selected it submits the entered
# PIN instead.
func _press_selected_key_or_submit() -> void:
	get_viewport().set_input_as_handled()
	var focused := get_viewport().gui_get_focus_owner()
	if focused is Button and is_instance_valid(focused) and focused.is_visible_in_tree():
		# Drive the button through its signals the same way a physical press
		# does; the keypad routes input on button_up, other buttons use
		# pressed. Consumed above, so the built-in activation cannot fire too.
		(focused as Button).pressed.emit()
		if is_instance_valid(focused):
			(focused as Button).button_up.emit()
		return
	_try_submit()


# Runs _navigate_from_ring for the given direction ("left", "right", "up" or
# "down") and consumes the event when it acted. Consuming prevents the global
# input manager from grabbing an unrelated control when the pad has no focus.
func _navigate_or_swallow(direction: String) -> void:
	if _navigate_from_ring(direction):
		get_viewport().set_input_as_handled()


# Moves the controller focus one key in the requested direction, always
# continuing from the last used key: the pad button that currently holds
# focus, or the key remembered in _ring_key when typing or touch has hidden
# the ring. Returns true when the event was acted upon. Godot's built-in
# navigation would otherwise need the key to already be focused, which would
# silently eat the first arrow press after any touch or typing.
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
	# Re-assert after the current event finishes: the global input manager,
	# which sees the same event earlier, queues its own deferred grab_focus
	# when nothing is focused. Queued first, it would otherwise win. Ours is
	# queued now, so it runs last and the ring lands where the user expects.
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


# Privacy mode controller input: mapped buttons type PIN digits (the release
# is consumed with the press so the keypad's own gamepad shortcuts cannot
# fire), Enter submits, and A or any navigation event is eaten to keep the
# focus ring from moving or highlighting. Returns true when handled.
func _privacy_input(event: InputEvent) -> bool:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER:
			get_viewport().set_input_as_handled()
			_try_submit()
			return true
		# Other keys keep using the normal typing paths.
		return false
	var privacy_key := PinLock.privacy_key_for(event)
	if privacy_key != "":
		get_viewport().set_input_as_handled()
		if event.pressed:
			_privacy_type(privacy_key)
		return true
	# Privacy mode: nothing else from the controller may leak past the lock.
	# Every InputPlumber event and raw gamepad event is eaten, including the
	# ogui_search that the input manager injects alongside a plain north
	# press (a home-screen shortcut which would disturb this menu's field),
	# guide combos, and any navigation event that could move the focus ring.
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


# Eats every controller event this menu does not need, presses and releases
# alike, so no global shortcut can fire while the lock is up: the input
# manager injects ogui_search alongside a lone north press and the quick bar
# alongside a south pressed with the guide modifier, and other menus react to
# raw triggers, bumpers and sticks. Events the menu itself drives are kept:
# the ui_* navigation and activation actions (the dpad's own and the ui_accept
# injected for A) and Guide, which opens the quick menu like anywhere else.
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


# Types a mapped button's digit, or deletes with the back button, mirroring
# the physical keyboard path below.
func _privacy_type(key: String) -> void:
	if _cooldown or _locked:
		return
	if key == "back":
		pin_field.delete_char_at_caret()
		return
	if pin_field.text.length() < 6:
		pin_field.insert_text_at_caret(key)
		pin_field.text_changed.emit(pin_field.text)


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return

	# Swallow any clicks or touches outside the keypad: the lock can only be
	# dismissed by entering the correct PIN.
	if event is InputEventScreenTouch or (event is InputEventMouseButton and event.pressed):
		get_viewport().set_input_as_handled()
		return

	# Let a physical keyboard type the PIN directly into the field.
	if _cooldown or _locked or not (event is InputEventKey and event.pressed and not event.echo):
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
