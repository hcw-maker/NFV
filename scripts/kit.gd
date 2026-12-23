extends RefCounted
## Small geometry/material toolkit. Everything in the game is modelled in code.

static var _mats := {}

static func mat(color: Color, rough := 0.7, metal := 0.0) -> StandardMaterial3D:
	var key := "m%s%.2f%.2f" % [color.to_html(), rough, metal]
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.roughness = rough
		m.metallic = metal
		_mats[key] = m
	return _mats[key]

static func neon(color: Color, energy := 3.0) -> StandardMaterial3D:
	var key := "n%s%.2f" % [color.to_html(), energy]
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = color * 0.4
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = energy
		_mats[key] = m
	return _mats[key]

static func box(parent: Node3D, size: Vector3, pos: Vector3, material: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.material_override = material
	mi.position = pos
	parent.add_child(mi)
	return mi

static func cyl(parent: Node3D, r_top: float, r_bot: float, h: float, pos: Vector3, material: Material, sides := 16) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = r_top
	c.bottom_radius = r_bot
	c.height = h
	c.radial_segments = sides
	c.rings = 1
	mi.mesh = c
	mi.material_override = material
	mi.position = pos
	parent.add_child(mi)
	return mi

## Adds a flat-shaded triangle whose front face points along `out`.
static func tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, out: Vector3) -> void:
	var n := (c - a).cross(b - a).normalized()
	if n.dot(out) < 0.0:
		var t := b
		b = c
		c = t
		n = -n
	for v: Vector3 in [a, b, c]:
		st.set_normal(n)
		st.add_vertex(v)

static func quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, out: Vector3) -> void:
	tri(st, a, b, c, out)
	tri(st, a, c, d, out)

## Extrudes a side profile (x = z axis, y = height) across `width` on the x axis.
static func prism(profile: PackedVector2Array, width: float, taper := 1.0) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw := width * 0.5
	var lo := INF
	var hi := -INF
	for p in profile:
		lo = minf(lo, p.y)
		hi = maxf(hi, p.y)
	var at := func(p: Vector2, side: float) -> Vector3:
		return Vector3(side * hw * lerpf(1.0, taper, (p.y - lo) / maxf(hi - lo, 0.001)), p.y, p.x)
	var idx := Geometry2D.triangulate_polygon(profile)
	for i in range(0, idx.size(), 3):
		for s: float in [-1.0, 1.0]:
			tri(st, at.call(profile[idx[i]], s), at.call(profile[idx[i + 1]], s), at.call(profile[idx[i + 2]], s), Vector3(s, 0, 0))
	var cw := Geometry2D.is_polygon_clockwise(profile)
	for i in profile.size():
		var p := profile[i]
		var q := profile[(i + 1) % profile.size()]
		var e := q - p
		var n := Vector2(e.y, -e.x) if not cw else Vector2(-e.y, e.x)
		quad(st, at.call(p, -1.0), at.call(p, 1.0), at.call(q, 1.0), at.call(q, -1.0), Vector3(0, n.y, n.x))
	return st.commit()

## Mesh + matching trimesh collision on the world layer.
static func solid_mesh(parent: Node3D, mesh: Mesh, xf: Transform3D, material: Material) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.transform = xf
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = material
	body.add_child(mi)
	var cs := CollisionShape3D.new()
	var shape := mesh.create_trimesh_shape()
	shape.backface_collision = true
	cs.shape = shape
	body.add_child(cs)
	parent.add_child(body)
	return body

static func solid_box(parent: Node3D, size: Vector3, pos: Vector3, material: Material) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = pos
	if material:
		box(body, size, Vector3.ZERO, material)
	var cs := CollisionShape3D.new()
	var s := BoxShape3D.new()
	s.size = size
	cs.shape = s
	body.add_child(cs)
	parent.add_child(body)
	return body
