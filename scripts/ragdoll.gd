extends Node3D
## Six rigid bodies held together by cone-twist joints.

const Kit = preload("res://scripts/kit.gd")
const SHAPES := {
	"torso": [Vector3(0.42, 0.66, 0.26), Vector3(0, -0.03, 0), 14.0],
	"head": [Vector3(0.3, 0.38, 0.3), Vector3(0, 0.2, 0), 4.0],
	"arm_l": [Vector3(0.13, 0.58, 0.14), Vector3(0, -0.28, 0), 3.0],
	"arm_r": [Vector3(0.13, 0.58, 0.14), Vector3(0, -0.28, 0), 3.0],
	"leg_l": [Vector3(0.16, 0.78, 0.18), Vector3(0, -0.42, 0), 6.0],
	"leg_r": [Vector3(0.16, 0.78, 0.18), Vector3(0, -0.42, 0), 6.0],
}
var bodies := {}
var age := 0.0
var _punt_cool := 0.0

func setup(xf: Transform3D, parts: Dictionary, look: Dictionary, car_vel: Vector3) -> void:
	var npc_script: GDScript = load("res://scripts/npc.gd")
	var dir := car_vel.normalized()
	var side := dir.cross(Vector3.UP) * randf_range(-3.0, 3.0)
	var launch := car_vel * randf_range(0.9, 1.12) + side + Vector3.UP * (3.0 + car_vel.length() * randf_range(0.16, 0.32))
	for k: String in SHAPES:
		var b := RigidBody3D.new()
		b.mass = SHAPES[k][2]
		b.collision_layer = 4
		b.collision_mask = 1 | 4
		b.angular_damp = 1.2
		b.linear_damp = 0.05
		b.gravity_scale = 1.35
		b.continuous_cd = true
		var pm := PhysicsMaterial.new()
		pm.friction = 0.7
		pm.bounce = 0.25
		b.physics_material_override = pm
		var cs := CollisionShape3D.new()
		var s := BoxShape3D.new()
		s.size = SHAPES[k][0]
		cs.shape = s
		cs.position = SHAPES[k][1]
		b.add_child(cs)
		npc_script.dress(b, k, look)
		add_child(b)
		var p: Node3D = parts[k]
		b.global_transform = Transform3D(p.global_basis.orthonormalized(), xf * p.position)
		b.linear_velocity = launch + Vector3(randf(), randf(), randf()) * 2.0 * (-1.0 if k.begins_with("leg") else 1.0)
		b.angular_velocity = Vector3(randf_range(-9, 9), randf_range(-6, 6), randf_range(-9, 9))
		bodies[k] = b
	var torso: RigidBody3D = bodies.torso
	for k: String in ["head", "arm_l", "arm_r", "leg_l", "leg_r"]:
		var limb: RigidBody3D = bodies[k]
		torso.add_collision_exception_with(limb)
		var j := ConeTwistJoint3D.new()
		add_child(j)
		# the joint's X axis is the twist axis, so run it down the limb
		j.global_transform = Transform3D(limb.global_basis * Basis(Vector3.BACK, PI / 2 if k == "head" else -PI / 2), limb.global_position)
		j.set_param(ConeTwistJoint3D.PARAM_SWING_SPAN, deg_to_rad(35 if k == "head" else 85))
		j.set_param(ConeTwistJoint3D.PARAM_TWIST_SPAN, deg_to_rad(35))
		j.node_a = j.get_path_to(torso)
		j.node_b = j.get_path_to(limb)

## Driving over a body boots it away without affecting the car.
func punt(car_vel: Vector3) -> void:
	if age < 0.6 or _punt_cool > 0.0:
		return
	_punt_cool = 0.5
	var kick := car_vel * 0.9 + Vector3.UP * (2.0 + car_vel.length() * 0.2)
	for b: RigidBody3D in bodies.values():
		b.linear_velocity = kick
		b.angular_velocity += Vector3(randf_range(-6, 6), randf_range(-4, 4), randf_range(-6, 6))

func _physics_process(dt: float) -> void:
	age += dt
	_punt_cool -= dt
	if age > 9.0:
		queue_free()
