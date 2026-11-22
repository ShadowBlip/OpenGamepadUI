# ChargeLimitClient

**Inherits:** [RefCounted](https://docs.godotengine.org/en/stable/classes/class_refcounted.html)

Reads the standard Linux battery charge limit interfaces and applies changes through an external helper command.
## Description

Support is detected purely by the presence of the kernel's standard power-supply attributes, so every device whose kernel driver implements them works with no device specific code: - [code](https://docs.godotengine.org/en/stable/classes/class_code.html)charge_control_end_threshold[/code](https://docs.godotengine.org/en/stable/classes/class_/code.html): charge to a percentage. Exposed as [method Mode.THRESHOLD](https://docs.godotengine.org/en/stable/classes/class_method mode.threshold.html). - [code](https://docs.godotengine.org/en/stable/classes/class_code.html)charge_types[/code](https://docs.godotengine.org/en/stable/classes/class_/code.html) offering [code](https://docs.godotengine.org/en/stable/classes/class_code.html)Long_Life[/code](https://docs.godotengine.org/en/stable/classes/class_/code.html): firmware battery care mode, which stops near 80%. Exposed as [method Mode.PROTECTION](https://docs.godotengine.org/en/stable/classes/class_method mode.protection.html). When the files are missing the feature is simply not available.  Writing is delegated to [constant HELPER_COMMAND](https://docs.godotengine.org/en/stable/classes/class_constant helper_command.html), which is looked up in PATH and receives the percentage as its only argument, so any implementation can be swapped in without changing the launcher. The command must exit 0 on success; on failure its exit status and stderr are shown to the user.
## Properties

| Type | Name | Default |
| ---- | ---- | ------- |
| [String](https://docs.godotengine.org/en/stable/classes/class_string.html) | [sysfs_root](./#sysfs_root) | "/sys/class/power_supply" |
| [int](https://docs.godotengine.org/en/stable/classes/class_int.html) | [mode](./#mode) | 0 |
| [CustomLogger](../CustomLogger) | [logger](./#logger) | <unknown> |

## Methods

| Returns | Signature |
| ------- | --------- |
| [int](https://docs.godotengine.org/en/stable/classes/class_int.html) | [detect](./#detect)() |
| [int](https://docs.godotengine.org/en/stable/classes/class_int.html) | [get_protection](./#get_protection)() |
| [int](https://docs.godotengine.org/en/stable/classes/class_int.html) | [get_end_threshold](./#get_end_threshold)() |
| [Dictionary](https://docs.godotengine.org/en/stable/classes/class_dictionary.html) | [apply](./#apply)(percent: [int](https://docs.godotengine.org/en/stable/classes/class_int.html)) |


------------------

## Property Descriptions

### `sysfs_root`


[String](https://docs.godotengine.org/en/stable/classes/class_string.html) sysfs_root = <span style="color: red;">"/sys/class/power_supply"</span>


Root of the power supply class; swap in a fake tree for tests
### `mode`


[int](https://docs.godotengine.org/en/stable/classes/class_int.html) mode = <span style="color: red;">0</span>


The interface detected on this machine, one of [enum Mode](https://docs.godotengine.org/en/stable/classes/class_enum mode.html)
### `logger`


[CustomLogger](../CustomLogger) logger


!!! note
    There is currently no description for this property. Please help us by contributing one!




------------------

## Method Descriptions

### `detect()`


[int](https://docs.godotengine.org/en/stable/classes/class_int.html) **detect**()


Scans the power supply class and updates [member mode](https://docs.godotengine.org/en/stable/classes/class_member mode.html). Returns the detected mode.
### `get_protection()`


[int](https://docs.godotengine.org/en/stable/classes/class_int.html) **get_protection**()


Reads which charge mode the firmware reports as active in protection mode. Returns 1 for battery care, 0 for full charging and -1 when the battery will not say (embedded controller still busy).
### `get_end_threshold()`


[int](https://docs.godotengine.org/en/stable/classes/class_int.html) **get_end_threshold**()


Reads the configured end threshold, or -1 when unknown.
### `apply()`


[Dictionary](https://docs.godotengine.org/en/stable/classes/class_dictionary.html) **apply**(percent: [int](https://docs.godotengine.org/en/stable/classes/class_int.html))


Runs the helper command to charge up to [param percent](https://docs.godotengine.org/en/stable/classes/class_param percent.html). Returns a dictionary with [code](https://docs.godotengine.org/en/stable/classes/class_code.html)status[/code](https://docs.godotengine.org/en/stable/classes/class_/code.html): 0 when the command applied the limit, a positive exit status when it refused, or a negative value when it could not be run at all; and [code](https://docs.godotengine.org/en/stable/classes/class_code.html)stderr[/code](https://docs.godotengine.org/en/stable/classes/class_/code.html): everything the command wrote to stderr.
