extends Node
## LAST VECTOR — game flow and the Pilot's interface: menu, 4 scenes, supply crates, cinematics,
## maneuver, win and lose screens. The second player (the Scientist) uses terminal/index.html.

const Space = preload("res://scripts/space.gd")
const Mission = preload("res://scripts/mission.gd")
const Sfx = preload("res://scripts/sfx.gd")
const Radar = preload("res://scripts/radar.gd")
const Spectrum = preload("res://scripts/spectrum.gd")
const Link = preload("res://scripts/link.gd")
const QrView = preload("res://scripts/qr_view.gd")
const InstrumentSlider = preload("res://scripts/instrument_slider.gd")
const CourseDial = preload("res://scripts/course_dial.gd")
# Fonts: Exo 2 and JetBrains Mono, SIL Open Font License 1.1 (see assets/fonts and CREDITS.md)
const FONT_UI_FILE = preload("res://assets/fonts/Exo2.ttf")
const FONT_MONO_FILE = preload("res://assets/fonts/JetBrainsMono.ttf")
const MOM_K := 2.4e-5   # world units per t·m/s: how long momentum arrows are drawn in 3D

const C_TEXT := Color(0.86, 0.94, 1.0)
const C_DIM := Color(0.55, 0.68, 0.8)
const C_ACCENT := Color(0.25, 0.82, 1.0)
const C_ALARM := Color(1.0, 0.32, 0.3)
const C_OK := Color(0.3, 1.0, 0.6)
const C_GOLD := Color(1.0, 0.75, 0.3)
const C_A := Color(1.0, 0.68, 0.42)
const C_B := Color(0.88, 0.82, 0.68)

const STEPS := ["АНАЛИЗ", "ИМПУЛЬС", "ТРАЕКТОРИЯ", "МАНЁВР"]
const TERMINAL := "terminal/index.html"
const HINTS := {
	1: "V = 4/3 · π · r³, где r = d / 2.   m = ρ · V.   1 т = 1000 кг.",
	2: "p = m · v.   p_x = m_A · v_Ax + m_B · v_Bx,   p_y = m_A · v_Ay + m_B · v_By.",
	3: "Импульс сохраняется:  v_x = p_x / (m_A + m_B),   v_y = p_y / (m_A + m_B).",
	4: "Курс тяги = курс обломка ± 90°, где tg θ = v_y / v_x.   Смещение s = Δv · t, значит Δv ≥ 60 м / t.",
}

enum State { MENU, SCENE, CRATE, CINEMA, MANEUVER, BURN, WIN, LOSE, REPLAY }
const STATE_NAMES := ["menu", "scene", "crate", "cinema", "maneuver", "burn", "win", "lose", "replay"]

var state: int = State.MENU
var space: Node3D
var sfx: Node
var scene := 1
var t_ab := Mission.AB_TIME
var tau := 0.0
var mistakes := 0
var total_mistakes := 0
var mission_time := 0.0
var shields := 0
var hint_next := false
var hint_now := false
var fuel := Mission.FUEL
var fuel_checkpoint := Mission.FUEL
var patches := 0
var rewards_got: Array = []
var scanned := {}
var scan_key := ""
var scanning := false
var got := {}
var merged := false
var ship_off := Vector2.ZERO
var burn := {}
var crate_opened := false
var _flow := 0
var _radio_gen := 0
var _warn_tick := -1
var link: Node
var font_ui: Font
var intro_on := false
var _tick_ms := 0
var font_mono: Font
var last_radio := ""
var holo_busy := false
var cine_sum: Node3D      # momentum arrow that rides on the debris after the impact
var cine_sum_len := 0.0
var replay_from := 0.0
var _link_online := false

var hud: Control
var menu: Control
var overlay: Control
var markers: Control
var title_label: Label
var step_labels: Array = []
var timer_label: Label
var timer_bar: ProgressBar
var mistakes_label: Label
var bonus_label: Label
var radar_panel: PanelContainer
var radar: Control
var radio_panel: PanelContainer
var radio_box: VBoxContainer
var comp_panel: PanelContainer
var comp_box: VBoxContainer
var comp_scroll: ScrollContainer
var bottom_bar: HBoxContainer
var feedback: Label
var hint_label: Label
var scan_box: VBoxContainer
var countdown_label: Label
var fields: Dictionary = {}
var marks: Dictionary = {}
var instruments: Dictionary = {}   # field name -> slider or dial bound to that field
var crate_roll: Label
var crate_rar: Label
var crate_desc: Label
var crate_btns: HBoxContainer
var red_flash: ColorRect
var cine: Control
var cine_top: ColorRect
var cine_bottom: ColorRect
var cine_caption: Label
var qr_popup: PanelContainer
var shot_path := ""
var shot_scene := ""


func _ready() -> void:
	randomize()
	space = Space.new()
	add_child(space)
	sfx = Sfx.new()
	add_child(sfx)
	link = Link.new()
	add_child(link)
	link.state_provider = _link_state
	link.phone_connected.connect(_on_phone_connected)
	_build_ui()
	_show_menu()
	var selftest := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			shot_path = a.trim_prefix("--shot=")
		elif a.begins_with("--scene="):
			shot_scene = a.trim_prefix("--scene=")
		elif a == "--selftest":
			selftest = true
	if selftest:
		_selftest()
	elif shot_path != "":
		_take_shot()


# ================================================================ game flow

func _new_game(with_intro := false) -> void:
	_flow += 1
	total_mistakes = 0
	mission_time = 0.0
	shields = 0
	hint_next = false
	fuel = Mission.FUEL
	patches = 0
	rewards_got = []
	scanned = {}
	got = {}
	merged = false
	tau = 0.0
	ship_off = Vector2.ZERO
	t_ab = Mission.AB_TIME
	holo_busy = false
	space.reset()
	space.set_exterior(false)
	_letterbox(false)
	radar.trail = PackedVector2Array()
	link.event("start")
	if with_intro:
		_intro()
	else:
		_start_scene(1)


## Opening cutscene, ~9 s: A and B drift toward the meeting point, then a wide view of their courses
## and the ship nearby. Any key or click skips it.
func _intro() -> void:
	state = State.CINEMA
	intro_on = true
	var my := _flow
	hud.visible = false
	menu.visible = false
	overlay.visible = false
	sfx.start_ambient()
	_letterbox(true, "")
	t_ab = Mission.AB_TIME + 60.0
	var sun_dir := Basis.from_euler(Vector3(deg_to_rad(-28.0), deg_to_rad(35.0), 0.0)) * Vector3.FORWARD  # see space.gd
	var shots := [
		["A", "ОКОЛОЗЕМНАЯ ОРБИТА · АСТЕРОИД A", Mission.AB_TIME + 32.0, 3.0],
		["B", "С ДРУГОЙ СТОРОНЫ — АСТЕРОИД B", Mission.AB_TIME, 3.0],
	]
	for sh in shots:
		var key: String = sh[0]
		var t_end: float = sh[2]
		var p0: Vector3 = space.to_world(Mission.pos_before(key, t_ab))
		var p1: Vector3 = space.to_world(Mission.pos_before(key, t_end))
		var along := (p1 - p0).normalized()
		var side := along.cross(Vector3.UP).normalized()
		if side.dot(sun_dir) > 0.0:
			side = -side  # stand on the sunlit side of the rock
		var mid := p0.lerp(p1, 0.5)
		space.free_cam(mid + side * 7.0 + Vector3.UP * 1.8 - along * 2.0, mid + along * 1.0, along * 0.4)
		_caption(sh[1])
		sfx.play("whoosh")
		var tw := create_tween()
		tw.tween_property(self, "t_ab", t_end, float(sh[3]))
		await tw.finished
		if my != _flow:
			return
	# wide view: both courses meet at C, and the ship is close to it
	t_ab = Mission.AB_TIME
	var c3: Vector3 = space.to_world(Vector2.ZERO)
	var ra: Vector3 = space.rock_a.position
	var rb: Vector3 = space.rock_b.position
	var sp: Vector3 = space.ship.position
	space.tactical(c3.lerp(sp, 0.35), 48.0, 92.0, 0.0, 0.01)
	var la: Node3D = space.make_line(Color(C_A, 0.9), 0.35, 0.6)
	var lb: Node3D = space.make_line(Color(C_B, 0.9), 0.35, 0.6)
	_grow(la, ra, c3, 1.2)
	_grow(lb, rb, c3, 1.2)
	# the rocks themselves are kilometres away: label their courses inside the frame
	_tag(c3.lerp(ra, 0.16), "курс астероида A", C_A)
	_tag(c3.lerp(rb, 0.16), "курс астероида B", C_B)
	_tag(c3, "точка встречи", C_ALARM)
	_tag(sp, "«ТҰЛПАР»", C_ACCENT, Vector2(-30, 30))
	_caption("КУРСЫ СХОДЯТСЯ · ДО СТОЛКНОВЕНИЯ 9 МИНУТ")
	sfx.play("scan")
	if not await _wait(2.6, my):
		return
	_caption("«ТҰЛПАР» СОВСЕМ РЯДОМ. КУДА ПОЛЕТИТ ОБЛОМОК?")
	sfx.play("warn")
	if not await _wait(2.4, my):
		return
	_end_intro()


func _end_intro() -> void:
	intro_on = false
	space.clear_holo()
	_letterbox(false)
	t_ab = Mission.AB_TIME
	space.set_exterior(false)
	_start_scene(1)


func _start_scene(n: int) -> void:
	scene = n
	state = State.SCENE
	mistakes = 0
	hint_now = hint_next
	hint_next = false
	scan_key = ""
	menu.visible = false
	overlay.visible = false
	hud.visible = true
	_show_play_panels(true)
	space.hide_crate()
	space.alarm_active = false
	sfx.start_ambient()
	radar.mode = "approach"
	radar.scan_target = ""
	radar.show_vel = n >= 2
	radar.show_paths = n >= 2
	radar.show_mom = n >= 3
	radar.pred_state = ""
	radar.focus_c = false
	radar.corridor = false
	radar.thrust = Vector2.ZERO
	space.aim_between(Mission.pos_before("A", t_ab), Mission.pos_before("B", t_ab), 1.4)
	_build_scene_panel()
	link.event("scene", str(n))
	match n:
		1:
			_clear(radio_box)
			_radio_seq([
				"ЦУП: «Тұлпар», говорит ЦУП. Радар видит два астероида на сходящихся курсах.",
				"ЦУП: Если они столкнутся, обломок может пойти на вас. Считаем по шагам, вместе.",
				"ЦУП: Пилот — сканируйте A и B. Учёный — найдите материал по спектру и посчитайте массы.",
			])
		2:
			_radio_seq([
				"ЦУП: Массы есть. Радар показывает скорости и курсы — переходим к импульсу.",
				"ЦУП: Импульс — вектор. Считайте по осям: p_x и p_y всей системы.",
			])
		3:
			_radio_seq([
				"ЦУП: Удар будет абсолютно неупругим — астероиды слипнутся в одно тело.",
				"ЦУП: Импульс сохраняется. Найдите скорость обломка — построим прогноз курса.",
			])


func _build_scene_panel() -> void:
	_clear(comp_box)
	fields.clear()
	marks.clear()
	instruments.clear()
	feedback = null
	hint_label = null
	scan_box = null
	countdown_label = null
	var head := HBoxContainer.new()
	head.add_child(_label("СЦЕНА %d · %s" % [scene, STEPS[scene - 1]], 22, C_ACCENT))
	comp_box.add_child(head)
	var goals := ["Определите массы астероидов A и B", "Найдите импульс системы по осям", "Рассчитайте скорость обломка после удара", "Уведите корабль с курса обломка"]
	comp_box.add_child(_label(goals[scene - 1], 16, C_TEXT, true))
	comp_box.add_child(_sep())
	match scene:
		1:
			_panel_analysis()
		2:
			_panel_momentum()
		3:
			_panel_trajectory()
		4:
			_panel_maneuver()
	hint_label = _label("", 15, C_GOLD, true)
	comp_box.add_child(hint_label)
	if hint_now:
		_show_hint(false)
	feedback = _label("", 16, C_ALARM, true)
	comp_box.add_child(feedback)


