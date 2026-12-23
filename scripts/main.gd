extends Node3D
const Car = preload("res://scripts/car.gd")
const World = preload("res://scripts/world.gd")
const Crowd = preload("res://scripts/crowd.gd")
const Score = preload("res://scripts/score.gd")
const Hud = preload("res://scripts/hud.gd")
const Cam = preload("res://scripts/chase_cam.gd")
const Garage = preload("res://scripts/garage.gd")
const Up = preload("res://scripts/upgrades.gd")
var save_path := "user://save.json"
const Walker = preload("res://scripts/walker.gd")
const Biplane = preload("res://scripts/biplane.gd")
const Front = preload("res://scripts/front.gd")
const Net = preload("res://scripts/net.gd")
const HelpDiagram = preload("res://scripts/help_diagram.gd")
const Nuke = preload("res://scripts/nuke.gd")
const NUKE_WAIT := 20.0
const PLANE_AT := Vector3(112, 1.55, 170)
var garage: Node3D
var game: Node3D
var walker: CharacterBody3D
var old_plane: Node3D
var front: Node3D
var net: Node
var _card_up := false
var nuke_wait := 0.0
var help: CanvasLayer
var borrowed := false      # driving the stolen car
var _own_levels := {}      # the real upgrades, kept safe while free play maxes the car
const SPOTS: Array[Array] = [
	[Vector3(64, 0.7, 180), 0.0], [Vector3(54.5, 0.7, 40), 0.0], [Vector3(-50, 0.7, 304), 0.0],
	[Vector3(-60, 0.7, 40), 0.0], [Vector3(112, 0.7, 186), 0.0], [Vector3(-180, 0.7, 60), 0.0]]
var car: RigidBody3D
var crowd: Node3D
var score: Node
var hud: CanvasLayer
var cam: Camera3D

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Nuke.warm()
	_inputs()
	game = Node3D.new()
	game.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(game)
	game.add_child(World.new())
	car = Car.new()
	car.position = Vector3(64, 1.0, 180)
	game.add_child(car)
	crowd = Crowd.new()
	crowd.car = car
	game.add_child(crowd)
	score = Score.new()
	score.car = car
	game.add_child(score)
	hud = Hud.new()
	hud.car = car
	hud.score = score
	game.add_child(hud)
	cam = Cam.new()
	cam.car = car
	game.add_child(cam)
	garage = Garage.new()
	garage.car = car
	garage.score = score
	garage.cam = cam
	garage.hud = hud
	garage.position = Vector3(19, 0, 150)
	game.add_child(garage)
	hud.garage = garage
	hud.cam = cam
	if "--autotest" in OS.get_cmdline_user_args() or "--nettest" in OS.get_cmdline_user_args():
		save_path = "user://autotest_%d.json" % OS.get_process_id()
	net = Net.new()
	net.name = "Net"
	net.main = self
	add_child(net)
	garage.purchased.connect(func(_k: String) -> void: net.share_levels())
	_park_plane()
	load_game()
	score.banked.connect(func(_p: int, _c: int) -> void: save_game())
	score.busted.connect(func(_l: int, _k: int) -> void: save_game())
	garage.purchased.connect(func(_k: String) -> void: save_game())
	crowd.bonked.connect(score.on_bonk)
	crowd.bonked.connect(func(_p: Vector3, _s: float) -> void: cam.kick(0.35))
	car.crashed.connect(score.bust)
	car.crashed.connect(func(f: float) -> void: cam.kick(clampf(f / 20.0, 0.4, 1.0)))
	car.respawned.connect(cam.snap)
	if "--nettest" in OS.get_cmdline_user_args():
		var nt: Node = load("res://scripts/nettest.gd").new()
		nt.main = self
		add_child(nt)
	if "--autotest" in OS.get_cmdline_user_args():
		var t: Node = load("res://scripts/autotest.gd").new()
		t.main = self
		add_child(t)

