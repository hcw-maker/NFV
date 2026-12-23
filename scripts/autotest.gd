extends Node
## Dev-only scripted stunts. `./test.sh` runs every group in parallel;
## `godot --path . -- --autotest --only=loops --shots` runs one and saves screenshots.
var main: Node3D
var fails := 0
var shots := false

func _ready() -> void:
	shots = "--shots" in OS.get_cmdline_user_args()
	seed(7)
	_run()

func wait(t: float) -> void:
	for i in int(t * 120.0):
		await get_tree().physics_frame

func check(label: String, ok: bool, info := "") -> void:
	print("%s %s  %s" % ["PASS" if ok else "FAIL", label, info])
	if not ok:
		fails += 1

func shot(label: String) -> void:
	if not shots:
		return
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute("res://shots")
	get_viewport().get_texture().get_image().save_png("res://shots/%s.png" % label)

func place(pos: Vector3, yaw: float, speed: float, bot: Dictionary) -> void:
	var b := Basis(Vector3.UP, yaw)
	main.score.combo = 0
	main.score.bust()
	main.score.history.clear()
	main.car.bot = bot
	main.car.teleport(Transform3D(b, pos), -b.z * speed)
	main.cam.snap()

func has(prefix: String) -> bool:
	return main.score.history.any(func(s: String) -> bool: return prefix in s)

func _run() -> void:
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.trim_prefix("--only=")
	await wait(1.0)
	for g: String in ["drive", "loops", "jumps", "crowd", "beach", "garage", "maxed", "foot", "menu", "nuke", "help", "free", "flight", "combat", "auto", "land", "perf", "nukeperf", "frontperf", "look"]:
		if only == g or (only == "" and not "perf" in g and g != "look"):
			await call("_test_" + g)
	if shots:
		print("fps %d  draw calls %d" % [Engine.get_frames_per_second(), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)])
	print("DONE %s fails=%d" % [only, fails])
	get_tree().quit(fails)

func _test_drive() -> void:
	var car: RigidBody3D = main.car
	await wait(1.5)
	check("rests on wheels", car.grounded == 4 and car.linear_velocity.length() < 0.3, "y=%.2f" % car.global_position.y)
	await shot("1_start")
	place(Vector3(-20, 0.7, 390), 0.0, 0.0, {"throttle": 1.0})
	var t := 0.0
	while car.forward_speed() < 27.8 and t < 15.0:
		await wait(0.1)
		t += 0.1
	check("0-100 km/h", t < 9.0, "%.1fs" % t)
	await wait(6.0)
	check("top speed & straight", absf(car.global_position.x + 20.0) < 1.0, "%.0f km/h" % (car.forward_speed() * 3.6))
	place(Vector3(-20, 0.7, 390), 0.0, 25.0, {"throttle": 1.0, "steer": 1.0})
	await wait(1.0)
	check("corners without tipping", car.global_basis.y.y > 0.9, "yaw rate %.2f" % car.angular_velocity.y)
	place(Vector3(-20, 0.7, 390), 0.0, 25.0, {"throttle": 0.6, "steer": 0.7, "handbrake": true})
	await wait(0.8)
	check("handbrake drifts", car.slip > 0.28, "slip %.2f" % car.slip)

func _test_loops() -> void:
	var car: RigidBody3D = main.car
	for entry: Array in [[24.0, 0.0], [32.0, 0.0], [32.0, 2.0], [48.0, 0.0], [28.0, -2.5]]:
		place(Vector3(54.5 + entry[1], 0.7, -20), 0.0, entry[0], {"throttle": 1.0})
		var peak := 0.0
		var shot_done := false
		for i in 60:
			await wait(0.1)
			peak = maxf(peak, car.global_position.y)
			if entry[0] == 32.0 and entry[1] == 0.0 and not shot_done and car.global_position.y > 12.0:
				shot_done = true
				await shot("2_loop")
			if has("LOOP"):
				break
		check("loop @%d km/h offset %.1f" % [entry[0] * 3.6, entry[1]], has("LOOP"), "peak %.1f end %s" % [peak, car.global_position])