func _panel_analysis() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	for key in ["A", "B"]:
		var b := _button("СКАН " + key, _scan.bind(key), 18)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(b)
	comp_box.add_child(row)
	scan_box = _vbox(6)
	comp_box.add_child(scan_box)
	_fill_scan_box()
	comp_box.add_child(_sep())
	comp_box.add_child(_field_row("mA", "Масса A =", "т"))
	comp_box.add_child(_field_row("mB", "Масса B =", "т"))
	comp_box.add_child(_button("ПЕРЕДАТЬ В БОРТОВОЙ КОМПЬЮТЕР", _submit_current, 17))


func _fill_scan_box() -> void:
	if scan_box == null:
		return
	_clear(scan_box)
	if scan_key == "":
		scan_box.add_child(_label("Выберите объект для сканирования.", 15, C_DIM, true))
		var sp = Spectrum.new()
		scan_box.add_child(sp)
		return
	var a: Dictionary = Mission.AST[scan_key]
	var dist := (Mission.ship0() - Mission.pos_before(scan_key, t_ab)).length()
	scan_box.add_child(_label("ОБЪЕКТ %s · дальность %s км" % [scan_key, _fmt(dist / 1000.0, 1)], 17, C_A if scan_key == "A" else C_B))
	if scanning:
		scan_box.add_child(_label("СКАНИРОВАНИЕ…", 18, C_OK))
		var bar := ProgressBar.new()
		bar.custom_minimum_size = Vector2(0, 10)
		bar.show_percentage = false
		bar.max_value = 1.0
		bar.step = 0.0
		bar.modulate = C_OK
		scan_box.add_child(bar)
		create_tween().tween_property(bar, "value", 1.0, 1.0)
		return
	scan_box.add_child(_reading("Диаметр (лидар)", "%s м" % _fmt(a["d"], 1)))
	scan_box.add_child(_label("Спектр отражения, нм:", 14, C_DIM))
	var sp2 = Spectrum.new()
	sp2.setup(Mission.material(a["mat"])["lines"])
	scan_box.add_child(sp2)
	scan_box.add_child(_label("Альбедо %s · T поверхности %s °C · оборот за %d с" % [a["albedo"], _minus(int(a["temp"])), int(a["spin"])], 13, C_DIM, true))


func _scan(key: String) -> void:
	if state != State.SCENE or scanning:
		return
	scan_key = key
	scanning = true
	radar.scan_target = key
	space.aim(Mission.pos_before(key, t_ab), 1.0)
	sfx.play("scan")
	_fill_scan_box()
	var my := _flow
	await get_tree().create_timer(1.05).timeout
	if my != _flow or state != State.SCENE or scene != 1:
		scanning = false
		return
	scanning = false
	scanned[key] = true
	_fill_scan_box()
	if scanned.size() == 1:
		_radio("БОРТОВОЙ КОМПЬЮТЕР: Пилот, продиктуйте Учёному диаметр и положения линий спектра.", C_ACCENT)


func _panel_momentum() -> void:
	comp_box.add_child(_label("Данные радара:", 14, C_DIM))
	comp_box.add_child(_reading("A:  18 м/с", "курс 0°  (→ по оси x)"))
	comp_box.add_child(_reading("B:  12 м/с", "курс 90°  (↑ по оси y)"))
	comp_box.add_child(_label("В памяти бортового компьютера:", 14, C_DIM))
	comp_box.add_child(_reading("m_A", "%s т" % _fmt(got.get("mA", Mission.mass_t("A")))))
	comp_box.add_child(_reading("m_B", "%s т" % _fmt(got.get("mB", Mission.mass_t("B")))))
	comp_box.add_child(_sep())
	comp_box.add_child(_field_row("px", "p_x =", "т·м/с"))
	comp_box.add_child(_field_row("py", "p_y =", "т·м/с"))
	comp_box.add_child(_button("РАССЧИТАТЬ ИМПУЛЬС", _submit_current, 17))


func _panel_trajectory() -> void:
	comp_box.add_child(_label("В памяти бортового компьютера:", 14, C_DIM))
	comp_box.add_child(_reading("m_A  /  m_B", "%s  /  %s т" % [_fmt(got.get("mA", 0.0)), _fmt(got.get("mB", 0.0))]))
	comp_box.add_child(_reading("p_x", "%s т·м/с" % _fmt(got.get("px", 0.0))))
	comp_box.add_child(_reading("p_y", "%s т·м/с" % _fmt(got.get("py", 0.0))))
	comp_box.add_child(_sep())
	comp_box.add_child(_label("Выставьте скорость обломка на шкалах (колесо мыши — точнее) или впишите число.", 13, C_DIM, true))
	for k in ["vx", "vy"]:
		comp_box.add_child(_field_row(k, "v_x =" if k == "vx" else "v_y =", "м/с"))
		comp_box.add_child(_slider(k, -20.0, 20.0, 5.0, 1.0, 0.01, 0.05, 2, "м/с"))
	comp_box.add_child(_button("ПОСТРОИТЬ ПРОГНОЗ", _submit_current, 17))


func _panel_maneuver() -> void:
	var cd := HBoxContainer.new()
	cd.add_child(_label("ДО ПЕРЕСЕЧЕНИЯ\nС ОБЛОМКОМ", 14, C_ALARM))
	cd.add_child(_spacer())
	countdown_label = _label("00:40", 34, C_ALARM)
	countdown_label.add_theme_font_override("font", font_mono)
	cd.add_child(countdown_label)
	comp_box.add_child(cd)
	comp_box.add_child(_reading("Скорость обломка", "(%s; %s) м/с" % [_fmt(got.get("vx", 0.0), 2), _fmt(got.get("vy", 0.0), 2)]))
	comp_box.add_child(_reading("Безопасная дистанция", "60 м"))
	comp_box.add_child(_reading("Топливо", "Δv ≤ %s м/с" % _fmt(fuel, 2)))
	comp_box.add_child(_sep())
	# course: compass dial + exact field
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var dial := CourseDial.new()
	dial.num_font = font_mono
	row.add_child(dial)
	var side := _vbox(6)
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side.alignment = BoxContainer.ALIGNMENT_CENTER
	side.add_child(_label("КУРС ТЯГИ", 15, C_GOLD))
	side.add_child(_label("Поверните стрелку или впишите градусы.", 13, C_DIM, true))
	var hr := _field_row("heading", "", "°")
	hr.get_child(0).queue_free()  # no prefix: the title is above
	(hr.get_child(1) as Control).custom_minimum_size = Vector2(90, 40)
	(hr.get_child(2) as Control).custom_minimum_size = Vector2(16, 0)
	side.add_child(hr)
	side.add_child(_label("0° → x,  90° ↑ y,\nпротив часовой", 12, C_DIM))
	row.add_child(side)
	comp_box.add_child(row)
	_bind_instrument("heading", dial, 0)
	comp_box.add_child(_field_row("dv", "Δv =", "м/с"))
	comp_box.add_child(_slider("dv", 0.0, fuel, 0.5, 0.1, 0.01, 0.05, 2, "м/с"))
	for k in ["heading", "dv"]:
		var le: LineEdit = fields[k]
		le.text_changed.connect(_on_maneuver_text)
	var b := _button("ЗАПУСК ДВИГАТЕЛЕЙ", _submit_current, 19)
	b.add_theme_color_override("font_color", C_ALARM)
	comp_box.add_child(b)


## Instrument scale bound to an input field: moving one moves the other.
func _slider(name: String, lo: float, hi: float, major: float, minor: float, step: float, drag_step: float, dec: int, unit: String) -> Control:
	var sl := InstrumentSlider.new()
	sl.min_value = lo
	sl.max_value = hi
	sl.major = major
	sl.minor = minor
	sl.step = step
	sl.drag_step = drag_step
	sl.decimals = dec
	sl.unit = unit
	sl.num_font = font_mono
	sl.value = 0.0
	_bind_instrument(name, sl, dec)
	return sl


func _bind_instrument(name: String, ctl: Control, dec: int) -> void:
	instruments[name] = ctl
	var le: LineEdit = fields[name]
	if got.has(name):
		ctl.call("set_value_no_signal", float(got[name]))
		ctl.set("editable", false)
	ctl.connect("value_changed", func(v: float) -> void:
		le.text = _fmt(v, dec)
		le.text_changed.emit(le.text)
		if Time.get_ticks_msec() - _tick_ms > 70:
			_tick_ms = Time.get_ticks_msec()
			sfx.play("tick"))
	le.text_changed.connect(func(_t: String) -> void:
		var v = _val(name)
		if v != null:
			ctl.call("set_value_no_signal", float(v)))


func _on_maneuver_text(_t: String) -> void:
	var h = _val("heading")
	var d = _val("dv")
	if h == null or d == null:
		radar.thrust = Vector2.ZERO
		return
	radar.thrust = Mission.thrust_vec(clampf(d, 0.0, fuel), h)


func _submit_current() -> void:
	if holo_busy:
		return
	match state:
		State.SCENE:
			match scene:
				1:
					_submit_analysis()
				2:
					_submit_momentum()
				3:
					_submit_trajectory()
		State.MANEUVER:
			_launch()


func _submit_analysis() -> void:
	var vals := {}
	for name in ["mA", "mB"]:
		if got.has(name):
			continue
		var v = _val(name)
		if v == null:
			_feedback("Введите обе массы числом, в тоннах.", C_GOLD)
			return
		vals[name] = v
	var msgs := PackedStringArray()
	for name in vals:
		var key: String = "A" if name == "mA" else "B"
		var res: Dictionary = Mission.check_mass(key, vals[name])
		if res["ok"]:
			_accept(name, vals[name])
		else:
			_mark(name, false)
			msgs.append("Масса %s: %s" % [key, res["msg"]])
	if msgs.size() > 0:
		_wrong("\n".join(msgs))
	elif got.has("mA") and got.has("mB"):
		_scene_done("Массы приняты: A — %s т, B — %s т." % [_fmt(got["mA"]), _fmt(got["mB"])])


func _submit_momentum() -> void:
	var px = got.get("px", _val("px"))
	var py = got.get("py", _val("py"))
	if px == null or py == null:
		_feedback("Введите p_x и p_y числом, в т·м/с.", C_GOLD)
		return
	var res: Dictionary = Mission.check_momentum(px, py, got["mA"], got["mB"])
	if res["okx"]:
		_accept("px", px)
	else:
		_mark("px", false)
	if res["oky"]:
		_accept("py", py)
	else:
		_mark("py", false)
	if res["ok"]:
		radar.show_mom = true
		_scene_done("Импульс системы: p = (%s; %s) т·м/с." % [_fmt(px), _fmt(py)])
	else:
		_wrong(res["msg"])


func _submit_trajectory() -> void:
	var vx = got.get("vx", _val("vx"))
	var vy = got.get("vy", _val("vy"))
	if vx == null or vy == null:
		_feedback("Введите v_x и v_y числом, в м/с.", C_GOLD)
		return
	var res: Dictionary = Mission.check_velocity(vx, vy, got["px"], got["py"], got["mA"], got["mB"])
	radar.pred = Vector2(vx, vy)
	radar.pred_state = "ok" if res["ok"] else "bad"
	radar.focus_c = true
	if res["okx"]:
		_accept("vx", vx)
	else:
		_mark("vx", false)
	if res["oky"]:
		_accept("vy", vy)
	else:
		_mark("vy", false)
	if res["ok"]:
		_feedback("Импульс сохраняется — прогноз верный. Смотрите голограмму курса…", C_OK)
	else:
		_wrong(res["msg"] + "\nНа голограмме и радаре — ваш прогноз (жёлтый): он не сходится с законом сохранения импульса.")
	_holo_prediction(float(vx), float(vy), res["ok"])


func _accept(name: String, v: float) -> void:
	got[name] = v
	if fields.has(name):
		var le: LineEdit = fields[name]
		le.editable = false
	if instruments.has(name):
		var ctl: Control = instruments[name]
		ctl.set("editable", false)
	_mark(name, true)


func _mark(name: String, ok: bool) -> void:
	if marks.has(name):
		var l: Label = marks[name]
		l.text = "✓" if ok else "✗"
		l.add_theme_color_override("font_color", C_OK if ok else C_ALARM)


