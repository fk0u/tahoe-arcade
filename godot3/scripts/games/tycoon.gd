extends "res://scripts/games/party_game.gd"
## Juragan Dunia: a property game round a board of world cities. Roll, move, buy the city you land on (or not),
## pay rent on rivals' cities, build up your own (3 levels), draw Kesempatan cards, pay tax. Owning a whole country
## doubles its rent. Bankrupt players drop out. Ends when one player is left, or after 14 rounds: the richest wins
## (+8, then +5 / +3 / +1). Every choice has a 15 s timer, so nobody can stall.

const START_CASH = 1500
const PASS_GO = 200
const LIMIT_ROUNDS = 14
const CHOICE_TIME = 15.0
# kind: go, city, chance, tax, air (airport: roll again), rest
const TILES = [
	{"k": "go", "n": "START"},
	{"k": "city", "n": "Jakarta", "g": "Indonesia", "p": 120}, {"k": "city", "n": "Bali", "g": "Indonesia", "p": 140},
	{"k": "chance", "n": "Kesempatan"},
	{"k": "city", "n": "Kuala Lumpur", "g": "Malaysia", "p": 160}, {"k": "city", "n": "Penang", "g": "Malaysia", "p": 160},
	{"k": "air", "n": "Bandara"},
	{"k": "city", "n": "Singapura", "g": "Singapura", "p": 200}, {"k": "city", "n": "Sentosa", "g": "Singapura", "p": 220},
	{"k": "tax", "n": "Pajak", "p": 100},
	{"k": "city", "n": "Bangkok", "g": "Thailand", "p": 220}, {"k": "city", "n": "Phuket", "g": "Thailand", "p": 240},
	{"k": "chance", "n": "Kesempatan"},
	{"k": "city", "n": "Tokyo", "g": "Jepang", "p": 260}, {"k": "rest", "n": "Istirahat"},
	{"k": "city", "n": "Sydney", "g": "Australia", "p": 280}, {"k": "city", "n": "Melbourne", "g": "Australia", "p": 280},
	{"k": "chance", "n": "Kesempatan"},
	{"k": "city", "n": "Paris", "g": "Eropa", "p": 300}, {"k": "city", "n": "London", "g": "Eropa", "p": 320},
	{"k": "air", "n": "Bandara"},
	{"k": "city", "n": "Miami", "g": "Amerika", "p": 320}, {"k": "city", "n": "Los Angeles", "g": "Amerika", "p": 340},
	{"k": "tax", "n": "Pajak Mewah", "p": 150},
	{"k": "city", "n": "New York", "g": "Amerika", "p": 380},
	{"k": "chance", "n": "Kesempatan"},
	{"k": "city", "n": "Dubai", "g": "Timur Tengah", "p": 400}, {"k": "city", "n": "Mekkah", "g": "Timur Tengah", "p": 360},
]
const GROUP_COL = {"Indonesia": Color("ef4444"), "Malaysia": Color("f59e0b"), "Singapura": Color("ec4899"), "Thailand": Color("a855f7"),
	"Jepang": Color("f43f5e"), "Australia": Color("06b6d4"), "Eropa": Color("3b82f6"), "Amerika": Color("22c55e"), "Timur Tengah": Color("eab308")}
const CHANCE = [["Menang lomba masak", 150], ["Bayar tiket konser", -80], ["Bonus kerja lembur", 100], ["Dompet ketinggalan di taksi", -60],
	["Jual barang bekas", 50], ["Servis mobil", -100], ["Hadiah undian", 200], ["Traktir teman sekampung", -120]]

var owners = []        # tile -> Player or null
var level = []        # tile -> 0..3
var cash = {}         # pid -> money
var pos = {}          # pid -> tile
var out = {}          # pid -> bankrupt
var order = []
var turn = 0
var phase = "roll"    # roll | rolling | moving | buy | done
var phase_t = 0.0
var dice = [1, 1]
var steps_left = 0
var hop_t = 0.0
var laps = 0
var log_line = ""
var log_t = 0.0

func get_id() -> String: return "tycoon"
func round_label() -> String: return "Siapkan modal"

func setup() -> void:
	hud = false; title = "Juragan Dunia"; accent = Color("22c55e"); rounds = 1
	how_to = "Lempar dadu, beli kota-kota dunia, tarik sewa. Jadilah juragan terkaya!"

func round_start() -> void:
	owners = []; level = []
	for _i in TILES.size():
		owners.append(null); level.append(0)
	order = Party.online()
	cash.clear(); pos.clear(); out.clear()
	for p in order:
		cash[p.pid] = START_CASH; pos[p.pid] = 0; out[p.pid] = false
	turn = 0; phase = "roll"; phase_t = 0.0; laps = 0

func play_start() -> void:
	_layouts()

func current():
	return order[turn] if order.size() > 0 else null

