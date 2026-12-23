extends Node3D
## Lightweight walking pedestrian; swaps itself for a six-body ragdoll when hit.

const Kit = preload("res://scripts/kit.gd")
const Ragdoll = preload("res://scripts/ragdoll.gd")
const SKINS: Array[Color] = [Color("f2c6a0"), Color("c98d62"), Color("8a5a3b"), Color("5b3a28"), Color("e3ab7d")]
const CLOTHES: Array[Color] = [Color("ff5f8f"), Color("3ad0c5"), Color("ffc04d"), Color("7c5cff"), Color("f7f3ea"), Color("ff7a45"), Color("4d8dff")]

var dir := Vector3.FORWARD
var line_x := 0.0
var speed := 1.4
var panic := 0.0
var phase := 0.0
var parts := {}
var look := {}

func _init() -> void:
	look = outfit(randi())

## The same seed always gives the same person, so an outfit can be sent as one number.
static func outfit(from: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = from
	var hairs: Array[Color] = [Color("2a1a14"), Color("6b3e1f"), Color("e8c56a"), Color("ff4fa3")]
	return {
		"skin": SKINS[rng.randi() % SKINS.size()], "shirt": CLOTHES[rng.randi() % CLOTHES.size()],
		"pants": CLOTHES[rng.randi() % CLOTHES.size()].darkened(0.45), "hair": hairs[rng.randi() % hairs.size()]}

## Is a car close and coming this way, or honking?
static func scared(away: Vector3, threat_vel: Vector3, honk: bool) -> bool:
	var dist := away.length()
	return (honk and dist < 30.0) or (dist < 16.0 and threat_vel.length() > 7.0 and threat_vel.dot(away) > 0.0)

## One walk and one panic for everybody: pedestrians, the player and the other player.
static func pose(p: Dictionary, at: float, amount: float, panicking: bool) -> void:
	var s := sin(at) * amount
	p.leg_l.rotation.x = s
	p.leg_r.rotation.x = -s
	# running for your life involves waving your arms overhead
	p.arm_l.rotation.x = (PI * 0.9 + s * 0.6) if panicking else -s
	p.arm_r.rotation.x = (PI * 0.9 - s * 0.6) if panicking else s
	p.torso.rotation.x = -0.18 if panicking else 0.0

func _ready() -> void:
	parts = build_parts(self, look)
	phase = randf() * TAU
	scale = Vector3.ONE * randf_range(0.92, 1.1)

## Each part is a pivot whose origin is the joint, with the limb hanging below it.
static func build_parts(root: Node3D, l: Dictionary) -> Dictionary:
	var out := {}
	var defs := {
		"torso": Vector3(0, 1.15, 0), "head": Vector3(0, 1.48, 0),
		"arm_l": Vector3(-0.27, 1.42, 0), "arm_r": Vector3(0.27, 1.42, 0),
		"leg_l": Vector3(-0.11, 0.84, 0), "leg_r": Vector3(0.11, 0.84, 0)}
	for k: String in defs:
		var n := Node3D.new()
		n.position = defs[k]
		root.add_child(n)
		out[k] = n
		dress(n, k, l)
	return out

static func dress(n: Node3D, k: String, l: Dictionary) -> void:
	var skin := Kit.mat(l.skin, 0.8)
	match k:
		"torso":
			Kit.box(n, Vector3(0.42, 0.6, 0.25), Vector3.ZERO, Kit.mat(l.shirt, 0.85))
			Kit.box(n, Vector3(0.4, 0.14, 0.26), Vector3(0, -0.3, 0), Kit.mat(l.pants, 0.85))
		"head":
			Kit.box(n, Vector3(0.28, 0.3, 0.28), Vector3(0, 0.17, 0), skin)
			Kit.box(n, Vector3(0.31, 0.12, 0.31), Vector3(0, 0.34, 0.01), Kit.mat(l.hair, 0.9))
			Kit.box(n, Vector3(0.24, 0.07, 0.04), Vector3(0, 0.2, -0.15), Kit.mat(Color("101018"), 0.2))
		"arm_l", "arm_r":
			Kit.box(n, Vector3(0.13, 0.26, 0.15), Vector3(0, -0.11, 0), Kit.mat(l.shirt, 0.85))
			Kit.box(n, Vector3(0.1, 0.36, 0.11), Vector3(0, -0.4, 0), skin)
		_:
			Kit.box(n, Vector3(0.17, 0.44, 0.19), Vector3(0, -0.2, 0), Kit.mat(l.pants, 0.85))
			Kit.box(n, Vector3(0.12, 0.34, 0.13), Vector3(0, -0.56, 0), skin)
			Kit.box(n, Vector3(0.15, 0.1, 0.28), Vector3(0, -0.78, -0.05), Kit.mat(Color("f5f5f5"), 0.6))

func tick(dt: float, threat: Vector3, threat_vel: Vector3, honk: bool) -> void:
	var away := global_position - threat
	away.y = 0.0
	if scared(away, threat_vel, honk):
		if panic <= 0.0:
			dir = Vector3(0, 0, signf(away.z) if away.z != 0.0 else 1.0)
			phase += randf()
		panic = randf_range(2.0, 3.5)
	panic = maxf(0.0, panic - dt)
	var v := 5.0 if panic > 0.0 else speed
	var goal := dir
	if panic > 0.0:
		goal.x = clampf(signf(away.x) * 1.0 + (line_x - global_position.x) * 0.5, -0.35, 0.35)
	else:
		goal.x = clampf((line_x - global_position.x) * 0.4, -0.5, 0.5)
	goal = goal.normalized()
	global_position += goal * v * dt
	rotation.y = lerp_angle(rotation.y, atan2(-goal.x, -goal.z), dt * 9.0)
	phase += dt * (15.0 if panic > 0.0 else 7.0)
	pose(parts, phase, 1.0 if panic > 0.0 else 0.55, panic > 0.0)

func ragdoll(car_vel: Vector3) -> Node3D:
	var r := Ragdoll.new()
	get_parent().add_child(r)
	r.setup(global_transform.orthonormalized(), parts, look, car_vel)
	return r
