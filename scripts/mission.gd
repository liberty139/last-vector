extends RefCounted
## LAST VECTOR: the physics of the mission, the data tables (they must match terminal/index.html),
## answer checks that explain typical mistakes, and the supply-crate rewards.
##
## Radar plane coordinates are metres: x to the right, y up. Asteroids A and B collide at C = (0, 0).
## Headings are measured like in maths: 0° = along +x (→), 90° = along +y (↑), counter-clockwise.

# ---------------------------------------------------------------- tables (same numbers as in the terminal)

const MATERIALS := [
	{"id": "ice", "name": "Водяной лёд", "rho": 900.0, "lines": [460, 480, 650]},
	{"id": "carbon", "name": "Углистая порода", "rho": 2000.0, "lines": [410, 580, 600]},
	{"id": "stone", "name": "Силикатный камень", "rho": 2500.0, "lines": [430, 520, 590]},
	{"id": "stony_iron", "name": "Железокаменная порода", "rho": 5000.0, "lines": [430, 520, 660]},
	{"id": "iron", "name": "Железо-никель", "rho": 7800.0, "lines": [440, 530, 640, 670]},
]

const AST := {
	"A": {"d": 20.0, "mat": "iron", "v": Vector2(18.0, 0.0), "albedo": "0,22", "temp": -95, "spin": 38},
	"B": {"d": 30.0, "mat": "stone", "v": Vector2(0.0, 12.0), "albedo": "0,31", "temp": -70, "spin": 64},
}

const AB_TIME := 540.0       # s until A and B collide when the mission starts
const PENALTY := 15.0        # s that pass while the sensors re-calibrate after a wrong answer
const LEAD := 45.0           # s the debris needs to fly from C to the ship
const MANEUVER_TIME := 40.0  # s left when the maneuver scene starts (as in the GDD)
const SAFE := 60.0           # m: radius of the debris cloud
const SAFE_OK := 57.0        # m accepted: the estimate s = Δv·t is about 1 % optimistic
const FUEL := 2.0            # m/s of Δv in the tanks at the start
const TOL := 0.02            # 2 % tolerance for the asteroid masses
const TOL_CHAIN := 0.015     # 1.5 % for steps computed from the crew's own earlier numbers


static func material(id: String) -> Dictionary:
	for m in MATERIALS:
		if m["id"] == id:
			return m
	return {}


static func volume(d: float) -> float:
	return 4.0 / 3.0 * PI * pow(d / 2.0, 3.0)


## Mass of an asteroid in tonnes.
static func mass_t(key: String) -> float:
	var a: Dictionary = AST[key]
	return float(material(a["mat"])["rho"]) * volume(a["d"]) / 1000.0


static func vel(key: String) -> Vector2:
	return AST[key]["v"]


## Velocity of the stuck-together body after the perfectly inelastic collision.
static func debris_v(ma: float = -1.0, mb: float = -1.0) -> Vector2:
	if ma < 0.0:
		ma = mass_t("A")
	if mb < 0.0:
		mb = mass_t("B")
	return (vel("A") * ma + vel("B") * mb) / (ma + mb)


## Position of an asteroid t_ab seconds before it reaches C.
static func pos_before(key: String, t_ab: float) -> Vector2:
	return -vel(key) * t_ab


## The ship sits on the future debris path, LEAD seconds of flight from C.
static func ship0() -> Vector2:
	return debris_v() * LEAD


static func debris_pos(tau: float) -> Vector2:
	return debris_v() * tau


static func heading_of(v: Vector2) -> float:
	return fposmod(rad_to_deg(v.angle()), 360.0)


# ---------------------------------------------------------------- answer checks

static func near(value: float, target: float, tol: float, min_abs: float = 0.0) -> bool:
	return absf(value - target) <= maxf(absf(target) * tol, min_abs)


static func _diagnose(value: float, cands: Array, tol: float = 0.02) -> String:
	var msgs := PackedStringArray()
	for c in cands:
		if near(value, float(c[0]), tol) and not msgs.has(String(c[1])):
			msgs.append(String(c[1]))
	if msgs.size() > 2:
		msgs.resize(2)
	return "\nИли: ".join(msgs)


