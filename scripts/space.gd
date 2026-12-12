extends Node3D
## LAST VECTOR 3D world: the ship «Тұлпар» (cockpit inside, hull for the outside view), asteroids A and B,
## the debris after their collision, Earth, stars and the supply crate.
## The radar plane (metres) is mapped onto the horizontal plane of the world around the ship's start point.

const LP = preload("res://scripts/lowpoly.gd")
const Mission = preload("res://scripts/mission.gd")

const SCALE := 0.1      # world units per metre
const NEAR := 80.0      # world units: closer than this the map is linear (the whole maneuver happens here)
const FAR_K := 0.12     # farther away distances are compressed, so asteroids 10 km away still fit the view
const ROCK_VIS := 1.4   # asteroids are drawn a bit larger than true size, to read at a distance

const C_ACCENT := Color(0.25, 0.82, 1.0)
const C_ALARM := Color(1.0, 0.22, 0.2)
const C_IRON := Color(0.46, 0.41, 0.37)
const C_STONE := Color(0.66, 0.6, 0.5)

var s0 := Vector2.ZERO     # ship start point on the radar
var fwd := Vector2.ZERO    # radar direction from the ship towards the collision point C
var right := Vector2.ZERO

var ship: Node3D
var cockpit: Node3D
var hull: Node3D
var cam: Camera3D
var ext_cam: Camera3D
var rock_a: Node3D
var rock_b: Node3D
var debris: Node3D
var fragments: Array = []
var impact_root: Node3D
var impact_light: OmniLight3D
var impact_sparks: CPUParticles3D
var impact_dust: CPUParticles3D
var shock: MeshInstance3D
var shock_mat: StandardMaterial3D
var hit_sparks: CPUParticles3D
var engine_mats: Array = []
var engine_lights: Array = []
var alarm_light: OmniLight3D
var cabin_light: OmniLight3D
var screen_mats: Array = []
var earth: Node3D
var crate: Node3D
var crate_lid: Node3D
var crate_light: OmniLight3D
var crate_particles: CPUParticles3D

var holo: Node3D              # momentum arrows, parallelograms, beams
var trails: MeshInstance3D    # replay trails (ribbons on the radar plane)
var danger_ring: MeshInstance3D
var tags: Array = []          # 3D labels drawn by the HUD: [{pos: Vector3, text, color}]

var alarm_active := false
var exterior := false
var ext_mode := "orbit"    # orbit | dodge | tactical
var tac_center := Vector3.ZERO
var tac_dist := 26.0
var tac_height := 44.0
var tac_angle := 0.0
var tac_spin := 0.0
var free_drift := Vector3.ZERO
var ext_angle := 0.6
var dodge_side := 1.0
var ext_shift := 0.0       # sideways shift of the outside view, so menus do not cover the ship
var thrust := 0.0
var _shake := 0.0
var _flash := 0.0
var _t := 0.0
var _yaw_tween: Tween


func _ready() -> void:
	s0 = Mission.ship0()
	fwd = -Mission.debris_v().normalized()
	right = Vector2(fwd.y, -fwd.x)
	_build_env()
	_build_space()
	ship = Node3D.new()
	add_child(ship)
	_build_cockpit()
	_build_hull()
	_build_crate()
	cam = Camera3D.new()
	cam.fov = 70.0
	cam.far = 3000.0
	cam.near = 0.05
	ship.add_child(cam)
	ext_cam = Camera3D.new()
	ext_cam.fov = 55.0
	ext_cam.far = 3000.0
	add_child(ext_cam)
	_build_rocks()
	_build_impact()
	_build_holo()
	reset()
	cam.make_current()


# ================================================================ mapping

func to_world(p: Vector2) -> Vector3:
	var d := p - s0
	var w := Vector3(d.dot(right), 0.0, -d.dot(fwd)) * SCALE
	var l := w.length()
	if l > NEAR:
		w *= (NEAR + (l - NEAR) * FAR_K) / l
	return w


## World direction of a radar vector (the maneuver area is mapped linearly).
func dir_world(d: Vector2) -> Vector3:
	return Vector3(d.dot(right), 0.0, -d.dot(fwd)).normalized()


func active_camera() -> Camera3D:
	return ext_cam if exterior else cam


