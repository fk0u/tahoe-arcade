extends "res://scripts/games/party_game.gd"
## Kota Tahoe: a top-down city for 1-8 players. Walk, take a car (parked ones are free; taking one from its driver
## raises your wanted level), grab the parcel and deliver it to the marked address (+3). Rivals can knock you over or
## ram you to take it. Crimes bring the police: stars rise, cruisers chase, stop near one and you are caught (-1, back
## to the station). Lose them for a while and the stars fade. The afternoon turns to night (street lamps, windows and
## headlights come on) and it may rain (wet roads grip less). Phones steer by tilting while driving.
##
## Credits: the driving model, the wanted level rules and the tilt steering follow GTA Times Square by Patrick Sun
## (MIT, https://github.com/pattssun/GTA-Times-Square). Everything drawn here is Tahoe's own.

const CityWorld = preload("res://scripts/games/city/world.gd")
const CityCar = preload("res://scripts/games/city/car.gd")
const CityLayer = preload("res://scripts/games/city/layer.gd")
const TIME = 180.0
const FOOT_R = 26.0
const WEAPONS = {
	"fists": {"name": "Tinju", "cd": 0.4, "range": 70.0},
	"pistol": {"name": "Pistol", "cd": 0.3, "speed": 1500.0, "n": 1, "spread": 0.02, "ammo": 14},
	"shotgun": {"name": "Shotgun", "cd": 0.9, "speed": 1300.0, "n": 5, "spread": 0.2, "ammo": 6},
	"rocket": {"name": "Roket", "cd": 1.2, "speed": 900.0, "n": 1, "spread": 0.0, "ammo": 3},
}

var world
var cam = Node2D.new()
var dyn
var glow
var people = {}      # pid -> player state
var cars = []
var peds = []
var shots = []
var pickups = []
var parcel = {}      # {pos, carrier}
var drop = {}        # {pos, name}
var focus = Vector2.ZERO
var zoom = 0.6
var night = 0.0
var rain = false
var rain_drops = []
var minimap: Texture = null
var car_sprites = {}  # kind+colour -> baked body texture (or a pending marker)
var bake_queue = []   # chunk layers waiting to be baked into a texture, one per frame
var bake_wait = []    # [layer, viewport, frames left]
const BAKE_PX = 512

func get_id() -> String: return "city"
func round_label() -> String: return "Kota Tahoe"

func max_play() -> float: return TIME + 10.0

func tick(dt: float) -> void:
	_bake_step()
	.tick(dt)

func setup() -> void:
	title = "Kota Tahoe"; accent = Color("facc15"); rounds = 1
	how_to = "Ambil paket, antar ke alamat bertanda. Naik mobil, hindari polisi!"
	world = CityWorld.new(randi())
	cam.show_behind_parent = true
	add_child(cam)
	for r in world.chunk_rects():
		var l = CityLayer.new()
		l.target = world; l.method = "draw_chunk"; l.arg = r
		cam.add_child(l)
		bake_queue.append(l)
	dyn = CityLayer.new(); dyn.target = self; dyn.method = "draw_world"
	cam.add_child(dyn)
	glow = CityLayer.new(); glow.target = self; glow.method = "draw_glow"
	glow.show_behind_parent = true
	add_child(glow)

func round_start() -> void:
	rain = randf() < 0.5
	map_name = "Sore, hujan" if rain else "Sore, cerah"
	people.clear(); cars.clear(); peds.clear(); shots.clear(); pickups.clear()
	var on = Party.online()
	for i in on.size():
		var p = world.station + Vector2((i - on.size() / 2.0) * 70, 0)
		people[on[i].pid] = {"p": on[i], "pos": p, "vel": Vector2.ZERO, "face": Vector2.UP, "stick": Vector2.ZERO, "car": null,
			"stun": 0.0, "cd": 0.0, "act": 0.0, "weapon": "fists", "ammo": 0, "wanted": 0, "unseen": 0.0, "caught": 0.0,
			"tilt": 0.0, "tilt_at": -9.0, "gas": false, "rem": false, "hb": false, "pop": 0.0}
	# parked cars along the kerbs, traffic in the lanes, a few taxis
	var palette = [Color("ef4444"), Color("22c55e"), Color("3b82f6"), Color("f97316"), Color("a855f7"), Color("14b8a6"), Color("e5e7eb"), Color("1f2937")]
	for k in 14:
		var c = CityCar.new("taxi" if k % 5 == 0 else "car")
		if c.kind == "taxi": c.color = Color("facc15")
		else: c.color = palette[k % palette.size()]
		_place_on_road(c, k < 6)
		if k >= 6: c.driver = "ai"
		cars.append(c)
	for k in 26:
		var bl = world.blocks[k % world.blocks.size()]
		peds.append({"loop": bl.rect.grow(-world.WALK * 0.5), "t": randf(), "dir": 1 if randf() < 0.5 else -1, "pos": Vector2.ZERO,
			"state": "walk", "timer": 0.0, "vel": Vector2.ZERO, "color": Toon.PLAYER[k % 8].darkened(0.15), "flee": Vector2.ZERO})
	for k in 6:
		pickups.append({"pos": world.random_road_point(), "w": ["pistol", "shotgun", "rocket"][k % 3]})
	_new_parcel()
	_weather()
	focus = world.station
	zoom = 0.75

func _weather() -> void:
	for c in cars: c.grip_scale = 0.85 if rain else 1.0
	rain_drops.clear()
	if rain:
		for k in 90: rain_drops.append(Vector2(randf() * 1920, randf() * 1080))

