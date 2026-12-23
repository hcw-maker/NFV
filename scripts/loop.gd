extends Node3D
## Corkscrew loop: enters at x = -shift/2, exits at x = +shift/2, travelling along local -Z.

const Kit = preload("res://scripts/kit.gd")
var radius := 11.0
var width := 9.0
var shift := 11.0

func _ready() -> void:
	add_to_group("loops")
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var steps := 96
	var hw := width * 0.5
	for i in steps:
		var a := TAU * i / steps
		var b := TAU * (i + 1) / steps
		var pa := track_point(a)
		var pb := track_point(b)
		var w := Vector3(hw, 0, 0)
		var inward := Vector3(0, radius, 0) - Vector3(0, pa.y, pa.z)
		Kit.quad(st, pa - w, pa + w, pb + w, pb - w, inward)
	var track := StandardMaterial3D.new()
	track.albedo_color = Color("2a1f4d")
	track.roughness = 0.3
	track.metallic = 0.4
	track.cull_mode = BaseMaterial3D.CULL_DISABLED
	Kit.solid_mesh(self, st.commit(), Transform3D.IDENTITY, track)
	for side: float in [-1.0, 1.0]:
		var rail := SurfaceTool.new()
		rail.begin(Mesh.PRIMITIVE_TRIANGLES)
		for i in steps:
			var a := TAU * i / steps
			var b := TAU * (i + 1) / steps
			_tube(rail, a, b, side * hw)
		var mi := MeshInstance3D.new()
		mi.mesh = rail.commit()
		mi.material_override = Kit.neon(Color("ff2fa0") if side < 0 else Color("25e2ff"), 3.5)
		add_child(mi)
	# chevrons on the inside of the track
	for i in range(3, 46):
		var a := TAU * i / 48.0
		var p := track_point(a)
		var n := (Vector3(p.x, radius, 0) - p).normalized()
		var m := Kit.box(self, Vector3(2.4, 0.03, 0.22), p + n * 0.04, Kit.neon(Color("ffb347"), 1.6))
		m.basis = Basis(Vector3.RIGHT, n, Vector3.RIGHT.cross(n))

func _tube(st: SurfaceTool, a: float, b: float, off: float) -> void:
	var r := 0.16
	for k in 6:
		var u := TAU * k / 6.0
		var v := TAU * (k + 1) / 6.0
		var pts: Array[Vector3] = []
		for pair: Array in [[a, u], [a, v], [b, v], [b, u]]:
			var p := track_point(pair[0])
			var n := (Vector3(p.x, radius, 0) - p).normalized()
			pts.append(p + Vector3(off, 0, 0) + Vector3.RIGHT * cos(pair[1]) * r + n * (sin(pair[1]) * r + r))
		var c := (track_point(a) + track_point(b)) * 0.5 + Vector3(off, 0, 0)
		var nn := (Vector3(c.x, radius, 0) - c).normalized() * r
		Kit.quad(st, pts[0], pts[1], pts[2], pts[3], (pts[0] + pts[2]) * 0.5 - c - nn)

func track_point(a: float) -> Vector3:
	return Vector3(lerpf(-shift * 0.5, shift * 0.5, a / TAU), radius * (1.0 - cos(a)) + 0.03, -radius * sin(a))

func _angle(local: Vector3) -> float:
	return fposmod(atan2(-local.z, radius - local.y), TAU)

func contains(world: Vector3, speed: float, already: bool) -> bool:
	var p := to_local(world)
	if speed < (6.0 if already else 13.0) or absf(p.x) > shift * 0.5 + width * 0.5 + 0.5:
		return false
	var r := Vector2(p.z, p.y - radius).length()
	return p.y > 1.3 and r > radius - 3.5 and r < radius + 0.5

func guide(world: Vector3, vel: Vector3) -> Vector3:
	var p := to_local(world)
	var a := _angle(p)
	var tangent := Vector3(shift / TAU, radius * sin(a), -radius * cos(a)).normalized()
	var v := global_basis.inverse() * vel
	var s := 1.0 if v.dot(tangent) >= 0.0 else -1.0
	var ex := track_point(a).x - p.x
	return global_basis * (tangent * s + Vector3.RIGHT * clampf(ex * 0.09, -0.3, 0.3))
