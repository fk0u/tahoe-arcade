extends "res://scripts/screen.gd"
## The console home: a cartoon world with a big animated showcase of the focused game and a row of game cards.

const GAMES = [
	{"id": "party", "name": "Party Room", "tag": "2-8 pemain · pakai HP", "desc": "Scan QR, semua HP jadi stik. Main bareng satu ruangan.", "color": Color("38bdf8")},
	{"id": "quiz", "name": "Kuis Nusantara", "tag": "Party · kuis", "desc": "Adu cepat jawab soal Indonesia di panggung kuis.", "color": Color("f59e0b")},
	{"id": "reflex", "name": "Reaksi Kilat", "tag": "Party · refleks", "desc": "Tekan saat lampu hijau. Awas lampu jebakan!", "color": Color("22c55e")},
	{"id": "sumo", "name": "Sumo Dorong", "tag": "Party · arena", "desc": "Dorong teman keluar ring yang makin menyempit.", "color": Color("f43f5e")},
	{"id": "race", "name": "Balap Ketuk", "tag": "Party · balap", "desc": "Ketuk secepatnya, nyalakan turbo, juara di garis finis.", "color": Color("a855f7")},
	{"id": "football", "name": "Sepak Bola", "tag": "Party · tim", "desc": "Dua tim berebut satu bola. Giring, tendang, cetak gol!", "color": Color("22c55e")},
	{"id": "tank", "name": "Tank Buddy", "tag": "Party · tembak", "desc": "Tank mungil, peluru memantul di dinding. Tiga kena, hancur.", "color": Color("84cc16")},
	{"id": "rally", "name": "Reli 3D", "tag": "Party · balap 3D", "desc": "Mobil reli 3D di jalan tanah licin: Sentul, Gurun Merah, atau Jalur Salju. Miringkan HP untuk setir, ngepot di tikungan.", "color": Color("f97316")},
	{"id": "brawl", "name": "Adu Jotos", "tag": "Party · duel", "desc": "Pukul lawan sampai terlempar dari pulau melayang.", "color": Color("eab308")},
	{"id": "cards", "name": "Kartu Warna", "tag": "Party · kartu", "desc": "Samakan warna atau simbol, lempar kartu aksi, habiskan kartu duluan.", "color": Color("ef4444")},
	{"id": "chess", "name": "Catur", "tag": "2 pemain · papan", "desc": "Catur lengkap: rokade, en passant, promosi. Lawan teman atau AI.", "color": Color("a16207")},
	{"id": "tycoon", "name": "Juragan Dunia", "tag": "Party · papan", "desc": "Beli Jakarta sampai New York. Tarik sewa, bangun kota, jadi terkaya.", "color": Color("16a34a")},
	{"id": "shooter", "name": "Tembak Seru", "tag": "Party · shooter", "desc": "Arena tembak-tembakan: ambil Shotgun, Laser, Roket. Paling banyak KO menang.", "color": Color("e11d48")},
	{"id": "arcade", "name": "Arcade Kilat", "tag": "Party · arcade", "desc": "Tangkap bintang, hindari meteor, rebut koin. Tiga ronde kilat.", "color": Color("8b5cf6")},
	{"id": "bounce", "name": "Pantul Bola", "tag": "Party · bola", "desc": "Tiap pemain menjaga gawang di tepi arena. Bola makin banyak, jangan kebobolan!", "color": Color("06b6d4")},
	{"id": "paint", "name": "Cat Wilayah", "tag": "Party · cat", "desc": "Jalan dan semprot cat. Wilayah warnamu paling luas, kamu menang.", "color": Color("ec4899")},
	{"id": "kitchen", "name": "Dapur Masak", "tag": "Party · masak", "desc": "Ambil bahan, masak di kompor, antar Burger dan Nasi Telur sebelum pesanan batal.", "color": Color("f97316")},
	{"id": "kart", "name": "Tahoe Kart", "tag": "Party · balap 3D", "desc": "Balap kart 3D di Pantai Tahoe: miringkan HP untuk setir, drift untuk turbo, kotak hadiah berisi item. Aturan kart dari OpenWii (MIT, Patrick Sun).", "color": Color("f43f5e")},
	{"id": "city", "name": "Kota Tahoe", "tag": "Party · kota", "desc": "Kota terbuka: naik mobil, antar paket, kabur dari polisi. Setir dengan memiringkan HP! Kode mengemudi dari GTA Times Square (MIT, Patrick Sun).", "color": Color("facc15")},
	{"id": "drift", "name": "Tahoe Drift", "tag": "Solo · remote TV", "desc": "Salip mobil di jalan raya, ambil koin, pakai nitro.", "color": Color("f97316")},
]

