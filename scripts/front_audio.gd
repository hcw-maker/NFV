extends Node
## Every sound here is synthesised at load: engine drone, guns, explosions, wind.
const RATE := 22050
var engine: AudioStreamPlayer
var wind: AudioStreamPlayer
var _gun: AudioStreamWAV
var _boom: AudioStreamWAV
var _thud: AudioStreamWAV
var _click: AudioStreamWAV
var _heart: AudioStreamWAV
var _clang: AudioStreamWAV
var _pool: Array[AudioStreamPlayer] = []
var _next := 0

func _ready() -> void:
	engine = _loop(_make(1.0, func(t: float) -> float:
		var v := 0.0
		for k in range(1, 7):
			v += sin(TAU * 38.0 * k * t + k * k) / k
		return v * 0.28 * (0.7 + 0.3 * sin(TAU * 19.0 * t)) + randf_range(-0.05, 0.05)), -11.0)
	var low := [0.0]
	wind = _loop(_make(2.0, func(_t: float) -> float:
		low[0] = lerpf(low[0], randf_range(-1, 1), 0.06)
		return low[0] * 1.6), -26.0)
	_gun = _make(0.13, func(t: float) -> float: return (randf_range(-1, 1) * 0.7 + sin(TAU * 95.0 * t) * 0.6) * exp(-t * 34.0))
	var b := [0.0]
	_boom = _make(1.8, func(t: float) -> float:
		b[0] = lerpf(b[0], randf_range(-1, 1), 0.12)
		return clampf(b[0] * 4.0, -1, 1) * exp(-t * 2.6) + sin(TAU * 42.0 * t) * exp(-t * 5.0) * 0.6)
	_thud = _make(0.09, func(t: float) -> float: return (randf_range(-1, 1) * 0.5 + sin(TAU * 210.0 * t)) * exp(-t * 55.0))
	_click = _make(0.05, func(t: float) -> float: return randf_range(-1, 1) * exp(-t * 120.0))
	_heart = _make(0.45, func(t: float) -> float:
		var u := t - 0.17
		return sin(TAU * 52.0 * t) * exp(-t * 22.0) + (sin(TAU * 46.0 * u) * exp(-u * 24.0) * 0.8 if u > 0.0 else 0.0))
	_clang = _make(0.5, func(t: float) -> float: return (sin(TAU * 640.0 * t) + sin(TAU * 1013.0 * t) * 0.7 + randf_range(-0.6, 0.6) * exp(-t * 30.0)) * exp(-t * 11.0) * 0.5)
	for i in 14:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_pool.append(p)

func _make(length: float, f: Callable) -> AudioStreamWAV:
	var n := int(length * RATE)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		data.encode_s16(i * 2, int(clampf(f.call(i / float(RATE)), -1.0, 1.0) * 30000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.data = data
	return w

func _loop(w: AudioStreamWAV, db: float) -> AudioStreamPlayer:
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_end = w.data.size() / 2
	var p := AudioStreamPlayer.new()
	p.stream = w
	p.volume_db = db
	p.autoplay = true
	add_child(p)
	return p

func play(kind: String, dist := 0.0) -> void:
	var p := _pool[_next]
	_next = (_next + 1) % _pool.size()
	p.stream = {"gun": _gun, "boom": _boom, "thud": _thud, "click": _click, "heart": _heart, "clang": _clang}[kind]
	p.pitch_scale = randf_range(0.88, 1.1)
	p.volume_db = {"gun": -11.0, "boom": -2.0, "thud": -5.0, "click": -8.0, "heart": 0.0, "clang": -7.0}[kind] - dist * 0.035
	p.play()

func fly(throttle: float, speed: float, health: float, running := true) -> void:
	var rough := randf_range(0.75, 1.05) if health < 0.75 else 1.0
	engine.volume_db = -11.0 if running else -60.0
	engine.pitch_scale = clampf((0.55 + throttle * 0.55 + speed * 0.004) * rough, 0.1, 3.0)
	wind.volume_db = lerpf(-34.0, -9.0, clampf(speed / 80.0, 0.0, 1.0))
