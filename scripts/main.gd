extends Node
## Game flow and UI for «На связи»: menu, levels, module panels, supply crates, win/lose screens.

const Station = preload("res://scripts/station.gd")
const Gen = preload("res://scripts/modules.gd")
const Sfx = preload("res://scripts/sfx.gd")
const ResistorView = preload("res://scripts/resistor_view.gd")
const Pict = preload("res://scripts/pict.gd")

const C_TEXT := Color(0.86, 0.94, 1.0)
const C_DIM := Color(0.55, 0.68, 0.8)
const C_ACCENT := Color(0.25, 0.82, 1.0)
const C_ALARM := Color(1.0, 0.32, 0.3)
const C_OK := Color(0.3, 1.0, 0.6)
const C_GOLD := Color(1.0, 0.75, 0.3)

const LEVELS := [
	{"modules": ["power", "spring"], "time": 240.0, "title": "УРОВЕНЬ 1 · МИКРОМЕТЕОРИТ"},
	{"modules": ["power", "spring", "heat"], "time": 300.0, "title": "УРОВЕНЬ 2 · МАГНИТНАЯ БУРЯ"},
]
const PENALTY := 15.0
const SLOT := {"power": 0, "spring": 1, "heat": 2}
const NAMES := {"power": "ПИТАНИЕ", "spring": "ЗАХВАТ", "heat": "ТЕРМОКОНТРОЛЬ"}
const LETTERS := ["А", "Б", "В", "Г"]
const MANUAL := "uchebnik/index.html"

enum State { MENU, PLAY, CRATE, WIN, LOSE }

var state: int = State.MENU
var station: Node3D
var sfx: Node
var level := 0
var time_left := 0.0
var level_time := 0.0
var mistakes := 0
var total_mistakes := 0
var total_time := 0.0
var tasks: Dictionary = {}
var solved: Dictionary = {}
var bonus_time := 0.0
var shields := 0
var hints := false
var patches := 0
var rewards_got: Array = []
var focused := ""
var crate_opened := false
var _alarm_tick := -1
var _radio_gen := 0

var hud: Control
var menu: Control
var overlay: Control
var level_label: Label
var battery_label: Label
var battery_bar: ProgressBar
var mistakes_label: Label
var bonus_label: Label
var radio_box: VBoxContainer
var radio_panel: PanelContainer
var bottom_bar: HBoxContainer
var panel: PanelContainer
var panel_box: VBoxContainer
var feedback: Label
var answer_edit: LineEdit
var crate_roll: Label
var crate_rar: Label
var crate_desc: Label
var crate_btns: HBoxContainer
var shot_path := ""
var shot_scene := ""


func _ready() -> void:
	randomize()
	station = Station.new()
	add_child(station)
	station.console_clicked.connect(_on_console_clicked)
	sfx = Sfx.new()
	add_child(sfx)
	get_viewport().physics_object_picking = true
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

func _new_game() -> void:
	total_mistakes = 0
	total_time = 0.0
	bonus_time = 0.0
	shields = 0
	hints = false
	patches = 0
	rewards_got = []
	_start_level(0)


func _start_level(n: int) -> void:
	level = n
	state = State.PLAY
	var cfg: Dictionary = LEVELS[n]
	tasks.clear()
	solved.clear()
	for i in 3:
		station.set_console_state(i, "off")
	for kind in cfg["modules"]:
		tasks[kind] = Gen.make(kind)
		solved[kind] = false
		station.set_console_state(SLOT[kind], "broken")
	level_time = float(cfg["time"]) + bonus_time
	bonus_time = 0.0
	time_left = level_time
	mistakes = 0
	_alarm_tick = -1
	focused = ""
	menu.visible = false
	overlay.visible = false
	hud.visible = true
	panel.visible = false
	bottom_bar.visible = true
	radio_panel.visible = true
	station.hide_crate()
	station.alarm_active = true
	station.focus(-1)
	sfx.start_ambient()
	level_label.text = "СТАНЦИЯ «ТҰЛПАР» · " + String(cfg["title"])
	_clear(radio_box)
	_rebuild_bottom()
	var mods: Array = cfg["modules"]
	var names := PackedStringArray()
	for kind in mods:
		names.append(String(NAMES[kind]))
	if n == 0:
		_radio_seq([
			"ЦУП: Станция «Тұлпар», говорит ЦУП. Вас задел микрометеорит.",
			"ЦУП: Отказали модули %s. Батареи хватит на %s." % [" и ".join(names), _mmss(level_time)],
			"ЦУП: Подойдите к пульту и опишите, что видите. Бортовой учебник у нас — посчитаем вместе.",
		])
	else:
		_radio_seq([
			"ЦУП: Магнитная буря! Снова отказы — теперь три модуля.",
			"ЦУП: Добавился ТЕРМОКОНТРОЛЬ: хладагент замерзает. Смотрим §3.",
			"ЦУП: Батарея: %s. Спокойно, считаем по учебнику." % _mmss(level_time),
		])


