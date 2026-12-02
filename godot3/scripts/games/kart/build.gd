extends Reference
## Low-poly geometry for Tahoe Kart, all made here in code (no imported models): vertex-coloured triangles with the
## sunlight baked into the colours, drawn with one unshaded material. That is the Beach Buggy Racing recipe for weak
## TV GPUs: no real-time lights or shadows, one material, few large meshes split into chunks so off-screen ones cull.

const SUN = Vector3(0.45, 0.8, 0.35)

var st = SurfaceTool.new()

static func material() -> SpatialMaterial:
	var m = SpatialMaterial.new()
	m.flags_unshaded = true
	m.vertex_color_use_as_albedo = true
	m.params_cull_mode = SpatialMaterial.CULL_DISABLED
	return m

func begin() -> void:
	st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

func commit(mat: Material) -> ArrayMesh:
	var m = st.commit()
	if m.get_surface_count() > 0: m.surface_set_material(0, mat)
	return m

static func lit(col: Color, nrm: Vector3) -> Color:
	var k = 0.62 + 0.38 * max(0.0, nrm.normalized().dot(SUN.normalized()))
	return Color(col.r * k, col.g * k, col.b * k, col.a)

func tri(a: Vector3, b: Vector3, c: Vector3, col: Color, shade := true) -> void:
	var nrm = (b - a).cross(c - a)
	if nrm.y < 0: nrm = -nrm   # both faces drawn; light as if seen from above
	var cc = lit(col, nrm) if shade else col
	for v in [a, b, c]:
		st.add_color(cc)
		st.add_vertex(v)

func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color, shade := true) -> void:
	tri(a, b, c, col, shade)
	tri(a, c, d, col, shade)

## Box from centre and half extents, rotated by basis.
func box(c: Vector3, h: Vector3, col: Color, b := Basis()) -> void:
	var p = []
	for i in 8:
		p.append(c + b.xform(Vector3(h.x * (1 if i & 1 else -1), h.y * (1 if i & 2 else -1), h.z * (1 if i & 4 else -1))))
	quad(p[2], p[3], p[7], p[6], col)                 # top
	quad(p[0], p[1], p[5], p[4], col.darkened(0.3))   # bottom
	quad(p[0], p[2], p[6], p[4], col.darkened(0.08))  # -x
	quad(p[1], p[3], p[7], p[5], col.darkened(0.08))  # +x
	quad(p[0], p[1], p[3], p[2], col.darkened(0.15))  # -z
	quad(p[4], p[5], p[7], p[6], col.darkened(0.15))  # +z

## Cylinder along axis (unit), centre c.
func cyl(c: Vector3, axis: Vector3, r: float, half: float, col: Color, seg := 8, caps := true) -> void:
	var u = axis.cross(Vector3.UP if abs(axis.y) < 0.9 else Vector3.RIGHT).normalized()
	var v = axis.cross(u)
	for i in seg:
		var a0 = TAU * i / seg; var a1 = TAU * (i + 1) / seg
		var d0 = (u * cos(a0) + v * sin(a0)) * r; var d1 = (u * cos(a1) + v * sin(a1)) * r
		quad(c - axis * half + d0, c - axis * half + d1, c + axis * half + d1, c + axis * half + d0, col)
		if caps:
			tri(c + axis * half, c + axis * half + d0, c + axis * half + d1, col.lightened(0.1))
			tri(c - axis * half, c - axis * half + d1, c - axis * half + d0, col.lightened(0.1))

func cone(base: Vector3, r: float, h: float, col: Color, seg := 7) -> void:
	for i in seg:
		var a0 = TAU * i / seg; var a1 = TAU * (i + 1) / seg
		tri(base + Vector3(cos(a0), 0, sin(a0)) * r, base + Vector3(cos(a1), 0, sin(a1)) * r, base + Vector3(0, h, 0), col)

## Low sphere (rings x seg), squashed by scale.
func ball(c: Vector3, r: Vector3, col: Color, rings := 5, seg := 8) -> void:
	for i in rings:
		var t0 = PI * i / rings; var t1 = PI * (i + 1) / rings
		for j in seg:
			var a0 = TAU * j / seg; var a1 = TAU * (j + 1) / seg
			var p00 = c + Vector3(sin(t0) * cos(a0) * r.x, cos(t0) * r.y, sin(t0) * sin(a0) * r.z)
			var p01 = c + Vector3(sin(t0) * cos(a1) * r.x, cos(t0) * r.y, sin(t0) * sin(a1) * r.z)
			var p10 = c + Vector3(sin(t1) * cos(a0) * r.x, cos(t1) * r.y, sin(t1) * sin(a0) * r.z)
			var p11 = c + Vector3(sin(t1) * cos(a1) * r.x, cos(t1) * r.y, sin(t1) * sin(a1) * r.z)
			var nrm = (p00 + p11) / 2 - c
			var cc = lit(col, nrm)
			for v in [p00, p01, p11, p00, p11, p10]:
				st.add_color(cc); st.add_vertex(v)

