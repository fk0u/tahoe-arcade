extends "res://scripts/games/arena.gd"
## Arcade Kilat: three quick arcade rounds, stick only.
## 1 Tangkap Bintang: run left and right along the ground, catch falling stars, dodge bombs (they stun you).
## 2 Hujan Meteor: shadows grow where meteors will land; get out of the way. Survivors score.
## 3 Kumpul Koin: grab coins; bump a rival hard and they spill some of theirs.
## Each round: most points +3, second +2, third +1.

const GROUND = 900.0
var mode = 0
var items = []     # falling stars/bombs, meteors, or coins
var pts = {}       # pid -> points this round
var spawn_t = 0.0

func get_id() -> String: return "arcade"
func round_label() -> String: return ["Tangkap Bintang", "Hujan Meteor", "Kumpul Koin"][posmod(round_no - 1, 3)]

func setup() -> void:
	title = "Arcade Kilat"; accent = Color("8b5cf6"); rounds = 3
	how_to = "Tiga mini-game kilat. Cukup pakai stik!"

func round_start() -> void:
	mode = posmod(round_no - 1, 3)
	how_to = ["Lari kiri-kanan, tangkap bintang, hindari bom!", "Lihat bayangan, menjauh sebelum meteor jatuh!", "Kumpulkan koin. Tabrak lawan biar koinnya tercecer!"][mode]
	map_name = ""
	items.clear(); pts.clear(); spawn_t = 0.0
	bodies.clear()
	var on = Party.online()
	for i in on.size():
		var pos = Vector2(300 + i * (1100.0 / max(1, on.size() - 1)) if on.size() > 1 else 960, GROUND) if mode == 0 else Toon.center(field) + Vector2(cos(TAU * i / on.size()), sin(TAU * i / on.size())) * 280
		bodies[on[i].pid] = new_body(on[i], pos)
		pts[on[i].pid] = 0
	walls = true
	collide = mode != 0   # runners on the ground line pass through each other
	field = Rect2(110, 150, 1500, 820)

func play_start() -> void:
	Party.send_all({"v": "stick"})

func play_tick(dt: float) -> void:
	spawn_t -= dt
	if mode == 0:
		for b in alive_bodies():
			b.stick.y = 0
			b.pos.y = GROUND
	step_bodies(dt)
	match mode:
		0: _stars(dt)
		1: _meteors(dt)
		2: _coins(dt)
	var limit = [30.0, 40.0, 30.0][mode]
	if state_t > limit or (mode == 1 and alive_bodies().size() <= (1 if bodies.size() > 1 else 0)):
		set_state(S.REVEAL)

func _stars(dt: float) -> void:
	if spawn_t <= 0:
		spawn_t = max(0.25, 0.7 - state_t * 0.012)
		items.append({"pos": Vector2(rand_range(160, 1560), 120), "v": rand_range(260, 420) + state_t * 6, "bomb": randf() < 0.25})
	var keep = []
	for it in items:
		it.pos.y += it.v * dt
		var caught = null
		for b in alive_bodies():
			if b.stun <= 0 and it.pos.distance_to(b.pos + Vector2(0, -BR)) < BR + 26: caught = b
		if caught:
			if it.bomb:
				caught.stun = 1.0; pts[caught.p.pid] = max(0, pts[caught.p.pid] - 1)
				main.feedback(main.Tier.MEDIUM, it.pos, Color("ef4444")); Sfx.play("boom", 1.3)
			else:
				pts[caught.p.pid] += 1
				main.fx.burst(it.pos, Color("facc15"), 8, 240, 7); Sfx.play("blip", 1.5)
			continue
		if it.pos.y < GROUND + 40: keep.append(it)
		elif it.bomb: main.fx.burst(Vector2(it.pos.x, GROUND + 40), Color("fb923c"), 6, 200, 7)
	items = keep

func _meteors(dt: float) -> void:
	if spawn_t <= 0:
		spawn_t = max(0.18, 0.6 - state_t * 0.012)
		var target = Vector2(rand_range(field.position.x + 60, field.end.x - 60), rand_range(field.position.y + 60, field.end.y - 60))
		var al = alive_bodies()
		if al.size() > 0 and randf() < 0.5: target = al[randi() % al.size()].pos + Vector2(rand_range(-80, 80), rand_range(-80, 80))
		items.append({"pos": target, "t": 0.0, "r": rand_range(70, 120)})
	var keep = []
	for m in items:
		m.t += dt
		if m.t >= 1.3:   # impact
			main.feedback(main.Tier.MEDIUM, m.pos, Color("fb923c")); Sfx.play("boom", 1.4)
			for b in alive_bodies():
				if b.pos.distance_to(m.pos) < m.r + BR * 0.5:
					b.alive = false
					main.floater(b.p.name + " kena!", b.pos + Vector2(0, -90), Color.white, 40)
			continue
		keep.append(m)
	items = keep
	for b in alive_bodies(): pts[b.p.pid] = int(state_t)   # survival time

