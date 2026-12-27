# SteamMenuWatcher

**Inherits:** [Resource](https://docs.godotengine.org/en/stable/classes/class_resource.html)

Watches which Steam gaming-mode popup is open and emits state_changed when the open popup changes. Steam popups open and close by sizing their window, so gamescope window-change events drive every check; nothing here polls on a timer. Every steam-process window is a popup candidate: windows can be born at full menu size, so presence comes from geometry crossings, not from a parked 1x1 baseline. A candidate that is on screen while no popup page is visible is a persistent webhelper view and gets marked background, which stops it from blocking. Call process(delta) each frame from a manager node.
## Properties

| Type | Name | Default |
| ---- | ---- | ------- |
| [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) | [popup_on_screen](./#popup_on_screen) | false |
| [String](https://docs.godotengine.org/en/stable/classes/class_string.html) | [current_state](./#current_state) | "none" |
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

### `logger`


[CustomLogger](../CustomLogger) logger


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `classify_pending`


[bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) classify_pending = <span style="color: red;">false</span>


True while a crossing that is on screen awaits its DevTools classification. Armed when presence fires and retired when a classification resolves, so an unclassified crossing blocks only until DevTools answers. A wedged view flapping from hidden to large without ever showing a popup page gets dismissed into background and stops blocking the quick bar.



------------------

## Method Descriptions

### `blocks_open()`


[bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) **blocks_open**()


True while opening anything would risk two popups at once: a classified popup is up, or an uncategorized crossing is still awaiting its answer.
### `process()`


void **process**(_delta: [float](https://docs.godotengine.org/en/stable/classes/class_float.html))


!!! note
    There is currently no description for this method. Please help us by contributing one!

### `poll_now()`


void **poll_now**()


Classifies which popup is visible through the client's local DevTools port.
