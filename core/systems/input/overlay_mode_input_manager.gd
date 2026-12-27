@icon("res://assets/editor-icons/material-symbols-joystick.svg")
extends InputManager
class_name OverlayInputManager

## Manages global input while ion overlay mode
##
## The OverlayInputManager class is responsible for handling global input while
## the quick bar or configuration menu are open while permitting underlay
## process chords to function, such as the Steam Quick Access Menu chord.[br][br]
##
## To include this functionality, add this as a node to the root node in the
## scene tree.

var menu_state_machine := preload("res://assets/state/state_machines/menu_state_machine.tres") as StateMachine
var base_state = preload("res://assets/state/states/in_game.tres") as State
var steam_menu_watcher := load("res://core/systems/network/steam_menu_watcher.tres") as SteamMenuWatcher
# Steam popups and our own popups must never be visible at the same time. A
# press that would break that goes into one queue slot and runs from
# _recheck() as soon as _blocked() says the screen is clear again.
var _queued_action := ""            # "quick_bar", or a Steam chord capability
var _queued_since_ms := 0           # when the queue armed, 0 when empty

# Give the close-one-popup dance this long before opening anyway. A real
# popup closes in a few hundred ms; past a second the block is stale and
# starving the quick bar is worse than briefly overlapping it.
const QUEUE_TIMEOUT_MS := 1000
const VERIFY_CLOSE_MS := 500
var _close_chord_sent := false      # the armed queue slot already fired its one close chord

# A chord we forwarded opens a Steam popup before its first geometry event
# exists. This covers that gap so a quick bar press cannot land on a popup
# that is about to open.
# shortcut: if Steam ever ignores a forwarded chord outright, the quick bar
# stays queued until some later popup state change; upgrade if observed.
var _steam_open_pending := false
var _xwayland_primary: GamescopeDBusXWayland

# Our own popups need the pad hostage; Steam's observed popups need it free.
# A wedge can freeze the signals that set intercept mode, so the desired mode
# is re-derived from the stack every frame and healed when it drifts. Our
# menus live on three machines: quick bar on the popup stack, settings on the
# global one, gamepad and library settings on the menu stack.
var _our_popup_states: Array[State] = [
	preload("res://assets/state/states/quick_bar_menu.tres") as State,
	preload("res://assets/state/states/settings.tres") as State,
	preload("res://assets/state/states/gamepad_settings.tres") as State,
	preload("res://assets/state/states/main_menu.tres") as State,
]

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	input_plumber.composite_device_added.connect(_watch_dbus_device)
	input_plumber.started.connect(_init_inputplumber)
	_init_inputplumber()
	steam_menu_watcher.state_changed.connect(_on_steam_evidence)
	steam_menu_watcher.cleared.connect(_on_steam_evidence)
	steam_menu_watcher.popup_present.connect(_on_steam_evidence)
	steam_menu_watcher.state_changed.connect(_recheck)
	steam_menu_watcher.cleared.connect(_recheck)
	steam_menu_watcher.popup_present.connect(_recheck)
	popup_state_machine.emptied.connect(_recheck)
	_primary_xwayland()


func _process(delta: float) -> void:
	steam_menu_watcher.process(delta)
	_check_queue_timeout()
	_heal_intercept_mode()


func _init_inputplumber() -> void:
	for device in input_plumber.get_composite_devices():
		_watch_dbus_device(device)


func _get_default_profile_path() -> String:
	return "res://assets/gamepad/profiles/default_overlay.json"


func get_default_global_profile_path() -> String:
	return "user://data/gamepad/profiles/global_default_overlay.json"


## Hold an action until the screen is clear, then drain it from _recheck or
## the timeout in _process.
func _queue_action(action: String) -> void:
	logger.info("Arming queue: {0} queued behind current state".format([action]))
	_queued_action = action
	_queued_since_ms = Time.get_ticks_msec()
	_close_chord_sent = false
	_recheck()


## Queue a release event for the given action
func action_release(dbus_path: String, action: String, strength: float = 1.0) -> void:
	Input.action_release(action)
	_send_input(dbus_path, action, false, strength)


