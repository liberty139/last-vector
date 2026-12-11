extends Node3D
## The 3D low-poly cabin of the orbital station: walls, window with Earth, consoles, supply crate, camera.

signal console_clicked(index: int)

const LP = preload("res://scripts/lowpoly.gd")

const R := 3.2  # distance from the centre to the walls
const C_WALL := Color(0.12, 0.15, 0.21)
const C_PANEL := Color(0.17, 0.21, 0.29)
const C_RIB := Color(0.23, 0.28, 0.37)
const C_ACCENT := Color(0.25, 0.82, 1.0)
const C_ALARM := Color(1.0, 0.22, 0.2)
const C_OK := Color(0.25, 1.0, 0.55)
const C_IDLE := Color(0.35, 0.45, 0.6)

const CONSOLE_ANGLES := [45.0, -45.0, 180.0]
const CONSOLE_NAMES := ["ПИТАНИЕ", "ЗАХВАТ", "ТЕРМОКОНТРОЛЬ"]
const HOME := Vector3(0.0, 1.6, 0.4)

var camera: Camera3D
var consoles: Array = []
var alarm_light: OmniLight3D
var cabin_light: OmniLight3D
var earth: Node3D
var crate: Node3D
var crate_lid: Node3D
var crate_light: OmniLight3D
var crate_particles: CPUParticles3D
var alarm_active := false
var menu_spin := false
var _t := 0.0
var _flash := 0.0
var _tween: Tween


static func dir(a: float) -> Vector3:
	return Vector3(-sin(a), 0.0, -cos(a))


func _ready() -> void:
	_build_env()
	_build_room()
	_build_space()
	for i in CONSOLE_ANGLES.size():
		_build_console(i)
	_build_crate()
	camera = Camera3D.new()
	camera.fov = 70.0
	camera.position = HOME
	add_child(camera)
	camera.make_current()


# ---------------------------------------------------------------- building

func _build_env() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.008, 0.012, 0.03)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.35, 0.45, 0.7)
	env.ambient_light_energy = 0.35
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.glow_intensity = 0.9
	env.glow_bloom = 0.12
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)


func _build_room() -> void:
	var wall_w := 2.0 * R * tan(PI / 8.0) + 0.06
	var wall_m := LP.mat(C_WALL, Color.BLACK, 0.0, 0.75, 0.35)
	var panel_m := LP.mat(C_PANEL, Color.BLACK, 0.0, 0.6, 0.4)
	var rib_m := LP.mat(C_RIB, Color.BLACK, 0.0, 0.5, 0.6)
	var strip_m := LP.mat(Color(0.1, 0.2, 0.25), C_ACCENT, 2.2)
	var vent_m := LP.mat(Color(0.05, 0.06, 0.08))
	for i in 8:
		var a := float(i) * PI / 4.0
		var h := Node3D.new()
		h.position = dir(a) * R
		h.rotation.y = a
		add_child(h)
		if i == 0:
			_build_window(h, wall_w, wall_m, strip_m)
			continue
		LP.box(h, Vector3(wall_w, 3.0, 0.15), Vector3(0, 1.5, 0), wall_m)
		LP.box(h, Vector3(wall_w * 0.82, 0.95, 0.06), Vector3(0, 2.1, 0.1), panel_m)
		LP.box(h, Vector3(wall_w * 0.82, 0.55, 0.06), Vector3(0, 0.45, 0.1), panel_m)
		for v in 4:
			LP.box(h, Vector3(wall_w * 0.6, 0.03, 0.03), Vector3(0, 1.95 + v * 0.08, 0.14), vent_m)
		LP.box(h, Vector3(wall_w * 0.75, 0.035, 0.035), Vector3(0, 2.78, 0.16), strip_m)
		LP.box(h, Vector3(wall_w * 0.75, 0.035, 0.035), Vector3(0, 0.08, 0.16), strip_m)
	# ribs in the corners
	for i in 8:
		var a := float(i) * PI / 4.0 + PI / 8.0
		LP.box(self, Vector3(0.22, 3.0, 0.22), dir(a) * (R / cos(PI / 8.0) - 0.08) + Vector3(0, 1.5, 0), rib_m, Vector3(0, rad_to_deg(a), 0))
	# octagonal floor and ceiling
	var floor_m := LP.mat(Color(0.08, 0.1, 0.13), Color.BLACK, 0.0, 0.9, 0.2)
	for y in [-0.05, 3.05]:
		var cm := CylinderMesh.new()
		cm.top_radius = R / cos(PI / 8.0) + 0.2
		cm.bottom_radius = cm.top_radius
		cm.height = 0.1
		cm.radial_segments = 8
		cm.rings = 1
		LP.add(self, cm, Vector3(0, y, 0), floor_m, Vector3(0, 22.5, 0))
	var line_m := LP.mat(Color(0.13, 0.16, 0.21))
	for k in range(-5, 6):
		LP.box(self, Vector3(5.6, 0.02, 0.05), Vector3(0, 0.005, k * 0.5), line_m)
	# ceiling lamp and lights
	var lamp_m := LP.mat(Color(0.2, 0.25, 0.3), Color(0.7, 0.85, 1.0), 2.0)
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.6
	cyl.bottom_radius = 0.7
	cyl.height = 0.12
	cyl.radial_segments = 8
	LP.add(self, cyl, Vector3(0, 2.96, 0), lamp_m)
	cabin_light = OmniLight3D.new()
	cabin_light.position = Vector3(0, 2.6, 0)
	cabin_light.light_color = Color(0.6, 0.75, 1.0)
	cabin_light.light_energy = 0.7
	cabin_light.omni_range = 6.0
	add_child(cabin_light)
	alarm_light = OmniLight3D.new()
	alarm_light.position = Vector3(0, 2.7, 0.5)
	alarm_light.light_color = C_ALARM
	alarm_light.light_energy = 0.0
	alarm_light.omni_range = 7.0
	add_child(alarm_light)