## Screen position of a radar point (or of a world point when `world` is given).
func screen_of(p: Vector2, world: Variant = null) -> Dictionary:
	var c := active_camera()
	var w: Vector3 = to_world(p) if world == null else world
	if c.is_position_behind(w):
		return {"on": false, "pos": Vector2.ZERO}
	return {"on": true, "pos": c.unproject_position(w)}


# ================================================================ building

func _build_env() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.006, 0.009, 0.022)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.35, 0.45, 0.7)
	env.ambient_light_energy = 0.32
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.glow_intensity = 0.9
	env.glow_bloom = 0.12
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.95, 0.86)
	sun.light_energy = 1.35
	sun.rotation_degrees = Vector3(-28, 35, 0)
	add_child(sun)


func _build_space() -> void:
	earth = Node3D.new()
	earth.position = Vector3(160, -390, -470)
	earth.rotation_degrees = Vector3(-70, 0, -10)
	add_child(earth)
	var sm := SphereMesh.new()
	sm.radius = 300.0
	sm.height = 600.0
	sm.radial_segments = 48
	sm.rings = 24
	var mi := MeshInstance3D.new()
	mi.mesh = _earth_mesh(sm)
	mi.material_override = LP.vcol_mat()
	earth.add_child(mi)
	var am := SphereMesh.new()
	am.radius = 313.0
	am.height = 626.0
	am.radial_segments = 48
	am.rings = 24
	var atm := StandardMaterial3D.new()
	atm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	atm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	atm.albedo_color = Color(0.35, 0.65, 1.0, 0.16)
	atm.cull_mode = BaseMaterial3D.CULL_FRONT
	var ai := MeshInstance3D.new()
	ai.mesh = am
	ai.material_override = atm
	earth.add_child(ai)
	# stars
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE * 1.9
	mm.mesh = bm
	mm.instance_count = 900
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	for k in 900:
		var d := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.35, 1), rng.randf_range(-1, 1)).normalized()
		var s := rng.randf_range(0.4, 1.5)
		mm.set_instance_transform(k, Transform3D(Basis().scaled(Vector3.ONE * s), d * 950.0))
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
	noise.frequency = 0.0045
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


func _build_cockpit() -> void:
	cockpit = Node3D.new()
	ship.add_child(cockpit)
	var frame_m := LP.mat(Color(0.17, 0.2, 0.27), Color.BLACK, 0.0, 0.55, 0.5)
	var dark_m := LP.mat(Color(0.055, 0.065, 0.085), Color.BLACK, 0.0, 0.8, 0.3)
	var strip_m := LP.mat(Color(0.1, 0.2, 0.25), C_ACCENT, 2.4)
	# canopy pillars and arch
	for sx in [-1.0, 1.0]:
		LP.box(cockpit, Vector3(0.16, 2.0, 0.18), Vector3(1.3 * sx, 0.0, -1.02), frame_m, Vector3(0, 0, 9.0 * sx))
		LP.box(cockpit, Vector3(0.1, 0.1, 1.5), Vector3(0.72 * sx, 0.82, -0.3), frame_m, Vector3(-10, 0, 0))
		LP.box(cockpit, Vector3(0.12, 2.2, 2.6), Vector3(1.85 * sx, 0.0, 0.1), dark_m)
		LP.box(cockpit, Vector3(0.04, 0.04, 2.2), Vector3(1.78 * sx, -0.25, 0.1), strip_m)
	LP.box(cockpit, Vector3(3.1, 0.16, 0.22), Vector3(0, 0.7, -1.04), frame_m)
	LP.box(cockpit, Vector3(3.8, 0.08, 1.8), Vector3(0, 0.98, -0.1), dark_m)
	# dashboard: a low dark console with small dim instruments along its front edge
	var dash := Node3D.new()
	dash.position = Vector3(0, -0.62, -1.0)
	dash.rotation_degrees = Vector3(14, 0, 0)
	cockpit.add_child(dash)
	LP.box(dash, Vector3(3.2, 0.08, 0.7), Vector3.ZERO, LP.mat(Color(0.09, 0.11, 0.15), Color.BLACK, 0.0, 0.7, 0.4))
	var edge_m := LP.mat(Color(0.1, 0.2, 0.25), C_ACCENT, 0.9)
	LP.box(dash, Vector3(2.8, 0.012, 0.012), Vector3(0, 0.045, -0.35), edge_m)
	LP.box(cockpit, Vector3(3.2, 0.7, 0.5), Vector3(0, -1.0, -1.2), dark_m)
	var scr_cols := [C_ACCENT, Color(0.3, 1.0, 0.55), Color(1.0, 0.7, 0.25), C_ACCENT, Color(1.0, 0.35, 0.3)]
	for i in 7:
		var sm := LP.mat(Color(0.02, 0.02, 0.03), scr_cols[i % 5].darkened(0.35), 0.7)
		screen_mats.append(sm)
		LP.box(dash, Vector3(0.15, 0.012, 0.085), Vector3(-0.9 + i * 0.3, 0.045, -0.22), sm)
	for b in 12:
		var bm := LP.mat(Color(0.1, 0.1, 0.1), scr_cols[b % 5], 1.0)
		LP.box(dash, Vector3(0.03, 0.015, 0.03), Vector3(-0.99 + b * 0.18, 0.045, -0.08), bm)
	cabin_light = OmniLight3D.new()
	cabin_light.position = Vector3(0, 0.55, 0.3)
	cabin_light.light_color = Color(0.6, 0.75, 1.0)
	cabin_light.light_energy = 0.45
	cabin_light.omni_range = 3.5
	cockpit.add_child(cabin_light)
	alarm_light = OmniLight3D.new()
	alarm_light.position = Vector3(0, 0.4, -0.4)
	alarm_light.light_color = C_ALARM
	alarm_light.light_energy = 0.0
	alarm_light.omni_range = 4.0
	cockpit.add_child(alarm_light)


