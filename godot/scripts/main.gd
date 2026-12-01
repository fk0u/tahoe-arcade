extends Node2D
## Tahoe Arcade: switches screens, routes the TV remote and phone messages, and owns the game feel (one feedback()
## call per event: trauma screen shake, hit-stop, particles, floating text, flash), after the game-feel skill.

const SCREENS := {
	"hub": "res://scripts/hub.gd",
	"lobby": "res://scripts/lobby.gd",
	"quiz": "res://scripts/games/quiz.gd",
	"reflex": "res://scripts/games/reflex.gd",
	"sumo": "res://scripts/games/sumo.gd",
	"race": "res://scripts/games/race.gd",
	"drift": "res://scripts/games/drift.gd",
	"results": "res://scripts/results.gd",
}

var stage = Node2D.new()
var fx = FxLayer.new()
var screen: Screen
var trauma = 0.0
var _clock = 0.0
var _stop_gen = 0
var _fps_t = 0.0

func _ready() -> void:
	get_tree().set_auto_accept_quit(false)
	get_tree().set_quit_on_go_back(false)
	add_child(stage)
	add_child(fx)
	fx.z_index = 100
	add_child(overlay)
	overlay.z_index = 200
	for kind in ["blip", "tick", "ok", "coin", "hit", "boom", "whoosh", "error", "win"]:
		Sfx.prewarm(kind)
	Room.message.connect(func(pid, data):
		var p = Party.players.get(pid)
		if p and screen: screen.msg(p, data))
	go("hub")

var overlay = Overlay.new()
var _busy = false

## Changes screen behind an iris wipe: the circle closes on the old screen, opens on the new one.
func go(name: String, args := {}) -> void:
	if screen == null:
		_swap(name, args); return
	if _busy: return
	_busy = true
	var tw = create_tween().set_ignore_time_scale(true)
	tw.tween_property(overlay, "iris", 0.0, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tw.tween_callback(func(): _swap(name, args))
	tw.tween_property(overlay, "iris", 1.0, 0.32).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func(): _busy = false)

func _swap(name: String, args: Dictionary) -> void:
	if screen:
		screen.queue_free()
	Engine.time_scale = 1.0
	screen = load(SCREENS[name]).new()
	screen.main = self
	stage.add_child(screen)
	screen.enter(args)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST or what == NOTIFICATION_WM_CLOSE_REQUEST:
		_key("back", true)

func _unhandled_input(e: InputEvent) -> void:
	if e.is_echo():
		return
	var map = {"ui_left": "left", "ui_right": "right", "ui_up": "up", "ui_down": "down", "ui_accept": "ok", "ui_cancel": "back"}
	for a in map:
		if e.is_action_pressed(a): _key(map[a], true); return
		if e.is_action_released(a): _key(map[a], false); return
	if e is InputEventKey and e.pressed and (e.keycode == KEY_BACK or e.keycode == KEY_ESCAPE):
		_key("back", true)

var _last_back = 0

func _key(action: String, pressed: bool) -> void:
	# Android reports one BACK press both as a go-back request and as a key event: act on it once
	if action == "back" and pressed:
		var now = Time.get_ticks_msec()
		if now - _last_back < 400: return
		_last_back = now
	if screen and screen.key(action, pressed):
		return
	if action == "back" and pressed:
		if screen.get_script().resource_path == SCREENS["hub"]:
			get_tree().quit()
		else:
			go("hub")

# ------------------------------------------------------------------ game feel
enum Tier { SMALL, MEDIUM, LARGE }

func feedback(tier: int, pos: Vector2, color: Color) -> void:
	match tier:
		Tier.SMALL:
			add_trauma(0.12); fx.burst(pos, color, 5, 300.0, 7.0)
		Tier.MEDIUM:
			add_trauma(0.4); fx.burst(pos, color, 14, 560.0, 10.0); fx.ring(pos, color); hit_stop(0.05); fx.flash(color, 0.15)
		_:
			add_trauma(0.85); fx.burst(pos, color, 40, 950.0, 13.0); fx.burst(pos, Color.WHITE, 12, 600.0, 7.0); fx.ring(pos, color); fx.ring(pos, Color.WHITE)
			hit_stop(0.12); fx.flash(color, 0.3)

func add_trauma(v: float) -> void:
	trauma = min(1.0, trauma + v)

## Freezes the game briefly on big impacts; only the newest freeze ends it, and it runs on real time.
func hit_stop(sec: float) -> void:
	_stop_gen += 1
	var gen = _stop_gen
	Engine.time_scale = 0.05
	await get_tree().create_timer(min(sec, 0.15), true, false, true).timeout
	if gen == _stop_gen:
		Engine.time_scale = 1.0

func floater(text: String, pos: Vector2, color: Color, size := 52) -> void:
	fx.floater(text, pos, color, size)

