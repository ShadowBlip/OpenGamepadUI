extends Control

var platform := load("res://core/global/platform.tres") as Platform
var gamescope := load("res://core/systems/gamescope/gamescope.tres") as GamescopeInstance
var library_manager := load("res://core/global/library_manager.tres") as LibraryManager
var settings_manager := load("res://core/global/settings_manager.tres") as SettingsManager
var input_plumber := load("res://core/systems/input/input_plumber.tres") as InputPlumberInstance
var launch_manager := load("res://core/global/launch_manager.tres") as LaunchManager

var state_machine := (
	preload("res://assets/state/state_machines/global_state_machine.tres") as StateMachine
)
var menu_state_machine := preload("res://assets/state/state_machines/menu_state_machine.tres") as StateMachine
var popup_state_machine := preload("res://assets/state/state_machines/popup_state_machine.tres") as StateMachine
var menu_state := preload("res://assets/state/states/menu.tres") as State
var popup_state := preload("res://assets/state/states/popup.tres") as State
var first_boot_state := preload("res://assets/state/states/first_boot_menu.tres") as State
var home_state := preload("res://assets/state/states/home.tres") as State
var in_game_state := preload("res://assets/state/states/in_game.tres") as State
var osk_state := preload("res://assets/state/states/osk.tres") as State
var pin_lock_state := preload("res://assets/state/states/pin_lock.tres") as State

# Wall/monotonic clock pair sampled at boot and by the watchdog; the
# drift between them detects suspend/resume (see _on_sleep_watch_timeout).
var _last_wall_ms := 0.0
var _last_ticks_ms := 0.0
# Change-token maintained by the systemd sleep hook
# (packaging/systemd-sleep/ogui-pin-lock.sh). A systemd sleep hook runs on
# every real suspend and resume - power button, lid close, hibernate or an
# external systemctl suspend - so the token is the deterministic signal
# that the device slept; the clock-drift check below stays as a fallback
# for when the hook is not installed.
const SLEEP_TRANSITION_PATH := "/run/opengamepadui/sleep-transition"
# Last sampled token ("absent" while the file does not exist yet); "" until
# the very first sample, which only records the state it starts in.
var _sleep_sample := ""
var power_state := preload("res://assets/state/states/power_menu.tres") as State

var PID: int = OS.get_process_id()
var _xwayland_primary := gamescope.get_xwayland(gamescope.XWAYLAND_TYPE_PRIMARY)
var _xwayland_ogui := gamescope.get_xwayland(gamescope.XWAYLAND_TYPE_OGUI)
var _xwayland_game := gamescope.get_xwayland(gamescope.XWAYLAND_TYPE_GAME)
var overlay_window_id := 0

@onready var panel := $%Panel as Panel
@onready var ui_container := $%MenuContent as MarginContainer
@onready var boot_video := $%BootVideoPlayer as VideoStreamPlayer
@onready var fade_transition := $%FadeTransitionPlayer as AnimationPlayer
@onready var fade_texture := $%FadeTexture as TextureRect
@onready var power_timer := $%PowerTimer as Timer
@onready var settings_menu := $%SettingsMenu as Control
@onready var context_bar := $MenuContent/BottomMargin/VBoxContainer/ContextBar as Control

# Whether the hint bar was visible before the on-screen keyboard covered it.
var _context_bar_shown_before_osk := true
@onready var input_manager := get_tree().get_first_node_in_group("input_manager") as InputManager

var logger = Log.get_logger("Main", Log.LEVEL.INFO)

func _init() -> void:
	# Discover the window id of OpenGamepadUI
	if _xwayland_ogui:
		var ogui_windows := _xwayland_ogui.get_windows_for_pid(PID)
		if not ogui_windows.is_empty():
			overlay_window_id = ogui_windows[0]
	
	# Tell gamescope that we're an overlay
	if overlay_window_id <= 0:
		logger.error("Unable to detect Window ID. Overlay is not going to work!")
	logger.debug("Found primary window id: {0}".format([overlay_window_id]))
	_setup(overlay_window_id)


