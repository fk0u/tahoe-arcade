extends Screen
## Party Room lobby: the room code and its QR, players popping in as Tahoe Buddies on a stage, and the party games
## they vote for. The leading phone (or the TV remote) picks and starts.

const GAMES := [
	{"id": "quiz", "name": "Kuis Nusantara", "desc": "Tebak cepat soal Indonesia", "color": Color("f59e0b")},
	{"id": "reflex", "name": "Reaksi Kilat", "desc": "Tekan saat lampu hijau", "color": Color("22c55e")},
	{"id": "sumo", "name": "Sumo Dorong", "desc": "Dorong lawan keluar ring", "color": Color("f43f5e")},
	{"id": "race", "name": "Balap Ketuk", "desc": "Ketuk secepatnya ke finis", "color": Color("a855f7")},
]

var pick = 0
var qr: Array = []
var hop = {}        # pid -> time joined (for the pop-in)
var notice = ""
var notice_t = 0.0

func enter(args: Dictionary) -> void:
	pick = max(0, _index(args.get("pick", "quiz")))
	Room.room_ready.connect(_on_room)
	Room.status.connect(func(_o): pass)
	Party.changed.connect(_on_change)
	Party.forget_offline()
	for p in Party.players.values(): p.score = 0
	Room.open()
	if Room.code != "": _on_room(Room.code, Room.play_url())
	_layouts()

func _exit_tree() -> void:
	if Room.room_ready.is_connected(_on_room): Room.room_ready.disconnect(_on_room)
	if Party.changed.is_connected(_on_change): Party.changed.disconnect(_on_change)

func _on_room(_code: String, url: String) -> void:
	qr = QR.encode(url)

func _on_change() -> void:
	for p in Party.online():
		if not hop.has(p.pid):
			hop[p.pid] = t
			Sfx.play("coin")
			main.feedback(main.Tier.SMALL, _slot(Party.online().find(p)), p.color)
			_say(p.name + " bergabung!")
	_layouts()

func _index(id: String) -> int:
	for i in GAMES.size():
		if GAMES[i].id == id: return i
	return -1

func key(a: String, pressed: bool) -> bool:
	if not pressed: return a != "back"
	match a:
		"left", "up": pick = (pick + GAMES.size() - 1) % GAMES.size(); Sfx.play("blip"); _layouts()
		"right", "down": pick = (pick + 1) % GAMES.size(); Sfx.play("blip"); _layouts()
		"ok": _start()
		"back":
			Room.close(); Party.reset()
			main.go("hub")
	return true

func msg(p, d: Dictionary) -> void:
	match d.get("t", ""):
		"pick":
			var i = _index(str(d.get("game", "")))
			if i < 0: return
			Party.votes[p.pid] = GAMES[i].id
			if p == Party.lead(): pick = i
			Sfx.play("tick")
			_layouts()
		"start":
			if p == Party.lead(): _start()

func _start() -> void:
	if Party.online().is_empty():
		_say("Belum ada pemain. Scan QR dengan kamera HP.")
		Sfx.play("error")
		return
	Sfx.play("win")
	Party.votes.clear()
	for p in Party.players.values():
		p.score = 0; p.streak = 0
	main.go(GAMES[pick].id)

func _say(s: String) -> void:
	notice = s; notice_t = 2.5

func _layouts() -> void:
	var lead = Party.lead()
	var counts = _counts()
	var games = []
	for i in GAMES.size():
		games.append({"id": GAMES[i].id, "name": GAMES[i].name, "desc": GAMES[i].desc, "votes": counts[i]})
	for p in Party.online():
		Party.send(p, {"v": "lobby", "games": games, "pick": GAMES[pick].id if p == lead else Party.votes.get(p.pid, ""), "lead": p == lead, "players": Party.online().size()})

func _counts() -> Array:
	var c = [0, 0, 0, 0]
	for g in Party.votes.values():
		var i = _index(g)
		if i >= 0: c[i] += 1
	return c

func tick(dt: float) -> void:
	notice_t -= dt

func _slot(i: int) -> Vector2:
	return Vector2(780 + (i % 4) * 280, 860 + (i / 4) * 0)

