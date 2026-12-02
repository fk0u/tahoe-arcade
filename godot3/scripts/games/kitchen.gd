extends "res://scripts/games/arena.gd"
## Dapur Masak: a busy kitchen. Orders hang over the serving hatch, each with a timer. Walk to a crate and press
## AMBIL to put that ingredient on your plate; meat and eggs must go on a stove first (AMBIL to drop them, wait,
## AMBIL again when they are done, before they burn). Bring a plate that matches an order to the hatch and press
## AMBIL to serve. The bin empties your plate. 120 seconds; points per dish served (+1 each in the party score,
## +3 for the best chef).

const ITEM = {
	"roti": {"name": "Roti", "col": Color("d97706")},
	"daging": {"name": "Daging", "col": Color("b91c1c"), "cook": true},
	"selada": {"name": "Selada", "col": Color("16a34a")},
	"tomat": {"name": "Tomat", "col": Color("ef4444")},
	"nasi": {"name": "Nasi", "col": Color("f8fafc")},
	"telur": {"name": "Telur", "col": Color("fde047"), "cook": true},
}
const RECIPES = [
	{"name": "Burger", "need": ["roti", "daging+", "selada"], "pts": 3},
	{"name": "Nasi Telur", "need": ["nasi", "telur+"], "pts": 2},
	{"name": "Salad", "need": ["selada", "tomat"], "pts": 1},
	{"name": "Nasi Daging", "need": ["nasi", "daging+"], "pts": 2},
]
const COOK_TIME = 3.5
const BURN_TIME = 9.0
var stations = []    # {kind: crate/stove/hatch/bin, pos, item, t}
var plates = {}      # pid -> [items], cooked items end in "+"
var orders = []      # {r, t, max}
var served = {}      # pid -> dishes
var order_t = 0.0

func get_id() -> String: return "kitchen"

func setup() -> void:
	title = "Dapur Masak"; accent = Color("f97316"); rounds = 1
	how_to = "AMBIL bahan, masak daging dan telur di kompor, antar pesanan ke loket!"
	field = Rect2(160, 200, 1400, 760)

func round_start() -> void:
	spawn_ring(220)
	plates.clear(); served.clear(); orders.clear()
	for b in bodies.values():
		plates[b.p.pid] = []; served[b.p.pid] = 0
	stations = []
	var kinds = ["roti", "daging", "selada", "tomat", "nasi", "telur"]
	for i in kinds.size():
		stations.append({"kind": "crate", "pos": Vector2(field.position.x + 120 + i * 236, field.position.y + 30), "item": kinds[i], "t": 0.0})
	for i in 3:
		stations.append({"kind": "stove", "pos": Vector2(field.position.x + 30, field.position.y + 300 + i * 160), "item": "", "t": 0.0, "by": null})
	stations.append({"kind": "hatch", "pos": Vector2(field.end.x - 30, Toon.center(field).y), "item": "", "t": 0.0})
	stations.append({"kind": "bin", "pos": Vector2(field.end.x - 120, field.end.y - 40), "item": "", "t": 0.0})
	for _i in 2: orders.append({"r": randi() % RECIPES.size(), "t": 0.0, "max": 55.0})
	order_t = 6.0
	map_name = ""

func play_start() -> void:
	Party.send_all({"v": "pad", "buttons": [{"id": "a", "label": "AMBIL"}]})

func _near(b, kind := ""):
	var best = null
	for s in stations:
		if kind != "" and s.kind != kind: continue
		if s.pos.distance_to(b.pos) < 130 and (best == null or s.pos.distance_to(b.pos) < best.pos.distance_to(b.pos)): best = s
	return best

func action(b, id: String) -> void:
	if id != "a" or b.cd > 0: return
	b.cd = 0.25; b.act = 0.15
	var s = _near(b)
	if s == null: return
	var plate: Array = plates[b.p.pid]
	match s.kind:
		"crate":
			if plate.size() >= 3:
				_say(b, "Piring penuh")
				return
			if ITEM[s.item].get("cook", false):
				if not _try_stove_drop(b, s.item): _say(b, "Semua kompor terpakai")
				return
			plate.append(s.item)
			Sfx.play("blip", 1.4)
		"stove":
			if s.item == "":
				_say(b, "Ambil daging/telur dari peti dulu")
				return
			if s.t >= COOK_TIME:
				if plate.size() >= 3:
					_say(b, "Piring penuh")
					return
				plate.append(s.item + ("+" if s.t < BURN_TIME else "!"))
				s.item = ""; s.t = 0.0
				Sfx.play("ok", 1.3)
		"hatch":
			_serve(b)
		"bin":
			plate.clear()
			Sfx.play("tick", 0.8)