func _place_on_road(c, parked: bool) -> void:
	var vertical = randf() < 0.5
	var i = randi() % (world.COLS + 1); var j = randi() % world.ROWS
	if vertical:
		var x = world.road_x(i) + (world.ROAD / 2.0 - 30 if parked else world.LANE) * (1 if randf() < 0.5 else -1)
		c.pos = Vector2(x, world.road_y(j) + world.ROAD / 2.0 + rand_range(80, world.BLOCK - 80))
		c.heading = 0.0 if x > world.road_x(i) else PI
	else:
		var y = world.road_y(randi() % (world.ROWS + 1)) + (world.ROAD / 2.0 - 30 if parked else world.LANE) * (1 if randf() < 0.5 else -1)
		c.pos = Vector2(world.road_x(randi() % world.COLS) + world.ROAD / 2.0 + rand_range(80, world.BLOCK - 80), y)
		c.heading = PI / 2 if y < world.road_y(world.nearest_node(c.pos).y) else -PI / 2
	c.ai = {"goal": world.nearest_node(c.pos + c.fwd() * 420), "dir": c.fwd()}   # the next crossing ahead, not behind

func _new_parcel() -> void:
	parcel = {"pos": world.random_road_point(), "carrier": null}
	var d = world.drops[randi() % world.drops.size()]
	while d.pos.distance_to(parcel.pos) < 1400:
		d = world.drops[randi() % world.drops.size()]
	drop = d

func play_start() -> void:
	for s in people.values(): _layout(s)

func _layout(s) -> void:
	if s.car:
		Party.send(s.p, {"v": "drive", "tilt": true, "buttons": [{"id": "gas", "label": "GAS"}, {"id": "rem", "label": "REM"}, {"id": "a", "label": "DRIFT"}, {"id": "b", "label": "KELUAR"}]})
	else:
		var w = WEAPONS[s.weapon].name.to_upper() if s.weapon != "fists" else "PUKUL"
		Party.send(s.p, {"v": "pad", "buttons": [{"id": "a", "label": w}, {"id": "b", "label": "MOBIL"}]})

func player_changed() -> void:
	for pid in people:
		var s = people[pid]
		if not Party.players.has(pid) or not Party.players[pid].online:
			if s.car:
				s.car.driver = null
				s.car = null
			if parcel.carrier == pid:
				parcel.carrier = null
				parcel.pos = s.pos

# ------------------------------------------------------------------ input
func msg(p, d: Dictionary) -> void:
	var s = people.get(p.pid)
	if s == null or state != S.PLAY: return
	match d.get("t"):
		"stick":
			var v = Vector2(float(d.get("x", 0)), float(d.get("y", 0))).limit_length(1.0)
			s.stick = v if v.length() > 0.18 else Vector2.ZERO
		"tilt":
			s.tilt = clamp(float(d.get("s", 0)), -1.0, 1.0)
			s.tilt_at = state_t
		"btn":
			var down = bool(d.get("down"))
			match str(d.get("id", "")):
				"gas": s.gas = down
				"rem": s.rem = down
				"a":
					if s.car: s.hb = down
					elif down: _act(s)
				"b":
					if down: _toggle_car(s)

func _toggle_car(s) -> void:
	if s.stun > 0: return
	if s.car:
		var c = s.car
		c.driver = null; s.car = null
		s.pos = world.resolve(c.pos + c.side() * 80, FOOT_R)[0]
		s.gas = false; s.rem = false; s.hb = false
		Sfx.play("tick", 0.8)
	else:
		var best = null
		for c in cars:
			if c.kind == "police" or (c.driver != null and typeof(c.driver) != TYPE_STRING): continue
			if c.pos.distance_to(s.pos) < 130 and (best == null or c.pos.distance_to(s.pos) < best.pos.distance_to(s.pos)): best = c
		if best == null: return
		if typeof(best.driver) == TYPE_STRING:   # taking a car from its driver
			_crime(s, 1, "bajak mobil")
			var out = world.resolve(best.pos + best.side() * -90, FOOT_R)[0]
			peds.append({"loop": null, "t": 0.0, "dir": 1, "pos": out, "state": "flee", "timer": 4.0, "vel": Vector2.ZERO, "color": Color("94a3b8"), "flee": best.pos})
		best.driver = s.p
		s.car = best
		best.throttle = 0; best.brake = 0
		Sfx.play("ok", 1.1)
	_layout(s)

func _act(s) -> void:
	if s.cd > 0 or s.stun > 0: return
	var w = WEAPONS[s.weapon]
	s.cd = w.cd; s.act = 0.15
	if s.weapon == "fists":
		Sfx.play("whoosh", 1.5)
		for o in people.values():
			if o != s and o.car == null and o.pos.distance_to(s.pos + s.face * 40) < w.range:
				_knock(o, s, s.face * 600)
		for pd in peds:
			if pd.state != "down" and pd.pos.distance_to(s.pos + s.face * 40) < w.range:
				_down_ped(pd, s.face * 500, s)
		return
	for k in w.n:
		var a = s.face.angle() + (k - (w.n - 1) / 2.0) * w.spread
		var dir = Vector2.RIGHT.rotated(a)
		shots.append({"pos": s.pos + dir * 40, "vel": dir * w.speed, "by": s, "rocket": s.weapon == "rocket", "life": 0.9})
	Sfx.play("whoosh", 0.6 if s.weapon == "rocket" else 1.4)
	_scare(s.pos, 700)
	_crime(s, 1, "tembakan")
	s.ammo -= 1
	if s.ammo <= 0:
		s.weapon = "fists"
		_layout(s)