func _wrong(msg: String) -> void:
	sfx.play("error")
	space.flash_alarm()
	mistakes += 1
	total_mistakes += 1
	link.event("error", msg.get_slice("\n", 0))
	if shields > 0:
		shields -= 1
		_feedback("Запасной сканер сработал — время не потеряно.\n" + msg, C_GOLD)
	else:
		t_ab -= Mission.PENALTY
		_feedback("ОШИБКА · −%d с: датчики перекалибровываются.\n%s" % [int(Mission.PENALTY), msg], C_ALARM)
	if mistakes >= 2 and not hint_now:
		hint_now = true
		_show_hint(true)


func _show_hint(announce: bool) -> void:
	if hint_label:
		hint_label.text = "ПОДСКАЗКА ИНЖЕНЕРА: " + String(HINTS[scene])
	if announce:
		_radio("ИНЖЕНЕР: Вижу, что застряли. Подсказка — на экране бортового компьютера.", C_GOLD)


func _scene_done(msg: String) -> void:
	state = State.CRATE
	sfx.play("success")
	link.event("ok", msg)
	_radio("БОРТОВОЙ КОМПЬЮТЕР: " + msg, C_OK)
	_feedback(msg, C_OK)
	var my := _flow
	await get_tree().create_timer(1.6).timeout
	if my != _flow or state != State.CRATE:
		return
	_show_play_panels(false)
	space.show_crate()
	_show_crate_ui()


func _show_play_panels(on: bool) -> void:
	comp_panel.visible = on
	radar_panel.visible = on
	radio_panel.visible = on
	bottom_bar.visible = on


func _show_crate_ui() -> void:
	crate_opened = false
	_clear(overlay)
	overlay.visible = true
	var p := _anchored_panel(overlay, Vector2(560, 0), true)
	var v := _vbox(8)
	p.add_child(v)
	v.add_child(_label("КОНТЕЙНЕР СНАБЖЕНИЯ", 26, C_GOLD, false, true))
	var note := "Дрон снабжения доставил награду за сцену «%s»." % STEPS[scene - 1]
	if mistakes == 0:
		note += " Без ошибок — шанс на легендарную награду удвоен!"
	v.add_child(_label(note, 16, C_TEXT, true, true))
	crate_roll = _label("? ? ?", 30, C_TEXT, false, true)
	v.add_child(crate_roll)
	crate_rar = _label("", 16, C_DIM, false, true)
	v.add_child(crate_rar)
	crate_desc = _label("", 17, C_TEXT, true, true)
	v.add_child(crate_desc)
	crate_btns = HBoxContainer.new()
	crate_btns.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(crate_btns)
	crate_btns.add_child(_button("ОТКРЫТЬ КОНТЕЙНЕР", _open_crate))


func _open_crate() -> void:
	if crate_opened:
		return
	crate_opened = true
	_clear(crate_btns)
	space.open_crate()
	sfx.play("open")
	var reward: Dictionary = Mission.roll_reward(mistakes == 0)
	var pool: Array = Mission.REWARDS
	var delay := 0.045
	var my := _flow
	for k in 18:
		var r: Dictionary = pool[randi() % pool.size()]
		crate_roll.text = r["name"]
		crate_roll.add_theme_color_override("font_color", Mission.RARITY[r["rarity"]]["color"])
		sfx.play("tick")
		await get_tree().create_timer(delay).timeout
		if my != _flow:
			return
		delay *= 1.12
	var rc: Color = Mission.RARITY[reward["rarity"]]["color"]
	crate_roll.text = reward["name"]
	crate_roll.add_theme_color_override("font_color", rc)
	crate_rar.text = Mission.RARITY[reward["rarity"]]["title"]
	crate_rar.add_theme_color_override("font_color", rc)
	crate_desc.text = reward["desc"]
	space.crate_burst(rc)
	sfx.play("reveal")
	_apply_reward(reward)
	link.event("crate", "%s — %s. %s" % [reward["name"], Mission.RARITY[reward["rarity"]]["title"], reward["desc"]])
	var next := "ДАЛЕЕ: СЦЕНА %d · %s" % [scene + 1, STEPS[scene]]
	crate_btns.add_child(_button(next, _after_crate))


func _apply_reward(r: Dictionary) -> void:
	match String(r["effect"]):
		"shield":
			shields += 1
		"fuel":
			fuel += float(r["value"])
		"hint":
			hint_next = true
		"legend":
			fuel += float(r["value"])
			shields += 1
			patches += 1
	rewards_got.append(r["name"])


func _after_crate() -> void:
	space.hide_crate()
	overlay.visible = false
	if scene < 3:
		_start_scene(scene + 1)
	else:
		_cinematic()


## Momentum vector (t·m/s, radar axes) → world offset of its 3D arrow.
func _mw(p: Vector2) -> Vector3:
	if p.length() < 0.001:
		return Vector3.ZERO
	return space.dir_world(p) * p.length() * MOM_K


## Grows a 3D arrow from `from` to `to` over `dur` seconds (the tween dies with the arrow).
func _grow(a: Node3D, from: Vector3, to: Vector3, dur: float) -> void:
	space.place_arrow(a, from, from.lerp(to, 0.02))
	var tw := create_tween().bind_node(a).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_method(func(k: float) -> void: space.place_arrow(a, from, from.lerp(to, k)), 0.02, 1.0, dur)


func _tag(pos: Vector3, text: String, color: Color, off: Vector2 = Vector2(10, -8)) -> void:
	space.tags.append({"pos": pos, "text": text, "color": color, "off": off})


func _wait(sec: float, my: int) -> bool:
	await get_tree().create_timer(sec).timeout
	return my == _flow


## Scene 3: the textbook drawing comes alive. Above the radar plane: p_A, p_B, their sum (the parallelogram)
## and the player's answer (m_A + m_B)·v. Right answer: the arrows coincide and the course runs into the ship.
func _holo_prediction(vx: float, vy: float, ok: bool) -> void:
	var my := _flow
	holo_busy = true
	space.clear_holo()
	var c3: Vector3 = space.to_world(Vector2.ZERO)
	var pa := Vector2(float(got["px"]), 0.0)
	var pb := Vector2(0.0, float(got["py"]))
	var mass := float(got["mA"]) + float(got["mB"])
	var guess := Vector2(vx, vy) * mass
	radar_panel.visible = false
	radio_panel.visible = false
	bottom_bar.visible = false
	space.ext_shift = 15.0
	space.tactical(c3.lerp(space.ship.position, 0.45), 26.0, 44.0, 0.0, 0.015)
	sfx.play("scan")
	if not await _wait(0.9, my):
		return
	var a1: Node3D = space.make_arrow(C_A)
	_grow(a1, c3, c3 + _mw(pa), 0.6)
	_tag(c3 + _mw(pa), "p_A = %s" % _fmt(pa.x), C_A)
	sfx.play("tick")
	if not await _wait(0.5, my):
		return
	var a2: Node3D = space.make_arrow(C_B)
	_grow(a2, c3, c3 + _mw(pb), 0.6)
	_tag(c3 + _mw(pb), "p_B = %s" % _fmt(pb.y), C_B)
	sfx.play("tick")
	if not await _wait(0.6, my):
		return
	var l1: Node3D = space.make_line(Color(0.7, 0.85, 1.0), 0.05, 0.55)
	var l2: Node3D = space.make_line(Color(0.7, 0.85, 1.0), 0.05, 0.55)
	_grow(l1, c3 + _mw(pa), c3 + _mw(pa + pb), 0.4)
	_grow(l2, c3 + _mw(pb), c3 + _mw(pa + pb), 0.4)
	if not await _wait(0.45, my):
		return
	var sum: Node3D = space.make_arrow(Color(0.85, 0.95, 1.0), 0.26)
	_grow(sum, c3, c3 + _mw(pa + pb), 0.6)
	_tag(c3 + _mw(pa + pb), "p_A + p_B", Color(0.85, 0.95, 1.0), Vector2(14, -14))
	sfx.play("tick")
	if not await _wait(0.8, my):
		return
	var yours: Node3D = space.make_arrow(C_GOLD if not ok else C_ALARM, 0.16)
	_grow(yours, c3, c3 + _mw(guess), 0.7)
	_tag(c3 + _mw(guess), "ваш ответ: (m_A + m_B)·v", C_GOLD if not ok else C_ALARM, Vector2(14, 14))
	sfx.play("scan")
	if not await _wait(0.9, my):
		return
	if ok:
		# the course of the debris: from C straight through the ship
		var course: Node3D = space.make_line(C_ALARM, 0.09, 0.8)
		var dir: Vector3 = space.dir_world(pa + pb)
		_grow(course, c3, c3 + dir * ((space.ship.position - c3).length() + 8.0), 1.1)
		_tag(space.ship.position, "«ТҰЛПАР» НА КУРСЕ ОБЛОМКА!", C_ALARM, Vector2(-260, 34))
		space.alarm_active = true
		sfx.play("warn")
		if not await _wait(2.4, my):
			return
	else:
		_tag(c3, "стрелки не совпали: импульс не сохранился", C_GOLD, Vector2(-150, -26))
		if not await _wait(2.6, my):
			return
	space.clear_holo()
	space.ext_shift = 0.0
	space.set_exterior(false)
	_show_play_panels(true)
	holo_busy = false
	if ok:
		_scene_done("ПРОГНОЗ ПОСТРОЕН: курс обломка проходит через позицию корабля!")


## After scene 3: a freeze frame shows the momenta on the bodies, the parallelogram at C,
## then the asteroids hit, stick together and the debris carries the total momentum towards the ship.
func _cinematic() -> void:
	state = State.CINEMA
	var my := _flow
	hud.visible = false
	space.clear_holo()
	var c3: Vector3 = space.to_world(Vector2.ZERO)
	var pa := Vector2(float(got.get("px", Mission.mass_t("A") * 18.0)), 0.0)
	var pb := Vector2(0.0, float(got.get("py", Mission.mass_t("B") * 12.0)))
	space.ext_shift = 0.0
	space.tactical(c3.lerp(space.ship.position, 0.22), 26.0, 42.0, 0.0, 0.02)
	_letterbox(true, "УСКОРЕННАЯ ПЕРЕМОТКА ×%d" % int(maxf((t_ab - 16.0) / 2.4, 1.0)))
	var tw := create_tween()
	tw.tween_property(self, "t_ab", 16.0, 2.6).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await tw.finished
	if my != _flow:
		return
	# freeze frame: momentum arrows on the bodies
	_caption("СТОП-КАДР · ИМПУЛЬСЫ ЗА 16 СЕКУНД ДО УДАРА")
	sfx.play("scan")
	var wa: Vector3 = space.rock_a.position
	var wb: Vector3 = space.rock_b.position
	var a1: Node3D = space.make_arrow(C_A)
	var a2: Node3D = space.make_arrow(C_B)
	_grow(a1, wa, wa + _mw(pa), 0.6)
	_grow(a2, wb, wb + _mw(pb), 0.6)
	_tag(wa + _mw(pa), "p_A = m_A·v_A", C_A)
	_tag(wb + _mw(pb), "p_B = m_B·v_B", C_B)
	if not await _wait(1.5, my):
		return
	# copies slide to C, tail to tail, and close the parallelogram
	_caption("ИМПУЛЬС — ВЕКТОР: СКЛАДЫВАЕМ ПО ПРАВИЛУ ПАРАЛЛЕЛОГРАММА")
	var ca: Node3D = space.make_arrow(Color(C_A, 0.8), 0.16)
	var cb: Node3D = space.make_arrow(Color(C_B, 0.8), 0.16)
	var oa := _mw(pa)
	var ob := _mw(pb)
	var slide := func(k: float) -> void:
		var fa := wa.lerp(c3, k)
		var fb := wb.lerp(c3, k)
		space.place_arrow(ca, fa, fa + oa)
		space.place_arrow(cb, fb, fb + ob)
	var tws := create_tween().bind_node(ca).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tws.tween_method(slide, 0.0, 1.0, 1.0)
	await tws.finished
	if my != _flow:
		return
	var l1: Node3D = space.make_line(Color(0.7, 0.85, 1.0), 0.05, 0.5)
	var l2: Node3D = space.make_line(Color(0.7, 0.85, 1.0), 0.05, 0.5)
	_grow(l1, c3 + _mw(pa), c3 + _mw(pa + pb), 0.35)
	_grow(l2, c3 + _mw(pb), c3 + _mw(pa + pb), 0.35)
	if not await _wait(0.4, my):
		return
	cine_sum = space.make_arrow(C_ALARM, 0.3)
	cine_sum_len = _mw(pa + pb).length()
	_grow(cine_sum, c3, c3 + _mw(pa + pb), 0.6)
	_tag(c3 + _mw(pa + pb) * 1.08, "p = p_A + p_B", C_ALARM)
	sfx.play("tick")
	_caption("ПОСЛЕ УДАРА ИМПУЛЬС ТОТ ЖЕ: p = (m_A + m_B)·v")
	if not await _wait(1.8, my):
		return
	# unfreeze: impact
	space.clear_holo()
	cine_sum = space.make_arrow(C_ALARM, 0.3)
	cine_sum.visible = false  # appears on the debris after the impact (see _process)
	_caption("")
	var tw2 := create_tween()
	tw2.tween_property(self, "t_ab", 0.0, 0.9).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	await tw2.finished
	if my != _flow:
		return
	merged = true
	space.do_impact()
	sfx.play("impact")
	space.alarm_active = true
	link.event("impact", "")
	var course: Node3D = space.make_line(C_ALARM, 0.07, 0.55)
	var dir: Vector3 = space.dir_world(pa + pb)
	_grow(course, c3, c3 + dir * ((space.ship.position - c3).length() + 10.0), 1.4)
	_tag(space.ship.position, "«ТҰЛПАР»", C_ACCENT, Vector2(-30, 34))
	_caption("ОБЛОМОК НЕСЁТ ВЕСЬ ИМПУЛЬС — ПРЯМО НА «ТҰЛПАР»")
	var tw3 := create_tween()
	tw3.tween_property(self, "tau", Mission.LEAD - Mission.MANEUVER_TIME, 3.0)
	await tw3.finished
	if my != _flow:
		return
	cine_sum = null
	space.clear_holo()
	_letterbox(false)
	_radio("ЦУП: Столкновение! Обломок идёт прямо на вас — 40 секунд до пересечения!", C_ALARM)
	_start_maneuver()


