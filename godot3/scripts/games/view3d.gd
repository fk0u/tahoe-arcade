extends Reference
## A 3D view for the 2D arena games: their simulation stays in screen pixels, this maps it onto a 3D stage seen by a
## tilted camera. 1 px = S units on the ground (x right, z down the screen). Rendered at 2/3 resolution with the
## Tahoe Kart material (unshaded, vertex colours, light baked in), so it costs the Mali GPU about what Kart does.

const KBuild = preload("res://scripts/games/kart/build.gd")
const S = 0.025

var box: ViewportContainer
var vp: Viewport
var cam: Camera
var root = Spatial.new()
var mat
var origin = Vector2(960, 540)   # the screen point that becomes the 3D origin
var meshes = {}

func _init(host: Node, sky: Color, centre := Vector2(960, 540)) -> void:
	origin = centre
	mat = KBuild.material()
	box = ViewportContainer.new()
	box.show_behind_parent = true
	box.rect_scale = Vector2(1.5, 1.5)
	vp = Viewport.new()
	vp.size = Vector2(1280, 720)
	box.rect_size = vp.size
	vp.world = World.new()
	vp.usage = Viewport.USAGE_3D_NO_EFFECTS
	vp.msaa = Viewport.MSAA_DISABLED
	vp.hdr = false
	vp.shadow_atlas_size = 0
	box.add_child(vp)
	vp.add_child(root)
	cam = Camera.new()
	cam.fov = 46.0
	cam.near = 0.5
	cam.far = 260.0
	vp.add_child(cam)
	cam.current = true
	var env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = sky
	vp.world.environment = env
	host.add_child(box)
	host.move_child(box, 0)
	vp.get_texture().flags = Texture.FLAG_FILTER

func set_sky(c: Color) -> void:
	vp.world.environment.background_color = c

## Camera looking at the origin from the front and above (dist and height in units).
func aim(dist: float, height: float, look_z := 0.0) -> void:
	cam.transform = Transform(Basis(), Vector3(0, height, dist + look_z)).looking_at(Vector3(0, 0, look_z), Vector3.UP)

func p3(p: Vector2, h := 0.0) -> Vector3:
	return Vector3((p.x - origin.x) * S, h, (p.y - origin.y) * S)

func screen(p: Vector3):
	if not cam.is_inside_tree() or cam.is_position_behind(p): return null
	return cam.unproject_position(p) * 1.5

func add(mesh: Mesh) -> MeshInstance:
	var mi = MeshInstance.new()
	mi.mesh = mesh
	root.add_child(mi)
	return mi

func clear() -> void:
	for c in root.get_children(): c.queue_free()

func builder():
	var b = KBuild.new()
	b.begin()
	return b

## A Tahoe buddy (body, eyes, cheeks), radius r, facing -Z, feet at y = 0.
func buddy(col: Color, r: float) -> ArrayMesh:
	var key = "b" + col.to_html(false) + str(r)
	if meshes.has(key): return meshes[key]
	var b = builder()
	b.ball(Vector3(0, r, 0), Vector3(r, r, r * 0.92), col, 6, 10)
	for sx in [-1, 1]:
		b.ball(Vector3(sx * r * 0.36, r * 1.25, -r * 0.8), Vector3(r * 0.24, r * 0.3, r * 0.12), Color.white, 3, 6)
		b.ball(Vector3(sx * r * 0.36, r * 1.22, -r * 0.9), Vector3(r * 0.12, r * 0.16, r * 0.06), Color("0b1220"), 3, 5)
		b.ball(Vector3(sx * r * 0.62, r * 0.95, -r * 0.62), Vector3(r * 0.14, r * 0.08, r * 0.06), Color("f9a8d4"), 2, 5)
		b.ball(Vector3(sx * r * 0.5, r * 0.12, -r * 0.1), Vector3(r * 0.3, r * 0.14, r * 0.42), col.darkened(0.25), 3, 6)   # feet
	meshes[key] = b.commit(mat)
	return meshes[key]

func hand(col: Color, r: float) -> ArrayMesh:
	var key = "h" + col.to_html(false) + str(r)
	if meshes.has(key): return meshes[key]
	var b = builder()
	b.ball(Vector3.ZERO, Vector3(r, r, r), col.lightened(0.12), 4, 7)
	meshes[key] = b.commit(mat)
	return meshes[key]

## A flat shadow disc of radius 1 in the given colour (the ground darkened: no blending needed).
func disc_shadow(col: Color) -> ArrayMesh:
	var key = "s" + col.to_html(false)
	if meshes.has(key): return meshes[key]
	var b = builder()
	for i in 12:
		var a0 = TAU * i / 12; var a1 = TAU * (i + 1) / 12
		b.tri(Vector3.ZERO, Vector3(cos(a0), 0, sin(a0)), Vector3(cos(a1), 0, sin(a1)), col, false)
	meshes[key] = b.commit(mat)
	return meshes[key]

## Places a buddy node: feet at pos (px), facing a 2D direction, with squash, hop and lean.
static func pose(mi: Spatial, at: Vector3, face: Vector2, squash := 1.0, lean := 0.0) -> void:
	var yaw = atan2(-face.x, -face.y) if face.length() > 0.01 else 0.0
	var bas = Basis(Vector3.UP, yaw) * Basis(Vector3.FORWARD, lean)
	bas = bas.scaled(Vector3(squash, 1.0 / squash, squash))
	mi.transform = Transform(bas, at)