func _submit(kind: String, value: float) -> void:
	if state != State.PLAY or not tasks.has(kind) or solved[kind]:
		return
	if Gen.check(tasks[kind], value):
		solved[kind] = true
		station.set_console_state(SLOT[kind], "fixed")
		sfx.play("success")
		_radio("ЦУП: Модуль «%s» в норме. Отличная работа!" % NAMES[kind], C_OK)
		_open_panel(kind)
		_rebuild_bottom()
		if _all_solved():
			_level_complete()
	else:
		sfx.play("error")
		station.flash_alarm()
		if shields > 0:
			shields -= 1
			_feedback("Предохранитель сработал: ошибка без штрафа. Перепроверьте расчёт.", C_GOLD)
		else:
			time_left -= PENALTY
			mistakes += 1
			_feedback("СБОЙ! −%d с батареи. Перепроверьте расчёт вместе с ЦУП." % int(PENALTY), C_ALARM)


func _all_solved() -> bool:
	for k in solved:
		if not solved[k]:
			return false
	return true


func _level_complete() -> void:
	state = State.CRATE
	total_time += level_time - time_left
	total_mistakes += mistakes
	station.alarm_active = false
	_radio_gen += 1
	_radio("ЦУП: Все системы в норме! К вам пристыковался грузовик — контейнер снабжения на борту.", C_OK)
	await get_tree().create_timer(1.4).timeout
	if state != State.CRATE:
		return
	panel.visible = false
	bottom_bar.visible = false
	radio_panel.visible = false
	battery_label.text = "СВЯЗЬ ВОССТАНОВЛЕНА"
	battery_label.add_theme_color_override("font_color", C_OK)
	station.focus_crate()
	station.show_crate()
	_show_crate_ui()


func _show_crate_ui() -> void:
	crate_opened = false
	_clear(overlay)
	overlay.visible = true
	var p := _anchored_panel(overlay, Vector2(560, 0), true)
	var v := _vbox(8)
	p.add_child(v)
	v.add_child(_label("КОНТЕЙНЕР СНАБЖЕНИЯ", 26, C_GOLD, false, true))
	var note := "Награда за восстановленную связь."
	if mistakes == 0:
		note += " Ни одного сбоя: шанс на легендарную награду удвоен!"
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
	station.open_crate()
	sfx.play("open")
	var reward: Dictionary = Gen.roll_reward(mistakes == 0)
	var pool: Array = Gen.REWARDS
	var delay := 0.045
	for k in 18:
		var r: Dictionary = pool[randi() % pool.size()]
		crate_roll.text = r["name"]
		crate_roll.add_theme_color_override("font_color", Gen.RARITY[r["rarity"]]["color"])
		sfx.play("tick")
		await get_tree().create_timer(delay).timeout
		delay *= 1.12
	var rc: Color = Gen.RARITY[reward["rarity"]]["color"]
	crate_roll.text = reward["name"]
	crate_roll.add_theme_color_override("font_color", rc)
	crate_rar.text = Gen.RARITY[reward["rarity"]]["title"]
	crate_rar.add_theme_color_override("font_color", rc)
	crate_desc.text = reward["desc"]
	station.crate_burst(rc)
	sfx.play("reveal")
	_apply_reward(reward)
	var last := level >= LEVELS.size() - 1
	crate_btns.add_child(_button("ФИНАЛ МИССИИ" if last else "ДАЛЕЕ: УРОВЕНЬ %d" % (level + 2), _after_crate))


