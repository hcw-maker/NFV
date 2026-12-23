extends Node
## Two-player LAN play. Each machine owns its own vehicle and streams it; the
## shooter decides hits, the victim applies the damage. Must be named "Net".

signal joined
signal left
signal duel_over(won: bool, mine: int, theirs: int)

const Car = preload("res://scripts/car.gd")
const Npc = preload("res://scripts/npc.gd")
const Up = preload("res://scripts/upgrades.gd")
const Ragdoll = preload("res://scripts/ragdoll.gd")
const Biplane = preload("res://scripts/biplane.gd")
const Firewall = preload("res://scripts/firewall.gd")
const Menu = preload("res://scripts/net_menu.gd")
const VERSION := 3
const PORT := 24817
const FIND_PORT := 24818
const RATE := 1.0 / 30.0
const STATE_SIZE := 18
enum { IN_CAR, ON_FOOT, IN_PLANE }
enum { NONE, STUNT, DOGFIGHT, FREE_ON, FREE_OFF, COOP }
enum { SCOUT, ACE, BALLOON }

var main: Node3D
var port := PORT
var find_port := FIND_PORT
var my_name := "PLAYER"
var rival_name := "RIVAL"
var status := ""
var connected := false
var hosting := false
var found := {}            # ip -> {name, seen}
var menu: CanvasLayer
# duel
var duel := NONE
var clock := 0.0
var countdown := 0.0
var need := 5
var my_points := 0
var rival_points := 0
var _start_total := 0
var _final_mine := -1
var _final_theirs := -1
# rival
var state := PackedFloat32Array()
var state_age := 0.0
var rival_car: RigidBody3D
var rival_body: Node3D
var rival_doll: Node3D
var _parts := {}
var _look := {}
var _outfit := -1
var _stride := 0.0
var _honk_t := 0.0
var _ear_t := 0.0
var _tag: Label3D
var _send_t := 0.0
var _bump_t := 0.0
var _steal_t := 0.0
var _nuked_at := -10000
var _greet_t := 0.0       # waiting for the other side to introduce itself
var _beacon: PacketPeerUDP
var _beacon_t := 0.0
var _ear: PacketPeerUDP
var _board: Label
var firewall: Node

func _ready() -> void:
	my_name = "PLAYER %d" % (randi() % 900 + 100)
	multiplayer.peer_connected.connect(_on_peer)
	# deferred: replacing the peer from inside its own signal crashes the engine
	multiplayer.peer_disconnected.connect(func(_id: int) -> void: _drop.call_deferred("%s left the game" % rival_name))
	multiplayer.connection_failed.connect(func() -> void: _drop.call_deferred("Could not connect. Same wifi? Firewall?"))
	multiplayer.server_disconnected.connect(func() -> void: _drop.call_deferred("The host closed the game"))
	firewall = Firewall.new()
	add_child(firewall)
	var layer := CanvasLayer.new()
	layer.layer = 8
	add_child(layer)
	_board = Label.new()
	_board.add_theme_font_size_override("font_size", 34)
	_board.add_theme_constant_override("outline_size", 10)
	_board.add_theme_color_override("font_outline_color", Color("1c0f33"))
	_board.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	layer.add_child(_board)
	_board.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_board.offset_left = -500
	_board.offset_right = 500
	_board.offset_top = 215

static func clean(s: String) -> String:
	var out := ""
	for c in s.strip_edges().left(16):
		if c.unicode_at(0) >= 32:
			out += c
	return out if out != "" else "PLAYER"

# --- connecting --------------------------------------------------------------

func host() -> bool:
	close()
	var p := ENetMultiplayerPeer.new()
	var err := p.create_server(port, 1)
	if err != OK:
		status = "Could not host: is another copy already hosting?"
		return false
	multiplayer.multiplayer_peer = p
	hosting = true
	listen(false)
	status = "Waiting for player 2..."
	_beacon = PacketPeerUDP.new()
	_beacon.set_broadcast_enabled(true)
	if not "--nettest" in OS.get_cmdline_user_args():
		firewall.open(port)
	return true

