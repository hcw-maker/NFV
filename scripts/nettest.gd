extends Node
## Dev-only: two real processes talk over localhost. Run by test.sh as host and guest.
var main: Node3D
var fails := 0
var role := "host"
var result := {}

func check(label: String, ok: bool, info := "") -> void:
	print("%s [%s] %s  %s" % ["PASS" if ok else "FAIL", role, label, info])
	if not ok:
		fails += 1

func until(f: Callable, limit := 10.0) -> bool:
	var end := Time.get_ticks_msec() + int(limit * 1000)
	while Time.get_ticks_msec() < end:
		if f.call():
			return true
		await get_tree().physics_frame
	return false

func shot(label: String) -> void:
	if "--shots" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("res://shots/%s.png" % label)

func rest(t: float) -> void:
	await get_tree().create_timer(t).timeout

func _ready() -> void:
	if "--guest" in OS.get_cmdline_user_args():
		role = "guest"
	# a broken test must not hang the suite
	get_tree().create_timer(70.0).timeout.connect(func() -> void:
		print("FAIL [%s] ran out of time" % role)
		get_tree().quit(1))
	if "--coop" in OS.get_cmdline_user_args():
		_coop()
	else:
		_run()

## Both players fly the same war. The guest joins from inside the plane.
func _coop() -> void:
	var net: Node = main.net
	var host := role == "host"
	net.port = 24927
	net.find_port = 24928
	net.my_name = role.to_upper()
	await rest(0.5)
	main.score.coins = 0
	main.get_out()
	main.enter_front()
	await rest(0.5)
	net.toggle_menu()
	if host:
		check("hosts from the plane", net.host())
	else:
		await until(func() -> bool: return not net.found.is_empty())
		net.join("127.0.0.1" if net.found.is_empty() else net.found.keys()[0])
	check("connects from the plane", await until(func() -> bool: return net.connected), net.status)
	check("joining unpauses", not get_tree().paused)
	await rest(0.5)
	if host:
		net.challenge(net.COOP)
	check("co-op starts on both", await until(func() -> bool: return net.duel == net.COOP and main.front and main.front.coop))
	check("menu got out of the way", net.menu == null)
	var f: Node3D = main.front
	var p: Node3D = f.player
	await until(func() -> bool: return f.rival.visible)
	check("friend is parked alongside", f.rival.landed and absf(f.rival.position.distance_to(p.position) - 16.0) < 2.0, "%.1f m" % f.rival.position.distance_to(p.position))
	# up in the air, side by side
	p.landed = false
	p.position = Vector3(40 if host else -40, 330, 500)
	p.basis = Basis()
	p.speed = 42.0
	p.throttle = 1.0
	f.bot = {"pitch": 0.0}
	check("both see two scouts", await until(func() -> bool: return f.enemies.size() == 2))
	await rest(0.5)
	check("they are moving", f.enemies[0].velocity.length() > 15.0, "%.0f m/s" % f.enemies[0].velocity.length())
	# the guest shoots one down; the host agrees and both get paid
	if not host:
		var end := Time.get_ticks_msec() + 15000
		while Time.get_ticks_msec() < end and f.kills == 0:
			var e: Node3D = f.enemies[0]
			p.repair()
			p.position = e.position + e.basis.z * 45.0
			p.basis = Basis.looking_at((e.position - p.position).normalized())
			f.bot = {"fire": true}
			await get_tree().physics_frame
		f.bot = {"pitch": 0.0}
		p.position = Vector3(-40, 400, 500)
		p.basis = Basis()
	else:
		var end := Time.get_ticks_msec() + 16000
		while Time.get_ticks_msec() < end and f.kills == 0:
			p.repair()
			p.position = Vector3(40, 330, 700)
			await get_tree().physics_frame
	check("guest's kill counts for both", f.kills == 1 and f.coins == 50, "kills %d coins %d" % [f.kills, f.coins])
	# friendly fire: the guest's aimbot locks onto the host
	if not host:
		f.aimbot = true
		var end := Time.get_ticks_msec() + 9000
		var locked := false
		while Time.get_ticks_msec() < end and net.rival_flags() & 8 == 0:
			p.repair()
			p.position = f.rival.position + Vector3(0, 0, 60)
			p.basis = Basis()
			locked = locked or f.aim_target() == f.rival
			f.bot = {"fire": true}
			await get_tree().physics_frame
		f.bot = {"pitch": 0.0}
		check("aimbot locks onto a friend", locked)
		check("autopilot will not hunt a friend", not f.rival in f.targets())
	else:
		p.repair()
		var end := Time.get_ticks_msec() + 12000
		while Time.get_ticks_msec() < end and p.hp >= 48.0:
			p.position = Vector3(40, 400, 700)
			p.basis = Basis()
			await get_tree().physics_frame
		check("friendly fire hurts", p.hp < 50.0 and f._friend_t > 0.0, "hp %.0f" % p.hp)
	await rest(0.4)
	p.repair()
	# the guest's nuke finishes the sortie on both machines
	if not host:
		p.position = Vector3(0, 200, -100)
		f.drop_nuke()
	var saw := await until(func() -> bool: return f.get_children().any(func(c: Node) -> bool: return c.get_script() == main.Nuke), 5.0)
	check("both see the nuke", saw)
	var end2 := Time.get_ticks_msec() + 16000
	while Time.get_ticks_msec() < end2 and f.sortie == 0:
		p.repair()
		p.position = Vector3(40 if host else -40, 400, 1500)
		p.basis = Basis()
		if host:
			for e in f.enemies:
				if not e.falling:
					e.position = Vector3(0, 220, -200)
		await get_tree().physics_frame
	check("nuke wins the sortie for both", f.sortie == 1 and f.going_home and f.kills == 2 and f.coins == 200, "sortie %d kills %d coins %d" % [f.sortie, f.kills, f.coins])
	check("sky is clear on both", await until(func() -> bool: return f.enemies.is_empty(), 3.0))
	check("next sortie waits for a landing", not f.launched and f.going_home)
	# next sortie starts when the guest has landed and gone up again
	await rest(0.5)
	if not host:
		f.going_home = false
	check("next sortie starts for both", await until(func() -> bool: return f.launched and not f.going_home and f.enemies.size() == 2 and f.balloons.size() == 2), "%d planes %d balloons" % [f.enemies.size(), f.balloons.size()])
	await rest(0.5)
	# getting nuked by the friend in Miami, after the host walks away
	if host:
		main._leave(f.coins)
	check("leaving ends it for both", await until(func() -> bool: return main.front == null and net.duel == net.NONE))
	check("both keep the coins", main.score.coins == 200, str(main.score.coins))
	check("sees the friend in Miami", await until(func() -> bool: return net.rival_mode() == net.ON_FOOT and net.rival_body.visible))
	await rest(0.5)
	# the host honks from the car beside the guest, who should react like the crowd
	if host:
		check("friend wears a pedestrian's clothes", net._look.shirt in main.walker.Npc.CLOTHES and net._outfit > 0, str(net._outfit))
		main.get_in()
		main.car.bot = {"throttle": 0.0}
		main.car.teleport(Transform3D(Basis(), Vector3(-20, 0.7, 300)))
		await rest(1.2)
		Input.action_press("honk")
		await rest(0.1)
		Input.action_release("honk")
		check("sees the friend panic", await until(func() -> bool: return net.rival_flags() & 2 != 0 and net._parts.arm_l.rotation.x > 1.5, 5.0))
		await rest(0.3)
		await shot("55_panic")
		await rest(1.0)
	else:
		main.walker.global_position = Vector3(-14, 0.1, 290)
		check("a honk makes me panic", await until(func() -> bool: return main.walker.panic > 0.0, 8.0))
		await rest(2.0)
	if main.walker:
		main.walker.stand()
	if main.walker:
		main.get_in()
	main.car.bot = {"throttle": 0.0}
	main.car.teleport(Transform3D(Basis(), Vector3(-20, 0.7, 300 if host else 385)))
	await rest(1.0)
	if not host:
		main.launch_nuke()
	else:
		var top := [0.0]
		await until(func() -> bool:
			top[0] = maxf(top[0], main.car.linear_velocity.length())
			return top[0] > 20.0, 12.0)
		check("friend's nuke throws my car", top[0] > 20.0, "%.0f m/s" % top[0])
	await rest(1.5 if host else 7.0)
	net.close()
	await rest(0.2)
	DirAccess.remove_absolute(main.save_path)
	print("DONE coop-%s fails=%d" % [role, fails])
	get_tree().quit(fails)

