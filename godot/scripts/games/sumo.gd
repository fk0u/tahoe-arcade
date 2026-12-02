extends PartyGame
## Sumo Dorong: buddies on a sand ring. Steer with the phone stick, DORONG to charge. After 8 seconds the ring shrinks.
## Last buddy standing wins the round (+3). Three rounds.

const R := 52.0
var center = Vector2(960, 560)
var ring = 430.0
var bodies = {}   # pid -> {pos, vel, stick, alive, dash_at, pop, out_at}
var winner = null

func get_id() -> String: return "sumo"

func setup() -> void:
	title = "Sumo Dorong"; accent = Color("f43f5e"); rounds = 3
	how_to = "Gerakkan stik di HP, tekan DORONG untuk menyeruduk!"

func round_start() -> void:
	ring = 430.0; winner = null
	bodies.clear()
	var on = Party.online()
	for i in on.size():
		var a = TAU * i / on.size() - PI / 2
		bodies[on[i].pid] = {"pos": center + Vector2(cos(a), sin(a)) * 260, "vel": Vector2.ZERO, "stick": Vector2.ZERO, "alive": true, "dash_at": -9.0, "pop": 0.0, "p": on[i]}

func play_start() -> void:
	Party.send_all({"v": "pad", "buttons": [{"id": "a", "label": "DORONG"}]})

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
			if d.get("id") == "a" and d.get("down") and state == S.PLAY and b.alive and t - b.dash_at > 1.1:
				var dir: Vector2 = b.stick.normalized() if b.stick.length() > 0.1 else (center - b.pos).normalized()
				b.vel += dir * 950; b.dash_at = t; b.pop = 0.25
				Sfx.play("whoosh"); main.fx.burst(b.pos, Color("e7d3a7"), 10, 260, 9)

func play_tick(dt: float) -> void:
	if state_t > 8: ring = max(250.0, 430.0 - (state_t - 8) * 9)
	var list = bodies.values()
	for b in list:
		if not b.alive: continue
		b.vel += b.stick * 1150 * dt
		b.vel *= exp(-2.3 * dt)
		b.pos += b.vel * dt
		b.pop = max(0.0, b.pop - dt)
		if b.vel.length() > 400 and randf() < 0.3: main.fx.burst(b.pos + Vector2(0, R * 0.8), Color("e7d3a7"), 1, 80, 6)
	for i in list.size():
		for j in range(i + 1, list.size()):
			var a = list[i]; var b = list[j]
			if not a.alive or not b.alive: continue
			var d: Vector2 = b.pos - a.pos
			var dist = d.length()
			if dist <= 0 or dist >= R * 2: continue
			var n = d / dist
			var overlap = R * 2 - dist
			a.pos -= n * overlap / 2; b.pos += n * overlap / 2
			var rel: float = (a.vel - b.vel).dot(n)
			if rel > 0:
				var imp = rel * 1.15
				a.vel -= n * imp; b.vel += n * imp
				a.pop = 0.18; b.pop = 0.18
				var hit: Vector2 = (a.pos + b.pos) / 2
				main.feedback(main.Tier.MEDIUM if rel > 650 else main.Tier.SMALL, hit, Color.WHITE)
				Sfx.play("hit", 1.4 if rel < 650 else 0.9)
	var alive = []
	for b in list:
		if b.alive and b.pos.distance_to(center) > ring + R * 0.4:
			b.alive = false
			main.feedback(main.Tier.LARGE, b.pos, b.p.color)
			main.floater(b.p.name + " KELUAR!", b.pos + Vector2(0, -90), Color.WHITE)
			Sfx.play("boom")
			var m = Party.wait("Keluar ring!", "Tunggu ronde berikutnya"); m["buzz"] = 400
			Party.send(b.p, m)
		if b.alive: alive.append(b)
	if alive.size() <= (1 if list.size() > 1 else 0) or state_t > 50:
		if alive.size() > 0:
			alive.sort_custom(func(x, y): return x.pos.distance_to(center) < y.pos.distance_to(center))
			winner = alive[0].p
		set_state(S.REVEAL)