func save_game() -> void:
	# write then rename, so a crash mid-write cannot eat the save
	var tmp := save_path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_warning("Could not save: %s" % error_string(FileAccess.get_open_error()))
		return
	f.store_string(JSON.stringify({"coins": score.coins, "total": score.total, "levels": _own_levels if car.free_play or borrowed else car.levels, "infinite": score.infinite}))
	f.close()
	DirAccess.rename_absolute(tmp, save_path)

func load_game() -> void:
	if not FileAccess.file_exists(save_path):
		return
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(save_path))
	if not d is Dictionary:
		push_warning("Save file is unreadable; starting fresh")
		return
	score.coins = int(d.get("coins", 0))
	score.total = int(d.get("total", 0))
	score.infinite = bool(d.get("infinite", false))
	var saved: Dictionary = d.get("levels", {})
	for k in Up.ORDER:
		car.levels[k] = clampi(int(saved.get(k, 0)), 0, Up.MAX_LEVEL)
	car.apply_levels()

func _process(dt: float) -> void:
	hud.on_foot = walker != null
	nuke_wait -= dt
	if help:
		if Input.is_action_just_pressed("toggle_help") or Input.is_action_just_pressed("pause"):
			toggle_help()
		return
	if Input.is_action_just_pressed("toggle_help") and not get_tree().paused and not net.menu and not garage.is_open:
		toggle_help()
		return
	# before anything else, so the menu opens wherever you are
	if net.menu:
		if Input.is_action_just_pressed("pause") or (Input.is_action_just_pressed("multiplayer") and not net.menu.typing()):
			net.toggle_menu()
		return
	if Input.is_action_just_pressed("multiplayer"):
		if garage.is_open:
			garage.close()
		if _card_up:
			_pause(false)
		get_tree().paused = false
		net.toggle_menu()
		return
	if front:
		if Input.is_action_just_pressed("pause"):
			if front.dead and front.can_leave():
				_leave(front.coins)
			else:
				_pause(not _card_up)
		elif _card_up and Input.is_action_just_pressed("ui_accept"):
			_pause(false)
			_leave(front.coins)
		return
	_on_foot()
	if Input.is_action_just_pressed("nuke") and not garage.is_open and not get_tree().paused:
		launch_nuke()
	if Input.is_action_just_pressed("free_play") and net.duel == net.NONE and not garage.is_open and not get_tree().paused:
		net.free_play(not car.free_play)
	if car.free_play and car.driven and not garage.is_open and not get_tree().paused:
		for i in SPOTS.size():
			if Input.is_action_just_pressed("spot_%d" % (i + 1)):
				go_to_spot(i)
	if Input.is_action_just_pressed("money"):
		toggle_money()
	if Input.is_action_just_pressed("pause") and garage.is_open:
		garage.close()
	elif Input.is_action_just_pressed("pause") and not net.connected:
		get_tree().paused = not get_tree().paused

## A message on whichever screen is showing.
func say(text: String, c: Color) -> void:
	if front:
		front.hud.note(text, 3.0)
	else:
		hud._flash(text, c)

## Out of 1917. A shared flight ends for both players.
func _leave(earned: int) -> void:
	if front.versus or front.coop:
		net.forfeit()
	else:
		leave_front(earned)

# --- the nuke ----------------------------------------------------------------

func launch_nuke() -> void:
	if net.countdown > 0.0:
		return
	if nuke_wait > 0.0:
		hud._flash("NEXT NUKE IN %d" % int(ceil(nuke_wait)), Color("ff7ac4"))
		return
	nuke_wait = NUKE_WAIT
	var who: Node3D = walker if walker else car
	var f := -who.global_basis.z
	f.y = 0.0
	f = f.normalized() if f.length() > 0.1 else Vector3.FORWARD
	# far enough ahead that you are not under it when it lands
	var at := who.global_position + f * (95.0 + car.linear_velocity.length() * 2.6 * (0.0 if walker else 1.0))
	at = Vector3(clampf(at.x, -260.0, 125.0), 150.0, clampf(at.z, -380.0, 380.0))
	drop_nuke(at, true)
	net.send_nuke(at, Vector3.ZERO)
	hud._flash("NUKE INCOMING", Color("ff4055"))