# ------------------------------------------------------------------ crimes, police
func _crime(s, n: int, _why: String) -> void:
	var before = s.wanted
	s.wanted = int(min(5, max(s.wanted, 0) + n))
	s.unseen = 0.0
	if s.wanted > before:
		main.floater("Buronan " + "*".repeat(s.wanted), _screen(s.pos) + Vector2(0, -90), Color("facc15"), 36)

func _police_tick(dt: float) -> void:
	var most = null
	for s in people.values():
		if s.wanted > 0 and (most == null or s.wanted > most.wanted): most = s
	var units = []
	for c in cars:
		if c.kind == "police": units.append(c)
	var want = 0 if most == null else int(min(4, most.wanted))
	if units.size() < want and randf() < dt * 0.8:
		var c = CityCar.new("police")
		var view = _view_rect().grow(300)
		for _k in 12:   # appear off screen, on a road
			c.pos = world.random_road_point()
			if not view.has_point(c.pos): break
		c.heading = 0.0
		c.ai = {"target": most}
		c.driver = "police"
		c.siren = 1.0
		c.grip_scale = 0.85 if rain else 1.0
		cars.append(c)
	elif units.size() > want:
		for c in units:
			if not _view_rect().grow(200).has_point(c.pos):
				cars.erase(c)
				break
	# eyes: a cruiser near and in sight keeps the stars; out of sight they fade one by one
	for s in people.values():
		if s.wanted <= 0: continue
		var seen = false
		for c in units:
			var d = c.pos.distance_to(s.pos)
			if d < 260 or (d < 900 and world.clear_line(c.pos, s.pos)):
				seen = true
				break
		if seen: s.unseen = 0.0
		else:
			s.unseen += dt
			if s.unseen > 9.0:
				s.wanted -= 1
				s.unseen = 3.0
				if s.wanted == 0: main.floater("Lolos dari polisi!", _screen(s.pos) + Vector2(0, -90), Color("4ade80"), 40)
		# caught: a cruiser right beside you while you are (nearly) stopped
		var near = false
		var my = s.car.pos if s.car else s.pos
		var spd = s.car.speed() if s.car else s.vel.length() / 24.0
		for c in units:
			if c.pos.distance_to(my) < 140 and spd < 2.5: near = true
		s.caught = s.caught + dt if near else 0.0
		if s.caught > 1.2: _busted(s)

func _busted(s) -> void:
	main.feedback(main.Tier.LARGE, _screen(s.car.pos if s.car else s.pos), Color("3b82f6"))
	main.floater("%s TERTANGKAP!" % s.p.name, Vector2(960, 300), Color.white, 56)
	Sfx.play("boom", 0.8)
	if parcel.carrier == s.p.pid:
		parcel.carrier = null
		parcel.pos = s.car.pos if s.car else s.pos
	if s.car:
		s.car.driver = null; s.car = null
	s.p.score = max(0, s.p.score - 1)
	s.wanted = 0; s.caught = 0.0; s.unseen = 0.0
	s.pos = world.station; s.vel = Vector2.ZERO; s.stun = 1.0
	var m = Party.wait("Tertangkap!", "Kembali dari kantor polisi"); m["buzz"] = 500
	Party.send(s.p, m)
	_layout(s)

# ------------------------------------------------------------------ people
func _knock(o, by, v: Vector2) -> void:
	o.vel += v
	o.stun = 0.8; o.pop = 0.3
	main.feedback(main.Tier.SMALL, _screen(o.pos), o.p.color)
	Sfx.play("hit", 1.2)
	if parcel.carrier == o.p.pid:
		parcel.carrier = null
		parcel.pos = o.pos + v.normalized() * 60
		main.floater("Paket jatuh!", _screen(o.pos) + Vector2(0, -80), Color("facc15"), 36)

func _down_ped(pd, v: Vector2, by) -> void:
	pd.state = "down"; pd.timer = 3.0; pd.vel = v
	if by: _crime(by, 1, "pejalan kaki")
	Sfx.play("hit", 1.0)
	_scare(pd.pos, 400)

func _scare(at: Vector2, radius: float) -> void:
	for pd in peds:
		if pd.state == "walk" and pd.pos.distance_to(at) < radius:
			pd.state = "flee"; pd.timer = 3.0; pd.flee = at

func _ped_tick(pd, dt: float) -> void:
	match pd.state:
		"walk":
			if pd.loop == null:
				pd.state = "flee"; pd.timer = 2.0
				return
			var r: Rect2 = pd.loop
			var per = 2.0 * (r.size.x + r.size.y)
			pd.t = fposmod(pd.t + pd.dir * 60.0 * dt / per, 1.0)
			var s = pd.t * per
			if s < r.size.x: pd.pos = r.position + Vector2(s, 0)
			elif s < r.size.x + r.size.y: pd.pos = Vector2(r.end.x, r.position.y + s - r.size.x)
			elif s < 2 * r.size.x + r.size.y: pd.pos = Vector2(r.end.x - (s - r.size.x - r.size.y), r.end.y)
			else: pd.pos = Vector2(r.position.x, r.end.y - (s - 2 * r.size.x - r.size.y))
		"flee":
			pd.timer -= dt
			var away = (pd.pos - pd.flee).normalized()
			pd.pos = world.resolve(pd.pos + away * 170 * dt, 18)[0]
			if pd.timer <= 0:
				if pd.loop == null: pd.state = "gone"
				else:
					pd.state = "walk"
		"down":
			pd.timer -= dt
			pd.pos = world.resolve(pd.pos + pd.vel * dt, 18)[0]
			pd.vel *= exp(-4.0 * dt)
			if pd.timer <= 0:
				pd.state = "flee"
				pd.timer = 1.5

