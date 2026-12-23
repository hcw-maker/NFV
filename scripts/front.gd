extends Node3D
## 1917. Take off, fly the sortie, come home. Pilots who die stay dead.

signal leave(coins: int)
const Kit = preload("res://scripts/kit.gd")
const Plane3 = preload("res://scripts/biplane.gd")
const Hud = preload("res://scripts/front_hud.gd")
const Sfx = preload("res://scripts/front_audio.gd")
const Infantry = preload("res://scripts/infantry.gd")
const HOME := Vector3(0, 0, 900)
const LIMIT := 1900.0
const FIRST: Array[String] = ["Arthur", "Edwin", "Harold", "Wilfred", "Cecil", "Thomas", "Albert", "Stanley", "Reginald", "George", "Hugh", "Leonard"]
const LAST: Array[String] = ["Ashdown", "Pruett", "Hallam", "Winslade", "Corrigan", "Tarrant", "Mabey", "Oakes", "Fenwick", "Garrow", "Lyle", "Brandreth"]
const HOMES: Array[String] = ["Leeds", "Cork", "Dundee", "Swansea", "Halifax", "Perth", "Norwich", "Dunedin"]
const LETTERS: Array[String] = [
	"Dear Mrs %s, he was a cheerful boy and popular in the mess. He cannot have suffered.",
	"Dear Mr %s, your son did his duty. His trunk and his watch will follow by post.",
	"Dear Mrs %s, I had only known him since Tuesday. I am told he was a fine pianist.",
	"Dear Mr and Mrs %s, we were not able to reach the machine. I am so very sorry.",
	"Dear Miss %s, he spoke of you often. He had your photograph with him."]
const SORTIES: Array[Dictionary] = [
	{"name": "DAWN PATROL", "text": "Two scouts over the wire. Bring them down.", "scouts": 2, "balloons": 0, "ace": false},
	{"name": "THE SAUSAGE RUN", "text": "Burn the observation balloons. Expect flak.", "scouts": 2, "balloons": 2, "ace": false},
	{"name": "THE BLACK MACHINE", "text": "Nobody who met him has come back.", "scouts": 2, "balloons": 0, "ace": true}]

var player: Plane3
var cam: Camera3D
var hud: CanvasLayer
var sfx: Node
var enemies: Array[Plane3] = []
var balloons: Array[Node3D] = []
var bullets: Array[Dictionary] = []
var fallen: Array[String] = []
var pilot := {}
var sortie := 0
var kills := 0
var coins := 0
var pain := 0.0
var versus := false      # 1v1: no AI, no flak, just the other pilot
var net: Node
var rival: Plane3
var _rival_t := 0.0
var oil := 0.0
var infantry: MultiMeshInstance3D
var _debris: Array[Dictionary] = []
var _ground_t := 0.0
var _beat := 0.0
var dead := false
var airborne := false
var going_home := false
var cockpit := false
var bot := {}
const AIM_CONE := 0.6      # radians off the nose the aimbot will still hit
var aimbot := false
var autopilot := false
var _final_leg := false
var _cooling := false
var _hammer_t := 0.0
var _tracers: MultiMesh
var _noise := FastNoiseLite.new()
var _fire_t := 0.0
var _flak_t := 3.0
var _shell_t := 1.0
var _dead_t := 0.0
var _shake := 0.0
var _flight_time := 0.0
var _cam_up := Vector3.UP

func ground(x: float, z: float) -> float:
	var h := _noise.get_noise_2d(x, z) * 34.0
	var flat := smoothstep(170.0, 520.0, Vector2(x, (z - HOME.z) * 0.62).length())
	var wire := lerpf(0.25, 1.0, smoothstep(150.0, 700.0, absf(z)))
	return h * flat * wire

func altitude() -> float:
	return maxf(0.0, player.position.y - ground(player.position.x, player.position.z) - 1.55)

func targets() -> Array[Node3D]:
	var out: Array[Node3D] = []
	if rival and rival.visible and not rival.falling:
		out.append(rival)
	for e in enemies:
		if not e.falling:
			out.append(e)
	out.append_array(balloons)
	return out

func orders() -> String:
	var who := "%s, %d, of %s" % [pilot.name, pilot.age, pilot.home]
	var job := ""
	if versus:
		job = "DUEL: %s is up here with you." % net.rival_name
	elif going_home and sortie >= SORTIES.size():
		job = "It's over. Fly home."
	elif going_home:
		job = "Sortie complete. Land at the aerodrome."
	else:
		job = "%s: %s" % [SORTIES[sortie].name, SORTIES[sortie].text]
	return "%s\n%s\nVictories %d    Pilots lost %d" % [who, job, kills, fallen.size()]

func _ready() -> void:
	process_physics_priority = -1
	_noise.seed = 17
	_noise.frequency = 0.0016
	_noise.fractal_octaves = 3
	_environment()
	_terrain()
	_scenery()
	_clouds()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var bm := BoxMesh.new()
	bm.size = Vector3(0.09, 0.09, 7.0)
	bm.material = Kit.neon(Color("ffb45a"), 6.0)
	mm.mesh = bm
	mm.instance_count = 256
	mm.visible_instance_count = 0
	_tracers = mm
	var ti := MultiMeshInstance3D.new()
	ti.multimesh = mm
	ti.custom_aabb = AABB(Vector3(-3000, -200, -3000), Vector3(6000, 2000, 6000))
	add_child(ti)
	cam = Camera3D.new()
	cam.far = 5000.0
	cam.near = 0.12
	cam.fov = 68.0
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(cam)
	cam.make_current()
	infantry = Infantry.new()
	infantry.front = self
	add_child(infantry)
	sfx = Sfx.new()
	add_child(sfx)
	if versus:
		rival = Plane3.new()
		rival.enemy = true
		rival.visible = false
		rival.position = Vector3(0, -500, 0)
		add_child(rival)
	_new_pilot()
	hud = Hud.new()
	hud.front = self
	add_child(hud)
	if versus:
		hud.card("%s\nagainst\n%s" % [net.my_name, net.rival_name], 0.8)
	else:
		hud.card("THE WESTERN FRONT\nNOVEMBER 1917\n\nThe average new pilot lasts eleven days.\n\n%s\naged %d, of %s" % [pilot.name, pilot.age, pilot.home], 3.6)
	hud.note("SHIFT throttle up   CTRL throttle down\nS pull up   W nose down   A/D roll   Q/E rudder\nSPACE guns   F1 all controls\nG autopilot   T aimbot   R clear a jam", 14.0)