func join(address: String) -> bool:
	address = address.strip_edges()
	if not address.is_valid_ip_address():
		status = "That is not an IP address"
		return false
	close()
	var p := ENetMultiplayerPeer.new()
	if p.create_client(address, port) != OK:
		status = "Could not connect"
		return false
	multiplayer.multiplayer_peer = p
	status = "Connecting to %s..." % address
	return true

func close() -> void:
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		multiplayer.multiplayer_peer.close()
	_drop("")

func _drop(why: String) -> void:
	var was := connected
	connected = false
	hosting = false
	_greet_t = 0.0
	_beacon = null
	status = why
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	if duel != NONE:
		_end_duel(false)
	_clear_rival()
	if was:
		main.return_own_car()
		if why != "":
			main.say(why.to_upper(), Color("ff7ac4"))
		left.emit()

func _on_peer(_id: int) -> void:
	_beacon = null
	_greet_t = 5.0
	_hello.rpc(VERSION, my_name, _levels())

func _wrong_version() -> void:
	close()
	status = "You two have different versions. Both need the latest from GitHub"

func my_paint() -> int:
	return 1 if connected and not hosting else 0

func _levels() -> PackedInt32Array:
	var out := PackedInt32Array()
	for k in Up.ORDER:
		out.append(main.car.levels[k])
	return out

func share_levels() -> void:
	if connected:
		_hello.rpc(VERSION, my_name, _levels())

@rpc("any_peer", "call_remote", "reliable")
func _hello(version: int, who: String, levels: PackedInt32Array) -> void:
	if version != VERSION:
		_wrong_version.call_deferred()
		return
	rival_name = clean(who)
	_greet_t = 0.0
	if not connected:
		connected = true
		_make_rival()
		status = "Playing with %s" % rival_name
		get_tree().paused = false   # the world cannot stop once someone is in it
		main.say("%s JOINED" % rival_name, Color("3dffa8"))
		joined.emit()
	_tag.text = rival_name
	if levels.size() == Up.ORDER.size():
		for i in levels.size():
			rival_car.levels[Up.ORDER[i]] = clampi(levels[i], 0, Up.MAX_LEVEL)
		rival_car.apply_levels()

## Finds hosts on this wifi. Runs only while the menu is open.
func listen(on: bool) -> void:
	if not on:
		_ear = null
		return
	if _ear == null:
		_ear = PacketPeerUDP.new()
		if _ear.bind(find_port) != OK:
			_ear = null

func _discovery(dt: float) -> void:
	_ear_t -= dt
	if menu and _ear == null and not hosting and not connected and _ear_t <= 0.0:
		_ear_t = 1.0
		listen(true)
	if _beacon:
		_beacon_t -= dt
		if _beacon_t <= 0.0:
			_beacon_t = 1.0
			var msg := JSON.stringify({"nfv": VERSION, "name": my_name}).to_utf8_buffer()
			for to: String in ["255.255.255.255", "127.0.0.1"]:
				_beacon.set_dest_address(to, find_port)
				_beacon.put_packet(msg)
	if _ear:
		while _ear.get_available_packet_count() > 0:
			var raw := _ear.get_packet()
			var ip := _ear.get_packet_ip()
			if raw.size() > 200 or found.size() > 8:
				continue
			var d: Variant = JSON.parse_string(raw.get_string_from_utf8())
			if d is Dictionary and d.get("nfv") == float(VERSION) and d.get("name") is String:
				found[ip] = {"name": clean(d.name), "seen": Time.get_ticks_msec()}
	for ip: String in found.keys():
		if Time.get_ticks_msec() - found[ip].seen > 4000:
			found.erase(ip)

# --- streaming ---------------------------------------------------------------

func _physics_process(dt: float) -> void:
	_discovery(dt)
	_duel_tick(dt)
	if not connected:
		if _greet_t > 0.0:
			_greet_t -= dt
			if _greet_t <= 0.0:
				_wrong_version()
		return
	state_age += dt
	_steal_t -= dt
	_send_t -= dt
	_honk_t -= dt
	if Input.is_action_just_pressed("honk") and not menu:
		_honk_t = 0.2
	if _send_t <= 0.0:
		_send_t += RATE
		_state.rpc(_pack())
		if duel == COOP and hosting and main.front:
			_foes.rpc(main.front.pack_foes())
	_show_rival(dt)