## Mass of asteroid `key`, entered in tonnes.
static func check_mass(key: String, m: float) -> Dictionary:
	var truth := mass_t(key)
	if near(m, truth, TOL):
		return {"ok": true, "msg": ""}
	var a: Dictionary = AST[key]
	var d: float = a["d"]
	var r := d / 2.0
	var cands := [
		[truth * 8.0, "В формулу подставлен диаметр. Радиус — половина диаметра: r = d / 2."],
		[truth * 1000.0, "Похоже, это килограммы. Компьютер ждёт тонны: 1 т = 1000 кг."],
		[truth * 8000.0, "Диаметр вместо радиуса и килограммы вместо тонн: r = d / 2, 1 т = 1000 кг."],
		[truth / 1000.0, "Ответ меньше в 1000 раз: проверьте перевод кг → т."],
		[truth * 0.75, "Забыт множитель 4/3: V = 4/3 · π · r³."],
		[truth / PI, "Забыто π: V = 4/3 · π · r³."],
		[truth / r, "Радиус в квадрате вместо куба: объём шара — 4/3 · π · r³."],
		[truth * 6.0 / PI, "Это объём куба со стороной d, а астероид — шар: V = 4/3 · π · r³."],
	]
	for mt in MATERIALS:
		if mt["id"] != a["mat"]:
			cands.append([float(mt["rho"]) * volume(d) / 1000.0,
				"Такая масса у шара из материала «%s» (ρ = %d кг/м³). Сверьте спектр объекта %s ещё раз." % [mt["name"], int(mt["rho"]), key]])
	var msg := _diagnose(m, cands)
	if msg == "":
		msg = "Не сходится. Шаги: r = d / 2 → V = 4/3 · π · r³ → m = ρ · V → перевести в тонны."
	return {"ok": false, "msg": msg}


## Total momentum of the system by axes (t·m/s), checked against the crew's own masses.
static func check_momentum(px: float, py: float, ma: float, mb: float) -> Dictionary:
	var va := vel("A")
	var vb := vel("B")
	var epx := ma * va.x + mb * vb.x
	var epy := ma * va.y + mb * vb.y
	var okx := near(px, epx, TOL_CHAIN)
	var oky := near(py, epy, TOL_CHAIN)
	if okx and oky:
		return {"ok": true, "okx": true, "oky": true, "msg": ""}
	var msg := ""
	if near(px, epy, TOL_CHAIN) and near(py, epx, TOL_CHAIN):
		msg = "Перепутаны оси: A летит вправо (вдоль оси x), B — вверх (вдоль оси y)."
	elif near(px, epx + epy, TOL_CHAIN) or near(py, epx + epy, TOL_CHAIN):
		msg = "Импульс — вектор, его складывают по осям. B летит вверх и не даёт вклада в p_x, а A — в p_y."
	elif near(px, sqrt(epx * epx + epy * epy), TOL_CHAIN) or near(py, sqrt(epx * epx + epy * epy), TOL_CHAIN):
		msg = "Это модуль полного импульса. Компьютеру нужны проекции p_x и p_y по отдельности."
	else:
		var cands := [
			[ma * vb.y, "Перепутаны скорости: у A — 18 м/с, у B — 12 м/с."],
			[mb * va.x, "Перепутаны скорости: у A — 18 м/с, у B — 12 м/с."],
			[epx * 1000.0, "Похоже, масса взята в килограммах. Здесь импульс в т·м/с: массу берите в тоннах."],
			[epy * 1000.0, "Похоже, масса взята в килограммах. Здесь импульс в т·м/с: массу берите в тоннах."],
			[epx / 1000.0, "Ответ меньше в 1000 раз: массу берите в тоннах, а не в тысячах тонн."],
			[epy / 1000.0, "Ответ меньше в 1000 раз: массу берите в тоннах, а не в тысячах тонн."],
		]
		var bad := px if not okx else py
		msg = _diagnose(bad, cands, TOL_CHAIN)
	if msg == "":
		msg = "Не сходится. Для каждого астероида p = m · v, затем по осям: p_x = m_A·v_Ax + m_B·v_Bx, p_y = m_A·v_Ay + m_B·v_By."
	return {"ok": false, "okx": okx, "oky": oky, "msg": msg}


## Velocity of the debris by axes (m/s), checked against the crew's own momentum and masses.
static func check_velocity(vx: float, vy: float, px: float, py: float, ma: float, mb: float) -> Dictionary:
	var m := ma + mb
	var evx := px / m
	var evy := py / m
	var okx := near(vx, evx, TOL, 0.04)
	var oky := near(vy, evy, TOL, 0.04)
	if okx and oky:
		return {"ok": true, "okx": true, "oky": true, "msg": ""}
	var va := vel("A")
	var vb := vel("B")
	var msg := ""
	if near(vx, evy, TOL, 0.04) and near(vy, evx, TOL, 0.04):
		msg = "Перепутаны оси: v_x считают из p_x, а v_y — из p_y."
	elif near(vx, (va.x + vb.x) / 2.0, TOL, 0.04) and near(vy, (va.y + vb.y) / 2.0, TOL, 0.04):
		msg = "Это среднее арифметическое скоростей. Так было бы только при равных массах. Делите импульс на общую массу."
	elif near(vx, va.x + vb.x, TOL, 0.04) and near(vy, va.y + vb.y, TOL, 0.04):
		msg = "Это скорости самих астероидов: импульс поделён на массу одного из них (или скорости просто сложены). После неупругого удара тело одно: v = p / (m_A + m_B)."
	elif near(vx, px / ma, TOL, 0.04) or near(vy, py / mb, TOL, 0.04) or near(vx, px / mb, TOL, 0.04) or near(vy, py / ma, TOL, 0.04):
		msg = "Импульс поделён на массу одного астероида. После неупругого удара тело одно: масса m_A + m_B."
	elif near(vx, evx * 1000.0, TOL) or near(vy, evy * 1000.0, TOL) or near(vx, evx / 1000.0, TOL, 0.0005) or near(vy, evy / 1000.0, TOL, 0.0005):
		msg = "Ошибка в 1000 раз: импульс и масса должны быть в одних единицах (т·м/с и т)."
	if msg == "":
		msg = "Не сходится. Импульс сохраняется: v_x = p_x / (m_A + m_B), v_y = p_y / (m_A + m_B)."
	return {"ok": false, "okx": okx, "oky": oky, "msg": msg}