func _test_jumps() -> void:
	var car: RigidBody3D = main.car
	place(Vector3(60, 0.7, 120), 0.0, 32.0, {"throttle": 0.0})
	await wait(1.4)
	await shot("3_air")
	await wait(3.0)
	check("street kicker airtime", has("AIR"), str(main.score.history))
	place(Vector3(-50, 0.8, 295), 0.0, 40.0, {"throttle": 1.0, "boost": true, "pitch": 0.0})
	car.boost = 1.0
	while car.global_position.z > 241.0 and car.global_position.y > -1.0:
		await wait(0.02)
	car.bot = {"pitch": -1.0}
	var top := 0.0
	var snapped := false
	for i in 400:
		await get_tree().physics_frame
		top = maxf(top, car.global_position.y)
		if main.score._rot.x > 2.6 and not snapped:
			snapped = true
			await shot("4_megaflip")
		if main.score._rot.x > 5.3:
			break
	print("  flip: rot %.1f air %.2f top %.1f y %.1f" % [main.score._rot.x, main.score.air, top, car.global_position.y])
	car.bot = {"throttle": 0.0}
	await wait(2.0)
	print("  after: up %.2f grounded %d %s" % [car.global_basis.y.y, car.grounded, car.global_position])
	await wait(2.0)
	check("mega ramp flip", has("FLIP"), "%s at %s" % [main.score.history, car.global_position])
	place(Vector3(-60, 0.7, 0), 0.0, 30.0, {"throttle": 1.0})
	await wait(2.4)
	await shot("5_rooftop")
	await wait(2.6)
	check("rooftop jump clears street", car.global_position.z < -112.0 and has("AIR"), "%s %s" % [car.global_position, main.score.history])

func _test_crowd() -> void:
	var car: RigidBody3D = main.car
	place(Vector3(70.5, 0.7, -260), 0.0, 24.0, {"throttle": 0.6})
	for i in 6:
		main.crowd.spawn_at(Vector3(70.5 + (i % 2) * 0.8, 0.05, -290 - i * 5.0))
	await wait(1.6)
	await shot("6_bonk")
	await wait(1.0)
	check("npc killstreak", main.score.streak >= 3 and has("BONK"), str(main.score.history))
	check("ragdolls hold together", _ragdolls_ok(), "%d ragdolls" % main.crowd.ragdolls.size())
	var before: int = main.score.coins
	car.bot = {"throttle": -0.7}
	while car.forward_speed() > 2.0:
		await wait(0.02)
	print("  stopped at z=%.0f, combo %d" % [car.global_position.z, main.score.combo])
	car.bot = {"throttle": 0.0}
	await wait(6.0)
	check("combo banks into coins", main.score.coins > before, "%d coins" % main.score.coins)

func _test_beach() -> void:
	var car: RigidBody3D = main.car
	main.score.coins = 0
	main.score.combo = 1000
	main.score.mult = 4
	main.score.bust()
	check("a wreck only costs a quarter", main.score.coins == 30 and main.score.combo == 0, "%d coins kept" % main.score.coins)
	place(Vector3(20, 0.7, 0), -PI / 2, 0.0, {"throttle": 0.0})
	car.teleport(Transform3D(Basis(Vector3.UP, 0.5), Vector3(115, 1.0, 120)))
	main.cam.snap()
	await wait(1.0)
	await shot("7_beach")
	car.teleport(Transform3D(Basis(Vector3.UP, -1.2), Vector3(100, 1.0, 120)))
	main.cam.snap()
	await wait(1.0)
	await shot("8_sun")
	place(Vector3(170, 2, 0), 0.0, 0.0, {"throttle": 0.0})
	await wait(3.0)
	check("water respawn", car.global_position.x < 130.0, str(car.global_position))