## Queue a pressed event for the given action
func action_press(dbus_path: String, action: String, strength: float = 1.0) -> void:
	Input.action_press(action)
	_send_input(dbus_path, action, true, strength)


## Sends an input action to the event queue
func _send_input(dbus_path: String, action: String, pressed: bool, strength: float = 1.0) -> void:
	var input_action := InputEventAction.new()
	input_action.action = action
	input_action.pressed = pressed
	input_action.strength = strength
	input_action.set_meta("dbus_path", dbus_path)
	logger.debug("Send input: " + str(input_action))
	Input.parse_input_event(input_action)


## Process all unhandled input, possibly preventing the input from propagating further.
## https://docs.godotengine.org/en/latest/tutorials/inputs/inputevent.html#how-does-it-work
func _input(event: InputEvent) -> void:
	logger.debug("Got input event to handle: " + str(event))
	# Don't process Godot events if InputPlumber is running
	if input_plumber.is_running() and not InputManager.is_inputplumber_event(event):
		if event is InputEventJoypadButton or event is InputEventJoypadMotion:
			logger.debug("Skipping Godot event while InputPlumber is running:", event)
			get_viewport().set_input_as_handled()
			return

	var dbus_path := event.get_meta("dbus_path", "") as String

	# Consume double inputs for controllers with DPads that have TRIGGER_HAPPY events
	const possible_doubles := ["ui_left", "ui_right", "ui_up", "ui_down"]
	for action in possible_doubles:
		if not event.is_action(action):
			continue
		var value := event.is_pressed()
		var old_value := false
		if action in actions_pressed:
			old_value = actions_pressed[action]
		if old_value == value:
			get_viewport().set_input_as_handled()
			return
		actions_pressed[action] = value

	# If no focus exists and a direction is pressed, try to find a new focus
	if event.is_action("ui_left") or event.is_action("ui_right") or event.is_action("ui_up") or event.is_action("ui_down"):
		if not get_viewport().gui_get_focus_owner():
			logger.debug("Focus lost. Finding something to focus.")
			var new_focus := _find_focus()
			if new_focus:
				logger.debug("Found something to focus:", new_focus)
				new_focus.grab_focus.call_deferred()
				return

	# Handle guide button inputs
	if event.is_action("ogui_guide_ov"):
		_guide_input(event)
		get_viewport().set_input_as_handled()
		return

	# Passthrough underlay supported capability events
	if event.is_action("ogui_qam_ov") or event.is_action("ogui_osk_ov") or event.is_action("ogui_sc_ov"):
		_send_capability(event)
		get_viewport().set_input_as_handled()
		return

	# Quick Bar open events
	if event.is_action("ogui_qb_ov"):
		_quick_bar_input(event)
		get_viewport().set_input_as_handled()
		return

	# Handle audio events
	if event.is_action("ogui_volume_down") or event.is_action("ogui_volume_up") or event.is_action("ogui_volume_mute"):
		_audio_input(event)
		return

	# Handle guide action release events
	if event.is_action_released("ogui_guide_action"):
		logger.debug("Additional action as guide is released.")
		# Steam OSK
		if event.is_action_released("ogui_north_ov"):
			action_release(dbus_path, "ogui_osk_ov")
			get_viewport().set_input_as_handled()
			return

		# Steam QAM
		if event.is_action_released("ogui_south_ov"):
			action_release(dbus_path, "ogui_qam_ov")
			get_viewport().set_input_as_handled()
			return

		# Steam Video Capture
		if event.is_action_released("ogui_west_ov"):
			action_release(dbus_path, "ogui_vc_ov")
			get_viewport().set_input_as_handled()
			return

		# Steam Screenshot
		if event.is_action_released("ogui_rb_ov"):
			action_release(dbus_path, "ogui_sc_ov")
			get_viewport().set_input_as_handled()
			return

		# Quick Bar
		if event.is_action_released("ogui_east_ov"):
			action_release(dbus_path, "ogui_qb_ov")
			get_viewport().set_input_as_handled()
			return

	# Handle inputs when the guide button is being held
	if Input.is_action_pressed("ogui_guide_ov"):
		# Prevent ALL input from propagating if guide is held!
		get_viewport().set_input_as_handled()

		if event.is_pressed():
			logger.debug("Additional action while guide wad pressed.")
			# Steam OSK
			if event.is_action_pressed("ogui_north_ov"):
				action_press(dbus_path, "ogui_guide_action")
				action_press(dbus_path, "ogui_osk_ov")

			# Steam QAM
			if event.is_action_pressed("ogui_south_ov"):
				action_press(dbus_path, "ogui_guide_action")
				action_press(dbus_path, "ogui_qam_ov")

			# Steam Video Capture
			if event.is_action_pressed("ogui_west_ov"):
				action_press(dbus_path, "ogui_guide_action")
				action_press(dbus_path, "ogui_vc_ov")

			# Steam Screenshot
			if event.is_action_pressed("ogui_rb_ov"):
				action_press(dbus_path, "ogui_guide_action")
				action_press(dbus_path, "ogui_sc_ov")

			# Quick Bar
			if event.is_action_pressed("ogui_east_ov"):
				action_press(dbus_path, "ogui_guide_action")
				action_press(dbus_path, "ogui_qb_ov")

		elif event.is_released():
			# Steam OSK
			if event.is_action_released("ogui_north_ov"):
				action_release(dbus_path, "ogui_osk_ov")

			# Steam QAM
			if event.is_action_released("ogui_south_ov"):
				action_release(dbus_path, "ogui_qam_ov")

			# Steam Video Capture
			if event.is_action_released("ogui_west_ov"):
				action_release(dbus_path, "ogui_vc_ov")

			# Steam Screenshot
			if event.is_action_pressed("ogui_rb_ov"):
				action_release(dbus_path, "ogui_sc_ov")

			# Quick Bar
			if event.is_action_released("ogui_east_ov"):
				action_release(dbus_path, "ogui_qb_ov")

		return

	# Handle events in the UI while it is open.
	if event.is_action_pressed("ogui_south_ov"):
		logger.debug("South pressed on its own.")
		action_press(dbus_path, "ui_accept")
		get_viewport().set_input_as_handled()

	elif event.is_action_released("ogui_south_ov"):
		logger.debug("South released on its own.")
		action_release(dbus_path, "ui_accept")
		get_viewport().set_input_as_handled()

	if event.is_action_pressed("ogui_east_ov"):
		logger.debug("East pressed on its own.")
		action_press(dbus_path, "ogui_east")
		get_viewport().set_input_as_handled()

	elif event.is_action_released("ogui_east_ov"):
		logger.debug("East released on its own.")
		action_release(dbus_path, "ogui_east")
		get_viewport().set_input_as_handled()

	if event.is_action_pressed("ogui_rb_ov"):
		logger.debug("East pressed on its own.")
		action_press(dbus_path, "ogui_tab_right")
		get_viewport().set_input_as_handled()

	elif event.is_action_released("ogui_rb_ov"):
		logger.debug("East released on its own.")
		action_release(dbus_path, "ogui_tab_right")
		get_viewport().set_input_as_handled()

	if event.is_action_pressed("ogui_lb_ov"):
		logger.debug("East pressed on its own.")
		action_press(dbus_path, "ogui_tab_left")
		get_viewport().set_input_as_handled()

	elif event.is_action_released("ogui_lb_ov"):
		logger.debug("East released on its own.")
		action_release(dbus_path, "ogui_tab_left")
		get_viewport().set_input_as_handled()


