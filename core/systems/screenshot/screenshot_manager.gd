@icon("res://assets/icons/camera.svg")
extends Resource
class_name ScreenshotManager

## Captures screenshots of the running game through Gamescope.
##
## Screenshots are requested from Gamescope over its control protocol, which
## writes the base plane only (the game itself, without the OpenGamepadUI
## overlay) to /tmp/gamescope.png. The file is then copied into the
## screenshots folder with an "ogui-" prefix and a timestamp.[br][br]
##
## Nothing is captured when no game is running or focused.[br][br]
##
##     [codeblock]
##     const ScreenshotManager := preload("res://core/systems/screenshot/screenshot_manager.tres")
##     ...
##     ScreenshotManager.take_screenshot()
##     [/codeblock]

## Emitted after a screenshot has been saved to disk
signal screenshot_saved(path: String)

## The path Gamescope writes screenshots to
const SCREENSHOT_PATH := "/tmp/gamescope.png"
## How long to wait for Gamescope to write the screenshot file
const SCREENSHOT_TIMEOUT_MS := 3000
## How often to check for the screenshot file while waiting
const SCREENSHOT_POLL_MS := 50

var gamescope := load("res://core/systems/gamescope/gamescope.tres") as GamescopeInstance
var launch_manager := load("res://core/global/launch_manager.tres") as LaunchManager
var notification_manager := load("res://core/global/notification_manager.tres") as NotificationManager

var logger := Log.get_logger("ScreenshotManager")

## Whether a screenshot capture is currently in progress
var _capturing := false


## Takes a screenshot of the currently running game, if there is one. Does
## nothing when no game is running or focused.
func take_screenshot() -> void:
	if _capturing:
		logger.debug("Screenshot already in progress. Skipping.")
		return
	if not launch_manager.is_game_on_top():
		logger.info("No game is running or focused. Skipping screenshot.")
		_notify("No game running. Screenshot skipped.")
		return
	var xwayland := _get_xwayland()
	if not xwayland:
		logger.error("No Gamescope instance available. Unable to take screenshot.")
		_notify("Screenshots are unavailable.")
		return
	_capturing = true
	# Remove any stale file so we can tell when Gamescope writes a new one.
	DirAccess.remove_absolute(SCREENSHOT_PATH)
	xwayland.request_screenshot()
	var path: String = await _wait_for_screenshot()
	_capturing = false
	if path.is_empty():
		logger.error("Gamescope did not write a screenshot to " + SCREENSHOT_PATH)
		_notify("Failed to take screenshot.")
		return
	var saved := _save_screenshot(path)
	if saved.is_empty():
		_notify("Failed to save screenshot.")
		return
	screenshot_saved.emit(saved)
	_notify("Screenshot saved to: " + saved)


## Returns the Gamescope XWayland instance to request screenshots from.
func _get_xwayland() -> GamescopeXWayland:
	var xwayland := gamescope.get_xwayland(gamescope.XWAYLAND_TYPE_OGUI)
	if not xwayland:
		xwayland = gamescope.get_xwayland(gamescope.XWAYLAND_TYPE_PRIMARY)
	return xwayland


## Waits for Gamescope to write the screenshot file and returns its path, or
## an empty string if it times out. The file size must be stable across two
## checks so we never copy a partially written file.
func _wait_for_screenshot() -> String:
	var tree := Engine.get_main_loop() as SceneTree
	var waited := 0
	var last_size := -1
	while waited < SCREENSHOT_TIMEOUT_MS:
		var size := _screenshot_size()
		if size > 0 and size == last_size:
			return SCREENSHOT_PATH
		last_size = size
		await tree.create_timer(SCREENSHOT_POLL_MS / 1000.0).timeout
		waited += SCREENSHOT_POLL_MS
	return ""


## Returns the size of the Gamescope screenshot file, or -1 if it does not exist.
func _screenshot_size() -> int:
	if not FileAccess.file_exists(SCREENSHOT_PATH):
		return -1
	var file := FileAccess.open(SCREENSHOT_PATH, FileAccess.READ)
	if not file:
		return -1
	var size := file.get_length()
	file.close()
	return size


## Copies the screenshot file into the screenshots folder, naming it with an
## "ogui-" prefix and a timestamp. Returns the saved path or an empty string.
func _save_screenshot(source: String) -> String:
	var bytes := FileAccess.get_file_as_bytes(source)
	if bytes.is_empty():
		logger.error("Screenshot file is empty: " + source)
		return ""
	var dir := _screenshots_dir()
	if DirAccess.make_dir_recursive_absolute(dir) != OK:
		logger.error("Failed to create screenshots directory: " + dir)
		return ""
	var path := _unique_path(dir)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if not file:
		logger.error("Failed to open file for writing: " + path)
		return ""
	file.store_buffer(bytes)
	file.close()
	logger.info("Saved screenshot: " + path)
	return path


## Returns the directory screenshots are saved to.
func _screenshots_dir() -> String:
	var home := OS.get_environment("HOME")
	if home.is_empty():
		return "user://screenshots"
	return home.path_join("Pictures/Screenshots")


## Returns a unique file path in the given directory, named with an "ogui-"
## prefix and the current Unix timestamp.
func _unique_path(dir: String) -> String:
	var epoch := int(Time.get_unix_time_from_system())
	var path := dir.path_join("ogui-%d.png" % epoch)
	var count := 1
	while FileAccess.file_exists(path):
		path = dir.path_join("ogui-%d-%d.png" % [epoch, count])
		count += 1
	return path


## Shows a notification to the user.
func _notify(text: String) -> void:
	notification_manager.show(Notification.new(text))