func _build_hull() -> void:
	hull = Node3D.new()
	ship.add_child(hull)
	var white := LP.mat(Color(0.8, 0.82, 0.86), Color.BLACK, 0.0, 0.5, 0.3)
	var grey := LP.mat(Color(0.32, 0.35, 0.42), Color.BLACK, 0.0, 0.6, 0.5)
	var orange := LP.mat(Color(1.0, 0.5, 0.12), Color(1.0, 0.45, 0.1), 0.5)
	var glass := LP.mat(Color(0.08, 0.2, 0.3), C_ACCENT, 1.4, 0.1, 0.6)
	var panel := LP.mat(Color(0.07, 0.11, 0.3), Color(0.2, 0.35, 0.85), 0.4, 0.3, 0.6)
	var body := CylinderMesh.new()
	body.top_radius = 0.82
	body.bottom_radius = 0.82
	body.height = 3.4
	body.radial_segments = 6
	body.rings = 1
	LP.add(hull, body, Vector3(0, 0, 0.6), white, Vector3(90, 0, 0))
	var nose := CylinderMesh.new()
	nose.top_radius = 0.0
	nose.bottom_radius = 0.82
	nose.height = 1.6
	nose.radial_segments = 6
	nose.rings = 1
	LP.add(hull, nose, Vector3(0, 0, -1.9), white, Vector3(-90, 0, 0))
	LP.box(hull, Vector3(0.9, 0.32, 1.1), Vector3(0, 0.62, -1.15), glass, Vector3(-14, 0, 0))
	for sx in [-1.0, 1.0]:
		LP.box(hull, Vector3(0.9, 0.18, 0.3), Vector3(1.05 * sx, 0, 0.9), grey)
		LP.box(hull, Vector3(0.5, 0.5, 2.0), Vector3(1.55 * sx, 0, 0.9), white)
		LP.box(hull, Vector3(0.52, 0.08, 1.6), Vector3(1.55 * sx, 0.27, 0.9), orange)
		LP.box(hull, Vector3(2.6, 0.04, 1.1), Vector3(3.15 * sx, 0, 0.9), panel)
		for k in 4:
			LP.box(hull, Vector3(0.04, 0.06, 1.12), Vector3((1.95 + k * 0.8) * sx, 0, 0.9), grey)
		var eng := CylinderMesh.new()
		eng.top_radius = 0.26
		eng.bottom_radius = 0.34
		eng.height = 0.7
		eng.radial_segments = 8
		eng.rings = 1
		LP.add(hull, eng, Vector3(0.42 * sx, -0.1, 2.55), grey, Vector3(90, 0, 0))
		var em := LP.mat(Color(0.05, 0.1, 0.15), C_ACCENT, 1.0)
		engine_mats.append(em)
		var disc := CylinderMesh.new()
		disc.top_radius = 0.27
		disc.bottom_radius = 0.27
		disc.height = 0.04
		disc.radial_segments = 8
		disc.rings = 1
		LP.add(hull, disc, Vector3(0.42 * sx, -0.1, 2.91), em, Vector3(90, 0, 0))
		var el := OmniLight3D.new()
		el.position = Vector3(0.42 * sx, -0.1, 3.3)
		el.light_color = C_ACCENT
		el.light_energy = 0.4
		el.omni_range = 3.0
		hull.add_child(el)
		engine_lights.append(el)
	LP.box(hull, Vector3(0.12, 0.06, 3.0), Vector3(0, 0.82, 0.7), orange)
	var mast := CylinderMesh.new()
	mast.top_radius = 0.03
	mast.bottom_radius = 0.03
	mast.height = 0.8
	mast.radial_segments = 6
	LP.add(hull, mast, Vector3(0, 1.15, 1.6), grey, Vector3.ZERO, false)
	var dish := CylinderMesh.new()
	dish.top_radius = 0.4
	dish.bottom_radius = 0.05
	dish.height = 0.18
	dish.radial_segments = 8
	dish.rings = 1
	LP.add(hull, dish, Vector3(0, 1.58, 1.6), white, Vector3(-30, 0, 0))
	var tip := LP.mat(Color(0.2, 0.05, 0.05), Color(1.0, 0.3, 0.25), 3.0)
	var tm := SphereMesh.new()
	tm.radius = 0.06
	tm.height = 0.12
	tm.radial_segments = 6
	tm.rings = 3
	LP.add(hull, tm, Vector3(0, 1.58, 1.6), tip)


