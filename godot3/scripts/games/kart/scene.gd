extends Reference
## Builds the static Pantai Tahoe scene: road, kerbs, barriers, sand, sea, palms, grandstand and the start arch.
## Geometry is grouped into chunks along the track so the camera frustum culls what is behind the kart.

const Build = preload("res://scripts/games/kart/build.gd")
const CHUNKS = 14

const BEACH = {"road": ["4b5563", "525c6b"], "kerb": true, "verge": "e9d8a6", "ground": ["f2dfa7", "efd99c"], "sea": true,
	"barrier": ["2563eb", "f8fafc"], "bank": "d6c08a", "horizon": "e0c27a", "scenery": "beach", "dashes": true}

var track
var th = {}
var rng = RandomNumberGenerator.new()
var lo = Vector2(1e9, 1e9)   # track bounds (x, z)
var hi = Vector2(-1e9, -1e9)

func _init(t, theme := {}) -> void:
	track = t
	th = BEACH.duplicate()
	for k in theme: th[k] = theme[k]
	rng.seed = 2611
	for p in track.pts:
		lo.x = min(lo.x, p.x); lo.y = min(lo.y, p.z); hi.x = max(hi.x, p.x); hi.y = max(hi.y, p.z)

func _c(k: String, i := -1) -> Color:
	return Color(th[k] if i < 0 else th[k][i])

func build(root: Spatial, mat: Material) -> void:
	var parts = []
	for i in CHUNKS:
		var b = Build.new()
		b.begin()
		parts.append(b)
	var n = track.n
	var R = track.ROAD_HALF; var W = track.WALL_HALF
	for i in n:
		var b = parts[i * CHUNKS / n]
		var j = (i + 1) % n
		var a0 = track.pts[i]; var a1 = track.pts[j]
		var r0 = track.right[i]; var r1 = track.right[j]
		var up = Vector3(0, 0.06, 0)
		var road = _c("road", 0) if (i / 6) % 2 == 0 else _c("road", 1)
		if i < 4: road = Color.white if ((i + 0) % 2) == 0 else Color("111827")   # start line, drawn as stripes below
		b.quad(a0 - r0 * R + up, a0 + r0 * R + up, a1 + r1 * R + up, a1 - r1 * R + up, road)
		if i < 4:   # checkered start line
			for k in 9:
				var l0 = -R + k * 2 * R / 9.0; var l1 = l0 + 2 * R / 9.0
				var c = Color.white if (k + i) % 2 == 0 else Color("111827")
				b.quad(a0 + r0 * l0 + up * 1.2, a0 + r0 * l1 + up * 1.2, a1 + r1 * l1 + up * 1.2, a1 + r1 * l0 + up * 1.2, c, false)
		# centre dashes
		if th.dashes and (i / 4) % 3 == 0:
			b.quad(a0 - r0 * 0.15 + up * 1.3, a0 + r0 * 0.15 + up * 1.3, a1 + r1 * 0.15 + up * 1.3, a1 - r1 * 0.15 + up * 1.3, Color("e5e7eb"), false)
		var kerb = Color("ef4444") if (i / 3) % 2 == 0 else Color.white
		var kw = 1.4 if th.kerb else 0.0
		for sd in [-1, 1]:
			if th.kerb: b.quad(a0 + r0 * sd * R + up, a0 + r0 * sd * (R + 1.4) + up, a1 + r1 * sd * (R + 1.4) + up, a1 + r1 * sd * R + up, kerb)
			b.quad(a0 + r0 * sd * (R + kw) + up * 0.6, a0 + r0 * sd * W + up * 0.6, a1 + r1 * sd * W + up * 0.6, a1 + r1 * sd * (R + kw) + up * 0.6, _c("verge"))
			# barrier: a low striped wall
			var wc = _c("barrier", 0) if (i / 4) % 2 == 0 else _c("barrier", 1)
			var w0 = a0 + r0 * sd * W; var w1 = a1 + r1 * sd * W
			var hh = Vector3(0, 1.1, 0)
			b.quad(w0, w1, w1 + hh, w0 + hh, wc)
			b.quad(w0 + hh, w1 + hh, w1 + hh + r1 * sd * 0.6, w0 + hh + r0 * sd * 0.6, wc.lightened(0.2))
			# embankment down to the beach where the road is raised
			if a0.y > 0.1 or a1.y > 0.1:
				b.quad(w0 + r0 * sd * 0.6, w1 + r1 * sd * 0.6, Vector3(w1.x, 0, w1.z) + r1 * sd * (0.6 + a1.y * 1.6), Vector3(w0.x, 0, w0.z) + r0 * sd * (0.6 + a0.y * 1.6), _c("bank"))
	for i in CHUNKS:
		var mi = MeshInstance.new()
		mi.mesh = parts[i].commit(mat)
		root.add_child(mi)
	_ground(root, mat)
	_scenery(root, mat)