func _start_maneuver() -> void:
	scene = 4
	state = State.MANEUVER
	mistakes = 0
	hint_now = hint_next
	hint_next = false
	fuel_checkpoint = fuel
	merged = true
	tau = Mission.LEAD - Mission.MANEUVER_TIME
	ship_off = Vector2.ZERO
	burn = {}
	_warn_tick = -1
	menu.visible = false
	overlay.visible = false
	hud.visible = true
	_show_play_panels(true)
	space.set_exterior(false)
	space.thrust = 0.0
	space.alarm_active = true
	space.show_merged()
	space.aim(Vector2.ZERO, 0.8)
	radar.mode = "maneuver"
	radar.corridor = true
	radar.show_vel = false
	radar.show_mom = false
	radar.thrust = Vector2.ZERO
	radar.trail = PackedVector2Array()
	_build_scene_panel()
	_radio_seq([
		"ЦУП: Манёвр уклонения! Безопасно — не ближе 60 м к курсу обломка.",
		"ЦУП: Топлива мало: Δv не больше %s м/с. Учёный — курс и Δv, Пилот — запуск!" % _fmt(fuel, 2),
	], 2.0)


func _launch() -> void:
	if state != State.MANEUVER:
		return
	var h = _val("heading")
	var d = _val("dv")
	if h == null or d == null:
		_feedback("Введите курс тяги (в градусах) и Δv (в м/с).", C_GOLD)
		return
	if d <= 0.0:
		_feedback("Δv должно быть больше нуля.", C_GOLD)
		return
	if d > fuel + 0.0001:
		_feedback("Столько топлива нет: Δv не больше %s м/с." % _fmt(fuel, 2), C_GOLD)
		return
	var t_left := Mission.LEAD - tau
	var miss := Mission.miss_distance(d, h, t_left)
	burn = {
		"dv": float(d), "heading": float(h), "t_left": t_left, "tau0": tau,
		"vec": Mission.thrust_vec(d, h), "miss": miss, "ok": miss >= Mission.SAFE_OK,
		"need": Mission.min_dv(t_left), "t_close": tau + Mission.closest_time(d, h, t_left),
		"switched": false, "whoosh": false, "ended": false,
	}
	state = State.BURN
	radar.thrust = burn["vec"]
	sfx.play("thrust")
	space.thrust = 1.0
	create_tween().tween_property(space, "thrust", 0.25, 2.5)
	space.shake(0.5)
	var w: Vector3 = space.to_world(Mission.ship0() + burn["vec"] * 10.0) - space.to_world(Mission.ship0())
	var yaw: float = space.ship.rotation.y
	var local: Vector3 = Basis(Vector3.UP, yaw).inverse() * w
	space.dodge_side = 1.0 if local.x >= 0.0 else -1.0
	_radio("ПИЛОТ: Запуск двигателей! Курс %d°, Δv %s м/с, до пересечения %d с." % [int(round(h)), _fmt(d, 2), int(ceil(t_left))], C_ACCENT)
	link.event("launch", "курс %d°, Δv %s м/с" % [int(round(h)), _fmt(d, 2)])
	_clear(comp_box)
	comp_box.add_child(_label("ДВИГАТЕЛИ РАБОТАЮТ", 22, C_OK))
	comp_box.add_child(_reading("Курс тяги", "%d°" % int(round(h))))
	comp_box.add_child(_reading("Δv", "%s м/с" % _fmt(d, 2)))
	comp_box.add_child(_reading("До пересечения", "%d с" % int(ceil(t_left))))
	comp_box.add_child(_label("Ускоренная перемотка…", 16, C_DIM))


func _burn_step(delta: float) -> void:
	var to_close := float(burn["t_close"]) - tau
	var speed := 3.5 if to_close > 4.0 else 1.3
	tau += delta * speed
	mission_time += delta
	ship_off = burn["vec"] * (tau - float(burn["tau0"]))
	if int(tau * 4.0) != int((tau - delta * speed) * 4.0):
		var tr: PackedVector2Array = radar.trail
		tr.append(Mission.ship0() + ship_off)
		radar.trail = tr
	if to_close < 4.0 and not burn["switched"]:
		burn["switched"] = true
		space.set_exterior(true, "dodge")
	if burn["ok"]:
		if not burn["whoosh"] and tau >= float(burn["t_close"]) - 0.6:
			burn["whoosh"] = true
			sfx.play("whoosh")
			space.shake(0.5)
		if tau >= float(burn["t_close"]) + 2.5 and not burn["ended"]:
			burn["ended"] = true
			_replay()
	elif tau >= float(burn["t_close"]) - 0.25 and not burn["ended"]:
		burn["ended"] = true
		_crash(Mission.explain_maneuver(burn["dv"], burn["heading"], burn["t_left"], fuel), burn["miss"])


func _timeout() -> void:
	burn = {"ended": true, "switched": true, "ok": false, "vec": Vector2.ZERO, "tau0": tau}
	state = State.BURN
	space.set_exterior(true, "dodge")
	_crash("Время вышло: двигатели так и не включились. Решайте быстрее — с каждой секундой нужный Δv растёт (Δv = 60 м / t).", 0.0)


## After a successful dodge: a slow-motion replay from above with the trails of the debris and the ship,
## the 60 m danger zone and the closest-approach distance.
func _replay() -> void:
	state = State.REPLAY
	var my := _flow
	hud.visible = false
	var t_close := float(burn["t_close"])
	var tau0 := float(burn["tau0"])
	var vec: Vector2 = burn["vec"]
	var close_ship: Vector2 = Mission.ship0() + vec * (t_close - tau0)
	var close_deb := Mission.debris_pos(t_close)
	var mid: Vector3 = space.to_world((close_ship + close_deb) / 2.0)
	replay_from = t_close - 8.0
	tau = replay_from
	ship_off = vec * maxf(0.0, tau - tau0)
	_sync()
	space.clear_holo()
	space.show_danger_ring(true)
	space.ext_shift = 0.0
	space.tactical(mid, 13.0, 19.0, 0.45, 0.05)
	_letterbox(true, "● ПОВТОР")
	var tw := create_tween()
	tw.tween_property(self, "tau", t_close - 1.4, 2.6)
	await tw.finished
	if my != _flow:
		return
	_caption("● ПОВТОР · ЗАМЕДЛЕНИЕ ×8")
	var tw2 := create_tween()
	tw2.tween_property(self, "tau", t_close, 1.8).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_SINE)
	await tw2.finished
	if my != _flow:
		return
	# closest approach: distance between the debris centre and the ship
	var miss := float(burn["miss"])
	var gap: Node3D = space.make_line(C_OK, 0.06, 0.95)
	var wd: Vector3 = space.to_world(close_deb)
	var ws: Vector3 = space.to_world(close_ship)
	space.place_arrow(gap, wd, ws)
	_tag(wd.lerp(ws, 0.5) + Vector3(0, 0.4, 0), "%d м  ≥  60 м ✓" % int(round(miss)), C_OK)
	_tag(wd + Vector3(0, 0, -Mission.SAFE * 0.1 - 0.8), "опасная зона 60 м", Color(1.0, 0.45, 0.4))
	sfx.play("whoosh")
	space.shake(0.4)
	if not await _wait(1.3, my):
		return
	_caption("● ПОВТОР · ПРОМАХ %d м — ЭКИПАЖ ЦЕЛ" % int(round(miss)))
	var tw3 := create_tween()
	tw3.tween_property(self, "tau", t_close + 4.0, 2.4).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_SINE)
	await tw3.finished
	if my != _flow:
		return
	space.clear_holo()
	_letterbox(false)
	_win()


func _replay_trails() -> void:
	if burn.is_empty():
		return
	var tau0 := float(burn["tau0"])
	var vec: Vector2 = burn["vec"]
	var deb := PackedVector3Array()
	var shp := PackedVector3Array()
	var steps := 40
	for i in steps + 1:
		var t := lerpf(replay_from, tau, float(i) / steps)
		deb.append(space.to_world(Mission.debris_pos(t)))
		shp.append(space.to_world(Mission.ship0() + vec * maxf(0.0, t - tau0)))
	space.set_trails([
		{"pts": deb, "color": Color(1.0, 0.35, 0.3, 0.9), "width": 1.2},
		{"pts": shp, "color": Color(C_ACCENT, 0.95), "width": 0.35},
	])


func _crash(why: String, miss: float) -> void:
	var my := _flow
	space.hit_ship()
	sfx.play("impact")
	red_flash.color.a = 0.55
	create_tween().tween_property(red_flash, "color:a", 0.0, 1.4)
	await get_tree().create_timer(1.6).timeout
	if my != _flow:
		return
	_lose("hit", why, miss)


func _process(delta: float) -> void:
	match state:
		State.SCENE:
			t_ab -= delta
			mission_time += delta
			if t_ab < 30.0:
				var tick := int(t_ab)
				if tick != _warn_tick and tick % 3 == 0:
					_warn_tick = tick
					sfx.play("warn")
			if t_ab <= 0.0:
				t_ab = 0.0
				_lose("time", "", 0.0)
		State.MANEUVER:
			tau += delta
			mission_time += delta
			var tl := int(ceil(Mission.LEAD - tau))
			if tl != _warn_tick and tl <= 10:
				_warn_tick = tl
				sfx.play("warn")
			if tau >= Mission.LEAD - 0.4:
				_timeout()
		State.BURN:
			if not burn.get("ended", false) or burn.get("ok", false):
				_burn_step(delta)
		State.WIN:
			tau += delta
			if not burn.is_empty():
				ship_off = burn["vec"] * (tau - float(burn["tau0"]))
		State.REPLAY:
			ship_off = burn["vec"] * maxf(0.0, tau - float(burn["tau0"]))
			_replay_trails()
		State.CINEMA:
			if merged and cine_sum and is_instance_valid(cine_sum):
				var p: Vector3 = space.debris.position
				space.place_arrow(cine_sum, p, p + space.dir_world(Mission.debris_v()) * cine_sum_len)
	_sync()
	_update_hud()
	_update_link_ui()


