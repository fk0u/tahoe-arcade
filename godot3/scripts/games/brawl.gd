extends "res://scripts/games/arena.gd"
## Adu Jotos: a floating island over the clouds. PUKUL throws a punch (a short wind-up, then a fist in front);
## every hit raises the target's damage %, and the higher it is, the further the next punch sends them. TAHAN
## guards: no movement, much less knockback. Fall off the island and you are out. Last one standing wins (+3),
## every knock-out +1. Three rounds.

var center = Vector2(960, 590)
var island = Vector2(720, 340)    # radii of the island ellipse
var dmg = {}                       # pid -> damage %
var falling = []                   # [body, t]
var guard = {}                     # pid -> holding guard
const MAPS = [
	{"name": "Pulau Awan", "art": "res://art/bg/brawl_sky.svg", "sky": [Color("38bdf8"), Color("e0f2fe")], "top": Color("4ade80"), "lit": Color("86efac"), "rock": Color("78716c"), "r": Vector2(720, 340)},
	{"name": "Pulau Senja", "art": "res://art/bg/brawl_sunset.svg", "sky": [Color("7c3aed"), Color("fb923c")], "top": Color("f59e0b"), "lit": Color("fcd34d"), "rock": Color("57534e"), "r": Vector2(640, 300)},
	{"name": "Batu Es", "art": "res://art/bg/brawl_ice.svg", "sky": [Color("0f172a"), Color("1e40af")], "top": Color("bae6fd"), "lit": Color("e0f2fe"), "rock": Color("475569"), "r": Vector2(780, 260)},
	{"name": "Pulau Mungil", "art": "res://art/bg/brawl_tiny.svg", "sky": [Color("0ea5e9"), Color("fde68a")], "top": Color("22c55e"), "lit": Color("4ade80"), "rock": Color("92400e"), "r": Vector2(520, 290)},
]
var map = MAPS[0]

func get_id() -> String: return "brawl"

func setup() -> void:
	title = "Adu Jotos"; accent = Color("eab308"); rounds = 3
	how_to = "PUKUL lawan sampai terlempar dari pulau. Makin besar %, makin jauh terpental. TAHAN untuk menangkis."
	walls = false

func round_start() -> void:
	dmg.clear(); falling.clear(); guard.clear()
	map = MAPS[randi() % MAPS.size()]; map_name = map.name; island = map.r
	bodies.clear()
	var on = Party.online()
	for i in on.size():
		var a = TAU * i / max(1, on.size())
		bodies[on[i].pid] = new_body(on[i], center + Vector2(cos(a) * island.x * 0.5, sin(a) * island.y * 0.5))
		bodies[on[i].pid].face = (center - bodies[on[i].pid].pos).normalized()
		dmg[on[i].pid] = 0

func play_start() -> void:
	Party.send_all({"v": "pad", "buttons": [{"id": "a", "label": "PUKUL"}, {"id": "b", "label": "TAHAN"}]})

func msg(p, d: Dictionary) -> void:
	if d.get("t") == "btn" and d.get("id") == "b":
		guard[p.pid] = bool(d.get("down"))
		return
	.msg(p, d)

func action(b, id: String) -> void:
	if id != "a" or b.cd > 0 or guard.get(b.p.pid, false): return
	b.cd = 0.42; b.act = 0.22   # act > 0.12: wind-up; the hit lands at 0.12
	b.vel += b.face * 220       # step into the punch
	Sfx.play("whoosh", 1.4)

func play_tick(dt: float) -> void:
	var hold = {}
	for b in alive_bodies():
		if guard.get(b.p.pid, false):
			hold[b.p.pid] = b.stick
			b.stick = Vector2.ZERO
	var before = {}
	for b in alive_bodies(): before[b.p.pid] = b.act
	step_bodies(dt)
	for pid in hold: bodies[pid].stick = hold[pid]
	# punches land on the frame the wind-up ends
	for b in alive_bodies():
		if before.get(b.p.pid, 0.0) > 0.12 and b.act <= 0.12:
			_punch(b)
	# off the island: fall, then out
	for b in alive_bodies():
		var q = (b.pos - center) / island
		if q.length() > 1.0:
			b.alive = false
			falling.append([b, 0.0])
			main.feedback(main.Tier.LARGE, b.pos, b.p.color)
			main.floater(b.p.name + " JATUH!", b.pos + Vector2(0, -110), Color.white)
			Sfx.play("boom")
			var m = Party.wait("Kamu jatuh!", "Tunggu ronde berikutnya"); m["buzz"] = 400
			Party.send(b.p, m)
	for f in falling: f[1] += dt
	if alive_bodies().size() <= (1 if bodies.size() > 1 else 0) or state_t > 70:
		set_state(S.REVEAL)

