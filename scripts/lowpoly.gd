extends RefCounted
## Helpers for the low-poly look: faceted (flat-shaded) meshes and simple materials.


## Rebuilds a mesh so every triangle has its own normal: this gives the faceted low-poly look.
static func flat(mesh: Mesh) -> ArrayMesh:
	var arrays: Array = mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var norms := PackedVector3Array()
	if arrays[Mesh.ARRAY_NORMAL] != null:
		norms = arrays[Mesh.ARRAY_NORMAL]
	var idx := PackedInt32Array()
	if arrays[Mesh.ARRAY_INDEX] != null:
		idx = arrays[Mesh.ARRAY_INDEX]
	var indexed := idx.size() > 0
	var count: int = idx.size() if indexed else verts.size()
	var out_v := PackedVector3Array()
	var out_n := PackedVector3Array()
	for i in range(0, count - 2, 3):
		var i0: int = idx[i] if indexed else i
		var i1: int = idx[i + 1] if indexed else i + 1
		var i2: int = idx[i + 2] if indexed else i + 2
		var a: Vector3 = verts[i0]
		var b: Vector3 = verts[i1]
		var c: Vector3 = verts[i2]
		var n: Vector3 = (b - a).cross(c - a)
		if n.length_squared() < 1e-12:
			continue
		n = n.normalized()
		if norms.size() == verts.size():
			var ref: Vector3 = norms[i0] + norms[i1] + norms[i2]
			if ref.dot(n) < 0.0:
				n = -n
		out_v.append(a)
		out_v.append(b)
		out_v.append(c)
		out_n.append(n)
		out_n.append(n)
		out_n.append(n)
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = out_v
	out[Mesh.ARRAY_NORMAL] = out_n
	var res := ArrayMesh.new()
	res.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out)
	return res


static func mat(color: Color, emission: Color = Color.BLACK, energy: float = 0.0, rough: float = 0.85, metal: float = 0.1) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	if energy > 0.0:
		m.emission_enabled = true
		m.emission = emission
		m.emission_energy_multiplier = energy
	return m


static func unshaded(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	return m


static func add(parent: Node3D, mesh: Mesh, pos: Vector3, material: Material, rot_deg: Vector3 = Vector3.ZERO, faceted: bool = true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	if faceted:
		mi.mesh = flat(mesh)
	else:
		mi.mesh = mesh
	mi.material_override = material
	mi.position = pos
	mi.rotation_degrees = rot_deg
	parent.add_child(mi)
	return mi


## A lumpy faceted asteroid: a coarse sphere pushed in and out by noise, each face slightly re-coloured.
## The displacement depends only on the vertex direction, so seam duplicates stay welded.
static func rock(radius: float, seed_val: int, base: Color, squash: Vector3 = Vector3(1.0, 0.85, 1.1), segments: int = 12) -> ArrayMesh:
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2.0
	sm.radial_segments = segments
	sm.rings = maxi(4, segments / 2 + 1)
	var arr: Array = sm.get_mesh_arrays()
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var noise := FastNoiseLite.new()
	noise.seed = seed_val
	noise.frequency = 0.8
	for i in verts.size():
		var n := verts[i].normalized()
		var k := 1.0 + noise.get_noise_3dv(n * 1.7) * 0.42
		verts[i] = n * radius * k * squash
	arr[Mesh.ARRAY_VERTEX] = verts
	var tmp := ArrayMesh.new()
	tmp.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var faceted := flat(tmp)
	var out_arr: Array = faceted.surface_get_arrays(0)
	var fv: PackedVector3Array = out_arr[Mesh.ARRAY_VERTEX]
	var cols := PackedColorArray()
	cols.resize(fv.size())
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	for i in range(0, fv.size(), 3):
		var c := base.darkened(rng.randf_range(0.0, 0.22))
		if rng.randf() < 0.12:
			c = base.darkened(0.45)  # a few darker "crater" faces
		cols[i] = c
		cols[i + 1] = c
		cols[i + 2] = c
	out_arr[Mesh.ARRAY_COLOR] = cols
	var res := ArrayMesh.new()
	res.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out_arr)
	return res


static func vcol_mat(rough: float = 0.9, metal: float = 0.1) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = rough
	m.metallic = metal
	return m


## Boxes are already flat-shaded, so they skip the conversion.
static func box(parent: Node3D, size: Vector3, pos: Vector3, material: Material, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var bm := BoxMesh.new()
	bm.size = size
	return add(parent, bm, pos, material, rot_deg, false)
