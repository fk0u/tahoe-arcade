extends "res://scripts/games/arena.gd"
## Tank Buddy: every buddy rides a little tank. The stick drives and turns the hull (tracks: it turns before it
## goes), TEMBAK fires a shell from the barrel that bounces off walls once. Three hits and you are out; crates
## block shots. Last tank rolling wins the round (+3), every hit +1. Three rounds.

var shells = []    # {pos, vel, owner, bounces, life}
var crates = []    # Rect2
var marks = []     # [pos, age] scorch marks
const MAPS = [
	{"name": "Gurun", "art": "res://art/bg/tank_desert.svg", "bg": Color("3f3a2e"), "ground": Color("d6b98c"), "crate": Color("b45309"), "layout": [Rect2(560, 330, 110, 110), Rect2(1250, 330, 110, 110), Rect2(560, 690, 110, 110), Rect2(1250, 690, 110, 110), Rect2(905, 515, 110, 110)]},
	{"name": "Kota Tua", "art": "res://art/bg/tank_oldtown.svg", "bg": Color("1f2937"), "ground": Color("9ca3af"), "crate": Color("7f1d1d"), "layout": [Rect2(400, 300, 260, 90), Rect2(1260, 300, 260, 90), Rect2(400, 750, 260, 90), Rect2(1260, 750, 260, 90), Rect2(910, 420, 100, 300)]},
	{"name": "Hutan", "art": "res://art/bg/tank_forest.svg", "bg": Color("14532d"), "ground": Color("4d7c0f"), "crate": Color("713f12"), "layout": [Rect2(600, 250, 90, 90), Rect2(820, 600, 90, 90), Rect2(1100, 380, 90, 90), Rect2(1300, 720, 90, 90), Rect2(450, 720, 90, 90), Rect2(1500, 300, 90, 90), Rect2(980, 820, 90, 90)]},
	{"name": "Salju", "art": "res://art/bg/tank_snow.svg", "bg": Color("1e3a5f"), "ground": Color("e2e8f0"), "crate": Color("0369a1"), "layout": [Rect2(700, 470, 520, 70), Rect2(700, 600, 520, 70)]},
]
var map = MAPS[0]

func get_id() -> String: return "tank"

func setup() -> void:
	title = "Tank Buddy"; accent = Color("84cc16"); rounds = 3
	how_to = "Stik untuk jalan dan belok, TEMBAK untuk menembak. Peluru memantul sekali!"
	field = Rect2(110, 160, 1700, 820)
	drive = 1800.0; grip = 9.0
	v3 = View3D.new(self, Color("1f2937"), Toon.center(field))
	v3.aim(19.0, 26.0, 1.6)

func round_start() -> void:
	shells.clear(); marks.clear()
	map = MAPS[randi() % MAPS.size()]; map_name = map.name
	spawn_ring(330)
	for b in bodies.values():
		b.face = (Toon.center(field) - b.pos).normalized()
		b.hp = 3
	crates = map.layout.duplicate()
	_build_arena()

func play_start() -> void:
	Party.send_all({"v": "pad", "buttons": [{"id": "a", "label": "TEMBAK"}]})

func action(b, id: String) -> void:
	if id != "a" or b.cd > 0: return
	b.cd = 0.7; b.act = 0.12
	shells.append({"pos": b.pos + b.face * (BR + 30), "vel": b.face * 900.0, "owner": b, "bounces": 1, "life": 3.0})
	b.vel -= b.face * 160   # recoil
	Sfx.play("whoosh", 0.7)
	main.fx.burst(b.pos + b.face * (BR + 34), Color("fde68a"), 6, 260, 7)

