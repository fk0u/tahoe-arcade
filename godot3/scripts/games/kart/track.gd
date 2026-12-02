extends Reference
## Pantai Tahoe: an original beach circuit for Tahoe Kart. A closed Catmull-Rom spline sampled every metre gives
## the track frame (position, forward, right) that both the simulation and the mesh builder use. Metres, y up,
## forward = (sin h, 0, -cos h) like the OpenWii kart rules this game ports (MIT, Patrick Sun).

var ROAD_HALF = 9.0
var WALL_HALF = 12.5
const STEP = 1.0
# x, z, height: start straight on the left, a climb over the dunes, a hairpin by the sea and the pier sweep home
const CONTROL = [
	[0, 120, 0], [0, 40, 0], [0, -40, 0], [12, -100, 0], [50, -142, 2], [110, -152, 5], [160, -122, 7],
	[172, -62, 6], [142, -18, 3], [100, 4, 0], [88, 52, 0], [118, 92, 0], [172, 110, 0], [204, 160, 0],
	[182, 212, 0], [120, 224, 0], [60, 204, 0], [18, 172, 0],
]

var pts = []      # sampled positions (Vector3)
var fwd = []      # unit forward (Vector3, flat)
var right = []    # unit right (Vector3, flat)
var length = 0.0
var n = 0

func _init(ctrl = null, road := 9.0, wall := 12.5) -> void:
	ROAD_HALF = road; WALL_HALF = wall
	var raw = []
	var c = []
	for p in (ctrl if ctrl != null else CONTROL): c.append(Vector3(p[0], p[2], p[1]))
	var m = c.size()
	for i in m:
		for j in 40:
			var q = _cat(c[(i + m - 1) % m], c[i], c[(i + 1) % m], c[(i + 2) % m], j / 40.0)
			q.y = max(0.0, q.y)   # the spline overshoots below the ground after a crest
			raw.append(q)
	# resample at an even STEP so index = distance
	var acc = [0.0]
	for i in range(1, raw.size() + 1):
		acc.append(acc[i - 1] + _flat(raw[i % raw.size()] - raw[i - 1]).length())
	length = acc[raw.size()]
	n = int(length / STEP)
	var k = 0
	for i in n:
		var s = i * length / n
		while acc[k + 1] < s: k += 1
		var u = (s - acc[k]) / max(0.0001, acc[k + 1] - acc[k])
		pts.append(raw[k].linear_interpolate(raw[(k + 1) % raw.size()], u))
	for i in n:
		var f = _flat(pts[(i + 1) % n] - pts[(i + n - 1) % n]).normalized()
		fwd.append(f)
		right.append(Vector3(-f.z, 0, f.x))

static func _flat(v: Vector3) -> Vector3: return Vector3(v.x, 0, v.z)

static func _cat(a: Vector3, b: Vector3, c: Vector3, d: Vector3, t: float) -> Vector3:
	return 0.5 * (2.0 * b + (c - a) * t + (2.0 * a - 5.0 * b + 4.0 * c - d) * t * t + (3.0 * b - a - 3.0 * c + d) * t * t * t)

func wrap(s: float) -> float: return fposmod(s, length)
func idx(s: float) -> int: return int(wrap(s) / length * n) % n

## World point at distance s along the track and lateral offset (right positive).
func at(s: float, lat := 0.0) -> Vector3:
	var i = idx(s)
	return pts[i] + right[i] * lat

func heading_at(s: float) -> float:
	var f = fwd[idx(s)]
	return atan2(f.x, -f.z)

## Nearest track distance and lateral offset of a flat point, searching near a hint.
func project(p: Vector3, hint: float) -> Array:
	var h = idx(hint)
	var best = h
	var bd = 1e20
	for o in range(-10, 11):
		var i = (h + o + n) % n
		var d = Vector2(pts[i].x - p.x, pts[i].z - p.z).length_squared()
		if d < bd:
			bd = d; best = i
	var off = p - pts[best]
	var along = off.x * fwd[best].x + off.z * fwd[best].z
	return [wrap(best * length / n + along), off.x * right[best].x + off.z * right[best].z, pts[best].y]