func _new_pilot() -> void:
	pilot = {"name": "2nd Lt. %s %s" % [FIRST.pick_random(), LAST.pick_random()], "age": randi_range(18, 23), "home": HOMES.pick_random()}
	if player:
		player.queue_free()
	player = Plane3.new()
	player.landed = true
	player.position = HOME + Vector3(0, 1.55, 200)
	add_child(player)
	dead = false
	airborne = false
	going_home = versus or sortie >= SORTIES.size()
	if versus:
		# nose to nose across the lines, already flying
		var side := 1.0 if net.hosting else -1.0
		player.landed = false
		player.position = Vector3(randf_range(-150, 150), 260, 620.0 * side)
		player.rotation.y = 0.0 if side > 0.0 else PI
		player.speed = 42.0
		player.throttle = 1.0
		player.reset_physics_interpolation()
		airborne = true
	_flight_time = 0.0
	oil = 0.0
	_cam_up = Vector3.UP
	_clear_enemies()
	bullets.clear()
	_place_camera(1.0)

func _clear_enemies() -> void:
	for e in enemies:
		e.queue_free()
	for b in balloons:
		b.queue_free()
	enemies.clear()
	balloons.clear()

func _launch_sortie() -> void:
	var s := SORTIES[sortie]
	for i in s.scouts + (1 if s.ace else 0):
		var e := Plane3.new()
		e.enemy = true
		e.ace = s.ace and i == 0
		e.max_hp = 95.0 if e.ace else 42.0
		e.hp = e.max_hp
		e.position = Vector3(-220 + i * 190, 230 + i * 25, -520 - i * 60)
		e.rotation.y = PI
		e.speed = 42.0
		e.throttle = 1.0
		e.set_meta("evade", 0.0)
		e.set_meta("burst", randf() * 2.0)
		e.set_meta("jink", 1.0)
		add_child(e)
		enemies.append(e)
	for i in s.balloons:
		var b := Node3D.new()
		var x: float = -190.0 + i * 380.0
		b.position = Vector3(x, 165, -330)
		add_child(b)
		var skin := Kit.mat(Color("8a8264"), 0.9)
		var bag := MeshInstance3D.new()
		var cap := CapsuleMesh.new()
		cap.radius = 6.5
		cap.height = 28.0
		bag.mesh = cap
		bag.material_override = skin
		bag.rotation.x = PI / 2
		b.add_child(bag)
		for a: float in [0.6, -0.6, PI]:
			var fin := Kit.box(b, Vector3(0.5, 7, 6), Vector3(sin(a) * 6.0, cos(a) * 5.0, -13), skin)
			fin.rotation.z = -a
		Kit.box(b, Vector3(1.6, 1.4, 1.6), Vector3(0, -13, 0), Kit.mat(Color("4a3a26"), 0.9))
		var h: float = 165.0 - ground(x, -330)
		Kit.box(b, Vector3(0.08, h - 6.0, 0.08), Vector3(0, -h * 0.5 - 3.0, 0), Kit.mat(Color("2b2b2e"), 0.6))
		b.set_meta("hp", 34.0)
		balloons.append(b)

func _physics_process(dt: float) -> void:
	pain = maxf(0.0, pain - dt * 1.3)
	_shake = maxf(0.0, _shake - dt * 1.6)
	if rival:
		_rival_step(dt)
	if dead:
		_dead_t += dt
		if versus and _dead_t > 3.0:
			next_pilot()
	else:
		_fly_player(dt)
	for i in range(enemies.size() - 1, -1, -1):
		var e := enemies[i]
		if not e.falling:
			_think(e, dt)
		e.step(dt, ground(e.position.x, e.position.z))
		if e.crashed:
			explode(e.position, 1.0, true)
			e.queue_free()
			enemies.remove_at(i)
		elif not dead and not e.falling and not player.landed and e.position.distance_to(player.position) < 4.0:
			_hit_enemy(e, 999.0)
			player.hurt(70.0)
			pain = 1.0
	_move_bullets(dt)
	_flak(dt)
	_ground_fire(dt)
	_move_debris(dt)
	_shelling(dt)
	_check_sortie()

func _rival_step(dt: float) -> void:
	if net.rival_mode() != net.IN_PLANE or net.rival_flags() & 16 == 0:
		rival.visible = false
		return
	var was := rival.falling
	rival.puppet_step(net.rival_xform(), net.rival_velocity(), net.rival_flags(), dt)
	if rival.falling and not was and rival.visible:
		explode(rival.position, 0.5, false)
		_shed(rival)
	_rival_t -= dt
	var shooting: bool = net.rival_flags() & 1 != 0 and rival.visible and not rival.falling
	rival.flash(false)
	if shooting and _rival_t <= 0.0:
		# for show: hits are decided on the shooter's machine
		_rival_t = 0.085
		rival.flash(true)
		bullets.append({"p": rival.muzzle(), "v": -rival.basis.z * 360.0, "t": 1.0, "mine": false, "show": true})
		sfx.play("gun", 60.0 + rival.position.distance_to(player.position))
	if not dead and rival.visible and not rival.falling and not player.landed and rival.position.distance_to(player.position) < 4.0:
		hit_player(70.0)