func _ground(root: Spatial, mat: Material) -> void:
	var b = Build.new()
	b.begin()
	var y = 0.0
	# the ground in 60 m tiles over the track's bounds, so large flat areas cull too
	var sea_x = hi.x + 36.0 if th.sea else 1e9
	for gx in range(int(floor((lo.x - 200) / 60.0)), int(ceil((hi.x + 200) / 60.0))):
		for gz in range(int(floor((lo.y - 200) / 60.0)), int(ceil((hi.y + 200) / 60.0))):
			var x0 = gx * 60.0; var z0 = gz * 60.0
			if x0 >= sea_x: continue
			var c = _c("ground", 0) if (gx + gz) % 2 == 0 else _c("ground", 1)
			b.quad(Vector3(x0, y, z0), Vector3(x0 + 60, y, z0), Vector3(x0 + 60, y, z0 + 60), Vector3(x0, y, z0 + 60), c, false)
	if th.sea:   # wet sand and the sea to the east
		var z0 = lo.y - 300; var z1 = hi.y + 300
		var x = floor(sea_x / 60.0) * 60.0
		b.quad(Vector3(x, 0, z0), Vector3(x + 22, -0.05, z0), Vector3(x + 22, -0.05, z1), Vector3(x, 0, z1), Color("cbb27a"), false)
		b.quad(Vector3(x + 22, -0.05, z0), Vector3(x + 500, -0.05, z0), Vector3(x + 500, -0.05, z1), Vector3(x + 22, -0.05, z1), Color("0ea5e9"), false)
		for k in 14:   # foam lines
			var fx = x + 28 + k * 14 + rng.randf_range(-4, 4)
			b.quad(Vector3(fx, -0.02, z0), Vector3(fx + 2.5, -0.02, z0), Vector3(fx + 2.5, -0.02, z1), Vector3(fx, -0.02, z1), Color("7dd3fc"), false)
	var mi = MeshInstance.new()
	mi.mesh = b.commit(mat)
	root.add_child(mi)
	# horizon: distant dunes on land, an island on the sea
	b = Build.new()
	b.begin()
	var centre = Vector3((lo.x + hi.x) / 2, 0, (lo.y + hi.y) / 2)
	var rad = max(hi.x - lo.x, hi.y - lo.y) / 2 + 260
	for k in 36:
		var a = TAU * k / 36.0
		var p = centre + Vector3(cos(a), 0, sin(a)) * rad
		if th.sea and p.x > hi.x + 40: continue
		b.cone(p, rng.randf_range(40, 70), rng.randf_range(25, 60), _c("horizon").darkened(rng.randf_range(0, 0.15)), 6)
	if th.sea:
		b.cone(Vector3(hi.x + 320, 0, centre.z - 50), 60, 38, Color("65a30d"), 7)
		b.cone(Vector3(hi.x + 360, 0, centre.z + 30), 40, 26, Color("4d7c0f"), 7)
	mi = MeshInstance.new()
	mi.mesh = b.commit(mat)
	root.add_child(mi)

## Is a flat point clear of the track (barrier plus a margin)?
func _clear(p: Vector3, margin: float) -> bool:
	var k = 0
	while k < track.n:
		var q = track.pts[k]
		if Vector2(q.x - p.x, q.z - p.z).length() < track.WALL_HALF + margin: return false
		k += 3
	return true

