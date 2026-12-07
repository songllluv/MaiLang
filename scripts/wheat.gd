extends Node3D
## 麦田：按区块生成 MultiMesh 小麦丛。
## LOD0 = 近景精细麦丛，LOD1 = 中景简化麦丛；更远处由冠层壳（canopy.gdshader）接管。

const Terrain = preload("res://scripts/terrain.gd")

const CHUNK := 6.0
const EAR_START := 0.885

var terrain: Terrain
var lod0_mesh: ArrayMesh
var lod1_mesh: ArrayMesh
var lod2_mesh: ArrayMesh
var lod1_clump_mesh: ArrayMesh
var lod2_billboard_mesh: ArrayMesh
var billboard_lod := true
var mat0: ShaderMaterial
var mat1: ShaderMaterial
var shell_mat: ShaderMaterial
var r0 := 10.0            # LOD0 精细麦可见距离
var r1 := 20.0            # LOD1 简化麦可见距离
var r2 := 100.0           # LOD2 远景面片可见距离
var fade := 3.0           # LOD 交叉淡化距离
var density := 1.0        # 密度系数
var budget_ms := 5.0      # 每帧生成预算
var lod0_shadows := true
var lod1_shadows := false

var _cells: Array[Vector2i] = []
var _queue: Array[Vector2i] = []
var _lod0_nodes: Array[MultiMeshInstance3D] = []
var _lod1_nodes: Array[MultiMeshInstance3D] = []
var _lod2_nodes: Array[MultiMeshInstance3D] = []
var _focus := Vector3.ZERO
var _sorted_for := Vector3(1e9, 0.0, 0.0)

func pending() -> int:
	return _queue.size()

func setup(t: Terrain, tex: Dictionary) -> void:
	terrain = t
	lod0_mesh = build_clump_mesh(1001, 14, 1.0, 3, 3, 0.24, true, 3)
	lod1_clump_mesh = build_clump_mesh(2002, 6, 1.8, 2, 2, 0.25, false, 2)
	lod2_billboard_mesh = build_billboard_mesh()
	lod1_mesh = lod1_clump_mesh
	lod2_mesh = lod2_billboard_mesh
	mat0 = _make_mat(tex)
	mat1 = _make_mat(tex)
	for cx in range(-28, 28):
		for cz in range(-3, 22):
			var x0 := float(cx) * CHUNK
			var z0 := float(cz) * CHUNK
			var any := false
			for k in 4:
				var px := x0 + (CHUNK if (k % 2) == 1 else 0.0)
				var pz := z0 + (CHUNK if k >= 2 else 0.0)
				if terrain.wheat_mask(px, pz) > 0.0:
					any = true
					break
			if any:
				_cells.append(Vector2i(cx, cz))
	_queue = _cells.duplicate()

func _make_mat(tex: Dictionary) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/wheat.gdshader")
	m.set_shader_parameter("wind_tex", tex.wind)
	m.set_shader_parameter("cloud_tex", tex.cloud)
	m.set_shader_parameter("detail_tex", tex.detail)
	return m

func _cell_center(c: Vector2i) -> Vector3:
	var x := (float(c.x) + 0.5) * CHUNK
	var z := (float(c.y) + 0.5) * CHUNK
	return Vector3(x, terrain.height(x, z), z)

func set_focus(p: Vector3) -> void:
	_focus = p
	if _queue.is_empty() or p.distance_to(_sorted_for) < 10.0:
		return
	_sorted_for = p
	_queue.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return _cell_center(a).distance_squared_to(_focus) < _cell_center(b).distance_squared_to(_focus))

func _process(_delta: float) -> void:
	if _queue.is_empty():
		return
	var t0 := Time.get_ticks_usec()
	while not _queue.is_empty():
		_gen_cell(_queue.pop_front())
		if Time.get_ticks_usec() - t0 > budget_ms * 1000.0:
			break

func generate_all() -> void:
	while not _queue.is_empty():
		_gen_cell(_queue.pop_front())

func clear_all() -> void:
	for mi in _lod0_nodes:
		mi.queue_free()
	for mi in _lod1_nodes:
		mi.queue_free()
	for mi in _lod2_nodes:
		mi.queue_free()
	_lod0_nodes.clear()
	_lod1_nodes.clear()
	_lod2_nodes.clear()
	_queue = _cells.duplicate()
	_sorted_for = _focus

## 更换密度后重建：先同步生成镜头附近，再由近及远渐进生成其余区块
func rebuild(focus: Vector3) -> void:
	clear_all()
	_focus = focus
	generate_near(60.0)

