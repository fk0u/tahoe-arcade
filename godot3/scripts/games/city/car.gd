extends Reference
## A car in Kota Tahoe. The driving model is ported from GTA Times Square's src/vehicles/physics.js
## (MIT, Copyright (c) 2026 Patrick Sun, https://github.com/pattssun/GTA-Times-Square): a bicycle model with front and
## rear tyre grip, a power-limited engine with drag, speed-sensitive steering with a finite rack rate, a handbrake that
## loosens the rear (drifts), yaw damping, a slide that eases back by itself, and impulse collisions with a yaw lever arm.
## Units are metres and seconds (1 m = 24 px). Heading uses the source's convention: forward = (sin h, cos h).

const PX = 24.0
const G_ACC = 9.81

var pos = Vector2.ZERO        # px
var heading = 0.0
var vx = 0.0                  # forward speed, m/s
var vy = 0.0                  # sideways speed, m/s
var r = 0.0                   # yaw rate
var steer = 0.0
var ax = 0.0
var color = Color("ef4444")
var kind = "car"              # car, taxi, police
var driver = null             # a Party.Player, "ai", or null (parked)
var throttle = 0.0
var brake = 0.0
var steer_in = 0.0
var handbrake = false
var grip_scale = 1.0          # the weather: 1 dry, 0.85 wet
var hit_cool = 0.0
var siren = 0.0
var smoke = 0.0
var hp = 100.0
var ai = {}                   # traffic and police brains keep their state here

# spec (a saloon; police: more power, higher top speed)
var m = 1300.0
var a = 1.27
var b = 1.43
var izz = 0.0
var hcg = 0.52
var a0 = 4.6
var pw = 100.0
var cdA = 0.0006
var vtop = 26.0
var vrev = 8.0
var gripK = 1.12
var L = 4.4
var Wd = 1.85
var rad = 0.0
var offs = []

func _init(k := "car") -> void:
	kind = k
	if kind == "police":
		a0 = 5.6; pw = 128.0; vtop = 32.0
		color = Color("1d4ed8")
	izz = m * (L * L + Wd * Wd) / 12.0 * 1.05
	rad = Wd / 2.0 + 0.03
	offs = [L / 2.0 - Wd / 2.0 - 0.03, 0.0, -(L / 2.0 - Wd / 2.0 - 0.03)]

func fwd() -> Vector2: return Vector2(sin(heading), cos(heading))
func side() -> Vector2: return Vector2(cos(heading), -sin(heading))
func vel() -> Vector2: return (fwd() * vx + side() * vy) * PX   # px/s
func speed() -> float: return abs(vx)

static func tyre(alpha: float, peak: float) -> float:
	return peak * sin(1.4 * atan(14.0 * alpha))

