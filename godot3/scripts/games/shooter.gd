extends "res://scripts/games/arena.gd"
## Tembak Seru: a top-down blaster. The stick moves and aims, TEMBAK fires where you face. Weapon crates drop
## around the map: Shotgun (spread), Laser (fast), Roket (blast). Walls block shots. 3 HP, respawn after 2 s with a
## short shield. 90 seconds; every knock-out +1, the most knock-outs +3.

const WEAPONS = {
	"pistol": {"name": "Pistol", "cd": 0.32, "speed": 1300.0, "dmg": 1, "spread": 0.0, "n": 1, "col": Color("fde68a")},
	"shotgun": {"name": "Shotgun", "cd": 0.8, "speed": 1100.0, "dmg": 1, "spread": 0.22, "n": 5, "col": Color("fb923c")},
	"laser": {"name": "Laser", "cd": 0.12, "speed": 2000.0, "dmg": 1, "spread": 0.03, "n": 1, "col": Color("22d3ee")},
	"rocket": {"name": "Roket", "cd": 1.1, "speed": 800.0, "dmg": 2, "spread": 0.0, "n": 1, "col": Color("f43f5e")},
}
const MAPS = [
	{"name": "Gudang", "art": "res://art/bg/shooter_warehouse.svg", "bg": Color("292524"), "floor": Color("57534e"), "wall": Color("a16207"), "walls": [Rect2(500, 300, 60, 260), Rect2(1240, 560, 60, 260), Rect2(830, 470, 260, 60), Rect2(300, 760, 220, 60), Rect2(1250, 300, 220, 60)]},
	{"name": "Kota Malam", "art": "res://art/bg/shooter_night_city.svg", "bg": Color("0f172a"), "floor": Color("334155"), "wall": Color("6366f1"), "walls": [Rect2(420, 260, 200, 200), Rect2(1180, 260, 200, 200), Rect2(420, 680, 200, 200), Rect2(1180, 680, 200, 200), Rect2(800, 520, 120, 120)]},
	{"name": "Hutan Pinus", "art": "res://art/bg/shooter_pine_forest.svg", "bg": Color("14532d"), "floor": Color("3f6212"), "wall": Color("166534"), "walls": [Rect2(640, 260, 80, 80), Rect2(1150, 300, 80, 80), Rect2(900, 600, 80, 80), Rect2(480, 700, 80, 80), Rect2(1340, 720, 80, 80), Rect2(1000, 380, 80, 80), Rect2(760, 820, 80, 80)]},
]
var map = MAPS[0]
var shots = []      # {pos, vel, owner, dmg, rocket, col, life}
var crates = []     # {pos, w}
var kos = {}        # pid -> knock-outs
var weapon = {}     # pid -> weapon id
var ammo = {}       # pid -> shots left with a special weapon
var dead = {}       # pid -> time of death
var shield = {}     # pid -> shield until (state_t)
var crate_t = 0.0

func get_id() -> String: return "shooter"

func setup() -> void:
	title = "Tembak Seru"; accent = Color("f43f5e"); rounds = 1
	how_to = "Stik untuk jalan dan membidik, TEMBAK untuk menembak. Ambil peti senjata!"
	field = Rect2(110, 150, 1500, 840)

func round_start() -> void:
	map = MAPS[randi() % MAPS.size()]; map_name = map.name
	shots.clear(); crates.clear(); kos.clear(); weapon.clear(); ammo.clear(); dead.clear(); shield.clear()
	spawn_ring(340)
	for b in bodies.values():
		kos[b.p.pid] = 0; weapon[b.p.pid] = "pistol"; b.hp = 3
		b.face = (Toon.center(field) - b.pos).normalized()

func play_start() -> void:
	Party.send_all({"v": "pad", "buttons": [{"id": "a", "label": "TEMBAK"}]})

func action(b, id: String) -> void:
	if id != "a" or b.cd > 0 or dead.has(b.p.pid): return
	var w = WEAPONS[weapon[b.p.pid]]
	b.cd = w.cd; b.act = 0.1
	for k in w.n:
		var a = b.face.angle() + (k - (w.n - 1) / 2.0) * w.spread + rand_range(-0.03, 0.03)
		var dir = Vector2.RIGHT.rotated(a)
		shots.append({"pos": b.pos + dir * (BR + 16), "vel": dir * w.speed, "owner": b, "dmg": w.dmg, "rocket": weapon[b.p.pid] == "rocket", "col": w.col, "life": 1.6})
	b.vel -= b.face * (260 if weapon[b.p.pid] in ["shotgun", "rocket"] else 60)   # recoil
	Sfx.play("whoosh", 0.6 if weapon[b.p.pid] == "rocket" else 1.5)
	main.fx.burst(b.pos + b.face * (BR + 20), w.col, 4, 200, 6)
	if weapon[b.p.pid] != "pistol":
		ammo[b.p.pid] -= 1
		if ammo[b.p.pid] <= 0: weapon[b.p.pid] = "pistol"

