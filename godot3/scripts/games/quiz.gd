extends "res://scripts/games/party_game.gd"
## Kuis Nusantara: a TV game show. Players stand at podiums, answer on their phones, and score more for faster
## correct answers, plus a streak bonus. Answers carry a shape as well as a colour (not colour alone).

const LIMIT = 12.0
const QUIZ = [
	["Ibu kota Kalimantan Timur?", "Samarinda", "Balikpapan", "Pontianak", "Banjarmasin"],
	["Danau terbesar di Indonesia?", "Danau Toba", "Danau Singkarak", "Danau Poso", "Danau Maninjau"],
	["Gunung tertinggi di Indonesia?", "Puncak Jaya", "Gunung Kerinci", "Gunung Semeru", "Gunung Rinjani"],
	["Rumah adat Minangkabau?", "Rumah Gadang", "Joglo", "Honai", "Tongkonan"],
	["Rumah adat Honai berasal dari?", "Papua", "Sulawesi Selatan", "Bali", "Aceh"],
	["Tari Kecak berasal dari?", "Bali", "Jawa Barat", "Aceh", "Sumatera Barat"],
	["Tari Saman berasal dari?", "Aceh", "Bali", "Papua", "Maluku"],
	["Angklung terbuat dari?", "Bambu", "Kayu jati", "Logam", "Kulit"],
	["Pencipta lagu Indonesia Raya?", "W.R. Supratman", "Ismail Marzuki", "C. Simanjuntak", "Kusbini"],
	["Tanggal Proklamasi Kemerdekaan?", "17 Agustus 1945", "28 Oktober 1928", "1 Juni 1945", "20 Mei 1908"],
	["Sumpah Pemuda terjadi tahun?", "1928", "1908", "1945", "1938"],
	["Komodo hidup liar di provinsi?", "Nusa Tenggara Timur", "Nusa Tenggara Barat", "Bali", "Sulawesi Utara"],
	["Candi Borobudur ada di provinsi?", "Jawa Tengah", "DI Yogyakarta", "Jawa Timur", "Jawa Barat"],
	["Candi Prambanan adalah candi?", "Hindu", "Buddha", "Islam", "Kristen"],
	["Mata uang Indonesia?", "Rupiah", "Ringgit", "Baht", "Peso"],
	["Rendang berasal dari?", "Sumatera Barat", "Sumatera Utara", "Riau", "Jambi"],
	["Pempek makanan khas kota?", "Palembang", "Padang", "Medan", "Pekanbaru"],
	["Selat antara Jawa dan Sumatera?", "Selat Sunda", "Selat Bali", "Selat Malaka", "Selat Makassar"],
	["Selat antara Jawa dan Bali?", "Selat Bali", "Selat Lombok", "Selat Sunda", "Selat Madura"],
	["Sungai terpanjang di Indonesia?", "Kapuas", "Mahakam", "Musi", "Barito"],
	["Burung khas Papua berbulu indah?", "Cenderawasih", "Jalak Bali", "Elang Jawa", "Maleo"],
	["Hari Pendidikan Nasional?", "2 Mei", "21 April", "1 Juni", "10 November"],
	["Hari Kartini?", "21 April", "2 Mei", "22 Desember", "1 Oktober"],
	["Hari Pahlawan?", "10 November", "17 Agustus", "1 Oktober", "28 Oktober"],
	["Presiden pertama Indonesia?", "Soekarno", "Soeharto", "B.J. Habibie", "Mohammad Hatta"],
	["Lambang negara Indonesia?", "Garuda Pancasila", "Elang Jawa", "Banteng", "Cenderawasih"],
	["Jumlah sila Pancasila?", "5", "4", "6", "7"],
	["Ibu Kota Nusantara ada di provinsi?", "Kalimantan Timur", "Kalimantan Selatan", "Kalimantan Tengah", "Kalimantan Utara"],
	["Hari Batik Nasional?", "2 Oktober", "17 Agustus", "1 Oktober", "28 Oktober"],
	["Planet terbesar di tata surya?", "Jupiter", "Saturnus", "Neptunus", "Bumi"],
	["Gas terbanyak di atmosfer Bumi?", "Nitrogen", "Oksigen", "Karbon dioksida", "Argon"],
	["Hewan darat tercepat?", "Cheetah", "Singa", "Kuda", "Rusa"],
	["Pulau Bali dijuluki?", "Pulau Dewata", "Pulau Seribu Masjid", "Bumi Cenderawasih", "Serambi Mekah"],
	["Kota Kembang adalah julukan?", "Bandung", "Bogor", "Malang", "Surabaya"],
	["Danau Toba ada di provinsi?", "Sumatera Utara", "Sumatera Barat", "Aceh", "Riau"],
]

