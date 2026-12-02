extends "res://scripts/games/arena.gd"
## Pantul Bola: a round arena whose edge is split into one goal per player. Balls bounce around; keep them out of
## your goal by blocking with your body or PUKUL (a swat that fires the ball away). Let three in and you are out;
## your stretch of edge turns into wall. More balls join as time goes on. Last keeper standing wins (+3); every
## goal you score on someone else +1.

const BALL_R = 24.0
var center = Vector2(860, 560)
var radius = 400.0
var balls = []       # {pos, vel, last}
var lives = {}       # pid -> goals left
var seats = []       # players in edge order (index = goal slot)
var add_t = 0.0

func get_id() -> String: return "bounce"

func setup() -> void:
	title = "Pantul Bola"; accent = Color("06b6d4"); rounds = 1
	how_to = "Jaga gawangmu di tepi arena. Tangkis bola dengan badan atau PUKUL!"
	walls = false

func round_start() -> void:
	balls.clear(); lives.clear(); bodies.clear()
	seats = Party.online()
	for i in seats.size():
		var a = _slot_angle(i)
		bodies[seats[i].pid] = new_body(seats[i], center + Vector2(cos(a), sin(a)) * (radius - 80))
		bodies[seats[i].pid].face = Vector2(-cos(a), -sin(a))
		lives[seats[i].pid] = 3
	_add_ball(); add_t = 8.0
	map_name = ""

func play_start() -> void:
	Party.send_all({"v": "pad", "buttons": [{"id": "a", "label": "PUKUL"}]})

func _slot_angle(i: int) -> float:
	return TAU * (i + 0.5) / max(2, seats.size()) - PI / 2

func _slot_of(angle: float) -> int:
	var n = max(2, seats.size())
	return posmod(int(floor((angle + PI / 2) / TAU * n)), n)

func _add_ball() -> void:
	var a = randf() * TAU
	balls.append({"pos": center, "vel": Vector2(cos(a), sin(a)) * 420.0, "last": null})
	Sfx.play("ok", 1.5)

func action(b, id: String) -> void:
	if id != "a" or b.cd > 0: return
	b.cd = 0.45; b.act = 0.15
	Sfx.play("whoosh", 1.4)
	for ball in balls:
		var d: Vector2 = ball.pos - b.pos
		if d.length() < BR + BALL_R + 50:
			ball.vel = (d.normalized() + b.face * 0.6).normalized() * 900.0
			ball.last = b.p
			main.feedback(main.Tier.SMALL, ball.pos, b.p.color)
			Sfx.play("hit", 1.3)

func play_tick(dt: float) -> void:
	step_bodies(dt)
	# keepers stay inside the ring
	for b in alive_bodies():
		var off = b.pos - center
		if off.length() > radius - BR:
			b.pos = center + off.normalized() * (radius - BR)
			b.vel -= off.normalized() * max(0.0, b.vel.dot(off.normalized()))
	add_t -= dt
	if add_t <= 0 and balls.size() < 4:
		_add_ball(); add_t = 10.0
	for ball in balls:
		ball.vel = ball.vel.limit_length(1200.0)
		if ball.vel.length() < 300: ball.vel = ball.vel.normalized() * 300.0
		ball.pos += ball.vel * dt
		for b in alive_bodies():
			var d: Vector2 = ball.pos - b.pos
			if d.length() < BR + BALL_R and d.length() > 0.01:
				var n = d.normalized()
				ball.pos = b.pos + n * (BR + BALL_R)
				ball.vel = ball.vel - 2.0 * ball.vel.dot(n) * n * (1.0 if ball.vel.dot(n) < 0 else 0.0) + b.vel * 0.4
				ball.last = b.p
				b.pop = 0.15
		var off = ball.pos - center
		if off.length() > radius - BALL_R:
			var slot = _slot_of(off.angle())
			var owner_p = seats[slot] if slot < seats.size() else null
			var n2 = off.normalized()
			if owner_p and lives.get(owner_p.pid, 0) > 0 and bodies[owner_p.pid].alive:
				_goal(owner_p, ball)
				ball.pos = center; ball.vel = Vector2(cos(randf() * TAU), sin(randf() * TAU)) * 420.0; ball.last = null
			else:
				ball.pos = center + n2 * (radius - BALL_R)
				ball.vel = ball.vel - 2.0 * ball.vel.dot(n2) * n2
				Sfx.play("tick", 1.2)
	var alive = alive_bodies()
	if alive.size() <= (1 if bodies.size() > 1 else 0) or state_t > 120: set_state(S.REVEAL)