func _fly_player(dt: float) -> void:
	var p := player
	p.pitch = Input.get_axis("accelerate", "brake")
	p.roll = Input.get_axis("steer_left", "steer_right")
	p.yaw = Input.get_axis("roll_left", "roll_right")
	var lever := Input.get_axis("throttle_down", "boost")
	var trigger := Input.is_action_pressed("handbrake")
	if not bot.is_empty():
		p.pitch = bot.get("pitch", 0.0)
		p.roll = bot.get("roll", 0.0)
		p.yaw = 0.0
		lever = bot.get("lever", 0.0)
		trigger = bot.get("fire", false)
	p.throttle = clampf(p.throttle + lever * dt * 0.8, 0.0, 1.0)
	# a hand on the stick always beats the autopilot
	if autopilot and absf(p.pitch) + absf(p.roll) + absf(p.yaw) + absf(lever) < 0.2:
		var wants_guns := _autopilot(dt)
		trigger = trigger or wants_guns
	p.step(dt, ground(p.position.x, p.position.z))
	if p.position.y > 900.0:
		p.position.y = 900.0
	var out := Vector2(p.position.x, p.position.z)
	if out.length() > LIMIT:
		var back := out.normalized() * LIMIT
		p.position.x = back.x
		p.position.z = back.y
		hud.note("Turn back. There is nothing out there.", 1.5)
	_fire_t -= dt
	p.firing = trigger
	p.flash(false)
	if trigger and _fire_t <= 0.0:
		_fire_t = 0.085
		var was: int = p.jam_left
		if p.try_fire():
			_shoot(p, 0.006)
			p.flash(true)
			sfx.play("gun")
			_shake = maxf(_shake, 0.12)
		elif p.jam_left > was:
			hud.note("Guns jammed! Hammer it loose with R.", 2.5)
			sfx.play("click")
		elif p.jam_left > 0 or p.ammo <= 0:
			sfx.play("click")
	if p.jam_left > 0 and (Input.is_action_just_pressed("reset_car") or bot.get("hammer", false)):
		p.jam_left -= 1
		sfx.play("thud")
		if p.jam_left == 0:
			hud.note("Guns clear.", 1.5)
	if p.engine < 0.75 and not p.landed:
		oil = minf(1.0, oil + dt * 0.05 * (1.0 - p.engine))
	if p.wounds > 0 and not p.falling:
		_beat -= dt
		if _beat <= 0.0:
			_beat = lerpf(0.55, 1.0, p.blood)
			sfx.play("heart")
		if p.blood <= 0.0:
			p.falling = true
			hud.note("So cold up here.", 4.0)
	if not p.landed:
		_flight_time += dt
		if not airborne:
			airborne = true
			if not going_home:
				_launch_sortie()
				hud.note(SORTIES[sortie].name + "\n" + SORTIES[sortie].text, 5.0)
	elif airborne and p.speed < 2.0 and _at_home():
		airborne = false
		p.repair()
		oil = 0.0
		if versus:
			hud.note("Patched, fuelled, rearmed. Back up.", 4.0)
		elif going_home:
			_debrief()
		else:
			# landed mid-fight: patched up, but the job is still waiting
			_clear_enemies()
			hud.note("Patched, fuelled, rearmed. Somebody hosed out the cockpit.\nGet back up there.", 5.0)
	sfx.fly(p.throttle if p.running() else 0.0, p.speed, p.engine, p.running())
	if p.crashed:
		_die()

func _at_home() -> bool:
	return Vector2(player.position.x - HOME.x, player.position.z - HOME.z).length() < 330.0

func _debrief() -> void:
	if sortie >= SORTIES.size():
		hud.note("The war goes on without you.\nPress E to climb out.", 9.0)
		return
	going_home = false
	hud.note("Down in one piece. %d coins earned so far.\nTake off again for %s, or press E to climb out." % [coins, SORTIES[sortie].name], 9.0)

func _check_sortie() -> void:
	if dead or going_home or not airborne or not enemies.is_empty() or not balloons.is_empty():
		return
	sortie += 1
	coins += 100 * sortie
	going_home = true
	hud.note("The sky is empty. Go home.\n+%d coins" % (100 * sortie), 6.0)

func _die() -> void:
	dead = true
	_dead_t = 0.0
	pain = 1.0
	player.visible = false
	sfx.engine.stream_paused = true
	explode(player.position, 1.4, true)
	fallen.append(pilot.name)
	var m := int(_flight_time / 60.0)
	var how := "%d minute%s" % [m, "" if m == 1 else "s"] if m > 0 else "%d seconds" % int(_flight_time)
	if versus:
		net.report_death()
		return
	var letter: String = LETTERS.pick_random() % pilot.name.get_slice(" ", 3)
	letter = letter.replace(". ", ".\n").replace(", he", ",\nhe").replace(", your", ",\nyour").replace(", I", ",\nI").replace(", we", ",\nwe")
	var tw := create_tween()
	tw.tween_interval(2.4)
	tw.tween_callback(func() -> void:
		hud.card("%s\naged %d, of %s\n\nKILLED IN ACTION\nHis war in the air lasted %s.\n\n%s\n\n\nTHE EMPTY CHAIRS\n%s\n\n\nENTER  send the next one\nESC  walk away" % [pilot.name, pilot.age, pilot.home, how, letter, "\n".join(fallen.slice(-6))], 0.0))

func next_pilot() -> void:
	if not dead or _dead_t < 2.6:
		return
	_new_pilot()
	sfx.engine.stream_paused = false
	if versus:
		return
	hud.card("%s\naged %d, of %s\n\nHe has nine hours in his logbook." % [pilot.name, pilot.age, pilot.home], 2.2)

