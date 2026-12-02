extends "res://scripts/games/party_game.gd"
## Tahoe Kart: a 3D kart race for 1-4 phones (split screen) plus CPU racers, 8 karts, 3 laps on Pantai Tahoe.
## Steer by tilting the phone, GAS to drive, hold DRIFT through a corner to charge a turbo, ITEM to use what the
## gift box gave you. Kart rules (speeds, drift turbo tiers, item odds by place, CPU pure pursuit, wall glancing,
## eighth-lap checkpoints) ported from OpenWii's kart game (MIT, Patrick Sun, see CREDITS.md); every model, the
## track and the interface are original. Rendered at 2/3 resolution with one unshaded vertex-colour material.

const KTrack = preload("res://scripts/games/kart/track.gd")
const KBuild = preload("res://scripts/games/kart/build.gd")
const KScene = preload("res://scripts/games/kart/scene.gd")
const POINTS = [10, 8, 6, 5, 4, 3, 2, 1]
const ITEMS = ["pisang", "bola", "rudal", "turbo", "perisai"]
const ITEM_NAMES = {"pisang": "Pisang", "bola": "Bola Pantul", "rudal": "Rudal", "turbo": "Turbo", "perisai": "Perisai"}
const CPU_NAMES = ["Kiki", "Bobo", "Lulu", "Tono", "Mimi", "Dodo", "Nana", "Pipo"]
const SKY = Color("7dd3fc")

# what a game built on this engine configures (Tahoe Kart's values; Rally 3D overrides configure())
var laps = 3
var racers_max = 8
var control = null     # track control points (null: Pantai Tahoe)
var road_half = 9.0
var wall_half = 12.5
var theme = {}         # colours and scenery for kart/scene.gd
var use_items = true
var slide = 0.0        # rally: how much the tail steps out when steering at speed
var offroad_k = 0.43
var sky = SKY
var fog = Color("bfe6f7")
var track
var mat
var gworld = World.new()
var root = Spatial.new()
var views = []      # {box: ViewportContainer, vp, cam, rect, racer, cpos, clook}
var racers = []
var boxes = []      # {s, lat, node, wait}
var coins = []      # {s, lat, node, wait}
var drops = []      # bananas on the road {s, lat, node}
var shots = []      # bounce balls and rockets {kind, s, lat, vlat, speed, life, owner, target, node}
var pads = []       # boost pads: track distances
var sparks = []     # 2D effects {pos3, col, t, life}
var meshes = {}
var race_t = 0.0
var lead_prog = 0.0
var buckets = {}    # int(s / 8) -> boxes and coins near that distance
var first_finish = -1.0
var finished_order = []
var flash = ""      # big centre message
var flash_t = 0.0
var mini = PoolVector2Array()
var mini_rect = Rect2()

func get_id() -> String: return "kart"
func play_start() -> void:
	# start boost, OpenWii style: press GAS as the count reaches 1 for a rocket start; too early and the wheels spin
	for r in racers:
		if r.cpu:
			if randf() < 0.4: r.boost = 0.8
			continue
		if r.p: _layout(r)
		if r.gas_at >= 1.6 and r.gas_at <= 2.5:
			r.boost = 1.0
			_flash_for(r, "START ROKET!")
			Sfx.play("ok", 1.5)
		elif r.gas_at >= 0 and r.gas_at < 1.6:
			r.spin = 0.7

func round_label() -> String: return "Tahoe Kart"
func max_play() -> float: return 240.0

func configure() -> void:
	title = "Tahoe Kart"; accent = Color("f43f5e")
	how_to = "Miringkan HP untuk setir, GAS untuk jalan, tahan DRIFT di tikungan untuk turbo!"
	map_name = "Pantai Tahoe"

func vehicle_mesh(b, col: Color) -> ArrayMesh: return b.kart(col, mat)

func setup() -> void:
	rounds = 1; hud = false
	configure()
	track = KTrack.new(control, road_half, wall_half)
	mat = KBuild.material()
	var env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = sky
	env.fog_enabled = true
	env.fog_color = fog
	env.fog_depth_begin = 140.0
	env.fog_depth_end = 360.0
	gworld.environment = env
	KScene.new(track, theme).build(root, mat)
	var b = KBuild.new()
	meshes.box = b.item_box(mat)
	meshes.coin = b.coin(mat)
	meshes.pisang = b.banana(mat)
	meshes.bola = b.bounce_ball(mat)
	meshes.rudal = b.rocket(mat)
	meshes.shadow = b.shadow(mat)
	_build_pads(b)
	for f in ([0.16, 0.47, 0.76] if use_items else []):
		for lat in [-6.0, -2.0, 2.0, 6.0]:
			boxes.append({"s": track.length * f, "lat": lat, "node": _spawn(meshes.box), "wait": 0.0})
	for f in ([0.08, 0.3, 0.58, 0.88] if use_items else []):
		for k in 5:
			coins.append({"s": track.length * f + k * 4.0, "lat": sin(f * 20.0) * 5.0, "node": _spawn(meshes.coin), "wait": 0.0})
	for c in boxes + coins:
		var p = track.at(c.s, c.lat)
		c.node.translation = p + Vector3(0, 1.3, 0)
		c["coin"] = c in coins
		var key = int(track.wrap(c.s) / 8.0)
		if not buckets.has(key): buckets[key] = []
		buckets[key].append(c)
	# minimap outline
	var lo = Vector2(1e9, 1e9); var hi = Vector2(-1e9, -1e9)
	for p in track.pts:
		lo.x = min(lo.x, p.x); lo.y = min(lo.y, p.z); hi.x = max(hi.x, p.x); hi.y = max(hi.y, p.z)
	var sz = hi - lo
	var k = 300.0 / max(sz.x, sz.y)
	mini_rect = Rect2(lo, sz)
	var i = 0
	while i < track.n:
		mini.append((Vector2(track.pts[i].x, track.pts[i].z) - lo) * k)
		i += 6
	mini.append(mini[0])