func _build_rocks() -> void:
	var iron_m := LP.vcol_mat(0.55, 0.55)
	var stone_m := LP.vcol_mat(0.95, 0.05)
	var mesh_a := LP.rock(1.0 * ROCK_VIS, 11, C_IRON, Vector3(1.0, 0.9, 1.05))
	var mesh_b := LP.rock(1.5 * ROCK_VIS, 23, C_STONE, Vector3(1.1, 0.82, 1.0))
	rock_a = _rock_node(mesh_a, iron_m)
	rock_b = _rock_node(mesh_b, stone_m)
	debris = Node3D.new()
	add_child(debris)
	var da := MeshInstance3D.new()
	da.mesh = mesh_a
	da.material_override = iron_m
	da.position = Vector3(-1.55, 0.25, 0.2)
	debris.add_child(da)
	var db := MeshInstance3D.new()
	db.mesh = mesh_b
	db.material_override = stone_m
	db.position = Vector3(0.6, -0.1, -0.1)
	debris.add_child(db)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var small := [LP.rock(0.22, 31, C_STONE), LP.rock(0.3, 32, C_IRON), LP.rock(0.18, 33, C_STONE.darkened(0.2))]
	for k in 16:
		var f := MeshInstance3D.new()
		f.mesh = small[k % 3]
		f.material_override = iron_m if k % 3 == 1 else stone_m
		var dir := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.6, 0.6), rng.randf_range(-1, 1)).normalized()
		f.position = dir * rng.randf_range(3.0, 5.2)
		f.scale = Vector3.ONE * rng.randf_range(0.7, 1.8)
		debris.add_child(f)
		fragments.append({"node": f, "axis": Vector3(rng.randf(), rng.randf(), rng.randf()).normalized(), "speed": rng.randf_range(0.5, 2.0)})


func _rock_node(mesh: Mesh, m: Material) -> Node3D:
	var n := Node3D.new()
	add_child(n)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	n.add_child(mi)
	return n


func _particles(amount: int, life: float, vmin: float, vmax: float, size: float, color: Color) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.emitting = false
	p.one_shot = true
	p.amount = amount
	p.lifetime = life
	p.explosiveness = 0.95
	p.direction = Vector3(0, 0, 1)
	p.spread = 180.0
	p.gravity = Vector3.ZERO  # space: no falling
	p.initial_velocity_min = vmin
	p.initial_velocity_max = vmax
	p.damping_min = vmin * 0.15
	p.damping_max = vmax * 0.2
	var pm := BoxMesh.new()
	pm.size = Vector3.ONE * size
	var pmat := StandardMaterial3D.new()
	pmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pmat.vertex_color_use_as_albedo = true
	pm.material = pmat
	p.mesh = pm
	p.color = color
	return p