func _build_window(h: Node3D, wall_w: float, wall_m: Material, strip_m: Material) -> void:
	var hole_w := 1.9
	var side := (wall_w - hole_w) / 2.0
	var y0 := 0.95
	var y1 := 2.35
	LP.box(h, Vector3(side, 3.0, 0.15), Vector3(-(hole_w + side) / 2.0, 1.5, 0), wall_m)
	LP.box(h, Vector3(side, 3.0, 0.15), Vector3((hole_w + side) / 2.0, 1.5, 0), wall_m)
	LP.box(h, Vector3(hole_w, y0, 0.15), Vector3(0, y0 / 2.0, 0), wall_m)
	LP.box(h, Vector3(hole_w, 3.0 - y1, 0.15), Vector3(0, (3.0 + y1) / 2.0, 0), wall_m)
	var trim_m := LP.mat(Color(0.25, 0.3, 0.38), Color.BLACK, 0.0, 0.4, 0.7)
	LP.box(h, Vector3(hole_w + 0.16, 0.08, 0.3), Vector3(0, y0, 0.05), trim_m)
	LP.box(h, Vector3(hole_w + 0.16, 0.08, 0.3), Vector3(0, y1, 0.05), trim_m)
	LP.box(h, Vector3(0.08, y1 - y0, 0.3), Vector3(-hole_w / 2.0 - 0.04, (y0 + y1) / 2.0, 0.05), trim_m)
	LP.box(h, Vector3(0.08, y1 - y0, 0.3), Vector3(hole_w / 2.0 + 0.04, (y0 + y1) / 2.0, 0.05), trim_m)
	LP.box(h, Vector3(hole_w, 0.03, 0.03), Vector3(0, y0 + 0.06, 0.2), strip_m)
	var q := QuadMesh.new()
	q.size = Vector2(hole_w, y1 - y0)
	var glass := StandardMaterial3D.new()
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.albedo_color = Color(0.55, 0.75, 1.0, 0.06)
	glass.roughness = 0.05
	var gi := MeshInstance3D.new()
	gi.mesh = q
	gi.material_override = glass
	gi.position = Vector3(0, (y0 + y1) / 2.0, 0.0)
	h.add_child(gi)


