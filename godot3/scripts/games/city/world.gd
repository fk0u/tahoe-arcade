extends Reference
## Kota Tahoe's city: a grid of blocks between two-lane roads. Traffic keeps LEFT, as in Indonesia.
## Holds the layout (blocks, buildings, lamps, drop-off points), draws it in static chunks, answers collision
## queries (circles against building footprints) and gives road-grid routes to the AI.

const BLOCK = 560.0
const ROAD = 220.0
const WALK = 34.0              # sidewalk band inside each block edge
const COLS = 5
const ROWS = 4
const LANE = 52.0              # lane centre from the road's centre line
const INK = Color("0b1220")

var W = COLS * BLOCK + (COLS + 1) * ROAD
var H = ROWS * BLOCK + (ROWS + 1) * ROAD
var blocks = []        # {rect, kind, name, col, row}
var solids = []        # Rect2 footprints cars and people cannot enter
var buildings = []     # {rect, roof, h, sign}
var lamps = []         # Vector2
var trees = []         # [Vector2, radius]
var drops = []         # {pos, name}
var station = Vector2.ZERO
var fountain = Vector2.ZERO
var rng = RandomNumberGenerator.new()

const NAMES = ["Toko Kelontong", "Pasar Baru", "Bank Tahoe", "Hotel Senja", "Stasiun Kota", "Kafe Kopi", "Apotek", "Bengkel", "Sekolah", "Bioskop"]
const ROOFS = [Color("b45309"), Color("0f766e"), Color("ca8a04"), Color("9a3412"), Color("64748b"), Color("15803d"), Color("7c3aed"), Color("be123c"), Color("78716c"), Color("0369a1")]

func _init(seed_ := 7) -> void:
	rng.seed = seed_
	var plaza = Vector2(2, 1)
	var park = Vector2(4, 2)
	var police = Vector2(0, 3)
	for r in ROWS:
		for c in COLS:
			var rect = block_rect(c, r)
			var kind = "city"
			if Vector2(c, r) == plaza: kind = "plaza"
			elif Vector2(c, r) == park: kind = "park"
			elif Vector2(c, r) == police: kind = "police"
			blocks.append({"rect": rect, "kind": kind, "col": c, "row": r})
			var lot = rect.grow(-WALK)
			match kind:
				"plaza":
					fountain = Toon.center(rect)
					solids.append(Rect2(fountain - Vector2(70, 70), Vector2(140, 140)))
				"park":
					for k in 14:
						var p = Vector2(rng.randf_range(lot.position.x + 40, lot.end.x - 40), rng.randf_range(lot.position.y + 40, lot.end.y - 40))
						trees.append([p, rng.randf_range(34, 52)])
				"police":
					var b = Rect2(lot.position + Vector2(40, 40), lot.size - Vector2(80, 200))
					buildings.append({"rect": b, "roof": Color("1d4ed8"), "sign": "POLISI"})
					solids.append(b)
					station = Vector2(Toon.center(rect).x, lot.end.y - 70)
				_:
					_fill_lot(lot)
	# drop-off points on the sidewalk in front of named buildings, spread over the city
	var names = NAMES.duplicate()
	for k in 8:
		var bl = blocks[(k * 7 + 3) % blocks.size()]
		if bl.kind != "city": bl = blocks[(k * 7 + 4) % blocks.size()]
		var rect: Rect2 = bl.rect
		var side = k % 4
		var p = Toon.center(rect)
		match side:
			0: p.y = rect.position.y + WALK * 0.5
			1: p.x = rect.end.x - WALK * 0.5
			2: p.y = rect.end.y - WALK * 0.5
			3: p.x = rect.position.x + WALK * 0.5
		drops.append({"pos": p, "name": names[k % names.size()]})
	# street lamps along every road, on the sidewalks
	for r in ROWS:
		for c in COLS:
			var rect = block_rect(c, r)
			for t in [0.25, 0.75]:
				lamps.append(Vector2(rect.position.x + rect.size.x * t, rect.position.y + 10))
				lamps.append(Vector2(rect.position.x + rect.size.x * t, rect.end.y - 10))

