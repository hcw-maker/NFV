extends Node
## Trick detection, combo multiplier, killstreaks and banking.

signal trick(text: String, points: int, big: bool)
signal banked(points: int, coins: int)
signal busted(lost: int, kept: int)

const WRECK_LOSS := 0.25   # share of the unbanked combo a crash costs
const COMBO_TIME := 4.0
const STREAK_TIME := 4.5
const STREAKS := {2: "DOUBLE BONK", 3: "TRIPLE BONK", 5: "RAMPAGE", 8: "UNHINGED", 12: "PUBLIC MENACE", 20: "ABSOLUTE UNIT"}
var car: RigidBody3D
var total := 0
var coins := 0
var infinite := false   # money cheat, toggled with M
var combo := 0
var mult := 1
var timer := 0.0
var streak := 0
var streak_timer := 0.0
var air := 0.0
var history: Array[String] = []
var _rot := Vector3.ZERO
var _land := 0.0
var _drift := 0.0
var _drift_gap := 0.0
var _loop_top := false
var _loop_ground := 0.0
var _peak := 0.0
var _takeoff_y := 0.0

func add(text: String, points: int, big := false) -> void:
	combo += points
	mult = mini(mult + 1, 25) if combo > points else mult
	timer = COMBO_TIME
	car.boost = minf(1.0, car.boost + points / 3500.0)
	history.append(text)
	trick.emit(text, points, big)

func on_bonk(_pos: Vector3, speed: float) -> void:
	streak += 1
	streak_timer = STREAK_TIME
	add("BONK" if air < 0.3 else "AIR BONK", int((100 + speed * 5.0) * car.stats.ram) * (1 if air < 0.3 else 3))
	if STREAKS.has(streak):
		add(STREAKS[streak], streak * 150, true)

func bust(_force := 0.0) -> void:
	if car.free_play:
		_reset_air()
		return
	if combo > 0:
		var lost := int(combo * mult * WRECK_LOSS)
		var kept := combo * mult - lost
		total += kept
		coins += int(kept / 100.0)
		busted.emit(lost, kept)
	combo = 0
	mult = 1
	streak = 0
	_reset_air()
	_drift = 0.0

func bank() -> void:
	var pts := combo * mult
	var c := int(pts / 100.0)
	total += pts
	coins += c
	combo = 0
	mult = 1
	banked.emit(pts, c)

func _reset_air() -> void:
	air = 0.0
	_rot = Vector3.ZERO
	_land = 0.0
	_loop_top = false

func _physics_process(dt: float) -> void:
	_air(dt)
	_loops(dt)
	_drifting(dt)
	streak_timer -= dt
	if streak_timer <= 0.0:
		streak = 0
	if combo > 0 and air < 0.2 and _drift < 0.3 and not car.in_loop:
		timer -= dt
		if timer <= 0.0:
			bank()

func _air(dt: float) -> void:
	if car.grounded == 0:
		if air == 0.0:
			_rot = Vector3.ZERO
			_takeoff_y = car.global_position.y
			_peak = _takeoff_y
		air += dt
		_land = 0.0
		_peak = maxf(_peak, car.global_position.y)
		_rot += (car.global_basis.inverse() * car.angular_velocity) * dt
	elif air > 0.0 and car.grounded >= 2:
		_land += dt
		if _land > 0.08:
			if air > 0.7 and car.global_basis.y.y > 0.3 and not car.in_loop:
				_landed()
			air = 0.0
			_rot = Vector3.ZERO

func _landed() -> void:
	var slack := deg_to_rad(70)
	var flips := int((absf(_rot.x) + slack) / TAU)
	var spins := int((absf(_rot.y) + slack) / PI)
	var rolls := int((absf(_rot.z) + slack) / TAU)
	if flips > 0:
		add(_times(flips) + ("BACKFLIP" if _rot.x > 0 else "FRONTFLIP"), 900 * flips * flips, flips > 1)
	if rolls > 0:
		add(_times(rolls) + "BARREL ROLL", 800 * rolls * rolls, rolls > 1)
	if spins > 0 and flips == 0 and rolls == 0:
		add("%d SPIN" % (spins * 180), 350 * spins)
	add("AIR %.1fs" % air, int(air * air * 160.0), air > 2.5)

func _times(n: int) -> String:
	return ["", "", "DOUBLE ", "TRIPLE "][n] if n < 4 else "%dx " % n

func _loops(dt: float) -> void:
	if car.in_loop and car.global_basis.y.y < -0.7 and car.grounded > 0:
		_loop_top = true
	if _loop_top and car.grounded >= 3 and car.global_basis.y.y > 0.85:
		_loop_ground += dt
		if _loop_ground > 0.05:
			_loop_top = false
			_loop_ground = 0.0
			add("LOOP THE LOOP", 1500, true)

func _drifting(dt: float) -> void:
	if car.slip > 0.28 and car.grounded >= 3:
		_drift += dt
		_drift_gap = 0.0
	elif _drift > 0.0:
		_drift_gap += dt
		if _drift_gap > 0.25:
			if _drift > 0.8:
				add("DRIFT %.1fs" % _drift, int(_drift * 260.0))
			_drift = 0.0