func _pack() -> PackedFloat32Array:
	var mode := IN_CAR
	var n: Node3D = main.car
	var v := Vector3.ZERO
	var extra := 0.0
	var flags := 0
	if main.front:
		mode = IN_PLANE
		n = main.front.player
		v = n.velocity
		extra = n.throttle
		flags = (1 if n.firing and not n.landed and n.jam_left == 0 and n.ammo > 0 else 0) | (2 if n.falling else 0) | (4 if main.front.dead else 0) | (8 if n.hp < 50.0 else 0) | (16 if main.front.versus or main.front.coop else 0) | (64 if n.landed else 0) | (128 if main.front.airborne and not main.front.going_home else 0)
	elif main.walker:
		mode = ON_FOOT
		n = main.walker
		v = n.torso_velocity()
		extra = n.outfit_id
		flags = (1 if n.down else 0) | (2 if n.wild() else 0)
	else:
		v = n.linear_velocity
		extra = n.steer
		flags = (1 if n.boosting else 0) | (2 if n.slip > 0.25 else 0) | (4 if _honk_t > 0.0 else 0)
	if main.front and main.front.aimbot:
		flags |= 32
	var c: Transform3D = main.car.transform    # parked or not, where my car is
	var q := n.global_basis.get_rotation_quaternion()
	var p := n.global_position
	return PackedFloat32Array([mode, p.x, p.y, p.z, q.x, q.y, q.z, q.w, v.x, v.y, v.z, extra, flags, _points(), c.origin.x, c.origin.y, c.origin.z, c.basis.get_euler().y])

func _points() -> int:
	if duel == STUNT and countdown <= 0.0:
		return main.score.total - _start_total
	return my_points

@rpc("any_peer", "call_remote", "unreliable_ordered")
func _state(s: PackedFloat32Array) -> void:
	# never trust the wire: wrong size or non-finite numbers are thrown away
	if s.size() != STATE_SIZE:
		return
	for f in s:
		if not is_finite(f) or absf(f) > 1.0e8:
			return
	if absf(Quaternion(s[4], s[5], s[6], s[7]).length() - 1.0) > 0.1:
		return
	state = s
	state_age = 0.0
	if duel == STUNT:
		rival_points = int(s[13])

func rival_mode() -> int:
	return int(state[0]) if state.size() == STATE_SIZE else -1

func rival_flags() -> int:
	return int(state[12]) if state.size() == STATE_SIZE else 0

func rival_velocity() -> Vector3:
	return Vector3(state[8], state[9], state[10]).limit_length(150.0)

## Where the rival should be right now: last report plus dead reckoning.
func rival_xform() -> Transform3D:
	var q := Quaternion(state[4], state[5], state[6], state[7]).normalized()
	return Transform3D(Basis(q), Vector3(state[1], state[2], state[3]) + rival_velocity() * minf(state_age, 0.25))

func _make_rival() -> void:
	_clear_rival()
	rival_car = Car.new()
	rival_car.puppet = true
	rival_car.position = Vector3(0, -50, 0)
	rival_car.paint_id = 1 if hosting else 0
	main.car.set_paint(my_paint())
	main.game.add_child(rival_car)
	_tag = Label3D.new()
	_tag.font_size = 90
	_tag.pixel_size = 0.009
	_tag.outline_size = 24
	_tag.modulate = Color("8df3ff")
	_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_tag.position.y = 2.3
	rival_car.add_child(_tag)
	rival_body = Node3D.new()
	rival_body.visible = false
	main.game.add_child(rival_body)
	_outfit = -1
	_dress(0)

func _dress(id: int) -> void:
	if id == _outfit:
		return
	_outfit = id
	for c in rival_body.get_children():
		c.queue_free()
	_look = Npc.outfit(id)
	_parts = Npc.build_parts(rival_body, _look)

