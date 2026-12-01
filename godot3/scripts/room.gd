extends Node
## A Tahoe Arcade party room on the Tahoe server (server/src/arcade.mjs in tahoe-tv). The TV opens a room and gets a
## 6-letter code; phones open BASE/play?c=CODE from any network; the server relays messages both ways over SSE.
## If the server forgot the room (the TV was away too long) a new one is made and room_ready reports the new code.

signal room_ready(code, url)
signal joined(pid, name)
signal left(pid)
signal message(pid, data)
signal status(online)

var base = "https://tahoe.kousozo.tech"
var code = ""
var key = ""
var online = false

var _http = HTTPClient.new()
var _phase = 0   # 0 idle, 1 creating, 2 connecting, 3 requesting, 4 streaming, 5 waiting to retry
var _buf = ""
var _retry_at = 0.0
var _backoff = 1.0
var _active = false
var _creating: HTTPRequest

func _ready() -> void:
	# a debug build can point at a test relay: adb shell run-as tech.kousozo.tahoe.arcade sh -c 'echo http://HOST:PORT > files/server.txt'
	var f = File.new()
	if OS.is_debug_build() and f.file_exists("user://server.txt") and f.open("user://server.txt", File.READ) == OK:
		var s = f.get_as_text().strip_edges()
		f.close()
		if s.begins_with("http"):
			base = s

func play_url() -> String:
	return "%s/play?c=%s" % [base, code]

func open() -> void:
	if _active:
		if code != "":
			emit_signal("room_ready", code, play_url())
		return
	_active = true
	_create()

func close() -> void:
	_active = false
	_out.clear()
	_http.close()
	_phase = 0
	code = ""; key = ""
	_set_online(false)

## Messages to phones go through a small queue served by two threaded HTTPRequests: the TLS handshake of each POST
## runs off the main thread (on an ARMv7 TV it took 300+ ms and froze the game when done inline).
var _out = []
var _senders = []
const QUEUE_MAX = 80

func send(to: String, data: Dictionary) -> void:
	if code == "" or not _active:
		return
	# a newer layout for the same phone replaces one still waiting (only the latest screen matters)
	if data.has("v"):
		for i in range(_out.size() - 1, -1, -1):
			if _out[i][0] == to and _out[i][1].has("v"):
				_out.remove(i)
				break
	_out.append([to, data])
	while _out.size() > QUEUE_MAX: _out.pop_front()
	_pump()

func _pump() -> void:
	if _senders.empty():
		for i in 2:
			var r = HTTPRequest.new()
			r.use_threads = true
			r.timeout = 8
			add_child(r)
			r.connect("request_completed", self, "_sent", [r])
			_senders.append({"r": r, "busy": false})
	for s in _senders:
		if _out.empty(): return
		if s.busy: continue
		var m = _out.pop_front()
		s.busy = true
		if s.r.request("%s/api/arcade/host/send?code=%s&key=%s" % [base, code, key], ["Content-Type: application/json"], true, HTTPClient.METHOD_POST, to_json({"to": m[0], "data": m[1]})) != OK:
			s.busy = false

func _sent(_a, _b, _c, _d, r) -> void:
	for s in _senders:
		if s.r == r: s.busy = false
	if code != "" and _active: _pump()

func _create() -> void:
	_phase = 1
	_creating = HTTPRequest.new()
	_creating.timeout = 10
	add_child(_creating)
	_creating.connect("request_completed", self, "_on_created")
	if _creating.request(base + "/api/arcade/rooms", ["Content-Type: application/json"], true, HTTPClient.METHOD_POST, "{}") != OK:
		_fail()

func _on_created(result: int, code_http: int, _h, body: PoolByteArray) -> void:
	_creating.queue_free()
	if not _active:
		return
	var o = null
	if result == HTTPRequest.RESULT_SUCCESS and code_http == 201:
		o = parse_json(body.get_string_from_utf8())
	if typeof(o) != TYPE_DICTIONARY:
		_fail()
		return
	code = o["code"]; key = o["key"]
	emit_signal("room_ready", code, play_url())
	_connect()

func _connect() -> void:
	var u = base.split("://")
	var tls = u[0] == "https"
	var hp = u[1].split(":")
	var port = int(hp[1]) if hp.size() > 1 else (443 if tls else 80)
	_http.close()
	_http.read_chunk_size = 4096
	if _http.connect_to_host(hp[0], port, tls, true) != OK:
		_fail()
		return
	_phase = 2

func _fail() -> void:
	_set_online(false)
	_http.close()
	_phase = 5
	_retry_at = OS.get_ticks_msec() / 1000.0 + _backoff
	_backoff = min(15.0, _backoff * 2)

func _set_online(v: bool) -> void:
	if v != online:
		online = v
		emit_signal("status", v)

var perf_max_us = 0
var perf_msgs = 0

func _process(_dt: float) -> void:
	if not _active:
		return
	var a = OS.get_ticks_usec()
	_net()
	perf_max_us = max(perf_max_us, OS.get_ticks_usec() - a)

func _net() -> void:
	match _phase:
		2:
			_http.poll()
			var st = _http.get_status()
			if st == HTTPClient.STATUS_CONNECTED:
				_http.request(HTTPClient.METHOD_GET, "/api/arcade/host?code=%s&key=%s" % [code, key], ["Accept: text/event-stream"])
				_phase = 3
			elif st != HTTPClient.STATUS_CONNECTING and st != HTTPClient.STATUS_RESOLVING:
				_fail()
		3:
			_http.poll()
			var st = _http.get_status()
			if st == HTTPClient.STATUS_BODY:
				if _http.get_response_code() == 404:
					code = ""
					_http.close()
					_create()
					return
				if _http.get_response_code() != 200:
					_fail()
					return
				_phase = 4; _buf = ""; _backoff = 1.0
				_set_online(true)
			elif st != HTTPClient.STATUS_REQUESTING:
				_fail()
		4:
			_http.poll()
			if _http.get_status() != HTTPClient.STATUS_BODY:
				_fail()
				return
			var chunk = _http.read_response_body_chunk()
			if chunk.size() > 0:
				_buf += chunk.get_string_from_utf8()
				_drain()
		5:
			if OS.get_ticks_msec() / 1000.0 >= _retry_at:
				if code == "": _create()
				else: _connect()

func _drain() -> void:
	while true:
		var i = _buf.find("\n\n")
		if i < 0:
			return
		var block = _buf.substr(0, i)
		_buf = _buf.substr(i + 2)
		var ev = ""; var data = ""
		for line in block.split("\n"):
			if line.begins_with("event:"): ev = line.substr(6).strip_edges()
			elif line.begins_with("data:"): data += line.substr(5).strip_edges()
		if ev == "" or data == "":
			continue
		var o = parse_json(data)
		if typeof(o) != TYPE_DICTIONARY:
			continue
		match ev:
			"hello":
				for p in o.get("players", []):
					if p.get("online", false): emit_signal("joined", p["pid"], p.get("name", ""))
			"join":
				emit_signal("joined", o["pid"], o.get("name", ""))
			"leave":
				emit_signal("left", o["pid"])
			"msg":
				perf_msgs += 1
				if typeof(o.get("data")) == TYPE_DICTIONARY: emit_signal("message", o["pid"], o["data"])