func _apply_reward(r: Dictionary) -> void:
	match String(r["effect"]):
		"time":
			bonus_time += float(r["value"])
		"shield":
			shields += 1
		"hint":
			hints = true
	if r.get("patch", false):
		patches += 1
	rewards_got.append(r["name"])


func _after_crate() -> void:
	station.hide_crate()
	overlay.visible = false
	if level >= LEVELS.size() - 1:
		_win()
	else:
		_start_level(level + 1)


func _win() -> void:
	state = State.WIN
	hud.visible = false
	for i in 3:
		station.set_console_state(i, "fixed")
	station.alarm_active = false
	station.menu_spin = true
	sfx.play("success")
	_clear(overlay)
	overlay.visible = true
	var p := _anchored_panel(overlay, Vector2(640, 0), false)
	var v := _vbox(10)
	p.add_child(v)
	v.add_child(_label("СВЯЗЬ С ЗЕМЛЁЙ ВОССТАНОВЛЕНА", 30, C_OK, false, true))
	v.add_child(_label("Экипаж «Тұлпара» и ЦУП справились вместе — по учебнику физики.", 18, C_TEXT, true, true))
	v.add_child(_sep())
	v.add_child(_stat("Время миссии", _mmss(total_time)))
	v.add_child(_stat("Сбоев", str(total_mistakes)))
	v.add_child(_stat("Награды", ", ".join(PackedStringArray(rewards_got)) if rewards_got.size() > 0 else "—"))
	var grade := "ОТЛИЧНО — ни одного сбоя!"
	var gcol := C_GOLD
	if total_mistakes > 0 and total_mistakes <= 2:
		grade = "ХОРОШО — пара сбоев, но станция спасена."
		gcol = C_OK
	elif total_mistakes > 2:
		grade = "ЕСТЬ НАД ЧЕМ РАБОТАТЬ — перечитайте параграфы учебника."
		gcol = C_ALARM
	v.add_child(_label("Оценка ЦУП: " + grade, 18, gcol, true, true))
	if patches > 0:
		v.add_child(_label("Легендарная нашивка «Тұлпар» на скафандре!", 16, C_GOLD, true, true))
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	row.add_child(_button("ИГРАТЬ СНОВА", _new_game))
	row.add_child(_button("В МЕНЮ", _show_menu))
	v.add_child(row)


func _lose() -> void:
	state = State.LOSE
	_radio_gen += 1
	panel.visible = false
	bottom_bar.visible = false
	station.focus(-1)
	station.flash_alarm()
	sfx.play("error")
	_clear(overlay)
	overlay.visible = true
	var p := _anchored_panel(overlay, Vector2(600, 0), false)
	var v := _vbox(10)
	p.add_child(v)
	v.add_child(_label("БАТАРЕЯ РАЗРЯЖЕНА", 32, C_ALARM, false, true))
	v.add_child(_label("Связь с Землёй потеряна. Станция перешла в резервный режим — ЦУП даёт ещё одну попытку. Значения на пультах будут новыми.", 17, C_TEXT, true, true))
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	row.add_child(_button("ПОВТОРИТЬ УРОВЕНЬ", _start_level.bind(level)))
	row.add_child(_button("В МЕНЮ", _show_menu))
	v.add_child(row)


func _process(delta: float) -> void:
	if state != State.PLAY:
		return
	time_left -= delta
	var frac := clampf(time_left / maxf(level_time, 1.0), 0.0, 1.0)
	battery_bar.value = frac
	battery_label.text = "БАТАРЕЯ  " + _mmss(maxf(time_left, 0.0))
	var col := C_OK
	if frac < 0.25:
		col = C_ALARM
	elif frac < 0.5:
		col = C_GOLD
	battery_label.add_theme_color_override("font_color", col)
	battery_bar.modulate = col
	mistakes_label.text = "СБОИ: %d" % mistakes
	bonus_label.text = ("ПРЕДОХРАНИТЕЛЬ ×%d" % shields) if shields > 0 else ""
	if time_left < 30.0:
		var tick := int(time_left)
		if tick != _alarm_tick and tick % 2 == 0:
			_alarm_tick = tick
			sfx.play("alarm")
	if time_left <= 0.0:
		_lose()