func _test_garage() -> void:
	var car: RigidBody3D = main.car
	var g: Node3D = main.garage
	place(Vector3(66, 0.7, 196), 0.6, 0.0, {"throttle": 0.0})
	await wait(0.8)
	await shot("9_garage_outside")
	place(Vector3(48, 0.7, 150), PI / 2, 12.0, {"throttle": 0.3})
	while car.global_position.x > 23.5 and car.global_position.y > 0.0:
		await wait(0.02)
	car.bot = {"handbrake": true, "throttle": -1.0}
	var t := 0.0
	while not g.is_open and t < 3.0:
		await wait(0.02)
		t += 0.02
	car.bot = {"throttle": 0.0}
	check("stopping on the pad opens the shop", g.is_open, "%.1fs pos %s speed %.1f grounded %d up %.2f" % [t, car.global_position, car.linear_velocity.length(), car.grounded, car.global_basis.y.y] + " ragdolls %d" % main.crowd.ragdolls.size())
	main.score.coins = 150
	check("buying works and charges", g.buy("engine") and g.buy("engine") and main.score.coins == 10 and car.stats.top_speed == 42.0, "%d coins left" % main.score.coins)
	check("cannot overspend", not g.buy("tyres") and car.levels.tyres == 0 and main.score.coins == 10)
	main.score.coins = 0
	main.toggle_money()
	check("infinite money buys for free", g.buy("tyres") and main.score.coins == 0)
	main.toggle_money()
	car.levels.tyres = 0
	main.score.coins = 260
	g.buy("hop")
	g.buy("ram")
	g.buy("nitro")
	g.buy("air")
	g._shop.refresh()
	await wait(3.0)
	check("shop panel fits the screen", g._shop.fits(), str(g._shop._panel.get_global_rect()))
	await shot("10_shop")
	car.levels = main.Up.fresh()
	main.score.coins = 0
	main.load_game()
	check("save and reload", car.levels.engine == 2 and car.levels.hop == 1 and main.score.coins == 100, str(car.levels))
	DirAccess.remove_absolute(main.save_path)
	g.close()
	await wait(0.5)
	check("closing does not reopen", not g.is_open and not car.freeze and car.grounded == 4)
	car.bot = {"throttle": 1.0}
	await wait(2.5)
	check("drives out to the street", car.global_position.x > 40.0, str(car.global_position))
	place(Vector3(-20, 0.7, 390), 0.0, 20.0, {"throttle": 0.3, "hop": true})
	await wait(0.1)
	car.bot = {"throttle": 0.3}
	var top := 0.0
	for i in 60:
		await get_tree().physics_frame
		top = maxf(top, car.global_position.y)
	check("hop jets", top > 1.3, "peak %.1f m" % top)

func _test_maxed() -> void:
	var car: RigidBody3D = main.car
	for k: String in car.levels:
		car.levels[k] = 5
	car.apply_levels()
	place(Vector3(-20, 0.7, 390), 0.0, 40.0, {"throttle": 1.0, "boost": true})
	await wait(3.0)
	check("maxed car boosts straight", car.global_basis.y.y > 0.98 and absf(car.global_position.x + 20.0) < 1.0, "%d km/h" % int(car.forward_speed() * 3.6))
	for speed: float in [30.0, 50.0, 65.0]:
		place(Vector3(54.5, 0.7, -10), 0.0, speed, {"throttle": 1.0})
		for i in 50:
			await wait(0.1)
			if has("LOOP"):
				break
		check("maxed car loops @%d km/h" % int(speed * 3.6), has("LOOP"), str(car.global_position))
	place(Vector3(-20, 0.7, 390), 0.0, 45.0, {"throttle": 1.0, "steer": 0.7})
	await wait(0.6)
	check("maxed car corners flat", car.global_basis.y.y > 0.9)

func _press(action: String) -> void:
	Input.action_press(action)
	await get_tree().process_frame
	await get_tree().process_frame
	Input.action_release(action)
	await get_tree().process_frame

func _test_menu() -> void:
	var net: Node = main.net
	await wait(1.0)
	await _press("multiplayer")
	check("menu opens in the car", net.menu != null and not main.car.driven)
	await _press("multiplayer")
	check("N closes it again", net.menu == null and main.car.driven)
	main.get_out()
	await _press("multiplayer")
	check("menu opens on foot", net.menu != null and main.walker.frozen)
	await _press("pause")
	check("ESC closes it", net.menu == null and not main.walker.frozen and not get_tree().paused)
	main.get_in()
	main.garage.open()
	await wait(0.3)
	await _press("multiplayer")
	check("menu opens in the garage", net.menu != null and not main.garage.is_open)
	await _press("multiplayer")
	await _press("pause")
	check("game is paused", get_tree().paused)
	await _press("multiplayer")
	check("menu opens when paused", net.menu != null)
	await _press("multiplayer")
	check("and nothing stays paused", net.menu == null and not get_tree().paused)
	var f: Node3D = await _go_front()
	f.hud.card("", 0.01)
	await _press("multiplayer")
	await shot("50_menu_plane")
	check("menu opens in the plane", net.menu != null and get_tree().paused)
	await _press("aimbot")
	check("typing does not work the plane", not f.aimbot)
	await _press("multiplayer")
	check("back to flying", net.menu == null and not get_tree().paused)
	await _press("pause")
	await _press("multiplayer")
	check("menu opens from the pause card", net.menu != null and not main._card_up)
	await _press("multiplayer")

