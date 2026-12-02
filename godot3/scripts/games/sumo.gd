extends "res://scripts/games/party_game.gd"
## Sumo Dorong: buddies on a sand ring. Steer with the phone stick, DORONG to charge. After 8 seconds the ring shrinks.
## Last buddy standing wins the round (+3). Three rounds.

const R = 52.0
var center = Vector2(960, 560)
var ring = 430.0
var bodies = {}   # pid -> body (see round_start)
var skids = []    # [pos, age]: drag marks left in the sand by feet that are being pushed back
const DRIVE = 3300.0      # how hard a stick pushes a buddy (px/s^2)
const GRIP = 7.0          # ground friction (1/s)
const DASH = 1900.0       # charge speed
const WIND = 0.14         # crouch before a charge (anticipation)
var winner = null
const MAPS = [
	{"name": "Festival Malam", "art": "res://art/bg/sumo_festival.svg", "bg": Color("1c1917"), "base": Color("57534e"), "ring": Color("d6b98c"), "edge": Color("fef3c7"), "dust": Color("e7d3a7"), "lamp": [Color("f97316"), Color("dc2626")], "crowd": Color("0c0a09")},
	{"name": "Pantai Kuta", "art": "res://art/bg/sumo_beach.svg", "bg": Color("0ea5e9"), "base": Color("a16207"), "ring": Color("fde68a"), "edge": Color("ffffff"), "dust": Color("fef3c7"), "lamp": [Color("f472b6"), Color("facc15")], "crowd": Color("0369a1")},
	{"name": "Puncak Salju", "art": "res://art/bg/sumo_snow.svg", "bg": Color("1e3a5f"), "base": Color("94a3b8"), "ring": Color("e0f2fe"), "edge": Color("7dd3fc"), "dust": Color("ffffff"), "lamp": [Color("38bdf8"), Color("a5f3fc")], "crowd": Color("0f172a")},
	{"name": "Gunung Berapi", "art": "res://art/bg/sumo_volcano.svg", "bg": Color("2a0a0a"), "base": Color("44403c"), "ring": Color("78716c"), "edge": Color("f97316"), "dust": Color("a8a29e"), "lamp": [Color("ef4444"), Color("f59e0b")], "crowd": Color("1c0606")},
]
var map = MAPS[0]

func get_id() -> String: return "sumo"

func setup() -> void:
	title = "Sumo Dorong"; accent = Color("f43f5e"); rounds = 3
	how_to = "Gerakkan stik untuk mendorong, tekan SERUDUK untuk menerjang!"

func round_start() -> void:
	ring = 430.0; winner = null
	map = MAPS[randi() % MAPS.size()]; map_name = map.name
	bodies.clear(); skids.clear()
	var on = Party.online()
	for i in on.size():
		var a = TAU * i / on.size() - PI / 2
		bodies[on[i].pid] = {"pos": center + Vector2(cos(a), sin(a)) * 260, "vel": Vector2.ZERO, "stick": Vector2.ZERO, "alive": true,
			"dash_at": -9.0, "wind": 0.0, "pop": 0.0, "p": on[i], "lean": Vector2.ZERO, "push": null, "pushed": 0.0, "stun": 0.0,
			"teeter": 0.0, "face": (center - (center + Vector2(cos(a), sin(a)) * 260)).normalized(), "hop": 0.0}

func play_start() -> void:
	Party.send_all({"v": "pad", "buttons": [{"id": "a", "label": "SERUDUK"}]})

func player_changed() -> void:
	for pid in bodies:
		if not Party.players.has(pid) or not Party.players[pid].online: bodies[pid].alive = false

func msg(p, d: Dictionary) -> void:
	var b = bodies.get(p.pid)
	if b == null: return
	match d.get("t"):
		"stick":
			# radial deadzone 0.2, rescaled (input-systems skill)
			var v = Vector2(float(d.get("x", 0)), float(d.get("y", 0))).limit_length(1.0)
			var m = v.length()
			b.stick = Vector2.ZERO if m < 0.2 else v / m * min(1.0, (m - 0.2) / 0.8)
		"btn":
			if d.get("id") == "a" and d.get("down") and state == S.PLAY and b.alive and b.stun <= 0 and t - b.dash_at > 1.1:
				b.dash_at = t; b.wind = WIND   # crouch first, launch when the wind-up ends