func _coins(dt: float) -> void:
	if spawn_t <= 0 and items.size() < 14:
		spawn_t = 0.35
		items.append({"pos": Vector2(rand_range(field.position.x + 60, field.end.x - 60), rand_range(field.position.y + 60, field.end.y - 60)), "v": Vector2.ZERO})
	var keep = []
	for c in items:
		c.pos += c.v * dt; c.v *= exp(-3.0 * dt)
		var got = null
		for b in alive_bodies():
			if c.v.length() < 200 and b.pos.distance_to(c.pos) < BR + 20: got = b
		if got:
			pts[got.p.pid] += 1
			Sfx.play("blip", 1.6); main.fx.burst(c.pos, Color("facc15"), 4, 160, 5)
			continue
		keep.append(c)
	items = keep
	# hard bumps spill coins
	var list = alive_bodies()
	for i in list.size():
		for j in range(i + 1, list.size()):
			var a = list[i]; var b = list[j]
			if a.pos.distance_to(b.pos) < BR * 2.1 and (a.vel - b.vel).length() > 700:
				var slow = a if a.vel.length() < b.vel.length() else b
				var n = min(3, pts[slow.p.pid])
				pts[slow.p.pid] -= n
				for _k in n: items.append({"pos": slow.pos, "v": Vector2(rand_range(-1, 1), rand_range(-1, 1)).normalized() * 500})
				if n > 0: main.floater("-%d" % n, slow.pos + Vector2(0, -90), Color("ef4444"), 40)

func reveal_start() -> void:
	var r = bodies.values()
	r.sort_custom(self, "_by_pts")
	var gain = [3, 2, 1]
	for i in r.size():
		var g = gain[i] if i < 3 and pts[r[i].p.pid] > 0 else 0
		r[i].p.score += g
		Party.send(r[i].p, Party.result(i + 1, round_label(), "+%d poin" % g, 200 if i == 0 else 0))
	if r.size() > 0: Sfx.play("win")

func _by_pts(a, b): return pts[a.p.pid] > pts[b.p.pid]

# AI
func bot_think(p) -> Array:
	var b = bodies.get(p.pid)
	if b == null or not b.alive: return []
	var v = Vector2.ZERO
	match mode:
		0:
			var best = null
			for it in items:
				if it.bomb: continue
				# leave a star to whoever is closer to it, so runners spread out instead of stacking up
				var mine = true
				for o in alive_bodies():
					if o != b and abs(o.pos.x - it.pos.x) < abs(b.pos.x - it.pos.x) - 40: mine = false
				if mine and (best == null or abs(it.pos.x - b.pos.x) + (GROUND - it.pos.y) * 0.3 < abs(best.pos.x - b.pos.x) + (GROUND - best.pos.y) * 0.3): best = it
			for it in items:
				if it.bomb and abs(it.pos.x - b.pos.x) < 80 and it.pos.y > GROUND - 300: v.x = -sign(it.pos.x - b.pos.x)
			if v.x == 0 and best: v.x = clamp((best.pos.x - b.pos.x) / 100.0, -1, 1)
		1:
			for m in items:
				var d = b.pos - m.pos
				if d.length() < m.r + 120: v += d.normalized() * (1.0 - d.length() / (m.r + 120))
			v += (Toon.center(field) - b.pos) / 2000.0
		2:
			var best2 = null
			for c in items:
				if best2 == null or c.pos.distance_to(b.pos) < best2.pos.distance_to(b.pos): best2 = c
			if best2: v = (best2.pos - b.pos).normalized()
	v = v.limit_length(1.0)
	return [{"t": "stick", "x": v.x, "y": v.y}]

func draw_stage() -> void:
	match mode:
		0:
			draw_polygon(PoolVector2Array([Vector2(0, 0), Vector2(1920, 0), Vector2(1920, 1080), Vector2(0, 1080)]), PoolColorArray([Color("1e1b4b"), Color("1e1b4b"), Color("7c3aed"), Color("7c3aed")]))
			draw_rect(Rect2(0, GROUND + 46, 1920, 200), Color("4c1d95"))
			draw_line(Vector2(0, GROUND + 46), Vector2(1920, GROUND + 46), Toon.INK, 8)
			draw_line(Vector2(1615, 150), Vector2(1615, GROUND + 46), Color(1, 1, 1, 0.15), 6)
			for it in items:
				if it.bomb:
					draw_circle(it.pos, 26, Toon.INK); draw_circle(it.pos, 22, Color("374151"))
					draw_line(it.pos + Vector2(10, -20), it.pos + Vector2(18, -32), Color("fb923c"), 5)
				else:
					Toon.star(self, it.pos, 26, Color("facc15"), 4)
		1:
			draw_rect(Rect2(0, 0, 1920, 1080), Color("1c1917"))
			draw_rect(field, Color("44403c"))
			for m in items:
				var k = m.t / 1.3
				Toon.oval(self, m.pos, m.r * k, m.r * k * 0.7, Color(1, 0.3, 0.1, 0.25 + 0.3 * k))
				draw_arc(m.pos, m.r, 0, TAU, 32, Color(1, 0.4, 0.2, 0.7), 4, true)
				var sky = m.pos + Vector2(220, -700) * (1.0 - k)
				draw_circle(sky, 22 + 10 * k, Color("f97316"))
				draw_line(sky, sky + Vector2(60, -190) * (1.0 - k * 0.5), Color(1, 0.6, 0.2, 0.5), 14)
		2:
			draw_rect(Rect2(0, 0, 1920, 1080), Color("064e3b"))
			draw_rect(field, Color("047857"))
			for c in items:
				draw_circle(c.pos, 20, Toon.INK); draw_circle(c.pos, 16, Color("facc15"))
				Toon.text(self, "$", c.pos + Vector2(0, 8), 20, Color("a16207"), 0)
	for b in draw_order(): draw_body(b)
	# points
	var y = 190.0
	var rank = bodies.values()
	rank.sort_custom(self, "_by_pts")
	for b in rank:
		Toon.panel(self, Rect2(1650, y - 30, 220, 42), Color("0b1220"), 21, 4, 0)
		draw_circle(Vector2(1672, y - 9), 10, b.p.color)
		Toon.text(self, "%s  %d" % [b.p.name.left(7), pts.get(b.p.pid, 0)], Vector2(1690, y), 22, Color.white if b.alive else Color("64748b"), -1)
		y += 48
