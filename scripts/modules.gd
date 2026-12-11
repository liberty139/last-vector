extends RefCounted
## Task generation, answer checking, textbook tables and supply-crate rewards.
## The tables here MUST match uchebnik/index.html (the onboard textbook).

# §1 resistor colour code: index = digit; as the 3rd band it is the multiplier 10^index
const COLORS := [
	{"name": "чёрный", "c": Color(0.08, 0.08, 0.08)},
	{"name": "коричневый", "c": Color(0.45, 0.25, 0.1)},
	{"name": "красный", "c": Color(0.85, 0.1, 0.1)},
	{"name": "оранжевый", "c": Color(1.0, 0.5, 0.0)},
	{"name": "жёлтый", "c": Color(1.0, 0.9, 0.1)},
	{"name": "зелёный", "c": Color(0.1, 0.65, 0.2)},
	{"name": "синий", "c": Color(0.15, 0.35, 0.95)},
	{"name": "фиолетовый", "c": Color(0.55, 0.2, 0.8)},
	{"name": "серый", "c": Color(0.55, 0.55, 0.55)},
	{"name": "белый", "c": Color(0.96, 0.96, 0.96)},
]
const R_VALUES := [12, 15, 18, 20, 22, 24, 27, 30, 33, 36, 39, 47, 51, 56, 68, 82, 120, 150, 180, 220, 270, 330, 470]
const I_VALUES := [0.1, 0.2, 0.25, 0.5, 1.0, 2.0]

# §2 springs: code, colour, stiffness k in N/m
const SPRINGS := [
	{"code": "П-1", "color_name": "серая", "c": Color(0.62, 0.64, 0.68), "k": 100},
	{"code": "П-2", "color_name": "синяя", "c": Color(0.2, 0.45, 1.0), "k": 200},
	{"code": "П-3", "color_name": "зелёная", "c": Color(0.2, 0.85, 0.4), "k": 250},
	{"code": "П-4", "color_name": "оранжевая", "c": Color(1.0, 0.55, 0.1), "k": 400},
	{"code": "П-5", "color_name": "красная", "c": Color(1.0, 0.25, 0.25), "k": 500},
	{"code": "П-6", "color_name": "фиолетовая", "c": Color(0.65, 0.35, 1.0), "k": 800},
]
const X_VALUES := [2, 4, 5, 6, 8, 10, 12, 15, 20]

# §3 coolants: code, colour, specific heat c in J/(kg·°C)
const LIQUIDS := [
	{"code": "Ж-1", "color_name": "прозрачная", "c": Color(0.75, 0.9, 1.0), "heat": 4200, "real": "вода"},
	{"code": "Ж-2", "color_name": "голубая", "c": Color(0.35, 0.7, 1.0), "heat": 2500, "real": "спирт"},
	{"code": "Ж-3", "color_name": "жёлтая", "c": Color(1.0, 0.85, 0.3), "heat": 2100, "real": "керосин"},
	{"code": "Ж-4", "color_name": "янтарная", "c": Color(0.95, 0.6, 0.2), "heat": 1700, "real": "масло подсолнечное"},
]

const FORMULA := {
	"power": "R = U / I, затем найдите цвета полосок в таблице §1",
	"spring": "x = F / k (в метрах), умножьте на 100, чтобы получить сантиметры",
	"heat": "Q = c · m · (t2 − t1), ответ в кДж: разделите джоули на 1000",
}