func play_tick(dt: float) -> void:
	# respawns
	for pid in dead.keys():
		if state_t - dead[pid] > 2.0 and bodies.has(pid) and Party.players.has(pid) and Party.players[pid].online:
			var b = bodies[pid]
			b.alive = true; b.hp = 3; b.vel = Vector2.ZERO
			b.pos = _free_spot()
			shield[pid] = state_t + 1.5
			dead.erase(pid)
	step_bodies(dt)
	for b in alive_bodies():
		for r in map.walls: _push_out(b, r)
		for c in crates.duplicate():
			if b.pos.distance_to(c.pos) < BR + 30:
				weapon[b.p.pid] = c.w; ammo[b.p.pid] = 12 if c.w == "laser" else 6
				crates.erase(c)
				main.floater(WEAPONS[c.w].name + "!", b.pos + Vector2(0, -90), WEAPONS[c.w].col, 40)
				Sfx.play("ok", 1.3)
	crate_t -= dt
	if crate_t <= 0 and crates.size() < 3:
		crate_t = 5.0
		crates.append({"pos": _free_spot(), "w": ["shotgun", "laser", "rocket"][randi() % 3]})
	var keep = []
	for s in shots:
		s.life -= dt
		s.pos += s.vel * dt
		var hit_wall = not field.has_point(s.pos)
		for r in map.walls:
			if r.has_point(s.pos): hit_wall = true
		var hit = null
		for b in alive_bodies():
			if b != s.owner and b.pos.distance_to(s.pos) < BR + 8: hit = b
		if hit or hit_wall or s.life <= 0:
			if s.rocket: _blast(s)
			elif hit: _damage(hit, s.owner, s.dmg, s.pos)
			else: main.fx.burst(s.pos, s.col, 3, 140, 5)
			continue
		keep.append(s)
	shots = keep
	if state_t > 90: set_state(S.REVEAL)

func _blast(s) -> void:
	main.feedback(main.Tier.MEDIUM, s.pos, Color("fb923c"))
	Sfx.play("boom", 1.2)
	for b in alive_bodies():
		var d = b.pos.distance_to(s.pos)
		if d < 170: _damage(b, s.owner, 2 if d < 80 else 1, s.pos)

func _damage(b, by, n: int, from: Vector2) -> void:
	if shield.get(b.p.pid, -1.0) > state_t: return
	b.hp -= n
	knock(b, from, 260, 0.15)
	main.feedback(main.Tier.SMALL, b.pos, b.p.color)
	Sfx.play("hit", 1.3)
	if b.hp <= 0:
		b.alive = false
		dead[b.p.pid] = state_t
		if by and by != b:
			kos[by.p.pid] = kos.get(by.p.pid, 0) + 1
			by.p.score += 1
			main.floater("%s KO %s" % [by.p.name, b.p.name], b.pos + Vector2(0, -100), Color.white, 40)
		main.feedback(main.Tier.LARGE, b.pos, b.p.color)
		Sfx.play("boom")

func _free_spot() -> Vector2:
	for _k in 30:
		var p = Vector2(rand_range(field.position.x + 80, field.end.x - 80), rand_range(field.position.y + 80, field.end.y - 80))
		var ok = true
		for r in map.walls:
			if r.grow(70).has_point(p): ok = false
		for b in alive_bodies():
			if b.pos.distance_to(p) < 220: ok = false
		if ok: return p
	return Toon.center(field)

func _push_out(b, r: Rect2) -> void:
	var q = Vector2(clamp(b.pos.x, r.position.x, r.end.x), clamp(b.pos.y, r.position.y, r.end.y))
	var d = b.pos - q
	if d.length() < BR and d.length() > 0.01:
		var n = d.normalized()
		b.pos = q + n * BR
		b.vel -= n * min(0.0, b.vel.dot(n))

func reveal_start() -> void:
	var best = -1
	for pid in kos: best = max(best, kos[pid])
	for b in bodies.values():
		var top = kos.get(b.p.pid, 0) == best and best > 0
		if top:
			b.p.score += 3
			b.p.emote = "dance"; b.p.emote_until = OS.get_ticks_msec() + 3000
		Party.send(b.p, Party.result(1 if top else 0, "Raja tembak!" if top else "Selesai", "%d KO" % kos.get(b.p.pid, 0), 300 if top else 0))
	Sfx.play("win")