func _unhandled_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null or not k.pressed or k.echo:
		return
	if k.keycode == KEY_F1:
		_open_manual()
		return
	if state != State.PLAY:
		return
	var mods: Array = LEVELS[level]["modules"]
	if k.keycode >= KEY_1 and k.keycode <= KEY_3:
		var idx: int = k.keycode - KEY_1
		if idx < mods.size():
			_open_panel(mods[idx])
	elif k.keycode == KEY_ESCAPE:
		_close_panel()


func _on_console_clicked(index: int) -> void:
	if state != State.PLAY:
		return
	for kind in tasks:
		if SLOT[kind] == index:
			_open_panel(kind)


func _open_manual() -> void:
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.open('%s', '_blank')" % MANUAL)
		return
	var paths := [OS.get_executable_path().get_base_dir().path_join(MANUAL), ProjectSettings.globalize_path("res://" + MANUAL)]
	for p in paths:
		if FileAccess.file_exists(p):
			OS.shell_open(p)
			return
	_radio("ЦУП: Бортовой учебник не найден: положите папку uchebnik рядом с игрой.", C_GOLD)


# ================================================================ module panels

func _open_panel(kind: String) -> void:
	if state != State.PLAY or not tasks.has(kind):
		return
	focused = kind
	sfx.play("click")
	station.focus(SLOT[kind])
	_clear(panel_box)
	answer_edit = null
	feedback = null
	panel.visible = true
	var t: Dictionary = tasks[kind]
	var done: bool = solved[kind]
	var head := HBoxContainer.new()
	head.add_child(_label("МОДУЛЬ «%s»" % NAMES[kind], 24, C_ACCENT))
	head.add_child(_spacer())
	head.add_child(_label("НОРМА" if done else "АВАРИЯ", 20, C_OK if done else C_ALARM))
	panel_box.add_child(head)
	panel_box.add_child(_sep())
	if done:
		panel_box.add_child(_label("Модуль восстановлен. Переходите к следующему пульту.", 18, C_OK, true))
		return
	match kind:
		"power":
			_panel_power(t)
		"spring":
			_panel_spring(t)
		"heat":
			_panel_heat(t)
	if hints:
		panel_box.add_child(_label("Подсказка инженера: " + String(Gen.FORMULA[kind]), 15, C_GOLD, true))
	feedback = _label("", 17, C_ALARM, true)
	panel_box.add_child(feedback)
	if answer_edit:
		answer_edit.call_deferred("grab_focus")


func _panel_power(t: Dictionary) -> void:
	panel_box.add_child(_reading("Напряжение бортовой сети", "U = %s В" % _num(t["u"])))
	panel_box.add_child(_reading("Прибору связи нужен ток", "I = %s А" % _num(t["i"])))
	panel_box.add_child(_label("Опишите ЦУП цвета полосок и вставьте нужный резистор:", 16, C_DIM, true))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	var opts: Array = t["options"]
	for k in opts.size():
		var rv = ResistorView.new()
		rv.setup(int(opts[k]), LETTERS[k])
		rv.focus_mode = Control.FOCUS_NONE
		rv.pressed.connect(_submit.bind("power", float(opts[k])))
		grid.add_child(rv)
	panel_box.add_child(grid)


func _panel_spring(t: Dictionary) -> void:
	var sp: Dictionary = t["spring"]
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	var pic = Pict.new()
	pic.setup("spring", sp["c"])
	row.add_child(pic)
	var info := _vbox(6)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_child(_reading("Маркировка", "%s (%s)" % [sp["code"], sp["color_name"]]))
	info.add_child(_reading("Нужная сила прижатия", "F = %d Н" % int(t["f"])))
	row.add_child(info)
	panel_box.add_child(row)
	panel_box.add_child(_label("Узнайте у ЦУП, на сколько сжать пружину захвата:", 16, C_DIM, true))
	panel_box.add_child(_answer_row("Сжатие  x =", "см", "spring"))


