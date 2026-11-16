extends Control
class_name MousePointerOverlay

## Draws a simple, always-visible pointer at the mouse location.
##
## The system cursor is not rendered in the streamed session, so menus that
## need to support a mouse draw their own indicator on top of everything.

var _pos := Vector2.INF


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 200
	_pos = get_viewport().get_mouse_position()


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var next := (event as InputEventMouseMotion).position
		if next != _pos:
			_pos = next
			queue_redraw()


func _draw() -> void:
	if _pos.x < 0.0:
		return
	# A dark halo with a white dot: visible against both light and dark UI.
	draw_circle(_pos, 11.0, Color(0.0, 0.0, 0.0, 0.65))
	draw_circle(_pos, 7.0, Color(1.0, 1.0, 1.0, 0.95))
	draw_circle(_pos, 2.5, Color(0.1, 0.1, 0.1, 1.0))