## Find a node to grab focus on if no focus exists
func _find_focus() -> Node:
	var main := get_tree().get_first_node_in_group("main")
	if not main:
		logger.debug("Unable to find main node to find focus. Is there a node in the 'main' node group?")
		return null

	return FocusGroup.find_focusable([main])


## Handle guide button events and determine whether this is a guide action
## (e.g. guide + A to open the Quick Bar), or if it's just a normal guide button press.
func _guide_input(event: InputEvent) -> void:
	var dbus_path := event.get_meta("dbus_path", "") as String

	# Only act on release events
	if event.is_pressed():
		logger.debug("Guide pressed. Waiting for additional events.")
		# A wedge can swallow the release of a guide combo and leave the action
		# pressed forever; every guide release then ends at the guide-action check
		# below and the quick bar never opens. On a fresh press edge a stuck value
		# can only come from a lost release, so clear it here.
		if Input.is_action_pressed("ogui_guide_action"):
			logger.warn("Guide action stuck from a lost release; clearing it")
			Input.action_release("ogui_guide_action")
		# Set the gamepad profile to the global default so we can capture button events.
		# This ensures that we use the global profile and not the game's input profile for
		# processing guide button combos and navigating the menu.
		launch_manager.set_gamepad_profile("")
		return

	# If a guide action combo was pressed and we released the guide button,
	# end the guide action and do nothing else.
	if Input.is_action_pressed("ogui_guide_action"):
		logger.debug("Guide released. Additional events used guide action, ignoring.")
		action_release(dbus_path, "ogui_guide_action")
		return

	# Emit the main menu action if this was not a guide action
	logger.debug("Guide released. Additional events did not use guide action. Sending Guide.")
	_close_focused_window()
	if _blocked() and not _closes_open_popup("Gamepad:Button:Guide"):
		_queue_action("Gamepad:Button:Guide")
		return

	_steam_open_pending = true
	logger.info("Armed in-flight marker: sending Guide chord now")
	_send_chord(["Gamepad:Button:Guide"])


