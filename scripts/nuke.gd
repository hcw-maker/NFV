extends Node3D
## One bomb for both games: falls, flashes, then sends out a shock wave. Whoever owns
## the world listens to `wave` and decides what it does to things.

signal burst
signal wave(from: float, to: float)   # the ring just swept this band, in metres
const Kit = preload("res://scripts/kit.gd")
const RATE := 22050
const LIFE := 16.0
var velocity := Vector3.ZERO
var drag := 0.0            # how quickly the parachute kills forward speed
var sink := 50.0           # terminal fall speed
var floor_at := Callable() # (x, z) -> height
var size := 1.0
var wave_speed := 110.0
var reach := 300.0
var mine := true
var age := -1.0            # seconds since it went off, negative while falling
var radius := 0.0
var _bomb: Node3D
var _light: OmniLight3D
var _ring: MeshInstance3D
var _ring_mat: StandardMaterial3D
var _white: ColorRect
var _blobs: MultiMesh
var _blob_mat: StandardMaterial3D
var _seeds: Array[Vector4] = []
var _voice: AudioStreamPlayer
static var _boom: AudioStreamWAV
static var _whistle: AudioStreamWAV

## Builds the sounds once, at load, so the first bomb does not stutter.
static func warm() -> void:
	if _boom:
		return
	_boom = _wav(3.6, true)
	_whistle = _wav(3.0, false)

static func _wav(length: float, boom: bool) -> AudioStreamWAV:
	var n := int(length * RATE)
	var data := PackedByteArray()
	data.resize(n * 2)
	var low := 0.0
	var phase := 0.0
	for i in n:
		var t := i / float(RATE)
		var v := 0.0
		if boom:
			low = lerpf(low, randf_range(-1, 1), 0.05)
			v = low * 5.0 * exp(-t * 0.9) + sin(TAU * 31.0 * t) * exp(-t * 1.6) * 0.7 + randf_range(-1, 1) * exp(-t * 16.0)
			v *= minf(1.0, (length - t) * 2.0)
		else:
			phase += TAU * lerpf(1250.0, 380.0, t / length) / RATE
			v = sin(phase) * 0.35 * minf(1.0, t * 4.0)
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 30000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.data = data
	return w

func _ready() -> void:
	warm()
	_bomb = Node3D.new()
	add_child(_bomb)
	var steel := Kit.mat(Color("4d5547"), 0.45, 0.6)
	var k := 1.6 * size
	Kit.cyl(_bomb, 0.45 * k, 0.45 * k, 2.0 * k, Vector3.ZERO, steel)
	Kit.cyl(_bomb, 0.45 * k, 0.1 * k, 0.7 * k, Vector3(0, -1.35 * k, 0), Kit.neon(Color("ff4055"), 2.0))
	for a in 4:
		var fin := Kit.box(_bomb, Vector3(0.06, 0.8, 1.3) * k, Vector3(0, 1.1 * k, 0), steel)
		fin.rotation.y = a * PI / 4
	if drag > 0.0:
		Kit.cyl(_bomb, 0.3 * k, 1.7 * k, 1.0 * k, Vector3(0, 4.4 * k, 0), Kit.mat(Color("cfc4a4"), 1.0), 12)
	_voice = AudioStreamPlayer.new()
	_voice.stream = _whistle
	_voice.volume_db = -14.0
	add_child(_voice)
	_voice.play()

func _physics_process(dt: float) -> void:
	if age < 0.0:
		var flat := Vector3(velocity.x, 0, velocity.z) * exp(-drag * dt)
		velocity = Vector3(flat.x, maxf(velocity.y - 14.0 * dt, -sink), flat.z)
		position += velocity * dt
		var ground: float = floor_at.call(position.x, position.z)
		if position.y <= ground + 1.0:
			position.y = ground
			_go_off()
		return
	age += dt
	var was := radius
	if was < reach:
		radius = minf(reach, radius + wave_speed * dt)
		wave.emit(was, radius)
	if age > LIFE:
		queue_free()