func _run() -> void:
	var net: Node = main.net
	var host := role == "host"
	# own ports, so a game that is already open cannot interfere
	net.port = 24917
	net.find_port = 24918
	net.my_name = role.to_upper()
	net.duel_over.connect(func(won: bool, a: int, b: int) -> void: result = {"won": won, "a": a, "b": b})
	await rest(0.5)
	if host:
		check("hosts", net.host())
	else:
		net.toggle_menu()
		check("finds the host on the network", await until(func() -> bool: return not net.found.is_empty()), str(net.found))
		await rest(0.2)
		await shot("30_menu")
		# join whatever discovery found, so this also works across two real machines
		net.join(net.found.keys()[0] if not net.found.is_empty() else "127.0.0.1")
	check("connects", await until(func() -> bool: return net.connected), net.status)
	if net.menu:
		net.toggle_menu()
	check("knows the other name", net.rival_name == ("GUEST" if host else "HOST"))
	main.car.bot = {"throttle": 0.0}
	main.car.teleport(Transform3D(Basis(), Vector3(-20, 0.7, 300 if host else 320)))
	await rest(1.5)
	var want := Vector3(-20, 0.56, 320 if host else 300)
	check("sees the other car in place", net.rival_car.global_position.distance_to(want) < 0.5, str(net.rival_car.global_position))
	await shot("31_together")
	# a parked car gets rammed, and both sides feel it
	if host:
		main.car.teleport(Transform3D(Basis(), Vector3(-20, 0.7, 300)))
		var top := [0.0, 0.0]
		var hit := await until(func() -> bool:
			top[0] = maxf(top[0], main.car.linear_velocity.length())
			top[1] = maxf(top[1], main.car.global_position.y)
			return top[0] > 15.0 and top[1] > 1.5, 8.0)
		check("rammed car gets launched", hit, "%.0f m/s, %.1f m up" % top)
	else:
		await rest(0.8)
		main.car.teleport(Transform3D(Basis(), Vector3(-20, 0.7, 330)), Vector3(0, 0, -28))
		var after := await until(func() -> bool: return main.car.linear_velocity.z > -8.0, 4.0)
		check("ramming car is stopped by the hit", after, str(main.car.linear_velocity))
	await rest(2.5)
	# on foot in the road
	if host:
		main.car.teleport(Transform3D(Basis(), Vector3(-20, 0.7, 300)))
		await rest(0.6)
		main.get_out()
		main.car.teleport(Transform3D(Basis(), Vector3(-100, 0.7, 390)))
		main.walker.global_position = Vector3(-20, 0.1, 300)
		check("run over by a friend", await until(func() -> bool: return main.walker.down, 8.0))
		var from: Vector3 = main.walker.global_position
		await shot("35_flattened")
		await rest(0.7)
		await shot("35_flattened")
		check("goes flying", main.walker.global_position.distance_to(from) > 5.0, "%.0f m" % main.walker.global_position.distance_to(from))
		check("gets back up", await until(func() -> bool: return not main.walker.down, 9.0))
		await rest(0.4)
		check("can walk after", main.walker.is_on_floor() or main.walker.global_position.y < 0.5, str(main.walker.global_position))
		main.get_in()
	else:
		await until(func() -> bool: return net.rival_mode() == net.ON_FOOT)
		await rest(0.5)
		main.score.history.clear()
		main.car.teleport(Transform3D(Basis(), Vector3(-20, 0.7, 325)), Vector3(0, 0, -25))
		check("sees the friend ragdoll", await until(func() -> bool: return net.rival_doll != null, 5.0))
		check("scores a friend bonk", "FRIEND BONK" in main.score.history, str(main.score.history))
		await until(func() -> bool: return net.rival_mode() == net.IN_CAR, 15.0)
	# car theft: both get out, the guest takes the host's car, then the host drives the guest's
	await rest(1.0)
	main.car.levels.engine = 3 if host else 0
	main.car.apply_levels()
	net.share_levels()
	main.car.teleport(Transform3D(Basis(), Vector3(-20 if host else -14, 0.7, 380)))
	await rest(0.8)
	var parked: Vector3 = main.car.global_position
	main.get_out()
	await until(func() -> bool: return net.can_steal())
	await rest(0.4)
	check("sees the parked car", net.rival_car.global_position.distance_to(Vector3(-14 if host else -20, 0.56, 380)) < 0.6 and net.rival_car.paint_id != main.car.paint_id, str(net.rival_car.global_position))
	if not host:
		await rest(1.2)   # let the host look at the parked car first
		net.steal()
	await until(func() -> bool: return main.borrowed)
	await rest(0.6)
	check("cars changed hands", main.borrowed and main.car.levels.engine == (0 if host else 3) and main.car.global_position.distance_to(parked) > 4.0, str(main.car.global_position))
	check("thief drives, victim walks", (main.walker != null) == host)
	main.save_game()
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(main.save_path))
	check("theft never touches the save", int(saved.levels.engine) == (3 if host else 0), str(saved.levels))
	check("no upgrading a stolen car", not main.garage.buy("engine"))
	if host:
		await shot("42_stolen")
		main.get_in()
	await until(func() -> bool: return net.rival_mode() == net.IN_CAR)
	await rest(0.6)
	# malformed packets must be ignored
	set_physics_process(false)
	var before: PackedFloat32Array = net.state
	net._state(PackedFloat32Array([1, 2]))
	var junk := PackedFloat32Array()
	junk.resize(net.STATE_SIZE)
	junk.fill(NAN)
	net._state(junk)
	check("ignores junk packets", net.state == before)
	await rest(0.5)
	if not host:
		net.free_play(true)
	check("free play starts for both", await until(func() -> bool: return main.car.free_play))
	check("sees the rival maxed out", await until(func() -> bool: return net.rival_car.levels.engine == 5))
	await rest(0.5)
	if host:
		net.challenge(net.STUNT, 3.0)
	check("stunt duel starts on both", await until(func() -> bool: return net.duel == net.STUNT))
	check("duels use your own car", not main.car.free_play and main.car.levels.engine == (3 if host else 0) and not main.borrowed and main.car.paint_id == net.my_paint())
	await until(func() -> bool: return net.countdown <= 0.0)
	await rest(0.3)
	if not host:
		main.score.add("TEST TRICK", 1000, false)
	check("stunt duel finishes", await until(func() -> bool: return not result.is_empty(), 12.0))
	check("both agree the guest won", result.get("won") == (not host) and result.get("a") == (0 if host else 1000) and result.get("b") == (1000 if host else 0), str(result))
	result = {}
	await rest(1.0)
	if not host:
		net.challenge(net.DOGFIGHT, 180.0, 1)
	check("dogfight starts on both", await until(func() -> bool: return main.front != null and main.front.versus))
	var f: Node3D = main.front
	f.bot = {"pitch": 0.0}
	check("sees the other plane", await until(func() -> bool: return f.rival.visible and f.rival.position.y > 100.0), str(f.rival.position))
	await shot("32_dogfight")
	if host:
		var end := Time.get_ticks_msec() + 25000
		while main.front and Time.get_ticks_msec() < end and not f.rival.falling:
			f.player.repair()
			f.player.position = f.rival.position + f.rival.basis.z * 45.0
			f.player.basis = Basis.looking_at((f.rival.position - f.player.position).normalized())
			f.bot = {"fire": true}
			await get_tree().physics_frame
		if main.front:
			check("shot the guest down", f.rival.falling)
			f.bot = {"pitch": 0.3}
			f.player.position = Vector3(0, 400, 0)
	else:
		check("takes real damage from the host", await until(func() -> bool: return f.player.hp < 100.0, 15.0), "hp %.0f" % f.player.hp)
		check("goes down", await until(func() -> bool: return f.player.falling, 20.0))
	check("dogfight ends", await until(func() -> bool: return not result.is_empty(), 25.0))
	check("both agree the host won", result.get("won") == host, str(result))
	check("back in Miami", main.front == null and main.game.is_inside_tree())
	await rest(1.0)
	if host:
		net.close()
		check("host closes cleanly", not net.connected)
	else:
		check("guest notices", await until(func() -> bool: return not net.connected), net.status)
	await rest(0.3)
	DirAccess.remove_absolute(main.save_path)
	print("DONE net-%s fails=%d" % [role, fails])
	get_tree().quit(fails)
