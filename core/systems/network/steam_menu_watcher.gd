extends Resource
class_name SteamMenuWatcher

## Watches Steam popups and emits state_changed, marking a flapping popup as hung.

signal state_changed(state: String)
signal cleared()
signal popup_present()
signal hung_changed(hung: bool)

# True while a non-background popup candidate is on screen, per geometry.
var popup_on_screen := false

const NONE := "none"
const QUICK_ACCESS := "quick_access"
const MAIN_MENU := "main_menu"

var current_state := NONE

## True while a hung Steam flaps its popup, so its popup no longer blocks the pad.
## shortcut: flap counting is a heuristic, upgrade if a hung Steam never flaps.
var hung := false

const FLAP_WINDOW_MS := 5000
const FLAP_EDGES := 4
var _edges: Array[int] = []
var _ever_classified := false

# One shared stack answers which popup, ours or Steam's, is on screen.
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

# One settle per frame keeps a slide's event burst from stacking DevTools calls.
var _settle_pending := false

## Set when a candidate crosses on screen, retired when DevTools classifies it.
var classify_pending := false


## True while a closable Steam popup is on screen and opening ours would overlap.
func blocks_open() -> bool:
	# A hung popup cannot be closed, so waiting on it would starve the pad forever.
	return not hung and popup_on_screen and (current_state != NONE or classify_pending)


func _init() -> void:
	# The daemon may publish its display after load, so displays_updated retries.
	_connect_xwayland()
	cleared.connect(_on_cleared)


func process(_delta: float) -> void:
	if _xwayland == null:
		return

	# A reconnect can beat the daemon's republish, so keep the old blocking state.
	if _needs_rescan and _rescan():
		logger.debug("Rescan succeeded; retiring rescan flag")
		_needs_rescan = false

	if _settle_pending:
		_settle_pending = false
		_settle_window()


## An observed clear is the only proof of recovery, so it clears the hung state.
func _on_cleared() -> void:
	if not hung:
		return

	_edges.clear()
	hung = false
	logger.info("Popup observed cleared; hung cleared")
	hung_changed.emit(false)


## Counts one flap edge, called for every classification flip with presence held.
func _note_flip() -> void:
	var now := Time.get_ticks_msec()
	_edges.append(now)
	while _edges.size() > 0 and now - _edges[0] > FLAP_WINDOW_MS:
		_edges.pop_front()

	if not hung and _ever_classified and _edges.size() >= FLAP_EDGES:
		hung = true
		logger.info("Steam popup is flapping with {0} edges in {1} ms; declaring Steam hung".format(
			[_edges.size(), FLAP_WINDOW_MS]))
		hung_changed.emit(true)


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


## Re-watches after a daemon restart, keeping old state until a scan sees the display.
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


## Re-watches every window and classifies popups, false if the daemon has none.
func _rescan() -> bool:
	_popup_windows.clear()
	_background.clear()
	_steam_windows.clear()
	var windows := _xwayland.get_all_windows(_xwayland.root_window_id)
	if windows.is_empty():
		return false

	for window in windows:
		_watch_window(window)

	# Only Steam windows are candidates, and pid-1 daemon windows never are.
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

	# Classify whatever is already on screen at connect or restart time.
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


## Every steam-process window is a candidate because popups can be born at full size.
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

	# A Steam UI window that appeared after bind needs its children enumerated.
	if not window_id in _steam_windows:
		_rescan()


## Steam popup windows are children of the Steam UI window, watched for presence.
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

	# Windows found outside a scan become candidates on their first geometry event.
	if not window_id in _popup_windows and _owned_by_steam(window_id):
		_add_candidate(window_id)

	var size := _xwayland.get_window_size(window_id)
	var is_candidate := window_id in _popup_windows
	var on_screen := is_candidate and size.x > 1 and size.y > 1
	logger.debug("Geometry changed: window {0} size {1}, candidate {2}, on_screen {3}, background {4}".format(
		[window_id, size, is_candidate, on_screen, window_id in _background]))

	if not is_candidate:
		return

	# Crossing back through hidden re-arms a background view as a popup candidate.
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


## Classifies the open popup, then reports whether every candidate hid again.
func _settle_window() -> void:
	await poll_now()
	if current_state != NONE:
		logger.debug("Settle: classified as {0}; popup still open".format([current_state]))
		return

	if _any_candidate_on_screen():
		return

	# Falling edge only, an idle check must never emit.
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
		# An in-flight check answers fresher than a new one, so don't stack.
		await (Engine.get_main_loop() as SceneTree).process_frame

	_polling = true
	var qam_visible := await _page_visible("QuickAccess")
	var menu_visible := false if qam_visible else await _page_visible("MainMenu")
	var state := QUICK_ACCESS if qam_visible else (MAIN_MENU if menu_visible else NONE)
	logger.debug("Popup classify: QuickAccess visible {0}, MainMenu visible {1} -> {2}".format(
		[qam_visible, menu_visible, state]))
	_polling = false
	popup_on_screen = _any_candidate_on_screen()

	# Geometry is the truth for presence, so a page that reports visible while nothing is on screen is a webhelper that outlived its popup.
	if state != NONE and not popup_on_screen:
		logger.debug("Judgment: classify={0} but nothing on screen; forcing none".format([state]))
		state = NONE

	# Never downgrade while on screen.
	if state == NONE and current_state != NONE and popup_on_screen:
		logger.debug("Judgment: classify=none but popup on screen; keeping {0}".format([current_state]))
		return

	var was_blocking := blocks_open()

	# On screen with no popup page is a persistent view, so dismiss it.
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


## Publishes the observed popup on the shared stack that keeps popups exclusive.
func _set_observed(state: String) -> void:
	if state == current_state:
		return

	# A classification flip with presence held is what a real hung looks like.
	if popup_on_screen and _ever_classified and state != NONE and current_state != NONE:
		_note_flip()

	if state != NONE:
		_ever_classified = true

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
	# A wedged webhelper answers nothing, so do not spend the default three seconds waiting for one.
	request.timeout = 1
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
	var deadline := Time.get_ticks_msec() + 500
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
	deadline = Time.get_ticks_msec() + 500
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
