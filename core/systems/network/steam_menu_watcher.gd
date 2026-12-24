extends Resource
class_name SteamMenuWatcher

## Watches which Steam gaming-mode popup is open and emits state_changed when
## the open popup changes. Steam popups open and close by resizing their
## window, so gamescope window-change events drive every check; nothing here
## polls on a timer. Emits cleared when a watched window returns to the
## geometry it had while the desktop was clean, which means any popup has
## fully left the screen. Call process(delta) each frame from a manager node.

signal state_changed(state: String)
signal cleared()
signal popup_present()

# True while a Steam popup window is on screen. Steam hides its popup windows
# by sizing them to 1x1, the same test gamescope itself uses; window geometry
# is the truth and DevTools visibility lags behind it during animations.
var popup_on_screen := false

const NONE := "none"
const QUICK_ACCESS := "quick_access"
const MAIN_MENU := "main_menu"

var current_state := NONE

# Observed Steam popups live in the shared popup state machine, so one stack
# answers which popup (ours or Steam's) is on screen.
var _popup_state_machine := load("res://assets/state/state_machines/popup_state_machine.tres") as StateMachine
var _steam_quick_access_state := load("res://assets/state/states/steam_quick_access.tres") as State
var _steam_main_menu_state := load("res://assets/state/states/steam_main_menu.tres") as State

var logger := Log.get_logger("SteamMenuWatcher")
var _polling := false
var _xwayland: GamescopeDBusXWayland
var _watched_windows: Array[int] = []
var _steam_windows: Array[int] = []
var _popup_windows: Array[int] = []
var _needs_rescan := false


func process(_delta: float) -> void:
	if _xwayland == null:
		_connect_xwayland()
		return

	# A reconnect can beat the daemon republishing its display. Keeping the old
	# state blocks the quick bar, which is the safe direction, so retry there.
	if _needs_rescan and _rescan():
		_needs_rescan = false


func _connect_xwayland() -> void:
	var gamescope := load("res://core/systems/gamescope/gamescope.tres") as GamescopeInstance
	_xwayland = gamescope.get_xwayland(gamescope.XWAYLAND_TYPE_OGUI)
	if _xwayland == null:
		return

	if not _xwayland.window_created.is_connected(_on_window_created):
		_xwayland.window_created.connect(_on_window_created)
		_xwayland.window_property_updated.connect(_on_window_property_updated)
		_xwayland.window_child_created.connect(_on_window_child_created)
		_xwayland.reconnected.connect(_on_reconnected)

	if not _rescan():
		_needs_rescan = true


## A restarted daemon holds no window subscriptions, so watch again from
## scratch. State is only reset once a scan actually sees the display, so a
## reconnect racing the daemon's republish keeps the old (blocking) state.
func _on_reconnected() -> void:
	_watched_windows.clear()
	_popup_windows.clear()
	_steam_windows.clear()

	if not _rescan():
		_needs_rescan = true
		return

	_set_observed(NONE)


## Re-watch every window, re-detect Steam windows, and re-check for an
## on-screen popup. Returns false when the daemon has no windows yet.
func _rescan() -> bool:
	_popup_windows.clear()
	var windows := _xwayland.get_all_windows(_xwayland.root_window_id)
	if windows.is_empty():
		return false

	for window in windows:
		_watch_window(window)

	# Steam windows are the ones sharing a process with the window that holds
	# input focus; games also resize, so only Steam windows count as popups.
	var steam_pids := PackedInt64Array()
	for window in windows:
		if _xwayland.has_input_focus(window):
			steam_pids = _xwayland.get_pids_for_window(window)
			break

	for window in windows:
		for pid in _xwayland.get_pids_for_window(window):
			if pid in steam_pids and not window in _steam_windows:
				_steam_windows.append(window)

	for window in _steam_windows:
		for child in _xwayland.get_window_children(window):
			_watch_window(child)
			_popup_windows.append(child)

	# A popup may already be on screen while we are connecting, or when the
	# daemon or Steam restart under us. Classify it so the stack gets populated.
	var on_screen := false
	for window in _popup_windows:
		if _is_on_screen(window):
			on_screen = true
			break

	if on_screen and not popup_on_screen:
		popup_present.emit()

	popup_on_screen = on_screen
	if on_screen:
		poll_now.call_deferred()
	elif current_state != NONE:
		_set_observed(NONE)

	return true

func _watch_window(window_id: int) -> void:
	if window_id <= 0 or window_id in _watched_windows:
		return
	if _xwayland.watch_window(window_id) != OK:
		return

	_watched_windows.append(window_id)


func _on_window_created(window_id: int) -> void:
	_watch_window(window_id)

	# A Steam UI window that appeared after bind (Steam restarted under us)
	# needs its children enumerated; window creation is rare enough to re-scan.
	if not window_id in _popup_windows:
		_rescan()


