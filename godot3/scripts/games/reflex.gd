extends "res://scripts/games/party_game.gd"
## Reaksi Kilat: a giant traffic light over a starting line. Press when it turns GREEN. Pressing on red or on the
## trick yellow flash costs a point. The fastest three score 3, 2 and 1.

var go = false
var go_at = 0.0
var go_time = 0.0
var decoy = 0.0       # seconds left on the yellow trick flash
var decoys_left = 0
var order = []        # [player, ms]
var fouls = {}        # pid -> true
var jump = {}         # pid -> time of the last press (for the hop)

func get_id() -> String: return "reflex"

func setup() -> void:
	title = "Reaksi Kilat"; accent = Color("22c55e"); rounds = 5
	how_to = "Tekan tombol di HP saat lampu HIJAU. Kuning itu jebakan!"

func round_start() -> void:
	go = false; order.clear(); fouls.clear(); decoy = 0.0
	decoys_left = 0 if round_no == 1 else randi() % 3

func play_start() -> void:
	go_time = rand_range(1.8, 4.6)
	Party.send_all({"v": "tap", "label": "TEKAN"})

func play_tick(dt: float) -> void:
	decoy = max(0.0, decoy - dt)
	if not go and decoys_left > 0 and decoy <= 0 and state_t > 0.8 and state_t < go_time - 0.8 and randf() < dt * 0.9:
		decoys_left -= 1
		decoy = 0.45
		Sfx.play("whoosh", 1.6)
	if not go and state_t >= go_time:
		go = true
		go_at = state_t
		Sfx.play("ok", 1.6); main.fx.flash(Color("22c55e"), 0.25)
	if go and state_t - go_at > 2.5:
		set_state(S.REVEAL)

func msg(p, d: Dictionary) -> void:
	if d.get("t") != "tap" or state != S.PLAY or fouls.has(p.pid): return
	for o in order:
		if o[0] == p: return
	jump[p.pid] = t
	var pos = _spot(Party.online().find(p))
	if not go:
		fouls[p.pid] = true
		p.score -= 1
		Sfx.play("error")
		main.feedback(main.Tier.SMALL, pos, Color("f43f5e"))
		main.floater("%s -1" % p.name, pos + Vector2(0, -150), Color("fecaca"))
		Party.send(p, Party.result(0, "Terlalu cepat!", "-1 poin", 300))
	else:
		var ms = int((state_t - go_at) * 1000)
		order.append([p, ms])
		if order.size() == 1:
			main.feedback(main.Tier.LARGE, pos, p.color)
			Sfx.play("boom")
		else:
			main.feedback(main.Tier.SMALL, pos, p.color)
			Sfx.play("hit")
		main.floater("%d ms" % ms, pos + Vector2(0, -160), Color.white)
	var done = true
	for o in Party.online():
		var pressed = fouls.has(o.pid)
		for x in order: if x[0] == o: pressed = true
		if not pressed: done = false
	if done and go: set_state(S.REVEAL)

func reveal_start() -> void:
	var pts = [3, 2, 1]
	for i in order.size():
		var p = order[i][0]
		if i < 3: p.score += pts[i]
		Party.send(p, Party.result(i + 1, "%d ms" % order[i][1], ("+%d poin" % pts[i]) if i < 3 else "", 150 if i == 0 else 40))
	for p in Party.online():
		var pressed = fouls.has(p.pid)
		for x in order: if x[0] == p: pressed = true
		if not pressed: Party.send(p, Party.result(0, "Tidak menekan"))

func _spot(i: int) -> Vector2:
	var n: int = max(1, Party.online().size())
	return Vector2(960 + (i - (n - 1) / 2.0) * min(210.0, 1600.0 / n), 860)