func _foot_tick(s, dt: float) -> void:
	for k in ["stun", "cd", "act", "pop"]: s[k] = max(0.0, s[k] - dt)
	var drive = s.stick if s.stun <= 0 else Vector2.ZERO
	s.vel += drive * 3400 * dt
	s.vel *= exp(-8.0 * dt)
	if drive.length() > 0.2: s.face = s.face.linear_interpolate(drive.normalized(), min(1.0, dt * 14)).normalized()
	s.pos = world.resolve(s.pos + s.vel * dt, FOOT_R)[0]
	# cars push people; a fast car knocks them over (the driver's fault)
	for c in cars:
		if c.pos.distance_to(s.pos) < c.L * CityCar.PX * 0.5 + FOOT_R:
			var away = (s.pos - c.pos).normalized()
			s.pos = c.pos + away * (c.L * CityCar.PX * 0.5 + FOOT_R)
			if c.speed() > 4 and s.stun <= 0:
				var drv = _driver_state(c)
				_knock(s, drv, away * 500 + c.vel() * 0.4)
				if drv: _crime(drv, 1, "tabrak")

func _driver_state(c):
	if c.driver != null and typeof(c.driver) != TYPE_STRING: return people.get(c.driver.pid)
	return null

func _drive_inputs(c, s) -> void:
	c.handbrake = s.hb
	var tilt_live = state_t - s.tilt_at < 0.5
	if tilt_live:   # the phone held like a wheel: right hand lower turns right (heading decreases)
		c.steer_in = -s.tilt
		c.throttle = 1.0 if s.gas else (-1.0 if s.rem else 0.0)
		c.brake = 0.0
		return
	# stick: point where you want to go; the push is the throttle; GAS/REM still work
	if s.stick.length() > 0.2:
		var tgt = c.pos + s.stick.normalized() * 400
		var d = tgt - c.pos
		var diff = wrapf(atan2(d.x, d.y) - c.heading, -PI, PI)
		if abs(diff) > 2.3 and c.speed() < 6:   # it is behind you: back up
			c.throttle = -0.7
			c.steer_in = -clamp(diff * 2.0, -1.0, 1.0)
		else:
			c.throttle = s.stick.length()
			c.steer_in = clamp(diff * 2.2, -1.0, 1.0)
	else:
		c.throttle = 0.0
		c.steer_in = 0.0
	if s.gas: c.throttle = 1.0
	if s.rem: c.throttle = -1.0

# ------------------------------------------------------------------ traffic and police driving
func _ai_drive(c, dt: float) -> void:
	if c.kind == "police":
		var tgt_s = c.ai.get("target")
		var goal = c.pos
		if tgt_s and tgt_s.wanted > 0:
			goal = tgt_s.car.pos if tgt_s.car else tgt_s.pos
		var aim = goal
		if c.pos.distance_to(goal) > 600 or not world.clear_line(c.pos, goal):
			aim = _node_pos(world.next_node_toward(c.pos, goal))
		c.steer_in = c.steer_to(aim)
		c.throttle = 1.0 if c.pos.distance_to(goal) > 180 else 0.3
		c.brake = 0.0
		return
	# traffic: follow the left lane from crossing to crossing, stop for anything ahead
	var g = c.ai.goal
	var gp = world.node(int(g.x), int(g.y))
	var dir: Vector2 = c.ai.dir
	var left = Vector2(dir.y, -dir.x)
	var target = gp + left * world.LANE
	if c.pos.distance_to(target) < 90 or c.pos.distance_to(gp) < 70:
		var opts = []
		for o in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
			var nn = g + o
			if nn.x < 0 or nn.y < 0 or nn.x > world.COLS or nn.y > world.ROWS: continue
			if o == -dir.normalized().round(): continue
			opts.append(o)
		if opts.size() > 0:
			var o2 = opts[randi() % opts.size()]
			c.ai.goal = g + o2
			c.ai.dir = o2
	c.steer_in = c.steer_to(target)
	var ahead = false
	var f = c.fwd()
	for o in cars:
		if o != c and (o.pos - c.pos).dot(f) > 0 and (o.pos - c.pos).dot(f) < 200 and abs((o.pos - c.pos).dot(Vector2(f.y, -f.x))) < 60: ahead = true
	for s in people.values():
		var p2 = s.car.pos if s.car else s.pos
		if (p2 - c.pos).dot(f) > 0 and (p2 - c.pos).dot(f) < 190 and abs((p2 - c.pos).dot(Vector2(f.y, -f.x))) < 60: ahead = true
	var turn = abs(c.steer_in) > 0.4
	c.throttle = 0.0 if ahead else (0.35 if turn else 0.55)
	c.brake = 1.0 if ahead else 0.0
	if c.speed() > 9: c.throttle = 0.0

func _node_pos(n: Vector2) -> Vector2:
	return world.node(int(n.x), int(n.y))