## One step of the driving model (h in seconds). world: the city, for collisions.
func step(h: float, world) -> float:
	var thr = clamp(throttle, -1.0, 1.0)
	var brk = clamp(brake, 0.0, 1.0)
	var hb = handbrake
	var sp = abs(vx)
	if thr * vx < 0 and sp > 0.6:   # throttle against the travel is braking first
		brk = max(brk, abs(thr)); thr = 0.0
	# speed-sensitive steering with a finite rack rate
	var dmax = 0.58 / (1.0 + sp * sp / 300.0) if hb else 0.6 / (1.0 + sp * sp / 150.0) * (1.0 + 0.35 * exp(-pow(sp / 24.0, 2)))
	var target = clamp(steer_in, -1.0, 1.0) * dmax
	var rate = (4.2 if abs(target) < abs(steer) else 2.8) * (0.45 + 0.55 / (1.0 + sp / 25.0))
	steer += clamp(target - steer, -rate * h, rate * h)
	var cd = cos(steer); var sd = sin(steer)
	# axle loads with longitudinal transfer
	var LL = a + b
	var dF = clamp(m * ax * hcg / LL, -0.35 * m * G_ACC, 0.35 * m * G_ACC)
	var fzf = m * G_ACC * b / LL - dF
	var fzr = m * G_ACC * a / LL + dF
	var muF = 1.16 * gripK * grip_scale
	var muR = (0.4 if hb else 1.24) * gripK * grip_scale
	# engine and brakes
	var fDrive = 0.0
	if thr > 0 and vx < vtop:
		var vf = max(0.0, vx)
		fDrive = thr * m * min(a0, pw / max(1.0, vf)) * min(1.0, (vtop - vf) / (0.08 * vtop))
	elif thr < 0 and vx > -vrev:
		fDrive = thr * m * 3.6 * (1.0 - pow(max(0.0, -vx) / vrev, 2))
	var gr = muR * fzr * 0.97
	fDrive = clamp(fDrive, -gr * abs(thr), gr * abs(thr))
	if not hb and sp > 2:   # traction control while sliding
		var b0 = abs(atan2(vy, max(abs(vx), 2.0)))
		fDrive *= 1.0 - 0.65 * clamp((b0 - 0.12) / 0.3, 0.0, 1.0)
	var dirx = 1.0 if vx > 0.05 else (-1.0 if vx < -0.05 else 0.0)
	var fBrakeF = min(brk * m * 13.5 * 0.64, muF * fzf * 1.22)
	var fBrakeR = min(brk * m * 13.5 * 0.36, muR * fzr * 1.22)
	if hb:
		fBrakeR = max(fBrakeR, 0.95 * gripK * grip_scale * fzr)
		fBrakeF = max(fBrakeF, 0.3 * muF * fzf)
	var fRes = m * (0.22 + (1.1 if thr == 0 else 0.0) + cdA * vx * vx)
	var fx = fDrive - dirx * (fBrakeF + fBrakeR + fRes)
	# slip angles and lateral tyre forces
	var vmin = 2.5
	var vfl = vy + a * r
	var vlongF = vx * cd + vfl * sd
	var vlatF = -vx * sd + vfl * cd
	var af = atan2(vlatF, max(abs(vlongF), vmin))
	var ar = atan2(vy - b * r, max(sp, vmin))
	var assist = 0.0 if hb else clamp((sp - 10.0) / 20.0, 0.0, 1.0)
	var usedR = 0.6 if hb else clamp(abs(fDrive - dirx * fBrakeR * 0.3) / max(1.0, muR * fzr), 0.0, 0.92) * (1.0 - 0.55 * assist)
	var usedF = clamp(fBrakeF / max(1.0, muF * fzf * 1.22), 0.0, 1.0)
	var fyf = -tyre(af, muF * fzf) * sqrt(1.0 - 0.55 * usedF * usedF)
	var fyr = -tyre(ar, muR * fzr) * sqrt(1.0 - usedR * usedR * 0.8)
	var axB = (fx - fyf * sd) / m
	var ayB = (fyf * cd + fyr) / m
	var rdot = (a * fyf * cd - b * fyr) / izz
	rdot -= r * (0.3 if hb else 1.2)
	if not hb and sp > 3:   # an unasked-for slide eases back toward the direction of travel
		var beta = atan2(vy, max(abs(vx), 3.0))
		var ex = sign(beta) * max(0.0, abs(beta) - 0.09)
		rdot += 5.0 * ex * clamp(sp / 10.0, 0.0, 1.0) * (sign(vx) if vx != 0 else 1.0)
	vx += (axB + vy * r) * h
	vy += (ayB - vx * r) * h
	r += rdot * h
	if not hb: vy -= vy * min(1.0, 0.9 * h)
	r = clamp(r, -2.6, 2.6)
	if dirx != 0 and fDrive == 0 and vx * dirx < 0: vx = 0.0
	if sp < 0.25 and thr == 0:
		vx *= 1.0 - min(1.0, 6.0 * h); vy *= 1.0 - min(1.0, 10.0 * h); r *= 1.0 - min(1.0, 10.0 * h)
		if abs(vx) < 0.03: vx = 0.0
	ax += (axB - ax) * min(1.0, 12.0 * h)
	heading += r * h
	var w = (fwd() * vx + side() * vy)   # m/s, world
	pos += w * PX * h
	# collisions with the city: three circles along the car
	var impact = 0.0
	for k in 3:
		var off = offs[k]
		var c = pos + fwd() * off * PX
		var res = world.resolve(c, rad * PX)
		var n: Vector2 = res[1]
		if n == Vector2.ZERO: continue
		pos += res[0] - c
		var lever = fwd() * off
		var vc = w + Vector2(r * off * cos(heading), -r * off * sin(heading))
		var vn = vc.dot(n)
		if vn < 0:
			var rn = lever.y * n.x - lever.x * n.y
			var J = -(1.0 + 0.12) * vn / (1.0 / m + rn * rn / izz)
			w += n * J / m
			r += J * rn / izz
			var t = n.tangent()
			var vt = w.dot(t)
			w -= t * min(abs(vt), 0.12 * J / m) * sign(vt)
			impact = max(impact, -vn)
	if impact > 0:
		vx = w.dot(fwd()); vy = w.dot(side())
	hit_cool -= h
	smoke = max(0.0, smoke - h)
	return impact

## Car against car: three circles each, pushed apart by mass share, with an impulse.
static func collide(p, q) -> float:
	if p.pos.distance_to(q.pos) > (p.L + q.L) / 2.0 * PX + 10: return 0.0
	var impact = 0.0
	for i in 3:
		for j in 3:
			var ca = p.pos + p.fwd() * p.offs[i] * PX
			var cb = q.pos + q.fwd() * q.offs[j] * PX
			var d = cb - ca
			var rr = (p.rad + q.rad) * PX
			if d.length() >= rr or d.length() < 0.01: continue
			var n = d.normalized()
			var pen = rr - d.length()
			p.pos -= n * pen * 0.5; q.pos += n * pen * 0.5
			var wa = p.fwd() * p.vx + p.side() * p.vy
			var wb = q.fwd() * q.vx + q.side() * q.vy
			var rel = (wb - wa).dot(n)
			if rel < 0:
				var J = -1.2 * rel / (1.0 / p.m + 1.0 / q.m)
				wa -= n * J / p.m; wb += n * J / q.m
				p.r -= J * (cos(p.heading) * n.x - sin(p.heading) * n.y) * p.offs[i] / p.izz * 0.6
				q.r += J * (cos(q.heading) * n.x - sin(q.heading) * n.y) * q.offs[j] / q.izz * 0.6
				p.vx = wa.dot(p.fwd()); p.vy = wa.dot(p.side())
				q.vx = wb.dot(q.fwd()); q.vy = wb.dot(q.side())
				impact = max(impact, -rel)
	return impact

