extends "res://scripts/games/arena.gd"
## Sepak Bola: two teams (join order alternates), one ball. Run into the ball to dribble it, TENDANG to shoot
## (a short wind-up, power from your run-up). First team to 3 goals or the most after 90 seconds wins: +3 for
## each winner, +1 per goal for the scorer.

const BALL_R = 22.0
const GOAL_H = 260.0
var ball = {"pos": Vector2.ZERO, "vel": Vector2.ZERO, "z": 0.0, "vz": 0.0, "spin": 0.0}
var team = {}            # pid -> 0 (blue, attacks right) or 1 (red, attacks left)
var goals = [0, 0]
var last_touch = null
var flash_t = 0.0
var flash_team = 0
var _stuck = 0.0
const MAPS = [
	{"name": "Stadion GBK", "art": "res://art/bg/football_stadium.svg", "bg": Color("14532d"), "a": Color("16a34a"), "b": Color("15803d"), "line": Color(1, 1, 1, 0.85), "posts": []},
	{"name": "Pantai Senggigi", "art": "res://art/bg/football_beach.svg", "bg": Color("0284c7"), "a": Color("fde68a"), "b": Color("fcd34d"), "line": Color(1, 1, 1, 0.9), "posts": [Vector2(700, 380), Vector2(1220, 760)]},
	{"name": "Atap Gedung", "art": "res://art/bg/football_rooftop.svg", "bg": Color("1e293b"), "a": Color("475569"), "b": Color("3f4b5f"), "line": Color("facc15"), "posts": [Vector2(960, 330), Vector2(960, 810)]},
	{"name": "Lapangan Kampung", "art": "res://art/bg/football_kampung.svg", "bg": Color("365314"), "a": Color("65a30d"), "b": Color("4d7c0f"), "line": Color(1, 1, 1, 0.7), "posts": [Vector2(560, 570), Vector2(1360, 570)]},
]
var map = MAPS[0]
const TEAM_COL = [Color("38bdf8"), Color("f43f5e")]

func get_id() -> String: return "football"
func round_label() -> String: return "Kick off!"

func setup() -> void:
	title = "Sepak Bola"; accent = Color("22c55e"); rounds = 1
	how_to = "Lari ke bola untuk menggiring, TENDANG untuk menembak ke gawang lawan!"
	field = Rect2(120, 170, 1680, 800)
	v3 = View3D.new(self, Color("14532d"), Toon.center(field))
	v3.aim(19.0, 27.0, 1.6)

func round_start() -> void:
	goals = [0, 0]; team.clear()
	map = MAPS[randi() % MAPS.size()]; map_name = map.name
	var on = Party.online()
	for i in on.size(): team[on[i].pid] = i % 2
	_kickoff()
	_build_pitch()

func _kickoff() -> void:
	bodies.clear()
	var c = Toon.center(field)
	var n = [0, 0]
	for p in Party.online():
		var tm = team.get(p.pid, 0)
		var x = c.x + (-1 if tm == 0 else 1) * (260 + 160 * (n[tm] / 2))
		var y = c.y + (n[tm] % 2 * 2 - 1) * 150 * min(1, n[tm])
		bodies[p.pid] = new_body(p, Vector2(x, y))
		bodies[p.pid].face = Vector2.RIGHT if tm == 0 else Vector2.LEFT
		n[tm] += 1
	ball = {"pos": c, "vel": Vector2.ZERO, "z": 0.0, "vz": 0.0, "spin": 0.0}

func play_start() -> void:
	Party.send_all({"v": "pad", "buttons": [{"id": "a", "label": "TENDANG"}]})

func action(b, id: String) -> void:
	if id != "a" or b.cd > 0: return
	b.cd = 0.45; b.act = 0.18
	var to: Vector2 = ball.pos - b.pos
	if to.length() < BR + BALL_R + 40 and ball.z < 40:
		var dir = (b.face if b.stick.length() > 0.2 else to.normalized()).normalized()
		var power = 1250.0 + b.vel.length() * 0.5
		ball.vel = dir * power; ball.vz = 260.0; ball.spin = 12.0
		last_touch = b.p
		Sfx.play("hit", 0.8)
		main.feedback(main.Tier.SMALL, ball.pos, Color.white)
	else:
		Sfx.play("whoosh", 1.3)