func _draw() -> void:
	var accent: Color = GAMES[pick].color
	Toon.scenery(self, t, Color("1e1b4b"), Color("0b1220"), accent.darkened(0.6), accent.darkened(0.7))
	Toon.text(self, "PARTY ROOM", Vector2(90, 100), 40, Color("38bdf8"), -1, 8)
	Toon.text(self, "Main bareng pakai HP", Vector2(90, 168), 60, Color.WHITE, -1, 12)

	# join card
	var card = Rect2(90, 210, 560, 760)
	Toon.panel(self, card, Color("111a2e"), 40, 8, 14)
	var q = Rect2(150, 250, 440, 440)
	if qr.is_empty():
		Toon.panel(self, q, Color("1e293b"), 24, 5, 0)
		var dots = ".".repeat(int(t * 3) % 4)
		Toon.text(self, ("Menghubungi server" if not Room.online else "Membuat room") + dots, q.get_center(), 30, Color("94a3b8"), 0)
	else:
		Toon.panel(self, q.grow(10), Color.WHITE, 24, 6, 8)
		QR.draw(self, qr, q)
	Toon.text(self, "Scan QR atau buka", Vector2(370, 740), 28, Color("94a3b8"), 0)
	Toon.text(self, Room.base.replace("https://", "").replace("http://", "") + "/play", Vector2(370, 782), 32, Color.WHITE, 0)
	var code = Room.code if Room.code != "" else "------"
	for i in code.length():
		var bx = 140 + i * 78
		var bob = sin(t * 3 + i * 0.6) * 4
		Toon.panel(self, Rect2(bx, 820 + bob, 66, 100), Color("facc15"), 16, 5, 6)
		Toon.text(self, code[i], Vector2(bx + 33, 895 + bob), 64, Toon.INK, 0)

	# games
	Toon.text(self, "PILIH GAME", Vector2(720, 260), 30, Color("cbd5e1"), -1, 6)
	var counts = _counts()
	for i in GAMES.size():
		var sel = i == pick
		var r = Rect2(720 + (i % 2) * 560, 290 + (i / 2) * 210, 530, 180)
		if sel: r = r.grow(6 + 3 * sin(t * 5))
		var col: Color = GAMES[i].color
		Toon.panel(self, r, col if sel else col.darkened(0.55), 30, 8 if sel else 5, 10)
		_mini(GAMES[i].id, r.position + Vector2(90, 90), sel)
		Toon.text(self, GAMES[i].name, r.position + Vector2(180, 85), 44, Color.WHITE, -1, 10)
		Toon.text(self, GAMES[i].desc, r.position + Vector2(180, 135), 28, Color(1, 1, 1, 0.85), -1, 6)
		if counts[i] > 0:
			Toon.panel(self, Rect2(r.end.x - 130, r.position.y - 18, 120, 46), Color.WHITE, 23, 5, 0)
			Toon.text(self, "%d suara" % counts[i], Vector2(r.end.x - 70, r.position.y + 15), 24, Toon.INK, 0)

	# stage with players
	var on = Party.online()
	Toon.text(self, "PEMAIN %d/8" % on.size(), Vector2(720, 740), 30, Color("cbd5e1"), -1, 6)
	draw_colored_polygon(Toon.rounded(Rect2(700, 900, 1140, 60), 30), Color(0, 0, 0, 0.3))
	if on.is_empty():
		Toon.text(self, "Belum ada pemain. Pemain pertama jadi pemandu.", Vector2(1270, 850), 32, Color(1, 1, 1, 0.55), 0)
	var lead = Party.lead()
	for i in on.size():
		var p = on[i]
		var age: float = t - hop.get(p.pid, -10.0)
		var pop = 1.0 + max(0.0, 0.6 - age) * 1.2
		var pos = Vector2(790 + (i % 8) * 140, 860 - abs(sin(t * 2.5 + i)) * 14)
		Toon.buddy(self, pos, 46 * min(pop, 1.5), p.color, t, 1.0 + 0.08 * sin(t * 5 + i), Vector2(0, 0), 0, i)
		if p == lead: Toon.star(self, pos + Vector2(0, -70), 20, Color("facc15"), 4)
		Toon.text(self, p.name.left(9), pos + Vector2(0, 90), 26, Color.WHITE, 0, 6)
	Toon.text(self, "Remote: pilih game  ·  OK mulai  ·  BACK keluar", Vector2(1270, 1050), 26, Color(1, 1, 1, 0.55), 0)
	if not Room.online and Room.code != "":
		Toon.text(self, "Menyambung ulang...", Vector2(1830, 100), 30, Color("f43f5e"), 1, 6)
	if notice_t > 0:
		var w = Toon.text_width(notice, 34) + 80
		Toon.panel(self, Rect2(960 - w / 2, 960 - 30, w, 70), Color("111827"), 35, 5, 0)
		Toon.text(self, notice, Vector2(960, 977), 34, Color.WHITE, 0)

func _mini(id: String, c: Vector2, sel: bool) -> void:
	var a = t if sel else 0.0
	match id:
		"quiz":
			draw_circle(c, 52, Toon.INK); Toon.text(self, "?", c + Vector2(0, 30 + sin(a * 4) * 4), 80, Color("facc15"), 0)
		"reflex":
			Toon.panel(self, Rect2(c - Vector2(34, 60), Vector2(68, 120)), Color("1f2937"), 30, 5, 0)
			draw_circle(c + Vector2(0, -28), 20, Color("ef4444") if fmod(a, 2) < 1.4 else Color("ef4444").darkened(0.6))
			draw_circle(c + Vector2(0, 28), 20, Color("22c55e") if fmod(a, 2) >= 1.4 else Color("22c55e").darkened(0.6))
		"sumo":
			Toon.blob(self, c, 70, 40, Color("d6b98c"), 5)
			Toon.buddy(self, c + Vector2(-22 + sin(a * 3) * 8, -20), 24, Toon.PLAYER[1], t, 1.0, Vector2(1, 0), 3)
			Toon.buddy(self, c + Vector2(22 + sin(a * 3) * 8, -20), 24, Toon.PLAYER[0], t, 1.0, Vector2(-1, 0), 3)
		"race":
			Toon.buddy(self, c + Vector2(sin(a * 2) * 20, -abs(sin(a * 12)) * 10), 36, Toon.PLAYER[4], t, 1.0, Vector2(1, 0), 3)