func play_tick(dt: float) -> void:
	# tracks: the hull turns toward the stick first, then drives along where it faces
	for b in alive_bodies():
		if b.stick.length() > 0.2:
			var want = b.stick.angle()
			var cur = b.face.angle()
			var d = wrapf(want - cur, -PI, PI)
			b.face = Vector2.RIGHT.rotated(cur + clamp(d, -4.0 * dt, 4.0 * dt))
	var saved = {}
	for b in alive_bodies():
		saved[b.p.pid] = b.stick
		b.stick = b.face * b.stick.length() * max(0.0, b.face.dot(b.stick.normalized()) if b.stick.length() > 0.2 else 0.0)
	step_bodies(dt)
	for pid in saved: bodies[pid].stick = saved[pid]
	for b in alive_bodies():
		for r in crates: _push_out(b, r)
	for m in marks: m[1] += dt
	while marks.size() > 30: marks.pop_front()
	var keep = []
	for s in shells:
		s.life -= dt
		s.pos += s.vel * dt
		var hit_wall = false
		if s.pos.x < field.position.x or s.pos.x > field.end.x:
			s.vel.x = -s.vel.x; hit_wall = true
		if s.pos.y < field.position.y or s.pos.y > field.end.y:
			s.vel.y = -s.vel.y; hit_wall = true
		for r in crates:
			if r.has_point(s.pos):
				var c = Toon.center(r); var d = s.pos - c
				if abs(d.x) / r.size.x > abs(d.y) / r.size.y: s.vel.x = -s.vel.x
				else: s.vel.y = -s.vel.y
				hit_wall = true
		if hit_wall:
			s.bounces -= 1
			s.pos += s.vel * dt * 2
			if s.bounces < 0:
				_boom(s.pos, null); continue
			Sfx.play("tick", 0.6)
		var hit = null
		for b in alive_bodies():
			if (b != s.owner or s.bounces < 1) and b.pos.distance_to(s.pos) < BR + 10: hit = b
		if hit:
			_boom(s.pos, hit)
			hit.hp -= 1
			knock(hit, s.pos, 520, 0.3)
			s.owner.p.score += 1
			if hit.hp <= 0:
				hit.alive = false
				main.feedback(main.Tier.LARGE, hit.pos, hit.p.color)
				main.floater(hit.p.name + " HANCUR!", hit.pos + Vector2(0, -110), Color.white)
				var m = Party.wait("Tankmu hancur!", "Tunggu ronde berikutnya"); m["buzz"] = 400
				Party.send(hit.p, m)
			continue
		if s.life > 0: keep.append(s)
	shells = keep
	var alive = alive_bodies()
	if alive.size() <= (1 if bodies.size() > 1 else 0) or state_t > 75:
		set_state(S.REVEAL)

func _push_out(b, r: Rect2) -> void:
	var q = Vector2(clamp(b.pos.x, r.position.x, r.end.x), clamp(b.pos.y, r.position.y, r.end.y))
	var d = b.pos - q
	if d.length() < BR and d.length() > 0.01:
		var n = d.normalized()
		b.pos = q + n * BR
		b.vel -= n * min(0.0, b.vel.dot(n))

func _boom(pos: Vector2, hit) -> void:
	marks.append([pos, 0.0])
	main.feedback(main.Tier.MEDIUM if hit else main.Tier.SMALL, pos, Color("fb923c"))
	Sfx.play("boom" if hit else "hit", 1.0 if hit else 1.3)

func reveal_start() -> void:
	var alive = alive_bodies()
	var winner = alive[0].p if alive.size() == 1 else null
	if winner:
		winner.score += 3
		winner.emote = "dance"; winner.emote_until = OS.get_ticks_msec() + 2600
		Sfx.play("win")
	for b in bodies.values():
		Party.send(b.p, Party.result(0, "Menang ronde!" if b.p == winner else "Ronde selesai", "+3 poin" if b.p == winner else "", 200 if b.p == winner else 0))

var tanks3 = {}     # pid -> {hull, barrel}
var shell_nodes = []