func play_tick(dt: float) -> void:
	if flash_t > 0:
		flash_t -= dt
		if flash_t <= 0:
			if goals.max() >= 3: set_state(S.REVEAL)
			else: _kickoff()
		return
	step_bodies(dt)
	_posts_collide()
	# ball: rolls with friction, hops when kicked, dribbled by bodies running into it
	ball.pos += ball.vel * dt
	ball.vel *= exp(-(0.9 if ball.z > 0 else 1.6) * dt)
	ball.vz -= 1400 * dt; ball.z = max(0.0, ball.z + ball.vz * dt)
	if ball.z == 0 and ball.vz < 0: ball.vz = -ball.vz * 0.4 if ball.vz < -150 else 0.0
	ball.spin = lerp(ball.spin, ball.vel.length() / 40.0, min(1.0, dt * 4))
	for b in alive_bodies():
		var d: Vector2 = ball.pos - b.pos
		var dist = d.length()
		if dist < BR + BALL_R and dist > 0.01 and ball.z < 50:
			var n = d / dist
			ball.pos = b.pos + n * (BR + BALL_R)
			var rel = (b.vel - ball.vel).dot(n)
			if rel > 0: ball.vel += n * rel * 1.3
			last_touch = b.p
	# goals live in the middle of the left and right walls
	var c = Toon.center(field)
	var in_mouth = abs(ball.pos.y - c.y) < GOAL_H / 2
	if ball.pos.x < field.position.x + BALL_R and in_mouth: _goal(1)
	elif ball.pos.x > field.end.x - BALL_R and in_mouth: _goal(0)
	else:
		if ball.pos.x < field.position.x + BALL_R or ball.pos.x > field.end.x - BALL_R:
			ball.vel.x *= -0.7
			ball.pos.x = clamp(ball.pos.x, field.position.x + BALL_R, field.end.x - BALL_R)
		if ball.pos.y < field.position.y + BALL_R or ball.pos.y > field.end.y - BALL_R:
			ball.vel.y *= -0.7
			ball.pos.y = clamp(ball.pos.y, field.position.y + BALL_R, field.end.y - BALL_R)
	# a ball pinned in a corner under a scrum for 3 s is dropped back in the middle (like a referee's drop ball)
	var cornered = (ball.pos.x < field.position.x + 120 or ball.pos.x > field.end.x - 120) and (ball.pos.y < field.position.y + 120 or ball.pos.y > field.end.y - 120)
	_stuck = _stuck + dt if cornered and ball.vel.length() < 200 else 0.0
	if _stuck > 3.0:
		_stuck = 0.0
		ball.pos = Toon.center(field); ball.vel = Vector2.ZERO; ball.vz = 380.0; ball.z = 1.0
		main.floater("Bola dilempar ulang", ball.pos + Vector2(0, -80), Color.white, 44)
		Sfx.play("ok")
	if state_t > 90: set_state(S.REVEAL)

func _goal(tm: int) -> void:
	goals[tm] += 1
	flash_t = 2.2; flash_team = tm
	if last_touch and team.get(last_touch.pid, -1) == tm:
		last_touch.score += 1
		main.floater("GOL! " + last_touch.name, ball.pos + Vector2(0, -80), Color.white, 64)
	else:
		main.floater("GOL!", ball.pos + Vector2(0, -80), Color.white, 72)
	main.feedback(main.Tier.LARGE, ball.pos, TEAM_COL[tm])
	Sfx.play("win")
	for b in bodies.values():
		if team.get(b.p.pid, -1) == tm:
			b.p.emote = "dance"
			b.p.emote_until = OS.get_ticks_msec() + 2000
	ball.vel = Vector2.ZERO

func reveal_start() -> void:
	var win = -1
	if goals[0] != goals[1]: win = 0 if goals[0] > goals[1] else 1
	for p in Party.online():
		var tm = team.get(p.pid, -1)
		if tm == win: p.score += 3
		Party.send(p, Party.result(0, "Timmu menang!" if tm == win else ("Seri!" if win < 0 else "Timmu kalah"), "%d - %d" % goals, 200 if tm == win else 0))
	if win >= 0: Sfx.play("win")

var ball_node
var ball_shadow
var rings3 = {}   # pid -> team ring under the feet