func can_leave() -> bool:
	if versus:
		return false
	return (dead and _dead_t > 2.6) or (player.landed and player.speed < 2.0 and _at_home())

func _process(dt: float) -> void:
	if Input.is_action_just_pressed("aimbot"):
		aimbot = not aimbot
		hud.note("AIMBOT " + ("ON" if aimbot else "OFF"), 2.0)
	if Input.is_action_just_pressed("autopilot"):
		autopilot = not autopilot
		hud.note("AUTOPILOT " + ("ON. Touch the stick to take over." if autopilot else "OFF"), 2.5)
	if Input.is_action_just_pressed("cockpit"):
		cockpit = not cockpit
	if dead and Input.is_action_just_pressed("ui_accept"):
		next_pilot()
	elif not dead and Input.is_action_just_pressed("interact") and can_leave():
		leave.emit(coins)
	_place_camera(dt)
	for b in balloons:
		b.rotation.y = sin(Time.get_ticks_msec() * 0.0003 + b.position.x) * 0.2

func _place_camera(dt: float) -> void:
	var xf := player.get_global_transform_interpolated() if player.is_inside_tree() else player.transform
	if dead:
		cam.global_position = cam.global_position.lerp(player.position + Vector3(20, 16, 34), dt * 0.7)
		cam.look_at(player.position)
		return
	var jit := Vector3(randf_range(-1, 1), randf_range(-1, 1), 0) * (_shake * 0.22 + clampf(player.speed - 55.0, 0.0, 30.0) * 0.0012)
	if cockpit:
		cam.global_transform = Transform3D(xf.basis, xf * (Vector3(0, 0.86, 0.3) + jit * 0.25))
		cam.fov = 76.0
		return
	var k := 1.0 - exp(-dt * 6.0)
	_cam_up = _cam_up.lerp((xf.basis.y + Vector3.UP * 0.55).normalized(), k)
	_cam_up = _cam_up.normalized() if _cam_up.length() > 0.05 else xf.basis.y
	var want := xf.origin + xf.basis.z * 10.5 + _cam_up * 2.9
	var floor_y := ground(want.x, want.z) + 1.0
	want.y = maxf(want.y, floor_y)
	var offset := cam.global_position - xf.origin
	offset = offset.lerp(want - xf.origin, k) if dt < 0.9 else want - xf.origin
	# the player moves at 40+ m/s, so smooth the offset and carry the velocity along
	if dt < 0.9:
		offset += player.velocity * dt * (1.0 - k) * 0.85
	cam.global_position = xf.origin + offset.limit_length(16.0) + xf.basis * jit
	var aim := xf.origin - xf.basis.z * 26.0
	if (aim - cam.global_position).normalized().cross(_cam_up).length() > 0.02:
		cam.look_at(aim, _cam_up)
	cam.fov = lerpf(cam.fov, 64.0 + player.speed * 0.17, clampf(dt * 3.0, 0.0, 1.0))

## Banks and pulls a machine toward `goal`; returns how far off the nose it is.
func steer(e: Plane3, goal: Vector3) -> float:
	var l: Vector3 = e.basis.inverse() * goal.normalized()
	var off := acos(clampf(-l.z, -1.0, 1.0))
	if off > 0.16:
		var err := atan2(l.x, l.y)
		e.roll = clampf(err * 1.4, -1.0, 1.0)
		e.pitch = clampf(off * 1.6, 0.0, 1.0) * clampf(cos(err) + 0.15, 0.0, 1.0)
	else:
		e.pitch = clampf(l.y * 6.0, -1.0, 1.0)
		e.roll = clampf(l.x * 4.0 + e.basis.x.y * 0.6, -1.0, 1.0)
	e.yaw = clampf(l.x * 3.0, -1.0, 1.0)
	return off

# --- autopilot ---------------------------------------------------------------

func _wants_home() -> bool:
	var p := player
	if versus:
		return false
	return going_home or p.hp < 35.0 or p.wounds > 0 or p.leak > 0.0 or p.engine < 0.45 or p.ammo <= 0

## Takes off, hunts, comes home and lands. Returns true when it wants the guns.
func _autopilot(dt: float) -> bool:
	var p := player
	p.yaw = 0.0
	if p.jam_left > 0:
		_hammer_t -= dt
		if _hammer_t <= 0.0:
			_hammer_t = 0.2
			p.jam_left -= 1
	if p.landed:
		p.roll = 0.0
		# finished for good: stay parked. Otherwise roll until airborne.
		var resting := airborne or (going_home and sortie >= SORTIES.size())
		p.throttle = 0.0 if resting else 1.0
		p.pitch = 0.45 if p.speed > 28.0 and not resting else 0.0
		_final_leg = false
		return false
	var above := altitude()
	if _wants_home():
		_fly_home(above)
		return false
	_final_leg = false
	p.throttle = 1.0
	var best: Node3D = null
	for t in targets():
		if best == null or t.position.distance_to(p.position) < best.position.distance_to(p.position):
			best = t
	var goal := Vector3(0, 220, 0) - p.position
	var dist := INF
	if best:
		var tv: Vector3 = best.velocity if "velocity" in best else Vector3.ZERO
		dist = best.position.distance_to(p.position)
		goal = best.position + tv * dist / 360.0 - p.position
		if dist < (75.0 if best in balloons else 38.0):
			goal = p.basis.x * 60.0 - p.basis.z * 40.0 + Vector3.UP * 35.0
	if above < 60.0:
		goal = Vector3(-p.basis.z.x, 0, -p.basis.z.z).normalized() * 40.0 + Vector3.UP * 35.0
	elif p.speed < 27.0:
		goal.y = minf(goal.y, -10.0)
	var off := steer(p, goal)
	if p.heat > 0.75:
		_cooling = true
	elif p.heat < 0.3:
		_cooling = false
	return best != null and not _cooling and dist < 300.0 and off < (AIM_CONE if aimbot else 0.09)

