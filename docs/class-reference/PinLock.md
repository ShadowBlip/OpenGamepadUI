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
| [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) | [show_pin](./#show_pin)() |
| void | [set_show_pin](./#set_show_pin)(enabled: [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html)) |
| [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) | [desktop_lock_enabled](./#desktop_lock_enabled)() |
| void | [set_desktop_lock_enabled](./#set_desktop_lock_enabled)(enabled: [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html)) |
| [String](https://docs.godotengine.org/en/stable/classes/class_string.html) | [pin_key_for](./#pin_key_for)(event: [InputEvent](https://docs.godotengine.org/en/stable/classes/class_inputevent.html)) |
| [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) | [has_pin](./#has_pin)() |
| [String](https://docs.godotengine.org/en/stable/classes/class_string.html) | [generate_salt](./#generate_salt)() |
| void | [set_pin](./#set_pin)(pin: [String](https://docs.godotengine.org/en/stable/classes/class_string.html), salt: [String](https://docs.godotengine.org/en/stable/classes/class_string.html)) |
| void | [clear_pin](./#clear_pin)() |
| void | [set_enabled](./#set_enabled)(enabled: [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html)) |
| [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) | [verify](./#verify)(pin: [String](https://docs.godotengine.org/en/stable/classes/class_string.html)) |
| [int](https://docs.godotengine.org/en/stable/classes/class_int.html) | [register_failure](./#register_failure)() |
| [int](https://docs.godotengine.org/en/stable/classes/class_int.html) | [lockout_seconds_left](./#lockout_seconds_left)() |
| [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) | [is_locked_out](./#is_locked_out)() |
| void | [reset_failures](./#reset_failures)() |
| [String](https://docs.godotengine.org/en/stable/classes/class_string.html) | [format_lockout](./#format_lockout)(seconds: [int](https://docs.godotengine.org/en/stable/classes/class_int.html)) |
| void | [lock_now](./#lock_now)() |


------------------

## Method Descriptions

### `sync_sleep_guard()`


void **sync_sleep_guard**()


Arms or disarms the logind sleep guard to match the lock's enabled state. Call at startup and after every enable/disable of the lock.
### `is_enabled()`


[bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) **is_enabled**()


Returns whether the PIN lock is enabled.
### `show_pin()`


[bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) **show_pin**()


Returns whether the lock screen shows typed PIN digits instead of masking them. Hidden by default so onlookers cannot read the code off the screen.
### `set_show_pin()`


void **set_show_pin**(enabled: [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html))


Enables or disables showing typed PIN digits on the lock screen.
### `desktop_lock_enabled()`


[bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) **desktop_lock_enabled**()


Returns whether switching to the desktop session must be confirmed with the PIN first. Only takes effect while the lock itself is enabled.
### `set_desktop_lock_enabled()`


void **set_desktop_lock_enabled**(enabled: [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html))


Enables or disables the PIN confirmation for switching to the desktop.
### `pin_key_for()`


[String](https://docs.godotengine.org/en/stable/classes/class_string.html) **pin_key_for**(event: [InputEvent](https://docs.godotengine.org/en/stable/classes/class_inputevent.html))


Returns the PIN-screen key a controller event stands for: a digit, "back" for backspace, or "" when the event is not a mapped button. Both press and release match so menus can consume the whole pair and keep the keypad's own gamepad shortcuts from firing as well.  InputPlumber delivers every press twice (the raw SDL event and an injected action carrying a dbus_path meta, like the PIN menus' own guards): the injected action always counts, the raw event only while InputPlumber is not running. Keyboard events and the engine's automatic action copies never match, so typing stays a separate path.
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
### `register_failure()`


[int](https://docs.godotengine.org/en/stable/classes/class_int.html) **register_failure**()


Records a wrong PIN entry. Once past FREE_ATTEMPTS this starts a lockout, escalating to the next LOCKOUT_MINUTES entry with every further wrong PIN. Returns the lockout length in seconds, 0 while still inside the free attempts.
### `lockout_seconds_left()`


[int](https://docs.godotengine.org/en/stable/classes/class_int.html) **lockout_seconds_left**()


Seconds remaining before another PIN attempt is allowed, 0 when there is no lockout. The end time is stored as a UTC epoch, so the penalty survives restarts; moving the system clock is the one way around it.
### `is_locked_out()`


[bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) **is_locked_out**()


Returns whether PIN entry is currently locked out.
### `reset_failures()`


void **reset_failures**()


Clears the wrong-attempt count and any lockout. Call after a correct PIN.
### `format_lockout()`


[String](https://docs.godotengine.org/en/stable/classes/class_string.html) **format_lockout**(seconds: [int](https://docs.godotengine.org/en/stable/classes/class_int.html))


Formats a lockout duration as h:mm:ss or m:ss for display.
### `lock_now()`


void **lock_now**()


Raises the lock screen immediately if the lock is enabled. Called when the system is about to suspend so the device is already locked before the display turns off, instead of only after it wakes up again. Does nothing when the lock is disabled or already displayed.