## Steering toward a point (used by the AI and by stick driving): returns -1..1.
func steer_to(target: Vector2) -> float:
	var d = target - pos
	var want = atan2(d.x, d.y)
	var diff = wrapf(want - heading, -PI, PI)
	if vx < -0.5: diff = -diff
	return clamp(diff * 2.2, -1.0, 1.0)

# ------------------------------------------------------------------ drawing (top-down, cartoon)
var sprite: Texture = null   # baked body (city.gd bakes one per kind and colour)

func sprite_key() -> String:
	return kind + color.to_html(false)

func draw(ci: CanvasItem, t: float, night: float) -> void:
	var ang = atan2(cos(heading), sin(heading))   # screen angle of the forward vector
	var l = L * PX; var wd = Wd * PX
	if sprite == null: Toon.oval(ci, pos + Vector2(6, 8), l * 0.55, wd * 0.6, Color(0, 0, 0, 0.3))
	ci.draw_set_transform(pos, ang, Vector2.ONE)
	if sprite:
		ci.draw_texture(sprite, -sprite.get_size() / 2)
	else:
		draw_body(ci)
	if kind == "police" and siren > 0:
		var on = fmod(t * 6.0, 1.0) < 0.5
		ci.draw_rect(Rect2(-6, -wd / 2 + 8, 14, wd / 2 - 8), Color("ef4444") if on else Color("7f1d1d"))
		ci.draw_rect(Rect2(-6, 0, 14, wd / 2 - 8), Color("60a5fa") if not on else Color("1e3a8a"))
	if brake > 0.1 or vx < -0.3:
		for sy in [-1, 1]: ci.draw_rect(Rect2(-l / 2 + 2, sy * wd * 0.32 - 5, 10, 10), Color("ef4444"))
	ci.draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)

## The body at rest, centred on the origin and facing +x (what the sprite holds).
func draw_body(ci: CanvasItem) -> void:
	var l = L * PX; var wd = Wd * PX
	for sx in [-1, 1]:      # tyres
		for sy in [-1, 1]:
			var tp = Vector2(sx * l * 0.3, sy * wd * 0.5)
			ci.draw_rect(Rect2(tp - Vector2(13, 6), Vector2(26, 12)), Toon.INK)
	ci.draw_colored_polygon(Toon.rounded(Rect2(-l / 2, -wd / 2, l, wd), 16, 3), Toon.INK)
	ci.draw_colored_polygon(Toon.rounded(Rect2(-l / 2 + 4, -wd / 2 + 4, l - 8, wd - 8), 13, 3), color)
	ci.draw_colored_polygon(Toon.rounded(Rect2(-l * 0.12, -wd / 2 + 10, l * 0.42, wd - 20), 10, 3), color.darkened(0.25))   # roof
	ci.draw_colored_polygon(Toon.rounded(Rect2(l * 0.12, -wd / 2 + 10, l * 0.16, wd - 20), 6, 2), Color("bae6fd"))           # windscreen
	ci.draw_colored_polygon(Toon.rounded(Rect2(-l * 0.22, -wd / 2 + 12, l * 0.1, wd - 24), 5, 2), Color("93c5fd"))          # rear window
	if kind == "taxi":
		ci.draw_rect(Rect2(-14, -10, 28, 20), Color("0b1220")); ci.draw_rect(Rect2(-11, -7, 22, 14), Color("fde047"))
	if kind == "police":
		ci.draw_rect(Rect2(-6, -wd / 2 + 8, 14, wd / 2 - 8), Color("7f1d1d"))
		ci.draw_rect(Rect2(-6, 0, 14, wd / 2 - 8), Color("1e3a8a"))
		ci.draw_rect(Rect2(-l * 0.4, -3, l * 0.22, 6), Color.white)
	for sy in [-1, 1]:      # headlights and (unlit) tail lights
		ci.draw_circle(Vector2(l / 2 - 8, sy * wd * 0.32), 6, Color("fef9c3"))
		ci.draw_circle(Vector2(-l / 2 + 7, sy * wd * 0.32), 5, Color("7f1d1d"))

func _bake_body(ci: CanvasItem, _arg) -> void:
	Toon.oval(ci, Vector2(4, 6), L * PX * 0.55, Wd * PX * 0.6, Color(0, 0, 0, 0.3))   # shadow baked in
	draw_body(ci)
