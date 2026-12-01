extends "res://scripts/games/party_game.gd"
## Reli Mini: top-down micro cars on a dirt circuit. Point the stick where you want to go: the car steers toward
## it and the push is the throttle. Grip is low, so the tail slides out in corners (drift) and grass slows you
## down. Three laps; places score 5, 3, 2, 1. Cars bump each other.

const LAPS = 3
const TRACK_W = 170.0
const CAR_R = 30.0
var path = PoolVector2Array()   # centre line, closed
var cars = {}                   # pid -> car
var order = []                  # finished players in order
var skid = []                   # [pos, age]
var lens = []                   # cumulative length at each path point
var total = 0.0
const TRACKS = [
	{"name": "Sirkuit Sentul", "grass": Color("4d7c0f"), "dirt": Color("c8a879"), "pts": [Vector2(420, 300), Vector2(1000, 260), Vector2(1500, 300), Vector2(1720, 520), Vector2(1560, 820), Vector2(1200, 880), Vector2(1000, 650), Vector2(760, 640), Vector2(560, 880), Vector2(260, 800), Vector2(200, 520)]},
	{"name": "Gurun Merah", "grass": Color("9a3412"), "dirt": Color("fdba74"), "pts": [Vector2(300, 250), Vector2(900, 220), Vector2(1100, 480), Vector2(1450, 230), Vector2(1700, 420), Vector2(1650, 850), Vector2(1100, 860), Vector2(800, 620), Vector2(500, 880), Vector2(220, 640)]},
	{"name": "Jalur Salju", "grass": Color("cbd5e1"), "dirt": Color("94a3b8"), "pts": [Vector2(260, 540), Vector2(500, 230), Vector2(960, 420), Vector2(1420, 230), Vector2(1680, 540), Vector2(1420, 860), Vector2(960, 660), Vector2(500, 860)]},
]
var map = TRACKS[0]

func get_id() -> String: return "rally"
func round_label() -> String: return "Siap di garis start"

func setup() -> void:
	title = "Reli Mini"; accent = Color("f97316"); rounds = 1
	how_to = "Arahkan stik ke tujuan, dorong jauh = gas. Ngepot di tikungan, jangan keluar ke rumput!"
	map = TRACKS[randi() % TRACKS.size()]; map_name = map.name
	var pts = map.pts
	path = PoolVector2Array()
	for i in pts.size():   # smooth the corners (Chaikin, two passes)
		path.append(pts[i])
	for _k in 2:
		var out = PoolVector2Array()
		for i in path.size():
			var a = path[i]; var b = path[(i + 1) % path.size()]
			out.append(a.linear_interpolate(b, 0.25)); out.append(a.linear_interpolate(b, 0.75))
		path = out
	lens = [0.0]
	for i in range(1, path.size() + 1): lens.append(lens[i - 1] + path[i - 1].distance_to(path[i % path.size()]))
	total = lens[path.size()]

func round_start() -> void:
	cars.clear(); order.clear(); skid.clear()
	var on = Party.online()
	var start = path[0]; var dir = (path[1] - path[0]).normalized()
	for i in on.size():
		var row = i / 2; var col = i % 2
		var pos = start - dir * (60 + row * 90) + dir.tangent() * (col * 2 - 1) * 45
		cars[on[i].pid] = {"p": on[i], "pos": pos, "vel": Vector2.ZERO, "head": dir.angle(), "stick": Vector2.ZERO,
			"dist": -(60 + row * 90), "lap": 0, "seg": 0, "done": false, "pop": 0.0}

func play_start() -> void:
	Party.send_all({"v": "stick"})

func player_changed() -> void:
	for pid in cars.keys():
		if not Party.players.has(pid) or not Party.players[pid].online: cars.erase(pid)

func msg(p, d: Dictionary) -> void:
	var c = cars.get(p.pid)
	if c == null or d.get("t") != "stick": return
	var v = Vector2(float(d.get("x", 0)), float(d.get("y", 0))).limit_length(1.0)
	c.stick = v if v.length() > 0.2 else Vector2.ZERO

## Nearest point on the centre line: [segment index, distance from the line].
func _nearest(pos: Vector2, hint: int) -> Array:
	var best = hint; var bd = 1e9
	for k in range(-6, 7):
		var i = posmod(hint + k, path.size())
		var a = path[i]; var b = path[(i + 1) % path.size()]
		var q = Geometry.get_closest_point_to_segment_2d(pos, a, b)
		var d = pos.distance_to(q)
		if d < bd:
			bd = d
			best = i
	return [best, bd]