func _spawn(mesh: Mesh) -> MeshInstance:
	var mi = MeshInstance.new()
	mi.mesh = mesh
	root.add_child(mi)
	return mi

func _build_pads(b) -> void:
	b.begin()
	for f in [0.36, 0.84]:
		var s0 = track.length * f
		pads.append(s0)
		for k in 3:
			var s = s0 + k * 2.2
			var p = track.at(s); var r = track.right[track.idx(s)]; var fw = track.fwd[track.idx(s)]
			var up = Vector3(0, 0.1, 0)
			b.quad(p - r * 3.2 + up, p + r * 3.2 + up, p + r * 3.2 + fw * 2 + up, p - r * 3.2 + fw * 2 + up, Color("f97316"), false)
			b.tri(p - r * 2.4 + up * 1.2 + fw * 0.3, p + r * 2.4 + up * 1.2 + fw * 0.3, p + fw * 1.8 + up * 1.2, Color("fde047"), false)
	var mi = MeshInstance.new()
	mi.mesh = b.commit(mat)
	root.add_child(mi)

# ------------------------------------------------------------------ race setup
func round_start() -> void:
	for r in racers:
		r.node.queue_free(); r.shadow.queue_free()
	for d in drops + shots: d.node.queue_free()
	racers.clear(); drops.clear(); shots.clear(); finished_order.clear()
	race_t = 0.0; first_finish = -1.0
	var on = Party.online()
	var humans = []
	for p in on:
		if not p.bot: humans.append(p)
	var used = []
	for p in on: used.append(p.color.to_html(false))
	var entries = []
	for p in humans: entries.append({"p": p, "name": p.name, "color": p.color, "cpu": false, "skill": 1.0})
	for p in on:
		if p.bot: entries.append({"p": p, "name": p.name, "color": p.color, "cpu": true, "skill": 0.97})
	var ci = 0
	for c in Toon.PLAYER:
		if entries.size() >= racers_max: break
		if c.to_html(false) in used: continue
		entries.append({"p": null, "name": CPU_NAMES[ci], "color": c, "cpu": true, "skill": 0.91 + 0.015 * ci})
		ci += 1
	var b = KBuild.new()
	for i in entries.size():
		var e = entries[i]
		var grid = entries.size() - 1 - i   # humans start at the back, like OpenWii's player
		var prog = -8.0 - floor(grid / 2.0) * 6.0
		var lat = 3.0 if grid % 2 else -3.0
		var key = e.color.to_html(false)
		if not meshes.has(key): meshes[key] = vehicle_mesh(b, e.color)
		var r = {"id": i, "p": e.p, "name": e.name, "color": e.color, "cpu": e.cpu, "skill": e.skill,
			"progress": prog, "s": track.wrap(prog), "lat": lat, "y": 0.0, "heading": track.heading_at(prog),
			"speed": 0.0, "side_v": 0.0, "steer": 0.0, "drift": 0, "charge": 0.0, "tier": 0, "hop": 0.0,
			"boost": 0.0, "star": 0.0, "spin": 0.0, "coins": 0, "next_cp": track.length / 8.0, "cps": 0, "finish": -1.0,
			"item": "", "roulette": 0.0, "item_delay": 0.0, "wall_cd": 0.0, "lane_t": randf() * 10.0,
			"gas_at": -1.0, "wrong": 0.0, "stuck": 0.0, "stuck_prog": prog,
			"gas": false, "rem": false, "drift_in": false, "item_in": false, "last_drift": false, "last_item": false,
			"tilt": 0.0, "tilt_at": -9.0, "stick": 0.0, "pos": Vector3.ZERO, "lean": 0.0, "place": i + 1}
		r.pos = track.at(prog, lat)
		r.node = _spawn(meshes[key])
		r.shadow = _spawn(meshes.shadow)
		racers.append(r)
	_make_views(humans)
	for r in racers:
		if r.p and not r.cpu: _layout(r)
	_sync(0.0)

func _layout(r) -> void:
	Party.send(r.p, {"v": "drive", "tilt": true, "buttons": [{"id": "gas", "label": "GAS"}, {"id": "rem", "label": "REM"}, {"id": "a", "label": "DRIFT"}, {"id": "b", "label": "ITEM"}]})