func _scenery(root: Spatial, mat: Material) -> void:
	var cells = {}
	var placed = 0
	var tries = 0
	while placed < 120 and tries < 2000:
		tries += 1
		var p = Vector3(rng.randf_range(lo.x - 90, hi.x + (30 if th.sea else 90)), 0, rng.randf_range(lo.y - 90, hi.y + 90))
		if not _clear(p, 5.0): continue
		var key = Vector2(floor(p.x / 120.0), floor(p.z / 120.0))
		if not cells.has(key):
			cells[key] = Build.new(); cells[key].begin()
		var b = cells[key]
		var kind = rng.randi() % 6
		match th.scenery:
			"beach":
				if kind < 4: _palm(b, p)
				elif kind == 4: _umbrella(b, p)
				else: _hut(b, p)
			"forest":
				if kind < 3: _pine(b, p, false)
				elif kind < 5: _tree(b, p)
				else: _bale(b, p)
			"desert":
				if kind < 3: _cactus(b, p)
				else: _rock(b, p, Color("b45309"))
			"snow":
				if kind < 4: _pine(b, p, true)
				elif kind == 4: _snowman(b, p)
				else: _rock(b, p, Color("e2e8f0"))
		placed += 1
	_grandstand(cells)
	_arch(cells)
	for key in cells:
		var mi = MeshInstance.new()
		mi.mesh = cells[key].commit(mat)
		root.add_child(mi)

func _cell(cells, p: Vector3):
	var key = Vector2(floor(p.x / 120.0), floor(p.z / 120.0))
	if not cells.has(key):
		cells[key] = Build.new(); cells[key].begin()
	return cells[key]

func _palm(b, p: Vector3) -> void:
	var lean = Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized() * 0.12
	var h = rng.randf_range(7, 11)
	var top = p
	for k in 5:
		var a = p + (Vector3.UP + lean * k) * h * k / 5.0
		var c = p + (Vector3.UP + lean * (k + 1)) * h * (k + 1) / 5.0
		b.cyl((a + c) / 2, (c - a).normalized(), 0.32 - k * 0.03, (c - a).length() / 2, Color("92400e") if k % 2 == 0 else Color("a16207"), 5, false)
		top = c
	for k in 7:
		var a = TAU * k / 7.0 + rng.randf()
		var d = Vector3(cos(a), 0, sin(a))
		var side = Vector3(-d.z, 0, d.x) * 0.8
		var tip = top + d * 4.2 + Vector3(0, -1.6, 0)
		var mid = top + d * 2.2 + Vector3(0, 0.4, 0)
		b.tri(top, mid + side, mid - side, Color("16a34a"))
		b.tri(mid + side, tip, mid - side, Color("15803d"))
	b.ball(top, Vector3(0.6, 0.5, 0.6), Color("78350f"), 3, 6)

func _umbrella(b, p: Vector3) -> void:
	b.cyl(p + Vector3(0, 1.4, 0), Vector3.UP, 0.08, 1.4, Color("e5e7eb"), 5, false)
	var cols = [Color("ef4444"), Color.white, Color("f59e0b"), Color.white, Color("38bdf8"), Color.white]
	for k in 6:
		var a0 = TAU * k / 6.0; var a1 = TAU * (k + 1) / 6.0
		b.tri(p + Vector3(0, 3.4, 0), p + Vector3(cos(a0) * 2.4, 2.6, sin(a0) * 2.4), p + Vector3(cos(a1) * 2.4, 2.6, sin(a1) * 2.4), cols[k])
	b.box(p + Vector3(1.6, 0.15, 0.4), Vector3(0.8, 0.15, 1.6), Color("f472b6"))

func _hut(b, p: Vector3) -> void:
	b.box(p + Vector3(0, 1.4, 0), Vector3(2.5, 1.4, 2.0), Color("d97706"))
	var c = p + Vector3(0, 2.8, 0)
	b.quad(c + Vector3(-3, 0, -2.6), c + Vector3(3, 0, -2.6), c + Vector3(3, 1.8, 0), c + Vector3(-3, 1.8, 0), Color("fde68a"))
	b.quad(c + Vector3(-3, 0, 2.6), c + Vector3(3, 0, 2.6), c + Vector3(3, 1.8, 0), c + Vector3(-3, 1.8, 0), Color("facc15"))
	b.box(p + Vector3(0, 0.9, -2.05), Vector3(1.6, 0.6, 0.06), Color("38bdf8"))

