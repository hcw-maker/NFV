extends Node
## Two-player LAN play. Each machine owns its own vehicle and streams it; the
## shooter decides hits, the victim applies the damage. Must be named "Net".

signal joined
signal left
signal duel_over(won: bool, mine: int, theirs: int)

const Car = preload("res://scripts/car.gd")
const Npc = preload("res://scripts/npc.gd")
const Up = preload("res://scripts/upgrades.gd")
const Firewall = preload("res://scripts/firewall.gd")
const Menu = preload("res://scripts/net_menu.gd")
const VERSION := 1
const PORT := 24817
const FIND_PORT := 24818
const RATE := 1.0 / 30.0
const STATE_SIZE := 14
enum { IN_CAR, ON_FOOT, IN_PLANE }
enum { NONE, STUNT, DOGFIGHT }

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
var _parts := {}
var _tag: Label3D
var _send_t := 0.0
var _bump_t := 0.0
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
	_beacon = null
	status = why
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	if duel != NONE:
		_end_duel(false)
	_clear_rival()
	if was:
		if why != "" and main.front == null:
			main.hud._flash(why.to_upper(), Color("ff7ac4"))
		left.emit()

func _on_peer(_id: int) -> void:
	_beacon = null
	_hello.rpc(VERSION, my_name, _levels())

func _wrong_version() -> void:
	close()
	status = "You two have different versions of the game"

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
	if not connected:
		connected = true
		_make_rival()
		status = "Playing with %s" % rival_name
		main.hud._flash("%s JOINED" % rival_name, Color("3dffa8"))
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
		return
	state_age += dt
	_send_t -= dt
	if _send_t <= 0.0:
		_send_t += RATE
		_state.rpc(_pack())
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
		flags = (1 if n.firing and not n.landed and n.jam_left == 0 and n.ammo > 0 else 0) | (2 if n.falling else 0) | (4 if main.front.dead else 0) | (8 if n.hp < 50.0 else 0) | (16 if main.front.versus else 0)
	elif main.walker:
		mode = ON_FOOT
		n = main.walker
		v = n.velocity
	else:
		v = n.linear_velocity
		extra = n.steer
		flags = (1 if n.boosting else 0) | (2 if n.slip > 0.25 else 0)
	var q := n.global_basis.get_rotation_quaternion()
	var p := n.global_position
	return PackedFloat32Array([mode, p.x, p.y, p.z, q.x, q.y, q.z, q.w, v.x, v.y, v.z, extra, flags, _points()])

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
	_parts = Npc.build_parts(rival_body, {"skin": Color("8a5a3b"), "shirt": Color("25e2ff"), "pants": Color("f7f3ea"), "hair": Color("e8c56a")})

func _clear_rival() -> void:
	state = PackedFloat32Array()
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
	rival_body.visible = mode == ON_FOOT
	if mode == IN_CAR:
		rival_car.visible = true
		rival_car.puppet_step(xf, rival_velocity(), state[11], rival_flags(), dt)
		_bump(dt)
	elif mode == ON_FOOT:
		rival_body.global_transform = rival_body.global_transform.interpolate_with(xf, minf(1.0, dt * 14.0))
		var s := sin(Time.get_ticks_msec() * 0.011) * clampf(rival_velocity().length() / 5.0, 0.0, 1.0)
		_parts.leg_l.rotation.x = s
		_parts.leg_r.rotation.x = -s
		_parts.arm_l.rotation.x = -s
		_parts.arm_r.rotation.x = s
	else:
		rival_car.visible = false

## Cars shove each other. Both machines work out their own half of the bump.
func _bump(dt: float) -> void:
	_bump_t -= dt
	var car: RigidBody3D = main.car
	var gap: Vector3 = car.global_position - rival_car.global_position
	if _bump_t > 0.0 or car.docked or gap.length() > 3.4 or gap.length() < 0.01:
		return
	var n := gap.normalized()
	var closing := (rival_velocity() - car.linear_velocity).dot(n)
	if closing > 1.5:
		_bump_t = 0.2
		car.shove(n * closing * 0.75 + Vector3.UP * minf(closing * 0.08, 2.5))
		main.cam.kick(clampf(closing / 25.0, 0.1, 0.8))

# --- duels -------------------------------------------------------------------

func challenge(kind: int, length := 180.0, wins := 5) -> void:
	if connected and duel == NONE:
		_begin.rpc(kind, length, wins)

@rpc("any_peer", "call_local", "reliable")
func _begin(kind: int, length: float, wins: int) -> void:
	if duel != NONE or not connected or not kind in [STUNT, DOGFIGHT]:
		return
	if menu:
		toggle_menu()
	if main.front:
		main.leave_front(main.front.coins)
	if main.garage.is_open:
		main.garage.close()
	my_points = 0
	rival_points = 0
	_final_mine = -1
	_final_theirs = -1
	need = clampi(wins, 1, 20)
	duel = kind
	if kind == DOGFIGHT:
		main.enter_front(true)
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
	if duel == NONE:
		_board.text = ""
		return
	if duel == DOGFIGHT:
		_board.text = "%s  %d  -  %d  %s\nfirst to %d" % [my_name, my_points, rival_points, rival_name, need]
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
	if connected and duel == DOGFIGHT:
		_hit.rpc()

@rpc("any_peer", "call_remote", "reliable")
func _hit() -> void:
	var f: Node3D = main.front
	if duel == DOGFIGHT and f and not f.dead and not f.player.landed:
		f.hit_player(5.0)

func report_death() -> void:
	if connected and duel == DOGFIGHT:
		_i_died.rpc()

## call_local so both score boards change on the same message.
@rpc("any_peer", "call_local", "reliable")
func _i_died() -> void:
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
	var won := my_points > rival_points
	var pay := (300 if won else 100) if finished else 0
	if kind == DOGFIGHT and main.front:
		main.leave_front(0)
	elif not main.walker:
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
		if not main.walker and countdown <= 0.0:
			main.car.driven = true
		return
	menu = Menu.new()
	menu.net = self
	add_child(menu)
	listen(true)
	main.car.driven = false