func _clear_rival() -> void:
	state = PackedFloat32Array()
	clear_ragdoll()
	for n: Node3D in [rival_car, rival_body]:
		if is_instance_valid(n):
			n.queue_free()
	rival_car = null
	rival_body = null

func _show_rival(dt: float) -> void:
	if state.is_empty() or main.front:
		return
	var mode := rival_mode()
	var xf := rival_xform()
	if mode != ON_FOOT:
		clear_ragdoll()
		rival_body.visible = false
	if mode == IN_CAR:
		rival_car.visible = true
		rival_car.puppet_step(xf, rival_velocity(), state[11], rival_flags(), dt)
		if main.walker:
			_run_over()
		else:
			_bump(dt)
	elif mode == ON_FOOT:
		_dress(int(state[11]))
		_rival_down(rival_flags() & 1 != 0, xf)
		rival_body.global_transform = rival_body.global_transform.interpolate_with(xf, minf(1.0, dt * 14.0))
		var pace := Vector2(state[8], state[10]).length()
		var wild := rival_flags() & 2 != 0
		_stride += dt * (15.0 if wild else 7.0) * clampf(pace / 1.7, 0.0, 1.0)
		Npc.pose(_parts, _stride, (1.0 if wild else 0.55) * clampf(pace / 1.7, 0.0, 1.0), wild)
	if mode != IN_CAR:
		# their car stays where they left it
		rival_car.visible = true
		rival_car.puppet_step(Transform3D(Basis(Vector3.UP, state[17]), Vector3(state[14], state[15], state[16])), Vector3.ZERO, 0.0, 0, dt)

# --- stealing ----------------------------------------------------------------

func can_steal() -> bool:
	return connected and duel == NONE and rival_mode() == ON_FOOT and _steal_t <= 0.0 and rival_car.global_position.y > -5.0

func steal() -> void:
	_ask_steal.rpc_id(1)

## The host decides, so two thieves pressing E at once cannot swap twice.
@rpc("any_peer", "call_local", "reliable")
func _ask_steal() -> void:
	if not hosting or not can_steal() or main.walker == null:
		return
	_stolen.rpc(multiplayer.get_remote_sender_id())

@rpc("authority", "call_local", "reliable")
func _stolen(thief: int) -> void:
	if not connected or main.front or duel != NONE:
		return
	_steal_t = 1.0
	var mine := thief == multiplayer.get_unique_id()
	if not mine and main.walker == null:
		main.get_out()       # was just climbing back in: too late
	main.swap_cars(rival_car)
	state = PackedFloat32Array()   # old reports describe the old cars
	if mine:
		if main.walker:
			main.get_in()
		main.score.add("GRAND THEFT", 500, true)
	else:
		main.hud._flash("%s STOLE YOUR CAR! TAKE THEIRS" % rival_name, Color("ff4055"))
	share_levels()

const HALF_W := 0.98
const HALF_L := 2.2

## Overlap of two car footprints: returns the push direction for `a` (y = 0) scaled by
## depth, or zero when they are apart.
static func overlap(a: Transform3D, b: Transform3D) -> Vector3:
	var gap := a.origin - b.origin
	if absf(gap.y) > 1.35:
		return Vector3.ZERO
	gap.y = 0.0
	var best := INF
	var out := Vector3.ZERO
	for axis: Vector3 in [a.basis.x, a.basis.z, b.basis.x, b.basis.z]:
		axis.y = 0.0
		if axis.length() < 0.3:
			continue
		axis = axis.normalized()
		var reach := 0.0
		for t: Transform3D in [a, b]:
			reach += absf(t.basis.x.dot(axis)) * HALF_W + absf(t.basis.z.dot(axis)) * HALF_L
		var d := gap.dot(axis)
		var depth := reach - absf(d)
		if depth <= 0.0:
			return Vector3.ZERO
		if depth < best:
			best = depth
			out = axis * (signf(d) if d != 0.0 else 1.0) * depth
	return out

