extends Control
class_name MousePointerOverlay

## Draws a simple pointer at the mouse location, hidden while idle.
##
## The system cursor is not rendered in the streamed session, so menus that
## need to support a mouse draw their own indicator on top of everything.
## The overlay disappears after a few idle seconds so it does not sit on top
## of the UI (e.g. the PIN pad) and reappears on the next mouse motion,
## button press or touch.

## Seconds without pointer/touch activity before the overlay hides.
const IDLE_HIDE_SECONDS := 3.0

var _pos := Vector2.INF
var _idle := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 200
	_pos = get_viewport().get_mouse_position()


func _process(delta: float) -> void:
	if not visible:
		return
	_idle += delta
	if _idle >= IDLE_HIDE_SECONDS:
		visible = false


func _input(event: InputEvent) -> void:
	# Any pointer or touch activity reveals the overlay again; motion and
	# presses also keep it under the finger/cursor.
	if event is InputEventMouseMotion:
		_wake()
		var next := (event as InputEventMouseMotion).position
		if next != _pos:
			_pos = next
			queue_redraw()
	elif event is InputEventMouseButton:
		_wake()
		_pos = (event as InputEventMouseButton).position
		queue_redraw()
	elif event is InputEventScreenTouch:
		_wake()
		_pos = (event as InputEventScreenTouch).position
		queue_redraw()
	elif event is InputEventScreenDrag:
		_wake()
		_pos = (event as InputEventScreenDrag).position
		queue_redraw()


func _wake() -> void:
	_idle = 0.0
	if not visible:
		visible = true


func _draw() -> void:
	if _pos.x < 0.0:
		return
	# A dark halo with a white dot: visible against both light and dark UI.
	draw_circle(_pos, 11.0, Color(0.0, 0.0, 0.0, 0.65))
	draw_circle(_pos, 7.0, Color(1.0, 1.0, 1.0, 0.95))
	draw_circle(_pos, 2.5, Color(0.1, 0.1, 0.1, 1.0))