# Lets us run as an overlay in gamescope
func _setup(window_id: int) -> void:
	if window_id <= 0:
		logger.error("Unable to configure gamescope atoms")
		return
	# Pretend to be Steam
	# Gamescope is hard-coded to look for appId 769
	if _xwayland_primary.set_main_app(window_id) != OK:
		logger.error("Unable to set STEAM_GAME atom!")
	# Sets ourselves to the input focus
	if _xwayland_primary.set_input_focus(window_id, 1) != OK:
		logger.error("Unable to set STEAM_INPUT_FOCUS atom!")

	# As of Gamescope v3.16.3+, the baselayer atom needs to be set at the start
	_xwayland_primary.baselayer_window = 0
	_xwayland_primary.baselayer_apps = PackedInt64Array([GamescopeInstance.EXTRA_UNKNOWN_GAME_ID, GamescopeInstance.OVERLAY_GAME_ID])

	# Override reserved app ids for any newly created windows
	# Listen for window created/destroyed events
	var on_window_created := func(window_id: int):
		logger.debug("Window created:", window_id)
		var try := 0
		while try < 10:
			if _xwayland_game.has_app_id(window_id):
				break
			try += 1
			await get_tree().create_timer(0.2).timeout # wait a beat
		var app_id := _xwayland_game.get_app_id(window_id)
		if app_id == GamescopeInstance.OVERLAY_GAME_ID:
			# Find the current running app and use that app id
			var running := launch_manager.get_running()
			running.reverse()
			for app in running:
				_xwayland_game.set_app_id(window_id, app.app_id)
				return
			logger.warn("Unable to find a running app to tie Steam to")
			_xwayland_game.set_app_id(window_id, 7769)
	_xwayland_game.window_created.connect(on_window_created)


# Called when the node enters the scene tree for the first time.
# gamescope --xwayland-count 2 -- build/opengamepad-ui.x86_64
func _ready() -> void:
	# Set bg to transparent
	get_tree().get_root().transparent_bg = true
	fade_texture.visible = true
	boot_video.finished.connect(_on_boot_video_player_finished)

	# Configure the locale
	var locale := settings_manager.get_value("general", "locale", "en_US") as String
	TranslationServer.set_locale(locale)

	# Load any platform-specific logic
	platform.load(get_tree().get_root())

	# Set the FPS limit
	Engine.max_fps = settings_manager.get_value("general", "max_fps", 60) as int

	# Always push the menu state if we end up with an empty stack.
	var on_states_emptied := func():
		state_machine.push_state.call_deferred(menu_state)
	state_machine.emptied.connect(on_states_emptied)

	# Whenever the menu state is refreshed, refresh the menu state machine to
	# re-grab focus.
	var on_menu_refreshed := func():
		menu_state_machine.refresh()
	menu_state.refreshed.connect(on_menu_refreshed)

	# Whenever the menu state is entered, refresh the menu state machine to
	# re-grab focus
	var on_menu_state_entered := func(_from: State):
		menu_state_machine.refresh()
	menu_state.state_entered.connect(on_menu_state_entered)
	var on_menu_state_removed := func():
		menu_state_machine.clear_states()
	menu_state.state_removed.connect(on_menu_state_removed)
	var on_menu_states_empty := func():
		state_machine.remove_state(menu_state)
	menu_state_machine.emptied.connect(on_menu_states_empty)

	# Whenever an popup state is pushed, update the global state
	var on_popup_state_changed := func(_from: State, to: State):
		if to:
			state_machine.push_state(popup_state)
		else:
			state_machine.remove_state(popup_state)
		# The hint bar sits behind the on-screen keyboard, where its taps go
		# nowhere, so hide it while the keyboard is up and restore it to
		# whatever state it had before the keyboard opened.
		if to == osk_state:
			_context_bar_shown_before_osk = context_bar.visible
			context_bar.visible = false
		elif _from == osk_state:
			context_bar.visible = _context_bar_shown_before_osk
		# Keep the blur in sync with the popup stack: the on-screen keyboard
		# needs the game behind it sharp to type into. Only while a menu or
		# popup still covers the game; back in-game the enter handler turns
		# the blur off itself.
		if state_machine.has_state(in_game_state) and state_machine.current_state() != in_game_state:
			_apply_overlay_blur.call_deferred()
	popup_state_machine.state_changed.connect(on_popup_state_changed)

	# Show/hide the overlay when we enter/exit the in-game state
	in_game_state.state_entered.connect(_on_game_state_entered)
	in_game_state.state_exited.connect(_on_game_state_exited)
	in_game_state.state_removed.connect(_on_game_state_removed)

	# Keep controller input ownership in sync with the top of the stack while
	# a game is running: see _on_global_state_changed.
	state_machine.state_changed.connect(_on_global_state_changed)

	get_viewport().gui_focus_changed.connect(_on_focus_changed)
	library_manager.reload_library()

	# Enable InputPlumber management of all supported input devices
	input_plumber.manage_all_devices = true

	# Setup inputplumber to receive guide presses.
	input_plumber.set_intercept_mode(InputPlumberInstance.INTERCEPT_MODE_ALL)
	input_plumber.set_intercept_activation(PackedStringArray(["Gamepad:Button:Guide"]), "Gamepad:Button:Guide")

	# Sets the intercept mode and intercept activation keys to what overlay_mode expects.
	var on_device_changed := func(device: CompositeDevice):
		var intercept_mode := input_plumber.intercept_mode
		logger.debug("Setting intercept mode to: " + str(intercept_mode))
		device.intercept_mode = intercept_mode
		device.set_intercept_activation(PackedStringArray(["Gamepad:Button:Guide"]), "Gamepad:Button:Guide")
	input_plumber.composite_device_added.connect(on_device_changed)

	# Set the theme if one was set
	var theme_path := settings_manager.get_value("general", "theme", "res://assets/themes/card_ui-darksoul.tres") as String
	logger.debug("Setting theme to: " + theme_path)
	var loaded_theme = load(theme_path)
	if loaded_theme != null:
		@warning_ignore("unsafe_call_argument")
		set_theme(loaded_theme)
	else:
		logger.debug("Unable to load theme")