func _fill_lot(lot: Rect2) -> void:
	# split a lot into one, two or four buildings with alleys between them
	var parts = [lot]
	var n = rng.randi() % 3
	if n >= 1:
		var cut = lot.size.x * rng.randf_range(0.4, 0.6)
		parts = [Rect2(lot.position, Vector2(cut - 14, lot.size.y)), Rect2(lot.position + Vector2(cut + 14, 0), Vector2(lot.size.x - cut - 14, lot.size.y))]
	if n == 2:
		var more = []
		for p in parts:
			var cy = p.size.y * rng.randf_range(0.4, 0.6)
			more.append(Rect2(p.position, Vector2(p.size.x, cy - 14)))
			more.append(Rect2(p.position + Vector2(0, cy + 14), Vector2(p.size.x, p.size.y - cy - 14)))
		parts = more
	for p in parts:
		var b = {"rect": p, "roof": ROOFS[rng.randi() % ROOFS.size()], "sign": "", "ac": rng.randi() % 4, "tank": rng.randf() < 0.35}
		buildings.append(b)
		solids.append(p)

func block_rect(c: int, r: int) -> Rect2:
	return Rect2(ROAD + c * (BLOCK + ROAD), ROAD + r * (BLOCK + ROAD), BLOCK, BLOCK)

## Road centre lines: x of vertical road i, y of horizontal road j.
func road_x(i: int) -> float: return i * (BLOCK + ROAD) + ROAD / 2.0
func road_y(j: int) -> float: return j * (BLOCK + ROAD) + ROAD / 2.0
func node(i: int, j: int) -> Vector2: return Vector2(road_x(i), road_y(j))

func nearest_node(p: Vector2) -> Vector2:
	var i = int(clamp(round((p.x - ROAD / 2.0) / (BLOCK + ROAD)), 0, COLS))
	var j = int(clamp(round((p.y - ROAD / 2.0) / (BLOCK + ROAD)), 0, ROWS))
	return Vector2(i, j)

## The next road crossing on the way from p to goal (grid indices), going along roads only.
func next_node_toward(p: Vector2, goal: Vector2) -> Vector2:
	var a = nearest_node(p)
	var b = nearest_node(goal)
	if a == b: return a
	var d = b - a
	if abs(d.x) >= abs(d.y): return a + Vector2(sign(d.x), 0)
	return a + Vector2(0, sign(d.y))

func on_road(p: Vector2) -> bool:
	for bl in blocks:
		if bl.rect.has_point(p): return false
	return Rect2(0, 0, W, H).has_point(p)

func random_road_point() -> Vector2:
	if rng.randf() < 0.5:
		return Vector2(road_x(rng.randi() % (COLS + 1)), rng.randf_range(ROAD, H - ROAD))
	return Vector2(rng.randf_range(ROAD, W - ROAD), road_y(rng.randi() % (ROWS + 1)))

## Pushes a circle out of building footprints and the city edge. Returns [new_pos, normal or ZERO].
# solids bucketed on a coarse grid so a lookup checks the few rects nearby, not all of them (the TV CPU is slow)
const CELL = 200.0
const REACH = 110.0   # largest radius resolve() is called with
var _grid = {}

func _near(p: Vector2) -> Array:
	if _grid.empty():
		for s in solids:
			var g = s.grow(REACH)
			for cx in range(int(g.position.x / CELL), int(g.end.x / CELL) + 1):
				for cy in range(int(g.position.y / CELL), int(g.end.y / CELL) + 1):
					var key = cx * 1000 + cy
					if not _grid.has(key): _grid[key] = []
					_grid[key].append(s)
	return _grid.get(int(p.x / CELL) * 1000 + int(p.y / CELL), [])

func resolve(p: Vector2, r: float) -> Array:
	var n = Vector2.ZERO
	for s in _near(p):
		if not s.grow(r).has_point(p): continue
		var q = Vector2(clamp(p.x, s.position.x, s.end.x), clamp(p.y, s.position.y, s.end.y))
		var d = p - q
		if d.length() > 0.01:
			if d.length() < r:
				var nn = d.normalized()
				p = q + nn * r
				n = nn
		else:   # centre inside the rect: out through the nearest side
			var left = p.x - s.position.x; var right = s.end.x - p.x
			var top = p.y - s.position.y; var bottom = s.end.y - p.y
			var m = min(min(left, right), min(top, bottom))
			if m == left:
				p.x = s.position.x - r
				n = Vector2.LEFT
			elif m == right:
				p.x = s.end.x + r
				n = Vector2.RIGHT
			elif m == top:
				p.y = s.position.y - r
				n = Vector2.UP
			else:
				p.y = s.end.y + r
				n = Vector2.DOWN
	if p.x < r:
		p.x = r
		n = Vector2.RIGHT
	if p.y < r:
		p.y = r
		n = Vector2.DOWN
	if p.x > W - r:
		p.x = W - r
		n = Vector2.LEFT
	if p.y > H - r:
		p.y = H - r
		n = Vector2.UP
	return [p, n]

