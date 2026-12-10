@tool
extends VBoxContainer
class_name TabLabel

signal pressed

@export var text := "Tab":
	set(v):
		text = v
		if label:
			label.text = v
@export var selected := false:
	set(v):
		selected = v
		if separator:
			separator.visible = v

@onready var label := $%SubsectionLabel
@onready var separator := $%HSeparator


# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	label.text = text
	separator.visible = selected


func _gui_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_accept"):
		pressed.emit()
		accept_event()
		return
	# Touch input is emulated as mouse button events, so handling the mouse
	# click covers both pointer devices. Emit on press so the tab switches
	# immediately, before a drag off the label could cancel it.
	if not event is InputEventMouseButton:
		return
	var mouse_button := event as InputEventMouseButton
	if mouse_button.button_index != MOUSE_BUTTON_LEFT or not mouse_button.pressed:
		return
	pressed.emit()
	accept_event()
