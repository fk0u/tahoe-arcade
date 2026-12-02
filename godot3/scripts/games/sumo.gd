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
const View3D = preload("res://scripts/games/view3d.gd")
const TOP = 1.2   # platform height (units)
var v3                # the 3D stage
var nodes = {}        # pid -> {body, hands, shadow}
var edge_node
var danger_node

func get_id() -> String: return "sumo"

func setup() -> void:
	title = "Sumo Dorong"; accent = Color("f43f5e"); rounds = 3
	how_to = "Gerakkan stik untuk mendorong, tekan SERUDUK untuk menerjang!"
	v3 = View3D.new(self, Color("1c1917"), center)
	v3.aim(19.5, 16.5, 1.0)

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
	_build_stage()

## The 3D dohyo for the map: ground, raised ring, straw edge, crowd tiers and lanterns, plus a node per wrestler.
func _build_stage() -> void:
	v3.clear(); nodes.clear()
	v3.set_sky(map.bg)
	var b = v3.builder()
	var ground = {"Festival Malam": Color("292524"), "Pantai Kuta": Color("fde68a"), "Puncak Salju": Color("e2e8f0"), "Gunung Berapi": Color("292524")}.get(map.name, Color("292524"))
	var rng = RandomNumberGenerator.new()
	rng.seed = 7
	for i in 24:   # ground: a wide disc in wedges
		var a0 = TAU * i / 24; var a1 = TAU * (i + 1) / 24
		b.tri(Vector3(0, 0, 0), Vector3(cos(a0), 0, sin(a0)) * 70, Vector3(cos(a1), 0, sin(a1)) * 70, ground.darkened(0.04 * (i % 2)), false)
	if map.name == "Pantai Kuta":
		b.quad(Vector3(-90, 0.02, -24), Vector3(90, 0.02, -24), Vector3(90, 0.02, -90), Vector3(-90, 0.02, -90), Color("0ea5e9"), false)
	var rr = 500 * View3D.S
	b.cyl(Vector3(0, TOP / 2, 0), Vector3.UP, rr, TOP / 2, map.base, 24)
	for i in 24:
		var a0 = TAU * i / 24; var a1 = TAU * (i + 1) / 24
		b.tri(Vector3(0, TOP + 0.01, 0), Vector3(cos(a0), 0, sin(a0)) * 480 * View3D.S + Vector3(0, TOP + 0.01, 0), Vector3(cos(a1), 0, sin(a1)) * 480 * View3D.S + Vector3(0, TOP + 0.01, 0), map.ring, false)
	for sx in [-1, 1]:
		b.box(Vector3(sx * 60 * View3D.S, TOP + 0.03, 0), Vector3(0.08, 0.02, 0.5), Color("78350f"))
	# crowd tiers around, open toward the camera
	for tier in 3:
		var rad = 17.0 + tier * 2.4
		var a = PI * 0.92
		while a < PI * 2.08:
			var p = Vector3(cos(a) * rad, 0.5 + tier * 1.1, sin(a) * rad)
			var c = map.crowd.lightened(rng.randf_range(0.15, 0.55)) if rng.randf() < 0.7 else Toon.PLAYER[rng.randi() % 8].darkened(0.2)
			b.ball(p + Vector3(0, 0.55, 0), Vector3(0.55, 0.6, 0.55), c, 3, 6)
			a += rng.randf_range(0.045, 0.075)
	for tier in 3:   # benches
		var rad = 17.0 + tier * 2.4
		for i in 20:
			var a0 = PI * 0.92 + PI * 1.16 * i / 20; var a1 = PI * 0.92 + PI * 1.16 * (i + 1) / 20
			var y = tier * 1.1 + 0.5
			b.quad(Vector3(cos(a0) * (rad - 1), y, sin(a0) * (rad - 1)), Vector3(cos(a1) * (rad - 1), y, sin(a1) * (rad - 1)), Vector3(cos(a1) * (rad + 1), y, sin(a1) * (rad + 1)), Vector3(cos(a0) * (rad + 1), y, sin(a0) * (rad + 1)), map.base.darkened(0.2 + tier * 0.05))
	for i in 12:   # lantern poles
		var a = TAU * i / 12 + 0.2
		var p = Vector3(cos(a) * 15.0, 0, sin(a) * 15.0)
		if p.z > 6: continue
		b.cyl(p + Vector3(0, 2.5, 0), Vector3.UP, 0.12, 2.5, Color("78350f"), 5, false)
		b.ball(p + Vector3(0, 5.3, 0), Vector3(0.6, 0.75, 0.6), map.lamp[i % 2], 4, 7)
	match map.name:
		"Pantai Kuta":
			for x in [-26, -20, 22, 28]: b.cone(Vector3(x, 0, -28), 2.5, 9, Color("15803d"), 6)
		"Puncak Salju":
			for k in 9: b.cone(Vector3(-40 + k * 10, 0, -40 - (k % 2) * 6), 8, 14 + (k % 3) * 4, Color("f8fafc"), 6)
		"Gunung Berapi":
			b.cone(Vector3(8, 0, -60), 30, 26, Color("44403c"), 8)
			b.cone(Vector3(8, 20, -60), 7, 7, Color("f97316"), 8)
	v3.add(b.commit(v3.mat))
	# the straw edge (scaled to the shrinking ring) and the red danger line
	var e = v3.builder()
	for i in 40:
		var a = TAU * i / 40
		e.box(Vector3(cos(a), 0, sin(a)), Vector3(0.03, 0.06, 0.08), map.edge, Basis(Vector3.UP, -a))
	edge_node = v3.add(e.commit(v3.mat))
	var d = v3.builder()
	for i in 48:
		var a0 = TAU * i / 48; var a1 = TAU * (i + 0.6) / 48
		d.quad(Vector3(cos(a0), 0, sin(a0)) * 10.6, Vector3(cos(a1), 0, sin(a1)) * 10.6, Vector3(cos(a1), 0, sin(a1)) * 10.9, Vector3(cos(a0), 0, sin(a0)) * 10.9, Color("ef4444"), false)
	danger_node = v3.add(d.commit(v3.mat))
	danger_node.translation = Vector3(0, TOP + 0.03, 0)
	for pid in bodies:
		var bd = bodies[pid]
		var r = R * View3D.S
		nodes[pid] = {"body": v3.add(v3.buddy(bd.p.color, r)), "shadow": v3.add(v3.disc_shadow(map.ring.darkened(0.35))),
			"hands": [v3.add(v3.hand(bd.p.color, r * 0.26)), v3.add(v3.hand(bd.p.color, r * 0.26))]}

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
	var q = v3.screen(v3.p3(p, TOP + 0.5)) if v3 else null
	return q if q != null else p

