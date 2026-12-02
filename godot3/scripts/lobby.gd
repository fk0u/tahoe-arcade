extends "res://scripts/screen.gd"
const QR = preload("res://scripts/qr.gd")
## Party Room lobby: the room code and its QR, players popping in as Tahoe Buddies on a stage, and the party games
## they vote for. The leading phone (or the TV remote) picks and starts.

const GAMES = [
	{"id": "quiz", "name": "Kuis Nusantara", "desc": "Tebak cepat soal Indonesia", "color": Color("f59e0b")},
	{"id": "reflex", "name": "Reaksi Kilat", "desc": "Tekan saat lampu hijau", "color": Color("22c55e")},
	{"id": "sumo", "name": "Sumo Dorong", "desc": "Dorong lawan keluar ring", "color": Color("f43f5e")},
	{"id": "race", "name": "Balap Ketuk", "desc": "Ketuk secepatnya ke finis", "color": Color("a855f7")},
	{"id": "football", "name": "Sepak Bola", "desc": "Dua tim, satu bola, cetak gol", "color": Color("22c55e")},
	{"id": "tank", "name": "Tank Buddy", "desc": "Tembak, peluru memantul", "color": Color("84cc16")},
	{"id": "rally", "name": "Reli 3D", "desc": "Reli 3D di jalan tanah, setir HP", "color": Color("f97316")},
	{"id": "brawl", "name": "Adu Jotos", "desc": "Pukul lawan jatuh dari pulau", "color": Color("eab308")},
	{"id": "cards", "name": "Kartu Warna", "desc": "Samakan warna, habiskan kartu", "color": Color("ef4444")},
	{"id": "chess", "name": "Catur", "desc": "Skak mat raja lawan", "color": Color("a16207")},
	{"id": "tycoon", "name": "Juragan Dunia", "desc": "Beli kota-kota dunia", "color": Color("16a34a")},
	{"id": "shooter", "name": "Tembak Seru", "desc": "Ambil senjata, KO lawan", "color": Color("e11d48")},
	{"id": "arcade", "name": "Arcade Kilat", "desc": "Tiga mini-game kilat", "color": Color("8b5cf6")},
	{"id": "bounce", "name": "Pantul Bola", "desc": "Jaga gawangmu dari bola", "color": Color("06b6d4")},
	{"id": "paint", "name": "Cat Wilayah", "desc": "Cat lantai paling luas", "color": Color("ec4899")},
	{"id": "kitchen", "name": "Dapur Masak", "desc": "Masak dan antar pesanan", "color": Color("f97316")},
	{"id": "city", "name": "Kota Tahoe", "desc": "Antar paket, kabur dari polisi", "color": Color("facc15")},
	{"id": "kart", "name": "Tahoe Kart", "desc": "Balap kart 3D, setir pakai HP", "color": Color("f43f5e")},
]
const COLS = 5   # game grid columns

var pick = 0
var qr = []
var qr_tex = null
var hop = {}        # pid -> time joined (for the pop-in)
var notice = ""
var on_bots = false   # focus on the "Lawan AI" row under the game grid
var notice_t = 0.0

func enter(args: Dictionary) -> void:
	pick = max(0, _index(args.get("pick", "quiz")))
	get_node("/root/Room").connect("room_ready", self, "_on_room")
	get_node("/root/Party").connect("changed", self, "_on_change")
	Party.forget_offline()
	for p in Party.players.values(): p.score = 0
	Room.open()
	if Room.code != "": _on_room(Room.code, Room.play_url())
	_layouts()

func _exit_tree() -> void:
	if get_node("/root/Room").is_connected("room_ready", self, "_on_room"): get_node("/root/Room").disconnect("room_ready", self, "_on_room")
	if get_node("/root/Party").is_connected("changed", self, "_on_change"): get_node("/root/Party").disconnect("changed", self, "_on_change")

func _on_room(_code: String, url: String) -> void:
	qr = QR.encode(url)
	qr_tex = QR.texture(qr)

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
	var n = GAMES.size()
	match a:
		"left":
			if on_bots: _bots(-1)
			else: _pick((pick + n - 1) % n)
		"right":
			if on_bots: _bots(1)
			else: _pick((pick + 1) % n)
		"up":
			if on_bots: on_bots = false
			elif pick >= COLS: _pick(pick - COLS)
			Sfx.play("blip")
		"down":
			if pick + COLS < n: _pick(pick + COLS)
			else: on_bots = true
			Sfx.play("blip")
		"ok":
			if on_bots: _bots(1)
			else: _start()
		"back":
			Room.close(); Party.reset()
			main.go("hub")
	return true