var sel = 0
var shown = 0.0      # eased selection for the card row
var hero_t = 0.0     # time since the selection changed

func enter(args: Dictionary) -> void:
	sel = args.get("sel", 0)
	shown = float(sel)

func key(a: String, pressed: bool) -> bool:
	if not pressed:
		return a != "back"
	match a:
		"left", "up":
			_move(-1)
		"right", "down":
			_move(1)
		"ok":
			Sfx.play("ok")
			var g: String = GAMES[sel].id
			if g == "drift": main.go("drift")
			else: main.go("lobby", {"pick": g if g != "party" else "quiz"})
		"back":
			return false
	return true

func _move(d: int) -> void:
	sel = clamp(sel + d, 0, GAMES.size() - 1)
	hero_t = 0.0
	Sfx.play("blip", 1.0 + sel * 0.04)

func tick(dt: float) -> void:
	shown = lerp(shown, float(sel), 1.0 - exp(-12.0 * dt))
	hero_t += dt
	tick_static()

var _minute = -1

func _draw() -> void:
	var _us = OS.get_ticks_usec()
	var g: Dictionary = GAMES[sel]
	Toon.mascot(self, Vector2(110, 70), 34, Color("38bdf8"), t)
	var hero = _hero_rect()
	var art = _art_rect(hero)
	_art(g.id, art)
	var x = hero.position.x + 60
	var pulse = 1.0 + 0.04 * sin(t * 5)
	var b = Rect2(Vector2(x, hero.end.y - 130), Vector2(300, 84) * pulse)
	Toon.panel(self, b, Color("facc15"), 42, 7, 8)
	Toon.text(self, "MAIN", Vector2(Toon.center(b).x, Toon.center(b).y + 16), 44, Toon.INK, 0)
	var r = _card_rect(sel)
	draw_arc(Toon.center(r), r.size.x * 0.62, -PI, PI, 48, Color(1, 1, 1, 0.08 + 0.05 * sin(t * 4)), 10)
	if OS.is_debug_build() and Engine.get_frames_drawn() % 300 == 0:
		print("[perf] hub draw=%dus tick=%dus" % [OS.get_ticks_usec() - _us, tick_us])

func tick_static() -> void:
	var now = OS.get_datetime()
	if now.minute != _minute:
		_minute = now.minute
		static_dirty = true
	if hero_t < 0.4 or abs(shown - sel) > 0.002:
		static_dirty = true

func _hero_rect() -> Rect2:
	var e = 1.0 - pow(1.0 - min(1.0, hero_t / 0.35), 3)
	return Rect2(Vector2(90 + (1.0 - e) * 60, 140), Vector2(1740, 560))

func _art_rect(r: Rect2) -> Rect2:
	return Rect2(r.position + Vector2(r.size.x * 0.44, 24), Vector2(r.size.x * 0.56 - 24, r.size.y - 48))

func _card_rect(i: int) -> Rect2:
	var d = i - shown
	var w = 250.0; var h = 190.0
	var sc = 1.0 + (0.16 if i == sel else 0.0) * (1.0 - min(1.0, abs(d)))
	return Rect2(Vector2(960 + d * 290 - w * sc / 2, 760 - (h * sc - h)), Vector2(w, h) * sc)

func draw_back(ci: CanvasItem) -> void:
	var accent: Color = GAMES[sel].color
	Toon.scenery(ci, 0.0, accent.darkened(0.55), Color("0b1220"), accent.darkened(0.62), accent.darkened(0.72))