# ------------------------------------------------------------------ main loop
func play_tick(dt: float) -> void:
	night = clamp((state_t - 30.0) / 110.0, 0.0, 1.0)
	var h = dt / 2.0
	for s in people.values():
		if s.car: _drive_inputs(s.car, s)
		else: _foot_tick(s, dt)
	for c in cars:
		if typeof(c.driver) == TYPE_STRING: _ai_drive(c, dt)
		elif c.driver == null:
			c.throttle = 0.0; c.steer_in = 0.0; c.handbrake = false; c.brake = 0.4
	var near = _view_rect().grow(300)
	var still = []
	for c in cars: still.append(c.driver == null and c.speed() < 0.05)
	for _k in 2:
		for ci in cars.size():
			var c = cars[ci]
			if still[ci]: continue   # parked and still: nothing to simulate
			# off-screen traffic takes one full step instead of two half steps (the TV CPU is slow)
			var coarse = typeof(c.driver) == TYPE_STRING and not near.has_point(c.pos)
			if coarse and _k == 1: continue
			var imp = c.step(dt if coarse else h, world)
			if imp > 3 and c.hit_cool <= 0:
				c.hit_cool = 0.25
				main.feedback(main.Tier.SMALL if imp < 8 else main.Tier.MEDIUM, _screen(c.pos), Color.white)
				Sfx.play("hit", 0.8)
		for i in cars.size():
			var pa = cars[i].pos
			for j in range(i + 1, cars.size()):
				if still[i] and still[j]: continue
				var pb = cars[j].pos
				if abs(pa.x - pb.x) > 200 or abs(pa.y - pb.y) > 200: continue
				var imp2 = CityCar.collide(cars[i], cars[j])
				if imp2 > 4:
					var a = cars[i]; var b = cars[j]
					if a.hit_cool <= 0:
						a.hit_cool = 0.25
						main.feedback(main.Tier.SMALL if imp2 < 9 else main.Tier.MEDIUM, _screen((a.pos + b.pos) / 2), Color.white)
						Sfx.play("hit", 0.7)
					for pair in [[a, b], [b, a]]:
						var ds = _driver_state(pair[0])
						if ds:
							if pair[1].kind == "police": _crime(ds, 2, "tabrak polisi")
							var vs = _driver_state(pair[1])
							if vs and parcel.carrier == vs.p.pid and imp2 > 6:
								parcel.carrier = null
								parcel.pos = pair[1].pos + pair[1].side() * 90
								main.floater("Paket direbut!", _screen(parcel.pos) + Vector2(0, -60), Color("facc15"), 36)
	for s in people.values():
		if s.car: s.pos = s.car.pos
	# people hit by cars
	var movers = []
	for c in cars:
		if c.speed() > 3.5: movers.append(c)
	for pd in peds:
		_ped_tick(pd, dt)
		if pd.state == "down" or pd.state == "gone": continue
		for c in movers:
			if abs(c.pos.x - pd.pos.x) > 120 or abs(c.pos.y - pd.pos.y) > 120: continue
			if c.pos.distance_to(pd.pos) < c.L * CityCar.PX * 0.5 + 16:
				_down_ped(pd, c.vel() * 0.6 + (pd.pos - c.pos).normalized() * 200, _driver_state(c))
	for k in range(peds.size() - 1, -1, -1):
		if peds[k].state == "gone": peds.remove(k)
	_shots_tick(dt)
	_police_tick(dt)
	_parcel_tick()
	for k in range(pickups.size() - 1, -1, -1):
		for s in people.values():
			if s.car == null and s.pos.distance_to(pickups[k].pos) < 50:
				s.weapon = pickups[k].w; s.ammo = WEAPONS[s.weapon].ammo
				main.floater(WEAPONS[s.weapon].name + "!", _screen(s.pos) + Vector2(0, -80), Color.white, 36)
				Sfx.play("ok", 1.3)
				pickups[k].pos = world.random_road_point()
				_layout(s)
				break
	_camera(dt)
	if rain:
		for k in rain_drops.size():
			rain_drops[k] += Vector2(-220, 1300) * dt
			if rain_drops[k].y > 1080: rain_drops[k] = Vector2(randf() * 2100, -20)
	if state_t > TIME: set_state(S.REVEAL)

func _shots_tick(dt: float) -> void:
	var keep = []
	for sh in shots:
		sh.life -= dt
		sh.pos += sh.vel * dt
		var hit = null
		for o in people.values():
			if o != sh.by and o.car == null and o.pos.distance_to(sh.pos) < FOOT_R + 8: hit = o
		var blocked = world.resolve(sh.pos, 4)[1] != Vector2.ZERO
		var hit_car = null
		for c in cars:
			if c.pos.distance_to(sh.pos) < 50 and c.driver != sh.by.p: hit_car = c
		var hit_ped = null
		for pd in peds:
			if pd.state != "down" and pd.pos.distance_to(sh.pos) < 22: hit_ped = pd
		if hit or blocked or hit_car or hit_ped or sh.life <= 0:
			if sh.rocket:
				main.feedback(main.Tier.LARGE, _screen(sh.pos), Color("fb923c"))
				Sfx.play("boom")
				for o in people.values():
					if o.pos.distance_to(sh.pos) < 220 and o.car == null: _knock(o, sh.by, (o.pos - sh.pos).normalized() * 900)
				for c in cars:
					if c.pos.distance_to(sh.pos) < 240:
						var away = (c.pos - sh.pos).normalized() / CityCar.PX * 14.0
						c.vx += away.dot(c.fwd()); c.vy += away.dot(c.side()); c.r += rand_range(-2, 2)
						if c.kind == "police": _crime(sh.by, 1, "serang polisi")
				for pd in peds:
					if pd.state != "down" and pd.pos.distance_to(sh.pos) < 220: _down_ped(pd, (pd.pos - sh.pos).normalized() * 700, sh.by)
			else:
				if hit: _knock(hit, sh.by, sh.vel.normalized() * 400)
				if hit_ped: _down_ped(hit_ped, sh.vel.normalized() * 300, sh.by)
				if hit_car and hit_car.kind == "police": _crime(sh.by, 1, "tembak polisi")
				main.fx.burst(_screen(sh.pos), Color("fde68a"), 3, 140, 5)
			continue
		keep.append(sh)
	shots = keep

