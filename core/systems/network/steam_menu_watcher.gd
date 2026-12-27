extends Resource
class_name SteamMenuWatcher

## Watches which Steam gaming-mode popup is open and emits state_changed when
## the open popup changes. Steam popups open and close by sizing their window,
## so gamescope window-change events drive every check; nothing here polls on
## a timer. Every steam-process window is a popup candidate: windows can be
## born at full menu size, so presence comes from geometry crossings, not from
## a parked 1x1 baseline. A candidate that is on screen while no popup page is
## visible is a persistent webhelper view and gets marked background, which
## stops it from blocking. Call process(delta) each frame from a manager node.

signal state_changed(state: String)
signal cleared()
signal popup_present()

# True while a popup candidate that is not background is on screen. Presence
# comes from geometry, which is the truth; DevTools visibility lags behind it
# during animations and says nothing about windows that never show a page.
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
var _steam_pids := PackedInt64Array()
var _popup_windows: Array[int] = []
var _background: Array[int] = []
var _needs_rescan := false

# Many geometry events arrive while a popup slides in. One settle per frame
# keeps that burst from queueing a separate DevTools classify call per event.
var _settle_pending := false

## True while a crossing that is on screen awaits its DevTools
## classification. Armed when presence fires and retired when a
## classification resolves, so an unclassified crossing blocks only until
## DevTools answers. A wedged view flapping from hidden to large without ever
## showing a popup page gets dismissed into background and stops blocking the
## quick bar.
var classify_pending := false


## True while opening anything would risk two popups at once: a classified
## popup is up, or an uncategorized crossing is still awaiting its answer.
func blocks_open() -> bool:
	return popup_on_screen and (current_state != NONE or classify_pending)


func _init() -> void:
	# The daemon may publish its display after we load, so retries come from
	# displays_updated instead of a poll each frame.
	_connect_xwayland()


func process(_delta: float) -> void:
	if _xwayland == null:
		return

	# A reconnect can beat the daemon republishing its display. Keeping the old
	# state blocks the quick bar, which is the safe direction, so retry there.
	if _needs_rescan and _rescan():
		logger.debug("Rescan succeeded; retiring rescan flag")
		_needs_rescan = false

	if _settle_pending:
		_settle_pending = false
		_settle_window()


func _connect_xwayland() -> void:
	var gamescope := load("res://core/systems/gamescope/gamescope.tres") as GamescopeInstance
	_xwayland = gamescope.get_xwayland(gamescope.XWAYLAND_TYPE_OGUI)
	if _xwayland == null:
		if not gamescope.displays_updated.is_connected(_connect_xwayland):
			gamescope.displays_updated.connect(_connect_xwayland)
		return

	if not _xwayland.window_created.is_connected(_on_window_created):
		_xwayland.window_created.connect(_on_window_created)
		_xwayland.window_property_updated.connect(_on_window_property_updated)
		_xwayland.window_child_created.connect(_on_window_child_created)
		_xwayland.reconnected.connect(_on_reconnected)
		logger.info("Armed watcher signals: window_created, window_property_updated, window_child_created, reconnected")

	if not _rescan():
		_needs_rescan = true
		logger.info("Daemon has no windows yet; arming rescan flag")


## A restarted daemon holds no window subscriptions, so watch again from
## scratch. State is only reset once a scan actually sees the display, so a
## reconnect racing the daemon's republish keeps the old (blocking) state.
func _on_reconnected() -> void:
	logger.info("gamescope-dbus reconnected; rescanning popup watches")
	_watched_windows.clear()
	_popup_windows.clear()
	_background.clear()
	_steam_windows.clear()

	if not _rescan():
		_needs_rescan = true
		logger.info("Daemon has no windows yet; arming rescan flag")
		return

	_set_observed(NONE)