## Handle quick bar menu events to open the quick bar menu
## A queued action that cannot drain within QUEUE_TIMEOUT_MS runs anyway.
## Without this a stale block (wedged Steam, missed cleared) starves the
## quick bar forever. The log names every blocker var so the trace shows why.
func _check_queue_timeout() -> void:
	if _queued_action.is_empty():
		return

	var waited := Time.get_ticks_msec() - _queued_since_ms
	if waited < QUEUE_TIMEOUT_MS:
		return

	logger.info("Queue timed out after {0} ms; running queued action anyway. blockers: stack={1} in_flight={2} steam_state={3} popup_on_screen={4} pending_classify={5}".format(
		[waited, popup_state_machine.current_state(), _steam_open_pending,
			steam_menu_watcher.current_state if steam_menu_watcher != null else "none",
			steam_menu_watcher.popup_on_screen if steam_menu_watcher != null else false,
			steam_menu_watcher.blocks_open() if steam_menu_watcher != null else false]))

	var action := _queued_action
	_queued_action = ""
	_queued_since_ms = 0
	if action == "quick_bar":
		# The close chord can echo inside Steam without ever clearing the
		# popup, so the quick bar must still come up eventually. The wait for
		# a real cleared edge is best-effort, and forcing through on timeout
		# is what keeps the quick bar reachable against a stuck popup.
		_push_quick_bar(popup_state_machine.current_state())
	else:
		_steam_open_pending = true
		_send_chord(PackedStringArray([action]))


## Keep intercept mode equal to what the stack actually shows. Without this a
## stale ALL with nothing on screen swallows the pad until a replug resets the
## device, which is exactly what a stalled wedge state machine produces.
func _heal_intercept_mode() -> void:
	var want_all := _ours_open()

	var current := input_plumber.intercept_mode
	var want := InputPlumberInstance.INTERCEPT_MODE_ALL if want_all else InputPlumberInstance.INTERCEPT_MODE_PASS
	if current == want:
		return

	logger.info("Healing intercept mode: current {0} -> want {1}, stack {2}".format(
		[current, want, popup_state_machine.current_state()]))
	input_plumber.set_intercept_mode(want)