func drop_nuke(at: Vector3, mine: bool) -> void:
	var n := Nuke.new()
	n.mine = mine
	n.position = at
	n.velocity = Vector3.DOWN * 40.0
	n.size = 0.8
	n.reach = 230.0
	var space := game.get_world_3d().direct_space_state
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(at, Vector3(at.x, -1.0, at.z), 1))
	var roof: float = hit.position.y if hit else 0.0
	n.floor_at = func(_x: float, _z: float) -> float: return roof
	var tally := [0]
	n.burst.connect(func() -> void: cam.kick(1.0))
	n.wave.connect(func(r0: float, r1: float) -> void: _nuke_wave(n, r0, r1, tally))
	game.add_child(n)

func _nuke_wave(n: Node3D, r0: float, r1: float, tally: Array) -> void:
	var at := Vector3(n.global_position.x, 0.0, n.global_position.z)
	tally[0] += crowd.blast(at, r0, minf(r1, 190.0))
	var caught := func(p: Vector3) -> bool:
		var d := p.distance_to(at)
		return d >= r0 and d < r1
	if walker:
		if not walker.down and caught.call(walker.global_position):
			var away: Vector3 = walker.global_position - at
			walker.knock(away.normalized() * lerpf(34.0, 9.0, away.length() / n.reach))
	elif not car.docked and caught.call(car.global_position):
		var away: Vector3 = car.global_position - at
		away.y = 0.0
		var power: float = 1.0 - away.length() / n.reach
		var dir := away.normalized() if away.length() > 0.5 else -car.global_basis.z
		car.shove(dir * (8.0 + 42.0 * power) + Vector3.UP * (4.0 + 15.0 * power), Vector3.UP.cross(dir) * (1.0 + 4.0 * power))
		cam.kick(power)
	if r1 >= n.reach and n.mine and tally[0] > 0:
		score.add("NUKED %d" % tally[0], 120 * tally[0], true)

func _exit_tree() -> void:
	# Miami is outside the tree while the player is in 1917
	if is_instance_valid(game) and not game.is_inside_tree():
		game.free()

func _pause(on: bool) -> void:
	_card_up = on
	# the world cannot stop while someone else is in it
	get_tree().paused = on and not net.connected
	if on:
		front.hud.card("PAUSED\n\nESC  keep flying\nENTER  give up and go back to Solara Bay", 0.0)
	else:
		front.hud.card("", 0.01)

## The old biplane on the beach: the way into 1917.
func _park_plane() -> void:
	old_plane = Biplane.new()
	old_plane.position = PLANE_AT
	old_plane.rotation.y = -0.9
	game.add_child(old_plane)
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(1.2, 2.6, 6.0)
	cs.shape = b
	cs.position = Vector3(0, -0.3, 0.9)
	body.add_child(cs)
	old_plane.add_child(body)
	var sign_label := Label3D.new()
	sign_label.text = "1917"
	sign_label.font_size = 120
	sign_label.pixel_size = 0.012
	sign_label.outline_size = 24
	sign_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sign_label.position = Vector3(0, 3.4, 0)
	sign_label.modulate = Color("e6dcc3")
	old_plane.add_child(sign_label)