const RARITY := {
	"common": {"title": "ОБЫЧНЫЙ", "color": Color(0.6, 0.85, 1.0)},
	"rare": {"title": "РЕДКИЙ", "color": Color(0.75, 0.5, 1.0)},
	"legendary": {"title": "ЛЕГЕНДАРНЫЙ", "color": Color(1.0, 0.75, 0.2)},
}
const REWARDS := [
	{"name": "Аварийный аккумулятор", "desc": "+20 секунд батареи на следующем уровне", "rarity": "common", "effect": "time", "value": 20},
	{"name": "Запасной предохранитель", "desc": "Одна ошибка без штрафа", "rarity": "common", "effect": "shield", "value": 1},
	{"name": "Блок питания ЦУП", "desc": "+45 секунд батареи на следующем уровне", "rarity": "rare", "effect": "time", "value": 45},
	{"name": "Подсказка инженера", "desc": "На пультах появятся формулы", "rarity": "rare", "effect": "hint", "value": 1},
	{"name": "Нашивка «Тұлпар»", "desc": "Легендарная нашивка экипажа и +60 секунд батареи", "rarity": "legendary", "effect": "time", "value": 60, "patch": true},
]


static func make(kind: String) -> Dictionary:
	match kind:
		"power":
			return _make_power()
		"spring":
			return _make_spring()
		"heat":
			return _make_heat()
	return {}


static func check(task: Dictionary, value: float) -> bool:
	return absf(value - float(task["answer"])) < 0.01


## [first digit, second digit, multiplier power] for a resistance in ohms.
static func bands(r: int) -> Array:
	var mult := 0
	var v := r
	while v >= 100:
		v = int(v / 10.0)
		mult += 1
	return [int(v / 10.0), v % 10, mult]


static func from_bands(b: Array) -> int:
	return int((int(b[0]) * 10 + int(b[1])) * pow(10.0, int(b[2])))


static func _make_power() -> Dictionary:
	var r := 24
	var i := 0.5
	var u := 12.0
	for attempt in 300:
		r = R_VALUES[randi() % R_VALUES.size()]
		i = I_VALUES[randi() % I_VALUES.size()]
		u = r * i
		if absf(u - roundf(u)) < 0.001 and u >= 3.0 and u <= 240.0:
			break
	var options: Array = [r]
	# typical mistakes first: swapped digits, wrong multiplier
	var b := bands(r)
	if int(b[1]) != 0 and int(b[0]) != int(b[1]):
		var swapped := from_bands([b[1], b[0], b[2]])
		if not options.has(swapped):
			options.append(swapped)
	var tenfold := r * 10 if r < 100 else int(r / 10.0)
	if tenfold >= 10 and not options.has(tenfold):
		options.append(tenfold)
	while options.size() < 4:
		var o: int = R_VALUES[randi() % R_VALUES.size()]
		if not options.has(o):
			options.append(o)
	options = options.slice(0, 4)
	options.shuffle()
	return {"kind": "power", "u": roundf(u), "i": i, "answer": float(r), "options": options}


static func _make_spring() -> Dictionary:
	var sp: Dictionary = SPRINGS[0]
	var x := 10
	for attempt in 300:
		sp = SPRINGS[randi() % SPRINGS.size()]
		x = X_VALUES[randi() % X_VALUES.size()]
		if (int(sp["k"]) * x) % 100 == 0:
			break
	var f := int(int(sp["k"]) * x / 100.0)
	return {"kind": "spring", "spring": sp, "f": f, "answer": float(x)}


static func _make_heat() -> Dictionary:
	var lq: Dictionary = LIQUIDS[randi() % LIQUIDS.size()]
	var m: int = [1, 2, 3][randi() % 3]
	var dt: int = [10, 20, 30][randi() % 3]
	var t1: int = [-15, -10, -5, 0, 5, 10][randi() % 6]
	var q: float = int(lq["heat"]) * m * dt / 1000.0
	return {"kind": "heat", "liquid": lq, "m": m, "t1": t1, "t2": t1 + dt, "answer": q}


## Clean work (no mistakes on the level) improves the odds: skill, not luck.
static func roll_reward(clean: bool) -> Dictionary:
	var legendary := 0.2 if clean else 0.1
	var rare := 0.3
	var x := randf()
	var rarity := "common"
	if x < legendary:
		rarity = "legendary"
	elif x < legendary + rare:
		rarity = "rare"
	var pool: Array = REWARDS.filter(func(it: Dictionary) -> bool: return it["rarity"] == rarity)
	return pool[randi() % pool.size()]
