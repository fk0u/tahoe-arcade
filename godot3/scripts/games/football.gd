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

func round_start() -> void:
	goals = [0, 0]; team.clear()
	map = MAPS[randi() % MAPS.size()]; map_name = map.name
	var on = Party.online()
	for i in on.size(): team[on[i].pid] = i % 2
	_kickoff()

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

## The pitch, its lines and the nets never change during a match: drawn once into the backdrop layer.
func draw_back(ci: CanvasItem) -> void:
	if map.has("art"): ci.draw_texture(art(map.art), Vector2.ZERO)
	else: ci.draw_rect(Rect2(0, 0, 1920, 1080), map.bg)
	for i in (0 if map.has("art") else 12):   # mowed stripes (painted maps bring their own grass)
		ci.draw_rect(Rect2(field.position.x + i * field.size.x / 12, field.position.y, field.size.x / 12, field.size.y), map.a if i % 2 == 0 else map.b)
	var c = Toon.center(field)
	var w: Color = map.line
	ci.draw_rect(field, w, false, 6)
	ci.draw_line(Vector2(c.x, field.position.y), Vector2(c.x, field.end.y), w, 6)
	ci.draw_arc(c, 130, 0, TAU, 48, w, 6, true)
	for sx in [-1, 1]:
		var gx = field.position.x if sx < 0 else field.end.x
		ci.draw_rect(Rect2(gx - (0 if sx < 0 else 200), c.y - 200, 200, 400), w, false, 6)
		# the goal: net behind the line in the team's colour
		var net = Rect2(gx - (60 if sx < 0 else 0), c.y - GOAL_H / 2, 60, GOAL_H)
		ci.draw_rect(net, Toon.alpha(TEAM_COL[0 if sx < 0 else 1], 0.35))
		for k in 7: ci.draw_line(Vector2(net.position.x, net.position.y + k * GOAL_H / 6), Vector2(net.end.x, net.position.y + k * GOAL_H / 6), Color(1, 1, 1, 0.4), 2)
		ci.draw_rect(net, Color.white, false, 8)

func draw_stage() -> void:
	# scoreboard
	Toon.panel(self, Rect2(780, 40, 360, 96), Color("0b1220"), 30, 6, 6)
	Toon.text(self, str(goals[0]), Vector2(880, 118), 80, TEAM_COL[0], 0, 10)
	Toon.text(self, "-", Vector2(960, 112), 60, Color.white, 0)
	Toon.text(self, str(goals[1]), Vector2(1040, 118), 80, TEAM_COL[1], 0, 10)
	Toon.text(self, "%d" % max(0, 90 - int(state_t)) if state == S.PLAY else "", Vector2(960, 160), 26, Color.white, 0, 6)
	# team rings under the players, then players and ball back to front
	for b in alive_bodies():
		draw_arc(b.pos + Vector2(0, BR), BR * 0.9, 0, TAU, 24, TEAM_COL[team.get(b.p.pid, 0)], 6, true)
	var drawn_ball = false
	for b in draw_order():
		if not drawn_ball and ball.pos.y < b.pos.y + BR:
			_ball()
			drawn_ball = true
		var reach = Vector2.ZERO
		if b.act > 0: reach = b.face * BR * 1.3
		draw_body(b, reach)
	if not drawn_ball: _ball()
	for q in map.posts: _post(q)
	if flash_t > 0:
		var s = "GOL!"
		Toon.panel(self, Rect2(660, 420, 600, 170), TEAM_COL[flash_team], 60, 10, 14)
		Toon.text(self, s, Vector2(960, 548), 130, Color.white, 0, 16)
	if state == S.REVEAL:
		var s2 = "Seri %d - %d" % goals if goals[0] == goals[1] else ("Tim %s menang!" % ("Biru" if goals[0] > goals[1] else "Merah"))
		var w2 = Toon.text_width(s2, 64) + 100
		Toon.panel(self, Rect2(960 - w2 / 2, 420, w2, 110), Color("facc15"), 55, 8, 10)
		Toon.text(self, s2, Vector2(960, 498), 64, Toon.INK, 0)

func _ball() -> void:
	var p = ball.pos
	Toon.oval(self, p + Vector2(0, BALL_R * 0.8), BALL_R * (1.0 - ball.z / 300.0), BALL_R * 0.35, Color(0, 0, 0, 0.3))
	var top = p - Vector2(0, ball.z)
	draw_circle(top, BALL_R + 3, Toon.INK)
	draw_circle(top, BALL_R, Color.white)
	var a = t * ball.spin
	for k in 3:
		var q = top + Vector2(cos(a + k * TAU / 3), sin(a + k * TAU / 3)) * BALL_R * 0.5
		draw_circle(q, BALL_R * 0.28, Toon.INK)

func bot_target(b) -> Vector2:
	var tm = team.get(b.p.pid, 0)
	var goal = Vector2(field.end.x + 60, Toon.center(field).y) if tm == 0 else Vector2(field.position.x - 60, Toon.center(field).y)
	return ball.pos - (goal - ball.pos).normalized() * (BR + BALL_R + 6)   # get behind the ball, facing the goal

func bot_wants_action(b, _d: Vector2) -> bool:
	var tm = team.get(b.p.pid, 0)
	var goal = Vector2(field.end.x, Toon.center(field).y) if tm == 0 else Vector2(field.position.x, Toon.center(field).y)
	var to_ball = ball.pos - b.pos
	return to_ball.length() < BR + BALL_R + 30 and to_ball.normalized().dot((goal - ball.pos).normalized()) > 0.6 and randf() < 0.5

## Obstacles on some maps: a palm, a chimney, a tree. Players and the ball bounce off them.
func _post(q: Vector2) -> void:
	Toon.oval(self, q + Vector2(0, 30), 46, 16, Color(0, 0, 0, 0.3))
	draw_circle(q, 34, Toon.INK)
	draw_circle(q, 28, map.b.darkened(0.45))
	draw_circle(q + Vector2(-8, -8), 10, Color(1, 1, 1, 0.25))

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