## Real time, needs a window: frame times from launch until the cloud is up.
func _test_nukeperf() -> void:
	place(Vector3(-20, 0.7, 380), 0.0, 0.0, {"throttle": 0.0})
	await get_tree().create_timer(2.0).timeout
	for label: String in ["before", "during nuke"]:
		if label != "before":
			main.launch_nuke()
		var times: Array[float] = []
		var last := Time.get_ticks_usec()
		var end := last + (4000000 if label == "before" else 10000000)
		while last < end:
			await get_tree().process_frame
			var now := Time.get_ticks_usec()
			times.append((now - last) / 1000.0)
			last = now
		times.sort()
		print("  %s: %.0f fps average, slowest 1%% %.0f ms, worst %.0f ms" % [label, times.size() * 1000.0 / times.reduce(func(a: float, b: float) -> float: return a + b), times[int(times.size() * 0.99)], times[-1]])

func _test_nuke() -> void:
	place(Vector3(-20, 0.7, 380), 0.0, 0.0, {"throttle": 0.0})
	await wait(1.0)
	main.launch_nuke()
	check("one at a time", main.nuke_wait > 0.0)
	var n: Node3D = main.game.get_children().filter(func(c: Node) -> bool: return c.get_script() == main.Nuke)[0]
	var t := 0.0
	while n.age < 0.0 and t < 8.0:
		await wait(0.1)
		t += 0.1
	check("nuke lands", n.age >= 0.0, "%.1fs at %s" % [t, n.global_position])
	var top := 0.0
	var high := 0.0
	for i in 40:
		await wait(0.05)
		top = maxf(top, main.car.linear_velocity.length())
		high = maxf(high, main.car.global_position.y)
	await shot("51_nuke_miami")
	check("shock wave throws the car", top > 15.0 and high > 2.0, "%.0f m/s, %.1f m up" % [top, high])
	await wait(1.0)
	check("bonks a crowd", has("NUKED"), str(main.score.history))
	await wait(1.5)
	await shot("52_nuke_cloud")
	await wait(4.0)
	check("car survives", main.car.global_position.is_finite() and main.car.global_position.y > -3.0, str(main.car.global_position))
	var f: Node3D = await _go_front()
	var p: Node3D = f.player
	f.hud.card("", 0.01)
	f.drop_nuke()
	check("not on the ground", f.nukes == 1)
	p.landed = false
	p.position = Vector3(0, 260, 100)
	p.basis = Basis()
	p.speed = 45.0
	p.throttle = 1.0
	f.bot = {"pitch": 0.0}
	await wait(0.2)
	var foes: int = f.enemies.size()
	f.drop_nuke()
	check("nuke leaves the plane", f.nukes == 0 and foes == 2)
	for i in 250:
		await wait(0.1)
		if f.enemies.is_empty():
			break
	await shot("53_nuke_front")
	check("nuke clears the sky", f.kills == 2 and f.sortie == 1, "kills %d" % f.kills)
	await wait(1.0)
	check("you can outrun it", not f.dead and not p.falling, "hp %.0f" % p.hp)
	p.repair()
	f.nukes = 1
	p.position = Vector3(0, 90, 300)
	f.drop_nuke()
	p.speed = 0.0
	f.bot = {"pitch": 1.0, "lever": -1.0}
	for i in 60:
		await wait(0.1)
		p.speed = minf(p.speed, 6.0)
		p.position.y = maxf(p.position.y, 60.0)
		if p.falling:
			break
	check("hang around and it gets you", p.falling)

func _test_help() -> void:
	main.toggle_help()
	await shot("40_help_car")
	check("help opens and pauses", main.help != null and get_tree().paused)
	main.toggle_help()
	check("help closes", main.help == null and not get_tree().paused)
	var f: Node3D = await _go_front()
	f.hud.card("", 0.01)
	main.toggle_help()
	await shot("41_help_plane")
	main.toggle_help()