# ------------------------------------------------------------------ the kart (faces -Z)
func kart(col: Color, mat: Material) -> ArrayMesh:
	begin()
	var dark = Color("1f2937")
	box(Vector3(0, 0.38, 0.1), Vector3(0.78, 0.16, 1.25), col)                    # floor pan
	box(Vector3(0, 0.55, -0.95), Vector3(0.55, 0.16, 0.4), col.lightened(0.15))  # nose
	box(Vector3(0, 0.42, -1.45), Vector3(0.95, 0.07, 0.18), dark)                # front bumper
	box(Vector3(0.82, 0.5, 0.15), Vector3(0.16, 0.2, 0.75), col.darkened(0.15))  # side pods
	box(Vector3(-0.82, 0.5, 0.15), Vector3(0.16, 0.2, 0.75), col.darkened(0.15))
	box(Vector3(0, 0.7, 1.05), Vector3(0.45, 0.25, 0.3), Color("94a3b8"))          # engine
	cyl(Vector3(0.25, 0.75, 1.42), Vector3(0, 0, 1), 0.1, 0.12, Color("e5e7eb"), 6)  # exhausts
	cyl(Vector3(-0.25, 0.75, 1.42), Vector3(0, 0, 1), 0.1, 0.12, Color("e5e7eb"), 6)
	box(Vector3(0, 1.15, 1.35), Vector3(0.85, 0.05, 0.22), col.darkened(0.2))      # spoiler
	box(Vector3(0.6, 0.95, 1.35), Vector3(0.05, 0.2, 0.15), dark)
	box(Vector3(-0.6, 0.95, 1.35), Vector3(0.05, 0.2, 0.15), dark)
	for wx in [-0.95, 0.95]:
		for wz in [-1.0, 0.95]:
			var r = 0.4 if wz < 0 else 0.46
			cyl(Vector3(wx, r, wz), Vector3.RIGHT, r, 0.2, Color("111827"), 8)
			cyl(Vector3(wx + sign(wx) * 0.21, r, wz), Vector3.RIGHT, r * 0.5, 0.02, Color("e5e7eb"), 6, true)
	cyl(Vector3(0, 0.95, -0.45), Vector3(0, 0.6, 0.8).normalized(), 0.22, 0.03, dark, 8)   # steering wheel
	# the driver: a Tahoe buddy
	ball(Vector3(0, 1.25, 0.15), Vector3(0.62, 0.6, 0.58), col.lightened(0.25), 5, 9)
	ball(Vector3(-0.22, 1.42, -0.36), Vector3(0.15, 0.19, 0.08), Color.white, 3, 6)
	ball(Vector3(0.22, 1.42, -0.36), Vector3(0.15, 0.19, 0.08), Color.white, 3, 6)
	ball(Vector3(-0.22, 1.4, -0.43), Vector3(0.07, 0.1, 0.04), Color("0b1220"), 3, 5)
	ball(Vector3(0.22, 1.4, -0.43), Vector3(0.07, 0.1, 0.04), Color("0b1220"), 3, 5)
	ball(Vector3(-0.42, 1.22, -0.25), Vector3(0.09, 0.05, 0.04), Color("f9a8d4"), 2, 5)
	ball(Vector3(0.42, 1.22, -0.25), Vector3(0.09, 0.05, 0.04), Color("f9a8d4"), 2, 5)
	return commit(mat)

func shadow(mat: Material) -> ArrayMesh:
	begin()
	for i in 10:
		var a0 = TAU * i / 10; var a1 = TAU * (i + 1) / 10
		tri(Vector3.ZERO, Vector3(cos(a0) * 1.25, 0, sin(a0) * 1.7), Vector3(cos(a1) * 1.25, 0, sin(a1) * 1.7), Color(0.05, 0.05, 0.08), false)
	return commit(mat)

func item_box(mat: Material) -> ArrayMesh:
	begin()
	var cols = [Color("f43f5e"), Color("facc15"), Color("22c55e"), Color("38bdf8"), Color("a855f7"), Color("fb923c")]
	var h = 0.75
	var faces = [[Vector3(0, h, 0), Vector3.UP], [Vector3(0, -h, 0), Vector3.DOWN], [Vector3(h, 0, 0), Vector3.RIGHT],
		[Vector3(-h, 0, 0), Vector3.LEFT], [Vector3(0, 0, h), Vector3.BACK], [Vector3(0, 0, -h), Vector3.FORWARD]]
	for k in 6:
		var c = faces[k][0]; var nrm = faces[k][1]
		var u = nrm.cross(Vector3.UP if abs(nrm.y) < 0.9 else Vector3.RIGHT).normalized() * h
		var v = nrm.cross(u).normalized() * h
		quad(c - u - v, c + u - v, c + u + v, c - u + v, cols[k], false)
		# a ribbon cross on each face: the Tahoe gift box
		quad(c * 1.01 - u * 0.18 - v, c * 1.01 + u * 0.18 - v, c * 1.01 + u * 0.18 + v, c * 1.01 - u * 0.18 + v, Color.white, false)
		quad(c * 1.01 - u - v * 0.18, c * 1.01 + u - v * 0.18, c * 1.01 + u + v * 0.18, c * 1.01 - u + v * 0.18, Color.white, false)
	return commit(mat)