func _make_views(humans: Array) -> void:
	if root.get_parent(): root.get_parent().remove_child(root)
	for v in views: v.box.queue_free()
	views.clear()
	var n = clamp(humans.size(), 1, 4)
	var rects = [Rect2(0, 0, 1920, 1080)]
	if n == 2: rects = [Rect2(0, 0, 1920, 538), Rect2(0, 542, 1920, 538)]
	elif n >= 3: rects = [Rect2(0, 0, 958, 538), Rect2(962, 0, 958, 538), Rect2(0, 542, 958, 538), Rect2(962, 542, 958, 538)]
	for i in rects.size():
		var rect: Rect2 = rects[i]
		var box = ViewportContainer.new()
		box.show_behind_parent = true
		box.rect_position = rect.position
		box.rect_scale = Vector2(1.5, 1.5)
		var vp = Viewport.new()
		vp.size = (rect.size / 1.5).floor()
		box.rect_size = vp.size
		vp.world = gworld
		vp.usage = Viewport.USAGE_3D_NO_EFFECTS
		vp.msaa = Viewport.MSAA_DISABLED
		vp.hdr = false
		vp.shadow_atlas_size = 0
		vp.render_target_update_mode = Viewport.UPDATE_ALWAYS
		box.add_child(vp)
		if i == 0: vp.add_child(root)
		var cam = Camera.new()
		cam.fov = 70.0 if n == 1 else (52.0 if n == 2 else 66.0)
		cam.near = 0.5
		cam.far = 420.0
		vp.add_child(cam)
		cam.current = true
		add_child(box)
		vp.get_texture().flags = Texture.FLAG_FILTER
		var target = null
		if i < humans.size():
			for r in racers:
				if r.p == humans[i]: target = r
		if target == null: target = racers[racers.size() - 1 - i] if racers.size() > i else racers[0]
		views.append({"box": box, "vp": vp, "cam": cam, "rect": rect, "racer": target, "cpos": Vector3.ZERO, "clook": Vector3.ZERO, "init": false})

func player_changed() -> void:
	for r in racers:
		if r.p and not Party.players.has(r.p.pid): r.cpu = true

# ------------------------------------------------------------------ input
func _racer_of(p):
	for r in racers:
		if r.p == p: return r
	return null

func msg(p, d: Dictionary) -> void:
	var r = _racer_of(p)
	if r == null or r.cpu: return
	if state == S.INTRO and d.get("t") == "btn" and d.get("id") == "gas" and d.get("down") and r.gas_at < 0: r.gas_at = state_t
	match d.get("t"):
		"tilt":
			r.tilt = clamp(float(d.get("s", 0)), -1.0, 1.0)
			r.tilt_at = race_t + state_t
		"stick":
			r.stick = clamp(float(d.get("x", 0)), -1.0, 1.0)
		"btn":
			var down = bool(d.get("down"))
			match str(d.get("id", "")):
				"gas": r.gas = down
				"rem": r.rem = down
				"a": r.drift_in = down
				"b": r.item_in = down

func remote(a: String, pressed: bool) -> bool:
	# the TV remote drives the first human too: OK = gas, left/right steer
	if racers.empty() or views.empty(): return true
	var r = views[0].racer
	if r.cpu: return true
	match a:
		"ok": r.gas = pressed
		"left": r.stick = -1.0 if pressed else 0.0
		"right": r.stick = 1.0 if pressed else 0.0
		"down": r.item_in = pressed
		"up": r.drift_in = pressed
	return false

# ------------------------------------------------------------------ simulation (OpenWii rules)
static func top_speed(c: int) -> float: return 36.0 + clamp(c, 0, 10) * 0.55
static func turbo_tier(c: float) -> int: return 3 if c >= 3.4 else (2 if c >= 2.0 else (1 if c >= 0.8 else 0))
static func wrapa(a: float) -> float: return atan2(sin(a), cos(a))

func roll_item(place: int) -> String:
	var rear = clamp((place - 1) / 7.0, 0.0, 1.0)
	var w = [0.42 * (1 - rear) + 0.04, 0.36 * (1 - rear) + 0.07, 0.16 + 0.01 + 0.16 * rear, 0.04 + 0.29 * rear, 0.01 + 0.26 * rear]
	var tot = 0.0
	for x in w: tot += x
	var u = randf() * tot
	for i in w.size():
		u -= w[i]
		if u < 0: return ITEMS[i]
	return "turbo"

func _cpu_input(r) -> Dictionary:
	var lead = clamp(9.0 + abs(r.speed) * 0.32, 9.0, 23.0)
	var lane = sin(race_t * 0.19 + r.id * 2.1) * 3.5
	var p = track.at(r.s + lead, lane)
	var desired = atan2(p.x - r.pos.x, -(p.z - r.pos.z))
	var steer = clamp(wrapa(desired - r.heading) * 2.8, -1.0, 1.0)
	r.item_delay -= 1.0 / 30.0
	return {"gas": true, "rem": false, "steer": steer, "drift": abs(steer) > 0.22 and r.speed > 22, "item": r.item != "" and r.item_delay < 0}

func _human_input(r) -> Dictionary:
	var steer = r.stick
	if race_t + state_t - r.tilt_at < 0.6: steer = clamp(r.tilt * 1.6, -1.0, 1.0)
	return {"gas": r.gas, "rem": r.rem, "steer": steer, "drift": r.drift_in, "item": r.item_in}