## Out past the end of the strip, turn in, slide down the centreline.
func _fly_home(above: float) -> void:
	var p := player
	var start := Vector3(0, 0, HOME.z + 850.0)
	start.y = ground(start.x, start.z) + 120.0
	if not _final_leg:
		var out := Vector2(p.position.x - start.x, p.position.z - start.z).length()
		_final_leg = out < 140.0
		var goal := start - p.position
		if above < 60.0:
			goal = goal.normalized() * 40.0 + Vector3.UP * 30.0
		steer(p, goal)
		p.throttle = 1.0
		return
	var down := HOME.z + 170.0
	if p.position.z < HOME.z - 60.0:
		_final_leg = false      # too long: go round again
		return
	var ahead := p.position.z - 95.0
	var height := clampf((ahead - down) * 0.13, 0.0, 95.0)
	var floor_y := ground(0.0, ahead)
	if above < 9.0:
		# flare: hold it off and let it settle
		var tilt: float = -p.basis.z.y
		p.pitch = clampf((-0.035 - tilt) * 5.0, -0.5, 0.5)
		p.roll = clampf(p.basis.x.y * 2.0, -1.0, 1.0)
		p.throttle = 0.12
		return
	steer(p, Vector3(-p.position.x, floor_y + height - p.position.y, -95.0))
	p.throttle = clampf((32.0 - p.speed) * 0.25 + 0.35, 0.0, 1.0)

# --- fighting ----------------------------------------------------------------

func _think(e: Plane3, dt: float) -> void:
	var evade: float = maxf(0.0, e.get_meta("evade") - dt)
	e.set_meta("evade", evade)
	var to := player.position - e.position
	var dist := to.length()
	var lead := player.position + player.velocity * dist / 330.0 * 0.85
	var goal := lead - e.position
	if dead or player.landed:
		goal = Vector3(sin(e.position.z * 0.01) * 200.0, 240, -250) - e.position
	elif evade > 0.0:
		var j: float = e.get_meta("jink")
		goal = -e.basis.z * 60.0 + e.basis.x * 70.0 * j + Vector3.UP * 25.0 * sin(evade * 3.0)
	elif dist < 45.0:
		goal = e.basis.x * 60.0 * e.get_meta("jink") - e.basis.z * 40.0 + Vector3.UP * 30.0
	var above: float = e.position.y - ground(e.position.x, e.position.z)
	if above < 55.0:
		goal = Vector3(-e.basis.z.x, 0, -e.basis.z.z).normalized() * 40.0 + Vector3.UP * 45.0
	elif e.speed < 27.0:
		goal.y = minf(goal.y, -10.0)
	var off := steer(e, goal)
	e.throttle = 1.0 if e.ace else 0.86
	var burst: float = e.get_meta("burst") - dt
	if burst < -0.7:
		burst = randf_range(0.8, 1.6) if e.ace else randf_range(1.4, 2.8)
	e.set_meta("burst", burst)
	e.flash(false)
	if burst < 0.0 and off < 0.11 and dist < 260.0 and not dead and not player.landed and evade <= 0.0:
		var tick: float = e.get_meta("tick", 0.0) - dt
		if tick <= 0.0:
			tick = 0.12
			_shoot(e, 0.014 if e.ace else 0.026)
			e.flash(true)
			sfx.play("gun", 90.0 + dist)
		e.set_meta("tick", tick)

## Closest thing to the nose, inside the cone and in range.
func aim_target() -> Node3D:
	var best: Node3D = null
	var best_off := AIM_CONE
	for t in targets():
		var to := t.position - player.position
		var off := to.angle_to(-player.basis.z)
		if to.length() < 420.0 and off < best_off:
			best = t
			best_off = off
	return best

func _lead(t: Node3D) -> Vector3:
	var tv: Vector3 = t.velocity if "velocity" in t else Vector3.ZERO
	var from := player.muzzle()
	var at := t.position
	for i in 3:
		at = t.position + tv * at.distance_to(from) / 360.0
	return (at - from).normalized()

func _shoot(from: Plane3, spread: float) -> void:
	var dir: Vector3 = -from.global_basis.z
	var locked := aim_target() if from == player and aimbot else null
	if locked:
		dir = _lead(locked)
		spread = 0.002
	elif from == player:
		# slight help: rounds bend toward a target already inside the ring sight
		for t in targets():
			var to: Vector3 = t.position - from.position
			var tv: Vector3 = t.velocity if "velocity" in t else Vector3.ZERO
			var lead := (to + tv * to.length() / 360.0).normalized()
			if to.length() < 320.0 and lead.dot(dir) > cos(0.075):
				dir = dir.slerp(lead, 0.65)
				break
	dir = (dir + Vector3(randfn(0, spread), randfn(0, spread), randfn(0, spread))).normalized()
	bullets.append({"p": from.muzzle(), "v": dir * 360.0, "t": 1.0, "mine": from == player})
	if bullets.size() > 250:
		bullets.pop_front()

func _segment_dist(a: Vector3, b: Vector3, c: Vector3) -> float:
	return Geometry3D.get_closest_point_to_segment(c, a, b).distance_to(c)