func draw_stage() -> void:
	var green = go or state == S.REVEAL
	Toon.scenery(self, t, Color("0f766e") if green else Color("4c0519"), Color("0b1220"), Color("166534") if green else Color("3f1d1d"), Color("14532d") if green else Color("2a1215"))
	# road + start line
	draw_colored_polygon(PoolVector2Array([Vector2(0, 760), Vector2(1920, 760), Vector2(1920, 1080), Vector2(0, 1080)]), Color("374151"))
	for k in 24: draw_rect(Rect2(k * 80, 940, 40, 20), Color.white if k % 2 == 0 else Toon.INK)
	# traffic light
	var c = Vector2(960, 110)
	draw_rect(Rect2(c.x - 14, 420, 28, 340), Color("1f2937"))
	Toon.panel(self, Rect2(c.x - 300, 110, 600, 300), Color("111827"), 60, 8, 12)
	var lights = [Color("ef4444"), Color("eab308"), Color("22c55e")]
	for k in 3:
		var on = (k == 0 and not green and decoy <= 0 and state != S.INTRO) or (k == 1 and decoy > 0) or (k == 2 and green)
		var p = Vector2(c.x - 180 + k * 180, 260)
		if on:
			draw_circle(p, 110 + 6 * sin(t * 12), Toon.alpha(lights[k], 0.25))
		draw_circle(p, 72, lights[k] if on else lights[k].darkened(0.75))
		draw_arc(p, 72, 0, TAU, 40, Toon.INK, 7, true)
		if on: draw_circle(p + Vector2(-22, -24), 16, Color(1, 1, 1, 0.5))
	var label = "TEKAN!" if go and state == S.PLAY else ("JANGAN!" if decoy > 0 else ("TUNGGU..." if state == S.PLAY else ""))
	if state == S.REVEAL: label = "HASIL"
	if label != "":
		var s = 1.0 + (0.15 * sin(t * 20) if go and state == S.PLAY else 0.0)
		Toon.text(self, label, Vector2(960, 560), int(120 * s), Color("22c55e") if green else Color("fca5a5"), 0, 18)
	# racers on the line
	var on_players = Party.online()
	for i in on_players.size():
		var p = on_players[i]
		var pos = _spot(i)
		var hop: float = max(0.0, 0.35 - (t - jump.get(p.pid, -9.0)))
		var mood = 2 if fouls.has(p.pid) else (1 if go else 3)
		var placed = -1
		for k in order.size(): if order[k][0] == p: placed = k
		Toon.buddy(self, pos + Vector2(0, -hop * 260), 60, p.color, t, 1.0 + hop * 0.6 + (0.04 * sin(t * 18) if not go and state == S.PLAY else 0.0), Vector2(0, -1), mood, i)
		Toon.text(self, p.name.left(9), pos + Vector2(0, 100), 28, Color.white, 0, 6)
		if placed >= 0 and placed < 3:
			Toon.star(self, pos + Vector2(0, -120), 34, [Color("facc15"), Color("cbd5e1"), Color("d97706")][placed], 5)
			Toon.text(self, str(placed + 1), pos + Vector2(0, -108), 30, Toon.INK, 0)
	if state == S.REVEAL:
		var y = 640.0
		for k in min(3, order.size()):
			Toon.text(self, "%d. %s  %d ms" % [k + 1, order[k][0].name, order[k][1]], Vector2(960, y), 40, Color.white, 0, 8)
			y += 52


static func iclamp(v, a, b): return int(clamp(v, a, b))
static func iceil(v): return int(ceil(v))

# ------------------------------------------------------------------ AI
var _bot_rt = {}
func bot_think(p) -> Array:
	if fouls.has(p.pid): return []
	for o in order:
		if o[0] == p: return []
	if not go:
		if decoy > 0 and randf() < 0.01: return [{"t": "tap"}]   # sometimes falls for the trick
		return []
	if not _bot_rt.has(p.pid) or _bot_rt[p.pid][0] != round_no: _bot_rt[p.pid] = [round_no, rand_range(0.24, 0.55)]
	return [{"t": "tap"}] if state_t - go_at > _bot_rt[p.pid][1] else []