func play_tick(dt: float) -> void:
	var list = cars.values()
	for c in list:
		c.pop = max(0.0, c.pop - dt)
		if c.done:
			c.vel *= exp(-2.0 * dt); c.pos += c.vel * dt
			continue
		var fwd = Vector2.RIGHT.rotated(c.head)
		var thr = c.stick.length()
		if thr > 0:
			var d = wrapf(c.stick.angle() - c.head, -PI, PI)
			var turn = clamp(d, -1, 1) * 3.6 * min(1.0, 0.3 + c.vel.length() / 300.0)
			c.head += turn * dt
			if abs(d) > 2.2: thr = -0.5   # pointing backwards: reverse
		var nr = _nearest(c.pos, c.seg)
		var on_grass = nr[1] > TRACK_W / 2
		var accel = (560.0 if on_grass else 1150.0) * thr
		c.vel += fwd * accel * dt
		# split into forward and sideways: sideways bleeds off slowly (drift), forward has rolling drag
		var fv = fwd * c.vel.dot(fwd)
		var sv = c.vel - fv
		var side_grip = 3.6 if not on_grass else 5.0
		sv *= exp(-side_grip * dt)
		fv *= exp(-(2.2 if on_grass else 0.7) * dt)
		c.vel = fv + sv
		c.pos += c.vel * dt
		# hay bales around the screen edge: cars bounce off instead of leaving the picture
		var lo = Vector2(60, 70); var hi = Vector2(1860, 1010)
		if c.pos.x < lo.x or c.pos.x > hi.x:
			c.vel.x *= -0.5
			c.pos.x = clamp(c.pos.x, lo.x, hi.x)
			c.pop = 0.15
		if c.pos.y < lo.y or c.pos.y > hi.y:
			c.vel.y *= -0.5
			c.pos.y = clamp(c.pos.y, lo.y, hi.y)
			c.pop = 0.15
		if sv.length() > 160 and randf() < 0.6:
			for s in [-1, 1]: skid.append([c.pos - fwd * 18 + fwd.tangent() * s * 16, 0.0])
		if on_grass and c.vel.length() > 120 and randf() < 0.4: main.fx.burst(c.pos, Color("65a30d"), 1, 120, 7)
		elif sv.length() > 200 and randf() < 0.3: main.fx.burst(c.pos - fwd * 20, Color("d6b98c"), 1, 140, 8)
		# progress along the line; laps counted when the distance wraps past the start
		var old = c.dist
		var seg = nr[0]
		var a = path[seg]; var b = path[(seg + 1) % path.size()]
		var along = lens[seg] + (Geometry.get_closest_point_to_segment_2d(c.pos, a, b)).distance_to(a)
		var lap_base = floor(old / total) * total
		var nd = lap_base + along
		if nd - old < -total / 2: nd += total
		elif nd - old > total / 2: nd -= total
		c.dist = nd; c.seg = seg
		if c.dist >= LAPS * total:
			c.done = true
			order.append(c.p)
			var pts = [5, 3, 2, 1]
			var gain = pts[order.size() - 1] if order.size() <= 4 else 0
			c.p.score += gain
			main.feedback(main.Tier.MEDIUM, c.pos, c.p.color)
			main.floater("FINIS #%d" % order.size(), c.pos + Vector2(0, -70), Color.white)
			Sfx.play("win" if order.size() == 1 else "ok")
			Party.send(c.p, Party.result(order.size(), "Finis!", "+%d poin" % gain, 300))
	# bumps
	for i in list.size():
		for j in range(i + 1, list.size()):
			var a = list[i]; var b = list[j]
			var d: Vector2 = b.pos - a.pos
			var dist = d.length()
			if dist <= 0.01 or dist >= CAR_R * 2: continue
			var n = d / dist
			a.pos -= n * (CAR_R * 2 - dist) * 0.5; b.pos += n * (CAR_R * 2 - dist) * 0.5
			var rel = (a.vel - b.vel).dot(n)
			if rel > 0:
				a.vel -= n * rel * 0.8; b.vel += n * rel * 0.8
				if rel > 250:
					a.pop = 0.2; b.pop = 0.2
					Sfx.play("hit", 1.3)
	for s in skid: s[1] += dt
	while skid.size() > 220: skid.pop_front()
	var racing = 0
	for c in list:
		if not c.done: racing += 1
	if (racing == 0 and list.size() > 0) or state_t > 150: set_state(S.REVEAL)

