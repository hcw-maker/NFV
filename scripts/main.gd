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
const PLANE_AT := Vector3(112, 1.55, 170)
var garage: Node3D
var game: Node3D
var walker: CharacterBody3D
var old_plane: Node3D
var front: Node3D
var net: Node
var _card_up := false
var car: RigidBody3D
var crowd: Node3D
var score: Node
var hud: CanvasLayer
var cam: Camera3D

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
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
	f.store_string(JSON.stringify({"coins": score.coins, "total": score.total, "levels": car.levels, "infinite": score.infinite}))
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

func _process(_dt: float) -> void:
	if front:
		if Input.is_action_just_pressed("pause"):
			if front.dead and front.can_leave():
				leave_front(front.coins)
			else:
				_pause(not _card_up)
		elif _card_up and Input.is_action_just_pressed("ui_accept"):
			_pause(false)
			if front.versus:
				net.forfeit()
			else:
				leave_front(front.coins)
		return
	if net.menu:
		if Input.is_action_just_pressed("pause"):
			net.toggle_menu()
		return
	if Input.is_action_just_pressed("multiplayer") and not garage.is_open and not walker and net.duel == net.NONE and not get_tree().paused:
		net.toggle_menu()
		return
	_on_foot()
	if Input.is_action_just_pressed("money"):
		toggle_money()
	if Input.is_action_just_pressed("pause") and garage.is_open:
		garage.close()
	elif Input.is_action_just_pressed("pause") and not net.connected:
		get_tree().paused = not get_tree().paused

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
		walker.global_position = car.global_transform * Vector3(-2.2, 0.5, 0)
	if walker.global_position.distance_to(PLANE_AT) < 5.5:
		hud.prompt.text = "E  climb into the biplane"
		if pressed:
			enter_front()
	elif walker.global_position.distance_to(car.global_position) < 4.0:
		hud.prompt.text = "E  get back in the car"
		if pressed:
			get_in()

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
	walker.queue_free()
	walker = null
	car.driven = true
	cam.snap()
	cam.set_process(true)

func enter_front(versus := false) -> void:
	save_game()
	for r in crowd.ragdolls:
		if is_instance_valid(r):
			r.free()
	crowd.ragdolls.clear()
	remove_child(game)
	_card_up = false
	front = Front.new()
	front.versus = versus
	front.net = net
	front.process_mode = Node.PROCESS_MODE_PAUSABLE
	front.leave.connect(leave_front)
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
		"reset_car": [KEY_R], "honk": [KEY_H], "hop": [KEY_F], "interact": [KEY_E], "throttle_down": [KEY_CTRL], "cockpit": [KEY_V], "money": [KEY_M], "multiplayer": [KEY_N], "pause": [KEY_ESCAPE], "toggle_help": [KEY_F1]}
	var pads := {"handbrake": JOY_BUTTON_X, "boost": JOY_BUTTON_A, "roll_left": JOY_BUTTON_LEFT_SHOULDER, "roll_right": JOY_BUTTON_RIGHT_SHOULDER, "reset_car": JOY_BUTTON_Y, "honk": JOY_BUTTON_B, "hop": JOY_BUTTON_DPAD_UP, "interact": JOY_BUTTON_DPAD_DOWN, "throttle_down": JOY_BUTTON_DPAD_LEFT, "cockpit": JOY_BUTTON_RIGHT_STICK, "pause": JOY_BUTTON_START}
	var axes := {"accelerate": [JOY_AXIS_TRIGGER_RIGHT, 1.0], "brake": [JOY_AXIS_TRIGGER_LEFT, 1.0], "steer_left": [JOY_AXIS_LEFT_X, -1.0], "steer_right": [JOY_AXIS_LEFT_X, 1.0]}
	for nav: Array in [["ui_up", KEY_W], ["ui_down", KEY_S]]:
		var ev := InputEventKey.new()
		ev.physical_keycode = nav[1]
		InputMap.action_add_event(nav[0], ev)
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
