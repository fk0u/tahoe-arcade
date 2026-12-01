extends Node2D
## Particles, impact rings, floating text and screen flash, drawn above the current screen. Pools are capped.

var parts = []     # [pos, vel, life, max, size, color]
var rings = []     # [pos, age, color]
var floats = []    # [text, pos, life, color, size]
var flash_color = Color.white
var flash_a = 0.0
var _last_flash = 0

func burst(pos: Vector2, color: Color, n: int, speed: float, size: float) -> void:
	for i in n:
		var a = randf() * TAU
		var v = Vector2(cos(a), sin(a)) * speed * rand_range(0.3, 1.0) + Vector2(0, -speed * 0.25)
		var life = rand_range(0.45, 0.95)
		parts.append([pos, v, life, life, size * rand_range(0.6, 1.4), color])
	while parts.size() > 300: parts.pop_front()

func confetti() -> void:
	if parts.size() > 260: return
	for i in 2:
		parts.append([Vector2(randf() * 1920, -20), Vector2(rand_range(-120, 120), rand_range(200, 420)), 4.0, 4.0, rand_range(8, 15), Toon.PLAYER[randi() % 8]])

func ring(pos: Vector2, color: Color) -> void:
	rings.append([pos, 0.0, color])
	if rings.size() > 12: rings.pop_front()

## At most 3 flashes a second (WCAG 2.3.1).
func flash(color: Color, a: float) -> void:
	var now = OS.get_ticks_msec()
	if now - _last_flash < 340: return
	_last_flash = now
	flash_color = color; flash_a = a

func floater(text: String, pos: Vector2, color: Color, size: int) -> void:
	floats.append([text, pos, 1.3, color, size])
	if floats.size() > 10: floats.pop_front()

func step(dt: float) -> void:
	var alive = []
	for p in parts:
		p[2] -= dt
		if p[2] > 0:
			p[0] += p[1] * dt
			p[1].y += 1000 * dt
			p[1].x *= 0.985
			alive.append(p)
	parts = alive
	var r2 = []
	for r in rings:
		r[1] += dt
		if r[1] < 0.45: r2.append(r)
	rings = r2
	var f2 = []
	for f in floats:
		f[2] -= dt
		f[1].y -= 110 * dt
		if f[2] > 0: f2.append(f)
	floats = f2
	flash_a = max(0.0, flash_a - 1.4 * dt)
	update()

func _draw() -> void:
	for p in parts:
		var k = p[2] / p[3]
		draw_circle(p[0], p[4] * max(0.3, k), Toon.alpha(p[5], min(1.0, k * 1.6)))
	for r in rings:
		var u = r[1] / 0.45
		draw_arc(r[0], 30 + 220 * u, 0, TAU, 40, Toon.alpha(r[2], 1.0 - u), 14 * (1.0 - u) + 2, true)
	for f in floats:
		var pop = 1.0 + max(0.0, f[2] - 1.1) * 3.0
		Toon.text(self, f[0], f[1], int(f[4] * pop), Toon.alpha(f[3], min(1.0, f[2] * 1.5)), 0, 10)
	if flash_a > 0:
		draw_rect(Rect2(-100, -100, 2120, 1280), Toon.alpha(flash_color, flash_a))
