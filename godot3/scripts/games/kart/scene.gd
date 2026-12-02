extends Reference
## Builds the static Pantai Tahoe scene: road, kerbs, barriers, sand, sea, palms, grandstand and the start arch.
## Geometry is grouped into chunks along the track so the camera frustum culls what is behind the kart.

const Build = preload("res://scripts/games/kart/build.gd")
const CHUNKS = 14

var track
var rng = RandomNumberGenerator.new()

func _init(t) -> void:
	track = t
	rng.seed = 2611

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
		var road = Color("4b5563") if (i / 6) % 2 == 0 else Color("525c6b")
		if i < 4: road = Color.white if ((i + 0) % 2) == 0 else Color("111827")   # start line, drawn as stripes below
		b.quad(a0 - r0 * R + up, a0 + r0 * R + up, a1 + r1 * R + up, a1 - r1 * R + up, road)
		if i < 4:   # checkered start line
			for k in 9:
				var l0 = -R + k * 2 * R / 9.0; var l1 = l0 + 2 * R / 9.0
				var c = Color.white if (k + i) % 2 == 0 else Color("111827")
				b.quad(a0 + r0 * l0 + up * 1.2, a0 + r0 * l1 + up * 1.2, a1 + r1 * l1 + up * 1.2, a1 + r1 * l0 + up * 1.2, c, false)
		# centre dashes
		if (i / 4) % 3 == 0:
			b.quad(a0 - r0 * 0.15 + up * 1.3, a0 + r0 * 0.15 + up * 1.3, a1 + r1 * 0.15 + up * 1.3, a1 - r1 * 0.15 + up * 1.3, Color("e5e7eb"), false)
		var kerb = Color("ef4444") if (i / 3) % 2 == 0 else Color.white
		for sd in [-1, 1]:
			b.quad(a0 + r0 * sd * R + up, a0 + r0 * sd * (R + 1.4) + up, a1 + r1 * sd * (R + 1.4) + up, a1 + r1 * sd * R + up, kerb)
			b.quad(a0 + r0 * sd * (R + 1.4) + up * 0.6, a0 + r0 * sd * W + up * 0.6, a1 + r1 * sd * W + up * 0.6, a1 + r1 * sd * (R + 1.4) + up * 0.6, Color("e9d8a6"))
			# barrier: a low striped wall
			var wc = Color("2563eb") if (i / 4) % 2 == 0 else Color("f8fafc")
			var w0 = a0 + r0 * sd * W; var w1 = a1 + r1 * sd * W
			var hh = Vector3(0, 1.1, 0)
			b.quad(w0, w1, w1 + hh, w0 + hh, wc)
			b.quad(w0 + hh, w1 + hh, w1 + hh + r1 * sd * 0.6, w0 + hh + r0 * sd * 0.6, wc.lightened(0.2))
			# embankment down to the beach where the road is raised
			if a0.y > 0.1 or a1.y > 0.1:
				b.quad(w0 + r0 * sd * 0.6, w1 + r1 * sd * 0.6, Vector3(w1.x, 0, w1.z) + r1 * sd * (0.6 + a1.y * 1.6), Vector3(w0.x, 0, w0.z) + r0 * sd * (0.6 + a0.y * 1.6), Color("d6c08a"))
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
	# sand, in tiles so large flat areas cull too
	for gx in range(-5, 6):
		for gz in range(-4, 7):
			var x0 = gx * 60.0; var z0 = gz * 60.0
			if x0 >= 240: continue
			var c = Color("f2dfa7") if (gx + gz) % 2 == 0 else Color("efd99c")
			b.quad(Vector3(x0, y, z0), Vector3(x0 + 60, y, z0), Vector3(x0 + 60, y, z0 + 60), Vector3(x0, y, z0 + 60), c, false)
	# wet sand and the sea to the east
	b.quad(Vector3(240, 0, -240), Vector3(262, -0.05, -240), Vector3(262, -0.05, 420), Vector3(240, 0, 420), Color("cbb27a"), false)
	b.quad(Vector3(262, -0.05, -240), Vector3(700, -0.05, -240), Vector3(700, -0.05, 420), Vector3(262, -0.05, 420), Color("0ea5e9"), false)
	for k in 14:   # foam lines
		var x = 268 + k * 14 + rng.randf_range(-4, 4)
		b.quad(Vector3(x, -0.02, -240), Vector3(x + 2.5, -0.02, -240), Vector3(x + 2.5, -0.02, 420), Vector3(x, -0.02, 420), Color("7dd3fc"), false)
	var mi = MeshInstance.new()
	mi.mesh = b.commit(mat)
	root.add_child(mi)
	# horizon: distant dunes on land, an island on the sea
	b = Build.new()
	b.begin()
	var centre = Vector3(100, 0, 90)
	for k in 36:
		var a = TAU * k / 36.0
		var p = centre + Vector3(cos(a), 0, sin(a)) * 420
		if p.x > 250: continue
		b.cone(p, rng.randf_range(40, 70), rng.randf_range(25, 60), Color("e0c27a").darkened(rng.randf_range(0, 0.15)), 6)
	b.cone(Vector3(520, 0, 40), 60, 38, Color("65a30d"), 7)
	b.cone(Vector3(560, 0, 120), 40, 26, Color("4d7c0f"), 7)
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
		var p = Vector3(rng.randf_range(-90, 238), 0, rng.randf_range(-210, 330))
		if not _clear(p, 5.0): continue
		var key = Vector2(floor(p.x / 120.0), floor(p.z / 120.0))
		if not cells.has(key):
			cells[key] = Build.new(); cells[key].begin()
		var b = cells[key]
		var kind = rng.randi() % 6
		if kind < 4: _palm(b, p)
		elif kind == 4: _umbrella(b, p)
		else: _hut(b, p)
		placed += 1
	_grandstand(cells, Vector3(-28, 0, 40))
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

func _grandstand(cells, base: Vector3) -> void:
	var b = _cell(cells, base)
	var crowd = [Color("ef4444"), Color("38bdf8"), Color("facc15"), Color("22c55e"), Color("a855f7"), Color("fb923c"), Color("f472b6"), Color.white]
	for row in 5:
		var x = base.x - row * 2.2
		var y = row * 1.3
		b.box(Vector3(x, y / 2 + 0.3, base.z), Vector3(1.1, y / 2 + 0.3, 46), Color("94a3b8").darkened(row * 0.05))
		var z = base.z - 44
		while z < base.z + 44:
			b.box(Vector3(x, y + 1.1, z), Vector3(0.35, 0.45, 0.35), crowd[rng.randi() % crowd.size()])
			z += rng.randf_range(1.1, 1.8)
	b.box(Vector3(base.x - 6, 9.5, base.z), Vector3(5.5, 0.2, 48), Color("f8fafc"))   # roof
	for z in [-46, -15, 15, 46]:
		b.box(Vector3(base.x - 10.5, 4.8, base.z + z), Vector3(0.25, 4.8, 0.25), Color("475569"))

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