## Car-to-car crashes. Whoever notices first throws their own car and tells the other,
## because by the next update the bounce has already hidden the evidence.
func _bump(dt: float) -> void:
	_bump_t -= dt
	var car: RigidBody3D = main.car
	if car.docked:
		return
	var push := overlap(car.global_transform, rival_car.global_transform)
	if push == Vector3.ZERO:
		return
	var n := push.normalized()
	var closing := (rival_velocity() - car.linear_velocity).dot(n)
	if closing > 2.0 and _bump_t <= 0.0:
		_slam.rpc(-n, closing)
		_take_hit(n, closing)
	elif car.linear_velocity.dot(n) < 2.0:
		# resting against each other: ease apart instead of sinking in
		car.shove(n * minf(push.length() * 40.0, 12.0) * dt * 6.0)

@rpc("any_peer", "call_remote", "reliable")
func _slam(n: Vector3, closing: float) -> void:
	if not n.is_finite() or not is_finite(closing) or absf(n.length() - 1.0) > 0.1 or closing <= 0.0:
		return
	if not connected or _bump_t > 0.0 or main.front or main.walker or main.car.docked or rival_mode() != IN_CAR:
		return
	if main.car.global_position.distance_to(rival_car.global_position) < 15.0:
		_take_hit(n, minf(closing, 120.0))

## Throws my car along `n`. The rival's ram plate makes their hits heavier.
func _take_hit(n: Vector3, closing: float) -> void:
	var car: RigidBody3D = main.car
	_bump_t = 0.4
	var heavy: float = 0.75 + 0.25 * rival_car.stats.ram
	var kick := minf((closing * 1.25 + 3.0) * heavy, 60.0)
	# hits away from the middle spin the car, hard ones flip it off its wheels
	var arm: Vector3 = (rival_car.global_position - car.global_position).limit_length(2.0)
	var spin := arm.cross(n * kick) * 0.09 + n.cross(Vector3.UP) * -minf(closing * 0.035, 1.6)
	car.shove(n * kick + Vector3.UP * clampf(closing * 0.24, 0.0, 9.0), spin.limit_length(6.0))
	main.cam.kick(clampf(closing / 20.0, 0.25, 1.0))
	_sparks((car.global_position + rival_car.global_position) * 0.5 + Vector3.UP * 0.4, closing)

func _sparks(at: Vector3, power: float) -> void:
	var p := Biplane.puff(main.game, at, Color(1.0, 0.7, 0.25, 1.0), 40, 0.6, 0.35, 0.05, true)
	p.one_shot = true
	p.explosiveness = 1.0
	var pm: ParticleProcessMaterial = p.process_material
	pm.spread = 85.0
	pm.initial_velocity_min = 4.0
	pm.initial_velocity_max = 6.0 + power * 0.5
	pm.gravity = Vector3(0, -14, 0)
	p.emitting = true
	p.finished.connect(p.queue_free)

## Am I on foot in front of their car?
func _run_over() -> void:
	var w: CharacterBody3D = main.walker
	if w == null or w.down:
		return
	var v := rival_velocity()
	var p := rival_car.global_transform.affine_inverse() * (w.global_position + Vector3.UP * 0.7)
	if v.length() > 4.5 and absf(p.x) < 1.35 and absf(p.z) < 2.6 and absf(p.y) < 1.8:
		w.knock(v)
		main.hud._flash("FLATTENED BY %s" % rival_name, Color("ff4055"))

## Shows the rival going down on this screen too, and pays whoever did it.
func _rival_down(is_down: bool, xf: Transform3D) -> void:
	if is_down and rival_doll == null:
		rival_doll = Ragdoll.new()
		main.game.add_child(rival_doll)
		rival_doll.setup(xf.orthonormalized(), _parts, _look, rival_velocity())
		if main.walker == null and main.car.global_position.distance_to(xf.origin) < 12.0:
			main.score.add("FRIEND BONK", 750, true)
			main.cam.kick(0.5)
	elif not is_down:
		clear_ragdoll()
	rival_body.visible = not is_down

func clear_ragdoll() -> void:
	if is_instance_valid(rival_doll):
		rival_doll.queue_free()
	rival_doll = null

# --- duels -------------------------------------------------------------------

func challenge(kind: int, length := 180.0, wins := 5) -> void:
	if connected and duel == NONE:
		_begin.rpc(kind, length, wins)