func _test_foot() -> void:
	place(Vector3(112, 0.7, 180), 0.0, 0.0, {"throttle": 0.0})
	await wait(0.6)
	main.get_out()
	await wait(0.4)
	check("gets out beside the car", main.walker.is_on_floor() and not main.car.driven, str(main.walker.global_position))
	main.walker.bot = {"go": 1.0}
	await wait(1.0)
	check("strolls at the crowd's pace", absf(main.walker.velocity.length() - 1.7) < 0.2 and not main.walker.wild(), "%.1f m/s" % main.walker.velocity.length())
	await wait(2.5)
	await shot("11_on_foot")
	check("walks to the plane", main.walker.global_position.distance_to(main.PLANE_AT) < 5.5, str(main.walker.global_position))
	main.walker.bot = {}
	# a car comes at us: hands off the keys, we should bolt like a pedestrian
	var stood: Vector3 = main.walker.global_position
	main.walker.alarm(stood + Vector3(0, 0, -10), Vector3(0, 0, -20), false)
	check("ignores a car driving away", main.walker.panic == 0.0)
	main.walker.alarm(stood + Vector3(0, 0, -10), Vector3(0, 0, 20), false)
	await wait(1.0)
	await shot("12_panic")
	check("panics and runs from a car", main.walker.panic > 0.0 and main.walker.wild() and main.walker.global_position.z > stood.z + 2.0 and main.walker.parts.arm_l.rotation.x > 1.5, "ran %.1f m" % (main.walker.global_position.z - stood.z))
	await wait(4.0)
	check("calms down", main.walker.panic == 0.0 and not main.walker.wild())
	check("dressed like a pedestrian", main.walker.look.shirt in main.walker.Npc.CLOTHES)
	main.score.coins = 5
	main.enter_front()
	await wait(1.0)
	check("1917 loads, Miami sleeps", main.front != null and not main.game.is_inside_tree() and main.front.player.landed)
	main.leave_front(70)
	await wait(0.5)
	check("comes back with coins", main.game.is_inside_tree() and main.score.coins == 75 and main.cam.current)
	main.get_in()
	main.car.bot = {"throttle": 1.0}
	main.car.teleport(Transform3D(Basis(), Vector3(-20, 0.7, 390)))
	await wait(2.0)
	check("car still drives after the war", main.car.forward_speed() > 10.0)
	DirAccess.remove_absolute(main.save_path)

func _test_free() -> void:
	var car: RigidBody3D = main.car
	car.levels.engine = 2
	car.apply_levels()
	main.net.free_play(true)
	check("free play maxes the car", car.levels.engine == 5 and car.levels.hop == 5 and car.stats.top_speed == 51.0)
	main.save_game()
	place(Vector3(-20, 0.7, 390), 0.0, 30.0, {"throttle": 1.0, "boost": true})
	await wait(6.0)
	check("boost never runs out", car.boost > 0.99 and car.boosting)
	main.score.combo = 500
	main.score.bust()
	check("wrecks cost nothing", main.score.combo == 500)
	main.score.combo = 0
	for i in main.SPOTS.size():
		car.bot = {"throttle": 0.0}
		main.go_to_spot(i)
		await wait(0.8)
		check("spot %d is clear" % (i + 1), car.grounded == 4 and car.global_basis.y.y > 0.99 and car.global_position.distance_to(main.SPOTS[i][0]) < 0.6, str(car.global_position))
		if i == 2:
			await shot("33_free")
	# the mega ramp spot has to be a usable run-up
	main.go_to_spot(2)
	car.bot = {"throttle": 1.0, "boost": true}
	await wait(3.2)
	check("mega ramp spot launches you", car.global_position.y > 6.0 or has("AIR"), str(car.global_position))
	main.net.free_play(false)
	check("real car comes back", car.levels.engine == 2 and car.levels.hop == 0 and not car.free_play)
	main.load_game()
	check("save kept the real upgrades", car.levels.engine == 2 and car.levels.hop == 0)
	DirAccess.remove_absolute(main.save_path)

func _go_front() -> Node3D:
	main.get_out()
	main.enter_front()
	await wait(0.5)
	return main.front

