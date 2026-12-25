# SteamMenuWatcher

**Inherits:** [Resource](https://docs.godotengine.org/en/stable/classes/class_resource.html)

Watches which Steam gaming-mode popup is open and emits state_changed when the open popup changes. Steam popups open and close by resizing their window, so gamescope window-change events drive every check; nothing here polls on a timer. Emits cleared when a watched window returns to the geometry it had while the desktop was clean, which means any popup has fully left the screen. Call process(delta) each frame from a manager node.
## Properties

| Type | Name | Default |
| ---- | ---- | ------- |
| [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) | [popup_on_screen](./#popup_on_screen) | false |
| [String](https://docs.godotengine.org/en/stable/classes/class_string.html) | [current_state](./#current_state) | "none" |
| [CustomLogger](../CustomLogger) | [logger](./#logger) | <unknown> |

## Methods

| Returns | Signature |
| ------- | --------- |
| void | [process](./#process)(_delta: [float](https://docs.godotengine.org/en/stable/classes/class_float.html)) |
| void | [poll_now](./#poll_now)() |


------------------

## Property Descriptions

### `popup_on_screen`


[bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) popup_on_screen = <span style="color: red;">false</span>


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `current_state`


[String](https://docs.godotengine.org/en/stable/classes/class_string.html) current_state = <span style="color: red;">"none"</span>


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `logger`


[CustomLogger](../CustomLogger) logger


!!! note
    There is currently no description for this property. Please help us by contributing one!




------------------

## Method Descriptions

### `process()`


void **process**(_delta: [float](https://docs.godotengine.org/en/stable/classes/class_float.html))


!!! note
    There is currently no description for this method. Please help us by contributing one!

### `poll_now()`


void **poll_now**()


Classifies which popup is visible through the client's local DevTools port.