## Re-watch every window, re-detect Steam windows, and re-check for an
## on-screen popup. Returns false when the daemon has no windows yet.
func _rescan() -> bool:
	_popup_windows.clear()
	_background.clear()
	_steam_windows.clear()
	var windows := _xwayland.get_all_windows(_xwayland.root_window_id)
	if windows.is_empty():
		return false

	for window in windows:
		_watch_window(window)

	# Steam windows are the ones sharing a process with the window that holds
	# input focus; games also resize, so only Steam windows count as candidates.
	# Skip windows whose only pid is 1, which belong to the daemon itself. A
	# webhelper rebuild can leave one holding focus, and anchoring on it
	# would make every internal window a popup candidate and block the quick
	# bar.
	_steam_pids = PackedInt64Array()
	for window in windows:
		if not _xwayland.has_input_focus(window):
			continue
		var pids := _xwayland.get_pids_for_window(window)
		if pids.size() == 1 and pids[0] == 1:
			continue
		_steam_pids = pids
		break

	for window in windows:
		for pid in _xwayland.get_pids_for_window(window):
			if pid in _steam_pids:
				_steam_windows.append(window)
				_add_candidate(window)
				break

	for window in _steam_windows:
		for child in _xwayland.get_window_children(window):
			_watch_window(child)
			_add_candidate(child)

	# A popup may already be on screen while we are connecting, or when the
	# daemon or Steam restart under us. Classify it so the stack gets populated
	# and persistent views get marked background.
	var on_screen := _any_candidate_on_screen()
	logger.debug("Rescan: steam pids " + str(_steam_pids) + ", candidates " + str(_popup_windows) + ", on_screen " + str(on_screen))

	if on_screen and not popup_on_screen:
		popup_on_screen = true
		logger.info("Firing popup_present (rescan)")
		popup_present.emit()

	if on_screen:
		classify_pending = true
		poll_now.call_deferred()
	elif current_state != NONE:
		_set_observed(NONE)

	return true


## Every steam-process window is a popup candidate. Steam shows and hides
## popups by sizing, and windows can be born at full menu size, so no parked
## baseline is assumed.
func _add_candidate(window_id: int) -> void:
	if window_id <= 0 or window_id in _popup_windows:
		return

	_popup_windows.append(window_id)
	logger.debug("Armed popup candidate: window {0} size {1}".format([window_id, _xwayland.get_window_size(window_id)]))


func _watch_window(window_id: int) -> void:
	if window_id <= 0 or window_id in _watched_windows:
		return
	if _xwayland.watch_window(window_id) != OK:
		return

	_watched_windows.append(window_id)
	logger.debug("Armed window watch: {0}".format([window_id]))


func _on_window_created(window_id: int) -> void:
	logger.debug("Window created: {0}".format([window_id]))
	_watch_window(window_id)

	# A Steam UI window that appeared after bind (Steam restarted under us)
	# needs its children enumerated; window creation is rare enough to re-scan.
	if not window_id in _steam_windows:
		_rescan()


## Steam popup windows are children of the Steam UI window. Watch them so
## geometry drives presence and state; the window can grow before our watch
## lands, so its size is checked immediately too.
func _on_window_child_created(parent: int, child: int) -> void:
	logger.debug("Steam child window created: {0} under {1} size {2}".format(
		[child, parent, _xwayland.get_window_size(child)]))
	_watch_window(child)
	_add_candidate(child)

	if _is_on_screen(child) and not popup_on_screen:
		popup_on_screen = true
		classify_pending = true
		logger.info("Firing popup_present (child window {0}); arming classify pending".format([child]))
		popup_present.emit()
		poll_now.call_deferred()


func _on_window_property_updated(window_id: int, property: String) -> void:
	if property != "Geometry":
		return

	# Steam windows discovered outside a scan become candidates on their first
	# geometry event, so a popup born after bind is never missed.
	if not window_id in _popup_windows and _owned_by_steam(window_id):
		_add_candidate(window_id)

	var size := _xwayland.get_window_size(window_id)
	var is_candidate := window_id in _popup_windows
	var on_screen := is_candidate and size.x > 1 and size.y > 1
	logger.debug("Geometry changed: window {0} size {1}, candidate {2}, on_screen {3}, background {4}".format(
		[window_id, size, is_candidate, on_screen, window_id in _background]))

	if not is_candidate:
		return

	# A background view returning to hidden re-arms it as a popup candidate;
	# only crossing back through hidden can make it a popup again.
	if not on_screen and window_id in _background:
		_background.erase(window_id)
		logger.debug("Window {0} hidden again; re-armed as popup candidate".format([window_id]))
		return

	if on_screen and not window_id in _background and not popup_on_screen:
		popup_on_screen = true
		classify_pending = true
		logger.info("Firing popup_present (geometry, window {0}); arming classify pending".format([window_id]))
		popup_present.emit()

	_settle_pending = true