func reveal_seconds() -> float: return 4.5

# AI: hunt the nearest rival, stop and shoot when lined up, grab crates nearby
func bot_target(b) -> Vector2:
	for c in crates:
		if c.pos.distance_to(b.pos) < 360: return c.pos
	return .bot_target(b)

func bot_think(p) -> Array:
	var b = bodies.get(p.pid)
	if b == null or not b.alive: return []
	var tgt = bot_target(b)
	var d: Vector2 = tgt - b.pos
	var near_rival = false
	for o in alive_bodies():
		if o != b and o.pos.distance_to(b.pos) < 600: near_rival = true
	var v = d.normalized() * (0.35 if near_rival and d.length() < 400 else 0.9)
	v = v.rotated(sin(t * 1.5 + p.joined_at) * 0.35)
	var out = [{"t": "stick", "x": v.x, "y": v.y}]
	if near_rival and b.cd <= 0 and abs(b.face.angle_to(d)) < 0.3 and randf() < 0.5: out.append({"t": "btn", "id": "a", "down": true})
	return out

## The floor never changes within a round: drawn once into the backdrop layer (painted art when the map has it).
func draw_back(ci: CanvasItem) -> void:
	if map.has("art"):
		ci.draw_texture(art(map.art), Vector2.ZERO)
		return
	ci.draw_rect(Rect2(0, 0, 1920, 1080), map.bg)
	ci.draw_rect(field, map.floor)
	for i in 10:
		Toon.oval(ci, Vector2(field.position.x + fmod(i * 431.0, field.size.x), field.position.y + fmod(i * 257.0, field.size.y)), 110, 40, Color(0, 0, 0, 0.06))
	ci.draw_rect(field, Toon.INK, false, 10)

func draw_stage() -> void:
	for r in map.walls:
		draw_rect(Rect2(r.position + Vector2(8, 10), r.size), Color(0, 0, 0, 0.3))
		Toon.panel(self, r, map.wall, 10, 6, 0)
	for c in crates:
		var bob = sin(t * 4 + c.pos.x) * 6
		Toon.oval(self, c.pos + Vector2(0, 30), 30, 10, Color(0, 0, 0, 0.3))
		draw_texture_rect(art("res://art/props/%s.svg" % c.w), Rect2(c.pos + Vector2(-32, -32 + bob), Vector2(64, 64)), false)
	for b in draw_order():
		var pid = b.p.pid
		if shield.get(pid, -1.0) > state_t: draw_arc(b.pos, BR * 1.5, 0, TAU, 32, Color(0.5, 0.9, 1.0, 0.6 + 0.3 * sin(t * 12)), 6, true)
		draw_body(b, b.face * BR * 1.2 if b.act > 0 else b.face * BR * 0.7)
		# the gun in the hands, coloured by weapon
		var w = WEAPONS[weapon.get(pid, "pistol")]
		draw_line(b.pos + Vector2(0, -BR * 0.5) + b.face * BR * 0.8, b.pos + Vector2(0, -BR * 0.5) + b.face * BR * 1.6, Toon.INK, 14)
		draw_line(b.pos + Vector2(0, -BR * 0.5) + b.face * BR * 0.85, b.pos + Vector2(0, -BR * 0.5) + b.face * BR * 1.55, w.col, 8)
		for k in 3:
			draw_circle(b.pos + Vector2(-20 + k * 20, -BR * 2.6), 7, Color("ef4444") if k < b.hp else Color("475569"))
	for s in shots:
		draw_line(s.pos, s.pos - s.vel.normalized() * (40 if not s.rocket else 24), Toon.alpha(s.col, 0.6), 8 if not s.rocket else 14)
		draw_circle(s.pos, 7 if not s.rocket else 13, s.col)
	# knock-out table
	var y = 190.0
	var rank = bodies.values()
	rank.sort_custom(self, "_by_ko")
	for b in rank:
		Toon.panel(self, Rect2(1650, y - 30, 220, 42), Color("0b1220"), 21, 4, 0)
		draw_circle(Vector2(1672, y - 9), 10, b.p.color)
		Toon.text(self, "%s  %d" % [b.p.name.left(7), kos.get(b.p.pid, 0)], Vector2(1690, y), 22, Color.white, -1)
		y += 48
	if state == S.PLAY: Toon.text(self, "%d" % max(0, 90 - int(state_t)), Vector2(960, 130), 40, Color.white, 0, 8)

func _by_ko(a, b): return kos.get(a.p.pid, 0) > kos.get(b.p.pid, 0)