func _quick_bar_input(event: InputEvent) -> void:
	# Only act on press events
	if not event.is_pressed():
		return

	var state := popup_state_machine.current_state()
	var steam_state := "none" if steam_menu_watcher == null else steam_menu_watcher.current_state
	logger.debug("Quick bar press: stack={0}, steam_state={1}".format([state, steam_state]))
	if state == quick_bar_state:
		logger.info("Quick bar open; popping it closed")
		popup_state_machine.pop_state()
		return

	# Anything on screen, ours or Steam's, serializes through the queue.
	# _recheck fires Steam's close chord the moment the queue arms, the quick
	# bar opens as soon as the watcher sees the popup gone.
	if _blocked():
		_queue_action("quick_bar")
		return

	logger.info("Opening quick bar now (steam_state={0})".format([steam_state]))
	_push_quick_bar(state)


## True while something is on screen or on its way, so opening or forwarding
## anything would risk both popups showing at once. Steam popups are observed
## states on the same stack, so a non-empty stack covers both sides.
func _blocked() -> bool:
	if popup_state_machine.current_state() != null:
		logger.debug("Blocked: popup stack holds {0}".format([popup_state_machine.current_state()]))
		return true

	# A chord or button opens a Steam popup that is not observable yet. The
	# marker only blocks while the watcher actually sees something; a forwarded
	# chord into a wedged Steam would otherwise lock the quick bar forever.
	if _steam_open_pending:
		if steam_menu_watcher != null and not steam_menu_watcher.blocks_open():
			logger.info("Retiring stale in-flight marker: watcher shows nothing on screen")
			_steam_open_pending = false
		else:
			logger.debug("Blocked: Steam popup open is in flight")
			return true

	# A Steam window is on screen before its type is classified and pushed, or
	# a classified popup is up. A background view that DevTools dismissed does
	# not block, so a wedged flapping window cannot starve the quick bar.
	if steam_menu_watcher != null and steam_menu_watcher.blocks_open():
		logger.debug("Blocked: Steam popup on screen (state {0}, pending {1})".format(
			[steam_menu_watcher.current_state, steam_menu_watcher.classify_pending]))
		return true

	var xwayland := _primary_xwayland()
	if xwayland != null and xwayland.focused_window == get_parent().overlay_window_id:
		logger.debug("Blocked: focus still held by our overlay window")
		return true

	logger.debug("Not blocked: stack={0} in_flight={1} popup_on_screen={2} focused_window={3} overlay_window={4}".format(
		[popup_state_machine.current_state(), _steam_open_pending,
			steam_menu_watcher != null and steam_menu_watcher.popup_on_screen,
			xwayland.focused_window if xwayland != null else 0, get_parent().overlay_window_id]))
	return false


## True when forwarding this chord closes the Steam popup that's currently
## open. That close must never queue behind the very popup it closes.
func _closes_open_popup(capability: String) -> bool:
	if steam_menu_watcher == null:
		return false

	var showing := steam_menu_watcher.current_state
	logger.debug("Judgment closes_open_popup: capability={0} steam_state={1}".format([capability, showing]))
	if capability == "Gamepad:Button:Guide" and showing == SteamMenuWatcher.MAIN_MENU:
		logger.info("Forwarding {0} closes the open popup directly".format([capability]))
		return true

	if capability == "Gamepad:Button:QuickAccess" and showing == SteamMenuWatcher.QUICK_ACCESS:
		logger.info("Forwarding {0} closes the open popup directly".format([capability]))
		return true

	return false


## A Steam popup we opened is now observable, so the in-flight marker is no
## longer needed; presence and the stack cover it from here on.
func _on_steam_evidence(_a: Variant = null, _b: Variant = null) -> void:
	if _steam_open_pending:
		logger.info("Steam popup became observable; clearing in-flight marker")
	_steam_open_pending = false

	# A popup we cannot attribute to one of our own chords is observed only.
	# The watcher still publishes it on the shared stack, so mutual exclusion
	# holds, but no chord answers it here: a close chord into an unattributed
	# popup arrives as the wrong-pairing switch whenever Steam actually has
	# the other menu up, which manufactures the next popup and re-arms this
	# path. Chords belong to armed one-shots, not to every classification.


