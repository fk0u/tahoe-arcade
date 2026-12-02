extends SceneTree
## Plays a game with simple bots and saves a contact sheet (every 6th frame) plus one full frame:
## godot -s rec2.gd --game=football [--n=4]
var main
var f = 0
var shots = []
var game = "football"
var n = 4
var started = false
var bots = 0
var force_map = -1
const PIDS = ["aaaa1111", "bbbb2222", "cccc3333", "dddd4444"]
const NAMES = ["Andi", "Rina", "Bayu", "Sari"]
func _init():
	for a in OS.get_cmdline_args():
		if a.begins_with("--game="): game = a.substr(7)
		if a.begins_with("--n="): n = int(a.substr(4))
		if a.begins_with("--bots="): bots = int(a.substr(7))
		if a.begins_with("--map="): force_map = int(a.substr(6))
	main = load("res://main.tscn").instance()
	root.add_child(main)
func _idle(_d):
	f += 1
	if f > 5000:
		print("TIMEOUT")
		quit()
		return false
	var party = root.get_node("Party")
	if f == 5:
		for i in n: party._on_join(PIDS[i], NAMES[i])
		main._on_message(PIDS[0], {"t": "profile", "hat": 2, "eyes": 3})
		if n > 1: main._on_message(PIDS[1], {"t": "profile", "hat": 6, "eyes": 2})
		for _i in bots: party.add_bot()
	if f == 20:
		main._swap(game, {})
		var sc = main.screen
		if force_map >= 0 and "MAPS" in sc:
			sc.map = sc.MAPS[force_map]
			if "island" in sc and sc.map.has("r"): sc.island = sc.map.r
			if sc.has_method("round_start") and game in ["tank", "shooter"]:
				sc.crates = sc.map.layout.duplicate() if game == "tank" else sc.crates
			sc.static_dirty = true
		sc.set_state(sc.S.PLAY)
		sc.state_t = 1.0
		started = true
	if not started or not is_instance_valid(main.screen): return false
	var sc = main.screen
	for i in n: _bot(sc, i)
	if f % (30 if game in ["cards", "chess", "tycoon", "kitchen"] else 6) == 0 and shots.size() < 48:
		var img = root.get_texture().get_data()
		img.flip_y()
		if shots.size() == 24: img.save_png("res://../build/rec/full-%s%s.png" % [game, ("-m%d" % force_map) if force_map >= 0 else ""])
		img.resize(480, 270)
		shots.append(img)
	if shots.size() >= 48:
		var out = Image.new()
		out.create(480 * 6, 270 * 8, false, Image.FORMAT_RGB8)
		for i in shots.size():
			shots[i].convert(Image.FORMAT_RGB8)
			out.blit_rect(shots[i], Rect2(0, 0, 480, 270), Vector2((i % 6) * 480, (i / 6) * 270))
		out.save_png("res://../build/rec/%s%s.png" % [game, "-bots" if bots > 0 else ""])
		print("saved ", game)
		quit()
	return false
func _send(i, d): main._on_message(PIDS[i], d)
func _bot(sc, i):
	if game in ["cards", "chess", "tycoon", "quiz", "reflex", "race", "arcade", "shooter", "bounce", "paint", "kitchen", "city", "kart", "rally"]:
		if i == 0 and sc.has_method("bot_think") and f % 6 == 0 and sc.state == sc.S.PLAY:
			var p = root.get_node("Party").players[PIDS[0]]
			for d in sc.bot_think(p): sc.msg(p, d)   # the game's own AI plays the human seat, as if from the phone
		return
	var pid = PIDS[i]
	var me
	var target = Vector2.ZERO
	if game == "rally":
		me = sc.cars.get(pid)
		if me == null: return
		var k = (me.seg + 4) % sc.path.size()
		target = sc.path[k] + Vector2(sin(f * 0.01 + i) * 30, 0)
	else:
		me = sc.bodies.get(pid)
		if me == null or not me.alive: return
		if game == "football":
			var tm = sc.team.get(pid, 0)
			var goal = Vector2(sc.field.end.x + 40, 570) if tm == 0 else Vector2(sc.field.position.x - 40, 570)
			target = sc.ball.pos - (goal - sc.ball.pos).normalized() * 40   # get behind the ball
		else:
			var best = 1e9
			for o in sc.bodies.values():
				if o != me and o.alive and o.pos.distance_to(me.pos) < best:
					best = o.pos.distance_to(me.pos); target = o.pos
	var d: Vector2 = (target - me.pos)
	var v = d.normalized() * min(1.0, d.length() / 120.0 + 0.4)
	if game == "tank" and d.length() < 360: v = d.normalized() * 0.25
	_send(i, {"t": "stick", "x": v.x, "y": v.y})
	if (f + i * 7) % 24 == 0:
		_send(i, {"t": "btn", "id": "a", "down": true})
	if (f + i * 50) % 300 == 0:
		_send(i, {"t": "emote", "e": ["wave", "laugh", "angry", "gg"][i % 4]})
