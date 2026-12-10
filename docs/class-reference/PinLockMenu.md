# PinLockMenu

**Inherits:** [Control](https://docs.godotengine.org/en/stable/classes/class_control.html)

Full-screen PIN entry lock menu.
## Description

Displays an always-visible numeric keypad which can be operated with a controller, touch, mouse, or a physical keyboard. The menu is shown by a [VisibilityManager](../VisibilityManager) when the pin lock state is pushed onto the menu state machine; entering the correct PIN pops the state to unlock the device.
## Properties

| Type | Name | Default |
| ---- | ---- | ------- |
| [State](../State) | [state](./#state) |  |
| [StateMachine](../StateMachine) | [menu_state_machine](./#menu_state_machine) | <Object> |
| [KeyboardInstance](../KeyboardInstance) | [keyboard_instance](./#keyboard_instance) | <unknown> |
| [GamescopeInstance](../GamescopeInstance) | [gamescope](./#gamescope) | <unknown> |
| [InputPlumberInstance](../InputPlumberInstance) | [input_plumber](./#input_plumber) | <unknown> |
| [StateMachine](../StateMachine) | [global_state_machine](./#global_state_machine) | <Object> |
| [State](../State) | [in_game_state](./#in_game_state) | <Object> |
| [StateMachine](../StateMachine) | [popup_state_machine](./#popup_state_machine) | <Object> |
| [State](../State) | [osk_state](./#osk_state) | <Object> |
| [CustomLogger](../CustomLogger) | [logger](./#logger) | <unknown> |
| [OnScreenKeyboard](../OnScreenKeyboard) | [osk](./#osk) | <unknown> |
| [LineEdit](https://docs.godotengine.org/en/stable/classes/class_lineedit.html) | [pin_field](./#pin_field) | <unknown> |
| [Label](https://docs.godotengine.org/en/stable/classes/class_label.html) | [error_label](./#error_label) | <unknown> |



------------------

## Property Descriptions

### `state`


[State](../State) state


The [State](../State) which causes this menu to be displayed.
### `menu_state_machine`


[StateMachine](../StateMachine) menu_state_machine


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `keyboard_instance`


[KeyboardInstance](../KeyboardInstance) keyboard_instance


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `gamescope`


[GamescopeInstance](../GamescopeInstance) gamescope


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `input_plumber`


[InputPlumberInstance](../InputPlumberInstance) input_plumber


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `global_state_machine`


[StateMachine](../StateMachine) global_state_machine


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `in_game_state`


[State](../State) in_game_state


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `popup_state_machine`


[StateMachine](../StateMachine) popup_state_machine


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `osk_state`


[State](../State) osk_state


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `logger`


[CustomLogger](../CustomLogger) logger


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `osk`


[OnScreenKeyboard](../OnScreenKeyboard) osk


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `pin_field`


[LineEdit](https://docs.godotengine.org/en/stable/classes/class_lineedit.html) pin_field


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `error_label`


[Label](https://docs.godotengine.org/en/stable/classes/class_label.html) error_label


!!! note
    There is currently no description for this property. Please help us by contributing one!


