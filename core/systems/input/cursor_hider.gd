extends Node
class_name CursorHider

## Hides the mouse pointer as soon as the controller, touchscreen, or keyboard
## is used, rather than waiting for the idle timeout. Moving the mouse brings
## it back.

## Window after a controller or touch event in which mouse events are
## ignored: touchscreen input is echoed as mouse events by the compositor,
## and the echo must not immediately undo the hide.
const ECHO_GRACE_MSEC := 250

## Stick deflection required to count as intentional controller input
const DEADZONE := 0.4

var _hidden := false
var _last_direct_input_msec := 0


func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton:
		_hide_cursor()
	elif event is InputEventJoypadMotion:
		if absf((event as InputEventJoypadMotion).axis_value) > DEADZONE:
			_hide_cursor()
	elif event is InputEventAction:
		# While InputPlumber is running it consumes native joypad events and
		# injects controller input as actions carrying a dbus_path meta, so
		# those have to count as controller input too.
		if event.has_meta("dbus_path"):
			_hide_cursor()
	elif event is InputEventScreenTouch or event is InputEventScreenDrag:
		_hide_cursor()
	elif event is InputEventKey:
		_hide_cursor()
	elif event is InputEventMouse:
		_show_cursor()


func _hide_cursor() -> void:
	_last_direct_input_msec = Time.get_ticks_msec()
	if _hidden:
		return
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	_hidden = true


func _show_cursor() -> void:
	# Ignore the mouse events that echo recent touch or controller input
	if Time.get_ticks_msec() - _last_direct_input_msec < ECHO_GRACE_MSEC:
		return
	if not _hidden:
		return
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_hidden = false