func _build_space() -> void:
	# Earth: low-poly sphere with faceted land/ocean colours, lit only by its own "sun".
	earth = Node3D.new()
	earth.position = Vector3(0, -30.5, -66.0)
	earth.rotation_degrees = Vector3(-70, 0, -10)  # pole tilted away: the window shows temperate latitudes, not the ice cap
	add_child(earth)
	var sm := SphereMesh.new()
	sm.radius = 30.0
	sm.height = 60.0
	sm.radial_segments = 40
	sm.rings = 20
	var mi := MeshInstance3D.new()
	mi.mesh = _earth_mesh(sm)
	var em := StandardMaterial3D.new()
	em.vertex_color_use_as_albedo = true
	em.roughness = 0.9
	mi.material_override = em
	mi.layers = 2
	earth.add_child(mi)
	var am := SphereMesh.new()
	am.radius = 31.3
	am.height = 62.6
	am.radial_segments = 40
	am.rings = 20
	var atm := StandardMaterial3D.new()
	atm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	atm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	atm.albedo_color = Color(0.35, 0.65, 1.0, 0.16)
	atm.cull_mode = BaseMaterial3D.CULL_FRONT
	var ai := MeshInstance3D.new()
	ai.mesh = am
	ai.material_override = atm
	ai.layers = 2
	earth.add_child(ai)
	var sun := DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.96, 0.88)
	sun.light_energy = 1.6
	sun.light_cull_mask = 2
	sun.rotation_degrees = Vector3(-20, 60, 0)
	add_child(sun)
	# stars
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE * 0.35
	mm.mesh = bm
	mm.instance_count = 700
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	for k in 700:
		var d := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.3, 1), rng.randf_range(-1, 1)).normalized()
		var s := rng.randf_range(0.4, 1.4)
		mm.set_instance_transform(k, Transform3D(Basis().scaled(Vector3.ONE * s), d * 170.0))
		var b := rng.randf_range(0.4, 1.0)
		mm.set_instance_color(k, Color(b, b, minf(1.0, b * 1.15)))
	var smat := StandardMaterial3D.new()
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smat.vertex_color_use_as_albedo = true
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = smat
	add_child(mmi)


func _earth_mesh(src: Mesh) -> ArrayMesh:
	var noise := FastNoiseLite.new()
	noise.seed = 7
	noise.frequency = 0.045
	noise.fractal_octaves = 3
	var flat_mesh := LP.flat(src)
	var arr: Array = flat_mesh.surface_get_arrays(0)
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var cols := PackedColorArray()
	cols.resize(v.size())
	for i in range(0, v.size(), 3):
		var c: Vector3 = (v[i] + v[i + 1] + v[i + 2]) / 3.0
		var lat := absf(c.normalized().y)
		var n := noise.get_noise_3dv(c)
		var col := Color(0.1, 0.32, 0.72)
		if n > 0.12:
			col = Color(0.85, 0.75, 0.45) if n > 0.42 else Color(0.22, 0.58, 0.3)
		elif n > 0.05:
			col = Color(0.16, 0.45, 0.8)
		if lat > 0.86:
			col = Color(0.92, 0.95, 1.0)
		cols[i] = col
		cols[i + 1] = col
		cols[i + 2] = col
	arr[Mesh.ARRAY_COLOR] = cols
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return out


func _build_console(i: int) -> void:
	var a := deg_to_rad(float(CONSOLE_ANGLES[i]))
	var root := Node3D.new()
	root.position = dir(a) * 2.45
	root.rotation.y = a
	add_child(root)
	var body_m := LP.mat(Color(0.16, 0.2, 0.28), Color.BLACK, 0.0, 0.6, 0.4)
	var dark_m := LP.mat(Color(0.07, 0.09, 0.12))
	LP.box(root, Vector3(1.5, 0.9, 0.7), Vector3(0, 0.45, 0), body_m)
	LP.box(root, Vector3(1.6, 0.08, 0.8), Vector3(0, 0.93, 0.05), dark_m, Vector3(12, 0, 0))
	LP.box(root, Vector3(1.3, 0.95, 0.12), Vector3(0, 1.42, -0.3), body_m, Vector3(-12, 0, 0))
	var screen_m := LP.mat(Color(0.02, 0.02, 0.02), C_IDLE, 1.0)
	var screen := LP.box(root, Vector3(1.1, 0.62, 0.03), Vector3(0, 1.44, -0.22), screen_m, Vector3(-12, 0, 0))
	var btn_cols := [Color(1, 0.7, 0.2), Color(0.3, 0.9, 1), Color(1, 0.3, 0.3), Color(0.4, 1, 0.5)]
	for b in 6:
		var bm := LP.mat(Color(0.1, 0.1, 0.1), btn_cols[b % 4], 1.6)
		LP.box(root, Vector3(0.1, 0.04, 0.1), Vector3(-0.5 + b * 0.2, 0.99, 0.2), bm, Vector3(12, 0, 0))
	var lamp_m := LP.mat(Color(0.2, 0.05, 0.05), C_IDLE, 1.0)
	var sm := SphereMesh.new()
	sm.radius = 0.09
	sm.height = 0.18
	sm.radial_segments = 8
	sm.rings = 4
	LP.add(root, sm, Vector3(0.62, 1.98, -0.32), lamp_m)
	var light := OmniLight3D.new()
	light.position = Vector3(0, 1.6, 0.45)
	light.light_color = C_IDLE
	light.light_energy = 0.2
	light.omni_range = 2.4
	root.add_child(light)
	var title := Label3D.new()
	title.text = CONSOLE_NAMES[i]
	title.font_size = 64
	title.pixel_size = 0.0022
	title.position = Vector3(-0.1, 1.98, -0.32)
	title.modulate = Color(0.75, 0.9, 1.0)
	root.add_child(title)
	var stext := Label3D.new()
	stext.text = "ОЖИДАНИЕ"
	stext.font_size = 96
	stext.pixel_size = 0.0022
	stext.position = Vector3(0, 0, 0.025)
	screen.add_child(stext)
	var area := Area3D.new()
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.6, 2.1, 1.0)
	cs.shape = shape
	cs.position = Vector3(0, 1.05, 0)
	area.add_child(cs)
	root.add_child(area)
	area.input_event.connect(_on_area_input.bind(i))
	consoles.append({"root": root, "screen_m": screen_m, "lamp_m": lamp_m, "light": light, "text": stext, "angle": a, "state": "off"})