func _move(r, inp: Dictionary, dt: float) -> void:
	r.hop = max(0.0, r.hop - dt)
	r.boost = max(0.0, r.boost - dt)
	r.star = max(0.0, r.star - dt)
	r.spin = max(0.0, r.spin - dt)
	r.wall_cd = max(0.0, r.wall_cd - dt)
	r.side_v *= exp(-dt * 2.5)
	if r.roulette > 0:
		r.roulette -= dt
		if r.roulette <= 0:
			r.item = roll_item(r.place)
			r.item_delay = rand_range(1.0, 4.0)
			if not r.cpu: Sfx.play("ok", 1.2)
	if inp.item and not r.last_item and r.item != "" and r.finish < 0: _use_item(r)
	var spinning = r.spin > 0
	var steer = 0.0 if spinning else inp.steer
	r.steer += (steer - r.steer) * (1 - exp(-dt * 20))
	if inp.drift and not r.last_drift and r.speed > 8 and not spinning: r.hop = 0.36
	if inp.drift and r.drift == 0 and abs(steer) > 0.14 and r.speed > 12 and not spinning:
		r.drift = int(sign(steer)); r.charge = 0.0
	if r.drift != 0 and (not inp.drift or r.speed < 8 or spinning):
		var tier = turbo_tier(r.charge)
		if tier > 0 and not spinning:
			r.boost = max(r.boost, [0.0, 0.65, 1.35, 2.15][tier])
			if not r.cpu: Sfx.play("ok", 1.0 + tier * 0.15)
		r.drift = 0; r.charge = 0.0; r.tier = 0
	if r.drift != 0:
		r.charge += dt * (0.7 + 0.7 * abs(steer))
		r.tier = turbo_tier(r.charge)
	var offroad = abs(r.lat) > track.ROAD_HALF + 1.4
	var mx = top_speed(r.coins)
	if r.cpu:
		var leader = lead_prog
		mx *= r.skill * clamp(1.0 + (leader - r.progress) / 1400.0, 0.93, 1.09)
	if r.boost > 0: mx = 55.0
	if r.star > 0: mx = 53.0
	if offroad and r.boost <= 0 and r.star <= 0: mx *= offroad_k
	if r.finish >= 0: mx = 18.0
	if spinning: r.speed *= exp(-5 * dt)
	elif inp.rem: r.speed = max(-10.0, r.speed - 28 * dt)
	elif inp.gas or r.finish >= 0:
		r.speed += (35.0 if r.boost > 0 or r.star > 0 else 15.0) * dt
		r.speed = min(r.speed, mx)
	else:
		r.speed = sign(r.speed) * max(0.0, abs(r.speed) - 5.5 * dt)
	if r.speed > mx: r.speed = max(mx, r.speed - 36 * dt)
	var turn = (r.drift * 0.12 + r.steer * 0.92 if r.drift != 0 else r.steer) * 1.48
	r.heading = wrapa(r.heading + turn * clamp(r.speed / 20.0, -0.5, 1.0) * dt)
	if slide > 0 and not spinning: r.side_v -= r.steer * clamp(r.speed, 0.0, 40.0) * slide * dt
	var prev_s = r.s
	var prev_prog = r.progress
	r.pos.x += (sin(r.heading) * r.speed + cos(r.heading) * r.side_v) * dt
	r.pos.z += (-cos(r.heading) * r.speed + sin(r.heading) * r.side_v) * dt
	var pr = track.project(r.pos, r.s)
	r.s = pr[0]; r.lat = pr[1]; r.y = pr[2]
	var lim = track.WALL_HALF - 1.0
	if abs(r.lat) > lim:
		var sd = sign(r.lat)
		r.pos = track.at(r.s, sd * lim)
		r.lat = sd * lim
		var tangent = track.heading_at(r.s)
		var err = wrapa(r.heading - tangent)
		if sign(err) == sd and abs(err) > 0.01:
			r.heading = wrapa(tangent + err * 0.6)
			r.speed *= 0.86
		if r.wall_cd <= 0:
			r.wall_cd = 0.5
			if not r.cpu and r.speed > 15: Sfx.play("hit", 0.9)
	var adv = fposmod(r.s - prev_s + track.length / 2, track.length) - track.length / 2
	adv = clamp(adv, -abs(r.speed) * dt * 2 - 1, abs(r.speed) * dt * 2 + 1)
	r.progress += adv
	while r.finish < 0 and r.progress >= r.next_cp and prev_prog < r.next_cp:
		r.cps += 1
		r.next_cp += track.length / 8.0
		if r.cps % 8 == 0:
			if r.cps == laps * 8:
				r.finish = race_t
				finished_order.append(r)
				if first_finish < 0: first_finish = race_t
				if not r.cpu:
					Sfx.play("win")
					_flash_for(r, "FINIS! Posisi %d" % finished_order.size())
			elif r.cps == (laps - 1) * 8 and not r.cpu:
				Sfx.play("ok", 0.8)
				_flash_for(r, "PUTARAN TERAKHIR!")
			elif not r.cpu:
				Sfx.play("tick", 1.2)
	# pads, boxes, coins
	for s0 in pads:
		var ds = fposmod(r.s - s0, track.length)
		if ds < 6.0 and abs(r.lat) < 3.4: r.boost = max(r.boost, 0.9)
	# wrong way warning and a rescue when stuck (tilt steering can wedge a kart against the barrier)
	var facing = cos(r.heading - track.heading_at(r.s))
	r.wrong = r.wrong + dt if facing < -0.3 and r.speed > 3 else 0.0
	if r.finish < 0:
		r.stuck += dt
		if r.progress - r.stuck_prog > 12.0:
			r.stuck = 0.0; r.stuck_prog = r.progress
		elif r.stuck > 6.0:
			r.pos = track.at(r.s, 0.0)
			r.lat = 0.0
			r.heading = track.heading_at(r.s)
			r.speed = 8.0; r.side_v = 0.0; r.drift = 0; r.spin = 0.0
			r.stuck = 0.0; r.stuck_prog = r.progress
			if not r.cpu: _flash_for(r, "Kembali ke lintasan")
	r.last_drift = inp.drift
	r.last_item = inp.item