func _panel_heat(t: Dictionary) -> void:
	var lq: Dictionary = t["liquid"]
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	var pic = Pict.new()
	pic.setup("tank", lq["c"])
	row.add_child(pic)
	var info := _vbox(6)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_child(_reading("Хладагент", "%s (%s)" % [lq["code"], lq["color_name"]]))
	info.add_child(_reading("Масса", "m = %d кг" % int(t["m"])))
	info.add_child(_reading("Температура", "%s → %s °C" % [_temp(int(t["t1"])), _temp(int(t["t2"]))]))
	row.add_child(info)
	panel_box.add_child(row)
	panel_box.add_child(_label("Узнайте у ЦУП, сколько энергии подать на нагреватель:", 16, C_DIM, true))
	panel_box.add_child(_answer_row("Нагрев  Q =", "кДж", "heat"))


func _answer_row(prefix: String, unit: String, kind: String) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.add_child(_label(prefix, 20, C_TEXT))
	answer_edit = LineEdit.new()
	answer_edit.custom_minimum_size = Vector2(130, 46)
	answer_edit.placeholder_text = "0"
	answer_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	answer_edit.text_submitted.connect(_on_answer_entered.bind(kind))
	row.add_child(answer_edit)
	row.add_child(_label(unit, 20, C_TEXT))
	row.add_child(_spacer())
	row.add_child(_button("ПРИМЕНИТЬ", _submit_text.bind(kind), 18))
	return row


func _on_answer_entered(_text: String, kind: String) -> void:
	_submit_text(kind)


func _submit_text(kind: String) -> void:
	if answer_edit == null:
		return
	var s := answer_edit.text.strip_edges().replace(",", ".").replace(" ", "")
	if not s.is_valid_float():
		_feedback("Введите число.", C_GOLD)
		return
	_submit(kind, s.to_float())


func _close_panel() -> void:
	focused = ""
	panel.visible = false
	station.focus(-1)


func _feedback(text: String, color: Color) -> void:
	if feedback:
		feedback.text = text
		feedback.add_theme_color_override("font_color", color)


# ================================================================ UI building

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = _make_theme()
	layer.add_child(root)
	hud = _full(root)
	menu = _full(root)
	overlay = _full(root)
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
	row.add_theme_constant_override("separation", 24)
	top.add_child(row)
	level_label = _label("", 18, C_ACCENT)
	level_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(level_label)
	row.add_child(_spacer())
	var bat := _vbox(4)
	battery_label = _label("БАТАРЕЯ", 20, C_TEXT, false, true)
	bat.add_child(battery_label)
	battery_bar = ProgressBar.new()
	battery_bar.custom_minimum_size = Vector2(380, 14)
	battery_bar.show_percentage = false
	battery_bar.max_value = 1.0
	battery_bar.step = 0.0
	bat.add_child(battery_bar)
	row.add_child(bat)
	row.add_child(_spacer())
	var right := _vbox(2)
	mistakes_label = _label("СБОИ: 0", 18, C_TEXT)
	mistakes_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right.add_child(mistakes_label)
	bonus_label = _label("", 14, C_GOLD)
	bonus_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right.add_child(bonus_label)
	row.add_child(right)

	bottom_bar = HBoxContainer.new()
	bottom_bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	bottom_bar.offset_top = -16
	bottom_bar.offset_bottom = -16
	bottom_bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	bottom_bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bottom_bar.add_theme_constant_override("separation", 10)
	hud.add_child(bottom_bar)

	radio_panel = PanelContainer.new()
	radio_panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	radio_panel.offset_left = 16
	radio_panel.offset_top = -86
	radio_panel.offset_bottom = -86
	radio_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	radio_panel.custom_minimum_size = Vector2(470, 0)
	radio_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(radio_panel)
	var rv := _vbox(4)
	radio_panel.add_child(rv)
	rv.add_child(_label("РАДИОСВЯЗЬ · ЦУП", 13, C_DIM))
	radio_box = _vbox(4)
	rv.add_child(radio_box)

	panel = PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	panel.offset_left = -566
	panel.offset_right = -24
	panel.offset_top = -250
	panel.offset_bottom = 230
	panel.visible = false
	hud.add_child(panel)
	panel_box = _vbox(10)
	panel.add_child(panel_box)