# ---------------------------------------------------------------- maneuver

static func thrust_vec(dv: float, heading_deg: float) -> Vector2:
	return Vector2.from_angle(deg_to_rad(heading_deg)) * dv


## Closest distance between the ship and the debris centre if the engines fire now,
## with `t_left` seconds before the debris reaches the ship. Exact relative-motion geometry.
static func miss_distance(dv: float, heading_deg: float, t_left: float) -> float:
	var v := debris_v()
	var r0 := v * t_left              # ship relative to the debris now
	var rv := thrust_vec(dv, heading_deg) - v  # relative velocity
	var s := 0.0
	if rv.length_squared() > 1e-9:
		s = maxf(0.0, -r0.dot(rv) / rv.length_squared())
	return (r0 + rv * s).length()


## Seconds after the burn until the ship and the debris are closest.
static func closest_time(dv: float, heading_deg: float, t_left: float) -> float:
	var v := debris_v()
	var r0 := v * t_left
	var rv := thrust_vec(dv, heading_deg) - v
	if rv.length_squared() < 1e-9:
		return t_left
	return maxf(0.0, -r0.dot(rv) / rv.length_squared())


static func min_dv(t_left: float) -> float:
	return SAFE / maxf(t_left, 0.1)


static func explain_maneuver(dv: float, heading_deg: float, t_left: float, fuel: float) -> String:
	var need := min_dv(t_left)
	var course := heading_of(debris_v())
	if dv <= 0.001:
		return "Двигатели не включились: Δv = 0."
	var ang := absf(wrapf(heading_deg - course, -180.0, 180.0))
	var side := absf(sin(deg_to_rad(ang)))
	var out := ""
	if side < 0.5:
		out = "Тяга почти вдоль курса обломка (угол %d° к траектории): вбок корабль почти не сместился. Уходите перпендикулярно: курс обломка ± 90° = %d° или %d°." % [
			int(round(ang)), int(round(fposmod(course + 90.0, 360.0))), int(round(fposmod(course - 90.0, 360.0)))]
	else:
		out = "Смещение вбок s = Δv · t ≈ %d м — меньше безопасных 60 м. Нужно Δv ≥ 60 м / %d с ≈ %s м/с." % [
			int(round(dv * side * t_left)), int(round(t_left)), _f1(need)]
	if need > fuel:
		out += " Топлива на это уже не хватало: запускать двигатели надо раньше — чем меньше t, тем больше нужен Δv."
	return out


static func _f1(v: float) -> String:
	return ("%.1f" % v).replace(".", ",")


# ---------------------------------------------------------------- rewards

const RARITY := {
	"common": {"title": "ОБЫЧНАЯ", "color": Color(0.75, 0.85, 0.95)},
	"rare": {"title": "РЕДКАЯ", "color": Color(0.35, 0.75, 1.0)},
	"legendary": {"title": "ЛЕГЕНДАРНАЯ", "color": Color(1.0, 0.75, 0.25)},
}

const REWARDS := [
	{"name": "Запасной сканер", "rarity": "common", "effect": "shield", "value": 1.0,
		"desc": "Следующая ошибка — без потери времени: датчики не надо перекалибровывать."},
	{"name": "Резервный бак", "rarity": "common", "effect": "fuel", "value": 0.25,
		"desc": "+0,25 м/с к запасу Δv для манёвра."},
	{"name": "Топливный модуль", "rarity": "rare", "effect": "fuel", "value": 0.5,
		"desc": "+0,5 м/с к запасу Δv для манёвра."},
	{"name": "Подсказка инженера", "rarity": "rare", "effect": "hint", "value": 1.0,
		"desc": "В следующей сцене бортовой компьютер покажет нужные формулы."},
	{"name": "Нашивка «Тұлпар»", "rarity": "legendary", "effect": "legend", "value": 0.5,
		"desc": "Легендарно! +0,5 м/с топлива, запасной сканер и знак отличия экипажа."},
]


static func roll_reward(clean: bool) -> Dictionary:
	var roll := randf()
	var legend := 0.2 if clean else 0.1
	var rarity := "common"
	if roll < legend:
		rarity = "legendary"
	elif roll < legend + 0.3:
		rarity = "rare"
	var pool: Array = []
	for r in REWARDS:
		if r["rarity"] == rarity:
			pool.append(r)
	return pool[randi() % pool.size()]