var deck = []
var q: Array
var opts = []
var correct = 0
var answers = {}    # pid -> [choice, seconds]
var gained = {}     # pid -> points this question

func get_id() -> String: return "quiz"
func round_label() -> String: return "Soal %d" % round_no

func setup() -> void:
	title = "Kuis Nusantara"; accent = Color("f59e0b"); rounds = 7
	how_to = "Jawab di HP. Makin cepat benar, makin besar poinnya."
	deck = QUIZ.duplicate(); deck.shuffle()

func round_start() -> void:
	q = deck[(round_no - 1) % deck.size()]
	opts = q.slice(1, 4); opts.shuffle()
	correct = opts.find(q[1])
	answers.clear(); gained.clear()

func play_start() -> void:
	Party.send_all({"v": "choices", "q": q[0], "options": opts})

func msg(p, d: Dictionary) -> void:
	if d.get("t") == "choice" and state == S.PLAY and not answers.has(p.pid):
		answers[p.pid] = [iclamp(int(d.get("i", 0)), 0, 3), state_t]
		Sfx.play("tick", 1.3)
		main.feedback(main.Tier.SMALL, _podium(Party.online().find(p)) + Vector2(0, -120), p.color)
		if answers.size() >= Party.online().size(): set_state(S.REVEAL)

func play_tick(_dt: float) -> void:
	if state_t >= LIMIT: set_state(S.REVEAL)
	elif LIMIT - state_t < 3 and int((LIMIT - state_t) * 4) != int((LIMIT - state_t + _dt) * 4): Sfx.play("tick", 0.8)

func reveal_seconds() -> float: return 4.5

func reveal_start() -> void:
	var tile = _tile(correct)
	main.feedback(main.Tier.MEDIUM, Toon.center(tile), Toon.ANSWER[correct])
	Sfx.play("coin")
	for p in Party.online():
		var a = answers.get(p.pid)
		if a != null and a[0] == correct:
			p.streak += 1
			var pts: int = 400 + int(600.0 * max(0.0, LIMIT - a[1]) / LIMIT) / 10 * 10 + 100 * (p.streak - 1)
			p.score += pts; gained[p.pid] = pts
			main.floater("+%d" % pts, _podium(Party.online().find(p)) + Vector2(0, -190), p.color)
			Party.send(p, Party.result(0, "Benar! +%d" % pts, ("Beruntun x%d" % p.streak) if p.streak > 1 else "Skor %d" % p.score, 120))
		else:
			p.streak = 0
			Party.send(p, Party.result(0, "Waktu habis" if a == null else "Salah", "Jawaban: " + opts[correct]))

func _tile(i: int) -> Rect2:
	return Rect2(180 + (i % 2) * 800, 300 + (i / 2) * 150, 760, 130)

func _podium(i: int) -> Vector2:
	var n: int = max(1, Party.online().size())
	return Vector2(960 + (i - (n - 1) / 2.0) * min(220.0, 1700.0 / n), 880)

