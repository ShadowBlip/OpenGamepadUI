extends LineEdit
class_name SearchBar

signal search_submitted(text: String)

var state_machine := load("res://assets/state/state_machines/menu_state_machine.tres") as StateMachine
var library_state := load("res://assets/state/states/library.tres") as State

var keyboard_context := KeyboardContext.new(KeyboardContext.TYPE.GODOT, self)
@export var keyboard: KeyboardInstance = preload("res://core/global/keyboard_instance.tres")



# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	text_changed.connect(_on_text_changed)


func _on_text_changed(new_text: String) -> void:
	if state_machine.current_state() != library_state:
		state_machine.push_state(library_state)
		grab_focus.call_deferred()
	search_submitted.emit(text)


# Handle GUI input to request opening the on-screen keyboard.
func _gui_input(event: InputEvent) -> void:
	# A single tap means "I want to type", the way a text field behaves on a
	# phone. Touches synthesized from mouse events must not take this path so
	# the double-click rule below keeps its meaning. The event is not
	# consumed, so focus and caret placement still happen as usual.
	if event is InputEventScreenTouch and event.pressed \
			and not event.is_from_emulation():
		_open_keyboard()

	if not has_focus():
		return
	
	# A double click means "I want to type", matching the gamepad flow of
	# focusing with X then opening the keyboard with A. A single click never
	# opens the keyboard, even if the bar still holds focus from before.
	# The event is not consumed, so the caret still moves to the click.
	if event is InputEventMouseButton \
			and event.pressed \
			and event.double_click \
			and event.button_index == MOUSE_BUTTON_LEFT:
		_open_keyboard()
		return
	
	if not event.is_action_released("ogui_south"):
		return
	
	_open_keyboard()


# Enters the state this bar lives in and opens the virtual keyboard.
func _open_keyboard() -> void:
	if state_machine.current_state() != library_state:
		state_machine.push_state(library_state)
	keyboard.open(keyboard_context)