func _build_impact() -> void:
	impact_root = Node3D.new()
	add_child(impact_root)
	impact_light = OmniLight3D.new()
	impact_light.light_color = Color(1.0, 0.75, 0.45)
	impact_light.light_energy = 0.0
	impact_light.omni_range = 70.0
	impact_root.add_child(impact_light)
	impact_sparks = _particles(160, 2.6, 4.0, 14.0, 0.18, Color(1.0, 0.65, 0.25))
	impact_root.add_child(impact_sparks)
	impact_dust = _particles(80, 4.5, 1.0, 4.0, 0.4, Color(0.55, 0.5, 0.45))
	impact_root.add_child(impact_dust)
	var tm := TorusMesh.new()
	tm.inner_radius = 0.92
	tm.outer_radius = 1.0
	tm.rings = 32
	tm.ring_segments = 6
	shock_mat = StandardMaterial3D.new()
	shock_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shock_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shock_mat.albedo_color = Color(1.0, 0.8, 0.5, 0.0)
	shock = MeshInstance3D.new()
	shock.mesh = tm
	shock.material_override = shock_mat
	impact_root.add_child(shock)
	hit_sparks = _particles(120, 1.6, 2.0, 7.0, 0.08, Color(1.0, 0.5, 0.2))
	ship.add_child(hit_sparks)


func _build_crate() -> void:
	crate = Node3D.new()
	crate.position = Vector3(0, 0.1, -1.7)
	crate.scale = Vector3.ONE * 0.55
	crate.visible = false
	ship.add_child(crate)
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
	crate_light.omni_range = 3.0
	crate.add_child(crate_light)
	crate_particles = _particles(70, 1.8, 0.3, 0.9, 0.025, Color.WHITE)
	crate_particles.direction = Vector3(0, 1, 0.3)
	crate_particles.spread = 70.0
	crate_particles.position = Vector3(0, 0.25, 0)
	crate.add_child(crate_particles)


func _build_holo() -> void:
	holo = Node3D.new()
	add_child(holo)
	trails = MeshInstance3D.new()
	trails.mesh = ImmediateMesh.new()
	var tm := StandardMaterial3D.new()
	tm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tm.vertex_color_use_as_albedo = true
	tm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	tm.cull_mode = BaseMaterial3D.CULL_DISABLED
	trails.material_override = tm
	add_child(trails)
	# the 60 m danger zone around the debris (radius in world units = 60 m · SCALE)
	var ring := TorusMesh.new()
	ring.inner_radius = Mission.SAFE * SCALE - 0.12
	ring.outer_radius = Mission.SAFE * SCALE + 0.12
	ring.rings = 64
	ring.ring_segments = 4
	danger_ring = MeshInstance3D.new()
	danger_ring.mesh = ring
	danger_ring.material_override = _glow_mat(Color(1.0, 0.3, 0.25), 0.85)
	danger_ring.visible = false
	debris.add_child(danger_ring)
	danger_ring.top_level = true  # do not spin with the debris