func _sync() -> void:
	if merged:
		space.set_debris(tau)
	else:
		space.set_ab(t_ab)
	space.set_ship_offset(ship_off)
	radar.t_ab = t_ab
	radar.merged = merged
	radar.tau = tau
	radar.ship_off = ship_off
	markers.queue_redraw()


func _update_hud() -> void:
	if not hud.visible:
		return
	for i in step_labels.size():
		var l: Label = step_labels[i]
		var n := i + 1
		var done := n < scene or (n == scene and state in [State.CRATE, State.WIN])
		l.text = ("✓ " if done else "%d " % n) + STEPS[i]
		l.add_theme_color_override("font_color", C_OK if done else (C_ACCENT if n == scene else Color(C_DIM, 0.7)))
	if scene <= 3 and not merged:
		timer_label.text = "ДО СТОЛКНОВЕНИЯ A и B   " + _mmss(maxf(t_ab, 0.0))
		var frac := clampf(t_ab / Mission.AB_TIME, 0.0, 1.0)
		timer_bar.value = frac
		var col := C_OK
		if frac < 0.2:
			col = C_ALARM
		elif frac < 0.45:
			col = C_GOLD
		timer_label.add_theme_color_override("font_color", col)
		timer_bar.modulate = col
	else:
		var tl := maxf(Mission.LEAD - tau, 0.0)
		timer_label.text = "ДО ПЕРЕСЕЧЕНИЯ С ОБЛОМКОМ   " + _mmss(ceilf(tl))
		timer_bar.value = clampf(tl / Mission.MANEUVER_TIME, 0.0, 1.0)
		timer_label.add_theme_color_override("font_color", C_ALARM)
		timer_bar.modulate = C_ALARM
		if countdown_label:
			countdown_label.text = _mmss(ceilf(tl))
	mistakes_label.text = "ОШИБКИ: %d" % total_mistakes
	var extras := PackedStringArray()
	extras.append("ТОПЛИВО Δv %s м/с" % _fmt(fuel, 2))
	if shields > 0:
		extras.append("СКАНЕР ×%d" % shields)
	bonus_label.text = " · ".join(extras)


func _win() -> void:
	state = State.WIN
	_flow += 1
	space.alarm_active = false
	space.set_exterior(true, "orbit")
	space.ext_shift = 5.5
	sfx.play("success")
	hud.visible = false
	_clear(overlay)
	overlay.visible = true
	var p := _anchored_panel(overlay, Vector2(620, 0), false)
	p.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	p.offset_left = -40
	p.offset_right = -40
	p.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	var v := _vbox(8)
	p.add_child(v)
	v.add_child(_label("COLLISION AVOIDED", 40, C_OK, false, true))
	v.add_child(_label("MISSION SUCCESSFUL", 22, C_ACCENT, false, true))
	v.add_child(_label("Столкновение предотвращено. Экипаж «Тұлпара» рассчитал всё сам — от массы до манёвра.", 16, C_TEXT, true, true))
	v.add_child(_sep())
	var dv: float = burn.get("dv", 0.0)
	var need: float = burn.get("need", 0.0)
	var stars := 1
	if total_mistakes <= 1:
		stars += 1
	if dv <= need * 1.3:
		stars += 1
	var star_text := ""
	for i in 3:
		star_text += "★" if i < stars else "☆"
	v.add_child(_label(star_text, 44, C_GOLD, false, true))
	v.add_child(_stat("Время миссии", _mmss(mission_time)))
	v.add_child(_stat("Ошибки", str(total_mistakes)))
	v.add_child(_stat("Промах", "%d м  (нужно ≥ 60 м)" % int(round(float(burn.get("miss", 0.0))))))
	v.add_child(_stat("Расход топлива", "Δv %s из %s м/с  (минимум был %s)" % [_fmt(dv, 2), _fmt(fuel, 2), _fmt(need, 2)]))
	v.add_child(_stat("Награды", ", ".join(PackedStringArray(rewards_got)) if rewards_got.size() > 0 else "—"))
	var tips := PackedStringArray()
	if total_mistakes > 1:
		tips.append("меньше ошибок в расчётах")
	if dv > need * 1.3:
		tips.append("точнее Δv: s = Δv · t")
	if tips.size() > 0:
		v.add_child(_label("До трёх звёзд: " + ", ".join(tips) + ".", 15, C_DIM, true, true))
	if patches > 0:
		v.add_child(_label("Легендарная нашивка «Тұлпар» на скафандре!", 16, C_GOLD, true, true))
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	row.add_child(_button("РАЗБОР РЕШЕНИЯ", _show_solution))
	row.add_child(_button("ИГРАТЬ СНОВА", _new_game))
	row.add_child(_button("В МЕНЮ", _show_menu))
	v.add_child(row)
	link.event("win", "Промах %d м, звёзд: %d из 3." % [int(round(float(burn.get("miss", 0.0)))), stars])
	_show_dart_card(_flow)


## "How we got the answer": each law of the mission with the numbers put into the formula.
func _show_solution() -> void:
	for c in overlay.get_children():
		(c as CanvasItem).visible = false
	var p := _anchored_panel(overlay, Vector2(940, 0), false)
	p.name = "Solution"
	var v := _vbox(5)
	p.add_child(v)
	v.add_child(_label("КАК ПОЛУЧИЛСЯ ОТВЕТ", 28, C_ACCENT, false, true))
	v.add_child(_label("Четыре шага — четыре закона физики.", 15, C_DIM, false, true))
	v.add_child(_sep())
	var ma := roundf(float(got.get("mA", Mission.mass_t("A"))))  # tonnes, as the crew entered them
	var mb := roundf(float(got.get("mB", Mission.mass_t("B"))))
	var ra: float = Mission.AST["A"]["d"] / 2.0
	var rb: float = Mission.AST["B"]["d"] / 2.0
	var rho_a: float = Mission.material(Mission.AST["A"]["mat"])["rho"]
	var rho_b: float = Mission.material(Mission.AST["B"]["mat"])["rho"]
	var va := Mission.vel("A").length()
	var vb := Mission.vel("B").length()
	var px := ma * va
	var py := mb * vb
	var dvel := Vector2(px, py) / (ma + mb)
	var course := Mission.heading_of(dvel)
	var t_left: float = burn.get("t_left", Mission.MANEUVER_TIME)
	var e0 := 0.5 * (ma * va * va + mb * vb * vb) * 1000.0
	var e1 := 0.5 * (ma + mb) * dvel.length_squared() * 1000.0
	var steps := [
		["1 · МАССА", "m = ρ · V,   V = 4/3 · π · r³",
			"m_A = %s кг/м³ · 4/3·π·(%s м)³ = %s т      m_B = %s кг/м³ · 4/3·π·(%s м)³ = %s т" % [
				_fmt(rho_a), _fmt(ra), _fmt(ma), _fmt(rho_b), _fmt(rb), _fmt(mb)]],
		["2 · ИМПУЛЬС — ВЕКТОР", "p = m · v   (по осям x и y)",
			"p_x = m_A · v_A = %s т · %s м/с = %s т·м/с      p_y = m_B · v_B = %s т · %s м/с = %s т·м/с" % [
				_fmt(ma), _fmt(va), _fmt(px), _fmt(mb), _fmt(vb), _fmt(py)]],
		["3 · НЕУПРУГИЙ УДАР: ИМПУЛЬС СОХРАНЯЕТСЯ", "m_A·v_A + m_B·v_B = (m_A + m_B) · v",
			"v_x = %s / %s = %s м/с      v_y = %s / %s = %s м/с      курс обломка: arctg(v_y / v_x) = %s°" % [
				_fmt(px), _fmt(ma + mb), _fmt(dvel.x, 2), _fmt(py), _fmt(ma + mb), _fmt(dvel.y, 2), _fmt(course, 1)]],
		["4 · МАНЁВР", "тяга перпендикулярно курсу обломка,   s = Δv · t",
			"курс тяги = %s° + 90° ≈ %d°      Δv ≥ 60 м / %s с = %s м/с      у вас: %d°, %s м/с → промах %d м ✓" % [
				_fmt(course, 1), int(round(course + 90.0)), _fmt(t_left, 1), _fmt(60.0 / maxf(t_left, 0.1), 2),
				int(round(float(burn.get("heading", 0.0)))), _fmt(float(burn.get("dv", 0.0)), 2), int(round(float(burn.get("miss", 0.0))))]],
	]
	for st in steps:
		v.add_child(_label(st[0], 16, C_GOLD))
		var f := _label(st[1], 18, C_ACCENT)
		f.add_theme_font_override("font", font_mono)
		v.add_child(f)
		v.add_child(_label(st[2], 15, C_TEXT, true))
		v.add_child(_gap(2))
	v.add_child(_sep())
	v.add_child(_label("А энергия? До удара E = ½·m·v² = %s ГДж, после — %s ГДж: почти половина ушла в нагрев и разрушение. Поэтому удар неупругий, и считать можно только по импульсу." % [
		_fmt(e0 / 1e9, 1), _fmt(e1 / 1e9, 1)], 15, C_DIM, true, true))
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(_button("НАЗАД", func() -> void:
		p.queue_free()
		for c in overlay.get_children():
			if c != p:
				(c as CanvasItem).visible = true))
	v.add_child(row)


## "This is not science fiction": the real DART mission, shown after the win.
func _show_dart_card(my: int) -> void:
	await get_tree().create_timer(1.4).timeout
	if my != _flow:
		return
	var p := PanelContainer.new()
	if overlay.has_node("Solution"):
		p.visible = false  # the breakdown is open; НАЗАД shows the card
	p.position = Vector2(24, 24)
	overlay.add_child(p)
	var v := _vbox(6)
	p.add_child(v)
	v.add_child(_label("ЭТО НЕ ФАНТАСТИКА", 20, C_ACCENT))
	var t1 := _label("26 сентября 2022 года зонд NASA DART специально врезался в астероид Диморф, чтобы изменить его движение.", 15, C_TEXT, true)
	t1.custom_minimum_size = Vector2(480, 0)
	v.add_child(t1)
	var r := HBoxContainer.new()
	r.add_theme_constant_override("separation", 14)
	r.add_child(_label("11 ч 55 мин", 26, C_DIM))
	r.add_child(_label("→", 26, C_GOLD))
	r.add_child(_label("11 ч 23 мин", 26, C_GOLD))
	v.add_child(r)
	var t2 := _label("Так сократился период обращения Диморфа. Первая попытка человечества сдвинуть небесное тело — на той же физике импульса, что в этой игре.", 14, C_DIM, true)
	t2.custom_minimum_size = Vector2(480, 0)
	v.add_child(t2)
	p.reset_size()
	p.modulate.a = 0.0
	create_tween().tween_property(p, "modulate:a", 1.0, 0.7)


func _lose(kind: String, why: String, miss: float) -> void:
	state = State.LOSE
	_flow += 1
	_radio_gen += 1
	hud.visible = false
	holo_busy = false
	space.clear_holo()
	_letterbox(false)
	space.alarm_active = false
	sfx.play("error")
	link.event("lose", "Время вышло — астероиды столкнулись." if kind == "time" else why)
	_clear(overlay)
	overlay.visible = true
	var p := _anchored_panel(overlay, Vector2(620, 0), false)
	var v := _vbox(10)
	p.add_child(v)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	if kind == "time":
		space.ext_shift = 0.0
		space.set_exterior(false)
		v.add_child(_label("АСТЕРОИДЫ СТОЛКНУЛИСЬ", 32, C_ALARM, false, true))
		v.add_child(_label("Прогноз не успели построить, и обломок застал корабль врасплох. Делите работу: Пилот диктует данные, Учёный считает по формулам.", 17, C_TEXT, true, true))
		row.add_child(_button("ПОВТОРИТЬ МИССИЮ", _new_game))
	else:
		v.add_child(_label("СТОЛКНОВЕНИЕ", 34, C_ALARM, false, true))
		v.add_child(_label("Обломок задел корабль. Экипаж цел, но миссия провалена.", 17, C_TEXT, true, true))
		v.add_child(_sep())
		v.add_child(_label("Разбор бортового компьютера:", 15, C_DIM))
		v.add_child(_label(why, 17, C_GOLD, true))
		if miss > 0.0:
			v.add_child(_stat("Промах", "%d м из 60 нужных" % int(round(miss))))
		row.add_child(_button("ПОВТОРИТЬ МАНЁВР", _retry_maneuver))
		row.add_child(_button("ЗАНОВО", _new_game))
	row.add_child(_button("В МЕНЮ", _show_menu))
	v.add_child(row)