func _punch(b) -> void:
	var fist = b.pos + b.face * BR * 1.6
	var hit = false
	for o in alive_bodies():
		if o == b: continue
		var d: Vector2 = o.pos - b.pos
		if d.length() < BR * 2.8 and d.normalized().dot(b.face) > 0.45:
			var guarded = guard.get(o.p.pid, false) and o.face.dot(-d.normalized()) > 0.0
			dmg[o.p.pid] = dmg.get(o.p.pid, 0) + (3 if guarded else 11)
			var power = (300.0 + dmg[o.p.pid] * 11.0) * (0.25 if guarded else 1.0)
			knock(o, b.pos, power, 0.0 if guarded else min(0.6, dmg[o.p.pid] / 160.0))
			o["last_hit_by"] = b
			hit = true
			main.feedback(main.Tier.SMALL if guarded or dmg[o.p.pid] < 60 else main.Tier.MEDIUM, (o.pos + fist) / 2 + Vector2(0, -BR), Color.white)
			Sfx.play("tick" if guarded else "hit", 1.6 if guarded else 1.0)
	if not hit: main.fx.burst(fist + Vector2(0, -BR), Color(1, 1, 1, 0.6), 3, 120, 5)

func reveal_start() -> void:
	for f in falling:
		var by = f[0].get("last_hit_by")
		if by != null and by != f[0]: by.p.score += 1
	var alive = alive_bodies()
	var winner = alive[0].p if alive.size() == 1 else null
	if winner:
		winner.score += 3
		winner.emote = "gg"; winner.emote_until = OS.get_ticks_msec() + 2600
		Sfx.play("win")
	for b in bodies.values():
		Party.send(b.p, Party.result(0, "Menang ronde!" if b.p == winner else "Ronde selesai", "+3 poin" if b.p == winner else "", 200 if b.p == winner else 0))

## The sky never changes within a round: drawn once into the backdrop layer (painted art when the map has it).
func draw_back(ci: CanvasItem) -> void:
	if map.has("art"):
		ci.draw_texture(art(map.art), Vector2.ZERO)
	else:
		ci.draw_polygon(PoolVector2Array([Vector2(0, 0), Vector2(1920, 0), Vector2(1920, 1080), Vector2(0, 1080)]), PoolColorArray([map.sky[0], map.sky[0], map.sky[1], map.sky[1]]))

func draw_stage() -> void:
	for i in 8:
		var x = fmod(i * 330.0 + t * (20 + i * 4), 2300.0) - 200
		Toon.oval(self, Vector2(x, 900 + (i % 3) * 50), 160, 50, Color(1, 1, 1, 0.8))
	# falling buddies shrink into the clouds below the island
	for f in falling:
		var k = clamp(1.0 - f[1] / 1.2, 0.0, 1.0)
		if k > 0.15: Toon.buddy(self, f[0].pos + Vector2(0, f[1] * f[1] * 900), BR * k, f[0].p.color, t, 1.0, Vector2.ZERO, 1)
	# island: rock underside, grass top
	Toon.blob(self, center + Vector2(0, 70), island.x * 0.92, island.y * 0.9, map.rock, 8)
	Toon.blob(self, center, island.x, island.y, map.top, 8)
	Toon.oval(self, center + Vector2(0, -island.y * 0.15), island.x * 0.85, island.y * 0.7, map.lit)
	for b in draw_order():
		var reach = Vector2.ZERO
		if b.act > 0.12: reach = -b.face * BR * 0.4          # wind-up: fist pulled back
		elif b.act > 0: reach = b.face * BR * 1.6             # the punch
		elif guard.get(b.p.pid, false): reach = b.face * BR * 0.7
		draw_body(b, reach)
		var dm = dmg.get(b.p.pid, 0)
		var col = Color.white.linear_interpolate(Color("ef4444"), min(1.0, dm / 120.0))
		Toon.text(self, "%d%%" % dm, b.pos + Vector2(0, -BR * 2.6), 30, col, 0, 8)
		if guard.get(b.p.pid, false):
			draw_arc(b.pos + Vector2(0, -BR * 0.4), BR * 1.4, b.face.angle() - 1.0, b.face.angle() + 1.0, 16, Color(0.6, 0.9, 1.0, 0.8), 8, true)
	if state == S.REVEAL:
		var alive = alive_bodies()
		var s2 = ("%s menang ronde!" % alive[0].p.name) if alive.size() == 1 else "Seri!"
		var w2 = Toon.text_width(s2, 64) + 100
		Toon.panel(self, Rect2(960 - w2 / 2, 160, w2, 110), Color("facc15"), 55, 8, 10)
		Toon.text(self, s2, Vector2(960, 238), 64, Toon.INK, 0)

func bot_target(b) -> Vector2:
	var q = (b.pos - center) / island
	if q.length() > 0.72: return center   # too close to the edge: get back to safety
	return .bot_target(b)

func bot_wants_action(b, d: Vector2) -> bool:
	return d.length() < BR * 2.6 and b.face.dot(d.normalized()) > 0.6 and randf() < 0.5