func _on_area_input(_cam: Node, event: InputEvent, _pos: Vector3, _normal: Vector3, _shape: int, index: int) -> void:
	var mb := event as InputEventMouseButton
	if mb and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
		console_clicked.emit(index)


func _build_crate() -> void:
	crate = Node3D.new()
	crate.position = Vector3(0, 1.45, -2.1)
	crate.visible = false
	add_child(crate)
	var body_m := LP.mat(Color(0.78, 0.52, 0.16), Color.BLACK, 0.0, 0.6, 0.3)
	var dark_m := LP.mat(Color(0.12, 0.12, 0.14), Color.BLACK, 0.0, 0.5, 0.5)
	var seam_m := LP.mat(Color(0.1, 0.1, 0.1), Color(1.0, 0.75, 0.3), 3.0)
	LP.box(crate, Vector3(0.8, 0.45, 0.55), Vector3.ZERO, body_m)
	for x in [-0.28, 0.28]:
		LP.box(crate, Vector3(0.08, 0.47, 0.57), Vector3(x, 0, 0), dark_m)
	LP.box(crate, Vector3(0.82, 0.03, 0.57), Vector3(0, 0.215, 0), seam_m)
	crate_lid = Node3D.new()
	crate_lid.position = Vector3(0, 0.225, -0.275)
	crate.add_child(crate_lid)
	LP.box(crate_lid, Vector3(0.82, 0.1, 0.57), Vector3(0, 0.05, 0.285), body_m)
	for x in [-0.28, 0.28]:
		LP.box(crate_lid, Vector3(0.08, 0.11, 0.58), Vector3(x, 0.05, 0.285), dark_m)
	crate_light = OmniLight3D.new()
	crate_light.position = Vector3(0, 0.45, 0.25)
	crate_light.light_energy = 0.0
	crate_light.omni_range = 4.0
	crate.add_child(crate_light)
	crate_particles = CPUParticles3D.new()
	crate_particles.emitting = false
	crate_particles.one_shot = true
	crate_particles.amount = 70
	crate_particles.lifetime = 1.8
	crate_particles.explosiveness = 0.9
	crate_particles.direction = Vector3(0, 1, 0.3)
	crate_particles.spread = 70.0
	crate_particles.gravity = Vector3.ZERO  # zero-g: sparks float, they do not fall
	crate_particles.initial_velocity_min = 1.0
	crate_particles.initial_velocity_max = 2.4
	crate_particles.damping_min = 0.6
	crate_particles.damping_max = 1.4
	var pm := BoxMesh.new()
	pm.size = Vector3.ONE * 0.04
	var pmat := StandardMaterial3D.new()
	pmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pmat.vertex_color_use_as_albedo = true
	pm.material = pmat
	crate_particles.mesh = pm
	crate_particles.position = Vector3(0, 0.25, 0)
	crate.add_child(crate_particles)


# ---------------------------------------------------------------- control