func _parcel_tick() -> void:
	if parcel.carrier == null:
		for s in people.values():
			if s.stun <= 0 and (s.car.pos if s.car else s.pos).distance_to(parcel.pos) < (90 if s.car else 50):
				parcel.carrier = s.p.pid
				main.floater("%s bawa paket!" % s.p.name, _screen(parcel.pos) + Vector2(0, -80), Color("facc15"), 40)
				Sfx.play("ok", 1.2)
				break
	else:
		var s = people.get(parcel.carrier)
		if s == null:
			parcel.carrier = null
			return
		parcel.pos = s.car.pos if s.car else s.pos
		if parcel.pos.distance_to(drop.pos) < 110:
			s.p.score += 3
			main.feedback(main.Tier.LARGE, _screen(drop.pos), Color("4ade80"))
			main.floater("Paket sampai di %s! +3" % drop.name, Vector2(960, 260), Color.white, 52)
			Sfx.play("win")
			s.p.emote = "dance"; s.p.emote_until = OS.get_ticks_msec() + 2000
			_new_parcel()

## Bake one city chunk per frame into its own Viewport; once rendered the chunk layer draws that texture.
func _bake_step() -> void:
	for w in bake_wait.duplicate():
		w[2] -= 1
		if w[2] <= 0:
			# copy to a plain texture and free the viewport: 30 live render targets cost every frame on the Mali
			var img = w[1].get_texture().get_data()
			var tx = ImageTexture.new()
			tx.create_from_image(img, Texture.FLAG_FILTER)
			if typeof(w[0]) == TYPE_STRING:
				car_sprites[w[0]] = tx
				for c in cars:
					if c.sprite_key() == w[0]: c.sprite = tx
			else:
				w[0].tex = tx; w[0].update()
			w[1].queue_free()
			bake_wait.erase(w)
	for c in cars:   # cars added later (police units) pick up a finished sprite or queue their look
		if c.sprite == null:
			var key = c.sprite_key()
			if car_sprites.get(key) is Texture: c.sprite = car_sprites[key]
			elif not car_sprites.has(key):
				car_sprites[key] = true
				bake_queue.append(c)
	if bake_queue.empty(): return
	var l = bake_queue.pop_front()
	if not (l is CityLayer):
		_bake_car(l)
		return
	var r: Rect2 = l.arg
	var vp = Viewport.new()
	vp.size = (r.size * BAKE_PX / max(r.size.x, r.size.y)).ceil()
	vp.usage = Viewport.USAGE_2D
	vp.disable_3d = true
	vp.render_target_v_flip = true
	vp.render_target_update_mode = Viewport.UPDATE_ONCE
	var k = BAKE_PX / max(r.size.x, r.size.y)
	var src = CityLayer.new()
	src.target = world; src.method = "draw_chunk"; src.arg = r; src.origin = r.position
	src.scale = Vector2(k, k)
	vp.add_child(src)
	add_child(vp)
	bake_wait.append([l, vp, 3])

func _bake_car(c) -> void:
	var vp = Viewport.new()
	vp.size = Vector2(c.L * CityCar.PX + 24, c.Wd * CityCar.PX + 36).ceil()
	vp.usage = Viewport.USAGE_2D
	vp.disable_3d = true
	vp.transparent_bg = true
	vp.render_target_v_flip = true
	vp.render_target_update_mode = Viewport.UPDATE_ONCE
	var src = CityLayer.new()
	src.target = c; src.method = "_bake_body"; src.position = vp.size / 2
	vp.add_child(src)
	add_child(vp)
	bake_wait.append([c.sprite_key(), vp, 3])

func _camera(dt: float) -> void:
	var pts = []
	for s in people.values(): pts.append(s.car.pos if s.car else s.pos)
	if pts.empty(): pts.append(world.station)
	var box = Rect2(pts[0], Vector2.ZERO)
	for p in pts: box = box.expand(p)
	box = box.grow(380)
	var want = clamp(min(1920.0 / box.size.x, 1080.0 / box.size.y), 0.36, 0.95)
	var fastest = 0.0
	for s in people.values():
		if s.car: fastest = max(fastest, s.car.speed())
	want = min(want, 0.95 - fastest * 0.012)   # look further ahead at speed
	zoom = lerp(zoom, want, 1.0 - exp(-2.0 * dt))
	focus = focus.linear_interpolate(Toon.center(box), 1.0 - exp(-4.0 * dt))
	var half = Vector2(960, 540) / zoom
	focus.x = clamp(focus.x, half.x, max(half.x, world.W - half.x))
	focus.y = clamp(focus.y, half.y, max(half.y, world.H - half.y))
	cam.scale = Vector2(zoom, zoom)
	cam.position = Vector2(960, 540) - focus * zoom
	glow.scale = cam.scale
	glow.position = cam.position
	# afternoon to night: the city darkens and turns blue; the glow layer is not tinted
	var dusk = Color(1.0, 0.86, 0.72)
	var dark = Color(0.36, 0.42, 0.68)
	cam.modulate = Color.white.linear_interpolate(dusk, min(1.0, night * 2.0)).linear_interpolate(dark, max(0.0, night * 2.0 - 1.0))
	if rain: cam.modulate = cam.modulate.darkened(0.12)
	dyn.update()
	glow.update()

func _view_rect() -> Rect2:
	return Rect2(-cam.position / zoom, Vector2(1920, 1080) / zoom)

func _screen(p: Vector2) -> Vector2:
	return cam.position + p * zoom

func reveal_start() -> void:
	var r = Party.ranking()
	for i in r.size():
		Party.send(r[i], Party.result(i + 1, "Raja jalanan!" if i == 0 else "Peringkat %d" % (i + 1), "%d poin" % r[i].score, 300 if i == 0 else 0))
	if r.size() > 0:
		r[0].emote = "dance"; r[0].emote_until = OS.get_ticks_msec() + 3000
	Sfx.play("win")
