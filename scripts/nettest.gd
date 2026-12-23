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
	_run()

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
	# malformed packets must be ignored
	var before: PackedFloat32Array = net.state
	net._state(PackedFloat32Array([1, 2]))
	var junk := PackedFloat32Array()
	junk.resize(net.STATE_SIZE)
	junk.fill(NAN)
	net._state(junk)
	check("ignores junk packets", net.state == before)
	await rest(0.5)
	if host:
		net.challenge(net.STUNT, 3.0)
	check("stunt duel starts on both", await until(func() -> bool: return net.duel == net.STUNT))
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