## Closes the given Steam popup with its own toggle button. Exactly one chord
## is allowed per armed queue slot, gated by the caller: a classification flap
## alternates the popup name on every flip, so dedup by name lets one press
## fire a chord per flip, and each mismatched chord switches menus instead of
## closing.
func _close_steam_popup(state: String) -> void:
	logger.info("Closing Steam popup {0} with its own button".format([state]))
	if state == SteamMenuWatcher.MAIN_MENU:
		_send_chord(["Gamepad:Button:Guide"])
	else:
		_send_chord(["Gamepad:Button:QuickAccess"])

	# Steam hides the popup without emitting any window event, so presence
	# would stay stale and the next press would fire a fresh close chord into a
	# clear screen and reopen the popup. Verify the close with a forced classify
	# once the slide animation lands.
	var tree := get_tree()
	if tree != null and steam_menu_watcher != null:
		var timer := tree.create_timer(VERIFY_CLOSE_MS / 1000.0)
		timer.timeout.connect(steam_menu_watcher.poll_now)


## True while one of our own popups sits on the stack. Our menus live on
## three machines, the quick bar on the popup stack, settings on the global
## one, and gamepad and library settings on the menu stack. A classified Steam
## popup plus one of ours means we are covered: the Steam state was pushed on
## top of our bar, which only happens when it appeared over an open quick bar.
func _ours_open() -> bool:
	return popup_state_machine.has_any_state(_our_popup_states) \
			or state_machine.has_any_state(_our_popup_states) \
			or menu_state_machine.has_any_state(_our_popup_states)


## Runs the queued action as soon as both popups can coexist.
func _recheck(_a: Variant = null, _b: Variant = null) -> void:
	if _queued_action.is_empty():
		return

	var popup := "" if steam_menu_watcher == null else steam_menu_watcher.current_state
	logger.debug("Recheck: queued={0} steam_state={1} close_chord_sent={2}".format([_queued_action, popup, _close_chord_sent]))

	if _queued_action == "quick_bar":
		# One close chord per armed press. The chord can land as a switch when
		# Steam has the other menu up, and firing again on each flip of the
		# classification is what turns one press into a chord storm.
		if popup != SteamMenuWatcher.NONE and not _close_chord_sent:
			logger.info("Quick bar stays queued behind Steam popup {0}".format([popup]))
			input_plumber.set_intercept_mode(InputPlumberInstance.INTERCEPT_MODE_PASS)
			_close_chord_sent = true
			_close_steam_popup(popup)
			return

		# The quick bar can already be in the stack below a Steam popup that
		# opened on its own; there is nothing left to open in that case.
		if popup_state_machine.has_state(quick_bar_state):
			logger.info("Quick bar already in the stack below a Steam popup; dropping the queue")
			_queued_action = ""
			return

		if _blocked():
			return

		logger.info("Steam clear; opening the queued quick bar")
		_queued_action = ""
		_push_quick_bar(popup_state_machine.current_state())
		return

	if _blocked():
		return

	var capability := _queued_action
	_queued_action = ""
	_steam_open_pending = true
	logger.info("Forwarding queued capability {0}; Steam popup open is in flight".format([capability]))
	_send_chord(PackedStringArray([capability]))


func _push_quick_bar(state: State) -> void:
	logger.info("Pushing quick bar over state {0}".format([state]))
	if state in [main_menu_state, in_game_menu_state]:
		popup_state_machine.replace_state(quick_bar_state)
	else:
		popup_state_machine.push_state(quick_bar_state)


func _primary_xwayland() -> GamescopeDBusXWayland:
	if _xwayland_primary == null:
		var gamescope := load("res://core/systems/gamescope/gamescope.tres") as GamescopeInstance
		_xwayland_primary = gamescope.get_xwayland(gamescope.XWAYLAND_TYPE_PRIMARY)
		if _xwayland_primary == null:
			# The daemon may publish its display later, so the signal retries
			# instead of a poll each frame.
			if not gamescope.displays_updated.is_connected(_primary_xwayland):
				gamescope.displays_updated.connect(_primary_xwayland)
			return null

		if not _xwayland_primary.focused_window_updated.is_connected(_recheck):
			_xwayland_primary.focused_window_updated.connect(_recheck)

	return _xwayland_primary