func _move_bullets(dt: float) -> void:
	for i in range(bullets.size() - 1, -1, -1):
		var b := bullets[i]
		var a: Vector3 = b.p
		b.p += b.v * dt
		b.t -= dt
		var gone: bool = b.t <= 0.0 or b.p.y < ground(b.p.x, b.p.z)
		if b.mine:
			if rival and rival.visible and not rival.falling and _segment_dist(a, b.p, rival.position) < 2.8:
				gone = true
				sfx.play("thud", 40.0)
				net.send_hit()
			for e in enemies:
				if not e.falling and _segment_dist(a, b.p, e.position) < 2.5:
					gone = true
					sfx.play("thud", 60.0)
					_hit_enemy(e, 5.0)
					break
			for t in balloons:
				if _segment_dist(a, b.p, t.position) < 8.0:
					gone = true
					t.set_meta("hp", t.get_meta("hp") - 2.0)
					if t.get_meta("hp") <= 0.0:
						balloons.erase(t)
						explode(t.position, 2.6, false)
						t.queue_free()
						kills += 1
						coins += 40
						hud.note("Balloon burning.  +40 coins", 3.0)
					break
		elif not b.has("show") and not dead and not player.landed and _segment_dist(a, b.p, player.position) < 2.0:
			gone = true
			hit_player(4.0)
		if gone:
			bullets.remove_at(i)
	_tracers.visible_instance_count = bullets.size()
	for i in bullets.size():
		var v: Vector3 = bullets[i].v
		var up := Vector3.RIGHT if absf(v.normalized().y) > 0.98 else Vector3.UP
		_tracers.set_instance_transform(i, Transform3D(Basis.looking_at(v, up), bullets[i].p))

func _hit_enemy(e: Plane3, dmg: float) -> void:
	if e.get_meta("evade") <= 0.0 and randf() < 0.3:
		e.set_meta("evade", randf_range(1.2, 2.4))
		e.set_meta("jink", [-1.0, 1.0].pick_random())
	if e.hurt(dmg):
		var pay := 150 if e.ace else 50
		kills += 1
		coins += pay
		explode(e.position, 0.5, false)
		_shed(e)
		hud.note(("The black machine is falling." if e.ace else ["He's burning.", "Down he goes.", "He never saw you.", "Somebody's son."].pick_random()) + "  +%d coins" % pay, 3.5)

func hit_player(dmg: float) -> void:
	pain = minf(1.0, pain + dmg * 0.09)
	_shake = minf(1.0, _shake + 0.3)
	sfx.play("thud")
	player.pock()
	if player.hurt(dmg):
		hud.note("You're on fire.", 4.0)
		_shed(player)
		return
	_break_something(randf())

## Every hit goes through something. Often it is only canvas.
func _break_something(r: float) -> void:
	var p := player
	if r < 0.13:
		p.engine = maxf(0.0, p.engine - randf_range(0.2, 0.4))
		oil = minf(1.0, oil + 0.3)
		sfx.play("clang")
		hud.note("Engine's hit. Oil everywhere." if p.running() else "The engine has seized. Get her down.", 3.5)
	elif r < 0.23:
		p.leak = minf(0.03, p.leak + 0.008)
		sfx.play("clang")
		hud.note("You can smell petrol.", 3.5)
	elif r < 0.33:
		p.cables = maxf(0.45, p.cables - 0.18)
		hud.note("The stick has gone slack.", 3.5)
	elif r < 0.42:
		p.wounds += 1
		pain = 1.0
		hud.note(["You're hit. Your glove is full of blood.", "Your leg won't answer.", "It doesn't hurt yet."].pick_random(), 4.0)

## Torn canvas and splintered struts come away from a dying machine.
func _shed(e: Plane3) -> void:
	for i in 9:
		var bit := Kit.box(self, Vector3(randf_range(0.3, 1.7), 0.05, randf_range(0.1, 0.8)), e.position + e.basis.x * randf_range(-4, 4), Kit.mat(Color("5a3d25") if i % 3 == 0 else Color("6b6044"), 1.0))
		_debris.append({"n": bit, "v": e.velocity * randf_range(0.3, 0.8) + Vector3(randfn(0, 6), randfn(2, 4), randfn(0, 6)), "s": Vector3(randfn(0, 6), randfn(0, 6), randfn(0, 6)), "t": 9.0})

func _move_debris(dt: float) -> void:
	for i in range(_debris.size() - 1, -1, -1):
		var d := _debris[i]
		d.t -= dt
		d.v = d.v * (1.0 - dt * 0.9) + Vector3.DOWN * 8.0 * dt
		d.n.position += d.v * dt
		d.n.rotation += d.s * dt
		if d.t <= 0.0 or d.n.position.y < ground(d.n.position.x, d.n.position.z):
			d.n.queue_free()
			_debris.remove_at(i)

## Come down low over their trenches and the machine guns find you.
func _ground_fire(dt: float) -> void:
	if versus or dead or player.landed or player.position.z > 40.0 or player.position.z < -420.0 or altitude() > 95.0:
		return
	_ground_t -= dt
	if _ground_t > 0.0:
		return
	_ground_t = 0.1 if fmod(Time.get_ticks_msec() * 0.001, 2.4) < 1.1 else 0.3
	var nest_x := roundf(player.position.x / 120.0) * 120.0 + 35.0
	var from := Vector3(nest_x, ground(nest_x, -150) + 1.6, -150)
	var to := player.position + player.velocity * from.distance_to(player.position) / 360.0 - from
	var dir := (to.normalized() + Vector3(randfn(0, 0.03), randfn(0, 0.03), randfn(0, 0.03))).normalized()
	bullets.append({"p": from, "v": dir * 360.0, "t": 1.0, "mine": false})
	sfx.play("gun", 120.0 + to.length())

func _flak(dt: float) -> void:
	if versus or dead or player.landed or player.position.z > -60.0 or altitude() < 45.0:
		return
	_flak_t -= dt
	if _flak_t > 0.0:
		return
	_flak_t = randf_range(0.7, 1.7)
	var at := player.position + player.velocity * 0.7 + Vector3(randfn(0, 26), randfn(0, 20), randfn(0, 26))
	burst(at)
	var d := at.distance_to(player.position)
	if d < 17.0:
		hit_player(9.0)
	_shake = minf(1.0, _shake + clampf(1.0 - d / 70.0, 0.0, 0.6))