func _on_focus_changed(control: Control) -> void:
	if control != null:
		logger.debug("Focus changed to: " + control.get_parent().name + " | " + control.name)


## Invoked when the in-game state was entered
func _on_game_state_entered(_from: State) -> void:
	# Pass all gamepad input to the game
	input_plumber.set_intercept_mode(InputPlumberInstance.INTERCEPT_MODE_PASS)

	# Turn off gamescope blur effect
	_set_blur(GamescopeXWayland.BLUR_MODE_OFF)

	# Set gamescope input focus to off so the user can interact with the game
	if _xwayland_ogui and _xwayland_ogui.set_input_focus(overlay_window_id, 0) != OK:
		logger.error("Unable to set STEAM_INPUT_FOCUS atom!")

	# Ensure panel is invisible
	panel.visible = false
	for child in ui_container.get_children():
		if not child is Control:
			continue
		(child as Control).visible = false

	# Clear all menu states. An active PIN lock survives the clear: the lock
	# closes the on-screen keyboard when it is raised, and dismissing that
	# popup re-enters this handler, which must not then pop the lock itself.
	var lock_was_up := menu_state_machine.has_state(pin_lock_state)
	menu_state_machine.clear_states()
	if lock_was_up:
		menu_state_machine.push_state(pin_lock_state)


## Invoked when the in-game state is exited
func _on_game_state_exited(to: State) -> void:
	# Intercept all gamepad input when not in-game
	input_plumber.set_intercept_mode(InputPlumberInstance.INTERCEPT_MODE_ALL)

	# Revert back to the default gamepad profile
	#gamepad_manager.set_gamepads_profile(null)

	# Set gamescope input focus to on so the user can interact with the UI
	if to == popup_state:
		var current_popup := popup_state_machine.current_state()
		if current_popup == osk_state:
			return

	if _xwayland_primary:
		if _xwayland_primary.set_input_focus(overlay_window_id, 1) != OK:
			logger.error("Unable to set STEAM_INPUT_FOCUS atom!")

	# If the in-game state still exists in the stack, set the blur state.
	if state_machine.has_state(in_game_state):
		panel.visible = false
		_apply_overlay_blur()

	else:
		_on_game_state_removed()

	# Un-hide all UI elements
	for child in ui_container.get_children():
		if not child is Control:
			continue
		(child as Control).visible = true


## Invoked when the in-game state is removed
func _on_game_state_removed() -> void:
	# Turn off gamescope blur
	_set_blur(GamescopeXWayland.BLUR_MODE_OFF)

	# Un-hide the background panel
	panel.visible = true

	# Reset the state stack if no menu state exists
	if not state_machine.has_state(menu_state):
		state_machine.set_state([menu_state])
	if not menu_state_machine.has_state(home_state):
		menu_state_machine.set_state([home_state])


## Re-asserts input ownership whenever the top of the global stack changes while
## a game is running. Any menu or popup above the in-game state must own the
## controllers (gamescope input focus plus full intercept), like raising a
## window; the in-game state on top hands them back to the game. The dedicated
## enter/exit handlers only fire when the in-game state itself changes, so a
## popup clearing into a menu (or one menu replacing another) could otherwise
## leave the game holding input under the visible overlay.
func _on_global_state_changed(_from: State, to: State) -> void:
	if not state_machine.has_state(in_game_state):
		return
	var take := to != in_game_state
	_set_overlay_input_focus(take)
	if take:
		_apply_overlay_blur()
		# Menus that rewrite the input device's target devices (gamepad settings)
		# cause InputPlumber to re-create the emulated gamepad, and gamescope
		# hands input back to the game when the new pad shows up. Re-assert
		# ownership after the device churn settles.
		_schedule_focus_reassert(0.4)
		_schedule_focus_reassert(1.5)