## Switches both players together when connected. Travels as a kind of _begin, because
## adding a new RPC would stop older copies of the game from connecting.
func free_play(on: bool) -> void:
	if duel != NONE:
		return
	if connected:
		_begin.rpc(FREE_ON if on else FREE_OFF, 0.0, 1)
	else:
		main.set_free_play(on)

@rpc("any_peer", "call_local", "reliable")
func _begin(kind: int, length: float, wins: int) -> void:
	if kind in [FREE_ON, FREE_OFF]:
		if duel == NONE and connected:
			main.set_free_play(kind == FREE_ON)
		return
	if duel != NONE or not connected or not kind in [STUNT, DOGFIGHT, COOP]:
		return
	if menu:
		toggle_menu()
	if main.front:
		main.leave_front(main.front.coins)
	if main.garage.is_open:
		main.garage.close()
	main.return_own_car()
	main.set_free_play(false)  # duels are fought with your own car
	my_points = 0
	rival_points = 0
	_final_mine = -1
	_final_theirs = -1
	need = clampi(wins, 1, 20)
	duel = kind
	if kind in [DOGFIGHT, COOP]:
		main.enter_front(kind == DOGFIGHT, kind == COOP)
		return
	if main.walker:
		main.get_in()
	if main.score.combo > 0:
		main.score.bank()
	countdown = 3.0
	clock = clampf(length, 1.0, 900.0)
	_start_total = main.score.total
	main.car.driven = false
	main.car.teleport(Transform3D(Basis(), Vector3(64.0 if hosting else 56.0, 0.7, 180)))
	main.cam.snap()

func _duel_tick(dt: float) -> void:
	if duel == NONE or duel == COOP:
		_board.text = ""
		return
	if duel == DOGFIGHT:
		_board.text = "%s  %d  -  %d  %s\nfirst to %d" % [my_name, my_points, rival_points, rival_name, need]
		if rival_flags() & 32:
			_board.text += "\n%s HAS AIMBOT ON" % rival_name
		return
	if countdown > 0.0:
		countdown -= dt
		_board.text = "STUNT DUEL\n%d" % int(ceil(countdown))
		if countdown <= 0.0:
			_start_total = main.score.total
			main.car.driven = true
		return
	if _final_mine < 0:
		clock -= dt
		_board.text = "%d:%02d\n%s  %d  -  %d  %s" % [int(clock) / 60, int(maxf(clock, 0.0)) % 60, my_name, _points(), rival_points, rival_name]
		if clock <= 0.0:
			if main.score.combo > 0:
				main.score.bank()
			_final_mine = main.score.total - _start_total
			_final.rpc(_final_mine)
	if _final_mine >= 0 and _final_theirs >= 0:
		my_points = _final_mine
		rival_points = _final_theirs
		_end_duel(true)

@rpc("any_peer", "call_remote", "reliable")
func _final(points: int) -> void:
	if duel == STUNT:
		_final_theirs = points

func send_hit() -> void:
	if connected and duel in [DOGFIGHT, COOP]:
		_hit.rpc()

@rpc("any_peer", "call_remote", "reliable")
func _hit() -> void:
	var f: Node3D = main.front
	if duel in [DOGFIGHT, COOP] and f and not f.dead and not f.player.landed:
		f.friend_hit()
		f.hit_player(5.0)

func report_death(by_friend := false) -> void:
	if connected and duel in [DOGFIGHT, COOP]:
		_i_died.rpc(by_friend)

## call_local so both score boards change on the same message.
@rpc("any_peer", "call_local", "reliable")
func _i_died(by_friend: bool) -> void:
	if duel == COOP:
		if main.front and multiplayer.get_remote_sender_id() != multiplayer.get_unique_id():
			main.front.hud.note("You shot down %s. Your own side." % rival_name if by_friend else "%s is down." % rival_name, 5.0)
		return
	if duel != DOGFIGHT:
		return
	if multiplayer.get_remote_sender_id() == multiplayer.get_unique_id():
		rival_points += 1
	else:
		my_points += 1
		if main.front:
			main.front.kills += 1
			main.front.hud.note("%s is down." % rival_name, 3.0)
	if my_points >= need or rival_points >= need:
		_end_duel(true)