func _test_flight() -> void:
	var f: Node3D = await _go_front()
	var p: Node3D = f.player
	f.bot = {"lever": 1.0}
	await wait(5.6)
	await shot("12_airfield")
	f.bot = {"lever": 1.0, "pitch": 0.45}
	var t := 0.0
	while p.landed and t < 8.0:
		await wait(0.05)
		t += 0.05
	check("takes off before the strip ends", not p.landed and p.position.z > 650.0, "z=%.0f speed %.0f" % [p.position.z, p.speed])
	f._clear_enemies()
	f.sortie = 0
	f.going_home = true
	await wait(1.2)
	f.bot = {"lever": 1.0, "pitch": 0.0}
	await wait(6.0)
	check("climbs and cruises", f.altitude() > 25.0 and p.speed > 28.0, "alt %.0f speed %.0f" % [f.altitude(), p.speed])
	var head: Vector3 = -p.basis.z
	f.bot = {"roll": 1.0}
	await wait(0.5)
	f.bot = {"pitch": 0.6}
	await wait(1.5)
	var now: Vector3 = -p.basis.z
	check("banks to the right", head.signed_angle_to(now, Vector3.UP) < -0.3, "%.2f rad" % head.signed_angle_to(now, Vector3.UP))
	p.position = Vector3(0, 300, 0)
	p.basis = Basis()
	p.throttle = 0.0
	p.speed = 26.0
	f.bot = {"pitch": 0.6}
	var stalled := false
	for i in 300:
		await get_tree().physics_frame
		stalled = stalled or p.stalled
	f.bot = {"lever": 1.0}
	await wait(6.0)
	check("stalls, then recovers", stalled and not p.stalled and not p.crashed, "speed %.0f alt %.0f" % [p.speed, f.altitude()])
	p.basis = Basis(Vector3.RIGHT, -0.12)
	p.position = Vector3(0, 14, 1120)
	p.speed = 30.0
	p.throttle = 0.0
	f.bot = {"lever": -1.0, "pitch": 0.0}
	t = 0.0
	while not (p.landed and p.speed < 1.0) and not p.crashed and t < 20.0:
		await wait(0.1)
		t += 0.1
	await wait(0.2)
	check("lands and can climb out", p.landed and f.can_leave() and p.hp == 100.0, "z=%.0f after %.0fs" % [p.position.z, t])
	p.landed = false
	p.position = Vector3(300, 60, 0)
	p.basis = Basis(Vector3.RIGHT, -1.2)
	p.speed = 60.0
	await wait(2.0)
	await shot("15_crash")
	check("flying into the mud kills the pilot", f.dead and f.fallen.size() == 1)
	await wait(3.0)
	await shot("16_card")
	f.next_pilot()
	await wait(0.3)
	check("next pilot takes over", not f.dead and f.player.landed and f.player != p)

## The autopilot has to fly a whole sortie by itself: take off, win, come home, land.
func _test_auto() -> void:
	var f: Node3D = await _go_front()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seed="):
			seed(int(a.trim_prefix("--seed=")))
	f.autopilot = true
	f.aimbot = true
	var t := 0.0
	var won := 0.0
	var landed := false
	while t < 400.0 and not landed:
		await wait(0.25)
		t += 0.25
		if f.dead and f._dead_t > 2.7:
			f.next_pilot()
		if won == 0.0 and f.sortie == 1:
			won = t
			print("  sortie won at %.0fs, pilots lost %d" % [t, f.fallen.size()])
		landed = f.sortie == 1 and not f.airborne and not f.dead
	check("autopilot wins the sortie", f.sortie >= 1, "%.0fs, lost %d, kills %d" % [won, f.fallen.size(), f.kills])
	check("autopilot lands at home", landed and f._at_home(), "at %.0fs, lost %d, %s" % [t, f.fallen.size(), f.player.position])
	f.bot = {"roll": 1.0}
	f.autopilot = true
	var had: float = f.player.roll
	await wait(0.1)
	check("the stick overrides it", f.player.roll == 1.0 and had != 1.0)
	f.bot = {}