func play_tick(dt: float) -> void:
	if state_t > 8: ring = max(250.0, 430.0 - (state_t - 8) * 9)
	var list = bodies.values()
	# two substeps keep fast charges from tunnelling through each other
	for _k in 2:
		_step(list, dt / 2.0)
	for sk in skids: sk[1] += dt
	while skids.size() > 0 and (skids[0][1] > 4.0 or skids.size() > 140): skids.pop_front()
	var alive = []
	for b in list:
		if b.alive and b.pos.distance_to(center) > ring + R * 0.4:
			b.alive = false
			main.feedback(main.Tier.LARGE, _screen(b.pos), b.p.color)
			main.floater(b.p.name + " KELUAR!", _screen(b.pos) + Vector2(0, -120), Color.white)
			Sfx.play("boom")
			var m = Party.wait("Keluar ring!", "Tunggu ronde berikutnya"); m["buzz"] = 400
			Party.send(b.p, m)
		if b.alive: alive.append(b)
	if alive.size() <= (1 if list.size() > 1 else 0) or state_t > 50:
		if alive.size() > 0:
			alive.sort_custom(self, "_by_center")
			winner = alive[0].p
		set_state(S.REVEAL)

func _step(list: Array, dt: float) -> void:
	for b in list:
		if not b.alive: continue
		b.pop = max(0.0, b.pop - dt)
		b.stun = max(0.0, b.stun - dt)
		b.pushed = max(0.0, b.pushed - dt)
		b.hop = max(0.0, b.hop - dt)
		var drive: Vector2 = b.stick if b.stun <= 0 else Vector2.ZERO
		if b.wind > 0:
			b.wind -= dt
			drive = Vector2.ZERO
			b.vel *= exp(-8.0 * dt)   # plant the feet while crouching
			if b.wind <= 0:
				var dir: Vector2 = b.stick.normalized() if b.stick.length() > 0.1 else b.face
				b.vel += dir * DASH; b.pop = 0.22; b.hop = 0.18
				Sfx.play("whoosh"); main.fx.burst(_screen(b.pos) + Vector2(0, 10), map.dust, 10, 260, 9)
		b.vel += drive * DRIVE * dt
		b.vel *= exp(-GRIP * dt)
		b.pos += b.vel * dt
		if b.vel.length() > 60: b.face = b.face.linear_interpolate(b.vel.normalized(), min(1.0, dt * 10)).normalized()
		# lean into the direction of effort; a pushed buddy leans back
		var want: Vector2 = drive * 0.9 + b.vel / 2400.0
		b.lean = b.lean.linear_interpolate(want, min(1.0, dt * 12))
		# teetering at the edge: flailing arms and a wobble
		var out = b.pos.distance_to(center) / max(1.0, ring)
		b.teeter = clamp((out - 0.86) / 0.14, 0.0, 1.0) if b.vel.dot(b.pos - center) > -20 else 0.0
		b.push = null
	for i in list.size():
		for j in range(i + 1, list.size()):
			var a = list[i]
			var b = list[j]
			if not a.alive or not b.alive: continue
			var d: Vector2 = b.pos - a.pos
			var dist = d.length()
			if dist <= 0.01 or dist >= R * 2: continue
			var n = d / dist
			# soft contact: correct half the overlap each step so bodies squish a little before separating
			var overlap = R * 2 - dist
			a.pos -= n * overlap * 0.5; b.pos += n * overlap * 0.5
			var rel: float = (a.vel - b.vel).dot(n)
			# only a charge (dashed in the last half second) bounces; walking into someone is a clinch
			var charging = t - a.dash_at < 0.5 or t - b.dash_at < 0.5
			if rel > 0:
				var hard = charging and rel > 480
				var e = 0.9 if hard else 0.0
				var imp = rel * (1.0 + e) / 2.0
				a.vel -= n * imp; b.vel += n * imp
				if hard:
					var victim = b if a.vel.dot(n) > -b.vel.dot(n) else a
					victim.stun = 0.35; victim.pop = 0.3
					a.pop = max(a.pop, 0.2); b.pop = max(b.pop, 0.2)
					var hit: Vector2 = _screen((a.pos + b.pos) / 2) + Vector2(0, -R * 0.6)
					main.feedback(main.Tier.MEDIUM if rel > 800 else main.Tier.SMALL, hit, Color.white)
					Sfx.play("hit", 0.9 if rel > 800 else 1.2)
				elif rel > 150:
					a.pop = max(a.pop, 0.12)
					b.pop = max(b.pop, 0.12)
					Sfx.play("hit", 1.5)
			if not charging:
				# grip: hands on each other, so they cannot slide past; the pair turns instead of glancing off
				var side = n.tangent()
				var slip: float = (a.vel - b.vel).dot(side)
				var g = slip * 0.5 * min(1.0, dt * 30.0)
				a.vel -= side * g; b.vel += side * g
				# a gripped buddy cannot simply walk around the other: most of the sideways effort is held back
				a.vel -= side * a.stick.dot(side) * DRIVE * dt * 0.4
				b.vel -= side * b.stick.dot(side) * DRIVE * dt * 0.4
			# who is pushing whom: pressing the stick into the other buddy while touching
			var pa = a.stick.dot(n); var pb = b.stick.dot(-n)
			if pa > 0.3:
				a.push = b
				b.pushed = 0.15
			if pb > 0.3:
				b.push = a
				a.pushed = 0.15
	# feet dragging through the sand when shoved backwards
	for b in list:
		if b.alive and b.pushed > 0 and b.vel.length() > 70 and randf() < 0.35:
			for sx in [-1, 1]:
				skids.append([b.pos + b.face.tangent() * sx * R * 0.4 + Vector2(0, R * 0.2), 0.0])
			main.fx.burst(_screen(b.pos) + Vector2(0, 8), map.dust, 1, 120, 7)

