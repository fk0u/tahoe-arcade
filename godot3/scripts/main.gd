extends Node2D
## Tahoe Arcade: switches screens behind an iris wipe, routes the TV remote and phone messages, and owns the game feel
## (one feedback() call per event: trauma screen shake, hit-stop, particles, rings, floating text, flash).

const SCREENS = {
	"hub": "res://scripts/hub.gd",
	"lobby": "res://scripts/lobby.gd",
	"quiz": "res://scripts/games/quiz.gd",
	"reflex": "res://scripts/games/reflex.gd",
	"sumo": "res://scripts/games/sumo.gd",
	"race": "res://scripts/games/race.gd",
	"drift": "res://scripts/games/drift.gd",
	"football": "res://scripts/games/football.gd",
	"tank": "res://scripts/games/tank.gd",
	"rally": "res://scripts/games/rally.gd",
	"brawl": "res://scripts/games/brawl.gd",
	"cards": "res://scripts/games/cards.gd",
	"chess": "res://scripts/games/chess.gd",
	"tycoon": "res://scripts/games/tycoon.gd",
	"shooter": "res://scripts/games/shooter.gd",
	"arcade": "res://scripts/games/arcade.gd",
	"bounce": "res://scripts/games/bounce.gd",
	"paint": "res://scripts/games/paint.gd",
	"kitchen": "res://scripts/games/kitchen.gd",
	"city": "res://scripts/games/city.gd",
	"kart": "res://scripts/games/kart.gd",
	"results": "res://scripts/results.gd",
}
enum Tier { SMALL, MEDIUM, LARGE }

var stage = Node2D.new()
var fx = preload("res://scripts/fx.gd").new()
var overlay = preload("res://scripts/overlay.gd").new()
var screen
var trauma = 0.0
var _clock = 0.0
var _stop_until = 0
var _last_back = 0
var _fps_t = 0.0
# iris: 1 open, 0 closed; _pending is the screen to show once the iris has closed
var _pending = null
var _iris_dir = 0
var _scripts = {}
var _swap_frames = 0
var _hold = 0

func _ready() -> void:
	get_tree().set_auto_accept_quit(false)
	get_tree().set_quit_on_go_back(false)
	add_child(stage)
	add_child(fx)
	fx.z_index = 100
	add_child(overlay)
	overlay.z_index = 200
	get_node("/root/Room").connect("message", self, "_on_message")
	Toon.prewarm()
	# load every screen now, not at the moment of switching (a first load stalled the TV for over a second)
	for k in SCREENS: _scripts[k] = load(SCREENS[k])
	var warm = Node2D.new()
	warm.set_script(preload("res://scripts/warm.gd"))
	add_child(warm)
	_swap("hub", {})

func _on_message(pid, data) -> void:
	var p = Party.players.get(pid)
	if p == null or not p.online: return
	# a phone used as the TV remote: works on every screen, exactly like the remote's keys
	if data.get("t") == "nav":
		var k = str(data.get("k", ""))
		if k in ["left", "right", "up", "down", "ok", "back"] and p == Party.lead(): _key(k, true)   # the room's lead holds the remote
		return
	if Party.handle(p, data): return
	if is_instance_valid(screen): screen.msg(p, data)

## Changes screen behind an iris wipe: the circle closes on the old screen, opens on the new one.
func go(name: String, args := {}) -> void:
	if _pending != null: return
	_pending = [name, args]
	_iris_dir = -1

func _swap(name: String, args: Dictionary) -> void:
	if is_instance_valid(screen):
		stage.remove_child(screen)   # gone this frame, not drawn alongside the new screen
		screen.queue_free()
	Engine.time_scale = 1.0
	_stop_until = 0
	var u0 = OS.get_ticks_usec()
	screen = (_scripts[name] if _scripts.has(name) else load(SCREENS[name])).new()
	var u1 = OS.get_ticks_usec()
	screen.main = self
	stage.add_child(screen)
	var u2 = OS.get_ticks_usec()
	screen.enter(args)
	if OS.is_debug_build(): print("[perf] swap %s new=%dus add=%dus enter=%dus" % [name, u1 - u0, u2 - u1, OS.get_ticks_usec() - u2])
	_swap_frames = 6

func _notification(what: int) -> void:
	if what == MainLoop.NOTIFICATION_WM_GO_BACK_REQUEST or what == MainLoop.NOTIFICATION_WM_QUIT_REQUEST:
		_key("back", true)

var _touch_from = null

func _unhandled_input(e: InputEvent) -> void:
	# touch screens (phones, tablets, touch TVs): swipe = arrows, tap = OK, two-finger tap = back
	if e is InputEventScreenTouch:
		if e.pressed:
			if e.index == 1: _key("back", true)
			elif e.index == 0: _touch_from = e.position
		elif e.index == 0 and _touch_from != null:
			var d: Vector2 = e.position - _touch_from
			_touch_from = null
			if d.length() < 60: _key("ok", true)
			elif abs(d.x) > abs(d.y): _key("left" if d.x > 0 else "right", true)   # content follows the finger
			else: _key("up" if d.y > 0 else "down", true)
		return
	if e is InputEventScreenDrag:
		return
	if e.is_echo():
		return
	var map = {"ui_left": "left", "ui_right": "right", "ui_up": "up", "ui_down": "down", "ui_accept": "ok", "ui_cancel": "back"}
	for a in map:
		if e.is_action_pressed(a):
			_key(map[a], true)
			return
		if e.is_action_released(a):
			_key(map[a], false)
			return
	if e is InputEventKey and e.pressed and (e.scancode == KEY_BACK or e.scancode == KEY_ESCAPE):
		_key("back", true)

