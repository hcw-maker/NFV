extends CanvasLayer
var net: Node
var _status: Label
var _list: VBoxContainer
var _offline: VBoxContainer
var _online: VBoxContainer
var _free: Button
var _modes: Array[Button] = []
var _quit: Button
var _shown := ""
var _panel: PanelContainer

func _ready() -> void:
	layer = 20
	_panel = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.03, 0.14, 0.93)
	sb.border_color = Color("ff2fa0")
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(28)
	_panel.add_theme_stylebox_override("panel", sb)
	add_child(_panel)
	var box := VBoxContainer.new()
	box.custom_minimum_size.x = 640
	box.add_theme_constant_override("separation", 12)
	_panel.add_child(box)
	box.add_child(_text("PLAY TOGETHER", 42, Color("ff7ac4")))
	_status = _text("", 22, Color("ffd45e"))
	box.add_child(_status)
	_free = _button("", func() -> void:
		net.free_play(not net.main.car.free_play)
		net.toggle_menu())
	box.add_child(_free)
	_offline = VBoxContainer.new()
	_offline.add_theme_constant_override("separation", 12)
	box.add_child(_offline)
	_offline.add_child(_text("Your name", 20, Color.WHITE))
	var who := _field(net.my_name)
	who.max_length = 16
	who.text_changed.connect(func(t: String) -> void: net.my_name = net.clean(t))
	_offline.add_child(who)
	_offline.add_child(_button("HOST A GAME", func() -> void: net.host()))
	_offline.add_child(_text("Games on this wifi", 20, Color.WHITE))
	_list = VBoxContainer.new()
	_offline.add_child(_list)
	_offline.add_child(_text("Not showing up? Type the host's address", 20, Color(1, 1, 1, 0.75)))
	var row := HBoxContainer.new()
	var ip := _field("")
	ip.placeholder_text = "192.168.1.20"
	ip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ip.text_submitted.connect(func(t: String) -> void: net.join(t))
	row.add_child(ip)
	row.add_child(_button("JOIN", func() -> void: net.join(ip.text)))
	_offline.add_child(row)
	_online = VBoxContainer.new()
	_online.add_theme_constant_override("separation", 12)
	box.add_child(_online)
	for m: Array in [["1917 CO-OP   together, friendly fire on", net.COOP], ["1917 DOGFIGHT   first to 5 kills", net.DOGFIGHT], ["STUNT DUEL   best score in 3 minutes", net.STUNT]]:
		var b := _button(m[0], func() -> void: net.challenge(m[1]))
		_modes.append(b)
		_online.add_child(b)
	_quit = _button("", func() -> void:
		net.toggle_menu()
		net.forfeit())
	_online.add_child(_quit)
	_online.add_child(_button("DISCONNECT", func() -> void: net.close()))
	box.add_child(_button("CLOSE  (N or ESC)", func() -> void: net.toggle_menu()))
	_refresh()

func _text(t: String, size: int, c: Color) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", c)
	return l

func _field(t: String) -> LineEdit:
	var e := LineEdit.new()
	e.text = t
	e.add_theme_font_size_override("font_size", 24)
	return e

func _button(t: String, f: Callable) -> Button:
	var b := Button.new()
	b.text = t
	b.custom_minimum_size.y = 52
	b.add_theme_font_size_override("font_size", 24)
	b.pressed.connect(f)
	return b

## True while a text box has the keyboard, so letters go into it.
func typing() -> bool:
	return get_viewport().gui_get_focus_owner() is LineEdit

static func local_ips() -> Array[String]:
	var out: Array[String] = []
	for a in IP.get_local_addresses():
		if a.begins_with("192.168.") or a.begins_with("10.") or (a.begins_with("172.") and int(a.get_slice(".", 1)) in range(16, 32)):
			out.append(a)
	return out

func _process(_dt: float) -> void:
	_refresh()

func _refresh() -> void:
	_offline.visible = not net.connected
	_online.visible = net.connected
	_free.visible = net.duel == net.NONE and net.main.front == null
	for b in _modes:
		b.visible = net.duel == net.NONE
	_quit.visible = net.duel != net.NONE
	_quit.text = "END CO-OP FOR BOTH OF YOU" if net.duel == net.COOP else "CALL OFF THE DUEL"
	_free.text = "%s FREE PLAY%s" % ["STOP" if net.main.car.free_play else "START", "   for both of you" if net.connected else "   just drive, nothing to lose"]
	var s: String = net.status if net.status != "" else "Both players need to be on the same wifi"
	if net.hosting and not net.connected:
		s += "\nYour address: " + ", ".join(local_ips())
		if net.firewall.status != "":
			s += "\n" + net.firewall.status
	_status.text = s
	var key := str(net.found.keys())
	if key != _shown:
		_shown = key
		for c in _list.get_children():
			c.queue_free()
		for ip: String in net.found:
			_list.add_child(_button("JOIN %s" % net.found[ip].name, func() -> void: net.join(ip)))
	_panel.reset_size()
	_panel.position = (_panel.get_viewport_rect().size - _panel.size) * 0.5