func _process(_dt: float) -> void:
	var real = 1.0 / max(1.0, Engine.get_frames_per_second())
	real = clamp(real, 0.0, 0.05)
	_clock += real
	trauma = max(0.0, trauma - 1.2 * real)
	var s = trauma * trauma
	var c = _clock * 30.0
	stage.position = Vector2(16.0 * s * (sin(c * 1.7) + sin(c * 1.1)) / 2.0, 10.0 * s * sin(c * 2.3))
	stage.rotation = 0.012 * s * sin(c * 1.3)
	fx.step(real)
	if OS.is_debug_build():
		_fps_t += real
		if _fps_t > 5.0:
			_fps_t = 0.0
			print("[perf] fps=%d draw_calls=%d objects=%d" % [Engine.get_frames_per_second(), Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.OBJECT_COUNT)])


class FxLayer extends Node2D:
	var parts: Array = []     # [pos, vel, life, max, size, color]
	var rings: Array = []     # [pos, age, color]
	var floats: Array = []    # [text, pos, life, color, size]
	var flash_color = Color.WHITE
	var flash_a = 0.0
	var _last_flash = 0

	func burst(pos: Vector2, color: Color, n: int, speed: float, size: float) -> void:
		for i in n:
			var a = randf() * TAU
			var v = Vector2(cos(a), sin(a)) * speed * randf_range(0.3, 1.0) + Vector2(0, -speed * 0.25)
			var life = randf_range(0.45, 0.95)
			parts.append([pos, v, life, life, size * randf_range(0.6, 1.4), color])
		while parts.size() > 500: parts.pop_front()

	func confetti() -> void:
		for i in 2:
			var life = 4.0
			parts.append([Vector2(randf() * 1920, -20), Vector2(randf_range(-120, 120), randf_range(200, 420)), life, life, randf_range(8, 15), Toon.PLAYER[randi() % 8]])

	func ring(pos: Vector2, color: Color) -> void:
		rings.append([pos, 0.0, color])

	## At most 3 flashes a second (WCAG 2.3.1).
	func flash(color: Color, a: float) -> void:
		var now = Time.get_ticks_msec()
		if now - _last_flash < 340: return
		_last_flash = now
		flash_color = color; flash_a = a

	func floater(text: String, pos: Vector2, color: Color, size: int) -> void:
		floats.append([text, pos, 1.3, color, size])

	func step(dt: float) -> void:
		for p in parts:
			p[2] -= dt; p[0] += p[1] * dt; p[1].y += 1000 * dt; p[1].x *= 0.985
		parts = parts.filter(func(p): return p[2] > 0)
		for r in rings: r[1] += dt
		rings = rings.filter(func(r): return r[1] < 0.45)
		for f in floats: f[2] -= dt; f[1].y -= 110 * dt
		floats = floats.filter(func(f): return f[2] > 0)
		flash_a = max(0.0, flash_a - 1.4 * dt)
		queue_redraw()

	func _draw() -> void:
		for p in parts:
			var k: float = p[2] / p[3]
			var c: Color = p[5]; c.a = min(1.0, k * 1.6)
			draw_circle(p[0], p[4] * max(0.3, k), c)
		for r in rings:
			var u: float = r[1] / 0.45
			var c: Color = r[2]; c.a = 1.0 - u
			draw_arc(r[0], 30 + 220 * u, 0, TAU, 48, c, 14 * (1.0 - u) + 2, true)
		for f in floats:
			var c: Color = f[3]; c.a = min(1.0, f[2] * 1.5)
			var pop: float = 1.0 + max(0.0, f[2] - 1.1) * 3.0
			Toon.text(self, f[0], f[1], int(f[4] * pop), c, 0, 10, Color(Toon.INK, c.a))
		if flash_a > 0:
			var c = flash_color; c.a = flash_a
			draw_rect(Rect2(-100, -100, 2120, 1280), c)


## Vignette (soft dark edges that pull the eye to the centre) and the iris wipe between screens.
class Overlay extends Node2D:
	var iris = 1.0:
		set(v): iris = v; queue_redraw()
	var _vig: Texture2D

	func _ready() -> void:
		var g = Gradient.new()
		g.set_color(0, Color(0, 0, 0, 0)); g.set_color(1, Color(0, 0, 0, 0.42))
		g.add_point(0.62, Color(0, 0, 0, 0))
		var tex = GradientTexture2D.new()
		tex.gradient = g; tex.fill = GradientTexture2D.FILL_RADIAL
		tex.fill_from = Vector2(0.5, 0.5); tex.fill_to = Vector2(1.08, 1.08)
		tex.width = 256; tex.height = 144
		_vig = tex

	func _draw() -> void:
		draw_texture_rect(_vig, Rect2(0, 0, 1920, 1080), false)
		if iris < 1.0:
			var r = 1150.0 * iris
			var c = Vector2(960, 540)
			# everything outside the circle is ink: a thick ring wide enough to cover the corners
			draw_arc(c, r + 700, 0, TAU, 72, Toon.INK, 1400, false)
			if r > 4: draw_arc(c, r, 0, TAU, 72, Color("facc15"), 10, true)