func generate_near(radius: float) -> void:
	_queue.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return _cell_center(a).distance_squared_to(_focus) < _cell_center(b).distance_squared_to(_focus))
	while not _queue.is_empty() and _cell_center(_queue[0]).distance_to(_focus) < radius:
		_gen_cell(_queue.pop_front())

func set_billboard_lod(enabled: bool) -> void:
	billboard_lod = enabled
	lod2_mesh = lod2_billboard_mesh if enabled else lod1_clump_mesh
	for mi in _lod2_nodes:
		mi.multimesh.mesh = lod2_mesh

func set_ranges(nr0: float, nr1: float, nr2: float) -> void:
	r0 = nr0
	r1 = nr1
	r2 = nr2
	for mi in _lod0_nodes:
		mi.visibility_range_end = r0
	for mi in _lod1_nodes:
		mi.visibility_range_begin = r0
		mi.visibility_range_end = r1
	for mi in _lod2_nodes:
		mi.visibility_range_begin = r1
		mi.visibility_range_end = r2
	apply_shell_fade()

func apply_shell_fade() -> void:
	if shell_mat != null:
		shell_mat.set_shader_parameter("fade_start", r2 * 0.88)
		shell_mat.set_shader_parameter("fade_end", r2 * 0.98)

func set_shadows(l0: bool, l1: bool) -> void:
	lod0_shadows = l0
	lod1_shadows = l1
	for mi in _lod0_nodes:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if l0 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for mi in _lod1_nodes:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if l1 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for mi in _lod2_nodes:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _gen_cell(c: Vector2i) -> void:
	var x0 := float(c.x) * CHUNK
	var z0 := float(c.y) * CHUNK
	var hmin := 1e9
	var hmax := -1e9
	for j in 3:
		for i in 3:
			var h := terrain.height(x0 + float(i) * CHUNK * 0.5, z0 + float(j) * CHUNK * 0.5)
			hmin = minf(hmin, h)
			hmax = maxf(hmax, h)
	var box := AABB(Vector3(x0, hmin - 0.3, z0), Vector3(CHUNK, hmax - hmin + 1.8, CHUNK))
	var n0 := _fill(x0, z0, 0.27 / sqrt(density), 1.0, lod0_mesh, mat0, 0.0, r0, box, 0)
	if n0 != null:
		_lod0_nodes.append(n0)
	var n1 := _fill(x0, z0, 0.48 / sqrt(density), 1.12, lod1_mesh, mat1, r0, r1, box, 1)
	if n1 != null:
		_lod1_nodes.append(n1)
	var n2 := _fill(x0, z0, 0.62 / sqrt(density), 1.12, lod2_mesh, mat1, r1, r2, box, 2)
	if n2 != null:
		_lod2_nodes.append(n2)