func reveal_start() -> void:
	if winner:
		winner.score += 3
		Sfx.play("win")
		winner.emote = "dance"; winner.emote_until = OS.get_ticks_msec() + 2600
	for b in bodies.values():
		Party.send(b.p, Party.result(0, "Menang ronde!" if b.p == winner else "Kalah ronde", "+3 poin" if b.p == winner else "", 200 if b.p == winner else 0))

func draw_back(_ci: CanvasItem) -> void: pass

func draw_stage() -> void:
	_sync3d()
	for b in bodies.values():
		if not b.alive: continue
		var top = v3.screen(v3.p3(b.pos, TOP + R * View3D.S * 2.6))
		var foot = v3.screen(v3.p3(b.pos, TOP))
		if top == null or foot == null: continue
		if b.stun > 0:
			for k in 3:
				var a2 = t * 7 + k * TAU / 3
				Toon.star(self, top + Vector2(cos(a2) * 40, sin(a2) * 10), 12, Color("facc15"), 3)
		if t - b.dash_at > 1.1 and state == S.PLAY and b.wind <= 0:
			draw_arc(foot, R * 0.9, 0, TAU, 28, Color(1, 1, 1, 0.45), 4, true)
		Toon.text(self, b.p.name.left(8), foot + Vector2(0, 46), 26, Color.white, 0, 6)
	if state == S.REVEAL:
		var s = ("%s menang ronde!" % winner.name) if winner else "Seri!"
		var w = Toon.text_width(s, 64) + 100
		Toon.panel(self, Rect2(960 - w / 2, 160, w, 110), Color("facc15"), 55, 8, 10)
		Toon.text(self, s, Vector2(960, 238), 64, Toon.INK, 0)

## Moves the 3D wrestlers to their simulated state: lean, crouch, hop, hands on whoever they push, flailing at the edge.
func _sync3d() -> void:
	edge_node.translation = Vector3(0, TOP + 0.05, 0)
	edge_node.scale = Vector3.ONE * ring * View3D.S
	danger_node.visible = ring < 430 and fmod(t * 4, 1.0) < 0.65
	for pid in nodes:
		var n = nodes[pid]
		var b = bodies.get(pid)
		var show = b != null and b.alive
		n.body.visible = show; n.shadow.visible = show
		for h in n.hands: h.visible = false
		if not show: continue
		var speed: float = min(1.0, b.vel.length() / 900.0)
		var crouch = 1.0 - b.wind / WIND if b.wind > 0 else 0.0
		var squash: float = 1.0 + speed * 0.12 + b.pop * 1.2 + crouch * 0.3 + (0.06 if b.pushed > 0 else 0.0)
		var hop = sin(b.hop / 0.18 * PI) * 0.65 if b.hop > 0 else 0.0
		var lean = clamp(b.lean.x * 0.5, -0.5, 0.5) + sin(t * 22) * 0.12 * b.teeter
		var dir = (b.push.pos - b.pos) if b.push != null else b.face
		var feet = v3.p3(b.pos, TOP)
		View3D.pose(n.body, feet + Vector3(0, hop, 0), dir.normalized(), squash, lean)
		n.shadow.transform = Transform(Basis().scaled(Vector3.ONE * R * View3D.S * (1.0 - hop * 0.3)), feet + Vector3(0, 0.02, 0))
		var r = R * View3D.S
		var mid = feet + Vector3(0, r * 0.95 + hop, 0)
		var f3 = Vector3(dir.normalized().x, 0, dir.normalized().y)
		var side = Vector3(-f3.z, 0, f3.x)
		if b.push != null:
			for k in 2:
				n.hands[k].visible = true
				n.hands[k].translation = mid + f3 * r * 1.05 + side * (k * 2 - 1) * r * 0.4
		elif b.teeter > 0.2 or b.stun > 0:
			for k in 2:
				n.hands[k].visible = true
				n.hands[k].translation = mid + side * (k * 2 - 1) * r * 1.15 + Vector3(0, r * (0.5 + 0.35 * sin(t * 18 + k)), 0)
		elif b.wind > 0:
			for k in 2:
				n.hands[k].visible = true
				n.hands[k].translation = mid - f3 * r * 0.4 + side * (k * 2 - 1) * r * 0.9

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