func reveal_start() -> void:
	if winner:
		winner.score += 3
		Sfx.play("win")
	for b in bodies.values():
		Party.send(b.p, Party.result(0, "Menang ronde!" if b.p == winner else "Kalah ronde", "+3 poin" if b.p == winner else "", 200 if b.p == winner else 0))

func draw_stage() -> void:
	# a festival night: lanterns and a crowd silhouette
	draw_rect(Rect2(0, 0, 1920, 1080), Color("1c1917"))
	for i in 14:
		var x = 70 + i * 135.0
		draw_line(Vector2(x, 0), Vector2(x, 40 + 10 * sin(i)), Color("78350f"), 3)
		draw_circle(Vector2(x, 70 + 10 * sin(i) + 4 * sin(t * 2 + i)), 26, Color("f97316") if i % 2 else Color("dc2626"))
		draw_circle(Vector2(x, 70 + 10 * sin(i) + 4 * sin(t * 2 + i)), 40, Color(1, 0.6, 0.2, 0.08))
	for i in 40:
		var x = i * 50.0
		draw_circle(Vector2(x, 1040 - abs(sin(t * 3 + i * 1.7)) * 10), 34, Color("0c0a09"))
	# ring: shadow, raised platform, straw edge, shrinking danger edge
	Toon.blob(self, center + Vector2(0, 30), 500, 500 * 0.72, Color("57534e"), 8)
	Toon.blob(self, center, 480, 480 * 0.72, Color("d6b98c"), 8)
	var ry = 0.72
	var edge = Toon.ellipse(center, ring, ring * ry, 64)
	edge.append(edge[0])
	draw_polyline(edge, Color("fef3c7"), 12, true)
	if ring < 430:
		draw_polyline(Toon.ellipse(center, 430, 430 * ry, 64), Color(0.95, 0.25, 0.3, 0.5 + 0.3 * sin(t * 8)), 6, true)
	draw_line(center + Vector2(-60, -20), center + Vector2(-60, 20), Color("78350f"), 8)
	draw_line(center + Vector2(60, -20), center + Vector2(60, 20), Color("78350f"), 8)
	# wrestlers (perspective: y squashed by ry)
	var draw_list = bodies.values().filter(func(b): return b.alive)
	draw_list.sort_custom(func(a, b): return a.pos.y < b.pos.y)
	for b in draw_list:
		var screen_pos = center + Vector2(b.pos.x - center.x, (b.pos.y - center.y) * ry)
		var speed: float = min(1.0, b.vel.length() / 900.0)
		var squash: float = 1.0 + speed * 0.2 + b.pop * 1.4
		var look: Vector2 = b.stick if b.stick.length() > 0.1 else (b.vel.normalized() if speed > 0.1 else Vector2.ZERO)
		var mood = 3 if t - b.dash_at < 0.4 else (1 if speed > 0.6 else 0)
		Toon.buddy(self, screen_pos + Vector2(0, -R * 0.9), R, b.p.color, t, squash, look, mood, b.p.joined_at % 7)
		if t - b.dash_at > 1.1 and state == S.PLAY:
			draw_arc(screen_pos + Vector2(0, R * 0.15), R * 1.05, 0, TAU, 32, Color(1, 1, 1, 0.5), 4, true)
		Toon.text(self, b.p.name.left(8), screen_pos + Vector2(0, R + 34), 26, Color.WHITE, 0, 6)
	if state == S.REVEAL:
		var s = ("%s menang ronde!" % winner.name) if winner else "Seri!"
		var w = Toon.text_width(s, 64) + 100
		Toon.panel(self, Rect2(960 - w / 2, 160, w, 110), Color("facc15"), 55, 8, 10)
		Toon.text(self, s, Vector2(960, 238), 64, Toon.INK, 0)
