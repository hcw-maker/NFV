extends Camera3D
var car: RigidBody3D
var _dir := Vector3.FORWARD
var _up := Vector3.UP
var _shake := 0.0
var _dist := 6.5

func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	far = 2500.0
	near = 0.1
	fov = 70.0
	current = true
	snap()

func snap() -> void:
	_dir = -car.global_basis.z
	_up = Vector3.UP

func kick(amount: float) -> void:
	_shake = minf(1.0, _shake + amount)

func _process(dt: float) -> void:
	var xf := car.get_global_transform_interpolated()
	var v := car.linear_velocity
	var want := -xf.basis.z
	var want_up := Vector3.UP
	if car.in_loop:
		want_up = xf.basis.y
	elif car.grounded == 0 and v.length() > 5.0:
		want = Vector3(v.x, v.y * 0.35, v.z).normalized()
	elif v.length() > 8.0 and car.forward_speed() > 0.0:
		want = (want * 0.6 + v.normalized() * 0.4).normalized()
	var k := 1.0 - exp(-dt * (13.0 if car.in_loop else 6.0))
	_dir = _dir.lerp(want, k).normalized() if _dir.dot(want) > -0.98 else want
	_up = _up.lerp(want_up, k).normalized() if _up.dot(want_up) > -0.98 else want_up
	var speed := v.length()
	_dist = lerpf(_dist, 6.0 + speed * 0.045 + (0.8 if car.boosting else 0.0), 1.0 - exp(-dt * 4.0))
	var flat := _dir.slide(_up).normalized()
	var focus := xf.origin + _up * 1.25
	var pos := focus - flat * _dist + _up * 1.15
	var q := PhysicsRayQueryParameters3D.create(focus, pos, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit:
		pos = hit.position + hit.normal * 0.25
	_shake = maxf(0.0, _shake - dt * 1.8)
	var jitter := _shake * _shake * 0.5 + (0.025 if car.boosting else 0.0)
	pos += Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * jitter
	look_at_from_position(pos, focus + flat * 5.0, _up)
	fov = lerpf(fov, 68.0 + clampf(speed / 55.0, 0.0, 1.0) * 24.0 + (6.0 if car.boosting else 0.0), 1.0 - exp(-dt * 4.0))