## Down the runway from the south, then from the north.
func _test_land() -> void:
	var f: Node3D = await _go_front()
	var p: Node3D = f.player
	for from: float in [1.0, -1.0]:
		var label := "south" if from > 0.0 else "north"
		p.landed = false
		f.airborne = true
		f.going_home = true
		f._final_leg = false
		p.repair()
		p.position = Vector3(150, 220, f.HOME.z + from * 750.0)
		p.basis = Basis.looking_at(Vector3(0, 0, -from))
		p.speed = 40.0
		p.throttle = 1.0
		f.autopilot = true
		var t := 0.0
		while t < 120.0 and f.airborne and not f.dead:
			await wait(0.25)
			t += 0.25
		var heading: float = -p.basis.z.z * -from
		check("lands from the %s" % label, not f.dead and p.landed and not f.airborne and heading > 0.95, "%.0fs, stopped at %s" % [t, p.position])
		f.autopilot = false
		# by hand: long and fast, so it rolls right past the far end of the strip
		p.landed = false
		f.airborne = true
		f.going_home = true
		p.position = Vector3(6, f.ground(6, f.HOME.z - from * 200.0) + 4.0, f.HOME.z - from * 200.0)
		p.basis = Basis.looking_at(Vector3(0, -0.06, -from).normalized())
		p.speed = 34.0
		p.throttle = 0.0
		f.bot = {"pitch": 0.0, "lever": -1.0}
		t = 0.0
		while t < 25.0 and f.airborne and not f.dead:
			await wait(0.25)
			t += 0.25
		check("long landing from the %s still counts" % label, not f.dead and not f.airborne, "stopped at %s" % p.position)
		f.bot = {}

func _test_combat() -> void:
	var f: Node3D = await _go_front()
	var p: Node3D = f.player
	p.landed = false
	p.position = Vector3(0, 220, 150)
	p.basis = Basis()
	p.speed = 45.0
	p.throttle = 1.0
	f.bot = {"pitch": 0.0}
	await wait(0.1)
	check("sortie spawns enemies", f.enemies.size() == 2)
	# leave the player helpless for a while: the enemy must find and hit them
	var low := 100.0
	var pts := {}
	for i in 100:
		await wait(0.3)
		low = minf(low, p.hp)
		p.position = Vector3(p.position.x, 220, clampf(p.position.z, -300, 300))
		if i == 14:
			await shot("13_dogfight")
		if low < 85.0:
			break
	check("enemies attack the player", low < 100.0, "hp %.0f" % low)
	for e: Node3D in f.enemies:
		check("enemy stays airborne", e.position.y > 30.0 and e.position.is_finite(), str(e.position))
	p.repair()
	p.falling = false
	# park the player on a tail and shoot
	var shots_fired := 0
	for round_i in 2:
		if f.enemies.is_empty():
			break
		var e: Node3D = f.enemies[0]
		for i in 900:
			if not is_instance_valid(e) or e.falling:
				break
			p.position = e.position + e.basis.z * 45.0
			p.basis = Basis.looking_at((e.position + e.velocity * 0.12 - p.position).normalized())
			p.speed = 42.0
			p.repair()
			f.bot = {"fire": i % 160 < 110}
			await get_tree().physics_frame
			shots_fired += 1
			if i == 90 and round_i == 0:
				await shot("14_guns")
		check("shoots enemy %d down" % (round_i + 1), not is_instance_valid(e) or e.falling, "%d ticks" % shots_fired)
		if is_instance_valid(e) and round_i == 0:
			p.position = e.position + Vector3(0, 6, 40)
			await wait(1.0)
			await shot("14b_burning")
		f.bot = {"pitch": 0.0}
		for i in 40:
			p.position.y = 220.0
			p.basis = Basis()
			p.repair()
			await wait(0.5)
			if not is_instance_valid(e) or not e in f.enemies:
				break
	await wait(0.2)
	check("sortie completes and pays", f.sortie == 1 and f.going_home and f.coins == 200 and f.kills == 2, "%d coins %d kills" % [f.coins, f.kills])
	f.going_home = false
	f._launch_sortie()
	var b: Node3D = f.balloons[0]
	p.position = b.position + Vector3(0, 0, 130)
	p.basis = Basis()
	p.speed = 30.0
	f.bot = {"fire": true}
	for i in 260:
		p.repair()
		p.position = b.position + Vector3(0, 0, 130) if is_instance_valid(b) else p.position
		p.basis = Basis()
		await get_tree().physics_frame
		if i == 60:
			await shot("17_balloon")
		if not is_instance_valid(b):
			break
	await wait(0.3)
	await shot("18_balloon_burns")
	check("balloon burns", f.balloons.size() == 1)
	p.repair()
	f._clear_enemies()
	f.balloons.clear()
	f.going_home = true
	p.position = Vector3(0, 300, 700)
	p.heat = 0.99
	f.bot = {"fire": true}
	await wait(0.4)
	check("guns jam", p.jam_left > 0)
	f.bot = {"hammer": true}
	await wait(0.2)
	check("hammering clears the jam", p.jam_left == 0 and p.ammo < p.FULL_AMMO + 1)
	for r: float in [0.05, 0.05, 0.05, 0.05, 0.05, 0.05, 0.2, 0.3, 0.4]:
		f._break_something(r)
	check("parts break", not p.running() and p.leak > 0.0 and p.cables < 1.0 and p.wounds == 1 and f.oil > 0.5)
	p.repair()
	p.wounds = 1
	p.blood = 0.004
	f.bot = {"pitch": 0.0}
	await wait(1.0)
	check("bleeding out kills", p.falling)
	p.falling = false
	p.repair()
	p.basis = Basis()
	f.cockpit = true
	await wait(0.3)
	await shot("19_cockpit")