func player_changed() -> void:
	for p in order:
		if not p.online and not out[p.pid]: _bankrupt(p, "keluar")

func rent(i: int) -> int:
	var t = TILES[i]
	var base = int(t.p * 0.12)
	var r = base * [1, 3, 6, 10][level[i]]
	# the whole country owned by one player doubles the rent of its unbuilt cities
	var all_mine = true
	for k in TILES.size():
		if TILES[k].k == "city" and TILES[k].g == t.g and owners[k] != owners[i]: all_mine = false
	if all_mine and level[i] == 0: r *= 2
	return r

func msg(p, d: Dictionary) -> void:
	if state != S.PLAY or current() != p or d.get("t") != "choice": return
	var i = int(d.get("i", 0))
	match phase:
		"roll":
			_roll()
		"buy":
			var tile = pos[p.pid]
			if i == 0: _buy_or_build(p, tile)
			_end_turn()

func _roll() -> void:
	dice = [1 + randi() % 6, 1 + randi() % 6]
	phase = "rolling"; phase_t = 0.0
	Sfx.play("tick", 0.8)
	Party.send(current(), Party.wait("Dadu bergulir...", ""))

func play_tick(dt: float) -> void:
	phase_t += dt
	log_t -= dt
	var p = current()
	if p == null: return
	match phase:
		"rolling":
			if phase_t > 0.9:
				steps_left = dice[0] + dice[1]
				phase = "moving"; hop_t = 0.0
				_log("%s dapat %d" % [p.name, steps_left])
		"moving":
			hop_t += dt
			if hop_t > 0.22:
				hop_t = 0.0
				pos[p.pid] = (pos[p.pid] + 1) % TILES.size()
				Sfx.play("blip", 1.0 + steps_left * 0.03)
				if pos[p.pid] == 0:
					cash[p.pid] += PASS_GO
					main.floater("+%d" % PASS_GO, _tile_pos(0) + Vector2(0, -60), Color("22c55e"), 44)
				steps_left -= 1
				if steps_left <= 0: _land(p)
		"roll", "buy":
			if phase_t > CHOICE_TIME:   # timer: roll for them / skip buying
				if phase == "roll": _roll()
				else: _end_turn()
		"done":
			if phase_t > 1.2: _next_player()

func _land(p) -> void:
	var i = pos[p.pid]
	var t = TILES[i]
	main.fx.burst(_tile_pos(i), p.color, 8, 220, 8)
	match t.k:
		"city":
			var o = owners[i]
			if o == null:
				if cash[p.pid] >= t.p:
					_offer(p, i, "Beli %s seharga %d?" % [t.n, t.p], ["Beli (%d)" % t.p, "Lewati"])
					return
				_log("%s tak cukup uang untuk %s" % [p.name, t.n])
			elif o == p:
				var cost = int(t.p * 0.6)
				if level[i] < 3 and cash[p.pid] >= cost:
					_offer(p, i, "Bangun %s ke tingkat %d?" % [t.n, level[i] + 1], ["Bangun (%d)" % cost, "Nanti"])
					return
			else:
				var r = rent(i)
				_pay(p, o, r)
				_log("%s bayar sewa %d ke %s" % [p.name, r, o.name])
		"chance":
			var c = CHANCE[randi() % CHANCE.size()]
			cash[p.pid] += c[1]
			_log("Kesempatan: %s (%s%d)" % [c[0], "+" if c[1] > 0 else "", c[1]])
			main.floater(("+%d" if c[1] > 0 else "%d") % c[1], _tile_pos(i) + Vector2(0, -60), Color("22c55e") if c[1] > 0 else Color("ef4444"), 48)
			if cash[p.pid] < 0: _bankrupt(p, "bangkrut")
		"tax":
			_pay(p, null, t.p)
			_log("%s bayar %s %d" % [p.name, t.n, t.p])
		"air":
			_log("%s di bandara: lempar lagi!" % p.name)
			phase = "roll"; phase_t = 0.0
			_layouts()
			return
	_end_turn()

func _offer(p, _i: int, q: String, opts: Array) -> void:
	phase = "buy"; phase_t = 0.0
	Party.send(p, {"v": "choices", "q": q, "options": opts})

func _buy_or_build(p, i: int) -> void:
	var t = TILES[i]
	if owners[i] == null and cash[p.pid] >= t.p:
		cash[p.pid] -= t.p; owners[i] = p
		_log("%s membeli %s!" % [p.name, t.n])
		Sfx.play("win"); main.feedback(main.Tier.MEDIUM, _tile_pos(i), p.color)
	elif owners[i] == p and level[i] < 3 and cash[p.pid] >= int(t.p * 0.6):
		cash[p.pid] -= int(t.p * 0.6); level[i] += 1
		_log("%s membangun %s tingkat %d" % [p.name, t.n, level[i]])
		Sfx.play("ok"); main.feedback(main.Tier.SMALL, _tile_pos(i), p.color)

