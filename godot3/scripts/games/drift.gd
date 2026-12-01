extends "res://scripts/screen.gd"
## Tahoe Drift: a solo highway run with the TV remote. Left/Right steer, OK/Up is nitro. Weave through traffic,
## grab coins, and chain near misses for a combo. Three hits and the run is over; the best score is kept.

const ROAD_L = 560.0
const ROAD_R = 1360.0
var car = Vector2(960, 860)
var vx = 0.0
var steer = 0
var speed = 600.0
var nitro = 1.0
var boosting = false
var dist = 0.0
var score = 0
var combo = 0
var lives = 3
var hurt = 0.0
var traffic = []   # {pos, color, speed, passed}
var coins = []
var spawn = 0.0
var over = false
var over_t = 0.0
var best = 0
var lean = 0.0

func enter(_a: Dictionary) -> void:
	var f = File.new()
	if f.file_exists("user://drift_best") and f.open("user://drift_best", File.READ) == OK:
		best = int(f.get_as_text()); f.close()

func key(a: String, pressed: bool) -> bool:
	if over:
		if pressed and a == "ok" and over_t > 1.0: main.go("drift")
		return a != "back"
	match a:
		"left":
			steer = -1 if pressed else (0 if steer == -1 else steer)
		"right":
			steer = 1 if pressed else (0 if steer == 1 else steer)
		"ok", "up":
			boosting = pressed and nitro > 0.1
			if pressed and boosting: Sfx.play("whoosh", 0.8)
		"back":
			return false
	return true

func tick(dt: float) -> void:
	if over:
		over_t += dt
		return
	var target = 600.0 + min(dist / 40.0, 500.0) + (500.0 if boosting else 0.0)
	speed = lerp(speed, target, 1.0 - exp(-2.0 * dt))
	if boosting:
		nitro = max(0.0, nitro - dt * 0.35)
		if nitro <= 0: boosting = false
		main.add_trauma(0.02)
		main.fx.burst(car + Vector2(rand_range(-20, 20), 90), Color("60a5fa"), 1, 200, 8)
	else:
		nitro = min(1.0, nitro + dt * 0.06)
	vx = lerp(vx, steer * 900.0, 1.0 - exp(-8.0 * dt))
	car.x = clamp(car.x + vx * dt, ROAD_L + 60, ROAD_R - 60)
	lean = lerp(lean, steer * 0.18, 1.0 - exp(-10.0 * dt))
	dist += speed * dt
	score += int(speed * dt / 10)
	hurt = max(0.0, hurt - dt)
	spawn -= dt
	if spawn <= 0:
		spawn = max(0.35, 1.2 - dist / 40000.0)
		var lane = randi() % 4
		var x = ROAD_L + 100 + lane * 200
		if randf() < 0.3:
			coins.append({"pos": Vector2(x, -60)})
		else:
			traffic.append({"pos": Vector2(x, -120), "color": Toon.PLAYER[randi() % 8], "speed": rand_range(250, 420), "passed": false})
	for c in traffic:
		c.pos.y += (speed - c.speed) * dt
		if not c.passed and c.pos.y > car.y + 120:
			c.passed = true
			if abs(c.pos.x - car.x) < 150:
				combo += 1
				score += 50 * combo
				main.floater("NYARIS! x%d" % combo, car + Vector2(0, -150), Color("facc15"), 40)
				Sfx.play("coin", 1.0 + combo * 0.05)
		if hurt <= 0 and abs(c.pos.x - car.x) < 88 and abs(c.pos.y - car.y) < 140:
			hurt = 1.5
			lives -= 1
			combo = 0
			speed *= 0.5
			main.feedback(main.Tier.LARGE, (c.pos + car) / 2, Color("f97316")); Sfx.play("boom")
			c.pos.y = 2000
			if lives <= 0: _game_over()
	traffic = _onscreen(traffic)
	for c in coins:
		c.pos.y += speed * dt
		if c.pos.distance_to(car) < 100:
			c.pos.y = 2000
			score += 100
			nitro = min(1.0, nitro + 0.2)
			main.feedback(main.Tier.SMALL, car + Vector2(0, -60), Color("facc15")); Sfx.play("coin", 1.2)
			main.floater("+100", car + Vector2(0, -120), Color("facc15"), 40)
	coins = _onscreen(coins)

func _game_over() -> void:
	over = true
	Sfx.play("error")
	if score > best:
		best = score
		var f = File.new()
		if f.open("user://drift_best", File.WRITE) == OK:
			f.store_string(str(best)); f.close()