## The 3D pitch for the map: mowed stripes, lines, goals with nets, stands with a crowd, and the map's obstacles.
func _build_pitch() -> void:
	v3.clear(); nodes3.clear(); rings3.clear()
	v3.set_sky(map.bg.lightened(0.25) if map.name != "Atap Gedung" else Color("0f172a"))
	shadow_col = map.b.darkened(0.35)
	var S = View3D.S
	var b = v3.builder()
	var rng = RandomNumberGenerator.new()
	rng.seed = 11
	var hw = field.size.x * S / 2; var hh = field.size.y * S / 2
	var outer = map.bg if map.name != "Pantai Senggigi" else Color("fde68a")
	b.quad(Vector3(-80, -0.02, -60), Vector3(80, -0.02, -60), Vector3(80, -0.02, 60), Vector3(-80, -0.02, 60), outer, false)
	if map.name == "Pantai Senggigi":
		b.quad(Vector3(-80, -0.01, -hh - 14), Vector3(80, -0.01, -hh - 14), Vector3(80, -0.01, -60), Vector3(-80, -0.01, -60), Color("0ea5e9"), false)
	for i in 12:
		var x0 = -hw + i * hw * 2 / 12; var x1 = x0 + hw * 2 / 12
		b.quad(Vector3(x0, 0, -hh - 1), Vector3(x1, 0, -hh - 1), Vector3(x1, 0, hh + 1), Vector3(x0, 0, hh + 1), map.a if i % 2 == 0 else map.b, false)
	var lc = Color(map.line.r, map.line.g, map.line.b)
	var w = 0.09
	var y = 0.02
	for z in [-hh, hh]: b.quad(Vector3(-hw, y, z - w), Vector3(hw, y, z - w), Vector3(hw, y, z + w), Vector3(-hw, y, z + w), lc, false)
	for x in [-hw, 0.0, hw]: b.quad(Vector3(x - w, y, -hh), Vector3(x + w, y, -hh), Vector3(x + w, y, hh), Vector3(x - w, y, hh), lc, false)
	for i in 32:
		var a0 = TAU * i / 32; var a1 = TAU * (i + 1) / 32; var r = 130 * S
		b.quad(Vector3(cos(a0) * (r - w), y, sin(a0) * (r - w)), Vector3(cos(a1) * (r - w), y, sin(a1) * (r - w)), Vector3(cos(a1) * (r + w), y, sin(a1) * (r + w)), Vector3(cos(a0) * (r + w), y, sin(a0) * (r + w)), lc, false)
	for sx in [-1, 1]:
		var gx = sx * hw
		var bx = gx - sx * 200 * S
		b.quad(Vector3(bx - w, y, -200 * S), Vector3(bx + w, y, -200 * S), Vector3(bx + w, y, 200 * S), Vector3(bx - w, y, 200 * S), lc, false)
		for z in [-200 * S, 200 * S]: b.quad(Vector3(min(gx, bx), y, z - w), Vector3(max(gx, bx), y, z - w), Vector3(max(gx, bx), y, z + w), Vector3(min(gx, bx), y, z + w), lc, false)
		# the goal: posts, bar and a net in the team's colour
		var gh = GOAL_H * S / 2
		var depth = 60 * S
		var col = TEAM_COL[0 if sx < 0 else 1]
		var back = gx + sx * depth
		for z in [-gh, gh]: b.cyl(Vector3(gx, 1.1, z), Vector3.UP, 0.13, 1.1, Color.white, 6)
		b.cyl(Vector3(gx, 2.2, 0), Vector3.BACK, 0.13, gh, Color.white, 6)
		b.quad(Vector3(back, 0, -gh), Vector3(back, 0, gh), Vector3(back, 2.0, gh), Vector3(back, 2.0, -gh), col.darkened(0.35))
		for z in [-gh, gh]: b.quad(Vector3(gx, 0, z), Vector3(back, 0, z), Vector3(back, 2.0, z), Vector3(gx, 2.2, z), col.darkened(0.45))
		b.quad(Vector3(gx, 2.2, -gh), Vector3(back, 2.0, -gh), Vector3(back, 2.0, gh), Vector3(gx, 2.2, gh), col.darkened(0.25))
	# stands on the far side and both ends, with a crowd
	var crowd_base = {"Stadion GBK": Color("1e293b"), "Pantai Senggigi": Color("0369a1"), "Atap Gedung": Color("334155"), "Lapangan Kampung": Color("78350f")}.get(map.name, Color("1e293b"))
	if map.name != "Atap Gedung":
		for tier in 4:
			var z = -hh - 3.0 - tier * 1.8
			b.box(Vector3(0, 0.4 + tier * 0.9, z), Vector3(hw + 4, 0.4 + tier * 0.9, 0.9), crowd_base.lightened(tier * 0.06))
			var x = -hw - 3
			while x < hw + 3:
				var c = Toon.PLAYER[rng.randi() % 8] if rng.randf() < 0.45 else crowd_base.lightened(rng.randf_range(0.3, 0.6))
				b.ball(Vector3(x, 1.25 + tier * 1.8, z), Vector3(0.45, 0.5, 0.45), c, 3, 6)
				x += rng.randf_range(0.8, 1.3)
		for sx in [-1, 1]:
			for tier in 3:
				var x = sx * (hw + 3.5 + tier * 1.8)
				b.box(Vector3(x, 0.4 + tier * 0.9, 0), Vector3(0.9, 0.4 + tier * 0.9, hh + 2), crowd_base.lightened(tier * 0.06))
				var z = -hh - 1
				while z < hh + 1:
					var c = Toon.PLAYER[rng.randi() % 8] if rng.randf() < 0.45 else crowd_base.lightened(rng.randf_range(0.3, 0.6))
					b.ball(Vector3(x, 1.25 + tier * 1.8, z), Vector3(0.45, 0.5, 0.45), c, 3, 6)
					z += rng.randf_range(0.8, 1.3)
	else:   # a rooftop: a railing and the city around
		for sx in [-1, 1]: b.box(Vector3(sx * (hw + 1.5), 0.6, 0), Vector3(0.1, 0.6, hh + 1.5), Color("facc15"))
		b.box(Vector3(0, 0.6, -hh - 1.5), Vector3(hw + 1.5, 0.6, 0.1), Color("facc15"))
		for k in 16:
			var x = -60 + k * 8 + rng.randf_range(-2, 2)
			var hgt = rng.randf_range(4, 18)
			b.box(Vector3(x, hgt / 2 - 8, -hh - 18 - rng.randf_range(0, 14)), Vector3(3, hgt / 2 + 8, 3), Color("1e293b").lightened(rng.randf_range(0, 0.2)))
	if map.name == "Lapangan Kampung":
		for k in 6:
			var x = -hw + k * hw * 0.4
			b.box(Vector3(x, 1.5, -hh - 14), Vector3(2.2, 1.5, 2), Color("fde68a").darkened(rng.randf_range(0, 0.2)))
			b.cone(Vector3(x, 3.0, -hh - 14), 3.2, 2.2, Color("b91c1c"), 4)
	for q in map.posts:   # obstacles: a palm, a chimney, a tree
		var p = v3.p3(q)
		b.cyl(p + Vector3(0, 1.4, 0), Vector3.UP, 34 * S, 1.4, map.b.darkened(0.45), 8)
		if map.name == "Pantai Senggigi":
			for k in 6:
				var a = TAU * k / 6
				b.tri(p + Vector3(0, 2.8, 0), p + Vector3(cos(a) * 2.2, 2.2, sin(a) * 2.2) + Vector3(cos(a + 0.5), 0, sin(a + 0.5)) * 0.6, p + Vector3(cos(a) * 2.2, 2.2, sin(a) * 2.2) - Vector3(cos(a + 0.5), 0, sin(a + 0.5)) * 0.6, Color("16a34a"))
		elif map.name == "Lapangan Kampung":
			b.ball(p + Vector3(0, 3.4, 0), Vector3(1.8, 1.5, 1.8), Color("15803d"), 4, 7)
	v3.add(b.commit(v3.mat))
	# the ball and the team rings
	var bb = v3.builder()
	bb.ball(Vector3.ZERO, Vector3.ONE * BALL_R * S, Color.white, 5, 8)
	for k in 5:
		var d = Vector3(cos(k * 1.3), sin(k * 2.1), cos(k * 0.7 + 1)).normalized() * BALL_R * S * 0.92
		bb.ball(d, Vector3.ONE * BALL_R * S * 0.3, Toon.INK, 2, 5)
	ball_node = v3.add(bb.commit(v3.mat))
	ball_shadow = v3.add(v3.disc_shadow(shadow_col))
	for tm in 2:
		var rb = v3.builder()
		for i in 20:
			var a0 = TAU * i / 20; var a1 = TAU * (i + 1) / 20
			var r0 = BR * S * 0.85; var r1 = BR * S * 1.05
			rb.quad(Vector3(cos(a0) * r0, 0, sin(a0) * r0), Vector3(cos(a1) * r0, 0, sin(a1) * r0), Vector3(cos(a1) * r1, 0, sin(a1) * r1), Vector3(cos(a0) * r1, 0, sin(a0) * r1), TEAM_COL[tm], false)
		v3.meshes["ring%d" % tm] = rb.commit(v3.mat)

