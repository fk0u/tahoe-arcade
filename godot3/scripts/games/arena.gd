extends "res://scripts/games/party_game.gd"
## Shared top-down arena for stick games (football, tank, brawl): one body per player with the Sumo feel
## (drive and grip, inelastic shoves with a clinch, lean into effort, hands on whoever you push), walls, and drawing.

const BR = 46.0           # body radius
var field = Rect2(110, 150, 1700, 820)
var bodies = {}           # pid -> body
var drive = 3500.0
var grip = 8.0
var collide = true       # false: bodies pass through each other
var walls = true          # false: bodies can leave the field (brawl: falling off is a KO)

func new_body(p, pos: Vector2) -> Dictionary:
	return {"p": p, "pos": pos, "vel": Vector2.ZERO, "stick": Vector2.ZERO, "face": Vector2.RIGHT, "alive": true,
		"pop": 0.0, "lean": Vector2.ZERO, "push": null, "pushed": 0.0, "stun": 0.0, "cd": 0.0, "hp": 3, "act": 0.0}

## Places every online player around a ring (or at the given spots) and returns the bodies.
func spawn_ring(radius := 300.0) -> void:
	bodies.clear()
	var on = Party.online()
	for i in on.size():
		var a = TAU * i / max(1, on.size()) - PI
		bodies[on[i].pid] = new_body(on[i], Toon.center(field) + Vector2(cos(a), sin(a)) * radius)

func player_changed() -> void:
	for pid in bodies:
		if not Party.players.has(pid) or not Party.players[pid].online: bodies[pid].alive = false

## Phone input shared by every arena game: the stick, and "btn" presses passed to action(body, id).
func msg(p, d: Dictionary) -> void:
	var b = bodies.get(p.pid)
	if b == null: return
	match d.get("t"):
		"stick":
			var v = Vector2(float(d.get("x", 0)), float(d.get("y", 0))).limit_length(1.0)
			var m = v.length()
			b.stick = Vector2.ZERO if m < 0.2 else v / m * min(1.0, (m - 0.2) / 0.8)
		"btn":
			if d.get("down") and state == S.PLAY and b.alive and b.stun <= 0: action(b, str(d.get("id", "")))

func action(_b, _id: String) -> void: pass

## One physics step for every body. Call from play_tick (it substeps itself).
func step_bodies(dt: float) -> void:
	for _k in 2: _step(dt / 2.0)

func _step(dt: float) -> void:
	var list = bodies.values()
	for b in list:
		if not b.alive: continue
		for k in ["pop", "stun", "pushed", "cd", "act"]: b[k] = max(0.0, b[k] - dt)
		var dv: Vector2 = b.stick if b.stun <= 0 else Vector2.ZERO
		b.vel += dv * drive * dt
		b.vel *= exp(-grip * dt)
		b.pos += b.vel * dt
		if b.stick.length() > 0.2: b.face = b.face.linear_interpolate(b.stick.normalized(), min(1.0, dt * 14)).normalized()
		b.lean = b.lean.linear_interpolate(dv * 0.9 + b.vel / 2400.0, min(1.0, dt * 12))
		b.push = null
		if walls:
			var lo = field.position + Vector2(BR, BR)
			var hi = field.end - Vector2(BR, BR)
			if b.pos.x < lo.x or b.pos.x > hi.x:
				b.vel.x *= -0.4
				b.pos.x = clamp(b.pos.x, lo.x, hi.x)
			if b.pos.y < lo.y or b.pos.y > hi.y:
				b.vel.y *= -0.4
				b.pos.y = clamp(b.pos.y, lo.y, hi.y)
	for i in list.size():
		if not collide: break
		for j in range(i + 1, list.size()):
			var a = list[i]
			var b = list[j]
			if not a.alive or not b.alive: continue
			var d: Vector2 = b.pos - a.pos
			var dist = d.length()
			if dist <= 0.01 or dist >= BR * 2: continue
			var n = d / dist
			var overlap = BR * 2 - dist
			a.pos -= n * overlap * 0.5; b.pos += n * overlap * 0.5
			var rel: float = (a.vel - b.vel).dot(n)
			if rel > 0:
				a.vel -= n * rel / 2.0
				b.vel += n * rel / 2.0
				if rel > 200:
					a.pop = max(a.pop, 0.12)
					b.pop = max(b.pop, 0.12)
			var side = n.tangent()
			var slip: float = (a.vel - b.vel).dot(side)
			var g = slip * 0.5 * min(1.0, dt * 30.0)
			a.vel -= side * g; b.vel += side * g
			if a.stick.dot(n) > 0.3:
				a.push = b
				b.pushed = 0.15
			if b.stick.dot(-n) > 0.3:
				b.push = a
				a.pushed = 0.15
	for b in list:
		if b.alive and b.pushed > 0 and b.vel.length() > 70 and randf() < 0.3:
			main.fx.burst(b.pos + Vector2(0, BR * 0.8), Color(0.9, 0.9, 0.85), 1, 100, 6)

