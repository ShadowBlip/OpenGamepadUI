# OnScreenKeyboard

**Inherits:** [Control](https://docs.godotengine.org/en/stable/classes/class_control.html)


## Properties

| Type | Name | Default |
| ---- | ---- | ------- |
| [GamescopeInstance](../GamescopeInstance) | [gamescope](./#gamescope) | <unknown> |
| [InputPlumberInstance](../InputPlumberInstance) | [inputplumber](./#inputplumber) | <unknown> |
| [StateMachine](../StateMachine) | [state_machine](./#state_machine) | <unknown> |
| [StateMachine](../StateMachine) | [popup_state_machine](./#popup_state_machine) | <Object> |
| [State](../State) | [in_game_state](./#in_game_state) | <unknown> |
| [State](../State) | [osk_state](./#osk_state) | <Object> |
| [InputIconManager](../InputIconManager) | [input_icons](./#input_icons) | <unknown> |
| [KeyboardLayout](../KeyboardLayout) | [layout](./#layout) |  |
| [KeyboardInstance](../KeyboardInstance) | [instance](./#instance) | <Object> |
| [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) | [closable](./#closable) | true |
| [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) | [y_backspace_enabled](./#y_backspace_enabled) | true |
| [CustomLogger](../CustomLogger) | [logger](./#logger) | <unknown> |
| [VBoxContainer](https://docs.godotengine.org/en/stable/classes/class_vboxcontainer.html) | [rows_container](./#rows_container) | <unknown> |

## Methods

| Returns | Signature |
| ------- | --------- |
| void | [populate_keyboard](./#populate_keyboard)() |
| void | [open](./#open)() |
| void | [close](./#close)() |
| void | [set_layout](./#set_layout)(key_layout: [KeyboardLayout](../KeyboardLayout)) |
| void | [set_joypad_glyphs_visible](./#set_joypad_glyphs_visible)(show_glyphs: [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html)) |
| void | [set_focus_highlight_visible](./#set_focus_highlight_visible)(show_highlight: [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html)) |
| void | [set_mode_shift](./#set_mode_shift)(mode: [int](https://docs.godotengine.org/en/stable/classes/class_int.html)) |


------------------

## Property Descriptions

### `gamescope`


[GamescopeInstance](../GamescopeInstance) gamescope


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `inputplumber`


[InputPlumberInstance](../InputPlumberInstance) inputplumber


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `state_machine`


[StateMachine](../StateMachine) state_machine


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `popup_state_machine`


[StateMachine](../StateMachine) popup_state_machine


State machine to use to switch menu states in response to input events.
### `in_game_state`


[State](../State) in_game_state


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `osk_state`


[State](../State) osk_state


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `input_icons`


[InputIconManager](../InputIconManager) input_icons


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `layout`


[KeyboardLayout](../KeyboardLayout) layout


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `instance`


[KeyboardInstance](../KeyboardInstance) instance


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `closable`


[bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) closable = <span style="color: red;">true</span>


Whether the user can close the keyboard (e.g. by pressing B). Set to [code](https://docs.godotengine.org/en/stable/classes/class_code.html)false[/code](https://docs.godotengine.org/en/stable/classes/class_/code.html) for keyboards which must stay on screen, like the PIN entry lock keypad.
### `y_backspace_enabled`


[bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) y_backspace_enabled = <span style="color: red;">true</span>


Whether a Y button release acts as backspace for the focused text field while the keyboard is open. The PIN lock keypad disables this in privacy mode, where every controller press belongs to the PIN mapping and the field must not be edited behind the user's back.
### `logger`


[CustomLogger](../CustomLogger) logger


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `rows_container`


[VBoxContainer](https://docs.godotengine.org/en/stable/classes/class_vboxcontainer.html) rows_container


!!! note
    There is currently no description for this property. Please help us by contributing one!




------------------

## Method Descriptions

### `populate_keyboard()`


void **populate_keyboard**()


!!! note
    There is currently no description for this method. Please help us by contributing one!

### `open()`


void **open**()


!!! note
    There is currently no description for this method. Please help us by contributing one!

### `close()`


void **close**()


!!! note
    There is currently no description for this method. Please help us by contributing one!

### `set_layout()`


void **set_layout**(key_layout: [KeyboardLayout](../KeyboardLayout))


!!! note
    There is currently no description for this method. Please help us by contributing one!

### `set_joypad_glyphs_visible()`


void **set_joypad_glyphs_visible**(show_glyphs: [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html))


Shows a controller button glyph on every key whose layout defines a [member KeyboardKeyConfig.joypad_glyph](https://docs.godotengine.org/en/stable/classes/class_member keyboardkeyconfig.joypad_glyph.html), hiding the shortcut icon those keys normally carry. The PIN keypad uses this to advertise its controller mapping.
### `set_focus_highlight_visible()`


void **set_focus_highlight_visible**(show_highlight: [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html))


Hides the controller/keyboard focus highlight on all keys. Pointer hover and press feedback stay, but keyboard or controller input can no longer reveal which key holds focus. Used by the PIN keypad's privacy mode.
### `set_mode_shift()`


void **set_mode_shift**(mode: [int](https://docs.godotengine.org/en/stable/classes/class_int.html))


!!! note
    There is currently no description for this method. Please help us by contributing one!