## Schedules one deferred check that the overlay still owns input.
func _schedule_focus_reassert(delay: float) -> void:
	var timer := get_tree().create_timer(delay)
	timer.timeout.connect(_on_reassert_focus_timer)


func _on_reassert_focus_timer() -> void:
	if not state_machine.has_state(in_game_state):
		return
	if state_machine.current_state() == in_game_state:
		return
	# The on-screen keyboard intentionally leaves input focus alone.
	if state_machine.current_state() == popup_state:
		if popup_state_machine.current_state() == osk_state:
			return
	_set_overlay_input_focus(true)


## Takes or releases all controller input for the overlay. The STEAM_INPUT_FOCUS
## atom tells gamescope to route device input to our window; the intercept mode
## tells InputPlumber to send pad events to us instead of the game. The atom is
## set over the connection our window was discovered on, and the mode is applied
## both globally and per composite device so one stale handle cannot silently
## drop the request.
func _set_overlay_input_focus(take: bool) -> void:
	var mode := (
		InputPlumberInstance.INTERCEPT_MODE_ALL if take
		else InputPlumberInstance.INTERCEPT_MODE_PASS
	)
	input_plumber.set_intercept_mode(mode)
	for device in input_plumber.get_composite_devices():
		device.intercept_mode = mode
	logger.info("Overlay input focus requested: " + str(take))
	if not _xwayland_ogui or overlay_window_id <= 0:
		logger.warn("Overlay input focus skipped: no xwayland or window id")
		return
	if _xwayland_ogui.set_input_focus(overlay_window_id, 1 if take else 0) != OK:
		logger.warn("Unable to set overlay STEAM_INPUT_FOCUS atom")


## Blurs the running game behind the overlay, if the user enabled it. The
## focused-app check prevents blurring when the overlay itself is the GFX app.
func _apply_overlay_blur() -> void:
	# Typing with the on-screen keyboard requires seeing clearly what is
	# being typed into: keep the game sharp while it is up.
	if popup_state_machine.current_state() == osk_state:
		_set_blur(GamescopeXWayland.BLUR_MODE_OFF)
		return
	var should_blur := settings_manager.get_value("display", "enable_overlay_blur", true) as bool
	if not should_blur or not _xwayland_primary:
		logger.info("Overlay blur skipped: enabled=" + str(should_blur))
		return
	var gfx := _xwayland_primary.get_focused_app_gfx()
	logger.info("Overlay blur check: focused gfx=" + str(gfx) + " overlay=" + str(gamescope.OVERLAY_GAME_ID))
	if gfx != gamescope.OVERLAY_GAME_ID:
		_set_blur(GamescopeXWayland.BLUR_MODE_ALWAYS)
		# Gamescope's default radius is faint; go stronger so menus stay readable
		_xwayland_primary.blur_radius = 25


# Sets the blur mode in gamescope
func _set_blur(mode: int) -> void:
	if not _xwayland_primary:
		return
	logger.info("Setting gamescope blur mode to: " + str(mode))
	# Sometimes setting this may fail when Steam closes. Retry several times.
	for try in range(10):
		if _xwayland_primary:
			_xwayland_primary.set_blur_mode(mode)
		var current := _xwayland_primary.get_blur_mode()
		if mode == current:
			break
		logger.warn("Retrying in " + str(try) + "ms")
		OS.delay_msec(try)


## Invoked when the boot video finishes playing
func _on_boot_video_player_finished() -> void:
	fade_transition.play("fade")
	boot_video.visible = false

	# Set the initial global state
	state_machine.push_state(menu_state)

	# If this is the first boot, enter the first-boot menu state. Otherwise,
	# go to the home state.
	if settings_manager.get_value("general", "first_boot", true):
		menu_state_machine.push_state(first_boot_state)
	else:
		# Initialize the state machine with its initial state
		menu_state_machine.push_state(home_state)

	# Show the PIN lock over the current menu if it is enabled.
	if PinLock.is_enabled():
		menu_state_machine.push_state(pin_lock_state)
	PinLock.sync_sleep_guard()

	# Watch for suspend/resume so the device re-locks when it wakes.
	_last_wall_ms = Time.get_unix_time_from_system() * 1000.0
	_last_ticks_ms = Time.get_ticks_msec()
	var sleep_watch := Timer.new()
	sleep_watch.name = "SleepWatch"
	sleep_watch.wait_time = 0.25
	sleep_watch.timeout.connect(_on_sleep_watch_timeout)
	add_child(sleep_watch)
	sleep_watch.start()