func _on_foot() -> void:
	var pressed := Input.is_action_just_pressed("interact")
	if get_tree().paused or garage.is_open or net.countdown > 0.0:
		return
	hud.prompt.text = ""
	if walker == null:
		if car.linear_velocity.length() < 2.0 and car.grounded == 4:
			if car.global_position.distance_to(PLANE_AT) < 16.0:
				hud.prompt.text = "E  get out and look at that old plane"
			if pressed:
				get_out()
		return
	if walker.global_position.y < -1.6:
		walker.stand()
		walker.global_position = car.global_transform * Vector3(-2.2, 0.5, 0)
	if walker.down:
		return
	if walker.global_position.distance_to(PLANE_AT) < 5.5:
		hud.prompt.text = "E  climb into the biplane"
		if pressed:
			enter_front()
	elif net.can_steal() and walker.global_position.distance_to(net.rival_car.global_position) < minf(4.0, walker.global_position.distance_to(car.global_position)):
		hud.prompt.text = "E  steal %s's car" % net.rival_name
		if pressed:
			net.steal()
	elif walker.global_position.distance_to(car.global_position) < 4.0:
		hud.prompt.text = "E  get back in the car"
		if pressed:
			get_in()

func set_free_play(on: bool) -> void:
	if on == car.free_play:
		return
	if garage.is_open:
		garage.close()
	if on:
		if not borrowed:
			_own_levels = car.levels.duplicate()
		for k in Up.ORDER:
			car.levels[k] = Up.MAX_LEVEL
	else:
		car.levels = _own_levels.duplicate()
		_set_borrowed(false)
		car.set_paint(net.my_paint())
	car.free_play = on
	car.apply_levels()
	net.share_levels()
	say("FREE PLAY " + ("ON" if on else "OFF"), Color("3dffa8"))

func _set_borrowed(on: bool) -> void:
	borrowed = on
	garage.borrowed = on

## Both cars change hands at once: you get theirs where it stands, they get yours.
func swap_cars(theirs: RigidBody3D) -> void:
	var here := car.global_transform
	var there := theirs.global_transform
	if not borrowed and not car.free_play:
		_own_levels = car.levels.duplicate()
	var got: Dictionary = theirs.levels.duplicate()
	theirs.levels = car.levels.duplicate()
	car.levels = got
	var p: int = theirs.paint_id
	theirs.set_paint(car.paint_id)
	car.set_paint(p)
	_set_borrowed(p != net.my_paint())
	if not borrowed and not car.free_play:
		car.levels = _own_levels.duplicate()    # stole it back
	car.apply_levels()
	theirs.apply_levels()
	car.teleport(there.translated(Vector3.UP * 0.15))
	theirs.global_transform = here
	theirs.reset_physics_interpolation()

## Everyone gets their own car back (duel starting, or the other player left).
func return_own_car() -> void:
	if borrowed:
		if not car.free_play:
			car.levels = _own_levels.duplicate()
		_set_borrowed(false)
		car.apply_levels()
	car.set_paint(net.my_paint())

func toggle_help() -> void:
	if help:
		help.queue_free()
		help = null
		if not _card_up:
			get_tree().paused = false
		return
	help = HelpDiagram.new()
	help.plane = front != null
	help.on_foot = walker != null
	add_child(help)
	get_tree().paused = not net.connected

func go_to_spot(i: int) -> void:
	# player 2 lands beside player 1, not inside them
	var side := 4.0 if net.connected and not net.hosting else 0.0
	car.teleport(Transform3D(Basis(Vector3.UP, SPOTS[i][1]), SPOTS[i][0] + Vector3(side, 0, 0)))
	cam.snap()

func toggle_money() -> void:
	score.infinite = not score.infinite
	save_game()
	hud._flash("INFINITE MONEY " + ("ON" if score.infinite else "OFF"), Color("ffd45e"))
	if garage.is_open:
		garage._shop.refresh()

func get_out() -> void:
	car.driven = false
	if score.combo > 0:
		score.bank()
	walker = Walker.new()
	walker.net = net
	walker.cam = cam
	# step out on whichever side is clear
	var spot := car.global_transform * Vector3(-2.0, 0.3, 0)
	var ray := PhysicsRayQueryParameters3D.create(car.global_position + Vector3.UP * 0.5, spot + Vector3.UP * 0.5, 1)
	if get_world_3d().direct_space_state.intersect_ray(ray):
		spot = car.global_transform * Vector3(2.0, 0.3, 0)
	walker.position = spot
	walker.rotation.y = car.global_rotation.y
	cam.set_process(false)
	game.add_child(walker)

