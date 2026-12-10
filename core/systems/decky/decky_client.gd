class_name DeckyClient
extends Node

## Talks to the Decky Loader plugin service over its websocket API.
##
## Decky Loader exposes its plugin backends through a local webserver
## (default 127.0.0.1:1337). Clients fetch a CSRF token, open the websocket,
## and call plugin methods with JSON messages, exactly like the decky
## in-browser frontend does. Calls are queued and resolved one at a time;
## the connection is retried while the service is unreachable.
##
## The websocket frames are written by hand on a plain TCP socket because
## Decky only answers text frames and WebSocketPeer can only send binary
## ones, which its service silently drops.

## Emitted when the service becomes reachable (true) or lost (false)
signal connection_state_changed(online: bool)

const HOST := "127.0.0.1"
const PORT := 1337
const RETRY_SECONDS := 5.0
const HANDSHAKE_TIMEOUT := 5.0
const CALL_TIMEOUT := 10.0
# Websocket message types used by the Decky protocol
enum MessageType { ERROR = -1, CALL = 0, REPLY = 1, EVENT = 3 }

# Websocket frame opcodes
enum Opcode { CONTINUATION = 0, TEXT = 1, BINARY = 2, CLOSE = 8, PING = 9, PONG = 10 }

var _http_request: HTTPRequest
var _socket := StreamPeerTCP.new()
var _auth_token := ""
var _retry_timer: Timer
var _connecting := false
var _manual_retry := false
var _online := false
var _handshake_sent := false
var _handshake_seconds := 0.0
var _next_call_id := 1
var _call_queue: Array[Dictionary] = []
var _active_call: Dictionary = {}
var _active_seconds := 0.0
# Finished call results, keyed by call id
var _responses := {}
# Received bytes not yet parsed into whole frames, and split text frames
var _rx_buf := PackedByteArray()
var _rx_text := PackedByteArray()
# Outgoing bytes waiting for the socket to take them
var _tx_pending := PackedByteArray()


func _ready() -> void:
	_http_request = HTTPRequest.new()
	add_child(_http_request)
	_retry_timer = Timer.new()
	_retry_timer.wait_time = RETRY_SECONDS
	_retry_timer.one_shot = true
	add_child(_retry_timer)
	_retry_timer.timeout.connect(_connect)
	_connect()


func _process(delta: float) -> void:
	_socket.poll()
	match _socket.get_status():
		StreamPeerTCP.STATUS_CONNECTED:
			if not _handshake_sent:
				var key := _random_base64_key()
				var request := "GET /ws?auth=%s HTTP/1.1\r\nHost: %s:%d\r\n" % [_auth_token, HOST, PORT]
				request += "Upgrade: websocket\r\nConnection: Upgrade\r\n"
				request += "Sec-WebSocket-Key: %s\r\nSec-WebSocket-Version: 13\r\n\r\n" % key
				_tx_pending = request.to_utf8_buffer()
				_handshake_sent = true
			_flush_pending()
			_handshake_seconds += delta
			_read_socket()
			if not _online and _handshake_seconds > HANDSHAKE_TIMEOUT:
				push_error("Decky websocket handshake timed out")
				_close_socket()
				_connect_failed()
		StreamPeerTCP.STATUS_CONNECTING:
			pass
		_:
			if _online:
				_go_offline()
			elif _retry_timer.is_stopped() and not _connecting:
				_retry_timer.start()
	if not _active_call.is_empty():
		_active_seconds += delta
		if _active_seconds > CALL_TIMEOUT:
			push_error("Decky call timed out: %s" % _active_call)
			_responses[_active_call.id] = null
			_active_call = {}
			_pump()


## Whether the Decky service is currently connected
func is_online() -> bool:
	return _online


## Attempts to connect again immediately instead of waiting for the next
## automatic retry. When a connection attempt started this way fails,
## connection_state_changed is emitted with false so callers can report it
func retry_now() -> void:
	if _online:
		return
	_manual_retry = true
	_connect()


## Calls a plugin method and awaits its result. Returns null when the
## service is offline or the call fails.
func call_method(plugin: String, method: String, arguments: Array = []) -> Variant:
	if not _online:
		return null
	var id := _next_call_id
	_next_call_id += 1
	_call_queue.append({"id": id, "route": "loader/call_plugin_method",
		"args": Array([plugin, method]) + arguments})
	_pump()
	# Await the queued result one frame at a time
	var waited := 0
	while not _responses.has(id) and waited < 600:
		await get_tree().process_frame
		waited += 1
	var response: Variant = _responses.get(id, null)
	_responses.erase(id)
	if response is Dictionary and response.get("decky_error", false):
		push_error("Decky call %s.%s failed: %s" % [plugin, method, response.get("message", "")])
		return null
	return response


func _connect() -> void:
	if _connecting or _online:
		return
	_connecting = true
	_http_request.request("http://%s:%d/auth/token" % [HOST, PORT])
	var message := await _http_request.request_completed as Array
	_connecting = false
	var result := int(message[0])
	var response_code := int(message[1])
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		_connect_failed()
		return
	_auth_token = (message[3] as PackedByteArray).get_string_from_utf8().strip_edges()
	_handshake_sent = false
	_handshake_seconds = 0.0
	_rx_buf.clear()
	_rx_text.clear()
	_tx_pending.clear()
	if _socket.connect_to_host(HOST, PORT) != OK:
		push_error("Unable to connect to Decky service")
		_connect_failed()


# Reschedules the automatic retry; a manual retry also reports the failure
func _connect_failed() -> void:
	_retry_timer.start()
	if _manual_retry:
		_manual_retry = false
		connection_state_changed.emit(false)