## Screenshots only: title card, low pass over the trenches, cockpit, death card.
func _test_look() -> void:
	var f: Node3D = await _go_front()
	await shot("20_title")
	var p: Node3D = f.player
	p.landed = false
	p.position = Vector3(0, 75, 330)
	p.speed = 42.0
	p.throttle = 1.0
	f.bot = {"fire": true}
	await wait(1.0)
	f.hud.card("", 0.01)
	await wait(1.7)
	await shot("21_trenches")
	f.cockpit = true
	await wait(0.3)
	await shot("22_cockpit")
	f.cockpit = false
	p.position = Vector3(20, 24, 225)
	p.basis = Basis(Vector3.RIGHT, -0.08)
	p.speed = 38.0
	f.bot = {"pitch": 0.05}
	f.infantry._muster()
	f.oil = 0.3
	p.engine = 0.6
	p.wounds = 1
	p.blood = 0.7
	for i in 25:
		p.pock()
	await wait(1.4)
	await shot("22b_low")
	p.position.y = 90.0
	p.hurt(200.0)
	f._shed(p)
	await wait(1.0)
	await shot("23_going_in")
	while not f.dead:
		await wait(0.1)
	await wait(2.8)
	await shot("24_death")

func _test_frontperf() -> void:
	var f: Node3D = await _go_front()
	var p: Node3D = f.player
	p.landed = false
	p.position = Vector3(0, 90, 200)
	p.speed = 40.0
	p.throttle = 1.0
	f.bot = {"pitch": 0.0}
	await get_tree().create_timer(1.0).timeout
	var n := 0
	var worst := 0
	var start := Time.get_ticks_usec()
	var last := start
	while Time.get_ticks_usec() - start < 6000000:
		await get_tree().process_frame
		p.position.y = 90.0
		p.hp = 100.0
		var now := Time.get_ticks_usec()
		worst = maxi(worst, now - last)
		last = now
		n += 1
	print("perf front: %.0f fps avg, worst frame %.1f ms" % [n / 6.0, worst / 1000.0])

## Real-time frame rate; run alone and without --fixed-fps: `--only=perf`.
func _test_perf() -> void:
	for spot: Array in [["strip"], ["downtown"]]:
		place(Vector3(64, 0.7, 380) if spot[0] == "strip" else Vector3(-100, 0.7, 95), 0.0, 25.0, {"throttle": 0.5})
		await get_tree().create_timer(1.0).timeout
		var worst := 0.0
		var n := 0
		var start := Time.get_ticks_usec()
		var last := start
		while Time.get_ticks_usec() - start < 5000000:
			await get_tree().process_frame
			var now := Time.get_ticks_usec()
			worst = maxf(worst, (now - last) / 1000.0)
			last = now
			n += 1
		print("perf %s: %.0f fps avg, worst frame %.1f ms, window %s" % [spot[0], n / 5.0, worst, DisplayServer.window_get_size()])

func _ragdolls_ok() -> bool:
	for r: Node3D in main.crowd.ragdolls:
		if not is_instance_valid(r):
			continue
		for b: RigidBody3D in r.bodies.values():
			if b.global_position.distance_to(r.bodies.torso.global_position) > 1.5:
				return false
	return main.crowd.ragdolls.size() > 0