func set_console_state(i: int, state: String) -> void:
	var c: Dictionary = consoles[i]
	c["state"] = state
	var col := C_IDLE
	var txt := "ОЖИДАНИЕ"
	match state:
		"broken":
			col = C_ALARM
			txt = "АВАРИЯ"
		"fixed":
			col = C_OK
			txt = "НОРМА"
	var screen_m: StandardMaterial3D = c["screen_m"]
	var lamp_m: StandardMaterial3D = c["lamp_m"]
	var light: OmniLight3D = c["light"]
	var label: Label3D = c["text"]
	screen_m.emission = col
	lamp_m.emission = col
	light.light_color = col
	label.text = txt
	label.modulate = col.lightened(0.35)


func focus(i: int) -> void:
	menu_spin = false
	var target_pos := HOME
	var yaw := 0.0
	var pitch := 0.0
	if i >= 0:
		var a: float = consoles[i]["angle"]
		target_pos = dir(a) * 0.95 + Vector3(0, 1.62, 0)
		yaw = a - 0.3  # turn a bit to the right, so the console sits left of the UI panel
		pitch = deg_to_rad(-12.0)
	_move_camera(target_pos, yaw, pitch)


func focus_crate() -> void:
	menu_spin = false
	_move_camera(HOME, 0.0, deg_to_rad(-4.0))


func _move_camera(pos: Vector3, yaw: float, pitch: float) -> void:
	var cur := camera.rotation.y
	var ty := cur + wrapf(yaw - cur, -PI, PI)
	if _tween and _tween.is_valid():
		_tween.kill()
	_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	_tween.tween_property(camera, "position", pos, 0.7)
	_tween.tween_property(camera, "rotation", Vector3(pitch, ty, 0.0), 0.7)


func flash_alarm() -> void:
	_flash = 1.0


func show_crate() -> void:
	crate.visible = true
	crate_lid.rotation = Vector3.ZERO
	crate_light.light_energy = 0.0
	crate.scale = Vector3.ONE * 0.01
	var tw := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(crate, "scale", Vector3.ONE, 0.8)


func open_crate() -> void:
	crate_light.light_color = Color(1.0, 0.9, 0.7)
	var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(crate_lid, "rotation:x", deg_to_rad(-115.0), 0.6)
	tw.tween_property(crate_light, "light_energy", 1.5, 0.6)


func crate_burst(color: Color) -> void:
	crate_light.light_color = color
	crate_particles.color = color
	crate_particles.restart()
	crate_particles.emitting = true
	var tw := create_tween()
	tw.tween_property(crate_light, "light_energy", 5.0, 0.15)
	tw.tween_property(crate_light, "light_energy", 2.0, 0.8)


func hide_crate() -> void:
	crate.visible = false
	crate_particles.emitting = false


# ---------------------------------------------------------------- per frame

func _process(delta: float) -> void:
	_t += delta
	earth.rotate_object_local(Vector3.UP, delta * 0.012)
	if menu_spin:
		camera.rotation.y += delta * 0.06
	camera.h_offset = sin(_t * 0.6) * 0.012
	camera.v_offset = sin(_t * 0.85) * 0.015
	var any_broken := false
	var pulse := 0.5 + 0.5 * sin(_t * 6.0)
	for c in consoles:
		var st: String = c["state"]
		var lamp_m: StandardMaterial3D = c["lamp_m"]
		var screen_m: StandardMaterial3D = c["screen_m"]
		var light: OmniLight3D = c["light"]
		match st:
			"broken":
				any_broken = true
				lamp_m.emission_energy_multiplier = 1.0 + 4.0 * pulse
				light.light_energy = 0.4 + 1.2 * pulse
				screen_m.emission_energy_multiplier = 1.0 + 0.8 * pulse
			"fixed":
				lamp_m.emission_energy_multiplier = 3.0
				light.light_energy = 0.9
				screen_m.emission_energy_multiplier = 1.5
			_:
				lamp_m.emission_energy_multiplier = 0.6
				light.light_energy = 0.15
				screen_m.emission_energy_multiplier = 0.5
	_flash = maxf(0.0, _flash - delta * 1.5)
	var alarm := 0.0
	if alarm_active and any_broken:
		alarm = 0.6 + 0.6 * sin(_t * 3.0)
	alarm_light.light_energy = alarm + _flash * 4.0
	if crate.visible:
		crate.rotation.y = sin(_t * 0.5) * 0.45
		crate.rotation.z = sin(_t * 0.7) * 0.06
		crate.position.y = 1.45 + sin(_t * 1.3) * 0.05