## Steam popup windows are created as children of the Steam UI window. Watch
## them so their geometry changes drive presence and state. The window can
## grow before our watch lands, so its geometry is checked immediately too.
func _on_window_child_created(_parent: int, child: int) -> void:
	_watch_window(child)
	if child not in _popup_windows:
		_popup_windows.append(child)

	if _is_on_screen(child):
		if not popup_on_screen:
			popup_on_screen = true
			popup_present.emit()
		poll_now.call_deferred()


func _on_window_property_updated(window_id: int, property: String) -> void:
	if property != "Geometry":
		return

	if window_id in _popup_windows and _is_on_screen(window_id) and not popup_on_screen:
		popup_on_screen = true
		popup_present.emit()

	_settle_window(window_id)


## Classifies the open popup after a window change, then reports whether the
## window is back at its resting geometry, which means it fully left screen.
## Classifies the open popup after a window change, then reports whether every
## popup window is hidden again, which means any popup fully left the screen.
func _settle_window(_window_id: int) -> void:
	await poll_now()
	if current_state != NONE:
		return

	for window in _popup_windows:
		if _is_on_screen(window):
			return

	# Falling edge only: a popup must actually have been on screen to have
	# "fully cleared". Windows are created at 1x1 before their slide, so an
	# idle check must never emit.
	if not popup_on_screen:
		return

	popup_on_screen = false
	_popup_state_machine.remove_state(_steam_quick_access_state)
	_popup_state_machine.remove_state(_steam_main_menu_state)
	cleared.emit()


## True while a window is bigger than the 1x1 size Steam uses to hide popups.
func _is_on_screen(window_id: int) -> bool:
	if not _xwayland.has_window(window_id):
		return false

	var size := _xwayland.get_window_size(window_id)
	return size.x > 1 or size.y > 1


## Classifies which popup is visible through the client's local DevTools port.
func poll_now() -> void:
	while _polling:
		# A check is already running; its result will be fresher than anything
		# read now, so wait for it instead of stacking checks.
		await (Engine.get_main_loop() as SceneTree).process_frame

	_polling = true
	var state := NONE
	if await _page_visible("QuickAccess"):
		state = QUICK_ACCESS
	elif await _page_visible("MainMenu"):
		state = MAIN_MENU
	_polling = false
	_set_observed(state)


## Publish the observed popup on the shared stack; the stack holding one popup
## at a time is what keeps Steam and our popups mutually exclusive.
func _set_observed(state: String) -> void:
	if state == current_state:
		return

	current_state = state
	logger.info("Steam menu state changed to: " + state)

	if state == QUICK_ACCESS:
		_popup_state_machine.push_state(_steam_quick_access_state)
	elif state == MAIN_MENU:
		_popup_state_machine.push_state(_steam_main_menu_state)
	else:
		_popup_state_machine.remove_state(_steam_quick_access_state)
		_popup_state_machine.remove_state(_steam_main_menu_state)

	state_changed.emit(state)


## Returns true when a page whose title starts with the given prefix is visible.
func _page_visible(prefix: String) -> bool:
	var request := HTTPRequest.new()
	Engine.get_main_loop().root.add_child(request)
	request.request("http://127.0.0.1:8080/json/list")
	var args := await request.request_completed as Array
	request.queue_free()
	if args[0] != HTTPRequest.Result.RESULT_SUCCESS or args[1] != 200:
		return false

	var pages = JSON.parse_string((args[3] as PackedByteArray).get_string_from_utf8())
	if not (pages is Array):
		return false

	for page in pages:
		if not String(page.get("title", "")).begins_with(prefix):
			continue
		if await _devtools_page_is_visible(String(page.get("webSocketDebuggerUrl", ""))):
			return true
	return false


func _devtools_page_is_visible(ws_url: String) -> bool:
	if ws_url.is_empty():
		return false

	var peer := WebSocketPeer.new()
	if peer.connect_to_url(ws_url) != OK:
		return false

	var root_loop := Engine.get_main_loop() as SceneTree
	var deadline := Time.get_ticks_msec() + 1000
	while peer.get_ready_state() != WebSocketPeer.STATE_OPEN:
		if Time.get_ticks_msec() > deadline or peer.get_ready_state() == WebSocketPeer.STATE_CLOSED:
			logger.debug("Timed out opening DevTools socket")
			return false
		peer.poll()
		await root_loop.process_frame

	var command := JSON.stringify({
		"id": 1,
		"method": "Runtime.evaluate",
		"params": {"expression": "document.visibilityState", "returnByValue": true},
	})
	peer.send_text(command)
	deadline = Time.get_ticks_msec() + 1000
	while Time.get_ticks_msec() < deadline:
		peer.poll()
		while peer.get_available_packet_count() > 0:
			var message = JSON.parse_string(peer.get_packet().get_string_from_utf8())
			if message is Dictionary and int(message.get("id", 0)) == 1:
				var result: Dictionary = message.get("result", {})
				var value: Dictionary = result.get("result", {})
				return String(value.get("value", "")) == "visible"
		await root_loop.process_frame

	return false