func _pay(p, to, amount: int) -> void:
	var paid = min(amount, max(0, cash[p.pid]))
	cash[p.pid] -= amount
	if to: cash[to.pid] += paid
	main.floater("-%d" % amount, _tile_pos(pos[p.pid]) + Vector2(0, -60), Color("ef4444"), 48)
	if cash[p.pid] < 0: _bankrupt(p, "bangkrut")

func _bankrupt(p, why: String) -> void:
	out[p.pid] = true
	for i in TILES.size():
		if owners[i] == p:
			owners[i] = null; level[i] = 0
	_log("%s %s!" % [p.name, why])
	main.feedback(main.Tier.LARGE, Vector2(960, 540), p.color)
	Party.send(p, Party.wait("Kamu bangkrut", "Tonton sampai selesai"))
	var alive = 0
	for q in order:
		if not out[q.pid]: alive += 1
	if alive <= 1: set_state(S.REVEAL)

func _end_turn() -> void:
	phase = "done"; phase_t = 0.0
	_layouts()

func _next_player() -> void:
	if state != S.PLAY: return
	for _k in order.size():
		turn = (turn + 1) % order.size()
		if turn == 0: laps += 1
		if not out[current().pid]: break
	if laps >= LIMIT_ROUNDS:
		set_state(S.REVEAL)
		return
	phase = "roll"; phase_t = 0.0
	_layouts()

func _log(s: String) -> void:
	log_line = s; log_t = 3.0

func _layouts() -> void:
	var cur = current()
	for p in order:
		if out[p.pid]: continue
		if p == cur and phase == "roll":
			Party.send(p, {"v": "choices", "q": "Giliranmu! Uang %d" % cash[p.pid], "options": ["Lempar Dadu"]})
		elif p != cur:
			Party.send(p, Party.wait("Giliran %s" % (cur.name if cur else "-"), "Uangmu %d" % cash[p.pid]))

func worth(p) -> int:
	var w = cash[p.pid]
	for i in TILES.size():
		if owners[i] == p: w += TILES[i].p + level[i] * int(TILES[i].p * 0.6)
	return w

class ByWorth:
	var g
	func cmp(a, b): return g.worth(a) > g.worth(b)

func reveal_start() -> void:
	var r = order.duplicate()
	var s = ByWorth.new(); s.g = self
	r.sort_custom(s, "cmp")
	var pts = [8, 5, 3, 1]
	for i in r.size():
		var gain = pts[i] if i < pts.size() and not (out[r[i].pid] and i > 0) else 0
		r[i].score += gain
		Party.send(r[i], Party.result(i + 1, "Juragan terkaya!" if i == 0 else "Peringkat %d" % (i + 1), "Kekayaan %d  ·  +%d poin" % [worth(r[i]), gain], 300 if i == 0 else 0))
	if r.size() > 0:
		r[0].emote = "dance"; r[0].emote_until = OS.get_ticks_msec() + 3000
	Sfx.play("win")
func reveal_seconds() -> float: return 5.0

# ------------------------------------------------------------------ AI
func bot_think(p) -> Array:
	if current() != p or phase_t < 1.0: return []
	if phase == "roll": return [{"t": "choice", "i": 0}]
	if phase == "buy":
		var i = pos[p.pid]
		var cost = TILES[i].p if owners[i] == null else int(TILES[i].p * 0.6)
		return [{"t": "choice", "i": 0 if cash[p.pid] - cost > 250 else 1}]
	return []

# ------------------------------------------------------------------ drawing
## The board is a ring of tiles round the screen edge (8 across the top and bottom, 6 down each side).
func _tile_rect(i: int) -> Rect2:
	var w = 200.0; var h = 130.0
	var x0 = 160.0; var y0 = 10.0
	var cell = Vector2(i, 0)                       # top, left to right
	if i >= 22: cell = Vector2(0, 28 - i)          # left side, going up
	elif i >= 14: cell = Vector2(21 - i, 7)        # bottom, right to left
	elif i >= 8: cell = Vector2(7, i - 7)          # right side, going down
	return Rect2(x0 + cell.x * w, y0 + cell.y * h, w, h)

func _tile_pos(i: int) -> Vector2:
	return Toon.center(_tile_rect(i))