func _retry_maneuver() -> void:
	_flow += 1
	fuel = fuel_checkpoint
	hint_next = true  # second try: the engineer helps right away
	space.set_exterior(false)
	space.hit_sparks.emitting = false
	_start_maneuver()


func _input(event: InputEvent) -> void:
	if not intro_on:
		return
	var skip: bool = (event is InputEventKey and event.pressed and not event.echo) or (event is InputEventMouseButton and event.pressed)
	if skip:
		get_viewport().set_input_as_handled()
		_flow += 1  # stops the intro coroutine
		_end_intro()


func _unhandled_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null or not k.pressed or k.echo:
		return
	if k.keycode == KEY_F1:
		_open_terminal()
	elif k.keycode == KEY_F2 and hud.visible:
		_toggle_qr_popup()


func _open_terminal() -> void:
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.open('%s', '_blank')" % TERMINAL)
		return
	var paths := [OS.get_executable_path().get_base_dir().path_join(TERMINAL), ProjectSettings.globalize_path("res://" + TERMINAL)]
	for p in paths:
		if FileAccess.file_exists(p):
			OS.shell_open(p)
			return
	_radio("БОРТОВОЙ КОМПЬЮТЕР: Научный терминал не найден: положите папку terminal рядом с игрой.", C_GOLD)


# ================================================================ UI building

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = _make_theme()
	layer.add_child(root)
	markers = _full(root)
	markers.draw.connect(_draw_markers)
	hud = _full(root)
	menu = _full(root)
	overlay = _full(root)
	red_flash = ColorRect.new()
	red_flash.color = Color(1.0, 0.1, 0.05, 0.0)
	red_flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	red_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(red_flash)
	# cinematic letterbox with a caption
	cine = _full(root)
	cine_top = ColorRect.new()
	cine_top.color = Color.BLACK
	cine_top.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	cine_top.offset_bottom = 0
	cine_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cine.add_child(cine_top)
	cine_bottom = ColorRect.new()
	cine_bottom.color = Color.BLACK
	cine_bottom.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	cine_bottom.offset_top = 0
	cine_bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cine.add_child(cine_bottom)
	cine_caption = _label("", 20, Color(0.92, 0.97, 1.0), false, true)
	cine_caption.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	cine_caption.offset_top = -58
	cine_caption.offset_bottom = -14
	cine_caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cine.add_child(cine_caption)
	cine.visible = false
	_build_hud()


func _build_hud() -> void:
	var top := PanelContainer.new()
	top.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	top.offset_left = 16
	top.offset_right = -16
	top.offset_top = 12
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(top)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	top.add_child(row)
	title_label = _label("LAST VECTOR", 17, C_ACCENT)
	title_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(title_label)
	row.add_child(_spacer())
	for i in STEPS.size():
		var l := _label("%d %s" % [i + 1, STEPS[i]], 15, C_DIM)
		l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(l)
		step_labels.append(l)
	row.add_child(_spacer())
	var tv := _vbox(3)
	timer_label = _label("", 17, C_TEXT, false, true)
	timer_label.add_theme_font_override("font", font_mono)
	tv.add_child(timer_label)
	timer_bar = ProgressBar.new()
	timer_bar.custom_minimum_size = Vector2(270, 10)
	timer_bar.show_percentage = false
	timer_bar.max_value = 1.0
	timer_bar.step = 0.0
	tv.add_child(timer_bar)
	row.add_child(tv)
	var right := _vbox(1)
	mistakes_label = _label("ОШИБКИ: 0", 15, C_TEXT)
	mistakes_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right.add_child(mistakes_label)
	bonus_label = _label("", 13, C_GOLD)
	bonus_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right.add_child(bonus_label)
	row.add_child(right)

	radar_panel = PanelContainer.new()
	radar_panel.position = Vector2(16, 76)
	radar_panel.custom_minimum_size = Vector2(360, 368)
	radar_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(radar_panel)
	var rv := _vbox(4)
	radar_panel.add_child(rv)
	rv.add_child(_label("РАДАР · ВИД СВЕРХУ", 13, C_DIM))
	radar = Radar.new()
	radar.custom_minimum_size = Vector2(324, 316)
	radar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rv.add_child(radar)

	radio_panel = PanelContainer.new()
	radio_panel.anchor_top = 0.0
	radio_panel.anchor_bottom = 1.0
	radio_panel.offset_left = 16
	radio_panel.offset_right = 376
	radio_panel.offset_top = 456
	radio_panel.offset_bottom = -16
	radio_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(radio_panel)
	var rb := _vbox(4)
	radio_panel.add_child(rb)
	rb.add_child(_label("РАДИОСВЯЗЬ", 13, C_DIM))
	radio_box = _vbox(5)
	rb.add_child(radio_box)

	comp_panel = PanelContainer.new()
	comp_panel.anchor_left = 1.0
	comp_panel.anchor_right = 1.0
	comp_panel.anchor_top = 0.0
	comp_panel.anchor_bottom = 1.0
	comp_panel.offset_left = -436
	comp_panel.offset_right = -16
	comp_panel.offset_top = 76
	comp_panel.offset_bottom = -16
	hud.add_child(comp_panel)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	comp_panel.add_child(sc)
	comp_scroll = sc
	comp_box = _vbox(8)
	comp_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(comp_box)

	bottom_bar = HBoxContainer.new()
	bottom_bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	bottom_bar.offset_left = -30
	bottom_bar.offset_right = -30
	bottom_bar.offset_top = -16
	bottom_bar.offset_bottom = -16
	bottom_bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	bottom_bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bottom_bar.add_theme_constant_override("separation", 10)
	hud.add_child(bottom_bar)
	bottom_bar.add_child(_button("НАУЧНЫЙ ТЕРМИНАЛ (F1)", _open_terminal, 16))
	if link.is_running():
		bottom_bar.add_child(_button("QR ДЛЯ ТЕЛЕФОНА (F2)", _toggle_qr_popup, 16))
		var st := _label("", 14, C_DIM)
		st.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		st.add_to_group("link_status")
		bottom_bar.add_child(st)
	qr_popup = _qr_panel()
	qr_popup.set_anchors_preset(Control.PRESET_CENTER)
	qr_popup.grow_horizontal = Control.GROW_DIRECTION_BOTH
	qr_popup.grow_vertical = Control.GROW_DIRECTION_BOTH
	qr_popup.visible = false
	hud.add_child(qr_popup)


func _show_menu() -> void:
	state = State.MENU
	intro_on = false
	_flow += 1
	_radio_gen += 1
	hud.visible = false
	overlay.visible = false
	merged = false
	holo_busy = false
	tau = 0.0
	ship_off = Vector2.ZERO
	t_ab = Mission.AB_TIME
	space.reset()
	space.set_exterior(true, "orbit")
	space.ext_shift = -3.2
	_letterbox(false)
	sfx.start_ambient()
	_clear(menu)
	menu.visible = true
	var qp := _qr_panel()
	qp.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	qp.offset_right = -24
	qp.offset_bottom = -24
	qp.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	qp.grow_vertical = Control.GROW_DIRECTION_BEGIN
	menu.add_child(qp)
	var shade := ColorRect.new()
	shade.color = Color(0.0, 0.02, 0.05, 0.74)
	shade.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	shade.offset_right = 640
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu.add_child(shade)
	var box := _vbox(11)
	box.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	box.offset_left = 64
	box.offset_right = 596
	box.offset_top = 40
	box.offset_bottom = -24
	menu.add_child(box)
	box.add_child(_label("КООПЕРАТИВНАЯ ФИЗИЧЕСКАЯ МИССИЯ ДЛЯ ДВОИХ", 15, C_DIM))
	box.add_child(_label("LAST VECTOR", 74, C_ACCENT))
	box.add_child(_label("Два астероида. Одно столкновение. Один шанс рассчитать курс.", 19, C_TEXT, true))
	box.add_child(_gap(4))
	box.add_child(_label("ПИЛОТ — за этим компьютером: окно, сканер, радар, двигатели. Формул у него нет.", 16, C_TEXT, true))
	box.add_child(_label("УЧЁНЫЙ — второй игрок: научный терминал на телефоне — справочник, плотности, калькулятор. Наведите камеру на QR-код справа: телефон будет на связи с кораблём.", 16, C_TEXT, true))
	box.add_child(_label("Говорите вслух: теория у Учёного, практика — у Пилота.", 16, C_GOLD, true))
	box.add_child(_gap(6))
	box.add_child(_button("НАЧАТЬ МИССИЮ", _new_game.bind(true)))
	box.add_child(_button("КАК ИГРАТЬ", _show_howto))
	box.add_child(_button("ОТКРЫТЬ НАУЧНЫЙ ТЕРМИНАЛ", _open_terminal))
	box.add_child(_button("ВЫХОД", get_tree().quit))
	box.add_child(_gap(4))
	box.add_child(_label("Мышь — кнопки · Enter — подтвердить · F1 — терминал · F2 — QR-код", 14, C_DIM, true))
	var cr := _label("Шрифты Exo 2 и JetBrains Mono (SIL OFL) · звуки Kenney.nl (CC0) · движок Godot (MIT)", 12, Color(C_DIM, 0.75))
	cr.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	cr.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	cr.offset_right = -24
	cr.offset_top = 16
	menu.add_child(cr)


func _show_howto() -> void:
	_clear(overlay)
	overlay.visible = true
	menu.visible = false  # its QR panel would cover the dialog
	var p := _anchored_panel(overlay, Vector2(760, 0), false)
	var v := _vbox(8)
	p.add_child(v)
	v.add_child(_label("КАК ИГРАТЬ", 28, C_ACCENT, false, true))
	v.add_child(_label("Пилот видит приборы, Учёный знает физику. Победить можно только вместе.", 16, C_TEXT, true, true))
	v.add_child(_sep())
	var steps := [
		["1 · АНАЛИЗ", "Пилот сканирует астероиды и диктует диаметр и линии спектра. Учёный находит материал в атласе, берёт плотность и считает массу: V = 4/3·π·r³, m = ρ·V."],
		["2 · ИМПУЛЬС", "Пилот читает с радара скорости и курсы. Учёный считает импульс системы по осям: p_x, p_y."],
		["3 · ТРАЕКТОРИЯ", "Удар неупругий — астероиды слипнутся. Скорость обломка: v = p / (m_A + m_B). Радар рисует прогноз."],
		["4 · МАНЁВР", "40 секунд! Учёный считает курс тяги (перпендикулярно обломку) и Δv = 60 м / t. Пилот вводит и запускает двигатели."],
	]
	for s in steps:
		v.add_child(_label(s[0], 18, C_GOLD))
		v.add_child(_label(s[1], 15, C_TEXT, true))
	v.add_child(_sep())
	v.add_child(_label("Ошибка стоит 15 секунд. После каждой сцены — контейнер снабжения со случайной наградой.", 15, C_DIM, true, true))
	var b := _button("ПОНЯТНО", _close_howto)
	v.add_child(b)


func _close_howto() -> void:
	overlay.visible = false
	if state == State.MENU:
		menu.visible = true