func _lead_human_progress() -> float:
	var best = -1e9
	for r in racers:
		if not r.cpu: best = max(best, r.progress)
	return best if best > -1e9 else racers[0].progress

func _flash_for(_r, text: String) -> void:
	flash = text; flash_t = 2.0

func _near(r, s: float, lat: float, rs: float, rl: float) -> bool:
	var ds = fposmod(r.s - s + track.length / 2, track.length) - track.length / 2
	return abs(ds) < rs and abs(r.lat - lat) < rl

func _use_item(r) -> void:
	var it = r.item
	r.item = ""
	match it:
		"pisang":
			var d = {"s": track.wrap(r.s - 3.0), "lat": r.lat, "node": _spawn(meshes.pisang)}
			d.node.translation = track.at(d.s, d.lat)
			drops.append(d)
		"bola", "rudal":
			var target = null
			if it == "rudal":
				for o in racers:
					if o.place == r.place - 1: target = o
			var tangent = track.heading_at(r.s)
			var sh = {"kind": it, "s": track.wrap(r.s + 2.5), "lat": r.lat, "vlat": sin(wrapa(r.heading - tangent)) * 30.0,
				"speed": max(r.speed, 20.0) + 28.0, "life": 6.0 if it == "rudal" else 4.5, "owner": r, "target": target, "node": _spawn(meshes[it])}
			shots.append(sh)
		"turbo":
			r.boost = max(r.boost, 1.4)
		"perisai":
			r.star = 6.0
	if not r.cpu: Sfx.play("ok", 1.4)

func _hit(r, by = null) -> void:
	if r.star > 0 or r.spin > 0: return
	r.spin = 1.1
	r.drift = 0; r.charge = 0.0
	r.coins = max(0, r.coins - 2)
	if not r.cpu:
		Sfx.play("hit", 0.7)
		_flash_for(r, "Kena %s!" % (by if by else "tabrak"))

func _items_tick(dt: float) -> void:
	for c in boxes:
		if c.wait > 0:
			c.wait -= dt
			c.node.visible = c.wait <= 0
		else: c.node.rotation = Vector3(0.4, race_t * 1.6 + c.lat, 0.3)
	for c in coins:
		if c.wait > 0:
			c.wait -= dt
			c.node.visible = c.wait <= 0
		else: c.node.rotation = Vector3(0, race_t * 3.0, 0)
	# only the boxes and coins in the racer's own 8 m stretch (and the next) can touch it
	var nb = int(track.length / 8.0) + 1
	for r in racers:
		var key = int(r.s / 8.0)
		for kk in [key, (key + 1) % nb, (key + nb - 1) % nb]:
			if not buckets.has(kk): continue
			for c in buckets[kk]:
				if c.wait > 0: continue
				if c.coin:
					if _near(r, c.s, c.lat, 1.6, 1.6):
						c.wait = 8.0; c.node.visible = false
						r.coins = min(10, r.coins + 1)
						if not r.cpu: Sfx.play("tick", 1.6)
				elif _near(r, c.s, c.lat, 2.0, 1.9):
					c.wait = 2.5; c.node.visible = false
					if r.item == "" and r.roulette <= 0: r.roulette = 1.2
	for k in range(drops.size() - 1, -1, -1):
		var d = drops[k]
		for r in racers:
			if _near(r, d.s, d.lat, 1.5, 1.3):
				_hit(r, "pisang")
				d.node.queue_free(); drops.remove(k)
				break
	for k in range(shots.size() - 1, -1, -1):
		var sh = shots[k]
		sh.life -= dt
		sh.s = track.wrap(sh.s + sh.speed * dt)
		if sh.kind == "rudal" and sh.target:
			sh.lat = lerp(sh.lat, sh.target.lat, 1.0 - exp(-3.0 * dt))
			var gap = fposmod(sh.target.s - sh.s, track.length)
			if gap > track.length / 2: sh.speed = max(sh.speed, sh.target.speed + 12.0)
		else:
			sh.lat += sh.vlat * dt
			var lim = track.WALL_HALF - 1.0
			if abs(sh.lat) > lim:
				sh.lat = sign(sh.lat) * lim; sh.vlat = -sh.vlat
		var p = track.at(sh.s, sh.lat)
		sh.node.translation = p
		sh.node.rotation = Vector3(0, -track.heading_at(sh.s), 0)
		var gone = sh.life <= 0
		for r in racers:
			if r == sh.owner and sh.life > 4.0: continue
			if _near(r, sh.s, sh.lat, 1.8, 1.6):
				_hit(r, ITEM_NAMES[sh.kind].to_lower())
				gone = true
				break
		if gone:
			sh.node.queue_free(); shots.remove(k)

