# PinLock

**Inherits:** [RefCounted](https://docs.godotengine.org/en/stable/classes/class_refcounted.html)

Helpers to store and verify the device PIN lock code.
## Description

The PIN is never stored in plain text: a random salt is generated and a salted SHA-256 hash of the code is stored in settings. This is a UI deterrent to keep casual users out, not a cryptographic security boundary.
## Methods

| Returns | Signature |
| ------- | --------- |
| void | [sync_sleep_guard](./#sync_sleep_guard)() |
| [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) | [is_enabled](./#is_enabled)() |
| [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) | [privacy_mode](./#privacy_mode)() |
| void | [set_privacy_mode](./#set_privacy_mode)(enabled: [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html)) |
| [String](https://docs.godotengine.org/en/stable/classes/class_string.html) | [privacy_key_for](./#privacy_key_for)(event: [InputEvent](https://docs.godotengine.org/en/stable/classes/class_inputevent.html)) |
| [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) | [has_pin](./#has_pin)() |
| [String](https://docs.godotengine.org/en/stable/classes/class_string.html) | [generate_salt](./#generate_salt)() |
| void | [set_pin](./#set_pin)(pin: [String](https://docs.godotengine.org/en/stable/classes/class_string.html), salt: [String](https://docs.godotengine.org/en/stable/classes/class_string.html)) |
| void | [clear_pin](./#clear_pin)() |
| void | [set_enabled](./#set_enabled)(enabled: [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html)) |
| [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) | [verify](./#verify)(pin: [String](https://docs.godotengine.org/en/stable/classes/class_string.html)) |
| void | [lock_now](./#lock_now)() |


------------------

## Method Descriptions

### `sync_sleep_guard()`


void **sync_sleep_guard**()


Arms or disarms the logind sleep guard to match the lock's enabled state. Call at startup and after every enable/disable of the lock.
### `is_enabled()`


[bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) **is_enabled**()


Returns whether the PIN lock is enabled.
### `privacy_mode()`


[bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) **privacy_mode**()


Returns whether controller PIN entry (privacy mode) is enabled.
### `set_privacy_mode()`


void **set_privacy_mode**(enabled: [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html))


Enables or disables controller PIN entry (privacy mode).
### `privacy_key_for()`


[String](https://docs.godotengine.org/en/stable/classes/class_string.html) **privacy_key_for**(event: [InputEvent](https://docs.godotengine.org/en/stable/classes/class_inputevent.html))


Returns the privacy-mode key a controller event stands for: a digit, "back" for backspace, or "" when the event is not a mapped button. Both press and release match so menus can consume the whole pair and keep the keypad's own gamepad shortcuts from firing as well.  InputPlumber delivers every press twice (the raw SDL event and an injected action carrying a dbus_path meta, like the PIN menus' own guards): the injected action always counts, the raw event only while InputPlumber is not running. Keyboard events and the engine's automatic action copies never match, so typing stays a separate path.
### `has_pin()`


[bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) **has_pin**()


Returns whether a PIN code has been configured.
### `generate_salt()`


[String](https://docs.godotengine.org/en/stable/classes/class_string.html) **generate_salt**()


Generates a new random salt to hash a PIN with.
### `set_pin()`


void **set_pin**(pin: [String](https://docs.godotengine.org/en/stable/classes/class_string.html), salt: [String](https://docs.godotengine.org/en/stable/classes/class_string.html))


Stores the given PIN code as a salted SHA-256 hash.
### `clear_pin()`


void **clear_pin**()


Clears the stored PIN code and disables the lock.
### `set_enabled()`


void **set_enabled**(enabled: [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html))


Enables or disables the lock without changing the stored code.
### `verify()`


[bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) **verify**(pin: [String](https://docs.godotengine.org/en/stable/classes/class_string.html))


Returns whether the given code matches the stored PIN hash.
### `lock_now()`


void **lock_now**()


Raises the lock screen immediately if the lock is enabled. Called when the system is about to suspend so the device is already locked before the display turns off, instead of only after it wakes up again. Does nothing when the lock is disabled or already displayed.