# --- co-op ---------------------------------------------------------------------
# The host flies the enemies. The guest sees puppets and reports its hits.

@rpc("authority", "call_remote", "unreliable_ordered")
func _foes(data: PackedFloat32Array) -> void:
	if duel != COOP or hosting or main.front == null or data.size() > 400 or data.size() % main.front.FOE != 2:
		return
	for f in data:
		if not is_finite(f) or absf(f) > 1.0e6:
			return
	main.front.take_foes(data)

func hit_foe(id: int, dmg: float) -> void:
	_foe_hit.rpc_id(1, id, dmg)

@rpc("any_peer", "call_remote", "reliable")
func _foe_hit(id: int, dmg: float) -> void:
	if duel == COOP and hosting and main.front and is_finite(dmg):
		main.front.hurt_foe(id, clampf(dmg, 0.0, 999.0))

func coop_kill(kind: int) -> void:
	_coop_kill.rpc(kind)

@rpc("authority", "call_local", "reliable")
func _coop_kill(kind: int) -> void:
	if duel == COOP and main.front:
		main.front.reward(kind)

func coop_cleared(next: int) -> void:
	_coop_cleared.rpc(next)

@rpc("authority", "call_local", "reliable")
func _coop_cleared(next: int) -> void:
	if duel == COOP and main.front:
		main.front.sortie_done(clampi(next, 1, 3))

# --- nukes ---------------------------------------------------------------------

func send_nuke(at: Vector3, vel: Vector3) -> void:
	if connected:
		_nuke.rpc(main.front != null, at, vel)

@rpc("any_peer", "call_remote", "reliable")
func _nuke(in_plane: bool, at: Vector3, vel: Vector3) -> void:
	if not connected or not at.is_finite() or not vel.is_finite() or at.length() > 3000.0 or vel.length() > 150.0:
		return
	if Time.get_ticks_msec() - _nuked_at < 1500:
		return
	if in_plane and main.front and duel in [DOGFIGHT, COOP]:
		main.front.release_nuke(at, vel, false)
	elif not in_plane and main.front == null:
		main.drop_nuke(at, false)
	else:
		return      # we are not in the same place
	_nuked_at = Time.get_ticks_msec()
	main.say("%s DROPPED A NUKE" % rival_name, Color("ff4055"))

func forfeit() -> void:
	if duel != NONE:
		_quit_duel.rpc()

@rpc("any_peer", "call_local", "reliable")
func _quit_duel() -> void:
	_end_duel(false)

func _end_duel(finished: bool) -> void:
	if duel == NONE:
		return
	var kind := duel
	duel = NONE
	countdown = 0.0
	if kind == COOP:
		if main.front:
			main.leave_front(main.front.coins)
		return
	var won := my_points > rival_points
	var pay := (300 if won else 100) if finished else 0
	if kind == DOGFIGHT and main.front:
		main.leave_front(0)
	elif not main.walker and not menu:
		main.car.driven = true
	main.score.coins += pay
	main.save_game()
	var text := "DUEL CALLED OFF"
	if finished:
		text = "DRAW" if my_points == rival_points else ("YOU WIN!" if won else "%s WINS" % rival_name)
		text += "  %d - %d   +%d COINS" % [my_points, rival_points, pay]
	main.hud._flash(text, Color("3dffa8") if won else Color("ffd45e"))
	if finished:
		duel_over.emit(won, my_points, rival_points)

# --- menu --------------------------------------------------------------------

func toggle_menu() -> void:
	if menu:
		menu.queue_free()
		menu = null
		listen(false)
		get_tree().paused = false
		if main.walker:
			main.walker.frozen = false
		elif countdown <= 0.0:
			main.car.driven = true
		return
	menu = Menu.new()
	menu.net = self
	add_child(menu)
	listen(true)
	main.car.driven = false
	if main.walker:
		main.walker.frozen = true
	# nobody should crash a plane while typing an address
	get_tree().paused = main.front != null and not connected