func draw_life(ci: CanvasItem) -> void:
	Toon.sky_life(ci, t)

func draw_static(ci: CanvasItem) -> void:
	var g: Dictionary = GAMES[sel]
	Toon.text(ci, "TAHOE", Vector2(165, 82), 44, Color.white, -1, 10)
	Toon.text(ci, "ARCADE", Vector2(165 + Toon.text_width("TAHOE ", 44), 82), 44, Color("facc15"), -1, 10)
	var now = OS.get_datetime()
	Toon.text(ci, "%02d:%02d" % [now.hour, now.minute], Vector2(1820, 82), 40, Color.white, 1, 8)
	if Room.code != "":
		Toon.panel(ci, Rect2(1330, 40, 300, 58), Color("14532d"), 29, 5, 6)
		Toon.text(ci, "%s · %d HP" % [Room.code, Party.online().size()], Vector2(1480, 81), 30, Color("86efac"), 0)
	var r = _hero_rect()
	Toon.panel(ci, r, Color("111a2e"), 40, 8, 14)
	ci.draw_colored_polygon(Toon.rounded(_art_rect(r), 30), g.color.darkened(0.35))
	var x = r.position.x + 60
	Toon.panel(ci, Rect2(x, r.position.y + 70, Toon.text_width(g.tag.to_upper(), 24) + 44, 48), g.color, 24, 5, 0)
	Toon.text(ci, g.tag.to_upper(), Vector2(x + 22, r.position.y + 103), 24, Toon.INK, -1)
	Toon.text(ci, g.name, Vector2(x, r.position.y + 215), 84, Color.white, -1, 14)
	var line = ""; var y = r.position.y + 290
	for w in g.desc.split(" "):
		if Toon.text_width(line + w, 34) > 640:
			Toon.text(ci, line, Vector2(x, y), 34, Color("cbd5e1"), -1)
			y += 48
			line = ""
		line += w + " "
	Toon.text(ci, line, Vector2(x, y), 34, Color("cbd5e1"), -1)
	for i in GAMES.size():
		var cr = _card_rect(i)
		var focused = i == sel
		var col: Color = GAMES[i].color
		Toon.panel(ci, cr, col if focused else col.darkened(0.45), 26, 7 if focused else 5, 10)
		_icon(ci, GAMES[i].id, Toon.center(cr) + Vector2(0, -20), 54 * cr.size.x / 250.0)
		Toon.text(ci, GAMES[i].name, Vector2(Toon.center(cr).x, cr.end.y - 22), int(26 * cr.size.x / 250.0), Color.white, 0, 8)
	Toon.text(ci, "Kiri/Kanan pilih  ·  OK main  ·  BACK keluar", Vector2(960, 1050), 26, Color(1, 1, 1, 0.6), 0)