func _fill(x0: float, z0: float, spacing: float, scale_mul: float, mesh: ArrayMesh, mat: ShaderMaterial, vis_begin: float, vis_end: float, box: AABB, lod: int) -> MultiMeshInstance3D:
	var n := int(ceil(CHUNK / spacing))
	var sp := CHUNK / float(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(x0 * 131.0 + z0 * 17.0) * 7 + lod * 1000003
	var xforms: Array[Transform3D] = []
	var customs: Array[Color] = []
	for j in n:
		for i in n:
			var px := x0 + (float(i) + rng.randf()) * sp
			var pz := z0 + (float(j) + rng.randf()) * sp
			var ra := rng.randf()
			var rb := rng.randf()
			var rc := rng.randf()
			if terrain.wheat_mask(px, pz) <= ra * 0.999:
				continue
			var y := terrain.height(px, pz)
			var s := scale_mul * (0.86 + 0.28 * rb)
			var b := Basis(Vector3.UP, rc * TAU).scaled(Vector3(s, s * (0.94 + 0.12 * ra), s))
			xforms.append(Transform3D(b, Vector3(px, y - 0.03, pz)))
			customs.append(Color(rng.randf(), rng.randf(), rng.randf(), rng.randf()))
	if xforms.is_empty():
		return null
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	# 必须开启实例色并设为白色：Compatibility 渲染器下只开自定义数据时顶点色会被清零
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for k in xforms.size():
		mm.set_instance_transform(k, xforms[k])
		mm.set_instance_custom_data(k, customs[k])
		mm.set_instance_color(k, Color(1, 1, 1, 1))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = mat
	mi.custom_aabb = box
	mi.visibility_range_begin = vis_begin
	mi.visibility_range_end = vis_end
	mi.visibility_range_begin_margin = fade
	mi.visibility_range_end_margin = fade
	mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	var sh := (lod == 0 and lod0_shadows) or (lod == 1 and lod1_shadows)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if sh else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi

## 远景 impostor：两张互相垂直的梯形面片，保留独立实例位置与风场弯曲。
## 面片使用叶片材质路径，避免远景继续计算茎、穗、麦芒的细节几何。
static func build_billboard_mesh() -> ArrayMesh:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	for plane in 2:
		var angle := float(plane) * PI * 0.5
		var side := Vector3(cos(angle), 0.0, sin(angle))
		var base := vertices.size()
		var half_bottom := 0.045
		var half_top := 0.012
		for point in 4:
			var top := point >= 2
			var sign := -1.0 if (point % 2) == 0 else 1.0
			var h := 1.0 if top else 0.0
			var half_width := half_top if top else half_bottom
			vertices.append(side * (sign * half_width) + Vector3.UP * h)
			normals.append(Vector3.UP)
			uvs.append(Vector2(h, 0.37 + float(plane) * 0.19))
			uv2s.append(Vector2.ZERO)
			colors.append(Color(0.5, h, 0.0, 0.8))
		indices.append_array(PackedInt32Array([base, base + 2, base + 1, base + 1, base + 2, base + 3]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

## 生成一丛小麦：若干株，每株有茎、穗、麦芒（可选）与叶片。
## 顶点属性：UV=(高度比例, 随机数)  UV2=(茎基部 xz)  COLOR=(部位, 沿部位比例, 麦芒, 株高)
static func build_clump_mesh(seed_value: int, stalk_count: int, fat: float, leaves: int, stem_segs: int, radius: float, with_awns: bool, leaf_segs: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var v := PackedVector3Array()
	var nrm := PackedVector3Array()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var col := PackedColorArray()
	var idx := PackedInt32Array()
	for s in stalk_count:
		var rr := sqrt(rng.randf()) * radius
		var aa := rng.randf() * TAU
		var bx := cos(aa) * rr
		var bz := sin(aa) * rr
		var hs := rng.randf_range(0.66, 0.98)
		var rnd := rng.randf()
		var hsn := clampf((hs - 0.6) / 0.5, 0.0, 1.0)
		var rot := rng.randf() * TAU
		var axis := Vector2(bx, bz)
		# ---- 茎：三棱柱
		var b0 := v.size()
		for k in stem_segs + 1:
			var f := float(k) / float(stem_segs)
			var h := f * EAR_START
			var r := lerpf(0.0034, 0.0022, f) * fat
			for c in 3:
				var ang := rot + float(c) * TAU / 3.0
				var nx := cos(ang)
				var nz := sin(ang)
				v.append(Vector3(bx + nx * r, hs * h, bz + nz * r))
				nrm.append(Vector3(nx, 0.0, nz))
				uv.append(Vector2(h, rnd))
				uv2.append(axis)
				col.append(Color(0.0, h, 0.0, hsn))
		for k in stem_segs:
			for c in 3:
				var p0 := b0 + k * 3 + c
				var p1 := b0 + k * 3 + (c + 1) % 3
				idx.append(p0)
				idx.append(p0 + 3)
				idx.append(p1)
				idx.append(p1)
				idx.append(p0 + 3)
				idx.append(p1 + 3)
		# ---- 穗：纺锤形，穗头略微下垂
		var nod_a := rng.randf() * TAU
		var nod := Vector3(cos(nod_a), 0.0, sin(nod_a)) * rng.randf_range(0.012, 0.035)
		var e0 := v.size()
		var sides := 4
		var ring_t := [0.0, 0.32, 0.68]
		var ring_r := [0.45, 1.0, 0.82]
		for k in 3:
			var te: float = ring_t[k]
			var h := lerpf(EAR_START, 1.0, te)
			var center := Vector3(bx, hs * h, bz) + nod * (te * te)
			var r: float = ring_r[k] * 0.0085 * fat
			for c in sides:
				var ang := rot + float(c) * TAU / float(sides)
				var nx := cos(ang)
				var nz := sin(ang)
				v.append(center + Vector3(nx * r, 0.0, nz * r))
				nrm.append(Vector3(nx, 0.15, nz).normalized())
				uv.append(Vector2(h, rnd))
				uv2.append(axis)
				col.append(Color(1.0, te, 0.0, hsn))
		v.append(Vector3(bx, hs, bz) + nod)
		nrm.append(Vector3.UP)
		uv.append(Vector2(1.0, rnd))
		uv2.append(axis)
		col.append(Color(1.0, 1.0, 0.0, hsn))
		for k in 2:
			for c in sides:
				var p0 := e0 + k * sides + c
				var p1 := e0 + k * sides + (c + 1) % sides
				idx.append(p0)
				idx.append(p0 + sides)
				idx.append(p1)
				idx.append(p1)
				idx.append(p0 + sides)
				idx.append(p1 + sides)
		for c in sides:
			var p0 := e0 + 2 * sides + c
			var p1 := e0 + 2 * sides + (c + 1) % sides
			idx.append(p0)
			idx.append(e0 + 3 * sides)
			idx.append(p1)
		# ---- 麦芒
		if with_awns:
			for k in 5:
				var te := rng.randf_range(0.25, 0.95)
				var h := lerpf(EAR_START, 1.0, te)
				var center := Vector3(bx, hs * h, bz) + nod * (te * te)
				var ang := rng.randf() * TAU
				var radial := Vector3(cos(ang), 0.0, sin(ang))
				var tangent := Vector3(-radial.z, 0.0, radial.x)
				var dirn := (radial * rng.randf_range(0.25, 0.6) + Vector3.UP * rng.randf_range(0.75, 1.0)).normalized()
				var ln := rng.randf_range(0.05, 0.085)
				var base := center + radial * (0.006 * fat)
				var w := 0.0013 * fat
				var a0 := v.size()
				v.append(base - tangent * w)
				v.append(base + tangent * w)
				v.append(base + dirn * ln)
				for q in 3:
					nrm.append(dirn)
					uv.append(Vector2(h, rnd))
					uv2.append(axis)
					col.append(Color(1.0, te, 1.0, hsn))
				idx.append(a0)
				idx.append(a0 + 1)
				idx.append(a0 + 2)
		# ---- 叶片：拱起后下垂的带状叶片
		for lf in leaves:
			var ha := rng.randf_range(0.16, 0.62)
			var az := rng.randf() * TAU
			var dirh := Vector3(cos(az), 0.0, sin(az))
			var side := Vector3(-dirh.z, 0.0, dirh.x)
			var ln := rng.randf_range(0.13, 0.24)
			var wd := rng.randf_range(0.0085, 0.0125) * fat
			var rise := rng.randf_range(0.9, 1.35)
			var droop := rng.randf_range(0.9, 1.35)
			var twist := rng.randf_range(-0.9, 0.9)
			var base := Vector3(bx, hs * ha, bz)
			var l0 := v.size()
			for k in leaf_segs:
				var t := float(k) / float(leaf_segs)
				var cpos := base + dirh * (ln * 0.92 * t) + Vector3.UP * (ln * (rise * t - droop * t * t))
				var tw := twist * t
				var sdir := (side * cos(tw) + Vector3.UP * sin(tw)).normalized()
				var wcur := wd * (0.55 + 1.5 * t) * (1.0 - t) * 1.6
				var h := clampf(cpos.y / hs, 0.01, 1.0)
				var tang := (dirh * 0.92 + Vector3.UP * (rise - 2.0 * droop * t)).normalized()
				var nn := sdir.cross(tang).normalized()
				v.append(cpos - sdir * wcur)
				v.append(cpos + sdir * wcur)
				for q in 2:
					nrm.append(nn)
					uv.append(Vector2(h, rnd))
					uv2.append(axis)
					col.append(Color(0.5, t, 0.0, hsn))
			var tip := base + dirh * (ln * 0.92) + Vector3.UP * (ln * (rise - droop))
			v.append(tip)
			nrm.append(Vector3.UP)
			uv.append(Vector2(clampf(tip.y / hs, 0.01, 1.0), rnd))
			uv2.append(axis)
			col.append(Color(0.5, 1.0, 0.0, hsn))
			for k in leaf_segs - 1:
				var p0 := l0 + k * 2
				idx.append(p0)
				idx.append(p0 + 1)
				idx.append(p0 + 2)
				idx.append(p0 + 1)
				idx.append(p0 + 3)
				idx.append(p0 + 2)
			var p0 := l0 + (leaf_segs - 1) * 2
			idx.append(p0)
			idx.append(p0 + 1)
			idx.append(p0 + 2)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_NORMAL] = nrm
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_TEX_UV2] = uv2
	arrays[Mesh.ARRAY_COLOR] = col
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