func _rebuild_bottom() -> void:
	_clear(bottom_bar)
	var mods: Array = LEVELS[level]["modules"]
	for k in mods.size():
		var kind: String = mods[k]
		var ok: bool = solved.get(kind, false)
		var b := _button("%d · %s · %s" % [k + 1, NAMES[kind], "НОРМА" if ok else "АВАРИЯ"], _open_panel.bind(kind), 17)
		b.add_theme_color_override("font_color", C_OK if ok else C_ALARM)
		b.add_theme_color_override("font_hover_color", C_OK if ok else C_ALARM)
		bottom_bar.add_child(b)
	bottom_bar.add_child(_button("ИЛЛЮМИНАТОР (Esc)", _close_panel, 17))
	bottom_bar.add_child(_button("УЧЕБНИК (F1)", _open_manual, 17))


func _show_menu() -> void:
	state = State.MENU
	_radio_gen += 1
	hud.visible = false
	overlay.visible = false
	station.hide_crate()
	station.alarm_active = false
	station.menu_spin = true
	for i in 3:
		station.set_console_state(i, "broken" if i < 2 else "off")
	sfx.start_ambient()
	_clear(menu)
	menu.visible = true
	var shade := ColorRect.new()
	shade.color = Color(0.0, 0.02, 0.05, 0.74)
	shade.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	shade.offset_right = 620
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu.add_child(shade)
	var box := _vbox(12)
	box.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	box.offset_left = 64
	box.offset_right = 576
	box.offset_top = 80
	box.offset_bottom = -30
	menu.add_child(box)
	box.add_child(_label("ОРБИТАЛЬНАЯ СТАНЦИЯ «ТҰЛПАР»", 16, C_DIM))
	box.add_child(_label("НА СВЯЗИ", 76, C_ACCENT))
	box.add_child(_label("Кооперативная игра-учебник по физике для двоих", 20, C_TEXT, true))
	box.add_child(_gap(6))
	box.add_child(_label("КОСМОНАВТ — за этим экраном: видит пульты, но не знает формул.", 17, C_TEXT, true))
	box.add_child(_label("ЦУП — второй игрок: у него только бортовой учебник (на телефоне или распечатке).", 17, C_TEXT, true))
	box.add_child(_label("Говорите, считайте по учебнику и почините станцию, пока не села батарея.", 17, C_TEXT, true))
	box.add_child(_gap(8))
	box.add_child(_button("НАЧАТЬ МИССИЮ", _new_game))
	box.add_child(_button("ОТКРЫТЬ БОРТОВОЙ УЧЕБНИК", _open_manual))
	box.add_child(_button("ВЫХОД", get_tree().quit))
	box.add_child(_gap(8))
	box.add_child(_label("Мышь — клик по пульту · 1/2/3 — модули · Esc — к иллюминатору · Enter — применить · F1 — учебник", 14, C_DIM, true))


func _make_theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 18
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.1, 0.16, 0.92)
	sb.border_color = Color(C_ACCENT, 0.8)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 16
	sb.content_margin_right = 16
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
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
	pn.content_margin_left = 18
	pn.content_margin_right = 18
	pn.content_margin_top = 12
	pn.content_margin_bottom = 12
	t.set_stylebox("panel", "PanelContainer", pn)
	var le := StyleBoxFlat.new()
	le.bg_color = Color(0.01, 0.03, 0.06)
	le.border_color = C_ACCENT
	le.set_border_width_all(2)
	le.set_corner_radius_all(4)
	le.content_margin_left = 8
	le.content_margin_right = 8
	t.set_stylebox("normal", "LineEdit", le)
	t.set_stylebox("focus", "LineEdit", le)
	t.set_font_size("font_size", "LineEdit", 26)
	t.set_color("font_color", "LineEdit", Color.WHITE)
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
	b.custom_minimum_size = Vector2(0, 46)
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(_press.bind(cb))
	return b


func _press(cb: Callable) -> void:
	sfx.play("click")
	cb.call()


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
	var tl := _label(title, 16, C_DIM)
	tl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(tl)
	row.add_child(_spacer())
	row.add_child(_label(value, 24, C_TEXT))
	return row