func burst(at: Vector3) -> void:
	_once(at, Color(0.05, 0.045, 0.045, 0.85), 14, 3.0, 3.0, 9.0, 3.0)
	_once(at, Color(1.0, 0.55, 0.2, 1.0), 6, 0.18, 5.0, 1.0, 1.0, true)
	sfx.play("boom", 130.0 + at.distance_to(player.position))

func explode(at: Vector3, size: float, dirt: bool) -> void:
	_once(at, Color(1.0, 0.5, 0.14, 1.0), 26, 0.8, 5.0 * size, 9.0 * size, 9.0 * size, true)
	_once(at, Color(0.06, 0.055, 0.05, 0.8), 34, 7.0, 4.0 * size, 17.0 * size, 7.0 * size)
	if dirt:
		_once(at, Color(0.14, 0.1, 0.07, 0.95), 26, 1.7, 2.5 * size, 5.0 * size, 22.0 * size, false, -16.0)
	var d := at.distance_to(player.position)
	sfx.play("boom", d * 0.7)
	_shake = minf(1.0, _shake + clampf(1.0 - d / 160.0, 0.0, 0.7))

func _once(at: Vector3, c: Color, n: int, life: float, s0: float, s1: float, vel: float, glow := false, gravity := 1.0) -> void:
	var p := Plane3.puff(self, at, c, n, life, s0, s1, glow)
	p.one_shot = true
	p.explosiveness = 0.92
	var pm: ParticleProcessMaterial = p.process_material
	pm.spread = 75.0 if gravity > 0.0 else 28.0
	pm.initial_velocity_min = vel * 0.2
	pm.initial_velocity_max = vel
	pm.damping_min = vel * 0.3
	pm.damping_max = vel * 0.5
	pm.gravity = Vector3(0.6, gravity, 0)
	p.emitting = true
	p.finished.connect(p.queue_free)

## Background artillery keeps falling whether you are there or not.
func _shelling(dt: float) -> void:
	_shell_t -= dt
	if _shell_t > 0.0:
		return
	_shell_t = randf_range(0.5, 2.2)
	var x := player.position.x + randf_range(-500, 500)
	var z := randf_range(-190, 190)
	var at := Vector3(x, ground(x, z), z)
	explode(at, randf_range(0.8, 1.5), true)
	infantry.shell(at, 13.0)

# --- the place ---------------------------------------------------------------

func _environment() -> void:
	var env := Environment.new()
	var sky := Sky.new()
	var sm := ShaderMaterial.new()
	sm.shader = preload("res://shaders/grim_sky.gdshader")
	sky.sky_material = sm
	sky.process_mode = Sky.PROCESS_MODE_QUALITY
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.8
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 0.78
	env.glow_enabled = true
	env.glow_hdr_threshold = 1.3
	env.glow_intensity = 0.5
	env.ssao_enabled = true
	env.fog_enabled = true
	env.fog_light_color = Color("6b6458")
	env.fog_density = 0.00075
	env.fog_sky_affect = 0.12
	env.fog_height = 10.0
	env.fog_height_density = 0.006
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	add_child(sun)
	sun.look_at_from_position(Vector3(-60, 48, -70), Vector3.ZERO)
	sun.light_color = Color("e8d3b0")
	sun.light_energy = 1.25
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 380.0

func _terrain() -> void:
	var n := 190
	var size := 5200.0
	var cell := size / n
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var idx := PackedInt32Array()
	for j in n + 1:
		for i in n + 1:
			var x := i * cell - size * 0.5
			var z := j * cell - size * 0.5
			var h := ground(x, z)
			verts.append(Vector3(x, h, z))
			norms.append(Vector3(h - ground(x + 8, z), 8, h - ground(x, z + 8)).normalized())
	for j in n:
		for i in n:
			var a := j * (n + 1) + i
			idx.append_array(PackedInt32Array([a, a + 1, a + n + 1, a + 1, a + n + 2, a + n + 1]))
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/mud.gdshader")
	mi.material_override = m
	add_child(mi)

func _scatter(mesh: Mesh, material: Material, xfs: Array[Transform3D]) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xfs.size()
	for i in xfs.size():
		mm.set_instance_transform(i, xfs[i])
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = material
	add_child(mi)