func _draw_markers() -> void:
	var font := markers.get_theme_default_font()
	# 3D labels of the hologram / cinematic / replay
	for tg in space.tags:
		var sp0: Dictionary = space.screen_of(Vector2.ZERO, tg["pos"])
		if not sp0["on"]:
			continue
		var tp: Vector2 = sp0["pos"] + tg.get("off", Vector2(10, -8))
		markers.draw_string_outline(font, tp, tg["text"], HORIZONTAL_ALIGNMENT_LEFT, -1, 17, 6, Color(0, 0, 0, 0.85))
		markers.draw_string(font, tp, tg["text"], HORIZONTAL_ALIGNMENT_LEFT, -1, 17, tg["color"])
	if state in [State.MENU, State.LOSE, State.WIN, State.CINEMA, State.REPLAY] or holo_busy:
		return
	var vp := markers.get_viewport_rect().size
	if not space.exterior:
		var c := vp / 2.0
		var col := Color(C_ACCENT, 0.35)
		markers.draw_arc(c, 22.0, 0, TAU, 32, col, 1.0)
		for d in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
			markers.draw_line(c + d * 28.0, c + d * 40.0, col, 1.0)
	var ship := Mission.ship0() + ship_off
	var items: Array = []
	if not merged:
		items.append(["A", Mission.pos_before("A", t_ab), C_A])
		items.append(["B", Mission.pos_before("B", t_ab), C_B])
	else:
		items.append(["ОБЛОМОК", Mission.debris_pos(tau), C_ALARM])
	for it in items:
		var p: Vector2 = it[1]
		var sp: Dictionary = space.screen_of(p)
		if not sp["on"]:
			continue
		var pos: Vector2 = sp["pos"]
		var col2: Color = it[2]
		var dist := (p - ship).length()
		var h := 16.0
		if merged:  # the debris cloud is big: brackets follow its apparent size
			h = clampf(40.0 / maxf(dist, 1.0) * vp.y * 0.71, 16.0, 150.0)
		if scan_key == it[0] and scanning:
			h += 10.0 * fmod(Time.get_ticks_msec() / 400.0, 1.0)
		for sx in [-1.0, 1.0]:
			for sy in [-1.0, 1.0]:
				var corner := pos + Vector2(sx, sy) * h
				markers.draw_line(corner, corner - Vector2(sx * 7.0, 0), col2, 2.0)
				markers.draw_line(corner, corner - Vector2(0, sy * 7.0), col2, 2.0)
		var dtxt := ("%s км" % _fmt(dist / 1000.0, 1)) if dist >= 1000.0 else ("%d м" % int(dist))
		markers.draw_string(font, pos + Vector2(h + 6, -h + 10), "%s · %s" % [it[0], dtxt], HORIZONTAL_ALIGNMENT_LEFT, -1, 14, col2)


func _make_fonts() -> void:
	# variable fonts: pick the weight; each one borrows missing glyphs from the other
	# (Exo 2 has no → τ θ, JetBrains Mono has no Kazakh letters)
	var wght := TextServerManager.get_primary_interface().name_to_tag("wght")
	var ui := FontVariation.new()
	ui.base_font = FONT_UI_FILE
	ui.variation_opentype = {wght: 600}
	ui.fallbacks = [FONT_MONO_FILE]
	font_ui = ui
	var mono := FontVariation.new()
	mono.base_font = FONT_MONO_FILE
	mono.variation_opentype = {wght: 600}
	mono.fallbacks = [FONT_UI_FILE]
	font_mono = mono


func _make_theme() -> Theme:
	_make_fonts()
	var t := Theme.new()
	t.default_font = font_ui
	t.default_font_size = 18
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.1, 0.16, 0.92)
	sb.border_color = Color(C_ACCENT, 0.8)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	var sb_h: StyleBoxFlat = sb.duplicate()
	sb_h.bg_color = Color(0.1, 0.24, 0.34, 0.96)
	sb_h.border_color = C_ACCENT
	var sb_p: StyleBoxFlat = sb.duplicate()
	sb_p.bg_color = Color(0.15, 0.4, 0.5, 1.0)
	t.set_stylebox("normal", "Button", sb)
	t.set_stylebox("hover", "Button", sb_h)
	t.set_stylebox("pressed", "Button", sb_p)
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_color("font_color", "Button", Color(0.85, 0.95, 1.0))
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", Color.WHITE)
	var pn := StyleBoxFlat.new()
	pn.bg_color = Color(0.025, 0.045, 0.08, 0.88)
	pn.border_color = Color(C_ACCENT, 0.45)
	pn.set_border_width_all(1)
	pn.set_corner_radius_all(8)
	pn.content_margin_left = 16
	pn.content_margin_right = 16
	pn.content_margin_top = 10
	pn.content_margin_bottom = 10
	t.set_stylebox("panel", "PanelContainer", pn)
	var le := StyleBoxFlat.new()
	le.bg_color = Color(0.01, 0.03, 0.06)
	le.border_color = C_ACCENT
	le.set_border_width_all(2)
	le.set_corner_radius_all(4)
	le.content_margin_left = 8
	le.content_margin_right = 8
	var le_ro: StyleBoxFlat = le.duplicate()
	le_ro.border_color = C_OK
	t.set_stylebox("normal", "LineEdit", le)
	t.set_stylebox("focus", "LineEdit", le)
	t.set_stylebox("read_only", "LineEdit", le_ro)
	t.set_font_size("font_size", "LineEdit", 22)
	t.set_font("font", "LineEdit", font_mono)
	t.set_color("font_color", "LineEdit", Color.WHITE)
	t.set_color("font_uneditable_color", "LineEdit", C_OK)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.1, 0.12, 0.16)
	bg.set_corner_radius_all(4)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color.WHITE
	fill.set_corner_radius_all(4)
	t.set_stylebox("background", "ProgressBar", bg)
	t.set_stylebox("fill", "ProgressBar", fill)
	var sep := StyleBoxLine.new()
	sep.color = Color(C_ACCENT, 0.35)
	sep.thickness = 1
	t.set_stylebox("separator", "HSeparator", sep)
	return t


# ================================================================ cinematic + phone link UI

func _letterbox(on: bool, caption: String = "") -> void:
	cine_caption.text = caption
	if on:
		cine.visible = true
		var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(cine_top, "offset_bottom", 64.0, 0.5)
		tw.tween_property(cine_bottom, "offset_top", -72.0, 0.5)
	else:
		cine_top.offset_bottom = 0.0
		cine_bottom.offset_top = 0.0
		cine.visible = false


func _caption(text: String) -> void:
	cine_caption.text = text
	cine_caption.visible_ratio = 0.0
	create_tween().tween_property(cine_caption, "visible_ratio", 1.0, maxf(text.length() * 0.012, 0.1))


func _link_state() -> Dictionary:
	var before := scene <= 3 and not merged
	return {
		"state": STATE_NAMES[state], "scene": scene, "step": STEPS[clampi(scene, 1, 4) - 1],
		"timer_title": "ДО СТОЛКНОВЕНИЯ A и B" if before else "ДО ПЕРЕСЕЧЕНИЯ С ОБЛОМКОМ",
		"t_left": maxf(t_ab if before else Mission.LEAD - tau, 0.0),
		"danger": space.alarm_active, "fuel": fuel, "mistakes": total_mistakes, "radio": last_radio,
	}


func _on_phone_connected() -> void:
	if hud.visible:
		_radio("ЦУП: Научный терминал Учёного подключён к кораблю. Связь есть!", C_OK)
	sfx.play("success")


func _toggle_qr_popup() -> void:
	qr_popup.visible = not qr_popup.visible


## "Scientist's phone" panel: QR code of the terminal served by the game, its address and the link status.
func _qr_panel() -> PanelContainer:
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(300, 0)
	var v := _vbox(6)
	p.add_child(v)
	v.add_child(_label("ТЕЛЕФОН УЧЁНОГО", 16, C_ACCENT, false, true))
	if not link.is_running() or link.url() == "":
		v.add_child(_label("Откройте файл terminal/index.html на телефоне или втором компьютере.", 14, C_TEXT, true, true))
		return p
	var q := QrView.new()
	q.custom_minimum_size = Vector2(196, 196)
	q.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	q.text = link.url()
	q.add_to_group("link_qr")
	v.add_child(q)
	var ul := _label(link.url(), 15, C_TEXT, false, true)
	ul.add_to_group("link_url")
	v.add_child(ul)
	var st := _label("", 14, C_DIM, false, true)
	st.add_to_group("link_status")
	v.add_child(st)
	v.add_child(_label("Наведите камеру телефона на код. Телефон и компьютер — в одной Wi-Fi сети (или раздайте интернет с телефона).", 12, C_DIM, true, true))
	if link.addresses.size() > 1:
		var b := _button("ДРУГОЙ АДРЕС", _next_link_address, 13)
		b.custom_minimum_size = Vector2(0, 30)
		v.add_child(b)
	_link_online = not link.phone_online()  # force a refresh of the status labels
	return p


func _next_link_address() -> void:
	link.next_address()
	for q in get_tree().get_nodes_in_group("link_qr"):
		q.text = link.url()
	for l in get_tree().get_nodes_in_group("link_url"):
		(l as Label).text = link.url()


func _update_link_ui() -> void:
	if not link.is_running():
		return
	var on: bool = link.phone_online()
	if on == _link_online:
		return
	_link_online = on
	for l in get_tree().get_nodes_in_group("link_status"):
		var lb := l as Label
		lb.text = "● УЧЁНЫЙ НА СВЯЗИ" if on else "○ телефон не подключён"
		lb.add_theme_color_override("font_color", C_OK if on else C_DIM)


# ================================================================ small helpers

func _full(parent: Control) -> Control:
	var c := Control.new()
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(c)
	return c