func draw_back(_ci: CanvasItem) -> void: pass

func draw_stage() -> void:
	# scoreboard
	Toon.panel(self, Rect2(780, 40, 360, 96), Color("0b1220"), 30, 6, 6)
	Toon.text(self, str(goals[0]), Vector2(880, 118), 80, TEAM_COL[0], 0, 10)
	Toon.text(self, "-", Vector2(960, 112), 60, Color.white, 0)
	Toon.text(self, str(goals[1]), Vector2(1040, 118), 80, TEAM_COL[1], 0, 10)
	Toon.text(self, "%d" % max(0, 90 - int(state_t)) if state == S.PLAY else "", Vector2(960, 160), 26, Color.white, 0, 6)
	# 3D: players with their team ring, the ball in the air with its shadow
	for b in alive_bodies():
		var reach = b.face * BR * 1.3 if b.act > 0 else Vector2.ZERO
		body3d(b, reach)
		var pid = b.p.pid
		if not rings3.has(pid): rings3[pid] = v3.add(v3.meshes["ring%d" % team.get(pid, 0)])
		rings3[pid].translation = v3.p3(b.pos, 0.03)
	hide_unposed3d()
	for pid in rings3: rings3[pid].visible = bodies.has(pid) and bodies[pid].alive
	ball_node.translation = v3.p3(ball.pos, BALL_R * View3D.S + ball.z * View3D.S)
	ball_node.rotation = Vector3(t * ball.spin * 0.5, t * ball.spin * 0.3, 0) if ball.vel.length() > 20 else ball_node.rotation
	ball_shadow.transform = Transform(Basis().scaled(Vector3.ONE * BALL_R * View3D.S * (1.0 - ball.z / 400.0)), v3.p3(ball.pos, 0.025))
	for b in alive_bodies(): overlay3d(b)
	if flash_t > 0:
		var s = "GOL!"
		Toon.panel(self, Rect2(660, 420, 600, 170), TEAM_COL[flash_team], 60, 10, 14)
		Toon.text(self, s, Vector2(960, 548), 130, Color.white, 0, 16)
	if state == S.REVEAL:
		var s2 = "Seri %d - %d" % goals if goals[0] == goals[1] else ("Tim %s menang!" % ("Biru" if goals[0] > goals[1] else "Merah"))
		var w2 = Toon.text_width(s2, 64) + 100
		Toon.panel(self, Rect2(960 - w2 / 2, 420, w2, 110), Color("facc15"), 55, 8, 10)
		Toon.text(self, s2, Vector2(960, 498), 64, Toon.INK, 0)

