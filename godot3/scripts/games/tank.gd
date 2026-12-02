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

func round_start() -> void:
	shells.clear(); marks.clear()
	map = MAPS[randi() % MAPS.size()]; map_name = map.name
	spawn_ring(330)
	for b in bodies.values():
		b.face = (Toon.center(field) - b.pos).normalized()
		b.hp = 3
	crates = map.layout.duplicate()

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

## The ground never changes within a round: drawn once into the backdrop layer (painted art when the map has it).
func draw_back(ci: CanvasItem) -> void:
	if map.has("art"):
		ci.draw_texture(art(map.art), Vector2.ZERO)
		return
	ci.draw_rect(Rect2(0, 0, 1920, 1080), map.bg)
	ci.draw_rect(field, map.ground)
	for i in 14:   # tire tracks and patches on the dirt
		Toon.oval(ci, Vector2(field.position.x + fmod(i * 397.0, field.size.x), field.position.y + fmod(i * 233.0, field.size.y)), 90, 40, Color(0, 0, 0, 0.05))
	ci.draw_rect(field, Toon.INK, false, 10)

func draw_stage() -> void:
	for m in marks:
		Toon.oval(self, m[0], 46, 24, Color(0.1, 0.08, 0.05, 0.35 * max(0.0, 1.0 - m[1] / 20.0)))
	for r in crates:
		if abs(r.size.x - r.size.y) < 12:   # square blocks are wooden crates; long ones stay walls in the map's colour
			draw_rect(Rect2(r.position + Vector2(8, 10), r.size), Color(0, 0, 0, 0.3))
			draw_texture_rect(art("res://art/props/peti.svg"), r, false)
		else:
			Toon.panel(self, r, map.crate, 12, 6, 8)
			draw_line(r.position + Vector2(14, 14), r.end - Vector2(14, 14), map.crate.darkened(0.4), 8)
			draw_line(Vector2(r.end.x - 14, r.position.y + 14), Vector2(r.position.x + 14, r.end.y - 14), map.crate.darkened(0.4), 8)
	for b in draw_order():
		_tank(b)
	for s in shells:
		draw_circle(s.pos, 13, Toon.INK)
		draw_circle(s.pos, 9, Color("fde68a"))
		draw_line(s.pos, s.pos - s.vel.normalized() * 34, Color(1, 0.9, 0.5, 0.5), 8)
	if state == S.REVEAL:
		var alive = alive_bodies()
		var s2 = ("%s menang ronde!" % alive[0].p.name) if alive.size() == 1 else "Seri!"
		var w2 = Toon.text_width(s2, 64) + 100
		Toon.panel(self, Rect2(960 - w2 / 2, 160, w2, 110), Color("facc15"), 55, 8, 10)
		Toon.text(self, s2, Vector2(960, 238), 64, Toon.INK, 0)

## Hull and tracks rotate with the facing, the buddy rides in the hatch, the barrel kicks back when firing.
func _tank(b) -> void:
	var col: Color = b.p.color
	var ang = b.face.angle()
	Toon.oval(self, b.pos + Vector2(0, 30), 70, 26, Color(0, 0, 0, 0.3))
	draw_set_transform(b.pos + Vector2(0, 10), ang, Vector2(1, 0.8))
	var roll = fmod(t * b.vel.length() / 20.0, 16.0)
	for sy in [-1, 1]:
		draw_colored_polygon(Toon.rounded(Rect2(-60, sy * 40 - 14, 120, 28), 12), Toon.INK)
		for k in 8: draw_line(Vector2(-54 + k * 16 + roll - 8, sy * 40 - 12), Vector2(-54 + k * 16 + roll - 8, sy * 40 + 12), Color("475569"), 4)
	draw_colored_polygon(Toon.rounded(Rect2(-52, -36, 104, 72), 18), Toon.INK)
	draw_colored_polygon(Toon.rounded(Rect2(-48, -32, 96, 64), 16), col.darkened(0.2))
	var kick = 14.0 * b.act / 0.12
	draw_line(Vector2(10 - kick, 0), Vector2(82 - kick, 0), Toon.INK, 22)
	draw_line(Vector2(12 - kick, 0), Vector2(80 - kick, 0), col.darkened(0.45), 14)
	draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)
	var mood = 2 if b.stun > 0 else (3 if b.act > 0 else 0)
	Toon.buddy(self, b.pos + Vector2(0, -44), 30, col, t, 1.0 + b.pop, b.face, mood, b.p.joined_at % 7)
	for k in 3:   # hit points
		draw_circle(b.pos + Vector2(-24 + k * 24, 62), 9, Toon.INK)
		draw_circle(b.pos + Vector2(-24 + k * 24, 62), 6, Color("ef4444") if k < b.hp else Color("475569"))
	Toon.text(self, b.p.name.left(8), b.pos + Vector2(0, 98), 24, Color.white, 0, 6)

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