func get_in() -> void:
	walker.stand()
	walker.queue_free()
	walker = null
	car.driven = true
	cam.snap()
	cam.set_process(true)

func enter_front(versus := false, coop := false) -> void:
	if walker:
		walker.stand()
	net.clear_ragdoll()
	save_game()
	for r in crowd.ragdolls:
		if is_instance_valid(r):
			r.free()
	crowd.ragdolls.clear()
	remove_child(game)
	_card_up = false
	front = Front.new()
	front.versus = versus
	front.coop = coop
	front.net = net
	front.process_mode = Node.PROCESS_MODE_PAUSABLE
	front.leave.connect(_leave)
	add_child(front)

func leave_front(earned: int) -> void:
	front.queue_free()
	front = null
	add_child(game)
	cam.make_current()
	car.reset_physics_interpolation()
	if walker:
		walker.reset_physics_interpolation()
	score.coins += earned
	save_game()
	if earned > 0:
		hud._flash("BACK FROM THE FRONT   +%d COINS" % earned, Color("e6dcc3"))

func _inputs() -> void:
	var keys := {
		"accelerate": [KEY_W, KEY_UP], "brake": [KEY_S, KEY_DOWN], "steer_left": [KEY_A, KEY_LEFT], "steer_right": [KEY_D, KEY_RIGHT],
		"handbrake": [KEY_SPACE], "boost": [KEY_SHIFT], "roll_left": [KEY_Q], "roll_right": [KEY_E],
		"reset_car": [KEY_R], "honk": [KEY_H], "hop": [KEY_F], "interact": [KEY_E], "throttle_down": [KEY_CTRL], "cockpit": [KEY_V], "aimbot": [KEY_T], "autopilot": [KEY_G], "money": [KEY_M], "multiplayer": [KEY_N], "nuke": [KEY_B], "free_play": [KEY_P], "pause": [KEY_ESCAPE], "toggle_help": [KEY_F1]}
	var pads := {"handbrake": JOY_BUTTON_X, "boost": JOY_BUTTON_A, "roll_left": JOY_BUTTON_LEFT_SHOULDER, "roll_right": JOY_BUTTON_RIGHT_SHOULDER, "reset_car": JOY_BUTTON_Y, "honk": JOY_BUTTON_B, "hop": JOY_BUTTON_DPAD_UP, "interact": JOY_BUTTON_DPAD_DOWN, "throttle_down": JOY_BUTTON_DPAD_LEFT, "cockpit": JOY_BUTTON_RIGHT_STICK, "pause": JOY_BUTTON_START}
	var axes := {"accelerate": [JOY_AXIS_TRIGGER_RIGHT, 1.0], "brake": [JOY_AXIS_TRIGGER_LEFT, 1.0], "steer_left": [JOY_AXIS_LEFT_X, -1.0], "steer_right": [JOY_AXIS_LEFT_X, 1.0]}
	for nav: Array in [["ui_up", KEY_W], ["ui_down", KEY_S]]:
		var ev := InputEventKey.new()
		ev.physical_keycode = nav[1]
		InputMap.action_add_event(nav[0], ev)
	for i in 6:
		keys["spot_%d" % (i + 1)] = [KEY_1 + i]
	for a: String in keys:
		InputMap.add_action(a, 0.2)
		for k: Key in keys[a]:
			var e := InputEventKey.new()
			e.physical_keycode = k
			InputMap.action_add_event(a, e)
		if pads.has(a):
			var b := InputEventJoypadButton.new()
			b.button_index = pads[a]
			InputMap.action_add_event(a, b)
		if axes.has(a):
			var m := InputEventJoypadMotion.new()
			m.axis = axes[a][0]
			m.axis_value = axes[a][1]
			InputMap.action_add_event(a, m)