func bot_target(b) -> Vector2:
	var tm = team.get(b.p.pid, 0)
	var goal = Vector2(field.end.x + 60, Toon.center(field).y) if tm == 0 else Vector2(field.position.x - 60, Toon.center(field).y)
	return ball.pos - (goal - ball.pos).normalized() * (BR + BALL_R + 6)   # get behind the ball, facing the goal

func bot_wants_action(b, _d: Vector2) -> bool:
	var tm = team.get(b.p.pid, 0)
	var goal = Vector2(field.end.x, Toon.center(field).y) if tm == 0 else Vector2(field.position.x, Toon.center(field).y)
	var to_ball = ball.pos - b.pos
	return to_ball.length() < BR + BALL_R + 30 and to_ball.normalized().dot((goal - ball.pos).normalized()) > 0.6 and randf() < 0.5

## Obstacles on some maps (a palm, a chimney, a tree): players and the ball bounce off them.
func _posts_collide() -> void:
	for q in map.posts:
		for b in alive_bodies():
			var d: Vector2 = b.pos - q
			if d.length() < BR + 34 and d.length() > 0.01:
				b.pos = q + d.normalized() * (BR + 34)
				b.vel -= d.normalized() * min(0.0, b.vel.dot(d.normalized()))
		var e: Vector2 = ball.pos - q
		if e.length() < BALL_R + 34 and e.length() > 0.01 and ball.z < 40:
			var n = e.normalized()
			ball.pos = q + n * (BALL_R + 34)
			ball.vel = ball.vel - 2.0 * ball.vel.dot(n) * n * (1.0 if ball.vel.dot(n) < 0 else 0.0)