func _go_off() -> void:
	age = 0.0
	_bomb.queue_free()
	_voice.stream = _boom
	_voice.volume_db = 0.0
	_voice.play()
	_light = OmniLight3D.new()
	_light.light_color = Color("ffb066")
	_light.light_energy = 40.0
	_light.omni_range = 420.0 * size
	_light.position.y = 45.0 * size
	add_child(_light)
	_ring = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.93
	tm.outer_radius = 1.0
	tm.rings = 72
	tm.ring_segments = 8
	_ring.mesh = tm
	_ring_mat = StandardMaterial3D.new()
	_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_ring.material_override = _ring_mat
	add_child(_ring)
	var ball := SphereMesh.new()
	ball.radius = 1.0
	ball.height = 2.0
	ball.radial_segments = 12
	ball.rings = 7
	_blobs = MultiMesh.new()
	_blobs.transform_format = MultiMesh.TRANSFORM_3D
	_blobs.mesh = ball
	_blobs.instance_count = 150
	for i in 150:
		_seeds.append(Vector4(randf(), randf(), randf(), randf_range(0.75, 1.3)))
	_blob_mat = StandardMaterial3D.new()
	_blob_mat.roughness = 1.0
	_blob_mat.emission_enabled = true
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = _blobs
	mi.material_override = _blob_mat
	mi.custom_aabb = AABB(Vector3(-400, -20, -400) * size, Vector3(800, 500, 800) * size)
	mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(mi)
	var layer := CanvasLayer.new()
	layer.layer = 7
	add_child(layer)
	_white = ColorRect.new()
	_white.color = Color(1.0, 0.97, 0.88)
	_white.set_anchors_preset(Control.PRESET_FULL_RECT)
	_white.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_white)
	_animate()
	burst.emit()

func _process(dt: float) -> void:
	if age < 0.0:
		_bomb.rotation.y += dt * 1.5
	else:
		_animate()

func _animate() -> void:
	# one flash that only ever fades: nothing strobes
	_white.modulate.a = clampf(1.0 - age / 1.5, 0.0, 1.0) * 0.95
	_light.light_energy = 40.0 * exp(-age * 0.9)
	var r := maxf(radius, 1.0)
	_ring.scale = Vector3(r, 14.0 * size + r * 0.1, r)
	_ring_mat.albedo_color = Color(1.0, 0.88, 0.72, 0.5 * (1.0 - radius / reach))
	_ring.visible = radius < reach
	var hot := exp(-age * 0.42)
	_blob_mat.albedo_color = Color("4a4038").lerp(Color("ffb35a"), hot)
	_blob_mat.emission = Color("ff6a1e").lerp(Color("ffdf9a"), hot * hot)
	_blob_mat.emission_energy_multiplier = 5.0 * hot * hot + 0.02
	var h := 105.0 * size * (1.0 - exp(-age * 0.5)) + 8.0 * size
	var fade := clampf((LIFE - age) / 4.0, 0.0, 1.0)
	var grow := minf(1.0, age * 3.0 + 0.15)
	for i in 150:
		var s := _seeds[i]
		var a := s.x * TAU
		var at := Vector3.ZERO
		var b := 0.0
		if i < 80:
			# the cap rolls over itself like a smoke ring
			var roll := s.y * TAU + age * 1.1
			var big := h * 0.3 + 4.0 * size
			var tube := h * 0.15 + 3.0 * size
			var out := big * s.z + cos(roll) * tube
			at = Vector3(cos(a) * out, h + sin(roll) * tube * 0.8, sin(a) * out)
			b = tube * 0.85
		elif i < 120:
			var up := fmod(s.y + age * 0.09, 1.0)
			var w := h * (0.05 + 0.05 * absf(up - 0.4))
			at = Vector3(cos(a) * w, up * h, sin(a) * w)
			b = h * 0.085 + 1.5 * size
		else:
			# dust running out along the ground
			var d := (95.0 * (1.0 - exp(-age * 0.7)) * (0.6 + 0.4 * s.y) + 4.0) * size
			at = Vector3(cos(a) * d, 2.0 * size, sin(a) * d)
			b = (5.0 + 5.0 * s.z) * size
		b *= s.w * fade * grow
		_blobs.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * maxf(b, 0.001)), at))