## The 3D arena for the map: ground with patches, a low wall around it, crates or walls, and scenery outside.
func _build_arena() -> void:
	v3.clear(); nodes3.clear(); tanks3.clear(); shell_nodes.clear()
	var S = View3D.S
	v3.set_sky(map.bg.lightened(0.15))
	shadow_col = map.ground.darkened(0.3)
	var b = v3.builder()
	var rng = RandomNumberGenerator.new()
	rng.seed = 7
	var hw = field.size.x * S / 2; var hh = field.size.y * S / 2
	b.quad(Vector3(-90, -0.02, -70), Vector3(90, -0.02, -70), Vector3(90, -0.02, 70), Vector3(-90, -0.02, 70), map.bg.lightened(0.1), false)
	b.quad(Vector3(-hw, 0, -hh), Vector3(hw, 0, -hh), Vector3(hw, 0, hh), Vector3(-hw, 0, hh), map.ground, false)
	for i in 18:   # tyre tracks and patches
		var c = Vector3(rng.randf_range(-hw + 2, hw - 2), 0.01, rng.randf_range(-hh + 2, hh - 2))
		var rx = rng.randf_range(1.2, 2.6); var rz = rx * 0.5
		for k in 10:
			var a0 = TAU * k / 10; var a1 = TAU * (k + 1) / 10
			b.tri(c, c + Vector3(cos(a0) * rx, 0, sin(a0) * rz), c + Vector3(cos(a1) * rx, 0, sin(a1) * rz), map.ground.darkened(0.08), false)
	var wall = map.crate.darkened(0.35)
	b.box(Vector3(0, 0.5, -hh - 0.4), Vector3(hw + 0.8, 0.5, 0.4), wall)
	b.box(Vector3(0, 0.5, hh + 0.4), Vector3(hw + 0.8, 0.5, 0.4), wall)
	for sx in [-1, 1]: b.box(Vector3(sx * (hw + 0.4), 0.5, 0), Vector3(0.4, 0.5, hh), wall)
	for r in crates:
		var c = v3.p3(r.position + r.size / 2)
		var e = Vector3(r.size.x, 0, r.size.y) * S / 2
		if abs(r.size.x - r.size.y) < 12:   # wooden crate with planks
			var h = e.x
			b.box(c + Vector3(0, h, 0), Vector3(e.x, h, e.z), Color("b45309"))
			for k in [-1, 1]:
				b.box(c + Vector3(0, h + k * h * 0.6, 0), Vector3(e.x + 0.04, h * 0.12, e.z + 0.04), Color("78350f"))
				b.box(c + Vector3(k * e.x * 0.6, h, 0), Vector3(e.x * 0.12, h + 0.04, e.z + 0.04), Color("78350f"))
		else:
			b.box(c + Vector3(0, 0.9, 0), Vector3(e.x, 0.9, e.z), map.crate)
			b.box(c + Vector3(0, 1.85, 0), Vector3(e.x + 0.1, 0.08, e.z + 0.1), map.crate.lightened(0.2))
	# scenery behind the far wall and at the sides
	for k in 26:
		var x = rng.randf_range(-hw - 12, hw + 12)
		var z = -hh - rng.randf_range(2.5, 14)
		if k % 3 == 0:
			z = rng.randf_range(-hh, hh); x = (hw + rng.randf_range(2.5, 9)) * (1 if k % 2 == 0 else -1)
		var p = Vector3(x, 0, z)
		match map.name:
			"Gurun":
				if k % 2 == 0: b.ball(p + Vector3(0, 0.4, 0), Vector3(1.4, 0.8, 1.1), Color("a16207"), 3, 6)
				else:
					b.cyl(p + Vector3(0, 1.1, 0), Vector3.UP, 0.3, 1.1, Color("4d7c0f"), 6)
					b.cyl(p + Vector3(0.5, 1.4, 0), Vector3.UP, 0.18, 0.4, Color("4d7c0f"), 5)
			"Kota Tua":
				var h = rng.randf_range(2, 6)
				b.box(p + Vector3(0, h / 2, 0), Vector3(1.6, h / 2, 1.4), Color("78716c").darkened(rng.randf_range(0, 0.3)))
				b.cone(p + Vector3(0, h, 0), 1.4, 2.2, Color("9a3412"), 4)
			"Hutan":
				b.cyl(p + Vector3(0, 0.8, 0), Vector3.UP, 0.25, 0.8, Color("713f12"), 5)
				b.cone(p + Vector3(0, 1.4, 0), 2.6, 1.5, Color("166534").lightened(rng.randf_range(0, 0.15)), 7)
			_:
				b.cone(p + Vector3(0, 0, 0), 3.0, 1.3, Color("e2e8f0"), 7)
				b.cyl(p + Vector3(0, 0.3, 0), Vector3.UP, 0.2, 0.3, Color("713f12"), 5)
				b.cone(p + Vector3(0, 0.6, 0), 2.2, 1.2, Color("14532d"), 7)
	v3.add(b.commit(v3.mat))
	var sb = v3.builder()
	sb.ball(Vector3.ZERO, Vector3(0.28, 0.28, 0.42), Color("fde68a"), 3, 6)
	v3.meshes["shell"] = sb.commit(v3.mat)

