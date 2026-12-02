extends "res://scripts/games/arena.gd"
## Cat Wilayah: everywhere you walk turns your colour. Paint buckets splash a big circle; SEMPROT sprays a cone in
## front of you (short cooldown). 60 seconds; whoever covers the most floor wins (+5, +3, +1).
## The floor is one small image (one pixel per tile) drawn scaled up without filtering: a single draw call.

const COLS = 40
const ROWS = 20
var tiles = PoolIntArray()   # tile -> seat index + 1 (0 = unpainted)
var counts = []
var seats = []
var img: Image
var tex: ImageTexture
var dirty = false
var buckets = []             # positions
var bucket_t = 0.0

func get_id() -> String: return "paint"

func setup() -> void:
	title = "Cat Wilayah"; accent = Color("ec4899"); rounds = 1
	how_to = "Jalan untuk mengecat lantai. SEMPROT untuk cat lebih luas. Ambil ember cat!"
	field = Rect2(110, 150, 1500, 750)

func round_start() -> void:
	spawn_ring(300)
	seats = Party.online()
	tiles = PoolIntArray()
	tiles.resize(COLS * ROWS)
	for i in tiles.size(): tiles[i] = 0
	counts = []
	for _i in seats.size(): counts.append(0)
	img = Image.new()
	img.create(COLS, ROWS, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	tex = ImageTexture.new()
	tex.create_from_image(img, 0)
	buckets.clear(); bucket_t = 4.0
	map_name = ""

func play_start() -> void:
	Party.send_all({"v": "pad", "buttons": [{"id": "a", "label": "SEMPROT"}]})

func _tile_at(p: Vector2) -> int:
	var c = int((p.x - field.position.x) / field.size.x * COLS)
	var r = int((p.y - field.position.y) / field.size.y * ROWS)
	if c < 0 or c >= COLS or r < 0 or r >= ROWS: return -1
	return r * COLS + c

func _tile_center(i: int) -> Vector2:
	return field.position + Vector2((i % COLS + 0.5) * field.size.x / COLS, (i / COLS + 0.5) * field.size.y / ROWS)

func _paint(p: Vector2, radius: float, seat: int) -> void:
	var cw = field.size.x / COLS
	var rr = int(ceil(radius / cw))
	var c0 = _tile_at(p)
	if c0 < 0: return
	var cc = c0 % COLS; var cr = c0 / COLS
	for r in range(max(0, cr - rr), min(ROWS, cr + rr + 1)):
		for c in range(max(0, cc - rr), min(COLS, cc + rr + 1)):
			var i = r * COLS + c
			if _tile_center(i).distance_to(p) > radius: continue
			var old = tiles[i]
			if old == seat + 1: continue
			if old > 0: counts[old - 1] -= 1
			tiles[i] = seat + 1
			counts[seat] += 1
			dirty = true

func action(b, id: String) -> void:
	if id != "a" or b.cd > 0: return
	b.cd = 1.2; b.act = 0.25
	var seat = seats.find(b.p)
	for k in 5:
		_paint(b.pos + b.face * (60 + k * 45), 40 + k * 6, seat)
	main.fx.burst(b.pos + b.face * 120, b.p.color, 14, 380, 10)
	Sfx.play("whoosh", 1.2)

func play_tick(dt: float) -> void:
	step_bodies(dt)
	for b in alive_bodies():
		var seat = seats.find(b.p)
		if seat >= 0: _paint(b.pos + Vector2(0, BR * 0.6), 34, seat)
		for k in range(buckets.size() - 1, -1, -1):
			if buckets[k].distance_to(b.pos) < BR + 30:
				_paint(buckets[k], 170, seat)
				main.feedback(main.Tier.MEDIUM, buckets[k], b.p.color)
				Sfx.play("boom", 1.5)
				buckets.remove(k)
	bucket_t -= dt
	if bucket_t <= 0 and buckets.size() < 2:
		bucket_t = 6.0
		buckets.append(Vector2(rand_range(field.position.x + 80, field.end.x - 80), rand_range(field.position.y + 80, field.end.y - 80)))
	if state_t > 60: set_state(S.REVEAL)

func _upload() -> void:
	# upload the floor at most once per frame, only when something changed
	if dirty and img:
		dirty = false
		img.lock()
		for i in tiles.size():
			var s = tiles[i]
			img.set_pixel(i % COLS, i / COLS, Color(0, 0, 0, 0) if s == 0 else Toon.alpha(seats[s - 1].color, 0.85))
		img.unlock()
		tex.set_data(img)

func reveal_start() -> void:
	var order = []
	for i in seats.size(): order.append(i)
	order.sort_custom(self, "_by_count")
	var gain = [5, 3, 1]
	for k in order.size():
		var p = seats[order[k]]
		var g = gain[k] if k < 3 else 0
		p.score += g
		var pct = int(100.0 * counts[order[k]] / tiles.size())
		Party.send(p, Party.result(k + 1, "Wilayah %d%%" % pct, "+%d poin" % g, 300 if k == 0 else 0))
	if order.size() > 0:
		seats[order[0]].emote = "dance"; seats[order[0]].emote_until = OS.get_ticks_msec() + 3000
	Sfx.play("win")

func _by_count(a, b): return counts[a] > counts[b]

# AI: head for the nearest bucket, else for unpainted (or rival) floor; spray now and then
func bot_think(p) -> Array:
	var b = bodies.get(p.pid)
	if b == null: return []
	var seat = seats.find(p)
	var tgt = null
	for k in buckets:
		if tgt == null or k.distance_to(b.pos) < tgt.distance_to(b.pos): tgt = k
	if tgt == null or tgt.distance_to(b.pos) > 500:
		var best = 1e9
		for _k in 12:
			var i = randi() % tiles.size()
			if tiles[i] != seat + 1:
				var d = _tile_center(i).distance_to(b.pos)
				if d < best:
					best = d
					tgt = _tile_center(i)
	if tgt == null: tgt = Toon.center(field)
	if not b.has("goal") or b.goal.distance_to(b.pos) < 60 or randf() < 0.05: b["goal"] = tgt
	var v = (b.goal - b.pos).normalized()
	var out = [{"t": "stick", "x": v.x, "y": v.y}]
	if b.cd <= 0 and randf() < 0.1: out.append({"t": "btn", "id": "a", "down": true})
	return out

func draw_stage() -> void:
	_upload()
	draw_rect(Rect2(0, 0, 1920, 1080), Color("1e1b4b"))
	draw_rect(field, Color("e2e8f0"))
	for c in range(0, COLS + 1, 4): draw_line(Vector2(field.position.x + c * field.size.x / COLS, field.position.y), Vector2(field.position.x + c * field.size.x / COLS, field.end.y), Color(0, 0, 0, 0.05), 2)
	if tex: draw_texture_rect(tex, field, false)
	draw_rect(field, Toon.INK, false, 10)
	for k in buckets:
		var bob = sin(t * 4 + k.x) * 6
		Toon.oval(self, k + Vector2(0, 30), 30, 10, Color(0, 0, 0, 0.3))
		draw_texture_rect(art("res://art/props/ember.svg"), Rect2(k + Vector2(-34, -40 + bob), Vector2(68, 68)), false)
	for b in draw_order(): draw_body(b, b.face * BR * 1.3 if b.act > 0 else Vector2.ZERO)
	# coverage bars
	var y = 190.0
	for i in seats.size():
		var pct = 100.0 * counts[i] / max(1, tiles.size()) if counts.size() > i else 0.0
		Toon.panel(self, Rect2(1650, y - 30, 220, 42), Color("0b1220"), 21, 4, 0)
		draw_rect(Rect2(1660, y - 22, 200 * pct / 100.0, 26), seats[i].color)
		Toon.text(self, "%s %d%%" % [seats[i].name.left(6), int(pct)], Vector2(1666, y), 22, Color.white, -1, 4)
		y += 48
	if state == S.PLAY: Toon.text(self, "%d" % max(0, 60 - int(state_t)), Vector2(860, 130), 40, Color.white, 0, 8)