## Is the straight line a-b clear of buildings? (sampled; enough for "can the police see you")
func clear_line(a: Vector2, b: Vector2) -> bool:
	var steps = int(a.distance_to(b) / 60.0) + 1
	for k in range(1, steps):
		var p = a.linear_interpolate(b, k / float(steps))
		for s in _near(p):
			if s.has_point(p): return false
	return true

# ------------------------------------------------------------------ drawing (static, once per chunk)
const CHUNK = 780.0

func chunk_rects() -> Array:
	var out = []
	var x = 0.0
	while x < W:
		var y = 0.0
		while y < H:
			out.append(Rect2(x, y, min(CHUNK, W - x), min(CHUNK, H - y)))
			y += CHUNK
		x += CHUNK
	return out

## Draws everything that never moves and overlaps the chunk rect.
func draw_chunk(ci: CanvasItem, area: Rect2) -> void:
	ci.draw_rect(area, Color("3f4655"))   # asphalt
	for bl in blocks:
		var rect: Rect2 = bl.rect
		if not rect.grow(60).intersects(area): continue
		ci.draw_rect(rect.grow(6), Color("8f8a80"))                       # kerb
		ci.draw_rect(rect, Color("cbc6bb") if bl.kind != "park" else Color("b8b29f"))   # sidewalk
		for k in range(0, int(rect.size.x), 40):                         # paving joints
			ci.draw_line(Vector2(rect.position.x + k, rect.position.y), Vector2(rect.position.x + k, rect.position.y + WALK), Color(0, 0, 0, 0.08), 2)
			ci.draw_line(Vector2(rect.position.x + k, rect.end.y - WALK), Vector2(rect.position.x + k, rect.end.y), Color(0, 0, 0, 0.08), 2)
		var lot = rect.grow(-WALK)
		match bl.kind:
			"plaza":
				ci.draw_rect(lot, Color("e7e0d0"))
				for i in 8:
					for j in 8:
						if (i + j) % 2 == 0: ci.draw_rect(Rect2(lot.position + Vector2(i, j) * lot.size / 8.0, lot.size / 8.0), Color("d8cfb9"))
				Toon.oval(ci, fountain, 104, 104, INK)
				Toon.oval(ci, fountain, 96, 96, Color("94a3b8"))
				Toon.oval(ci, fountain, 80, 80, Color("38bdf8"))
				Toon.oval(ci, fountain + Vector2(-18, -18), 24, 14, Color(1, 1, 1, 0.5))
				for k in 4:   # benches
					var a = k * PI / 2 + PI / 4
					var bp = fountain + Vector2(cos(a), sin(a)) * 170
					ci.draw_rect(Rect2(bp - Vector2(34, 12), Vector2(68, 24)), Color("92400e"))
			"park":
				ci.draw_rect(lot, Color("4d7c0f"))
				for k in 20:
					var p = Vector2(fmod(k * 137.0, lot.size.x), fmod(k * 211.0, lot.size.y)) + lot.position
					Toon.oval(ci, p, 40, 16, Color(0, 0, 0, 0.08))
				ci.draw_line(Vector2(lot.position.x, Toon.center(lot).y), Vector2(lot.end.x, Toon.center(lot).y), Color("d6c7a1"), 26)
				ci.draw_line(Vector2(Toon.center(lot).x, lot.position.y), Vector2(Toon.center(lot).x, lot.end.y), Color("d6c7a1"), 26)
			"police":
				ci.draw_rect(lot, Color("9ca3af"))
				for k in 4:
					ci.draw_line(Vector2(lot.position.x + 80 + k * 100, lot.end.y - 150), Vector2(lot.position.x + 80 + k * 100, lot.end.y - 20), Color.white, 4)
	# lane markings: a dashed centre line along every road, crossings at junctions
	for i in COLS + 1:
		var x = road_x(i)
		if x < area.position.x - ROAD or x > area.end.x + ROAD: continue
		for j in ROWS:
			var y0 = road_y(j) + ROAD / 2.0 + 30; var y1 = road_y(j + 1) - ROAD / 2.0 - 30
			var y = y0
			while y < y1:
				ci.draw_line(Vector2(x, y), Vector2(x, min(y + 40, y1)), Color("facc15"), 6)
				y += 80
	for j in ROWS + 1:
		var y = road_y(j)
		if y < area.position.y - ROAD or y > area.end.y + ROAD: continue
		for i in COLS:
			var x0 = road_x(i) + ROAD / 2.0 + 30; var x1 = road_x(i + 1) - ROAD / 2.0 - 30
			var x = x0
			while x < x1:
				ci.draw_line(Vector2(x, y), Vector2(min(x + 40, x1), y), Color("facc15"), 6)
				x += 80
	for i in COLS + 1:
		for j in ROWS + 1:
			var c = node(i, j)
			if not area.grow(ROAD).has_point(c): continue
			for s in [-1, 1]:   # zebra crossings on all four arms: bars along the traffic, stacked across the road
				for k in 7:
					var o = -ROAD / 2.0 + 14 + k * 30
					ci.draw_rect(Rect2(c + Vector2(o, s * (ROAD / 2.0 + 30) - 26), Vector2(16, 52)), Color(1, 1, 1, 0.8))
					ci.draw_rect(Rect2(c + Vector2(s * (ROAD / 2.0 + 30) - 26, o), Vector2(52, 16)), Color(1, 1, 1, 0.8))
	# buildings, seen from above: shadow, walls' top edge, roof, rooftop clutter
	for b in buildings:
		var r: Rect2 = b.rect
		if not r.grow(40).intersects(area): continue
		ci.draw_rect(Rect2(r.position + Vector2(14, 16), r.size), Color(0, 0, 0, 0.28))
		ci.draw_rect(r, INK)
		ci.draw_rect(r.grow(-5), b.roof)
		ci.draw_rect(r.grow(-18), b.roof.lightened(0.08))
		ci.draw_rect(Rect2(r.position + Vector2(5, 5), Vector2(r.size.x - 10, 10)), b.roof.lightened(0.25))
		if b.get("tank", false):
			Toon.oval(ci, r.position + Vector2(r.size.x * 0.7, r.size.y * 0.3), 30, 30, INK)
			Toon.oval(ci, r.position + Vector2(r.size.x * 0.7, r.size.y * 0.3), 25, 25, Color("94a3b8"))
		for k in b.get("ac", 0):
			var p = r.position + Vector2(30 + k * 56, r.size.y - 60)
			if p.x + 40 < r.end.x:
				ci.draw_rect(Rect2(p, Vector2(40, 32)), INK)
				ci.draw_rect(Rect2(p + Vector2(3, 3), Vector2(34, 26)), Color("cbd5e1"))
				ci.draw_circle(p + Vector2(20, 16), 9, Color("64748b"))
		if b.sign != "":
			var w = Toon.text_width(b.sign, 44) + 40
			Toon.panel(ci, Rect2(Toon.center(r) - Vector2(w / 2, 36), Vector2(w, 72)), Color("facc15"), 16, 5, 0)
			Toon.text(ci, b.sign, Toon.center(r) + Vector2(0, 16), 44, INK, 0)
	# plaza billboards on the four buildings around the square: the city's "Times Square"
	for bl in blocks:
		if bl.kind != "plaza": continue
		var rr: Rect2 = bl.rect
		var boards = [[Rect2(rr.position.x + 60, rr.position.y - ROAD - 40, 220, 80), Color("ec4899"), "TAHOE"],
			[Rect2(rr.end.x - 280, rr.position.y - ROAD - 40, 220, 80), Color("22d3ee"), "ARCADE"],
			[Rect2(rr.position.x + 60, rr.end.y + ROAD - 40, 220, 80), Color("facc15"), "KOTA"],
			[Rect2(rr.end.x - 280, rr.end.y + ROAD - 40, 220, 80), Color("a855f7"), "BUDDY"]]
		for bb in boards:
			if not bb[0].intersects(area.grow(100)): continue
			Toon.panel(ci, bb[0], bb[1], 14, 6, 6)
			Toon.text(ci, bb[2], Toon.center(bb[0]) + Vector2(0, 16), 44, Color.white, 0, 8)
	# park trees (canopies) on top
	for tr in trees:
		if not area.grow(80).has_point(tr[0]): continue
		Toon.oval(ci, tr[0] + Vector2(10, 14), tr[1], tr[1] * 0.8, Color(0, 0, 0, 0.25))
		Toon.oval(ci, tr[0], tr[1] + 4, tr[1] + 4, INK)
		Toon.oval(ci, tr[0], tr[1], tr[1], Color("16a34a"))
		Toon.oval(ci, tr[0] + Vector2(-tr[1] * 0.3, -tr[1] * 0.3), tr[1] * 0.45, tr[1] * 0.4, Color("4ade80"))
	# lamp posts (their glow is drawn on the night layer)
	for l in lamps:
		if not area.grow(20).has_point(l): continue
		ci.draw_circle(l, 9, INK)
		ci.draw_circle(l, 6, Color("e2e8f0"))