func draw_stage() -> void:
	draw_rect(Rect2(0, 0, 1920, 1080), Color("0f172a"))
	# centre: title, dice, log and the money board
	var inner = Rect2(372, 152, 1176, 756)
	Toon.panel(self, inner, Color("14532d"), 30, 8, 0)
	Toon.text(self, "JURAGAN DUNIA", Vector2(960, 240), 64, Color("facc15"), 0, 12)
	for k in 2:
		var dc = Vector2(880 + k * 160, 420)
		var v = dice[k] if phase != "rolling" else 1 + int(t * 20 + k * 3) % 6
		var rot = sin(t * 30 + k) * 0.4 if phase == "rolling" else 0.0
		draw_set_transform(dc, rot, Vector2.ONE)
		Toon.panel(self, Rect2(-50, -50, 100, 100), Color.white, 20, 6, 6)
		for pip in _pips(v): draw_circle(pip * 26, 10, Toon.INK)
		draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)
	if log_t > 0: Toon.text(self, log_line, Vector2(960, 640), 32, Color.white, 0, 8)
	Toon.text(self, "Ronde %d/%d" % [min(laps + 1, LIMIT_ROUNDS), LIMIT_ROUNDS], Vector2(960, 600), 26, Color("bbf7d0"), 0)
	var x = 420.0
	for p in order:
		var col = Color("334155") if out[p.pid] else (Color("1e293b") if p != current() else Color("475569"))
		Toon.panel(self, Rect2(x, 760, 260, 100), col, 20, 5, 0)
		Toon.buddy(self, Vector2(x + 44, 780), 26, p.color, t)
		Toon.text(self, p.name.left(9), Vector2(x + 84, 800), 24, Color.white, -1)
		Toon.text(self, "BANGKRUT" if out[p.pid] else "%d" % cash[p.pid], Vector2(x + 84, 840), 30, Color("facc15") if not out[p.pid] else Color("94a3b8"), -1, 6)
		x += 280
		if x > 1300: break
	# tiles
	for i in TILES.size():
		var r = _tile_rect(i).grow(-5)
		var tl = TILES[i]
		var col = Color("e2e8f0")
		if tl.k == "chance": col = Color("fde68a")
		elif tl.k == "tax": col = Color("fecaca")
		elif tl.k == "go": col = Color("bbf7d0")
		elif tl.k == "air" or tl.k == "rest": col = Color("bae6fd")
		Toon.panel(self, r, col, 14, 4, 0)
		if tl.k == "city":
			draw_rect(Rect2(r.position + Vector2(4, 4), Vector2(r.size.x - 8, 30)), GROUP_COL[tl.g])
			Toon.text(self, tl.g, r.position + Vector2(r.size.x / 2, 26), 16, Color.white, 0)
			if owners[i]: draw_rect(Rect2(r.position.x + 4, r.end.y - 14, r.size.x - 8, 10), owners[i].color)
			for k in level[i]: _house(r.position + Vector2(20 + k * 28, r.end.y - 34), owners[i].color if owners[i] else Color.gray)
			Toon.text(self, "%d" % tl.p, Vector2(r.end.x - 12, r.end.y - 22), 18, Color("475569"), 1)
		Toon.text(self, tl.n, Toon.center(r) + Vector2(0, 14 if tl.k == "city" else 8), 22 if tl.n.length() < 11 else 18, Toon.INK, 0)
	# tokens: each player's buddy on their tile, hopping while moving
	for k in order.size():
		var p = order[k]
		if out[p.pid]: continue
		var c = _tile_pos(pos[p.pid]) + Vector2(-60 + (k % 4) * 30, 44 + (k / 4) * 22)
		var hop = 0.0
		if p == current() and phase == "moving": hop = sin(hop_t / 0.22 * PI) * 30
		Toon.buddy(self, c + Vector2(0, -hop - 10), 18, p.color, t, 1.0, Vector2.ZERO, 0, k)
	if state == S.PLAY and current():
		var cur = current()
		var timer = 1.0 - phase_t / CHOICE_TIME if phase in ["roll", "buy"] else 1.0
		Toon.text(self, "Giliran %s" % cur.name, Vector2(960, 360), 34, Color.white, 0, 8)
		if phase in ["roll", "buy"]: draw_arc(Vector2(960, 420), 120, -PI / 2, -PI / 2 + TAU * timer, 40, Color("facc15"), 6, true)

func _house(p: Vector2, col: Color) -> void:
	var pts = PoolVector2Array([p + Vector2(-10, 10), p + Vector2(10, 10), p + Vector2(10, -2), p + Vector2(0, -12), p + Vector2(-10, -2)])
	draw_colored_polygon(pts, col)
	draw_polyline(Toon.closed(pts), Toon.INK, 3, true)

func _pips(v: int) -> Array:
	match v:
		1: return [Vector2.ZERO]
		2: return [Vector2(-1, -1), Vector2(1, 1)]
		3: return [Vector2(-1, -1), Vector2.ZERO, Vector2(1, 1)]
		4: return [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]
		5: return [Vector2(-1, -1), Vector2(1, -1), Vector2.ZERO, Vector2(-1, 1), Vector2(1, 1)]
	return [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 0), Vector2(1, 0), Vector2(-1, 1), Vector2(1, 1)]