func _glow_mat(c: Color, alpha: float = 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(c, alpha)
	m.no_depth_test = false
	return m


## A glowing 3D arrow (shaft + head) along -Z of its root; place it with place_arrow().
func make_arrow(c: Color, th: float = 0.22) -> Node3D:
	var a := Node3D.new()
	a.set_meta("th", th)
	var m := _glow_mat(c)
	var shaft := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 1.0
	cm.bottom_radius = 1.0
	cm.height = 1.0
	cm.radial_segments = 6
	cm.rings = 1
	shaft.mesh = cm
	shaft.material_override = m
	shaft.rotation_degrees.x = -90.0
	a.add_child(shaft)
	var tip := MeshInstance3D.new()
	var tc := CylinderMesh.new()
	tc.top_radius = 0.0
	tc.bottom_radius = 1.0
	tc.height = 1.0
	tc.radial_segments = 6
	tc.rings = 1
	tip.mesh = tc
	tip.material_override = m
	tip.rotation_degrees.x = -90.0
	a.add_child(tip)
	holo.add_child(a)
	return a


## A thin glowing line (no head), e.g. the sides of the parallelogram or the debris course.
func make_line(c: Color, th: float = 0.07, alpha: float = 0.75) -> Node3D:
	var a := make_arrow(c, th)
	(a.get_child(1) as Node3D).visible = false
	a.set_meta("line", true)
	for ch in a.get_children():
		var mi := ch as MeshInstance3D
		(mi.material_override as StandardMaterial3D).albedo_color.a = alpha
	return a


func place_arrow(a: Node3D, from: Vector3, to: Vector3) -> void:
	var d := to - from
	var l := d.length()
	if l < 0.02:
		a.visible = false
		return
	a.visible = true
	var th: float = a.get_meta("th", 0.22)
	var is_line: bool = a.get_meta("line", false)
	var head := 0.0 if is_line else minf(l * 0.35, th * 5.0)
	a.look_at_from_position(from, from + d, Vector3.UP)
	var shaft: Node3D = a.get_child(0)
	var tip: Node3D = a.get_child(1)
	shaft.scale = Vector3(th, l - head, th)
	shaft.position = Vector3(0, 0, -(l - head) / 2.0)
	tip.scale = Vector3(th * 2.4, head, th * 2.4)
	tip.position = Vector3(0, 0, -(l - head / 2.0))


func set_arrow_alpha(a: Node3D, alpha: float) -> void:
	for ch in a.get_children():
		var mi := ch as MeshInstance3D
		(mi.material_override as StandardMaterial3D).albedo_color.a = alpha


func clear_holo() -> void:
	for c in holo.get_children():
		holo.remove_child(c)
		c.queue_free()
	tags.clear()
	(trails.mesh as ImmediateMesh).clear_surfaces()
	danger_ring.visible = false


## Flat ribbons on the radar plane through the given world points (one per strip), for the replay.
func set_trails(strips: Array) -> void:
	var im := trails.mesh as ImmediateMesh
	im.clear_surfaces()
	var any := false
	for s in strips:
		if (s["pts"] as PackedVector3Array).size() >= 2:
			any = true
	if not any:
		return
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for s in strips:
		var pts: PackedVector3Array = s["pts"]
		var col: Color = s["color"]
		var w: float = s.get("width", 0.25)
		for i in range(pts.size() - 1):
			var a := pts[i]
			var b := pts[i + 1]
			var d := (b - a)
			if d.length() < 0.001:
				continue
			var side := Vector3(-d.z, 0.0, d.x).normalized() * w * 0.5
			var ca := Color(col, col.a * (0.25 + 0.75 * float(i) / pts.size()))
			var cb := Color(col, col.a * (0.25 + 0.75 * float(i + 1) / pts.size()))
			for v in [[a - side, ca], [a + side, ca], [b + side, cb], [a - side, ca], [b + side, cb], [b - side, cb]]:
				im.surface_set_color(v[1])
				im.surface_add_vertex(v[0] + Vector3(0, 0.05, 0))
	im.surface_end()


func show_danger_ring(on: bool) -> void:
	danger_ring.visible = on


# ================================================================ control

## Back to the start of the mission: A and B far apart, no debris, ship at its start point.
func reset() -> void:
	rock_a.visible = true
	rock_b.visible = true
	debris.visible = false
	impact_light.light_energy = 0.0
	shock_mat.albedo_color.a = 0.0
	set_ship_offset(Vector2.ZERO)
	set_ab(Mission.AB_TIME)
	thrust = 0.0
	alarm_active = false
	hide_crate()
	clear_holo()


func set_ab(t_ab: float) -> void:
	rock_a.position = to_world(Mission.pos_before("A", t_ab))
	rock_b.position = to_world(Mission.pos_before("B", t_ab))


func set_debris(tau: float) -> void:
	debris.position = to_world(Mission.debris_pos(tau))
	danger_ring.global_position = debris.position


func set_ship_offset(off: Vector2) -> void:
	ship.position = to_world(s0 + off)


## A and B meet at C: they stick together into one body, with a flash, sparks, dust and a shock ring.
func do_impact() -> void:
	rock_a.visible = false
	rock_b.visible = false
	debris.visible = true
	set_debris(0.0)
	impact_root.position = to_world(Vector2.ZERO)
	for p in [impact_sparks, impact_dust]:
		p.restart()
		p.emitting = true
	# the ring faces the ship: torus axis (Y) turned towards the camera
	shock.look_at(ship.global_position, Vector3.UP)
	shock.rotate_object_local(Vector3.RIGHT, PI / 2.0)
	shock.scale = Vector3.ONE * 0.5
	shock_mat.albedo_color.a = 0.9
	var tw := create_tween().set_parallel(true)
	tw.tween_property(shock, "scale", Vector3.ONE * 22.0, 1.6).set_ease(Tween.EASE_OUT)
	tw.tween_property(shock_mat, "albedo_color:a", 0.0, 1.6)
	var tl := create_tween()
	tl.tween_property(impact_light, "light_energy", 14.0, 0.08)
	tl.tween_property(impact_light, "light_energy", 0.0, 1.8)
	shake(0.6)


func show_merged() -> void:
	rock_a.visible = false
	rock_b.visible = false
	debris.visible = true


func hit_ship() -> void:
	hit_sparks.restart()
	hit_sparks.emitting = true
	shake(1.4)
	_flash = 1.0


func aim_world(target: Vector3, dur: float = 1.2) -> void:
	var w := target - ship.position
	var yaw := atan2(-w.x, -w.z)
	set_yaw(yaw, dur)


func aim(p: Vector2, dur: float = 1.2) -> void:
	aim_world(to_world(p), dur)


## Looks between two radar points (both stay in view).
func aim_between(p1: Vector2, p2: Vector2, dur: float = 1.2) -> void:
	var w1 := to_world(p1) - ship.position
	var w2 := to_world(p2) - ship.position
	var y1 := atan2(-w1.x, -w1.z)
	var y2 := y1 + wrapf(atan2(-w2.x, -w2.z) - y1, -PI, PI)
	set_yaw((y1 + y2) / 2.0, dur)


func set_yaw(yaw: float, dur: float) -> void:
	var cur := ship.rotation.y
	var ty := cur + wrapf(yaw - cur, -PI, PI)
	if _yaw_tween and _yaw_tween.is_valid():
		_yaw_tween.kill()
	if dur <= 0.0:
		ship.rotation.y = ty
		return
	_yaw_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	_yaw_tween.tween_property(ship, "rotation:y", ty, dur)


func set_exterior(on: bool, mode: String = "orbit") -> void:
	var was_inside := not exterior
	exterior = on
	ext_mode = mode
	hull.visible = on
	cockpit.visible = not on
	if on:
		if mode == "tactical" and was_inside:
			ext_cam.global_transform = cam.global_transform  # fly out of the cockpit
		ext_cam.make_current()
		_update_ext_cam(0.0 if mode != "tactical" else -1.0)
	else:
		cam.make_current()


## Fixed camera anywhere in the scene (cutscene shots); drift moves it slowly, in world units per second.
func free_cam(pos: Vector3, look: Vector3, drift := Vector3.ZERO) -> void:
	free_drift = drift
	set_exterior(true, "free")
	ext_cam.global_transform = Transform3D(Basis(), pos).looking_at(look, Vector3.UP)


## Camera above the radar plane looking down at `center` (the "hologram" view of the textbook drawing).
func tactical(center: Vector3, dist: float = 26.0, height: float = 44.0, angle: float = 0.0, spin: float = 0.0) -> void:
	tac_center = center
	tac_dist = dist
	tac_height = height
	tac_angle = angle
	tac_spin = spin
	set_exterior(true, "tactical")


func shake(amount: float) -> void:
	_shake = maxf(_shake, amount)


func flash_alarm() -> void:
	_flash = 1.0


func show_crate() -> void:
	crate.visible = true
	crate_lid.rotation = Vector3.ZERO
	crate_light.light_energy = 0.0
	crate.scale = Vector3.ONE * 0.01
	var tw := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(crate, "scale", Vector3.ONE * 0.55, 0.8)


func open_crate() -> void:
	crate_light.light_color = Color(1.0, 0.9, 0.7)
	var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(crate_lid, "rotation:x", deg_to_rad(-115.0), 0.6)
	tw.tween_property(crate_light, "light_energy", 1.2, 0.6)


func crate_burst(color: Color) -> void:
	crate_light.light_color = color
	crate_particles.color = color
	crate_particles.restart()
	crate_particles.emitting = true
	var tw := create_tween()
	tw.tween_property(crate_light, "light_energy", 4.0, 0.15)
	tw.tween_property(crate_light, "light_energy", 1.5, 0.8)


func hide_crate() -> void:
	crate.visible = false
	crate_particles.emitting = false


# ================================================================ per frame

func _process(delta: float) -> void:
	_t += delta
	earth.rotate_object_local(Vector3.UP, delta * 0.004)
	rock_a.rotate(Vector3(0.3, 1, 0.2).normalized(), delta * 0.35)
	rock_b.rotate(Vector3(-0.2, 1, 0.4).normalized(), delta * 0.2)
	debris.rotate(Vector3(0.1, 1, 0.3).normalized(), delta * 0.3)
	for f in fragments:
		var n: Node3D = f["node"]
		n.rotate(f["axis"], delta * float(f["speed"]))
	_flash = maxf(0.0, _flash - delta * 1.2)
	var alarm := 0.0
	if alarm_active:
		alarm = 0.5 + 0.5 * sin(_t * 5.0)
	alarm_light.light_energy = alarm * 1.4 + _flash * 3.0
	for i in screen_mats.size():
		var sm: StandardMaterial3D = screen_mats[i]
		sm.emission_energy_multiplier = 0.6 + 0.25 * sin(_t * (1.3 + i * 0.7))
	for i in engine_mats.size():
		var em: StandardMaterial3D = engine_mats[i]
		em.emission_energy_multiplier = 1.0 + thrust * 6.0 + 0.3 * sin(_t * 30.0) * thrust
		var el: OmniLight3D = engine_lights[i]
		el.light_energy = 0.4 + thrust * 3.0
	_shake = maxf(0.0, _shake - delta * 1.2)
	var sx := (randf() - 0.5) * _shake * 0.06 + thrust * (randf() - 0.5) * 0.01
	var sy := (randf() - 0.5) * _shake * 0.06 + thrust * (randf() - 0.5) * 0.01
	cam.h_offset = sin(_t * 0.6) * 0.01 + sx
	cam.v_offset = sin(_t * 0.85) * 0.012 + sy
	if crate.visible:
		crate.rotation.y = sin(_t * 0.5) * 0.45
		crate.rotation.z = sin(_t * 0.7) * 0.06
		crate.position.y = 0.1 + sin(_t * 1.3) * 0.03
	if exterior:
		_update_ext_cam(delta)
		ext_cam.h_offset = sx * 4.0 + (ext_shift if ext_mode != "dodge" else 0.0)
		ext_cam.v_offset = sy * 4.0


func _update_ext_cam(delta: float) -> void:
	var center := ship.position
	if ext_mode == "free":
		if delta > 0.0 and free_drift != Vector3.ZERO:
			ext_cam.global_position += free_drift * delta
		return  # placed by free_cam()
	if ext_mode == "tactical":
		tac_angle += delta * tac_spin if delta > 0.0 else 0.0
		# from the side of the line centre → ship, so that the ship is on the right of the screen
		var v := center - tac_center
		v.y = 0.0
		if v.length() < 0.5:
			v = Vector3(0, 0, 1)
		var base := atan2(v.x, v.z)
		var target := Transform3D()
		for side in [1.0, -1.0]:
			var a: float = base + side * PI / 2.0 + tac_angle
			var pos := tac_center + Vector3(sin(a) * tac_dist, tac_height, cos(a) * tac_dist)
			target = Transform3D(Basis(), pos).looking_at(tac_center, Vector3.UP)
			if target.basis.x.dot(v) > 0.0:
				break
		if delta < 0.0:
			return  # just entered: keep the cockpit transform, glide from there
		ext_cam.global_transform = ext_cam.global_transform.interpolate_with(target, 1.0 - exp(-delta * 2.6))
		return
	if ext_mode == "dodge":
		# behind the ship on the side it dodged to; the debris passes on the far side
		var b := Basis(Vector3.UP, ship.rotation.y)
		ext_cam.position = center + b * Vector3(dodge_side * 7.0, 3.2, 10.0)
		ext_cam.look_at(center + b * Vector3(-dodge_side * 2.5, 0.0, -5.0), Vector3.UP)
	else:
		ext_angle += delta * 0.12
		ext_cam.position = center + Vector3(sin(ext_angle) * 12.0, 3.6, cos(ext_angle) * 12.0)
		ext_cam.look_at(center + Vector3(0, 0.2, 0), Vector3.UP)
