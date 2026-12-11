extends Node
## Live link between the game (Pilot) and the Scientist's phone, with no internet and no plugins.
## The game runs a tiny HTTP server on the local network:
##   GET /        → the scientific terminal (terminal/index.html)
##   GET /state   → JSON with the mission state and the latest events (the terminal polls it ~3 times a second)
## The phone opens the address from the QR code; the terminal then flashes, buzzes and switches tabs
## when something happens in the game (impact, mistake, new scene, win).

const PORTS := [8080, 8081, 8082, 8090, 8765]
const MAX_EVENTS := 24
const TERMINAL := "terminal/index.html"

var server := TCPServer.new()
var port := 0
var addresses: Array = []   # LAN IPv4 addresses, best guess first
var addr_index := 0
var events: Array = []      # [{id, type, text}]
var next_id := 1
var state_provider: Callable  # returns a Dictionary with the current mission state
var _clients: Array = []      # [{peer, buf, t}]
var _closing: Array = []      # [{peer, t}]
var _last_poll_ms := -100000
var _ever_connected := false
signal phone_connected


func _ready() -> void:
	if OS.has_feature("web"):
		return  # a browser cannot host a server; the web build links to the hosted terminal instead
	for p in PORTS:
		if server.listen(p, "*") == OK:
			port = p
			break
	addresses = _lan_addresses()


func is_running() -> bool:
	return port != 0


func url() -> String:
	if port == 0 or addresses.is_empty():
		return ""
	return "http://%s:%d/" % [addresses[addr_index % addresses.size()], port]


func next_address() -> void:
	addresses = _lan_addresses()
	if not addresses.is_empty():
		addr_index = (addr_index + 1) % addresses.size()


## True while a phone has polled in the last few seconds.
func phone_online() -> bool:
	return Time.get_ticks_msec() - _last_poll_ms < 2500


func event(type: String, text: String = "") -> void:
	events.append({"id": next_id, "type": type, "text": text})
	next_id += 1
	while events.size() > MAX_EVENTS:
		events.pop_front()


func _process(_delta: float) -> void:
	if port == 0:
		return
	while server.is_connection_available():
		var peer := server.take_connection()
		if peer:
			peer.set_no_delay(true)
			_clients.append({"peer": peer, "buf": PackedByteArray(), "t": Time.get_ticks_msec()})
	var now := Time.get_ticks_msec()
	for c in _clients.duplicate():
		var peer: StreamPeerTCP = c["peer"]
		peer.poll()
		var st := peer.get_status()
		if st != StreamPeerTCP.STATUS_CONNECTED:
			_clients.erase(c)
			continue
		var n := peer.get_available_bytes()
		if n > 0:
			var got: Array = peer.get_partial_data(n)
			if got[0] == OK:
				var buf: PackedByteArray = c["buf"]
				buf.append_array(got[1])
				c["buf"] = buf
		var text: String = (c["buf"] as PackedByteArray).get_string_from_utf8()
		if text.find("\r\n\r\n") >= 0:
			_respond(peer, text)
			_clients.erase(c)
			_closing.append({"peer": peer, "t": now})
		elif now - int(c["t"]) > 4000 or (c["buf"] as PackedByteArray).size() > 16384:
			peer.disconnect_from_host()
			_clients.erase(c)
	for c in _closing.duplicate():
		var peer: StreamPeerTCP = c["peer"]
		peer.poll()
		if now - int(c["t"]) > 400 or peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			peer.disconnect_from_host()
			_closing.erase(c)


func _respond(peer: StreamPeerTCP, request: String) -> void:
	var first := request.get_slice("\r\n", 0)
	var parts := first.split(" ")
	var path := parts[1] if parts.size() > 1 else "/"
	path = path.get_slice("?", 0)
	if parts[0] != "GET":
		_send(peer, 405, "text/plain; charset=utf-8", "only GET".to_utf8_buffer())
		return
	match path:
		"/", "/index.html":
			var html := _terminal_html()
			if html.is_empty():
				_send(peer, 404, "text/plain; charset=utf-8", "terminal/index.html not found next to the game".to_utf8_buffer())
			else:
				_send(peer, 200, "text/html; charset=utf-8", html)
		"/state":
			_last_poll_ms = Time.get_ticks_msec()
			if not _ever_connected:
				_ever_connected = true
				phone_connected.emit()
			var st: Dictionary = state_provider.call() if state_provider.is_valid() else {}
			st["events"] = events
			st["last_id"] = next_id - 1
			_send(peer, 200, "application/json; charset=utf-8", JSON.stringify(st).to_utf8_buffer())
		"/fonts/Exo2.ttf", "/fonts/JetBrainsMono.ttf":
			var font := _terminal_file(path.trim_prefix("/"))
			if font.is_empty():
				_send(peer, 404, "text/plain; charset=utf-8", "not found".to_utf8_buffer())
			else:
				_send(peer, 200, "font/ttf", font, true)
		"/favicon.ico":
			_send(peer, 204, "image/x-icon", PackedByteArray())
		_:
			_send(peer, 404, "text/plain; charset=utf-8", "not found".to_utf8_buffer())


func _send(peer: StreamPeerTCP, code: int, ctype: String, body: PackedByteArray, cache := false) -> void:
	var reason: String = {200: "OK", 204: "No Content", 404: "Not Found", 405: "Method Not Allowed"}.get(code, "OK")
	var head := "HTTP/1.1 %d %s\r\nContent-Type: %s\r\nContent-Length: %d\r\nCache-Control: %s\r\nConnection: close\r\n\r\n" % [code, reason, ctype, body.size(), "max-age=86400" if cache else "no-store"]
	peer.put_data(head.to_utf8_buffer())
	if body.size() > 0:
		peer.put_data(body)


var _html_cache := PackedByteArray()

func _terminal_html() -> PackedByteArray:
	if not _html_cache.is_empty() and not OS.has_feature("editor"):
		return _html_cache
	for p in [OS.get_executable_path().get_base_dir().path_join(TERMINAL), "res://" + TERMINAL]:
		if FileAccess.file_exists(p):
			_html_cache = FileAccess.get_file_as_bytes(p)
			return _html_cache
	return PackedByteArray()


## Another file of the terminal folder (fonts): next to the exe in a build, res:// in the editor.
func _terminal_file(rel: String) -> PackedByteArray:
	var dir := TERMINAL.get_base_dir()
	for p in [OS.get_executable_path().get_base_dir().path_join(dir).path_join(rel), "res://" + dir.path_join(rel)]:
		if FileAccess.file_exists(p):
			return FileAccess.get_file_as_bytes(p)
	return PackedByteArray()


## LAN IPv4 addresses: home/school Wi-Fi and phone hotspots first, virtual adapters last.
static func _lan_addresses() -> Array:
	var scored: Array = []
	for a in IP.get_local_addresses():
		if a.find(":") >= 0 or a.begins_with("127.") or a.begins_with("169.254."):
			continue
		var s := 50
		if a.begins_with("192.168.137."):
			s = 5   # Windows mobile hotspot
		elif a.begins_with("172.20.10."):
			s = 6   # iPhone hotspot
		elif a.begins_with("192.168.56.") or a.begins_with("192.168.99."):
			s = 90  # VirtualBox host-only
		elif a.begins_with("192.168."):
			s = 10
		elif a.begins_with("10."):
			s = 20
		elif a.begins_with("172."):
			s = 70  # often WSL / Docker / Hyper-V
		scored.append([s, a])
	scored.sort_custom(func(x: Array, y: Array) -> bool: return x[0] < y[0])
	var out: Array = []
	for e in scored:
		out.append(e[1])
	return out