func _label(text: String, size: int = 18, color: Color = C_TEXT, wrap: bool = false, center: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if center:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l


func _button(text: String, cb: Callable, size: int = 20) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", size)
	b.custom_minimum_size = Vector2(0, 42)
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(_press.bind(cb))
	return b


func _press(cb: Callable) -> void:
	sfx.play("click")
	cb.call()


func _field_row(name: String, prefix: String, unit: String) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var pl := _label(prefix, 18, C_TEXT)
	pl.custom_minimum_size = Vector2(104, 0)
	pl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(pl)
	var le := LineEdit.new()
	le.custom_minimum_size = Vector2(150, 40)
	le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	le.placeholder_text = "0"
	le.alignment = HORIZONTAL_ALIGNMENT_CENTER
	le.text_submitted.connect(func(_t: String) -> void: _submit_current())
	row.add_child(le)
	var ul := _label(unit, 16, C_DIM)
	ul.custom_minimum_size = Vector2(52, 0)
	ul.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(ul)
	var mk := _label("", 22, C_OK)
	mk.custom_minimum_size = Vector2(20, 0)
	mk.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(mk)
	fields[name] = le
	marks[name] = mk
	if got.has(name):
		le.text = _fmt(got[name], 2)
		le.editable = false
		mk.text = "✓"
	return row


## Number from a field, or null. Accepts "32 673", "32673,5", "1.5e4".
func _val(name: String) -> Variant:
	if not fields.has(name):
		return null
	var le: LineEdit = fields[name]
	var s := le.text.strip_edges().replace(" ", "").replace(" ", "").replace(" ", "").replace(",", ".").replace("−", "-")
	if not s.is_valid_float():
		return null
	return s.to_float()


func _feedback(text: String, color: Color) -> void:
	if feedback:
		feedback.text = text
		feedback.add_theme_color_override("font_color", color)
		_scroll_to_feedback.call_deferred()


func _scroll_to_feedback() -> void:
	await get_tree().process_frame
	if feedback and is_instance_valid(feedback) and feedback.is_inside_tree():
		comp_scroll.ensure_control_visible(feedback)


func _vbox(sep: int) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	return v


func _spacer() -> Control:
	var c := Control.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


func _gap(h: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


func _sep() -> HSeparator:
	return HSeparator.new()


func _reading(title: String, value: String) -> Control:
	var row := HBoxContainer.new()
	var tl := _label(title, 15, C_DIM)
	tl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(tl)
	row.add_child(_spacer())
	row.add_child(_label(value, 18, C_TEXT))
	return row


func _stat(title: String, value: String) -> Control:
	var row := HBoxContainer.new()
	row.add_child(_label(title, 17, C_DIM))
	row.add_child(_spacer())
	var vl := _label(value, 17, C_TEXT, true)
	vl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	vl.custom_minimum_size = Vector2(390, 0)
	row.add_child(vl)
	return row


func _anchored_panel(parent: Control, min_size: Vector2, at_bottom: bool) -> PanelContainer:
	var p := PanelContainer.new()
	p.custom_minimum_size = min_size
	if at_bottom:
		p.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
		p.offset_top = -24
		p.offset_bottom = -24
		p.grow_vertical = Control.GROW_DIRECTION_BEGIN
	else:
		p.set_anchors_preset(Control.PRESET_CENTER)
		p.grow_vertical = Control.GROW_DIRECTION_BOTH
	p.grow_horizontal = Control.GROW_DIRECTION_BOTH
	parent.add_child(p)
	return p


func _clear(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()


func _radio(text: String, color: Color = Color(0.72, 0.9, 1.0)) -> void:
	last_radio = text
	var l := _label(text, 15, color, true)
	l.visible_ratio = 0.0
	radio_box.add_child(l)
	while radio_box.get_child_count() > 3:
		var old := radio_box.get_child(0)
		radio_box.remove_child(old)
		old.queue_free()
	var tw := create_tween()
	tw.tween_property(l, "visible_ratio", 1.0, text.length() * 0.016)
	sfx.play("radio")


func _radio_seq(lines: Array, gap: float = 2.6) -> void:
	_radio_gen += 1
	var my := _radio_gen
	for line in lines:
		if my != _radio_gen:
			return
		_radio(line)
		await get_tree().create_timer(gap).timeout


func _mmss(t: float) -> String:
	var s := int(t)
	return "%02d:%02d" % [floori(s / 60.0), s % 60]


## 32672.56 -> "32 673", with `dec` decimals and a comma as the decimal sign.
func _fmt(v: float, dec: int = 0) -> String:
	var s := ("%." + str(dec) + "f") % absf(v)
	var parts := s.split(".")
	var ip: String = parts[0]
	var grouped := ""
	var cnt := 0
	for i in range(ip.length() - 1, -1, -1):
		grouped = ip[i] + grouped
		cnt += 1
		if cnt % 3 == 0 and i > 0:
			grouped = " " + grouped
	var out := grouped
	if parts.size() > 1:
		out += "," + parts[1]
	return ("−" if v < 0.0 else "") + out


func _minus(v: int) -> String:
	return ("−" + str(-v)) if v < 0 else str(v)


# ================================================================ testing hooks

func _selftest() -> void:
	var fails := 0
	var ma := Mission.mass_t("A")
	var mb := Mission.mass_t("B")
	print("mA=%.1f t  mB=%.1f t" % [ma, mb])
	var expect_true := [
		Mission.check_mass("A", ma)["ok"], Mission.check_mass("B", mb)["ok"],
		Mission.check_mass("A", 32673.0)["ok"], Mission.check_mass("B", 35343.0)["ok"],
		Mission.check_mass("A", 7800.0 * 4.0 / 3.0 * 3.14 * 1000.0 / 1000.0)["ok"],  # pi = 3.14 is fine
		Mission.check_momentum(ma * 18.0, mb * 12.0, ma, mb)["ok"],
	]
	for e in expect_true:
		if not e:
			fails += 1
			print("expected ok failed")
	var diag := {
		"диаметр": Mission.check_mass("A", ma * 8.0)["msg"],
		"килограмм": Mission.check_mass("B", mb * 1000.0)["msg"],
		"Железокаменная": Mission.check_mass("A", 5000.0 * Mission.volume(20.0) / 1000.0)["msg"],
		"4/3": Mission.check_mass("B", mb * 0.75)["msg"],
		"оси": Mission.check_momentum(mb * 12.0, ma * 18.0, ma, mb)["msg"],
		"вектор": Mission.check_momentum(ma * 18.0 + mb * 12.0, mb * 12.0, ma, mb)["msg"],
	}
	var px := ma * 18.0
	var py := mb * 12.0
	var v := Mission.debris_v()
	if not Mission.check_velocity(v.x, v.y, px, py, ma, mb)["ok"]:
		fails += 1
		print("velocity truth failed")
	diag["среднее"] = Mission.check_velocity(9.0, 6.0, px, py, ma, mb)["msg"]
	diag["одного"] = Mission.check_velocity(px / ma, py / mb, px, py, ma, mb)["msg"]
	for k in diag:
		if String(diag[k]).find(k) < 0:
			fails += 1
			print("diagnosis '%s' missing in: %s" % [k, diag[k]])
	print("debris v = (%.3f; %.3f) |v| = %.3f heading %.1f°" % [v.x, v.y, v.length(), Mission.heading_of(v)])
	if Mission.debris_pos(Mission.LEAD).distance_to(Mission.ship0()) > 0.01:
		fails += 1
		print("ship is not on the debris path")
	for key in ["A", "B"]:
		if Mission.pos_before(key, 0.0).length() > 0.001:
			fails += 1
	var perp := Mission.heading_of(v) + 90.0
	var m1 := Mission.miss_distance(1.5, perp, 40.0)
	var m2 := Mission.miss_distance(2.0, Mission.heading_of(v), 40.0)
	var m3 := Mission.miss_distance(1.5, perp - 180.0, 40.0)
	print("miss: perpendicular 1.5 m/s @40 s = %.1f m, along course = %.1f m, other side = %.1f m" % [m1, m2, m3])
	if m1 < Mission.SAFE_OK or m3 < Mission.SAFE_OK or m2 > 5.0:
		fails += 1
		print("maneuver geometry bad")
	if Mission.miss_distance(1.2, perp, 40.0) >= Mission.SAFE_OK:
		fails += 1
		print("too small dv accepted")
	# the terminal must show the same data as the game
	var html := FileAccess.get_file_as_string("res://" + TERMINAL)
	if html == "":
		fails += 1
		print("terminal not found")
	for mt in Mission.MATERIALS:
		var lines := PackedStringArray()
		for l in mt["lines"]:
			lines.append(str(l))
		var sig := "\"%s\", rho: %d, lines: [%s]" % [mt["name"], int(mt["rho"]), ", ".join(lines)]
		if html.find(sig) < 0:
			fails += 1
			print("terminal is missing: ", sig)
	var counts := {"common": 0, "rare": 0, "legendary": 0}
	for n in 3000:
		var r: Dictionary = Mission.roll_reward(n % 2 == 0)
		counts[r["rarity"]] += 1
	print("reward rarity counts: ", counts)
	print("fmt: ", _fmt(32672.56), " | ", _fmt(8.6467, 2), " | ", _fmt(-95.0))
	print("SELFTEST ", "OK" if fails == 0 else "FAIL %d" % fails)
	get_tree().quit(0 if fails == 0 else 1)


func _debug_solve_until(n: int) -> void:
	got["mA"] = 32673.0
	got["mB"] = 35343.0
	if n > 2:
		got["px"] = 588114.0
		got["py"] = 424116.0
	if n > 3:
		got["vx"] = 8.65
		got["vy"] = 6.24


## Test helper: waits until `cond` is true (or `timeout` seconds pass).
func _until(cond: Callable, timeout: float) -> void:
	var t0 := Time.get_ticks_msec()
	while not cond.call() and Time.get_ticks_msec() - t0 < timeout * 1000.0:
		await get_tree().process_frame


func _take_shot() -> void:
	var wait := 2.6
	match shot_scene:
		"link_hold":
			wait = 14.0
		"link_demo":  # for testing the phone: menu → scene 1 → a mistake → the impact cinematic
			await get_tree().create_timer(12.0).timeout
			_new_game()
			_scan("A")
			await get_tree().create_timer(8.0).timeout
			(fields["mA"] as LineEdit).text = str(int(Mission.mass_t("A") * 8.0))
			(fields["mB"] as LineEdit).text = "35343"
			_submit_current()
			await get_tree().create_timer(10.0).timeout
			_debug_solve_until(4)
			scene = 3
			t_ab = 120.0
			_cinematic()
			wait = 30.0
		"qr_popup":
			_new_game()
			await get_tree().create_timer(0.5).timeout
			_toggle_qr_popup()
			wait = 1.0
		"s3_holo", "s3_holo_wrong":
			_new_game()
			_debug_solve_until(3)
			_start_scene(3)
			await get_tree().create_timer(0.6).timeout
			var right := shot_scene == "s3_holo"
			(fields["vx"] as LineEdit).text = "8,65" if right else "9"
			(fields["vy"] as LineEdit).text = "6,24" if right else "6"
			_submit_current()
			wait = 6.2 if right else 5.0
		"cine_freeze", "cine_par", "cine_impact":
			_new_game()
			_debug_solve_until(4)
			scene = 3
			t_ab = 200.0
			_cinematic()
			wait = {"cine_freeze": 3.9, "cine_par": 6.7, "cine_impact": 10.6}[shot_scene]
		"replay", "win_dart", "solution":
			_new_game()
			_debug_solve_until(4)
			_start_maneuver()
			await get_tree().create_timer(0.3).timeout
			(fields["heading"] as LineEdit).text = "126"
			(fields["dv"] as LineEdit).text = "1,6"
			_launch()
			if shot_scene == "replay":
				await _until(func() -> bool: return state == State.REPLAY and space.tags.size() > 0, 60.0)
				wait = 0.5
			else:
				await _until(func() -> bool: return state == State.WIN, 60.0)
				wait = 2.6
				if shot_scene == "solution":
					await get_tree().create_timer(1.0).timeout
					_show_solution()
					wait = 0.8
		"intro1", "intro2", "intro3":
			_new_game(true)
			wait = {"intro1": 1.8, "intro2": 4.6, "intro3": 8.0}[shot_scene]
		"menu":
			wait = 2.0
		"howto":
			_show_howto()
			wait = 1.0
		"s1":
			_new_game()
			wait = 3.5
		"s1_scan":
			_new_game()
			await get_tree().create_timer(0.5).timeout
			_scan("A")
			wait = 2.4
		"s1_wrong":
			_new_game()
			_scan("B")
			await get_tree().create_timer(1.3).timeout
			(fields["mA"] as LineEdit).text = "32673"
			(fields["mB"] as LineEdit).text = str(int(Mission.mass_t("B") * 8.0))
			_submit_current()
			wait = 1.5
		"s2":
			_new_game()
			_debug_solve_until(2)
			_start_scene(2)
		"s3", "s3_pred":
			_new_game()
			_debug_solve_until(3)
			_start_scene(3)
			if shot_scene == "s3_pred":
				await get_tree().create_timer(0.8).timeout
				(fields["vx"] as LineEdit).text = "8,65"
				(fields["vy"] as LineEdit).text = "6,24"
				_submit_current()
				wait = 1.2
		"crate_open":
			_new_game()
			_debug_solve_until(2)
			(fields["mA"] as LineEdit).text = "32673"
			(fields["mB"] as LineEdit).text = "35343"
			_submit_current()
			await get_tree().create_timer(2.2).timeout
			_open_crate()
			wait = 3.4
		"impact":
			_new_game()
			_debug_solve_until(4)
			scene = 3
			t_ab = 200.0
			_cinematic()
			wait = 3.6
		"s4", "s4_preview":
			_new_game()
			_debug_solve_until(4)
			_start_maneuver()
			if shot_scene == "s4_preview":
				await get_tree().create_timer(0.5).timeout
				for kv in [["heading", "126"], ["dv", "1,6"]]:
					var le: LineEdit = fields[kv[0]]
					le.text = kv[1]
					le.text_changed.emit(le.text)
			wait = 4.0
		"s3_inst":
			_new_game()
			_debug_solve_until(3)
			_start_scene(3)
			await get_tree().create_timer(0.5).timeout
			(instruments["vx"] as Control).call("_set_from_user", 8.65, 0.01)
			(instruments["vy"] as Control).call("_set_from_user", -3.4, 0.01)
			wait = 1.0
		"burn", "win":
			_new_game()
			_debug_solve_until(4)
			_start_maneuver()
			await get_tree().create_timer(0.3).timeout
			(fields["heading"] as LineEdit).text = "126"
			(fields["dv"] as LineEdit).text = "1,6"
			_launch()
			wait = 12.4
			if shot_scene == "win":
				await _until(func() -> bool: return state == State.WIN, 60.0)
				wait = 1.0
		"lose_hit":
			_new_game()
			_debug_solve_until(4)
			_start_maneuver()
			await get_tree().create_timer(0.3).timeout
			(fields["heading"] as LineEdit).text = "36"
			(fields["dv"] as LineEdit).text = "2"
			_launch()
			wait = 19.5
		"lose_time":
			_new_game()
			t_ab = 0.3
			wait = 1.5
	await get_tree().create_timer(wait).timeout
	var img := get_viewport().get_texture().get_image()
	img.save_png(shot_path)
	print("SHOT saved ", shot_path, " state=", state)
	get_tree().quit()