## A live illustration of each game inside rect.
func _art(id: String, r: Rect2) -> void:
	var c = Toon.center(r)
	match id:
		"party":
			for i in 5:
				var a = TAU * i / 5 + t * 0.4
				var p = c + Vector2(cos(a) * 230, sin(a) * 110 + 30)
				Toon.mascot(self, p + Vector2(0, -abs(sin(t * 4 + i)) * 40), 62, Toon.PLAYER[i], t, 1.0 + 0.1 * sin(t * 8 + i), Vector2(cos(a + PI), 0), 0, i)
			_phone(c + Vector2(0, -20), 1.0 + 0.05 * sin(t * 3))
		"quiz":
			for i in 3:
				var sx = c.x - 260 + i * 260
				draw_rect(Rect2(sx - 70, c.y + 60, 140, 140), Toon.ANSWER[i].darkened(0.2))
				Toon.mascot(self, Vector2(sx, c.y + 10 - abs(sin(t * 3 + i)) * 20), 56, Toon.PLAYER[i + 1], t, 1.0, Vector2.ZERO, 1 if i == 1 else 0, i)
			Toon.panel(self, Rect2(c.x - 70, c.y - 230, 140, 140), Color("facc15"), 70, 7, 6)
			Toon.text(self, "?", Vector2(c.x, c.y - 120), 110, Toon.INK, 0)
			for i in 6:
				var a = t * 0.6 + i
				draw_colored_polygon(PoolVector2Array([Vector2(c.x + (i - 2.5) * 180, r.position.y), Vector2(c.x + (i - 2.5) * 180 - 60 + sin(a) * 40, r.end.y), Vector2(c.x + (i - 2.5) * 180 + 60 + sin(a) * 40, r.end.y)]), Color(1, 1, 0.8, 0.05))
		"reflex":
			var phase = fmod(t, 3.0)
			var green = phase > 2.2
			Toon.panel(self, Rect2(c.x - 90, c.y - 210, 180, 330), Color("1f2937"), 50, 7, 8)
			for k in 3:
				var on = (k == 2 and green) or (k == 0 and not green and phase < 1.8) or (k == 1 and phase >= 1.8 and phase < 2.2)
				var cols = [Color("ef4444"), Color("eab308"), Color("22c55e")]
				draw_circle(Vector2(c.x, c.y - 150 + k * 105), 42, cols[k] if on else cols[k].darkened(0.7))
			for i in 3:
				Toon.mascot(self, Vector2(c.x - 330 + i * 330 + (0 if i != 1 else 330), c.y + 150 - (30 if green else 0)), 58, Toon.PLAYER[i], t, 0.85 if green else 1.15, Vector2(0, -1), 1 if green else 3, i)
		"sumo":
			Toon.blob(self, c + Vector2(0, 40), 300, 150, Color("d6b98c"), 7)
			draw_arc(c + Vector2(0, 40), 250, 0, TAU, 64, Color.white, 8)
			var push = sin(t * 3) * 50
			Toon.mascot(self, c + Vector2(-110 + push, 0), 80, Toon.PLAYER[1], t, 1.1 + 0.1 * sin(t * 6), Vector2(1, 0), 3, 1)
			Toon.mascot(self, c + Vector2(110 + push, 0), 80, Toon.PLAYER[0], t, 1.1 - 0.1 * sin(t * 6), Vector2(-1, 0), 3, 2)
		"race":
			for k in 3:
				var y = c.y - 140 + k * 120
				draw_rect(Rect2(r.position.x + 20, y + 40, r.size.x - 40, 14), Color(1, 1, 1, 0.15))
				var x = r.position.x + 80 + fmod(t * (140 + k * 40), r.size.x - 160)
				Toon.mascot(self, Vector2(x, y - abs(sin(t * 14 + k)) * 18), 46, Toon.PLAYER[k + 2], t, 1.0 + 0.12 * sin(t * 14 + k), Vector2(1, 0), 3, k)
			for k in 8:
				draw_rect(Rect2(r.end.x - 90, r.position.y + 30 + k * 60, 30, 30), Color.white if k % 2 == 0 else Toon.INK)
		"drift":
			draw_rect(Rect2(c.x - 260, r.position.y, 520, r.size.y), Color("374151"))
			for k in 10:
				draw_rect(Rect2(c.x - 8, r.position.y + fmod(k * 90 + t * 600, r.size.y) - 40, 16, 50), Color("facc15"))
			_car(self, c + Vector2(sin(t * 2) * 120, 120), Color("f97316"), sin(t * 2) * 0.2)
			_car(self, c + Vector2(-140, fmod(t * 300, r.size.y + 200) - 300), Color("3b82f6"), 0)
		_:
			_icon(self, id, c + Vector2(0, 20), 200 + 10 * sin(t * 3))

func _phone(c: Vector2, s: float) -> void:
	Toon.panel(self, Rect2(c - Vector2(120, 60) * s, Vector2(240, 120) * s), Color("1e293b"), 22, 6, 6)
	draw_circle(c + Vector2(-60, 0) * s, 26 * s, Color("38bdf8"))
	draw_circle(c + Vector2(60, -18) * s, 16 * s, Color("f43f5e"))
	draw_circle(c + Vector2(84, 14) * s, 16 * s, Color("22c55e"))

