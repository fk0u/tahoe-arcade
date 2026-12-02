extends "res://scripts/games/party_game.gd"
## Balap Ketuk: a side-scrolling sprint. Every tap is a step; 9+ taps a second lights TURBO (double steps).
## First to 120 steps wins, or the furthest after 20 seconds. Places score 5, 3, 2, 1.

const GOAL = 120
const TIME = 20.0
var steps = {}     # pid -> steps
var taps = {}      # pid -> [second, count]
var finished = []
var cam = 0.0

func get_id() -> String: return "race"
func round_label() -> String: return "Siap..."

func setup() -> void:
	title = "Balap Ketuk"; accent = Color("a855f7"); rounds = 1
	how_to = "Ketuk tombol di HP secepatnya. 9 ketukan per detik = TURBO!"

func round_start() -> void:
	steps.clear(); finished.clear(); taps.clear()
	for p in Party.online(): steps[p.pid] = 0

func play_start() -> void:
	Party.send_all({"v": "tap", "label": "LARI!"})

func _turbo(pid: String) -> bool:
	var tp = taps.get(pid)
	return tp != null and tp[0] == int(state_t) and tp[1] >= 9

func msg(p, d: Dictionary) -> void:
	if d.get("t") != "tap" or state != S.PLAY or finished.has(p) : return
	var sec = int(state_t)
	var tp = taps.get(p.pid, [sec, 0])
	if tp[0] != sec: tp = [sec, 0]
	tp[1] += 1; taps[p.pid] = tp
	if tp[1] > 16: return   # faster than a person can tap
	var turbo: bool = tp[1] >= 9
	steps[p.pid] = steps.get(p.pid, 0) + (2 if turbo else 1)
	var pos = _runner(p)
	main.fx.burst(pos + Vector2(-40, 40), Color("facc15") if turbo else Color("e5e7eb"), 3 if turbo else 1, 220, 6)
	if tp[1] == 9:
		main.floater("TURBO!", pos + Vector2(0, -100), Color("facc15"), 44)
		Sfx.play("whoosh", 1.3)
	elif tp[1] % 3 == 0:
		Sfx.play("tick", 1.0 + steps[p.pid] / float(GOAL))
	if steps[p.pid] >= GOAL:
		finished.append(p)
		main.feedback(main.Tier.LARGE if finished.size() == 1 else main.Tier.MEDIUM, pos, p.color)
		Sfx.play("win" if finished.size() == 1 else "coin")
		Party.send(p, Party.result(finished.size(), "Finis!", "Peringkat %d" % finished.size(), 300))
		if finished.size() >= Party.online().size(): set_state(S.REVEAL)

func play_tick(_dt: float) -> void:
	if state_t >= TIME: set_state(S.REVEAL)

func reveal_seconds() -> float: return 3.0

func reveal_start() -> void:
	var order = Party.online()
	order.sort_custom(self, "_by_steps")
	var pts = [5, 3, 2, 1]
	for i in order.size():
		if i < 4: order[i].score += pts[i]

func _lane_y(i: int) -> float:
	var n: int = max(1, Party.online().size())
	return 330 + i * min(120.0, 600.0 / n)

func _runner(p) -> Vector2:
	var i = Party.online().find(p)
	return Vector2(220 + 1400 * min(1.0, steps.get(p.pid, 0) / float(GOAL)), _lane_y(i))

func shown_score(p) -> int: return steps.get(p.pid, 0)

func draw_stage() -> void:
	var lead = 0
	for v in steps.values(): lead = max(lead, v)
	cam = lerp(cam, lead * 14.0, 0.05)
	Toon.scenery(self, t + cam * 0.02, Color("7c3aed"), Color("fde68a"), Color("4d7c0f"), Color("3f6212"))
	# grandstand + flags scrolling with parallax
	for i in 12:
		var x = fmod(i * 200 - cam * 0.5, 2400.0) - 200
		draw_colored_polygon(PoolVector2Array([Vector2(x, 260), Vector2(x + 30, 210), Vector2(x + 60, 260)]), Toon.PLAYER[i % 8])
		draw_line(Vector2(x + 30, 210), Vector2(x + 30, 290), Toon.INK, 4)
	# track
	var on = Party.online()
	var top = _lane_y(0) - 70
	var bottom = _lane_y(max(0, on.size() - 1)) + 70
	draw_rect(Rect2(0, top, 1920, bottom - top), Color("b45309"))
	for i in on.size():
		draw_line(Vector2(0, _lane_y(i) + 60), Vector2(1920, _lane_y(i) + 60), Color(1, 1, 1, 0.6), 4)
	for k in int((bottom - top) / 30) + 1:
		draw_rect(Rect2(1640, top + k * 30, 30, 30), Color.white if k % 2 == 0 else Toon.INK)
		draw_rect(Rect2(1670, top + k * 30, 30, 30), Toon.INK if k % 2 == 0 else Color.white)
	# runners
	for i in on.size():
		var p = on[i]
		var pos = _runner(p)
		var turbo = _turbo(p.pid) and state == S.PLAY
		var running = state == S.PLAY and taps.has(p.pid) and taps[p.pid][0] >= int(state_t) - 1
		var bounce = abs(sin(t * (22 if turbo else 14))) * (22 if running else 4)
		if turbo:
			for k in 4: draw_circle(pos + Vector2(-50 - k * 26, 20 + sin(t * 30 + k) * 6), 22 - k * 4, Color(1, 0.6 + k * 0.08, 0.1, 0.8 - k * 0.18))
		Toon.buddy(self, pos + Vector2(0, -bounce - 20), 50, p.color, t, 1.0 + (0.12 * sin(t * 22) if running else 0.0), Vector2(1, 0), 3 if running else 0, i)
		Toon.text(self, p.name.left(8), Vector2(110, pos.y + 12), 28, Color.white, 0, 6)
		if finished.has(p):
			Toon.star(self, pos + Vector2(0, -110), 30, Color("facc15"), 5)
			Toon.text(self, str(finished.find(p) + 1), pos + Vector2(0, -99), 28, Toon.INK, 0)
	if state == S.PLAY:
		var left = max(0.0, TIME - state_t)
		Toon.panel(self, Rect2(860, 130, 200, 80), Color("111827"), 40, 6, 6)
		Toon.text(self, "%d" % iceil(left), Vector2(960, 190), 54, Color("f43f5e") if left < 5 else Color.white, 0)


static func iclamp(v, a, b): return int(clamp(v, a, b))
static func iceil(v): return int(ceil(v))

func _by_steps(a, b): return steps.get(a.pid, 0) > steps.get(b.pid, 0)

# ------------------------------------------------------------------ AI
func bot_think(_p) -> Array:
	var out = []
	for _i in (2 if randf() < 0.25 else 1):   # 7-10 taps a second, sometimes in turbo
		if randf() < 0.8: out.append({"t": "tap"})
	return out
