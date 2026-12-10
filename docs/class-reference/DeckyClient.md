# DeckyClient

**Inherits:** [Node](https://docs.godotengine.org/en/stable/classes/class_node.html)

Talks to the Decky Loader plugin service over its websocket API.
## Description

Decky Loader exposes its plugin backends through a local webserver (default 127.0.0.1:1337). Clients fetch a CSRF token, open the websocket, and call plugin methods with JSON messages, exactly like the decky in-browser frontend does. Calls are queued and resolved one at a time; the connection is retried while the service is unreachable.  The websocket frames are written by hand on a plain TCP socket because Decky only answers text frames and WebSocketPeer can only send binary ones, which its service silently drops.
## Methods

| Returns | Signature |
| ------- | --------- |
| [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) | [is_online](./#is_online)() |
| void | [retry_now](./#retry_now)() |
| [Variant](https://docs.godotengine.org/en/stable/classes/class_variant.html) | [call_method](./#call_method)(plugin: [String](https://docs.godotengine.org/en/stable/classes/class_string.html), method: [String](https://docs.godotengine.org/en/stable/classes/class_string.html), arguments: [Array](https://docs.godotengine.org/en/stable/classes/class_array.html) = []) |


------------------

## Method Descriptions

### `is_online()`


[bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) **is_online**()


Whether the Decky service is currently connected
### `retry_now()`


void **retry_now**()


Attempts to connect again immediately instead of waiting for the next automatic retry. When a connection attempt started this way fails, connection_state_changed is emitted with false so callers can report it
### `call_method()`


[Variant](https://docs.godotengine.org/en/stable/classes/class_variant.html) **call_method**(plugin: [String](https://docs.godotengine.org/en/stable/classes/class_string.html), method: [String](https://docs.godotengine.org/en/stable/classes/class_string.html), arguments: [Array](https://docs.godotengine.org/en/stable/classes/class_array.html) = [])


Calls a plugin method and awaits its result. Returns null when the service is offline or the call fails.