func _contacts() -> void:
	for i in racers.size():
		var a = racers[i]
		for j in range(i + 1, racers.size()):
			var b = racers[j]
			var d = Vector2(b.pos.x - a.pos.x, b.pos.z - a.pos.z)
			var l = d.length()
			if l > 2.1 or l < 0.001: continue
			if a.star > 0 and b.star <= 0: _hit(b, "perisai")
			elif b.star > 0 and a.star <= 0: _hit(a, "perisai")
			var push = d / l * (2.1 - l) * 0.5
			a.pos.x -= push.x; a.pos.z -= push.y
			b.pos.x += push.x; b.pos.z += push.y
			var rel = d / l
			var side_a = Vector2(cos(a.heading), sin(a.heading))
			var side_b = Vector2(cos(b.heading), sin(b.heading))
			a.side_v -= rel.dot(side_a) * 4.0
			b.side_v += rel.dot(side_b) * 4.0

func _places() -> void:
	var order = racers.duplicate()
	order.sort_custom(self, "_cmp")
	for i in order.size(): order[i].place = i + 1

func _cmp(a, b) -> bool:
	if a.finish >= 0 and b.finish >= 0: return a.finish < b.finish
	if a.finish >= 0: return true
	if b.finish >= 0: return false
	return a.progress > b.progress

func play_tick(dt: float) -> void:
	race_t += dt
	var h = dt / 2.0
	lead_prog = _lead_human_progress()
	var inputs = []
	for r in racers: inputs.append(_cpu_input(r) if r.cpu else _human_input(r))
	for _k in 2:
		for i in racers.size(): _move(racers[i], inputs[i], h)
		_contacts()
	_items_tick(dt)
	_places()
	flash_t = max(0.0, flash_t - dt)
	# the race ends when every human is home, or 15 s after the winner
	var humans_done = true
	for r in racers:
		if not r.cpu and r.finish < 0: humans_done = false
	if humans_done or (first_finish >= 0 and race_t - first_finish > 15.0):
		set_state(S.REVEAL)
	_sync(dt)

var _intro_sent = false
func tick(dt: float) -> void:
	if state == S.INTRO and not _intro_sent and state_t > 0.2:
		_intro_sent = true   # the controller during the countdown, so GAS can be timed
		for r in racers:
			if r.p and not r.cpu: _layout(r)
	.tick(dt)
	if state != S.PLAY: _sync(dt)
	update()

# ------------------------------------------------------------------ 3D sync and cameras
func _sync(dt: float) -> void:
	for r in racers:
		var y = r.y + (sin(r.hop / 0.36 * PI) * 0.5 if r.hop > 0 else 0.0)
		r.lean = lerp(r.lean, -r.steer * 0.12 - r.drift * 0.1, 0.2)
		var spin = race_t * 14.0 if r.spin > 0 else 0.0
		var yaw = -r.heading + spin + r.drift * 0.35
		r.node.transform = Transform(Basis(Vector3.UP, yaw) * Basis(Vector3.FORWARD, r.lean), Vector3(r.pos.x, y + 0.08, r.pos.z))
		r.node.visible = not (r.star > 0 and fmod(race_t * 10, 1.0) < 0.3)
		r.shadow.translation = Vector3(r.pos.x, r.y + 0.09, r.pos.z)
		r.shadow.rotation = Vector3(0, yaw, 0)
		var seen = r.cpu == false or r.place <= 3
		if seen and r.drift != 0 and r.tier > 0 and dt > 0:
			var col = [Color.white, Color("38bdf8"), Color("fb923c"), Color("e879f9")][r.tier]
			var back = Vector3(-sin(r.heading), 0, cos(r.heading)) * 1.2
			var side = Vector3(cos(r.heading), 0, sin(r.heading)) * 0.95
			for sd in [-1, 1]: sparks.append({"pos": r.pos + back + side * sd + Vector3(0, 0.3, 0), "col": col, "t": 0.0, "life": 0.25})
		if seen and r.boost > 0 and dt > 0:
			sparks.append({"pos": r.pos + Vector3(-sin(r.heading), 0, cos(r.heading)) * 1.6 + Vector3(0, 0.75, 0), "col": Color("fde047"), "t": 0.0, "life": 0.2})
	for k in range(sparks.size() - 1, -1, -1):
		sparks[k].t += dt
		if sparks[k].t >= sparks[k].life: sparks.remove(k)
	if sparks.size() > 40: sparks = sparks.slice(sparks.size() - 40, sparks.size() - 1)
	for v in views:
		var r = v.racer
		var f = Vector3(sin(r.heading), 0, -cos(r.heading))
		var back = 6.4 + min(r.speed, 55.0) * 0.03
		var want_pos = Vector3(r.pos.x, r.y, r.pos.z) - f * back + Vector3(0, 2.7, 0)
		var want_look = Vector3(r.pos.x, r.y, r.pos.z) + f * 5.0 + Vector3(0, 1.1, 0)
		if not v.init or dt <= 0:
			v.cpos = want_pos; v.clook = want_look; v.init = true
		else:
			v.cpos = v.cpos.linear_interpolate(want_pos, 1.0 - exp(-7.0 * dt))
			v.clook = v.clook.linear_interpolate(want_look, 1.0 - exp(-10.0 * dt))
		v.cam.look_at_from_position(v.cpos, v.clook, Vector3.UP)
		var base = 70.0 if views.size() == 1 else (52.0 if views.size() == 2 else 66.0)
		v.cam.fov = lerp(v.cam.fov, base + (8.0 if r.boost > 0 else 0.0), 0.1)