## Knocks a body away from a point (hits, explosions). Big hits stun.
func knock(b, from: Vector2, power: float, stun := 0.0) -> void:
	var dir = (b.pos - from).normalized() if b.pos.distance_to(from) > 1 else Vector2.UP
	b.vel += dir * power * 2.2   # grip is high, so a hit needs more speed to carry the same distance
	b.pop = 0.3; b.stun = max(b.stun, stun)

## Draws a body: shadow, lean, arms reaching into whoever it pushes (or along `reach` when acting), the buddy, name.
func draw_body(b, reach := Vector2.ZERO, size := BR) -> void:
	var feet = b.pos + Vector2(0, size)
	var speed: float = min(1.0, b.vel.length() / 900.0)
	var squash: float = 1.0 + speed * 0.15 + b.pop * 1.3
	var ang = clamp(b.lean.x * 0.5, -0.5, 0.5)
	var mood = 2 if b.stun > 0 else (3 if b.push != null or reach != Vector2.ZERO else (1 if b.pushed > 0 else 0))
	Toon.oval(self, feet + Vector2(0, 2), size, size * 0.3, Color(0, 0, 0, 0.25))
	draw_set_transform(feet, ang, Vector2.ONE)
	var hand = b.p.color.lightened(0.12)
	var mid = Vector2(0, -size * 0.95)
	var arms = []
	var to = Vector2.ZERO
	if reach != Vector2.ZERO: to = reach.rotated(-ang)
	elif b.push != null: to = (b.push.pos - b.pos).normalized().rotated(-ang) * size * 1.05
	if to != Vector2.ZERO:
		var u = to.normalized()
		for sx in [-1, 1]: arms.append(mid + to + u.tangent() * sx * size * 0.36)
	elif b.stun > 0:
		for sx in [-1, 1]: arms.append(mid + Vector2(sx * size * 1.1, -size * (0.5 + 0.35 * sin(t * 18 + sx))))
	for a in arms:
		draw_line(mid, a, Toon.INK, size * 0.34)
		draw_line(mid, a, hand, size * 0.22)
	Toon.buddy(self, Vector2(0, -size), size, b.p.color, t, squash, b.face, mood, b.p.joined_at % 7)
	for a in arms: Toon.blob(self, a, size * 0.24, size * 0.24, hand, 4)
	draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)
	if b.stun > 0:
		for k in 3:
			var a2 = t * 7 + k * TAU / 3
			Toon.star(self, feet + Vector2(cos(a2) * 40, -size * 2.3 + sin(a2) * 10), 11, Color("facc15"), 3)
	Toon.text(self, b.p.name.left(8), feet + Vector2(0, 40), 24, Color.white, 0, 6)

# ------------------------------------------------------------------ 3D (games that set v3 to a View3D)
const View3D = preload("res://scripts/games/view3d.gd")
var v3 = null
var nodes3 = {}        # pid -> {body, shadow, hands}
var shadow_col = Color(0, 0, 0)