func _stat(title: String, value: String) -> Control:
	var row := HBoxContainer.new()
	row.add_child(_label(title, 18, C_DIM))
	row.add_child(_spacer())
	var vl := _label(value, 18, C_TEXT, true)
	vl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	vl.custom_minimum_size = Vector2(380, 0)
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
	var l := _label(text, 16, color, true)
	l.visible_ratio = 0.0
	radio_box.add_child(l)
	while radio_box.get_child_count() > 4:
		var old := radio_box.get_child(0)
		radio_box.remove_child(old)
		old.queue_free()
	var tw := create_tween()
	tw.tween_property(l, "visible_ratio", 1.0, text.length() * 0.018)
	sfx.play("radio")


func _radio_seq(lines: Array, gap: float = 2.4) -> void:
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


func _num(v: float) -> String:
	if absf(v - roundf(v)) < 0.0001:
		return str(int(roundf(v)))
	return str(v).replace(".", ",")


func _temp(v: int) -> String:
	if v < 0:
		return "−" + str(-v)
	return str(v)


# ================================================================ testing hooks

func _selftest() -> void:
	var fails := 0
	for r in Gen.R_VALUES:
		if Gen.from_bands(Gen.bands(int(r))) != int(r):
			fails += 1
			print("bands mismatch ", r)
	for n in 400:
		for kind in ["power", "spring", "heat"]:
			var t: Dictionary = Gen.make(kind)
			if not Gen.check(t, float(t["answer"])):
				fails += 1
			match kind:
				"power":
					var opts: Array = t["options"]
					var uniq := {}
					for o in opts:
						uniq[int(o)] = true
					if opts.size() != 4 or uniq.size() != 4 or not uniq.has(int(t["answer"])):
						fails += 1
						print("power options bad ", t)
					if absf(float(t["u"]) / float(t["i"]) - float(t["answer"])) > 0.001:
						fails += 1
						print("power ohm bad ", t)
					for o in opts:
						if int(o) != int(t["answer"]) and Gen.check(t, float(o)):
							fails += 1
				"spring":
					var sp: Dictionary = t["spring"]
					if absf(float(t["f"]) - float(sp["k"]) * float(t["answer"]) / 100.0) > 0.001:
						fails += 1
						print("spring bad ", t)
				"heat":
					var lq: Dictionary = t["liquid"]
					var q := float(lq["heat"]) * float(t["m"]) * float(int(t["t2"]) - int(t["t1"])) / 1000.0
					if absf(q - float(t["answer"])) > 0.001 or absf(q - roundf(q)) > 0.001:
						fails += 1
						print("heat bad ", t)
	var counts := {"common": 0, "rare": 0, "legendary": 0}
	for n in 3000:
		var r: Dictionary = Gen.roll_reward(n % 2 == 0)
		counts[r["rarity"]] += 1
	print("reward rarity counts: ", counts)
	print("SELFTEST ", "OK" if fails == 0 else "FAIL %d" % fails)
	get_tree().quit(0 if fails == 0 else 1)


func _take_shot() -> void:
	var wait := 2.5
	match shot_scene:
		"play":
			_new_game()
		"power", "spring":
			_new_game()
			_open_panel(shot_scene)
		"heat":
			_new_game()
			_start_level(1)
			_open_panel("heat")
		"wrong":
			_new_game()
			_open_panel("spring")
			answer_edit.text = "999"
			_submit_text("spring")
			wait = 1.0
		"crate", "crate_open":
			_new_game()
			for kind in solved.keys():
				solved[kind] = true
				station.set_console_state(SLOT[kind], "fixed")
			_level_complete()
			if shot_scene == "crate_open":
				await get_tree().create_timer(2.2).timeout
				_open_crate()
				wait = 3.6
			else:
				wait = 3.0
		"win":
			_new_game()
			rewards_got = ["Блок питания ЦУП", "Нашивка «Тұлпар»"]
			patches = 1
			total_time = 312.0
			_win()
		"lose":
			_new_game()
			time_left = 0.05
	await get_tree().create_timer(wait).timeout
	var img := get_viewport().get_texture().get_image()
	img.save_png(shot_path)
	print("SHOT saved ", shot_path)
	get_tree().quit()
