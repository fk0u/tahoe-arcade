extends Node2D
## Tahoe Arcade — Godot 4 Pro 60 FPS Starter (engineered with .agents/skills: game-feel & input-systems)
## Features:
## - Trauma^2 summed-sine screen shake (never per-frame random jitter)
## - Overlapping-safe real-time hit-stop (ignore_time_scale = true)
## - Radial analog deadzone + response curve (input-systems)
## - 0.15s Action Buffer so early presses always register

@export var shake_decay: float = 1.4
@export var max_shake_offset: Vector2 = Vector2(12.0, 8.0)

var claw_x: float = 640.0
var claw_y: float = 150.0
var claw_vx: float = 0.0
var state: String = "idle" # idle | down | up
var score: int = 0
var capsules: Array = []

# game-feel state
var trauma: float = 0.0
var _shake_t: float = 0.0
var _hit_stop_id: int = 0

# input-systems action buffer
var _clock: float = 0.0
var _grab_buffered_at: float = -1.0
const BUFFER_WINDOW: float = 0.15

func _ready() -> void:
	randomize()
	_spawn_capsules()

func _spawn_capsules() -> void:
	capsules.clear()
	var colors := [
		Color("#a8ff1a"), Color("#ec4899"), Color("#2563eb"),
		Color("#eab308"), Color("#f8fafc"), Color("#fb923c"), Color("#8b5cf6")
	]
	for i in range(28):
		var row := i / 10
		var col := i % 10
		capsules.append({
			"pos": Vector2(180.0 + col * 100.0 + randf_range(-16.0, 16.0), 620.0 - row * 56.0),
			"r": 32.0,
			"color": colors[i % colors.size()],
			"alive": true
		})

func add_trauma(amount: float) -> void:
	trauma = clampf(trauma + amount, 0.0, 1.0)

func trigger_hit_stop(duration: float = 0.07, slow: float = 0.05) -> void:
	_hit_stop_id += 1
	var my_id := _hit_stop_id
	Engine.time_scale = slow
	await get_tree().create_timer(duration, true, false, true).timeout
	if my_id == _hit_stop_id:
		Engine.time_scale = 1.0

func apply_deadzone(axis: float, dead: float = 0.18, curve: float = 1.35) -> float:
	var mag := absf(axis)
	if mag <= dead:
		return 0.0
	var scaled := minf((mag - dead) / (1.0 - dead), 1.0)
	return signf(axis) * pow(scaled, curve)

func _process(delta: float) -> void:
	var real_dt := delta / maxf(Engine.time_scale, 0.0001)
	if trauma > 0.0:
		trauma = maxf(trauma - shake_decay * real_dt, 0.0)
		_shake_t += real_dt * 30.0
		var sh := trauma * trauma
		position = Vector2(max_shake_offset.x * sh * sin(_shake_t * 1.7), max_shake_offset.y * sh * sin(_shake_t * 2.3))
	else:
		position = Vector2.ZERO

	_clock += delta
	if Input.is_action_just_pressed("ui_accept"):
		_grab_buffered_at = _clock

	if state == "idle":
		var raw_dir := Input.get_axis("ui_left", "ui_right")
		var dir := apply_deadzone(raw_dir)
		claw_vx = lerpf(claw_vx, dir * 440.0, 10.0 * delta)
		claw_x = clampf(claw_x + claw_vx * delta, 160.0, 1120.0)
		if _grab_buffered_at >= 0.0 and (_clock - _grab_buffered_at) <= BUFFER_WINDOW:
			_grab_buffered_at = -1.0
			state = "down"
	elif state == "down":
		claw_y += 390.0 * delta
		if claw_y >= 540.0:
			var caught := false
			for c in capsules:
				if c["alive"] and c["pos"].distance_to(Vector2(claw_x, claw_y + 28.0)) < 58.0:
					c["alive"] = false
					score += 250
					caught = true
					add_trauma(0.45)
					trigger_hit_stop(0.06, 0.05)
					break
			if not caught:
				add_trauma(0.18)
			state = "up"
	elif state == "up":
		claw_y -= 350.0 * delta
		if claw_y <= 150.0:
			claw_y = 150.0
			state = "idle"
	queue_redraw()

func _draw() -> void:
	draw_rect(Rect2(0, 0, 1280, 720), Color("#8f99a8"))
	draw_rect(Rect2(0, 560, 1280, 160), Color("#48505e"))
	draw_line(Vector2(claw_x, 0), Vector2(claw_x, claw_y), Color("#1e293b"), 4.0)
	draw_rect(Rect2(claw_x - 16, claw_y, 32, 34), Color("#a8ff1a"))
	draw_line(Vector2(claw_x - 12, claw_y + 34), Vector2(claw_x - 28, claw_y + 72), Color("#1e293b"), 6.0)
	draw_line(Vector2(claw_x + 12, claw_y + 34), Vector2(claw_x + 28, claw_y + 72), Color("#1e293b"), 6.0)
	for c in capsules:
		if c["alive"]:
			draw_circle(c["pos"], c["r"], c["color"])
			draw_circle(c["pos"] + Vector2(-9, -10), 7.0, Color(1, 1, 1, 0.45))