## Poses a body's 3D buddy (made on first use): lean, squash, hands reaching (reach, px) or into whoever it pushes.
func body3d(b, reach := Vector2.ZERO, y := 0.0, size := BR) -> void:
	var pid = b.p.pid
	var r = size * View3D.S
	if not nodes3.has(pid):
		nodes3[pid] = {"body": v3.add(v3.buddy(b.p.color, r)), "shadow": v3.add(v3.disc_shadow(shadow_col)),
			"hands": [v3.add(v3.hand(b.p.color, r * 0.26)), v3.add(v3.hand(b.p.color, r * 0.26))], "seen": 0}
	var n = nodes3[pid]
	n.seen = Engine.get_frames_drawn()
	n.body.visible = true; n.shadow.visible = true
	var speed: float = min(1.0, b.vel.length() / 900.0)
	var squash: float = 1.0 + speed * 0.12 + b.pop * 1.2
	var lean = clamp(b.lean.x * 0.5, -0.5, 0.5)
	var feet = v3.p3(b.pos, y)
	View3D.pose(n.body, feet, b.face, squash, lean)
	n.shadow.transform = Transform(Basis().scaled(Vector3.ONE * r), feet + Vector3(0, 0.02, 0))
	var to = Vector2.ZERO
	if reach != Vector2.ZERO: to = reach
	elif b.push != null: to = (b.push.pos - b.pos).normalized() * size * 1.05
	var mid = feet + Vector3(0, r * 0.95, 0)
	for k in 2: n.hands[k].visible = false
	if to != Vector2.ZERO:
		var f3 = Vector3(to.x, 0, to.y) * View3D.S
		var side = Vector3(-f3.z, 0, f3.x).normalized()
		for k in 2:
			n.hands[k].visible = true
			n.hands[k].translation = mid + f3 + side * (k * 2 - 1) * r * 0.36
	elif b.stun > 0:
		for k in 2:
			n.hands[k].visible = true
			n.hands[k].translation = mid + Vector3((k * 2 - 1) * r * 1.1, r * (0.5 + 0.35 * sin(t * 18 + k)), 0)

## Hides the 3D buddies of bodies not posed this frame (left the game, knocked out).
func hide_unposed3d() -> void:
	var f = Engine.get_frames_drawn()
	for pid in nodes3:
		var n = nodes3[pid]
		if n.seen != f:
			n.body.visible = false; n.shadow.visible = false
			for h in n.hands: h.visible = false

## The 2D overlay of a 3D body: name under the feet, stars over a stunned head.
func overlay3d(b, y := 0.0, size := BR) -> void:
	var foot = v3.screen(v3.p3(b.pos, y))
	if foot == null: return
	if b.stun > 0:
		var top = v3.screen(v3.p3(b.pos, y + size * View3D.S * 2.5))
		if top != null:
			for k in 3:
				var a2 = t * 7 + k * TAU / 3
				Toon.star(self, top + Vector2(cos(a2) * 36, sin(a2) * 9), 11, Color("facc15"), 3)
	Toon.text(self, b.p.name.left(8), foot + Vector2(0, 40), 24, Color.white, 0, 6)

func alive_bodies() -> Array:
	var out = []
	for b in bodies.values():
		if b.alive: out.append(b)
	return out

func by_y(a, b): return a.pos.y < b.pos.y

## Bodies sorted back to front for drawing.
func draw_order() -> Array:
	var l = alive_bodies()
	l.sort_custom(self, "by_y")
	return l

# ------------------------------------------------------------------ AI
## Default arena bot: walk at the nearest rival, act when close. Games override bot_target / bot_wants_action.
func bot_think(p) -> Array:
	var b = bodies.get(p.pid)
	if b == null or not b.alive: return []
	var tgt = bot_target(b)
	var d: Vector2 = tgt - b.pos
	var v = d.normalized() * clamp(d.length() / 140.0, 0.35, 1.0)
	v = v.rotated(sin(t * 1.3 + p.joined_at) * 0.25)   # not a perfect line: a little human wobble
	var out = [{"t": "stick", "x": v.x, "y": v.y}]
	if bot_wants_action(b, d): out.append({"t": "btn", "id": "a", "down": true})
	return out

func bot_target(b) -> Vector2:
	var best = null
	for o in alive_bodies():
		if o != b and (best == null or o.pos.distance_to(b.pos) < best.pos.distance_to(b.pos)): best = o
	return best.pos if best else Toon.center(field)

func bot_wants_action(_b, d: Vector2) -> bool:
	return d.length() < BR * 3.0 and randf() < 0.35