func _close_socket() -> void:
	_socket.disconnect_from_host()
	if _online:
		_go_offline()
	elif _retry_timer.is_stopped() and not _connecting:
		_retry_timer.start()


func _go_offline() -> void:
	_online = false
	# Unblock anyone awaiting a result from a call that can no longer reply
	if not _active_call.is_empty():
		_responses[int(_active_call.id)] = null
		_active_call = {}
	for call in _call_queue:
		_responses[int(call.id)] = null
	_call_queue.clear()
	_retry_timer.start()
	connection_state_changed.emit(false)


# Appends everything the socket offers and parses the completed frames
func _read_socket() -> void:
	var available := _socket.get_available_bytes()
	if available < 0:
		_close_socket()
		return
	if available == 0:
		return
	var chunk: Array = _socket.get_partial_data(available)
	if int(chunk[0]) != OK:
		_close_socket()
		return
	_rx_buf.append_array(chunk[1])
	if not _online:
		# Consume the HTTP handshake response, frames may follow in the chunk
		var headers := _rx_buf.get_string_from_utf8()
		var end := headers.find("\r\n\r\n")
		if end < 0:
			return
		_rx_buf = _rx_buf.slice(end + 4)
		if not headers.begins_with("HTTP/1.1 101") and not headers.begins_with("HTTP/1.0 101"):
			push_error("Decky websocket handshake failed: %s" % headers.get_slice("\r\n", 0))
			_close_socket()
			return
		_online = true
		_manual_retry = false
		connection_state_changed.emit(true)
	_parse_frames()


# Splits whole websocket frames off the head of the receive buffer
func _parse_frames() -> void:
	while _rx_buf.size() >= 2:
		var fin := (_rx_buf[0] & 0x80) != 0
		var opcode := _rx_buf[0] & 0x0F
		var masked := (_rx_buf[1] & 0x80) != 0
		var length := _rx_buf[1] & 0x7F
		var offset := 2
		if length == 126:
			if _rx_buf.size() < 4:
				return
			length = (_rx_buf[2] << 8) | _rx_buf[3]
			offset = 4
		elif length == 127:
			if _rx_buf.size() < 10:
				return
			length = 0
			for i in range(2, 10):
				length = (length << 8) | _rx_buf[i]
			offset = 10
		if masked:
			# Servers must not mask, do not try to guess the frame length
			push_error("Masked frame from Decky service, closing connection")
			_close_socket()
			return
		if _rx_buf.size() < offset + length:
			return
		var payload := _rx_buf.slice(offset, offset + length)
		_rx_buf = _rx_buf.slice(offset + length)
		_handle_frame(fin, opcode, payload)


func _handle_frame(fin: bool, opcode: int, payload: PackedByteArray) -> void:
	match opcode:
		Opcode.TEXT, Opcode.BINARY, Opcode.CONTINUATION:
			_rx_text.append_array(payload)
			if fin:
				var text := _rx_text.get_string_from_utf8()
				_rx_text.clear()
				_handle_packet(text)
		Opcode.PING:
			_send_frame(payload, Opcode.PONG)
		Opcode.CLOSE:
			_close_socket()


# Wraps payload in a masked client frame, as required by RFC 6455
func _send_frame(payload: PackedByteArray, opcode: int = Opcode.TEXT) -> void:
	var key := PackedByteArray()
	key.resize(4)
	for i in 4:
		key[i] = randi() & 0xFF
	var frame := PackedByteArray()
	frame.append(0x80 | opcode)
	var length := payload.size()
	if length < 126:
		frame.append(0x80 | length)
	elif length < 65536:
		frame.append(0x80 | 126)
		frame.append(length >> 8)
		frame.append(length & 0xFF)
	else:
		frame.append(0x80 | 127)
		for shift in range(56, -8, -8):
			frame.append((length >> shift) & 0xFF)
	frame.append_array(key)
	for i in length:
		frame.append(payload[i] ^ key[i % 4])
	_tx_pending.append_array(frame)
	_flush_pending()


# Writes queued bytes out as far as the socket accepts, retrying each frame
func _flush_pending() -> void:
	while not _tx_pending.is_empty():
		var result: Array = _socket.put_partial_data(_tx_pending)
		var written: int = int(result[1])
		if int(result[0]) != OK or written <= 0:
			return
		_tx_pending = _tx_pending.slice(written)


func _random_base64_key() -> String:
	var bytes := PackedByteArray()
	bytes.resize(16)
	for i in 16:
		bytes[i] = randi() & 0xFF
	return Marshalls.raw_to_base64(bytes)


# Sends the next queued call when nothing is in flight
func _pump() -> void:
	if not _online or not _active_call.is_empty() or _call_queue.is_empty():
		return
	var call: Dictionary = _call_queue.pop_front()
	var payload := {
		"type": MessageType.CALL,
		"id": call.id,
		"route": call.route,
		"args": call.args,
	}
	_send_frame(JSON.stringify(payload).to_utf8_buffer())
	_active_call = call
	_active_seconds = 0.0


func _handle_packet(raw: String) -> void:
	var message: Variant = JSON.parse_string(raw)
	if not (message is Dictionary):
		return
	match int(message.get("type", -99)):
		MessageType.REPLY, MessageType.ERROR:
			var id: int = int(message.get("id"))
			if _active_call.is_empty() or int(_active_call.id) != id:
				return
			_active_call = {}
			if int(message.get("type")) == MessageType.ERROR:
				var error: Variant = message.get("error")
				var text := ""
				if error is Dictionary:
					text = "%s: %s" % [error.get("name", ""), error.get("message", "")]
				_responses[id] = {"decky_error": true, "message": text}
			else:
				_responses[id] = message.get("result")
			_pump()
		_:
			# Events and other message kinds are not needed by OGUI yet
			pass