func _pick(i: int) -> void:
	pick = i
	Sfx.play("blip")
	_layouts()

func _bots(d: int) -> void:
	if d > 0:
		if Party.add_bot(): Sfx.play("ok", 1.2)
		else: _say("Room penuh (8 pemain).")
	elif not Party.remove_bot():
		_say("Belum ada lawan AI.")
	_layouts()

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
		"bot":
			if p == Party.lead(): _bots(int(d.get("d", 1)))

func _start() -> void:
	if Party.humans() == 0:
		_say("Belum ada pemain. Scan QR dengan kamera HP.")
		Sfx.play("error")
		return
	if Party.online().size() < 2: Party.add_bot()   # playing alone: an AI rival joins
	Sfx.play("win")
	Party.votes.clear()
	for p in Party.players.values():
		p.score = 0
		p.streak = 0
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
		Party.send(p, {"v": "lobby", "games": games, "pick": GAMES[pick].id if p == lead else Party.votes.get(p.pid, ""), "lead": p == lead, "players": Party.online().size(), "bots": Party.online().size() - Party.humans()})

func _counts() -> Array:
	var c = []
	for _i in GAMES.size(): c.append(0)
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
	Toon.text(self, "Main bareng pakai HP", Vector2(90, 168), 60, Color.white, -1, 12)

	# join card
	var card = Rect2(90, 210, 560, 760)
	Toon.panel(self, card, Color("111a2e"), 40, 8, 14)
	var q = Rect2(150, 250, 440, 440)
	if qr.empty():
		Toon.panel(self, q, Color("1e293b"), 24, 5, 0)
		var dots = "...".left(int(t * 3) % 4)
		Toon.text(self, ("Menghubungi server" if not Room.online else "Membuat room") + dots, Toon.center(q), 30, Color("94a3b8"), 0)
	else:
		Toon.panel(self, q.grow(10), Color.white, 24, 6, 8)
		if qr_tex: draw_texture_rect(qr_tex, q, false)
	Toon.text(self, "Scan QR atau buka", Vector2(370, 740), 28, Color("94a3b8"), 0)
	Toon.text(self, Room.base.replace("https://", "").replace("http://", "") + "/play", Vector2(370, 782), 32, Color.white, 0)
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
		var r = Rect2(720 + (i % COLS) * 224, 282 + (i / COLS) * 104, 214, 94)
		if sel: r = r.grow(6 + 3 * sin(t * 5))
		var col: Color = GAMES[i].color
		Toon.panel(self, r, col if sel else col.darkened(0.55), 26, 8 if sel else 5, 10)
		draw_set_transform(r.position + Vector2(r.size.x / 2, 40), 0, Vector2(0.45, 0.45))
		_mini(GAMES[i].id, Vector2.ZERO, sel)
		draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)
		Toon.text(self, GAMES[i].name, r.position + Vector2(r.size.x / 2, 84), 22, Color.white, 0, 8)
		if counts[i] > 0:
			Toon.panel(self, Rect2(r.end.x - 110, r.position.y - 16, 104, 40), Color.white, 20, 4, 0)
			Toon.text(self, "%d suara" % counts[i], Vector2(r.end.x - 58, r.position.y + 12), 20, Toon.INK, 0)
	Toon.text(self, GAMES[pick].desc, Vector2(1100, 712), 28, Color(1, 1, 1, 0.8), 0, 6)
	var nb = Party.online().size() - Party.humans()
	var br = Rect2(1500, 680, 340, 50)
	Toon.panel(self, br.grow(4 if on_bots else 0), Color("facc15") if on_bots else Color("1e293b"), 25, 5 if on_bots else 3, 0)
	Toon.text(self, "Lawan AI  -  %d  +" % nb, Toon.center(br) + Vector2(0, 11), 28, Toon.INK if on_bots else Color.white, 0)

	# stage with players
	var on = Party.leaderboard()
	var ranked = on.size() > 0 and on[0].total > 0
	Toon.text(self, ("KLASEMEN  %d/8" if ranked else "PEMAIN %d/8") % on.size(), Vector2(720, 740), 30, Color("cbd5e1"), -1, 6)
	if on.size() > 0:
		Toon.text(self, "Ganti nama, warna, topi & emote dari HP", Vector2(1840, 740), 24, Color(1, 1, 1, 0.5), 1)
	draw_colored_polygon(Toon.rounded(Rect2(700, 900, 1140, 60), 30), Color(0, 0, 0, 0.3))
	if on.empty():
		Toon.text(self, "Belum ada pemain. Pemain pertama jadi pemandu.", Vector2(1270, 850), 32, Color(1, 1, 1, 0.55), 0)
	var lead = Party.lead()
	for i in on.size():
		var p = on[i]
		var age: float = t - hop.get(p.pid, -10.0)
		var pop = 1.0 + max(0.0, 0.6 - age) * 1.2
		var pos = Vector2(790 + (i % 8) * 140, 860 - abs(sin(t * 2.5 + i)) * 14)
		Toon.buddy(self, pos, 46 * min(pop, 1.5), p.color, t, 1.0 + 0.08 * sin(t * 5 + i), Vector2(0, 0), 0, i)
		var nm = p.name.left(9)
		if p.bot: Toon.panel(self, Rect2(pos.x + 22, pos.y - 66, 44, 28), Color("64748b"), 14, 3, 0)
		if p.bot: Toon.text(self, "AI", Vector2(pos.x + 44, pos.y - 45), 20, Color.white, 0)
		Toon.text(self, nm, pos + Vector2(0, 90), 26, Color.white, 0, 6)
		if p == lead: Toon.star(self, pos + Vector2(-Toon.text_width(nm, 26) / 2 - 20, 80), 14, Color("facc15"), 3)
		if ranked:
			Toon.panel(self, Rect2(pos.x - 52, pos.y - 24 - 70, 34, 34), Color("facc15") if i == 0 else Color("e2e8f0"), 17, 4, 0)
			Toon.text(self, str(i + 1), Vector2(pos.x - 35, pos.y - 66), 24, Toon.INK, 0)
			Toon.text(self, "%d poin" % p.total, pos + Vector2(0, 120), 20, Color("facc15"), 0, 4)
			Toon.text(self, "%d menang" % p.wins, pos + Vector2(0, 144), 18, Color("e2e8f0"), 0, 4)
	Toon.text(self, "Panah: pilih game  ·  Bawah: lawan AI  ·  OK mulai  ·  BACK keluar", Vector2(1270, 1050), 26, Color(1, 1, 1, 0.55), 0)
	if not Room.online and Room.code != "":
		Toon.text(self, "Menyambung ulang...", Vector2(1830, 100), 30, Color("f43f5e"), 1, 6)
	if notice_t > 0:
		var w = Toon.text_width(notice, 34) + 80
		Toon.panel(self, Rect2(960 - w / 2, 960 - 30, w, 70), Color("111827"), 35, 5, 0)
		Toon.text(self, notice, Vector2(960, 977), 34, Color.white, 0)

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
			Toon.mascot(self, c + Vector2(-22 + sin(a * 3) * 8, -20), 24, Toon.PLAYER[1], t, 1.0, Vector2(1, 0), 3)
			Toon.mascot(self, c + Vector2(22 + sin(a * 3) * 8, -20), 24, Toon.PLAYER[0], t, 1.0, Vector2(-1, 0), 3)
		"football":
			draw_circle(c, 34, Toon.INK); draw_circle(c, 30, Color.white)
			for k in 3: draw_circle(c + Vector2(cos(a * 3 + k * 2.1), sin(a * 3 + k * 2.1)) * 15, 8, Toon.INK)
		"tank":
			draw_colored_polygon(Toon.rounded(Rect2(c - Vector2(50, 22), Vector2(100, 44)), 14), Color("365314"))
			draw_line(c, c + Vector2(cos(a), sin(a) * 0.3 - 0.2) * 70, Toon.INK, 14)
			Toon.mascot(self, c + Vector2(0, -40), 22, Toon.PLAYER[2], t)
		"rally":
			draw_colored_polygon(Toon.rounded(Rect2(c + Vector2(-40 + sin(a * 2) * 20, -18), Vector2(80, 40)), 14), Color("f97316"))
			Toon.mascot(self, c + Vector2(sin(a * 2) * 20, -36), 18, Toon.PLAYER[5], t)
		"brawl":
			Toon.mascot(self, c + Vector2(-30, -10), 26, Toon.PLAYER[3], t, 1.0, Vector2(1, 0), 3)
			draw_circle(c + Vector2(8 + abs(sin(a * 6)) * 20, -14), 12, Toon.PLAYER[3].lightened(0.2))
			Toon.mascot(self, c + Vector2(40, -10), 26, Toon.PLAYER[4], t, 1.0, Vector2(-1, 0), 1)
		"cards":
			for k in 3:
				Toon.panel(self, Rect2(c + Vector2(-52 + k * 30, -32 + abs(k - 1) * 6), Vector2(44, 64)), [Color("ef4444"), Color("3b82f6"), Color("eab308")][k], 8, 4, 0)
		"chess":
			for k in 4:
				draw_rect(Rect2(c + Vector2(-40 + (k % 2) * 40, -40 + (k / 2) * 40), Vector2(40, 40)), Color("b45309") if (k + k / 2) % 2 else Color("fde68a"))
			Toon.text(self, "K", c + Vector2(0, 14), 44, Toon.INK, 0)
		"tycoon":
			Toon.panel(self, Rect2(c - Vector2(46, 30), Vector2(92, 60)), Color("22c55e"), 10, 4, 0)
			Toon.text(self, "$", c + Vector2(0, 18), 50, Color("facc15"), 0, 6)
		"shooter":
			Toon.mascot(self, c + Vector2(-20, -10), 28, Toon.PLAYER[1], t, 1.0, Vector2(1, 0), 3)
			draw_line(c + Vector2(0, -16), c + Vector2(50, -16), Toon.INK, 14)
			draw_circle(c + Vector2(66 + fmod(a * 200, 40), -16), 7, Color("fde68a"))
		"arcade":
			Toon.star(self, c + Vector2(-34, -20 + sin(a * 4) * 8), 22, Color("facc15"), 4)
			draw_circle(c + Vector2(30, -10), 20, Color("facc15"))
			Toon.text(self, "$", c + Vector2(30, 0), 24, Color("a16207"), 0)
		"bounce":
			draw_arc(c + Vector2(0, -10), 46, 0, TAU, 32, Color("67e8f9"), 6, true)
			draw_circle(c + Vector2(cos(a * 3) * 30, -10 + sin(a * 3) * 30), 12, Color("fde047"))
		"paint":
			draw_circle(c + Vector2(-26, -10), 26, Color("ec4899")); draw_circle(c + Vector2(20, 0), 22, Color("38bdf8")); draw_circle(c + Vector2(4, -26), 18, Color("facc15"))
		"kitchen":
			draw_circle(c + Vector2(0, -6), 34, Color("374151")); draw_circle(c + Vector2(0, -6), 20, Color("b91c1c"))
			Toon.oval(self, c + Vector2(0, -50 - sin(a * 5) * 4), 20, 10, Color(1, 1, 1, 0.5))
		"city":
			draw_rect(Rect2(c - Vector2(60, 40), Vector2(120, 80)), Color("3f4655"))
			draw_line(c + Vector2(-60, 0), c + Vector2(60, 0), Color("facc15"), 6)
			draw_colored_polygon(Toon.rounded(Rect2(c + Vector2(-30 + sin(a * 2) * 20, -26), Vector2(60, 34)), 10, 2), Color("ef4444"))
		"kart":
			draw_colored_polygon(Toon.rounded(Rect2(c + Vector2(-46, -20 - abs(sin(a * 6)) * 4), Vector2(92, 36)), 14, 3), Color("f43f5e"))
			draw_circle(c + Vector2(-30, 18), 13, Toon.INK); draw_circle(c + Vector2(30, 18), 13, Toon.INK)
			draw_circle(c + Vector2(0, -30), 18, Color("fda4af"))
		"race":
			Toon.mascot(self, c + Vector2(sin(a * 2) * 20, -abs(sin(a * 12)) * 10), 36, Toon.PLAYER[4], t, 1.0, Vector2(1, 0), 3)


static func iclamp(v, a, b): return int(clamp(v, a, b))
static func iceil(v): return int(ceil(v))