func reveal_seconds() -> float: return 5.0
func shown_score(p) -> int: return p.score

# ------------------------------------------------------------------ AI players
func bot_think(p) -> Array:
	var s = people.get(p.pid)
	if s == null: return []
	var goal = drop.pos if parcel.carrier == p.pid else parcel.pos
	if s.car == null:
		# walk to the nearest free car unless the goal is close
		var best = null
		for c in cars:
			if c.kind != "police" and (c.driver == null or typeof(c.driver) == TYPE_STRING) and (best == null or c.pos.distance_to(s.pos) < best.pos.distance_to(s.pos)): best = c
		var tgt = goal
		if best and s.pos.distance_to(goal) > 500: tgt = best.pos
		var d = tgt - s.pos
		var out = [{"t": "stick", "x": d.normalized().x, "y": d.normalized().y}]
		if best and best.pos.distance_to(s.pos) < 120 and s.pos.distance_to(goal) > 500: out.append({"t": "btn", "id": "b", "down": true})
		return out
	var c = s.car
	var aim = goal
	if c.pos.distance_to(goal) > 500 or not world.clear_line(c.pos, goal):
		aim = _node_pos(world.next_node_toward(c.pos, goal))
		if c.pos.distance_to(aim) < 120: aim = goal if world.clear_line(c.pos, goal) else _node_pos(world.next_node_toward(c.pos + (goal - c.pos).normalized() * 200, goal))
	var dd = (aim - c.pos).normalized()
	return [{"t": "stick", "x": dd.x * 0.85, "y": dd.y * 0.85}]

# ------------------------------------------------------------------ drawing
func draw_world(ci: CanvasItem, _arg) -> void:
	var view = _view_rect().grow(120)
	# delivery address and the parcel: pulsing rings
	var pulse = 0.5 + 0.5 * sin(t * 5)
	Toon.oval(ci, drop.pos, 110, 110, Color(0.29, 0.87, 0.5, 0.18 + 0.12 * pulse))
	ci.draw_arc(drop.pos, 110, 0, TAU, 40, Color("4ade80"), 8, true)
	Toon.text(ci, drop.name, drop.pos + Vector2(0, -130), 40, Color.white, 0, 8)
	for pk in pickups:
		if not view.has_point(pk.pos): continue
		ci.draw_texture_rect(art("res://art/props/%s.svg" % pk.w), Rect2(pk.pos - Vector2(30, 30 + 6 * pulse), Vector2(60, 60)), false)
	if parcel.carrier == null:
		ci.draw_arc(parcel.pos, 60 + 10 * pulse, 0, TAU, 32, Color("facc15"), 6, true)
		_box(ci, parcel.pos)
	for sh in shots:
		ci.draw_line(sh.pos, sh.pos - sh.vel.normalized() * (40 if not sh.rocket else 26), Color(1, 0.9, 0.5, 0.6), 8 if not sh.rocket else 14)
		ci.draw_circle(sh.pos, 7 if not sh.rocket else 13, Color("fde68a") if not sh.rocket else Color("f43f5e"))
	for pd in peds:
		if not view.has_point(pd.pos): continue
		var down = pd.state == "down"
		if zoom < 0.62:   # far away the face is a few pixels: a plain dot is enough and far cheaper on the TV
			ci.draw_circle(pd.pos + Vector2(0, -16), 18, Toon.INK)
			ci.draw_circle(pd.pos + Vector2(0, -16), 14, pd.color if not down else pd.color.darkened(0.4))
			continue
		Toon.mascot(ci, pd.pos + Vector2(0, -22), 20, pd.color, t + pd.t * 10, 1.4 if down else 1.0, Vector2.ZERO, 2 if down else (1 if pd.state == "flee" else 0))
	for c in cars:
		if not view.has_point(c.pos): continue
		c.draw(ci, t, night)
		var ds = _driver_state(c)
		if ds:
			Toon.buddy(ci, c.pos + Vector2(0, -18), 18, ds.p.color, t)
			if parcel.carrier == ds.p.pid: _box(ci, c.pos + Vector2(28, 20), 0.6)
		if c.siren > 0 and fmod(t * 6, 1.0) < 0.5: Toon.oval(ci, c.pos, 90, 90, Color(0.3, 0.5, 1.0, 0.12))
	for s in people.values():
		var p = s.car.pos if s.car else s.pos
		if s.car == null:
			Toon.oval(ci, s.pos + Vector2(0, FOOT_R * 0.8), FOOT_R, FOOT_R * 0.35, Color(0, 0, 0, 0.3))
			Toon.buddy(ci, s.pos + Vector2(0, -FOOT_R), FOOT_R, s.p.color, t, 1.0 + s.pop, s.face, 2 if s.stun > 0 else (3 if s.act > 0 else 0), s.p.joined_at % 7)
			if s.act > 0: Toon.blob(ci, s.pos + s.face * 40 + Vector2(0, -FOOT_R * 0.7), 10, 10, s.p.color.lightened(0.2), 3)
			if parcel.carrier == s.p.pid: _box(ci, s.pos + Vector2(0, -FOOT_R * 2.4), 0.7)
		Toon.text(ci, s.p.name.left(8), p + Vector2(0, 60), 26, Color.white, 0, 6)
		if s.wanted > 0:
			for k in s.wanted: Toon.star(ci, p + Vector2(-(s.wanted - 1) * 14 + k * 28, -90), 12, Color("facc15") if fmod(s.unseen, 0.6) < 0.4 else Color("fde68a"), 3)