func _screen(p: Vector2) -> Vector2:
	return center + Vector2(p.x - center.x, (p.y - center.y) * 0.72)

func reveal_start() -> void:
	if winner:
		winner.score += 3
		Sfx.play("win")
		winner.emote = "dance"; winner.emote_until = OS.get_ticks_msec() + 2600
	for b in bodies.values():
		Party.send(b.p, Party.result(0, "Menang ronde!" if b.p == winner else "Kalah ronde", "+3 poin" if b.p == winner else "", 200 if b.p == winner else 0))

## Maps with painted art use it as the backdrop (drawn once into the static layer).
func draw_back(ci: CanvasItem) -> void:
	if map.has("art"): ci.draw_texture(art(map.art), Vector2.ZERO)

func draw_stage() -> void:
	# a festival night: lanterns and a crowd silhouette (painted maps bring their own)
	if not map.has("art"): draw_rect(Rect2(0, 0, 1920, 1080), map.bg)
	for i in (0 if map.has("art") else 14):
		var x = 70 + i * 135.0
		draw_line(Vector2(x, 0), Vector2(x, 40 + 10 * sin(i)), Color("78350f"), 3)
		draw_circle(Vector2(x, 70 + 10 * sin(i) + 4 * sin(t * 2 + i)), 26, map.lamp[i % 2])
		draw_circle(Vector2(x, 70 + 10 * sin(i) + 4 * sin(t * 2 + i)), 40, Color(1, 0.6, 0.2, 0.08))
	for i in 40:
		var x = i * 50.0
		draw_circle(Vector2(x, 1040 - abs(sin(t * 3 + i * 1.7)) * 10), 34, map.crowd)
	# ring: shadow, raised platform, straw edge, shrinking danger edge
	Toon.blob(self, center + Vector2(0, 30), 500, 500 * 0.72, map.base, 8)
	Toon.blob(self, center, 480, 480 * 0.72, map.ring, 8)
	var ry = 0.72
	var edge = Toon.ellipse(center, ring, ring * ry, 64)
	edge.append(edge[0])
	draw_polyline(edge, map.edge, 12, true)
	if ring < 430:
		draw_polyline(Toon.ellipse(center, 430, 430 * ry, 64), Color(0.95, 0.25, 0.3, 0.5 + 0.3 * sin(t * 8)), 6, true)
	draw_line(center + Vector2(-60, -20), center + Vector2(-60, 20), Color("78350f"), 8)
	draw_line(center + Vector2(60, -20), center + Vector2(60, 20), Color("78350f"), 8)
	for sk in skids:
		Toon.oval(self, _screen(sk[0]), 14, 6, Color(0.42, 0.33, 0.22, 0.45 * (1.0 - sk[1] / 4.0)))
	# wrestlers, back to front
	var draw_list = []
	for b in bodies.values():
		if b.alive: draw_list.append(b)
	draw_list.sort_custom(self, "_by_y")
	for b in draw_list:
		_wrestler(b)
	if state == S.REVEAL:
		var s = ("%s menang ronde!" % winner.name) if winner else "Seri!"
		var w = Toon.text_width(s, 64) + 100
		Toon.panel(self, Rect2(960 - w / 2, 160, w, 110), Color("facc15"), 55, 8, 10)
		Toon.text(self, s, Vector2(960, 238), 64, Toon.INK, 0)