## Raw meat/eggs go straight onto the nearest free stove you are next to (the crate and the stove are close).
func _try_stove_drop(b, item: String) -> bool:
	var best = null
	for s in stations:
		if s.kind == "stove" and s.item == "" and (best == null or s.pos.distance_to(b.pos) < best.pos.distance_to(b.pos)): best = s
	if best == null: return false
	best.item = item; best.t = 0.0; best.by = b.p
	main.floater(ITEM[item].name + " dimasak", best.pos + Vector2(0, -70), Color.white, 32)
	Sfx.play("whoosh", 0.9)
	return true

func _say(b, s: String) -> void:
	main.floater(s, b.pos + Vector2(0, -110), Color.white, 30)
	Sfx.play("error")

func _serve(b) -> void:
	var plate: Array = plates[b.p.pid]
	for k in orders.size():
		var need = RECIPES[orders[k].r].need.duplicate()
		var have = plate.duplicate()
		need.sort(); have.sort()
		if need == have:
			var r = RECIPES[orders[k].r]
			served[b.p.pid] += r.pts
			b.p.score += 1
			orders.remove(k)
			plate.clear()
			main.feedback(main.Tier.MEDIUM, b.pos, Color("facc15"))
			main.floater("%s +%d" % [r.name, r.pts], b.pos + Vector2(0, -110), Color("facc15"), 44)
			Sfx.play("win")
			return
	_say(b, "Tidak ada pesanan itu")

func play_tick(dt: float) -> void:
	step_bodies(dt)
	for b in alive_bodies():
		for s in stations: _block(b, s)
	for s in stations:
		if s.kind == "stove" and s.item != "":
			s.t += dt
			if s.t > BURN_TIME and randf() < 0.3: main.fx.burst(s.pos + Vector2(0, -30), Color(0.2, 0.2, 0.2, 0.7), 1, 60, 10)
	order_t -= dt
	if order_t <= 0 and orders.size() < 4:
		order_t = 9.0
		var r = randi() % RECIPES.size()
		orders.append({"r": r, "t": 0.0, "max": 40.0 + RECIPES[r].need.size() * 6})
	for k in range(orders.size() - 1, -1, -1):
		orders[k].t += dt
		if orders[k].t > orders[k].max:
			main.floater("Pesanan %s batal" % RECIPES[orders[k].r].name, Vector2(860, 150), Color("ef4444"), 36)
			orders.remove(k)
	if state_t > 120: set_state(S.REVEAL)

func _block(b, s) -> void:
	var d: Vector2 = b.pos - s.pos
	if d.length() < BR + 46 and d.length() > 0.01:
		b.pos = s.pos + d.normalized() * (BR + 46)

func reveal_start() -> void:
	var best = -1
	for pid in served: best = max(best, served[pid])
	for b in bodies.values():
		var top = served[b.p.pid] == best and best > 0
		if top:
			b.p.score += 3
			b.p.emote = "dance"; b.p.emote_until = OS.get_ticks_msec() + 3000
		Party.send(b.p, Party.result(1 if top else 0, "Koki terbaik!" if top else "Dapur tutup", "%d poin masakan" % served[b.p.pid], 300 if top else 0))
	Sfx.play("win")

# AI: pick the first order, gather what it needs (cooking first), then serve
func bot_think(p) -> Array:
	var b = bodies.get(p.pid)
	if b == null or orders.empty(): return []
	var plate: Array = plates[p.pid]
	var need = RECIPES[orders[posmod(int(p.joined_at), orders.size())].r].need.duplicate()
	for it in plate: need.erase(it)
	var goal = null
	if plate.has("daging!") or plate.has("telur!") or plate.size() >= 3 and need.size() > 0:
		goal = _find("bin", "")
	elif need.empty():
		goal = _find("hatch", "")
	else:
		var want: String = need[0]
		if want.ends_with("+"):
			# cook your own: wait at the stove you filled, or fill a free one
			var raw = want.trim_suffix("+")
			goal = null
			for s in stations:
				if s.kind == "stove" and s.item == raw and s.by == p: goal = s
			if goal == null:
				for s in stations:
					if s.kind == "stove" and s.item == raw and s.t >= COOK_TIME and s.t < BURN_TIME: goal = s
			if goal == null: goal = _find("crate", raw)
		else:
			goal = _find("crate", want)
	if goal == null: return []
	var d: Vector2 = goal.pos - b.pos
	var v = d.normalized() * clamp(d.length() / 100.0, 0.0, 1.0)
	var out = [{"t": "stick", "x": v.x, "y": v.y}]
	if d.length() < 125 and b.cd <= 0 and randf() < 0.5: out.append({"t": "btn", "id": "a", "down": true})
	return out

func _find(kind: String, item: String):
	for s in stations:
		if s.kind == kind and (item == "" or s.item == item): return s
	return null