func _key(action: String, pressed: bool) -> void:
	if _pending != null:
		return
	# Android reports one BACK press both as a go-back request and as a key event: act on it once
	if action == "back" and pressed:
		var now = OS.get_ticks_msec()
		if now - _last_back < 400: return
		_last_back = now
	if is_instance_valid(screen) and screen.key(action, pressed):
		return
	if action == "back" and pressed:
		if screen.get_script().resource_path == SCREENS["hub"]:
			get_tree().quit()
		else:
			go("hub")

# ------------------------------------------------------------------ game feel
func feedback(tier: int, pos: Vector2, color: Color) -> void:
	match tier:
		Tier.SMALL:
			add_trauma(0.12); fx.burst(pos, color, 5, 300.0, 7.0)
		Tier.MEDIUM:
			add_trauma(0.4); fx.burst(pos, color, 12, 560.0, 10.0); fx.ring(pos, color); hit_stop(0.05); fx.flash(color, 0.15)
		_:
			add_trauma(0.85); fx.burst(pos, color, 30, 950.0, 13.0); fx.burst(pos, Color.white, 10, 600.0, 7.0); fx.ring(pos, color); fx.ring(pos, Color.white)
			hit_stop(0.12); fx.flash(color, 0.3)

func add_trauma(v: float) -> void:
	trauma = min(1.0, trauma + v)

## Freezes the game briefly on big impacts. Measured in real time so the freeze itself cannot stretch it.
func hit_stop(sec: float) -> void:
	_stop_until = max(_stop_until, OS.get_ticks_msec() + int(min(sec, 0.15) * 1000))
	Engine.time_scale = 0.05

func floater(text: String, pos: Vector2, color: Color, size := 52) -> void:
	fx.floater(text, pos, color, size)

var _last_ms = 0
var _frame_us = 0
var _worst_us = 0

func _process(_dt: float) -> void:
	var fu = OS.get_ticks_usec()
	if _swap_frames > 0 and OS.is_debug_build():
		_swap_frames -= 1
		print("[perf] after swap frame=%dus tick=%dus draw=%dus" % [fu - _frame_us, screen.tick_us if is_instance_valid(screen) else 0, screen.draw_max_us if is_instance_valid(screen) else 0])
	if _frame_us > 0: _worst_us = max(_worst_us, fu - _frame_us)
	_frame_us = fu
	var now = OS.get_ticks_msec()
	var real = clamp((now - _last_ms) / 1000.0, 0.0, 0.05) if _last_ms > 0 else 0.0
	_last_ms = now
	_clock += real
	if _stop_until > 0 and now >= _stop_until:
		_stop_until = 0
		Engine.time_scale = 1.0
	trauma = max(0.0, trauma - 1.2 * real)
	var s = trauma * trauma
	var c = _clock * 30.0
	stage.position = Vector2(16.0 * s * (sin(c * 1.7) + sin(c * 1.1)) / 2.0, 10.0 * s * sin(c * 2.3))
	stage.rotation = 0.012 * s * sin(c * 1.3)
	fx.step(real)
	# iris wipe
	if _hold > 0:
		_hold -= 1
	elif _iris_dir != 0:
		overlay.iris = clamp(overlay.iris + _iris_dir * real / (0.22 if _iris_dir < 0 else 0.32), 0.0, 1.0)
		if _iris_dir < 0 and overlay.iris <= 0.0:
			_swap(_pending[0], _pending[1])
			_iris_dir = 1
			_hold = 3   # stay dark while the new screen pays for its first draws, then open smoothly
		elif _iris_dir > 0 and overlay.iris >= 1.0:
			_iris_dir = 0
			_pending = null
	_pace(real)
	if OS.is_debug_build():
		_fps_t += real
		if _fps_t > 5.0:
			_fps_t = 0.0
			print("[perf] worst_frame=%dms fx_parts=%d bakes_left=%d" % [_worst_us / 1000, fx.parts.size(), Toon._bake_queue.size()])
			_worst_us = 0
			if is_instance_valid(screen):
				print("[perf] screen=%s tick_max=%dus draw_max=%dus net_max=%dus msgs=%d send_q=%d" % [screen.get_script().resource_path.get_file(), screen.tick_max_us, screen.draw_max_us, Room.perf_max_us, Room.perf_msgs, Room._out.size()])
				screen.tick_max_us = 0; screen.draw_max_us = 0; Room.perf_max_us = 0; Room.perf_msgs = 0
			print("[perf] fps=%d process=%.1fms draw_calls=%d items=%d" % [Engine.get_frames_per_second(), Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.RENDER_2D_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_2D_ITEMS_IN_FRAME)])


# ------------------------------------------------------------------ frame pacing
# A TV that cannot hold 60 FPS (e.g. Mali-450 at 1080p) gets a steady 30 instead of jumping between 30 and 60,
# which reads as judder. Checked over the first seconds after start-up, once the buddy bakes are done.
var _pace_t = 0.0
var _pace_frames = 0
var _paced = false

func _pace(real: float) -> void:
	if _paced or not Toon._bake_queue.empty():
		return
	_pace_t += real
	_pace_frames += 1
	if _pace_t >= 4.0:
		_paced = true
		var fps = _pace_frames / _pace_t
		Engine.target_fps = 30 if fps < 50 else 60
		print("[perf] measured %.1f fps, target %d" % [fps, Engine.target_fps])