func _car(ci: CanvasItem, c: Vector2, col: Color, rot: float, k := 1.0) -> void:
	ci.draw_set_transform(c, rot, Vector2(k, k))
	ci.draw_colored_polygon(Toon.rounded(Rect2(-46, -70 + 10, 92, 150), 26), Color(0, 0, 0, 0.35))
	Toon.panel(ci, Rect2(-46, -80, 92, 150), col, 26, 6, 0)
	ci.draw_colored_polygon(Toon.rounded(Rect2(-32, -50, 64, 40), 12), Color("bae6fd"))
	ci.draw_colored_polygon(Toon.rounded(Rect2(-32, 20, 64, 26), 10), Color("bae6fd").darkened(0.2))
	ci.draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)

func _icon(ci: CanvasItem, id: String, c: Vector2, s: float) -> void:
	match id:
		"party":
			Toon.mascot(ci, c, s * 0.7, Color("38bdf8"), t)
		"quiz":
			ci.draw_circle(c, s * 0.6, Toon.INK); Toon.text(ci, "?", c + Vector2(0, s * 0.35), int(s), Color("facc15"), 0)
		"reflex":
			var pts = PoolVector2Array([c + Vector2(6, -46), c + Vector2(-26, 6), c + Vector2(2, 6), c + Vector2(-6, 46), c + Vector2(26, -6), c + Vector2(-2, -6)])
			for i in pts.size(): pts[i] = c + (pts[i] - c) * s / 50
			ci.draw_colored_polygon(pts, Color("facc15")); pts.append(pts[0]); ci.draw_polyline(pts, Toon.INK, 5, true)
		"sumo":
			Toon.blob(ci, c, s * 0.7, s * 0.4, Color("d6b98c"), 5); ci.draw_circle(c + Vector2(-s * 0.2, 0), s * 0.18, Toon.PLAYER[1]); ci.draw_circle(c + Vector2(s * 0.2, 0), s * 0.18, Toon.PLAYER[0])
		"race":
			for k in 4:
				ci.draw_rect(Rect2(c.x - s * 0.5 + k * s * 0.25, c.y - s * 0.5, s * 0.25, s * 0.25), Color.white if k % 2 == 0 else Toon.INK)
				ci.draw_rect(Rect2(c.x - s * 0.5 + k * s * 0.25, c.y - s * 0.25, s * 0.25, s * 0.25), Toon.INK if k % 2 == 0 else Color.white)
			ci.draw_line(c + Vector2(-s * 0.5, -s * 0.5), c + Vector2(-s * 0.5, s * 0.6), Toon.INK, 6)
		"drift":
			_car(ci, c + Vector2(0, 6), Color("f97316"), 0.3, s / 54.0 * 0.5)
		"cards":
			for k in 3:
				ci.draw_set_transform(c + Vector2((k - 1) * s * 0.4, 0), (k - 1) * 0.3, Vector2.ONE)
				Toon.panel(ci, Rect2(-s * 0.3, -s * 0.45, s * 0.6, s * 0.9), [Color("ef4444"), Color("3b82f6"), Color("eab308")][k], 8, 4, 0)
			ci.draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)
		"chess":
			for k in 4:
				ci.draw_rect(Rect2(c + Vector2(-s * 0.5 + (k % 2) * s * 0.5, -s * 0.5 + (k / 2) * s * 0.5), Vector2(s * 0.5, s * 0.5)), Color("b45309") if (k + k / 2) % 2 else Color("fde68a"))
		"tycoon":
			Toon.panel(ci, Rect2(c - Vector2(s * 0.6, s * 0.4), Vector2(s * 1.2, s * 0.8)), Color("22c55e"), 10, 4, 0)
			Toon.text(ci, "$", c + Vector2(0, s * 0.25), int(s * 0.8), Color("facc15"), 0, 6)
		"shooter":
			Toon.mascot(ci, c + Vector2(-s * 0.25, 0), s * 0.4, Toon.PLAYER[1], t, 1.0, Vector2(1, 0), 3)
			ci.draw_line(c + Vector2(0, -s * 0.1), c + Vector2(s * 0.7, -s * 0.1), Toon.INK, s * 0.18)
		"arcade":
			Toon.star(ci, c + Vector2(-s * 0.3, -s * 0.1), s * 0.35, Color("facc15"), 4)
			ci.draw_circle(c + Vector2(s * 0.35, s * 0.1), s * 0.28, Color("facc15"))
		"bounce":
			ci.draw_arc(c, s * 0.6, 0, TAU, 32, Color("67e8f9"), s * 0.08, true)
			ci.draw_circle(c + Vector2(s * 0.2, -s * 0.15), s * 0.2, Color("fde047"))
		"paint":
			ci.draw_circle(c + Vector2(-s * 0.25, 0), s * 0.35, Color("ec4899"))
			ci.draw_circle(c + Vector2(s * 0.25, s * 0.1), s * 0.3, Color("38bdf8"))
		"kitchen":
			ci.draw_circle(c, s * 0.5, Color("374151"))
			ci.draw_circle(c, s * 0.3, Color("b91c1c"))
		"kart":
			ci.draw_colored_polygon(Toon.rounded(Rect2(c + Vector2(-s * 0.6, -s * 0.25), Vector2(s * 1.2, s * 0.45)), s * 0.15, 3), Color("f43f5e"))
			ci.draw_circle(c + Vector2(-s * 0.38, s * 0.25), s * 0.16, Toon.INK)
			ci.draw_circle(c + Vector2(s * 0.38, s * 0.25), s * 0.16, Toon.INK)
			ci.draw_circle(c + Vector2(0, -s * 0.38), s * 0.22, Color("fda4af"))
		"city":
			ci.draw_rect(Rect2(c - Vector2(s * 0.7, s * 0.45), Vector2(s * 1.4, s * 0.9)), Color("3f4655"))
			ci.draw_line(c + Vector2(-s * 0.7, 0), c + Vector2(s * 0.7, 0), Color("facc15"), s * 0.06)
			ci.draw_colored_polygon(Toon.rounded(Rect2(c + Vector2(-s * 0.35, -s * 0.3), Vector2(s * 0.7, s * 0.36)), s * 0.1, 2), Color("ef4444"))
		"football":
			ci.draw_circle(c, s * 0.62, Toon.INK)
			ci.draw_circle(c, s * 0.55, Color.white)
			for k in 3: ci.draw_circle(c + Vector2(cos(k * 2.1 + t), sin(k * 2.1 + t)) * s * 0.28, s * 0.14, Toon.INK)
		"tank":
			ci.draw_colored_polygon(Toon.rounded(Rect2(c - Vector2(s * 0.7, s * 0.3), Vector2(s * 1.4, s * 0.6)), s * 0.2), Color("365314"))
			ci.draw_line(c, c + Vector2(s * 0.9, -s * 0.3), Toon.INK, s * 0.2)
			Toon.mascot(ci, c + Vector2(0, -s * 0.55), s * 0.35, Toon.PLAYER[2], t)
		"rally":
			ci.draw_colored_polygon(Toon.rounded(Rect2(c - Vector2(s * 0.6, s * 0.28), Vector2(s * 1.2, s * 0.56)), s * 0.2), Color("f97316"))
			Toon.mascot(ci, c + Vector2(0, -s * 0.5), s * 0.3, Toon.PLAYER[5], t)
		"brawl":
			Toon.mascot(ci, c + Vector2(-s * 0.4, 0), s * 0.38, Toon.PLAYER[3], t, 1.0, Vector2(1, 0), 3)
			ci.draw_circle(c + Vector2(s * 0.1 + abs(sin(t * 6)) * s * 0.3, -s * 0.05), s * 0.16, Toon.PLAYER[3].lightened(0.2))
			Toon.mascot(ci, c + Vector2(s * 0.55, 0), s * 0.38, Toon.PLAYER[4], t, 1.0, Vector2(-1, 0), 1)


static func iclamp(v, a, b): return int(clamp(v, a, b))
static func iceil(v): return int(ceil(v))