func coin(mat: Material) -> ArrayMesh:
	begin()
	cyl(Vector3.ZERO, Vector3.FORWARD, 0.55, 0.08, Color("facc15"), 10)
	cyl(Vector3.ZERO, Vector3.FORWARD, 0.3, 0.1, Color("fde68a"), 8)
	return commit(mat)

func banana(mat: Material) -> ArrayMesh:
	begin()
	for i in 5:
		var a = -0.9 + i * 0.36
		var c = Vector3(sin(a) * 0.6, 0.35 + cos(a) * 0.35 - 0.3, 0)
		box(c, Vector3(0.18, 0.13, 0.16), Color("fde047"), Basis(Vector3.FORWARD, -a))
	box(Vector3(0.62, 0.35, 0), Vector3(0.07, 0.07, 0.07), Color("78350f"))
	return commit(mat)

func bounce_ball(mat: Material) -> ArrayMesh:
	begin()
	ball(Vector3(0, 0.6, 0), Vector3(0.6, 0.6, 0.6), Color("22c55e"), 5, 8)
	ball(Vector3(0, 0.6, 0), Vector3(0.62, 0.12, 0.62), Color.white, 2, 8)
	return commit(mat)

func rocket(mat: Material) -> ArrayMesh:
	begin()
	cyl(Vector3(0, 0.6, 0), Vector3.FORWARD, 0.3, 0.6, Color("ef4444"), 8)
	var tip = Vector3(0, 0.6, -0.6)
	for i in 8:
		var a0 = TAU * i / 8; var a1 = TAU * (i + 1) / 8
		tri(tip + Vector3(cos(a0), sin(a0), 0) * 0.3, tip + Vector3(cos(a1), sin(a1), 0) * 0.3, tip + Vector3(0, 0, -0.5), Color("f8fafc"))
	box(Vector3(0, 0.6, 0.5), Vector3(0.55, 0.05, 0.15), Color("1f2937"))
	box(Vector3(0, 0.6, 0.5), Vector3(0.05, 0.55, 0.15), Color("1f2937"))
	return commit(mat)

# ------------------------------------------------------------------ a rally car (faces -Z), for Reli 3D
func rally_car(col: Color, mat: Material) -> ArrayMesh:
	begin()
	var dark = Color("1f2937")
	var glass = Color("1e3a5f")
	box(Vector3(0, 0.62, 0), Vector3(0.95, 0.32, 2.0), col)                          # body
	box(Vector3(0, 0.5, -1.95), Vector3(0.98, 0.22, 0.12), dark)                     # front bumper
	box(Vector3(0, 0.5, 1.95), Vector3(0.98, 0.22, 0.12), dark)                      # rear bumper
	box(Vector3(0, 1.22, 0.25), Vector3(0.82, 0.3, 1.0), col.lightened(0.08))        # cabin
	box(Vector3(0, 1.22, -0.76), Vector3(0.78, 0.26, 0.03), glass, Basis(Vector3.RIGHT, -0.5))   # windscreen
	box(Vector3(0, 1.22, 1.26), Vector3(0.76, 0.24, 0.03), glass, Basis(Vector3.RIGHT, 0.4))     # rear window
	box(Vector3(0.83, 1.24, 0.25), Vector3(0.02, 0.2, 0.85), glass)                  # side windows
	box(Vector3(-0.83, 1.24, 0.25), Vector3(0.02, 0.2, 0.85), glass)
	box(Vector3(0, 1.54, 0.25), Vector3(0.84, 0.03, 1.02), col.darkened(0.15))       # roof
	box(Vector3(0, 1.6, 0.25), Vector3(0.18, 0.06, 0.6), Color.white)                # roof stripe
	box(Vector3(0, 0.96, -1.1), Vector3(0.24, 0.02, 0.8), Color.white)               # bonnet stripe
	box(Vector3(0, 1.1, 1.95), Vector3(0.9, 0.04, 0.22), dark)                       # wing
	box(Vector3(0.96, 0.75, 0.0), Vector3(0.02, 0.22, 0.32), Color.white)            # door number plates
	box(Vector3(-0.96, 0.75, 0.0), Vector3(0.02, 0.22, 0.32), Color.white)
	for sd in [-1, 1]:
		box(Vector3(sd * 0.6, 0.72, -2.02), Vector3(0.2, 0.1, 0.03), Color("fef9c3"))   # headlights
		box(Vector3(sd * 0.3, 1.62, -0.5), Vector3(0.14, 0.09, 0.1), Color("fde047"))   # roof spotlights
	for wx in [-0.92, 0.92]:
		for wz in [-1.25, 1.25]:
			cyl(Vector3(wx, 0.45, wz), Vector3.RIGHT, 0.45, 0.2, Color("111827"), 8)
			cyl(Vector3(wx + sign(wx) * 0.21, 0.45, wz), Vector3.RIGHT, 0.24, 0.02, Color("cbd5e1"), 6)
	# the driver's buddy head, seen through the glass
	ball(Vector3(0, 1.25, 0.15), Vector3(0.36, 0.3, 0.34), col.lightened(0.3), 4, 7)
	return commit(mat)