func reveal_start() -> void:
	for c in cars.values():
		if not c.done: Party.send(c.p, Party.result(0, "Waktu habis", ""))

## Grass, kerbs, the track and the start line never change: drawn once into the backdrop layer.
func draw_back(ci: CanvasItem) -> void:
	ci.draw_rect(Rect2(0, 0, 1920, 1080), map.grass)
	ci.draw_rect(Rect2(30, 40, 1860, 1000), Color("ca8a04"), false, 14)
	for i in 30:
		Toon.oval(ci, Vector2(fmod(i * 613.0, 1920.0), fmod(i * 337.0, 1080.0)), 60, 26, Color(0, 0, 0, 0.06))
	var loop = PoolVector2Array(path); loop.append(path[0])
	ci.draw_polyline(loop, Toon.INK, TRACK_W + 16, true)
	ci.draw_polyline(loop, Color("f8fafc"), TRACK_W + 6, true)
	ci.draw_polyline(loop, map.dirt, TRACK_W - 8, true)
	for i in path.size():   # kerb blocks on the outside
		if i % 2 == 0: ci.draw_circle(path[i], 6, Color(0, 0, 0, 0.08))
	# start / finish line
	var dir = (path[1] - path[0]).normalized(); var nrm = dir.tangent()
	for k in 8:
		var p0 = path[0] + nrm * (-TRACK_W / 2 + k * TRACK_W / 8)
		ci.draw_line(p0, p0 + nrm * TRACK_W / 8, Color.white if k % 2 == 0 else Toon.INK, 18)

func draw_stage() -> void:
	for s in skid:
		draw_circle(s[0], 5, Color(0.25, 0.18, 0.1, 0.35 * max(0.0, 1.0 - s[1] / 6.0)))
	var l = cars.values()
	l.sort_custom(self, "_by_y")
	for c in l: _car(c)
	# standings
	var rank = cars.values()
	rank.sort_custom(self, "_by_dist")
	var y = 60.0
	for i in rank.size():
		var c = rank[i]
		var lap = min(LAPS, int(max(0.0, c.dist) / total) + 1)
		var s = "%d. %s  %s" % [i + 1, c.p.name.left(8), "FINIS" if c.done else "Lap %d/%d" % [lap, LAPS]]
		Toon.panel(self, Rect2(1450, y - 30, 420, 44), Color("0b1220"), 22, 4, 0)
		draw_circle(Vector2(1474, y - 8), 10, c.p.color)
		Toon.text(self, s, Vector2(1494, y), 24, Color.white, -1)
		y += 52

func _car(c) -> void:
	var col: Color = c.p.color
	Toon.oval(self, c.pos + Vector2(4, 10), 40, 22, Color(0, 0, 0, 0.3))
	draw_set_transform(c.pos, c.head, Vector2(1, 1) * (1.0 + c.pop))
	for sx in [-1, 1]:
		for sy in [-1, 1]:
			draw_colored_polygon(Toon.rounded(Rect2(sx * 22 - 9, sy * 20 - 6, 18, 12), 4), Toon.INK)
	draw_colored_polygon(Toon.rounded(Rect2(-36, -22, 72, 44), 14), Toon.INK)
	draw_colored_polygon(Toon.rounded(Rect2(-33, -19, 66, 38), 12), col)
	draw_colored_polygon(Toon.rounded(Rect2(6, -14, 16, 28), 6), Color("bae6fd"))
	draw_line(Vector2(-30, -10), Vector2(-30, 10), col.darkened(0.4), 6)
	draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)
	Toon.buddy(self, c.pos + Vector2(-6, -40), 22, col, t, 1.0 + c.pop, Vector2.RIGHT.rotated(c.head), 3 if c.stick.length() > 0.8 else 0, c.p.joined_at % 7)
	Toon.text(self, c.p.name.left(8), c.pos + Vector2(0, 54), 22, Color.white, 0, 6)

func _by_y(a, b): return a.pos.y < b.pos.y
func _by_dist(a, b): return a.dist > b.dist

# ------------------------------------------------------------------ AI
func bot_think(p) -> Array:
	var c = cars.get(p.pid)
	if c == null or c.done: return []
	var look = 4 + int(c.vel.length() / 200.0)
	var tgt = path[(c.seg + look) % path.size()]
	var d: Vector2 = (tgt - c.pos).normalized() * (0.85 + 0.15 * sin(t + p.joined_at))
	return [{"t": "stick", "x": d.x, "y": d.y}]
