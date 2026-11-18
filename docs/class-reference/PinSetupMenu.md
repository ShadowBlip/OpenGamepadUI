# PinSetupMenu

**Inherits:** [Control](https://docs.godotengine.org/en/stable/classes/class_control.html)

Full-screen dialog for changing or removing the device PIN.
## Description

Opened from the settings menu and displayed over the whole screen. When a PIN already exists the user must enter it correctly before any change can be made. For MODE_CHANGE the new code is then entered twice to confirm; for MODE_REMOVE the lock is cleared as soon as the current code matches. The dialog can be dismissed at any time with the cancel button, the gamepad B button, or the Escape key, which leaves the previous configuration untouched. In privacy mode B types backspace instead, so holding it for B_HOLD_CANCEL_MS cancels the dialog.
## Properties

| Type | Name | Default |
| ---- | ---- | ------- |
| [int](https://docs.godotengine.org/en/stable/classes/class_int.html) | [mode](./#mode) | 0 |
| [KeyboardInstance](../KeyboardInstance) | [keyboard_instance](./#keyboard_instance) | <unknown> |
| [InputPlumberInstance](../InputPlumberInstance) | [input_plumber](./#input_plumber) | <unknown> |
| [CustomLogger](../CustomLogger) | [logger](./#logger) | <unknown> |
| [OnScreenKeyboard](../OnScreenKeyboard) | [osk](./#osk) | <unknown> |
| [LineEdit](https://docs.godotengine.org/en/stable/classes/class_lineedit.html) | [pin_field](./#pin_field) | <unknown> |
| [Label](https://docs.godotengine.org/en/stable/classes/class_label.html) | [msg_label](./#msg_label) | <unknown> |
| [Label](https://docs.godotengine.org/en/stable/classes/class_label.html) | [title_label](./#title_label) | <unknown> |
| [CardButton](../CardButton) | [cancel_button](./#cancel_button) | <unknown> |
| [InputManager](../InputManager) | [input_manager](./#input_manager) | <unknown> |



------------------

## Property Descriptions

### `mode`


[int](https://docs.godotengine.org/en/stable/classes/class_int.html) mode = <span style="color: red;">0</span>


Which operation this dialog performs. Must be set before adding the dialog to the tree (in _ready it is read to build the first stage).
### `keyboard_instance`


[KeyboardInstance](../KeyboardInstance) keyboard_instance


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `input_plumber`


[InputPlumberInstance](../InputPlumberInstance) input_plumber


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

### `msg_label`


[Label](https://docs.godotengine.org/en/stable/classes/class_label.html) msg_label


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `title_label`


[Label](https://docs.godotengine.org/en/stable/classes/class_label.html) title_label


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `cancel_button`


[CardButton](../CardButton) cancel_button


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `input_manager`


[InputManager](../InputManager) input_manager


!!! note
    There is currently no description for this property. Please help us by contributing one!