## Send a capability back to InputPlumber events. Returns true if the capability is supported.
func _send_capability(event: InputEvent) -> void:
	var capability: String

	# Ignore up events, chords will unpress themselves
	if not event.is_pressed():
		return

	if event.is_action("ogui_qam_ov"):
		logger.debug("Trigger Steam QAM")
		capability = "Gamepad:Button:QuickAccess"
	elif event.is_action("ogui_osk_ov"):
		logger.debug("Trigger Steam OSK")
		capability = "Gamepad:Button:Keyboard"
	elif event.is_action("ogui_sc_ov"):
		logger.debug("Trigger Steam Screenshot")
		_send_chord(["Gamepad:Button:Screenshot"])
		return

	# Ignore empty events
	if capability.is_empty():
		return

	_close_focused_window()
	if _blocked() and not _closes_open_popup(capability):
		_queue_action(capability)
		return

	_steam_open_pending = true
	logger.info("Armed in-flight marker: sending capability {0} now".format([capability]))
	_send_chord([capability])


## Send an event chord back to InputPlumber, bypassing translation.
func _send_chord(capabilities: PackedStringArray) -> void:
	logger.info("Firing chord to InputPlumber with intercept PASS: " + str(capabilities))
	for device in input_plumber.get_composite_devices():
		device.intercept_mode = InputPlumberInstance.INTERCEPT_MODE_PASS
		device.send_button_chord(capabilities)


func _audio_input(event: InputEvent) -> void:
	# Only act on press events
	if not event.is_pressed():
		return
	if event.is_action("ogui_volume_mute"):
		logger.debug("Mute!")
		audio_manager.call_deferred("toggle_mute")
		get_viewport().set_input_as_handled()
		return
	if event.is_action("ogui_volume_down"):
		logger.debug("Volume Down!")
		audio_manager.call_deferred("set_volume", -0.06, audio_manager.VOLUME.RELATIVE)
		get_viewport().set_input_as_handled()
		return
	if event.is_action("ogui_volume_up"):
		logger.debug("Volume Up!")
		audio_manager.call_deferred("set_volume", 0.06, audio_manager.VOLUME.RELATIVE)
		get_viewport().set_input_as_handled()
		return


func _watch_dbus_device(device: CompositeDevice) -> void:
		for target in device.dbus_devices:
			if target.input_event.is_connected(_on_dbus_input_event.bind(device.dbus_path)):
				continue
			logger.debug("Adding watch for " + device.name + " " + target.dbus_path)
			logger.debug(str(target.get_instance_id()))
			logger.debug(str(target.get_rid()))
			target.input_event.connect(_on_dbus_input_event.bind(device.dbus_path))


func _on_dbus_input_event(event: String, value: float, dbus_path: String) -> void:
	var pressed := value == 1.0
	logger.debug("Handling dbus input event from" + dbus_path + ": " + event + " pressed: " + str(pressed))

	var action := event
	match event:
		"ui_accept":
			action = "ogui_south_ov"
		"ui_back":
			action = "ogui_east_ov"
		"ui_guide":
			action = "ogui_guide_ov"
		"ui_action":
			action = "ogui_west_ov"
		"ui_context":
			action = "ogui_north_ov"
		"ui_quick":
			action = "ogui_qam_ov"
		"ui_quick2":
			action = "ogui_qb_ov"
		"ui_osk":
			action = "ogui_osk_ov"
		"ui_r1":
			action = "ogui_rb_ov"
		"ui_l1":
			action = "ogui_lb_ov"

	if pressed:
		action_press(dbus_path, action)
	else:
		action_release(dbus_path, action)


# Closes all windows until we return to the base_state
func _close_focused_window() -> void:
	logger.info("Closing all popup and menu states (stack was {0})".format([popup_state_machine.current_state()]))
	popup_state_machine.clear_states()
	menu_state_machine.clear_states()