func _goal(p, ball) -> void:
	lives[p.pid] -= 1
	main.feedback(main.Tier.MEDIUM, ball.pos, p.color)
	main.floater("GOL ke %s!" % p.name, ball.pos + Vector2(0, -60), Color.white, 44)
	Sfx.play("boom", 1.3)
	if ball.last and ball.last != p: ball.last.score += 1
	if lives[p.pid] <= 0:
		bodies[p.pid].alive = false
		main.floater("%s KELUAR!" % p.name, bodies[p.pid].pos + Vector2(0, -100), Color.white)
		var m = Party.wait("Gawangmu jebol!", "Tunggu sampai selesai"); m["buzz"] = 400
		Party.send(p, m)

func reveal_start() -> void:
	var alive = alive_bodies()
	var winner = alive[0].p if alive.size() == 1 else null
	if winner:
		winner.score += 3
		winner.emote = "dance"; winner.emote_until = OS.get_ticks_msec() + 3000
	for b in bodies.values():
		Party.send(b.p, Party.result(1 if b.p == winner else 0, "Kiper terakhir!" if b.p == winner else "Selesai", "", 300 if b.p == winner else 0))
	Sfx.play("win")

# AI: stand between the nearest incoming ball and your goal, swat when close
func bot_think(p) -> Array:
	var b = bodies.get(p.pid)
	if b == null or not b.alive: return []
	var slot = seats.find(p)
	var home = center + Vector2(cos(_slot_angle(slot)), sin(_slot_angle(slot))) * (radius - 90)
	var tgt = home
	var best = null
	for ball in balls:
		var toward = (home - ball.pos).normalized().dot(ball.vel.normalized())
		if toward > 0.3 and (best == null or ball.pos.distance_to(home) < best.pos.distance_to(home)): best = ball
	if best: tgt = home.linear_interpolate(best.pos, 0.35)
	var d: Vector2 = tgt - b.pos
	var v = d.normalized() * clamp(d.length() / 80.0, 0.0, 1.0)
	var out = [{"t": "stick", "x": v.x, "y": v.y}]
	if best and best.pos.distance_to(b.pos) < BR + BALL_R + 40 and randf() < 0.6: out.append({"t": "btn", "id": "a", "down": true})
	return out

func draw_stage() -> void:
	draw_rect(Rect2(0, 0, 1920, 1080), Color("082f49"))
	Toon.blob(self, center + Vector2(0, 16), radius + 30, radius + 30, Color("0c4a6e"), 8)
	Toon.blob(self, center, radius + 20, radius + 20, Color("164e63"), 8)
	draw_circle(center, radius, Color("0e7490"))
	draw_arc(center, 90, 0, TAU, 48, Color(1, 1, 1, 0.15), 6, true)
	var n = max(2, seats.size())
	for i in n:
		var a0 = TAU * i / n - PI / 2
		var a1 = TAU * (i + 1) / n - PI / 2
		var p = seats[i] if i < seats.size() else null
		var open = p != null and lives.get(p.pid, 0) > 0
		var col = p.color if open else Color("475569")
		draw_arc(center, radius + 6, a0 + 0.03, a1 - 0.03, 24, col, 18 if open else 26, true)
		if p:
			var mid = center + Vector2(cos((a0 + a1) / 2), sin((a0 + a1) / 2)) * (radius + 60)
			for k in 3:
				draw_circle(mid + Vector2(-18 + k * 18, 0), 7, Color("ef4444") if k < lives.get(p.pid, 0) else Color("334155"))
	for ball in balls:
		Toon.oval(self, ball.pos + Vector2(0, BALL_R * 0.8), BALL_R, BALL_R * 0.35, Color(0, 0, 0, 0.3))
		draw_circle(ball.pos, BALL_R + 4, Toon.INK)
		draw_circle(ball.pos, BALL_R, Color("fde047") if ball.last == null else ball.last.color.lightened(0.3))
		draw_circle(ball.pos + Vector2(-7, -7), 7, Color(1, 1, 1, 0.6))
	for b in draw_order():
		draw_body(b, b.face * BR * 1.4 if b.act > 0 else Vector2.ZERO)