## Called when any unhandled input reaches the main node
# Re-locks the device after it resumes from suspend.
func _on_sleep_watch_timeout() -> void:
	var slept := false

	# Deterministic capture first: the sleep hook rewrites its transition
	# token on every suspend (pre) and wake (post). Reacting to the pre
	# event even raises the lock shortly before an externally-triggered
	# sleep takes the screen away. A token appearing where none was before
	# counts too, so the FIRST sleep after boot is captured even when the
	# hook (or an injected write) created the file after OGUI started.
	var sample := "absent"
	if FileAccess.file_exists(SLEEP_TRANSITION_PATH):
		var hook_file := FileAccess.open(SLEEP_TRANSITION_PATH, FileAccess.READ)
		if hook_file != null:
			var token := hook_file.get_as_text().strip_edges()
			if token != "":
				sample = token
			elif _sleep_sample != "absent":
				# File truncated but still empty: mid-write race, keep the
				# previous sample and re-check on the next poll.
				sample = _sleep_sample
	if _sleep_sample == "":
		_sleep_sample = sample
	elif sample != _sleep_sample and sample != "absent":
		_sleep_sample = sample
		logger.info("SLEEPWATCH sleep-hook transition: " + sample)
		slept = true

	var wall_ms := Time.get_unix_time_from_system() * 1000.0
	var ticks_ms := Time.get_ticks_msec()
	var wall_delta_ms := wall_ms - _last_wall_ms
	var ticks_delta_ms := ticks_ms - _last_ticks_ms
	var drift_ms := wall_delta_ms - ticks_delta_ms
	_last_wall_ms = wall_ms
	_last_ticks_ms = ticks_ms
	# Fallback for systems without the sleep hook: two ways a suspend/resume
	# shows up, depending on how the hypervisor restores the guest clocks -
	# either the wall clock gained time the monotonic clock did not (drift),
	# or the monotonic clock itself jumped far past the timer's 250 ms period
	# while both clocks stayed aligned.
	if drift_ms > 5000.0 or ticks_delta_ms > 10000.0:
		logger.info("SLEEPWATCH wake: wall_delta=%d ticks_delta=%d drift=%d" % [wall_delta_ms, ticks_delta_ms, drift_ms])
		slept = true

	if slept and not menu_state_machine.has_state(pin_lock_state) and PinLock.is_enabled():
		logger.info("SLEEPWATCH pushing lock state")
		call_deferred("push_state", pin_lock_state)


func push_state(state: State) -> void:
	menu_state_machine.push_state(state)


func _input(event: InputEvent) -> void:
	if not event.is_action("ogui_power"):
		return

	# The power/suspend button is disabled while the device is PIN locked.
	if menu_state_machine.has_state(pin_lock_state):
		get_viewport().set_input_as_handled()
		return

	# Handle power events
	if event.is_action_pressed("ogui_power"):
		var open_power_menu := func():
			logger.info("Power menu requested")
			popup_state_machine.push_state(power_state)
		power_timer.timeout.connect(open_power_menu, CONNECT_ONE_SHOT)
		power_timer.start()
		return

	# Handle suspend events
	if not power_timer.is_stopped():
		logger.info("Received suspend signal")
		for connection in power_timer.timeout.get_connections():
			power_timer.timeout.disconnect(connection["callable"] as Callable)
		power_timer.stop()
		# Lock the device as part of suspending so the PIN screen is already
		# displayed before the system sleeps, not only once it wakes up.
		PinLock.lock_now()
		# Do not sleep until the lock screen has actually been presented:
		# wait for the next frames to finish drawing so the display can
		# never show anything other than the PIN screen when it powers off.
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var output: Array = []
		if OS.execute("systemctl", ["suspend"], output) != OK:
			logger.warn("Failed to suspend: '" + output[0] + "'")


# Removes specified child elements from the given Node.
func _remove_children(remove_list: PackedStringArray, parent: Node) -> void:
	var child_count := parent.get_child_count()
	var to_remove_list: Array[Node]

	for child_idx in child_count:
		var child := parent.get_child(child_idx)
		logger.trace("Checking if " + child.name + " in remove list...")
		if child.name in remove_list:
			logger.trace(child.name + " queued for removal!")
			to_remove_list.append(child)
			continue

		logger.trace(child.name + " is not a node we are looking for.")
		var grandchild_count := child.get_child_count()
		if grandchild_count > 0:
			logger.trace("Checking " + child.name + "'s children...")
			_remove_children(remove_list, child)

	for child in to_remove_list:
		logger.trace("Removing " + child.name)
		child.queue_free()