## The floor never changes: drawn once into the static backdrop layer.
func draw_back(ci: CanvasItem) -> void:
	ci.draw_rect(Rect2(0, 0, 1920, 1080), Color("431407"))
	ci.draw_rect(field, Color("fef3c7"))
	var cw = 70.0
	for r in int(field.size.y / cw) + 1:
		for c in int(field.size.x / cw) + 1:
			if (r + c) % 2 == 0: ci.draw_rect(Rect2(field.position + Vector2(c, r) * cw, Vector2(cw, cw)).clip(field), Color("fde68a"))
	ci.draw_rect(field, Toon.INK, false, 10)

func draw_stage() -> void:
	for s in stations:
		match s.kind:
			"crate":
				Toon.panel(self, Rect2(s.pos - Vector2(56, 40), Vector2(112, 80)), Color("92400e"), 12, 5, 6)
				draw_circle(s.pos + Vector2(0, -4), 24, ITEM[s.item].col)
				Toon.text(self, ITEM[s.item].name, s.pos + Vector2(0, 62), 22, Color.white, 0, 6)
			"stove":
				Toon.panel(self, Rect2(s.pos - Vector2(46, 56), Vector2(92, 112)), Color("374151"), 12, 5, 6)
				draw_circle(s.pos, 32, Color("111827"))
				if s.item != "":
					var k = min(1.0, s.t / COOK_TIME)
					var col: Color = ITEM[s.item].col.darkened(0.5 * k) if s.t < BURN_TIME else Color("1c1917")
					draw_circle(s.pos, 22, col)
					draw_arc(s.pos, 42, -PI / 2, -PI / 2 + TAU * k, 24, Color("22c55e") if s.t < BURN_TIME else Color("ef4444"), 6, true)
					if s.t >= COOK_TIME and s.t < BURN_TIME: Toon.text(self, "MATANG", s.pos + Vector2(0, -60), 22, Color("22c55e"), 0, 6)
					elif s.t >= BURN_TIME: Toon.text(self, "GOSONG", s.pos + Vector2(0, -60), 22, Color("ef4444"), 0, 6)
				else:
					Toon.text(self, "Kompor", s.pos + Vector2(0, 76), 20, Color.white, 0, 6)
			"hatch":
				Toon.panel(self, Rect2(s.pos - Vector2(40, 110), Vector2(80, 220)), Color("16a34a"), 12, 5, 6)
				Toon.text(self, "LOKET", s.pos + Vector2(0, 8), 22, Color.white, 0, 6)
			"bin":
				Toon.panel(self, Rect2(s.pos - Vector2(34, 40), Vector2(68, 80)), Color("475569"), 14, 5, 4)
				Toon.text(self, "Buang", s.pos + Vector2(0, 62), 20, Color.white, 0, 6)
	for b in draw_order():
		draw_body(b, b.face * BR * 1.2 if b.act > 0 else b.face * BR * 0.8)
		# the plate held up in front, with what is on it
		var pp = b.pos + Vector2(0, -BR * 0.5) + b.face * BR * 1.1
		Toon.oval(self, pp, 30, 14, Color.white)
		var plate: Array = plates.get(b.p.pid, [])
		for k in plate.size():
			var it: String = plate[k]
			var base = it.trim_suffix("+").trim_suffix("!")
			var col: Color = ITEM[base].col if not it.ends_with("!") else Color("1c1917")
			if it.ends_with("+"): col = col.darkened(0.35)
			draw_circle(pp + Vector2(-14 + k * 14, -4 - k * 3), 11, col)
	# order tickets over the hatch
	var x = field.end.x + 70.0
	for k in orders.size():
		var o = orders[k]
		var r = RECIPES[o.r]
		var y = 220.0 + k * 150
		var left = 1.0 - o.t / o.max
		Toon.panel(self, Rect2(x - 60, y, 280, 130), Color("fff7ed"), 14, 5, 4)
		Toon.text(self, "%s  +%d" % [r.name, r.pts], Vector2(x - 40, y + 36), 24, Toon.INK, -1)
		for n in r.need.size():
			var it: String = r.need[n]
			draw_circle(Vector2(x - 20 + n * 46, y + 70), 16, ITEM[it.trim_suffix("+")].col.darkened(0.35 if it.ends_with("+") else 0.0))
			if it.ends_with("+"): Toon.text(self, "~", Vector2(x - 20 + n * 46, y + 104), 20, Color("ea580c"), 0)
		draw_rect(Rect2(x - 46, y + 112, 252 * left, 8), Color("22c55e") if left > 0.3 else Color("ef4444"))
	# chef scores
	var sx = 180.0
	for b in bodies.values():
		Toon.text(self, "%s %d" % [b.p.name.left(7), served.get(b.p.pid, 0)], Vector2(sx, 140), 24, Color.white, -1, 6)
		draw_circle(Vector2(sx - 16, 132), 9, b.p.color)
		sx += 200
	if state == S.PLAY: Toon.text(self, "%d" % max(0, 120 - int(state_t)), Vector2(1500, 140), 36, Color.white, 0, 8)