## One wrestler: lean, crouch, arms reaching into whoever they push, flailing at the edge.
func _wrestler(b) -> void:
	var feet = _screen(b.pos)
	var speed: float = min(1.0, b.vel.length() / 900.0)
	var crouch = 0.0
	if b.wind > 0: crouch = 1.0 - b.wind / WIND
	var squash: float = 1.0 + speed * 0.15 + b.pop * 1.3 + crouch * 0.35
	if b.pushed > 0: squash += 0.08
	var hop = sin(b.hop / 0.18 * PI) * 26.0 if b.hop > 0 else 0.0
	var wob = sin(t * 22) * 0.12 * b.teeter
	var ang = clamp(b.lean.x * 0.5, -0.5, 0.5) + wob
	var dir = b.push.pos - b.pos if b.push != null else b.face * R
	var mood = 2 if b.stun > 0 else (3 if b.push != null or b.wind > 0 else (1 if b.pushed > 0 or b.teeter > 0.4 else 0))
	var look: Vector2 = dir.normalized()
	# shadow stays on the ground while the body hops
	Toon.oval(self, feet + Vector2(0, 4), R * (1.0 - hop / 120.0), R * 0.3, Color(0, 0, 0, 0.25))
	draw_set_transform(feet + Vector2(0, -hop), ang, Vector2.ONE)
	var hand = b.p.color.lightened(0.12)
	var mid = Vector2(0, -R * 0.95)
	var arms = []
	if b.push != null:
		# both hands planted on the other buddy
		var to = Vector2(dir.x, dir.y * 0.72).normalized().rotated(-ang)
		for sx in [-1, 1]:
			arms.append(mid + to * R * 1.05 + to.tangent() * sx * R * 0.38)
	elif b.teeter > 0.2 or b.stun > 0:
		for sx in [-1, 1]:
			arms.append(mid + Vector2(sx * R * 1.15, -R * (0.5 + 0.35 * sin(t * 18 + sx))))
	elif b.wind > 0:
		var to2 = Vector2(b.face.x, b.face.y * 0.72).normalized().rotated(-ang)
		for sx in [-1, 1]:
			arms.append(mid - to2 * R * 0.4 + to2.tangent() * sx * R * 0.9)
	for a in arms:   # arms behind the body on the far side would hide; draw them first, then overdraw the near ones
		draw_line(mid, a, Toon.INK, R * 0.34)
		draw_line(mid, a, hand, R * 0.22)
	Toon.buddy(self, Vector2(0, -R), R, b.p.color, t, squash, look, mood, b.p.joined_at % 7)
	for a in arms:
		Toon.blob(self, a, R * 0.24, R * 0.24, hand, 4)
	draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)
	if b.stun > 0:
		for k in 3:
			var a2 = t * 7 + k * TAU / 3
			Toon.star(self, feet + Vector2(cos(a2) * 46, -R * 2.3 + sin(a2) * 12), 12, Color("facc15"), 3)
	if t - b.dash_at > 1.1 and state == S.PLAY and b.wind <= 0:
		draw_arc(feet + Vector2(0, -4), R * 1.05, 0, TAU, 32, Color(1, 1, 1, 0.45), 4, true)
	Toon.text(self, b.p.name.left(8), feet + Vector2(0, 44), 26, Color.white, 0, 6)


static func iclamp(v, a, b): return int(clamp(v, a, b))
static func iceil(v): return int(ceil(v))

func _by_center(x, y): return x.pos.distance_to(center) < y.pos.distance_to(center)
func _by_y(a, b): return a.pos.y < b.pos.y

# ------------------------------------------------------------------ AI
func bot_think(p) -> Array:
	var b = bodies.get(p.pid)
	if b == null or not b.alive: return []
	var best = null
	for o in bodies.values():
		if o != b and o.alive and (best == null or o.pos.distance_to(b.pos) < best.pos.distance_to(b.pos)): best = o
	var tgt = best.pos if best else center
	if b.pos.distance_to(center) > ring * 0.8: tgt = center   # back away from the edge
	var d: Vector2 = tgt - b.pos
	var v = d.normalized().rotated(sin(t * 1.7 + p.joined_at) * 0.2)
	var out = [{"t": "stick", "x": v.x, "y": v.y}]
	if best and d.length() < 260 and d.length() > 120 and t - b.dash_at > 1.2 and randf() < 0.12:
		out.append({"t": "btn", "id": "a", "down": true})
	return out