func _to_screen(v, p: Vector3):
	if v.cam.is_position_behind(p): return null
	var q = v.cam.unproject_position(p) * 1.5 + v.rect.position
	if not v.rect.grow(40).has_point(q): return null
	return q

# ------------------------------------------------------------------ results
func reveal_start() -> void:
	_places()
	var order = racers.duplicate()
	order.sort_custom(self, "_cmp")
	for i in order.size():
		var r = order[i]
		if r.p:
			r.p.score += POINTS[i]
			if not r.cpu:
				Party.send(r.p, Party.result(i + 1, "Juara balap!" if i == 0 else "Posisi %d dari %d" % [i + 1, order.size()], "+%d poin" % POINTS[i], 300 if i == 0 else 0))
	if order[0].p:
		order[0].p.emote = "dance"; order[0].p.emote_until = OS.get_ticks_msec() + 3000
	Sfx.play("win")
func reveal_seconds() -> float: return 6.0
func shown_score(p) -> int: return p.score

## Plays a human seat with the CPU driver (used by the recorder; party bots are CPU racers already).
func bot_think(p) -> Array:
	var r = _racer_of(p)
	if r == null or r.cpu: return []
	var inp = _cpu_input(r)
	return [{"t": "btn", "id": "gas", "down": true}, {"t": "stick", "x": inp.steer},
		{"t": "btn", "id": "a", "down": inp.drift}, {"t": "btn", "id": "b", "down": r.item != "" and randf() < 0.1}]

# ------------------------------------------------------------------ HUD (drawn over the 3D views)
func draw_stage() -> void:
	if views.empty(): return
	var small = views.size() > 1
	for v in views:
		var r = v.racer
		var R: Rect2 = v.rect
		var k = 0.62 if views.size() > 2 else (0.75 if views.size() == 2 else 1.0)
		# sparks and name tags projected from 3D
		for sp in sparks:
			var q = _to_screen(v, sp.pos)
			if q != null: draw_circle(q, (9.0 - sp.t * 20.0) * k, sp.col)
		# name tags: the three nearest cars ahead of the camera, so far-away tags do not pile up
		var near = []
		for o in racers:
			if o == r: continue
			var dd = v.cpos.distance_to(o.pos)
			if dd > 9 and dd < 45: near.append([dd, o])
		near.sort_custom(self, "_by_first")
		var drawn = []
		for ni in min(3, near.size()):
			var o = near[ni][1]
			var q = _to_screen(v, o.pos + Vector3(0, 2.6, 0))
			if q == null: continue
			var clash = false
			for dq in drawn:
				if abs(dq.x - q.x) < 130 * k and abs(dq.y - q.y) < 30 * k: clash = true
			if clash: continue
			drawn.append(q)
			Toon.text(self, o.name.left(8), q, int(24 * k), o.color.lightened(0.4), 0, 3)
		# item slot, top left (the kart HUD layout of OpenWii, drawn in Tahoe style)
		if use_items: _item_hud(r, R, k)
		# lap, bottom left
		var lap = clamp(r.cps / 8 + 1, 1, laps)
		Toon.text(self, "PUTARAN", R.position + Vector2(36, R.size.y / k - 96) * k, int(28 * k), Color.white, -1, 7)
		Toon.text(self, "%d/%d" % [lap, laps], R.position + Vector2(36, R.size.y / k - 30) * k, int(66 * k), Color("fde047"), -1, 10)
		# position, bottom right
		var pc = [Color("facc15"), Color("e2e8f0"), Color("fb923c")]
		var col = pc[r.place - 1] if r.place <= 3 else Color("7dd3fc")
		var big = R.position + Vector2(R.size.x / k - 120, R.size.y / k - 70) * k
		Toon.text(self, str(r.place), big, int(150 * k), col, 0, 14)
		Toon.text(self, "dari %d" % racers.size(), big + Vector2(0, 42) * k, int(28 * k), Color.white, 0, 6)
		# drift charge bar
		if r.drift != 0:
			var w = 220 * k
			var bar = Rect2(R.position + Vector2(R.size.x / 2 - w / 2, R.size.y - 70 * k), Vector2(w, 18 * k))
			draw_rect(bar.grow(4 * k), Toon.INK)
			draw_rect(Rect2(bar.position, Vector2(w * clamp(r.charge / 3.4, 0, 1), bar.size.y)), [Color.white, Color("38bdf8"), Color("fb923c"), Color("e879f9")][r.tier])
		if r.wrong > 1.0 and fmod(race_t, 0.6) < 0.4:
			Toon.panel(self, Rect2(R.position + R.size / 2 + Vector2(-230, -170) * k, Vector2(460, 100) * k), Color("ef4444"), 30 * k, 6 * k, 0)
			Toon.text(self, "ARAH SALAH!", R.position + R.size / 2 + Vector2(0, -100) * k, int(58 * k), Color.white, 0, 0)
		if r.finish >= 0:
			Toon.text(self, "FINIS!", R.position + R.size / 2 + Vector2(0, -60 * k), int(110 * k), Color("fde047"), 0, 14)
		if small: Toon.text(self, r.name.left(10), R.position + Vector2(R.size.x / 2, 44 * k), int(30 * k), r.color.lightened(0.3), 0, 7)
	if views.size() > 1:
		draw_rect(Rect2(0, 538, 1920, 4), Toon.INK)
		if views.size() > 2: draw_rect(Rect2(958, 0, 4, 1080), Toon.INK)
	# race board and minimap (single view: right side; split: centre)
	var mp = Vector2(1580, 120) if not small else Vector2(810, 390)
	var ms = 300.0 / max(mini_rect.size.x, mini_rect.size.y)
	var mscale = 1.0 if not small else 0.85
	draw_set_transform(mp, 0, Vector2(mscale, mscale))
	draw_polyline(mini, Toon.INK, 16, true)
	draw_polyline(mini, Color("f1f5f9"), 9, true)
	for r in racers:
		var q = (Vector2(r.pos.x, r.pos.z) - mini_rect.position) * ms
		draw_circle(q, 11, Toon.INK)
		draw_circle(q, 8, r.color)
	draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)
	if not small:
		var order = racers.duplicate()
		order.sort_custom(self, "_cmp")
		for i in order.size():
			var o = order[i]
			var y = 470 + i * 44
			var bg = Color(0.04, 0.07, 0.13, 0.75) if o.cpu else Color(o.color.r, o.color.g, o.color.b, 0.85)
			Toon.panel(self, Rect2(1640, y, 240, 38), bg, 19, 3, 0)
			Toon.text(self, str(i + 1), Vector2(1664, y + 30), 26, Color.white, 0, 0)
			draw_circle(Vector2(1700, y + 19), 12, o.color)
			Toon.text(self, o.name.left(9), Vector2(1722, y + 30), 24, Color.white, -1, 0)
	if flash_t > 0:
		var a = min(1.0, flash_t * 2.0)
		Toon.text(self, flash, Vector2(960, 300 if not small else 560), 72, Color(1, 0.9, 0.3, a), 0, 12)