## A grandstand beside the start straight, built in the track's own frame (local z along the track).
func _grandstand(cells) -> void:
	var s0 = 40.0
	var fw = track.fwd[track.idx(s0)]
	var rt = track.right[track.idx(s0)]
	var base = track.at(s0, -(track.WALL_HALF + 8.0))
	base.y = 0
	var b = _cell(cells, base)
	var bas = Basis(Vector3.UP, atan2(-fw.x, -fw.z))   # local -z = track forward, local +x = track right
	var crowd = [Color("ef4444"), Color("38bdf8"), Color("facc15"), Color("22c55e"), Color("a855f7"), Color("fb923c"), Color("f472b6"), Color.white]
	for row in 5:
		var off = -rt * row * 2.2
		var y = row * 1.3
		b.box(base + off + Vector3(0, y / 2 + 0.3, 0), Vector3(1.1, y / 2 + 0.3, 30), Color("94a3b8").darkened(row * 0.05), bas)
		var z = -28.0
		while z < 28.0:
			b.box(base + off - fw * z + Vector3(0, y + 1.1, 0), Vector3(0.35, 0.45, 0.35), crowd[rng.randi() % crowd.size()], bas)
			z += rng.randf_range(1.1, 1.8)
	b.box(base - rt * 6 + Vector3(0, 9.5, 0), Vector3(5.5, 0.2, 32), Color("f8fafc"), bas)   # roof
	for z in [-30, -10, 10, 30]:
		b.box(base - rt * 10.5 - fw * z + Vector3(0, 4.8, 0), Vector3(0.25, 4.8, 0.25), Color("475569"), bas)

func _pine(b, p: Vector3, snow: bool) -> void:
	var h = rng.randf_range(6, 10)
	b.cyl(p + Vector3(0, 0.8, 0), Vector3.UP, 0.35, 0.8, Color("78350f"), 5, false)
	for k in 3:
		var base = p + Vector3(0, 1.4 + k * h * 0.22, 0)
		var r = (3.0 - k * 0.8) * h / 8.0
		b.cone(base, r, h * 0.38, Color("166534").lightened(k * 0.05), 7)
		if snow: b.cone(base + Vector3(0, h * 0.24, 0), r * 0.38, h * 0.15, Color("f8fafc"), 7)

func _tree(b, p: Vector3) -> void:
	b.cyl(p + Vector3(0, 1.5, 0), Vector3.UP, 0.4, 1.5, Color("78350f"), 5, false)
	b.ball(p + Vector3(0, 4.2, 0), Vector3(2.6, 2.3, 2.6), Color("4d7c0f").lightened(rng.randf_range(0, 0.15)), 4, 7)

func _bale(b, p: Vector3) -> void:
	b.cyl(p + Vector3(0, 0.75, 0), Vector3.RIGHT, 0.75, 0.7, Color("eab308"), 8)

func _cactus(b, p: Vector3) -> void:
	var h = rng.randf_range(3, 6)
	b.cyl(p + Vector3(0, h / 2, 0), Vector3.UP, 0.45, h / 2, Color("15803d"), 6)
	for sd in [-1, 1]:
		var y = h * rng.randf_range(0.4, 0.7)
		b.cyl(p + Vector3(sd * 0.9, y, 0), Vector3.RIGHT, 0.28, 0.5, Color("16a34a"), 5, false)
		b.cyl(p + Vector3(sd * 1.35, y + 0.7, 0), Vector3.UP, 0.28, 0.7, Color("16a34a"), 5)

func _rock(b, p: Vector3, col: Color) -> void:
	var r = rng.randf_range(1.2, 3.2)
	b.ball(p + Vector3(0, r * 0.3, 0), Vector3(r, r * 0.7, r * 0.85), col.darkened(rng.randf_range(0, 0.2)), 3, 6)

func _snowman(b, p: Vector3) -> void:
	b.ball(p + Vector3(0, 0.9, 0), Vector3(1.0, 0.9, 1.0), Color.white, 4, 7)
	b.ball(p + Vector3(0, 2.3, 0), Vector3(0.65, 0.6, 0.65), Color.white, 4, 7)
	b.cone(p + Vector3(0, 2.4, -0.6), 0.1, 0.4, Color("f97316"), 5)

func _arch(cells) -> void:
	var p = track.at(2.0)
	var r = track.right[2]
	var b = _cell(cells, p)
	for sd in [-1, 1]:
		var q = p + r * sd * (track.WALL_HALF + 1.0)
		b.box(q + Vector3(0, 4, 0), Vector3(0.7, 4, 0.7), Color("1e3a8a"))
	var bas = Basis(Vector3.UP, atan2(-r.z, r.x))
	b.box(p + Vector3(0, 8.6, 0), Vector3(track.WALL_HALF + 1.6, 1.0, 0.5), Color("facc15"), bas)
	for k in 12:   # checkered strip on the banner
		var l = -track.WALL_HALF + (k + 0.5) * 2 * track.WALL_HALF / 12.0
		b.box(p + r * l + Vector3(0, 7.85, 0), Vector3(track.WALL_HALF / 12.0, 0.25, 0.55), Color("111827") if k % 2 == 0 else Color.white, bas)