func _draw() -> void:
	# grass, trees and the road scroll with distance
	draw_rect(Rect2(0, 0, 1920, 1080), Color("4d7c0f"))
	for k in 14:
		var y = fmod(k * 160 + dist * 0.9, 1240.0) - 160
		for side in [-1, 1]:
			var x = 960 + side * (560 + (k * 73) % 220)
			Toon.blob(self, Vector2(x, y + 30), 70, 26, Color(0, 0, 0, 0.25), 0)
			Toon.blob(self, Vector2(x, y), 64, 64, Color("166534"), 6)
			Toon.blob(self, Vector2(x - 14, y - 16), 30, 26, Color("22c55e"), 0)
	draw_rect(Rect2(ROAD_L - 30, 0, ROAD_R - ROAD_L + 60, 1080), Color("e5e7eb"))
	draw_rect(Rect2(ROAD_L, 0, ROAD_R - ROAD_L, 1080), Color("374151"))
	for k in 12:
		var y = fmod(k * 120 + dist, 1440.0) - 120
		for lane in 3:
			draw_rect(Rect2(ROAD_L + 200 + lane * 200 - 6, y, 12, 60), Color("f8fafc"))
		draw_rect(Rect2(ROAD_L - 30, y, 30, 60), Color("dc2626"))
		draw_rect(Rect2(ROAD_R, y, 30, 60), Color("dc2626"))
	for c in coins:
		var w = abs(cos(t * 5)) * 32 + 6
		draw_colored_polygon(Toon.ellipse(c.pos, w, 32), Color("facc15"))
		draw_polyline(Toon.ellipse(c.pos, w, 32), Toon.INK, 5, true)
	for c in traffic:
		_car(c.pos, c.color, 0.0, false)
	if not over and (hurt <= 0 or int(t * 12) % 2 == 0):
		_car(car, Color("f97316"), lean, true)
	# HUD
	Toon.panel(self, Rect2(40, 30, 420, 150), Color("111827"), 30, 6, 8)
	Toon.text(self, "SKOR", Vector2(70, 82), 30, Color("94a3b8"), -1)
	Toon.text(self, str(score), Vector2(70, 150), 64, Color.white, -1, 8)
	Toon.text(self, "TERBAIK %d" % best, Vector2(440, 82), 26, Color("facc15"), 1)
	for i in 3:
		Toon.mascot(self, Vector2(1560 + i * 100, 80), 32, Color("f97316") if i < lives else Color("374151"), t, 1.0, Vector2.ZERO, 0 if i < lives else 2)
	Toon.panel(self, Rect2(1500, 140, 380, 44), Color("111827"), 22, 5, 0)
	draw_colored_polygon(Toon.rounded(Rect2(1508, 148, 364 * nitro, 28), 14), Color("60a5fa") if not boosting else Color("facc15"))
	Toon.text(self, "NITRO", Vector2(1690, 173), 24, Color.white, 0, 5)
	Toon.text(self, "%d km/j" % int(speed / 6), Vector2(1880, 240), 40, Color.white, 1, 8)
	if combo > 1: Toon.text(self, "COMBO x%d" % combo, Vector2(960, 120), 54, Color("facc15"), 0, 10)
	if over:
		draw_rect(Rect2(0, 0, 1920, 1080), Color(0, 0, 0, 0.6))
		Toon.text(self, "TABRAKAN!", Vector2(960, 420), 120, Color("f97316"), 0, 18)
		Toon.text(self, "Skor %d   ·   Terbaik %d" % [score, best], Vector2(960, 520), 48, Color.white, 0, 10)
		if over_t > 1.0: Toon.text(self, "OK main lagi  ·  BACK ke konsol", Vector2(960, 620), 36, Color("cbd5e1"), 0, 8)
	elif dist < 2500:
		Toon.text(self, "Kiri/Kanan setir  ·  OK nitro", Vector2(960, 1040), 32, Color.white, 0, 8)

func _car(c: Vector2, col: Color, rot: float, mine: bool) -> void:
	draw_set_transform(c, rot, Vector2.ONE)
	draw_colored_polygon(Toon.rounded(Rect2(-56, -84 + 14, 112, 176), 30), Color(0, 0, 0, 0.35))
	Toon.panel(self, Rect2(-56, -90, 112, 176), col, 30, 6, 0)
	draw_colored_polygon(Toon.rounded(Rect2(-40, -58, 80, 46), 14), Color("bae6fd"))
	draw_colored_polygon(Toon.rounded(Rect2(-40, 30, 80, 30), 12), Color("7dd3fc"))
	draw_rect(Rect2(-36, -14, 72, 36), col.lightened(0.15))
	for sx in [-1, 1]:
		draw_rect(Rect2(sx * 56 - (10 if sx > 0 else 0), -70, 10, 40), Toon.INK)
		draw_rect(Rect2(sx * 56 - (10 if sx > 0 else 0), 30, 10, 40), Toon.INK)
	if mine:
		draw_circle(Vector2(-30, -88), 9, Color("fef9c3"))
		draw_circle(Vector2(30, -88), 9, Color("fef9c3"))
	else:
		draw_circle(Vector2(-30, 84), 8, Color("ef4444"))
		draw_circle(Vector2(30, 84), 8, Color("ef4444"))
	draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)


static func iclamp(v, a, b): return int(clamp(v, a, b))
static func iceil(v): return int(ceil(v))

func _onscreen(list: Array) -> Array:
	var out = []
	for c in list:
		if c.pos.y < 1300: out.append(c)
	return out