func _by_first(a, b) -> bool: return a[0] < b[0]

func _item_hud(r, R: Rect2, k: float) -> void:
	var slot = Rect2(R.position + Vector2(28, 24) * k, Vector2(132, 132) * k)
	Toon.panel(self, slot, Color(1, 1, 1, 0.92), 30 * k, 6 * k, 6 * k)
	var show = r.item
	if r.roulette > 0: show = ITEMS[int(r.roulette * 14) % ITEMS.size()]
	if show != "": _item_icon(show, slot.position + slot.size / 2, 46 * k)
	var cp = R.position + Vector2(40, 200) * k
	draw_circle(cp, 22 * k, Toon.INK)
	draw_circle(cp, 17 * k, Color("facc15"))
	Toon.text(self, "x %d" % r.coins, cp + Vector2(34, 13) * k, int(38 * k), Color.white, -1, 8)

func _item_icon(it: String, c: Vector2, s: float) -> void:
	match it:
		"pisang":
			draw_arc(c + Vector2(-s * 0.3, -s * 0.3), s * 0.75, 0.2, 1.8, 12, Toon.INK, s * 0.42)
			draw_arc(c + Vector2(-s * 0.3, -s * 0.3), s * 0.75, 0.25, 1.75, 12, Color("fde047"), s * 0.3)
		"bola":
			draw_circle(c, s * 0.7, Toon.INK)
			draw_circle(c, s * 0.6, Color("22c55e"))
			draw_rect(Rect2(c - Vector2(s * 0.6, s * 0.08), Vector2(s * 1.2, s * 0.16)), Color.white)
		"rudal":
			var pts = PoolVector2Array([c + Vector2(s * 0.8, 0), c + Vector2(-s * 0.4, -s * 0.35), c + Vector2(-s * 0.7, -s * 0.6), c + Vector2(-s * 0.55, 0), c + Vector2(-s * 0.7, s * 0.6), c + Vector2(-s * 0.4, s * 0.35)])
			draw_colored_polygon(pts, Color("ef4444"))
			draw_polyline(Toon.closed(pts), Toon.INK, 5, true)
		"turbo":
			var pts = PoolVector2Array([c + Vector2(-s * 0.15, -s * 0.8), c + Vector2(s * 0.45, -s * 0.8), c + Vector2(s * 0.05, -s * 0.1), c + Vector2(s * 0.5, -s * 0.1), c + Vector2(-s * 0.3, s * 0.85), c + Vector2(-s * 0.05, s * 0.1), c + Vector2(-s * 0.5, s * 0.1)])
			draw_colored_polygon(pts, Color("f97316"))
			draw_polyline(Toon.closed(pts), Toon.INK, 5, true)
		"perisai":
			Toon.star(self, c, s * 0.8, Color("facc15"), 5)
