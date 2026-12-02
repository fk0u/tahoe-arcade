extends "res://scripts/screen.gd"
## Shared flow for party games: intro with a 3-2-1 countdown, play, reveal, next round, then the results screen.
## Subclasses fill in the hooks and draw their own stage; the scoreboard strip and countdown are drawn here.

enum S { INTRO, PLAY, REVEAL }
var state = S.INTRO
var state_t = 0.0
var round_no = 0
var rounds = 1
var title = ""
var how_to = ""
var accent = Color("38bdf8")
var map_name = ""
var hud = true      # the title chip and score strip; board games draw their own   # shown under the how-to during the countdown
var _last_count = 4

func enter(_args: Dictionary) -> void:
	get_node("/root/Party").connect("changed", self, "_on_party")
	setup()
	next_round()

func _exit_tree() -> void:
	if get_node("/root/Party").is_connected("changed", self, "_on_party"): get_node("/root/Party").disconnect("changed", self, "_on_party")

func _on_party() -> void:
	player_changed()

func key(a: String, pressed: bool) -> bool:
	if a == "back" and pressed:
		main.go("lobby", {"pick": get_id()})
		return true
	return remote(a, pressed)

# AI players: every 0.1 s each bot gets bot_think(p), which returns the messages a phone would have sent
var _bot_t = 0.0
func bot_think(_p) -> Array: return []

func _bots(dt: float) -> void:
	_bot_t += dt
	if _bot_t < 0.1: return
	_bot_t = 0.0
	for p in Party.online():
		if p.bot:
			for d in bot_think(p): msg(p, d)

# hooks
func get_id() -> String: return ""
func setup() -> void: pass
func round_start() -> void: pass
func play_start() -> void: pass
func play_tick(_dt: float) -> void: pass
func reveal_start() -> void: pass
func reveal_seconds() -> float: return 3.0
func draw_stage() -> void: pass
func remote(_a: String, _pressed: bool) -> bool: return true
func player_changed() -> void: pass
func round_label() -> String: return "Ronde %d" % round_no

func next_round() -> void:
	round_no += 1
	set_state(S.INTRO)
	_last_count = 4
	round_start()
	static_dirty = true   # a new round may bring a new map: redraw the static backdrop
	Party.send_all(Party.wait(round_label(), "Lihat layar TV"))

func set_state(s: int) -> void:
	state = s; state_t = 0.0
	match s:
		S.PLAY:
			play_start()
		S.REVEAL:
			reveal_start()

func finish() -> void:
	main.go("results", {"game": get_id(), "title": title})

var _empty_t = 0.0

## Longest a round may run before the safety net ends it.
func max_play() -> float: return 150.0

func tick(dt: float) -> void:
	state_t += dt
	_empty_t = _empty_t + dt if Party.humans() == 0 else 0.0
	if _empty_t > 6.0:
		main.go("lobby", {"pick": get_id()})
		return
	match state:
		S.INTRO:
			var n = 3 - int(state_t)
			if n != _last_count and n > 0:
				_last_count = n
				Sfx.play("tick", 1.0 + (3 - n) * 0.12)
			if state_t >= 3.0:
				Sfx.play("ok", 1.4)
				set_state(S.PLAY)
		S.PLAY:
			_bots(dt)
			play_tick(dt)
			# safety nets: a round never hangs (lost messages, a stuck rule) and an empty room returns to the lobby
			if state == S.PLAY and state_t > max_play(): set_state(S.REVEAL)
		S.REVEAL:
			if state_t >= reveal_seconds():
				if round_no >= rounds: finish()
				else: next_round()

func _draw() -> void:
	var _a = OS.get_ticks_usec()
	_draw_all()
	draw_max_us = max(draw_max_us, OS.get_ticks_usec() - _a)

func _draw_all() -> void:
	draw_stage()
	_go_banner()
	if hud:
		# header
		Toon.panel(self, Rect2(60, 34, Toon.text_width(title.to_upper(), 34) + 60, 66), accent, 33, 6, 6)
		Toon.text(self, title.to_upper(), Vector2(90, 80), 34, Toon.INK, -1)
		if rounds > 1:
			Toon.text(self, "Ronde %d/%d" % [round_no, rounds], Vector2(1860, 80), 34, Color.white, 1, 8)
		# scoreboard
		var x = 70.0
		for p in Party.online():
			var label = "%s  %d" % [p.name.left(8), shown_score(p)]
			var w = Toon.text_width(label, 28) + 90
			Toon.panel(self, Rect2(x, 1000, w, 58), Color("111a2e"), 29, 5, 0)
			Toon.buddy(self, Vector2(x + 34, 1012), 20, p.color, t)
			Toon.text(self, label, Vector2(x + 64, 1040), 28, Color.white, -1)
			x += w + 16
	if state == S.INTRO:
		draw_rect(Rect2(0, 0, 1920, 1080), Color(0, 0, 0, 0.45))
		Toon.text(self, round_label(), Vector2(960, 380), 90, Color.white, 0, 16)
		Toon.text(self, how_to, Vector2(960, 460), 36, Color("e2e8f0"), 0, 8)
		if map_name != "": Toon.text(self, "Peta: " + map_name, Vector2(960, 860), 40, Color("facc15"), 0, 10)
		var n = 3 - int(state_t)
		var u = fmod(state_t, 1.0)
		var s = 1.8 - 0.8 * min(1.0, u / 0.2) if u < 0.2 else 1.0
		draw_circle(Vector2(960, 640), 110 * s, accent)
		draw_arc(Vector2(960, 640), 110 * s, 0, TAU, 48, Toon.INK, 10, true)
		draw_arc(Vector2(960, 640), 130, -PI / 2, -PI / 2 + TAU * (1.0 - u), 48, Color.white, 8, true)
		Toon.text(self, str(max(1, n)), Vector2(960, 640 + 50 * s), int(150 * s), Color.white, 0, 14)

func shown_score(p) -> int: return p.score

func _go_banner() -> void:
	if state != S.PLAY or state_t > 0.6: return
	var u = state_t / 0.6
	var s = 0.6 + 0.6 * min(1.0, u * 4.0) - 0.2 * min(1.0, u * 4.0) * (1.0 - u)
	var a = 1.0 if u < 0.7 else (1.0 - (u - 0.7) / 0.3)
	draw_set_transform(Vector2(960, 540), -0.06, Vector2(s, s))
	Toon.panel(self, Rect2(-300, -90, 600, 180), Toon.alpha(accent, a), 60, 10, 14)
	Toon.text(self, "MULAI!", Vector2(0, 45), 120, Color(1, 1, 1, a), 0, 16)
	draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)


static func iclamp(v, a, b): return int(clamp(v, a, b))
static func iceil(v): return int(ceil(v))