func draw_stage() -> void:
	# stage: curtains, floor, sweeping spotlights
	draw_rect(Rect2(0, 0, 1920, 1080), Color("2a0f3d"))
	for i in 16:
		var x = i * 128.0
		draw_rect(Rect2(x, 0, 64, 760), Color("7f1d1d"))
		draw_rect(Rect2(x + 64, 0, 64, 760), Color("991b1b"))
	draw_colored_polygon(PoolVector2Array([Vector2(0, 760), Vector2(1920, 760), Vector2(1920, 1080), Vector2(0, 1080)]), Color("3b2412"))
	for i in 3:
		var sx = 300 + i * 660 + sin(t * 0.7 + i * 2) * 200
		draw_colored_polygon(PoolVector2Array([Vector2(300 + i * 660, -10), Vector2(sx - 160, 1000), Vector2(sx + 160, 1000)]), Color(1, 1, 0.8, 0.07))
	# question board
	Toon.panel(self, Rect2(160, 130, 1600, 140), Color("1e1b4b"), 40, 8, 10)
	Toon.text(self, q[0] if q else "", Vector2(960, 222), 58, Color.white, 0, 10)
	# answer tiles
	var rev = state == S.REVEAL
	for i in 4:
		var r = _tile(i)
		var dim = rev and i != correct
		if rev and i == correct: r = r.grow(8 + 4 * sin(t * 8))
		var col: Color = Color("334155") if dim else Toon.ANSWER[i]
		if state == S.PLAY or rev:
			Toon.panel(self, r, col, 30, 7, 8)
			_shape(i, r.position + Vector2(65, 65), Color.white if not dim else Color("64748b"))
			Toon.text(self, opts[i], Vector2(Toon.center(r).x + 30, Toon.center(r).y + 17), 48, Color.white if not dim else Color("94a3b8"), 0, 8)
			if rev:
				var k = 0
				for p in Party.online():
					var a = answers.get(p.pid)
					if a != null and a[0] == i:
						Toon.buddy(self, Vector2(r.end.x - 40 - k * 50, r.position.y + 8), 20, p.color, t)
						k += 1
	# timer ring
	if state == S.PLAY:
		var left = max(0.0, LIMIT - state_t)
		var c = Vector2(1830, 200)
		draw_circle(c, 60, Toon.INK)
		draw_arc(c, 50, -PI / 2, -PI / 2 + TAU * left / LIMIT, 48, Color("f43f5e") if left < 3 else Color("facc15"), 14, true)
		Toon.text(self, str(iceil(left)), c + Vector2(0, 16), 44, Color.white, 0)
	# podiums
	var on = Party.online()
	for i in on.size():
		var p = on[i]
		var pos = _podium(i)
		var answered = answers.has(p.pid)
		Toon.panel(self, Rect2(pos.x - 85, pos.y - 10, 170, 110), p.color.darkened(0.35), 16, 6, 0)
		var mood = 0
		var squash = 1.0
		if rev:
			var ok = answers.get(p.pid) != null and answers[p.pid][0] == correct
			mood = 0 if ok else 2
			squash = 1.0 + (0.12 * sin(t * 10) if ok else 0.0)
		elif answered:
			mood = 3
		Toon.buddy(self, pos + Vector2(0, -78 - (abs(sin(t * 6)) * 16 if rev and mood == 0 else 0.0)), 56, p.color, t, squash, Vector2(0, -1), mood, i)
		Toon.text(self, p.name.left(9), pos + Vector2(0, 50), 28, Color.white, 0, 6)
		if answered and not rev:
			Toon.panel(self, Rect2(pos.x + 30, pos.y - 170, 56, 56), Color("22c55e"), 28, 5, 0)
			draw_polyline(PoolVector2Array([pos + Vector2(44, -142), pos + Vector2(55, -130), pos + Vector2(74, -154)]), Color.white, 7, true)

func _shape(i: int, c: Vector2, col: Color) -> void:
	match i:
		0:
			draw_colored_polygon(PoolVector2Array([c + Vector2(0, -30), c + Vector2(30, 24), c + Vector2(-30, 24)]), col)
		1:
			draw_colored_polygon(PoolVector2Array([c + Vector2(0, -32), c + Vector2(30, 0), c + Vector2(0, 32), c + Vector2(-30, 0)]), col)
		2:
			draw_circle(c, 28, col)
		3:
			draw_rect(Rect2(c - Vector2(26, 26), Vector2(52, 52)), col)


static func iclamp(v, a, b): return int(clamp(v, a, b))
static func iceil(v): return int(ceil(v))

# ------------------------------------------------------------------ AI
var _bot_at = {}
func bot_think(p) -> Array:
	if answers.has(p.pid): return []
	if not _bot_at.has(p.pid) or _bot_at[p.pid][0] != round_no: _bot_at[p.pid] = [round_no, rand_range(2.0, 7.0)]
	if state_t < _bot_at[p.pid][1]: return []
	var pick = correct if randf() < 0.6 else randi() % opts.size()
	return [{"t": "choice", "i": pick}]