## A low-poly tank in the buddy's colour, facing -Z: tracks with wheels, the hull, the hatch ring. The barrel is apart
## so it can kick back.
func _tank_meshes(col: Color) -> Array:
	var key = "tank" + col.to_html(false)
	if v3.meshes.has(key): return v3.meshes[key]
	var b = v3.builder()
	for sx in [-1, 1]:
		b.box(Vector3(sx * 1.0, 0.32, 0), Vector3(0.32, 0.32, 1.5), Color("1e293b"))
		for k in 4: b.cyl(Vector3(sx * 1.33, 0.3, -1.05 + k * 0.7), Vector3.RIGHT, 0.24, 0.03, Color("64748b"), 6)
	b.box(Vector3(0, 0.75, 0.05), Vector3(0.78, 0.3, 1.3), col.darkened(0.15))
	b.box(Vector3(0, 1.08, 0.15), Vector3(0.62, 0.06, 0.9), col.darkened(0.3))
	b.cyl(Vector3(0, 1.12, 0.15), Vector3.UP, 0.58, 0.06, col.darkened(0.45), 10)
	var bb = v3.builder()
	bb.cyl(Vector3(0, 0, -0.9), Vector3.BACK, 0.17, 0.9, col.darkened(0.5), 6)
	bb.cyl(Vector3(0, 0, -1.8), Vector3.BACK, 0.22, 0.1, Toon.INK, 6)
	v3.meshes[key] = [b.commit(v3.mat), bb.commit(v3.mat)]
	return v3.meshes[key]

func draw_back(_ci: CanvasItem) -> void: pass

func draw_stage() -> void:
	var alive = alive_bodies()
	for bd in alive:
		var pid = bd.p.pid
		if not tanks3.has(pid):
			var m = _tank_meshes(bd.p.color)
			tanks3[pid] = {"hull": v3.add(m[0]), "barrel": v3.add(m[1])}
		var tk = tanks3[pid]
		var yaw = atan2(-bd.face.x, -bd.face.y)
		var at = v3.p3(bd.pos)
		var bas = Basis(Vector3.UP, yaw)
		tk.hull.transform = Transform(bas, at)
		var kick = 0.35 * bd.act / 0.12
		tk.barrel.transform = Transform(bas, at + bas.xform(Vector3(0, 0.95, kick)))
		body3d(bd, Vector2.ZERO, 1.12, 26)
	for pid in tanks3:
		var on = bodies.has(pid) and bodies[pid].alive
		tanks3[pid].hull.visible = on; tanks3[pid].barrel.visible = on
	hide_unposed3d()
	while shell_nodes.size() < shells.size(): shell_nodes.append(v3.add(v3.meshes["shell"]))
	for i in shell_nodes.size():
		var n = shell_nodes[i]
		n.visible = i < shells.size()
		if n.visible:
			var sh = shells[i]
			n.transform = Transform(Basis(Vector3.UP, atan2(-sh.vel.x, -sh.vel.y)), v3.p3(sh.pos, 0.95))
	for bd in alive:
		overlay3d(bd, 1.12, 26)
		var top = v3.screen(v3.p3(bd.pos, 2.6))
		if top == null: continue
		for k in 3:   # hit points over the tank
			draw_circle(top + Vector2(-24 + k * 24, 0), 9, Toon.INK)
			draw_circle(top + Vector2(-24 + k * 24, 0), 6, Color("ef4444") if k < bd.hp else Color("475569"))
	if state == S.REVEAL:
		var s2 = ("%s menang ronde!" % alive[0].p.name) if alive.size() == 1 else "Seri!"
		var w2 = Toon.text_width(s2, 64) + 100
		Toon.panel(self, Rect2(960 - w2 / 2, 160, w2, 110), Color("facc15"), 55, 8, 10)
		Toon.text(self, s2, Vector2(960, 238), 64, Toon.INK, 0)

func bot_think(p) -> Array:
	var b = bodies.get(p.pid)
	if b == null or not b.alive: return []
	var tgt = bot_target(b)
	var d: Vector2 = tgt - b.pos
	# keep a firing distance: close in when far, circle when near
	var v = d.normalized() if d.length() > 420 else d.normalized().tangent() * (1 if int(p.joined_at) % 2 == 0 else -1)
	if d.length() < 420 and abs(b.face.angle_to(d)) > 0.25: v = d.normalized() * 0.3   # turn the hull to aim
	var out = [{"t": "stick", "x": v.x, "y": v.y}]
	if b.cd <= 0 and abs(b.face.angle_to(d)) < 0.18 and randf() < 0.6: out.append({"t": "btn", "id": "a", "down": true})
	return out