func _box_mesh(s: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = s
	return b

func _scenery() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1917
	var char_wood := Kit.mat(Color("1e1915"), 0.95)
	var trunks: Array[Transform3D] = []
	var stubs: Array[Transform3D] = []
	for i in 900:
		var x := rng.randf_range(-1500, 1500)
		var z := rng.randf_range(-420, 420)
		var lean := Basis(Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized(), rng.randf_range(0, 0.35))
		var s := rng.randf_range(0.5, 1.5)
		var at := Vector3(x, ground(x, z), z)
		trunks.append(Transform3D(lean.scaled(Vector3(s, s, s)), at + lean.y * 3.0 * s))
		stubs.append(Transform3D(lean * Basis(Vector3.BACK, rng.randf_range(0.6, 1.1)) * Basis.from_scale(Vector3(0.4, 0.35, 0.4) * s), at + lean.y * 4.6 * s))
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.1
	trunk.bottom_radius = 0.34
	trunk.height = 6.5
	trunk.radial_segments = 6
	_scatter(trunk, char_wood, trunks)
	_scatter(trunk, char_wood, stubs)
	var posts: Array[Transform3D] = []
	for line: float in [95.0, 112.0, -95.0, -112.0]:
		for i in 420:
			var x := -1450.0 + i * 7.0
			var z := line + sin(x * 0.05) * 6.0
			posts.append(Transform3D(Basis(Vector3.BACK, rng.randf_range(-0.4, 0.4)), Vector3(x, ground(x, z) + 0.7, z)))
	_scatter(_box_mesh(Vector3(0.12, 1.6, 0.12)), char_wood, posts)
	var wires: Array[Transform3D] = []
	for t in posts:
		for y: float in [-0.2, 0.4]:
			wires.append(Transform3D(Basis(Vector3.BACK, rng.randf_range(-0.08, 0.08)), t.origin + Vector3(3.5, y, 0)))
	_scatter(_box_mesh(Vector3(7.2, 0.04, 0.04)), Kit.mat(Color("3b342c"), 0.8, 0.4), wires)
	# live trees behind the lines
	var crowns: Array[Transform3D] = []
	var stems: Array[Transform3D] = []
	for i in 1100:
		var x := rng.randf_range(-1900, 1900)
		var z := rng.randf_range(560, 2000) * (1.0 if rng.randf() < 0.6 else -1.0)
		if absf(x) < 95.0 and z > 480.0 and z < 1500.0:
			continue
		var s := rng.randf_range(0.8, 1.7)
		var g := ground(x, z)
		crowns.append(Transform3D(Basis.from_scale(Vector3(s, s * rng.randf_range(1.2, 2.2), s)), Vector3(x, g + 7.0 * s, z)))
		stems.append(Transform3D(Basis.from_scale(Vector3(s, s, s)), Vector3(x, g + 2.6 * s, z)))
	var ball := SphereMesh.new()
	ball.radius = 2.6
	ball.height = 5.2
	ball.radial_segments = 7
	ball.rings = 4
	_scatter(ball, Kit.mat(Color("373a21"), 1.0), crowns)
	_scatter(trunk, char_wood, stems)
	# a village that used to be one
	var brick := Kit.mat(Color("5d4336"), 0.95)
	var stone := Kit.mat(Color("6b6457"), 0.95)
	for i in 34:
		var c := Vector3(330 + rng.randf_range(-120, 120), 0, 330 + rng.randf_range(-90, 90))
		c.y = ground(c.x, c.z)
		var yaw := rng.randf() * TAU
		var house := Node3D.new()
		house.position = c
		house.rotation.y = yaw
		add_child(house)
		for w: Array in [[Vector3(9, 0, 0.5), Vector3(0, 0, 3.5)], [Vector3(9, 0, 0.5), Vector3(0, 0, -3.5)], [Vector3(0.5, 0, 7), Vector3(4.4, 0, 0)], [Vector3(0.5, 0, 7), Vector3(-4.4, 0, 0)]]:
			if rng.randf() < 0.22:
				continue
			var h := rng.randf_range(1.2, 6.5)
			Kit.box(house, w[0] + Vector3.UP * h, w[1] + Vector3.UP * h * 0.5, brick if i % 3 else stone)
	var tower := Vector3(330, ground(330, 330), 330)
	Kit.box(self, Vector3(5, 17, 5), tower + Vector3.UP * 8.5, stone)
	Kit.box(self, Vector3(5, 8, 2), tower + Vector3(0, 20, 1.5), stone)
	# columns of smoke on the horizon
	for i in 9:
		var x := -1200.0 + i * 300.0
		var z := rng.randf_range(-380, 260)
		var p := Plane3.puff(self, Vector3(x, ground(x, z), z), Color(0.07, 0.065, 0.06, 0.6), 46, 15.0, 7.0, 42.0)
		var pm: ParticleProcessMaterial = p.process_material
		pm.spread = 8.0
		pm.initial_velocity_min = 7.0
		pm.initial_velocity_max = 10.0
		pm.gravity = Vector3(0.9, 0, 0)
		p.preprocess = 14.0
		p.emitting = true
	# aerodrome: canvas hangars, huts and parked machines
	var canvas := Kit.mat(Color("7d745a"), 0.95)
	for i in 4:
		var hangar := MeshInstance3D.new()
		hangar.mesh = Kit.prism(PackedVector2Array([Vector2(-8, 0), Vector2(-7, 4), Vector2(0, 8), Vector2(7, 4), Vector2(8, 0)]), 18)
		hangar.material_override = canvas
		hangar.position = Vector3(56, 0, 800 + i * 34)
		add_child(hangar)
		Kit.box(self, Vector3(0.2, 4.6, 9), Vector3(46.9, 2.3, 800 + i * 34), Kit.mat(Color("14110e"), 1.0))
	for i in 4:
		Kit.box(self, Vector3(6, 3, 11), Vector3(-52, 1.5, 830 + i * 22), Kit.mat(Color("4b3b2a"), 0.95))
	for i in 3:
		var parked := Plane3.new()
		parked.position = Vector3(36, 1.55, 812 + i * 26)
		parked.rotation.y = PI / 2
		add_child(parked)
	for i in 14:
		for s: float in [-1.0, 1.0]:
			Kit.box(self, Vector3(0.5, 0.9, 0.5), Vector3(s * 24, 0.45, 690 + i * 32), canvas)

func _clouds() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var xfs: Array[Transform3D] = []
	for c in 62:
		var at := Vector3(rng.randf_range(-2200, 2200), rng.randf_range(290, 520), rng.randf_range(-2200, 2000))
		for k in 9:
			var s := rng.randf_range(50, 120)
			xfs.append(Transform3D(Basis.from_scale(Vector3(s * 1.5, s * 0.8, s)), at + Vector3(rng.randf_range(-90, 90), rng.randf_range(-14, 20), rng.randf_range(-90, 90))))
	var m := StandardMaterial3D.new()
	m.albedo_texture = Plane3.soft_texture()
	m.albedo_color = Color(0.6, 0.57, 0.52, 0.34)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.billboard_keep_scale = true
	m.proximity_fade_enabled = true
	m.proximity_fade_distance = 30.0
	m.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	m.distance_fade_min_distance = 5.0
	m.distance_fade_max_distance = 90.0
	_scatter(QuadMesh.new(), m, xfs)
