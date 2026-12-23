extends MultiMeshInstance3D
## The ground war: waves climb out of the trench, cross the mud, and mostly do not make it.
const COUNT := 170
var front: Node3D
var _men: Array[Dictionary] = []
var _tick := 0.0
var _wait := 2.0

func _ready() -> void:
	var st := SurfaceTool.new()
	for part: Array in [[Vector3(0.5, 0.75, 0.3), Vector3(0, 1.15, 0)], [Vector3(0.3, 0.3, 0.3), Vector3(0, 1.7, 0)], [Vector3(0.46, 0.08, 0.46), Vector3(0, 1.86, 0)], [Vector3(0.2, 0.8, 0.22), Vector3(-0.13, 0.4, 0.1)], [Vector3(0.2, 0.8, 0.22), Vector3(0.13, 0.4, -0.1)], [Vector3(0.07, 0.07, 1.3), Vector3(0.2, 1.2, -0.5)]]:
		var b := BoxMesh.new()
		b.size = part[0]
		st.append_from(b, 0, Transform3D(Basis(), part[1]))
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = st.commit()
	mm.instance_count = COUNT
	multimesh = mm
	material_override = preload("res://scripts/kit.gd").mat(Color("3a3524"), 1.0)
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	custom_aabb = AABB(Vector3(-2500, -100, -300), Vector3(5000, 250, 600))
	_muster()

func _muster() -> void:
	_men.clear()
	var x0: float = front.player.position.x if front.player else 0.0
	for i in COUNT:
		_men.append({"x": x0 + randf_range(-320, 320), "z": 142.0 + randf_range(0, 14), "speed": randf_range(3.0, 5.2), "luck": randf_range(15.0, 235.0), "down": 0.0, "face": randf() * TAU})

func shell(at: Vector3, radius: float) -> void:
	for m in _men:
		if m.down == 0.0 and Vector2(m.x - at.x, m.z - at.z).length() < radius:
			m.down = 0.01

func _process(dt: float) -> void:
	_tick += dt
	if _tick < 0.05:
		return
	var step := _tick
	_tick = 0.0
	var alive := 0
	for i in COUNT:
		var m := _men[i]
		if m.down > 0.0:
			m.down = minf(1.0, m.down + step * 3.0)
		elif m.z > -140.0:
			alive += 1
			m.z -= m.speed * step
			if 150.0 - m.z > m.luck:
				m.down = 0.01
		var bob: float = absf(sin(m.z * 1.9)) * 0.14 * (1.0 - m.down)
		var tilt := Basis(Vector3.UP, m.face * m.down) * Basis(Vector3.RIGHT, -PI / 2 * m.down - 0.15 * (1.0 - m.down))
		multimesh.set_instance_transform(i, Transform3D(tilt, Vector3(m.x, front.ground(m.x, m.z) + bob + 0.18 * m.down, m.z)))
	if alive == 0:
		_wait -= step
		if _wait <= 0.0:
			_wait = randf_range(12.0, 20.0)
			_muster()