## The minimap's streets and blocks never change: paint them once into a small texture.
func _minimap_tex(size: Vector2) -> Texture:
	var img = Image.new()
	img.create(int(size.x), int(size.y), false, Image.FORMAT_RGBA8)
	img.fill(Color("3f4655"))
	var k = size.x / world.W
	for bl in world.blocks:
		var col = Color("64748b")
		if bl.kind == "park": col = Color("4d7c0f")
		elif bl.kind == "plaza": col = Color("d8cfb9")
		elif bl.kind == "police": col = Color("1d4ed8")
		var r = Rect2(bl.rect.position * k, bl.rect.size * k)
		img.lock()
		for x in range(int(r.position.x), min(int(r.end.x), int(size.x))):
			for y in range(int(r.position.y), min(int(r.end.y), int(size.y))): img.set_pixel(x, y, col)
		img.unlock()
	var tx = ImageTexture.new()
	tx.create_from_image(img, Texture.FLAG_FILTER)
	return tx

func _box(ci: CanvasItem, p: Vector2, k := 1.0) -> void:
	var r = Rect2(p - Vector2(26, 22) * k, Vector2(52, 44) * k)
	Toon.panel(ci, r, Color("b45309"), 6 * k, 4, 0)
	ci.draw_line(Vector2(p.x, r.position.y), Vector2(p.x, r.end.y), Color("facc15"), 8 * k)
	ci.draw_line(Vector2(r.position.x, p.y), Vector2(r.end.x, p.y), Color("facc15"), 8 * k)

## Light at night, drawn without the night tint: lamp pools, lit windows, headlight beams.
func draw_glow(ci: CanvasItem, _arg) -> void:
	if night < 0.05: return
	var view = _view_rect().grow(200)
	for l in world.lamps:
		if view.has_point(l): Toon.oval(ci, l, 120, 120, Color(1.0, 0.85, 0.5, 0.16 * night))
	for b in world.buildings:
		if not b.rect.intersects(view): continue
		var r: Rect2 = b.rect
		var k = 0
		var x = r.position.x + 24
		while x < r.end.x - 30:
			if (k * 7 + int(r.position.y)) % 3 != 0: ci.draw_rect(Rect2(x, r.end.y - 14, 18, 8), Color(1.0, 0.86, 0.4, 0.8 * night))
			x += 40; k += 1
	for c in cars:
		if not view.has_point(c.pos): continue
		var f = c.fwd(); var sd = c.side()
		var front = c.pos + f * c.L * CityCar.PX * 0.5
		ci.draw_colored_polygon(PoolVector2Array([front + sd * 20, front - sd * 20, front + f * 260 - sd * 90, front + f * 260 + sd * 90]), Color(1.0, 0.95, 0.7, 0.13 * night))

## Screen-space overlays: rain, the minimap, arrows to the parcel and the address.
func draw_stage() -> void:
	if rain:   # one batched call: hundreds of single lines cost the Mali a draw call each
		var seg = PoolVector2Array()
		for d in rain_drops:
			seg.append(d); seg.append(d + Vector2(-10, 40))
		draw_multiline(seg, Color(0.75, 0.85, 1.0, 0.35), 2)
	# arrows at the screen edge toward off-screen targets
	var view = Rect2(Vector2.ZERO, Vector2(1920, 1080)).grow(-80)
	for tg in [[parcel.pos, Color("facc15")], [drop.pos, Color("4ade80")]]:
		var sp = _screen(tg[0])
		if view.has_point(sp): continue
		var c = Vector2(960, 540)
		var d = (sp - c).normalized()
		var edge = c + d * min(abs(900.0 / max(0.01, abs(d.x))), abs(460.0 / max(0.01, abs(d.y))))
		var pts = PoolVector2Array([edge + d * 30, edge - d * 20 + d.tangent() * 22, edge - d * 20 - d.tangent() * 22])
		draw_colored_polygon(pts, tg[1])
		draw_polyline(Toon.closed(pts), Toon.INK, 5, true)
	# minimap
	var mm = Rect2(1560, 120, 320, 320.0 * world.H / world.W)
	var k = mm.size.x / world.W
	Toon.panel(self, mm.grow(8), Color("0b1220"), 14, 5, 0)
	if minimap == null: minimap = _minimap_tex(mm.size)
	draw_texture_rect(minimap, mm, false)
	draw_circle(mm.position + drop.pos * k, 9, Color("4ade80"))
	draw_circle(mm.position + parcel.pos * k, 7, Color("facc15"))
	for c in cars:
		if c.kind == "police": draw_circle(mm.position + c.pos * k, 5, Color("ef4444") if fmod(t * 4, 1.0) < 0.5 else Color("3b82f6"))
	for s in people.values():
		draw_circle(mm.position + (s.car.pos if s.car else s.pos) * k, 7, Toon.INK)
		draw_circle(mm.position + (s.car.pos if s.car else s.pos) * k, 5, s.p.color)
	draw_rect(Rect2(mm.position + _view_rect().position * k, _view_rect().size * k), Color(1, 1, 1, 0.6), false, 2)
	if state == S.PLAY:
		var left = max(0, TIME - state_t)
		Toon.text(self, "%d:%02d" % [int(left) / 60, int(left) % 60], Vector2(1720, 100), 36, Color.white, 0, 8)
	if state == S.REVEAL:
		var r = Party.ranking()
		var s2 = ("%s raja jalanan!" % r[0].name) if r.size() > 0 else "Selesai"
		var w2 = Toon.text_width(s2, 64) + 100
		Toon.panel(self, Rect2(960 - w2 / 2, 160, w2, 110), Color("facc15"), 55, 8, 10)
		Toon.text(self, s2, Vector2(960, 238), 64, Toon.INK, 0)