func _owned_by_steam(window_id: int) -> bool:
	for pid in _xwayland.get_pids_for_window(window_id):
		if pid in _steam_pids:
			return true
	return false


## Classifies the open popup after a window change, then reports whether every
## candidate is hidden again, which means any popup fully left the screen.
func _settle_window() -> void:
	await poll_now()
	if current_state != NONE:
		logger.debug("Settle: classified as {0}; popup still open".format([current_state]))
		return

	for window in _popup_windows:
		if window in _background:
			continue
		if _is_on_screen(window):
			logger.debug("Settle: window {0} still on screen at size {1}".format([window, _xwayland.get_window_size(window)]))
			return

	# Falling edge only: a popup must actually have been on screen to have
	# "fully cleared". An idle check must never emit.
	if not popup_on_screen:
		return

	logger.info("All popup candidates off screen; emitting cleared")
	popup_on_screen = false
	_popup_state_machine.remove_state(_steam_quick_access_state)
	_popup_state_machine.remove_state(_steam_main_menu_state)
	cleared.emit()


## True while any candidate that is not background is on screen.
func _any_candidate_on_screen() -> bool:
	for window in _popup_windows:
		if window in _background:
			continue
		if _is_on_screen(window):
			return true
	return false


## True while a window is bigger than the 1x1 size Steam uses to hide popups.
func _is_on_screen(window_id: int) -> bool:
	if not _xwayland.has_window(window_id):
		logger.debug("Judgment: window {0} on_screen=false, reason=window no longer exists".format([window_id]))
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
	var qam_visible := await _page_visible("QuickAccess")
	var menu_visible := false if qam_visible else await _page_visible("MainMenu")
	var state := QUICK_ACCESS if qam_visible else (MAIN_MENU if menu_visible else NONE)
	logger.debug("Popup classify: QuickAccess visible {0}, MainMenu visible {1} -> {2}".format(
		[qam_visible, menu_visible, state]))
	_polling = false

	# DevTools visibility flickers while a popup is open and can read hidden
	# between frames. Geometry is the truth for presence, so never downgrade
	# to none while a candidate is still on screen.
	if state == NONE and current_state != NONE and popup_on_screen:
		logger.debug("Judgment: classify=none but popup on screen; keeping {0}".format([current_state]))
		return

	var was_blocking := blocks_open()

	# An on-screen window with no popup page visible is a persistent view, not
	# an animation lag: DevTools answers after the slide lands. Dismissing it
	# here is what keeps a wedged flapping view from blocking forever. A slow
	# popup still blocks through the stack once its page reports visible.
	if state == NONE:
		for window in _popup_windows:
			if _is_on_screen(window) and not window in _background:
				_background.append(window)
				logger.debug("Marked window {0} background: on screen at size {1} with no popup page visible".format(
					[window, _xwayland.get_window_size(window)]))

	popup_on_screen = _any_candidate_on_screen()
	classify_pending = false
	logger.debug("Retired classify pending; presence after classify: {0}".format([popup_on_screen]))
	if was_blocking and not blocks_open():
		logger.info("Blocking lifted with no popup left; emitting cleared")
		cleared.emit()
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
		logger.debug("DevTools HTTP list failed: result={0} status={1}".format([args[0], args[1]]))
		return false

	var pages = JSON.parse_string((args[3] as PackedByteArray).get_string_from_utf8())
	if not (pages is Array):
		logger.debug("DevTools HTTP list returned no page array")
		return false

	for page in pages:
		if not String(page.get("title", "")).begins_with(prefix):
			continue
		if await _devtools_page_is_visible(String(page.get("webSocketDebuggerUrl", ""))):
			return true

	logger.debug("DevTools: no visible page titled '{0}...'".format([prefix]))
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
			logger.debug("DevTools socket timed out for {0}".format([ws_url]))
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
				var visibility := String(value.get("value", ""))
				logger.debug("DevTools visibility for {0}: {1}".format([ws_url, visibility]))
				return visibility == "visible"
		await root_loop.process_frame

	logger.debug("DevTools: no visibility answer for {0}".format([ws_url]))
	return false
