# SteamMenuWatcher

**Inherits:** [Resource](https://docs.godotengine.org/en/stable/classes/class_resource.html)

Watches Steam popups and emits state_changed, marking a flapping popup as hung.
## Properties

| Type | Name | Default |
| ---- | ---- | ------- |
| [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) | [popup_on_screen](./#popup_on_screen) | false |
| [String](https://docs.godotengine.org/en/stable/classes/class_string.html) | [current_state](./#current_state) | "none" |
| [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) | [hung](./#hung) | false |
| [CustomLogger](../CustomLogger) | [logger](./#logger) | <unknown> |
| [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) | [classify_pending](./#classify_pending) | false |

## Methods

| Returns | Signature |
| ------- | --------- |
| [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) | [blocks_open](./#blocks_open)() |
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

### `hung`


[bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) hung = <span style="color: red;">false</span>


True while a hung Steam flaps its popup, so its popup no longer blocks the pad. shortcut: flap counting is a heuristic, upgrade if a hung Steam never flaps.
### `logger`


[CustomLogger](../CustomLogger) logger


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `classify_pending`


[bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) classify_pending = <span style="color: red;">false</span>


Set when a candidate crosses on screen, retired when DevTools classifies it.



------------------

## Method Descriptions

### `blocks_open()`


[bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) **blocks_open**()


True while a closable Steam popup is on screen and opening ours would overlap.
### `process()`


void **process**(_delta: [float](https://docs.godotengine.org/en/stable/classes/class_float.html))


!!! note
    There is currently no description for this method. Please help us by contributing one!

### `poll_now()`


void **poll_now**()


Classifies which popup is visible through the client's local DevTools port.
