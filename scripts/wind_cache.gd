extends Node
## 将昂贵的逐顶点阵风函数预烘焙到低分辨率纹理。
## 两张缓存交替更新，渲染帧之间对旧/新结果做时间插值。

const RESOLUTION := 512
const CACHE_ORIGIN := Vector2(-360.0, -360.0)
const CACHE_WORLD_SIZE := 720.0

var _viewports: Array[SubViewport] = []
var _cache_materials: Array[ShaderMaterial] = []
var _bound_materials: Array[ShaderMaterial] = []
var _active := 0
var _elapsed := 0.0
var _step := 1.0 / 16.0
var _initialized := false
var _dirty := true

func setup(wind_tex: Texture2D) -> void:
	for i in 2:
		var vp := SubViewport.new()
		vp.size = Vector2i(RESOLUTION, RESOLUTION)
		vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		vp.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
		vp.transparent_bg = false

		var rect := ColorRect.new()
		rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE

		var mat := ShaderMaterial.new()
		mat.shader = load("res://shaders/wind_cache.gdshader")
		mat.set_shader_parameter("wind_tex", wind_tex)
		mat.set_shader_parameter("cache_origin", CACHE_ORIGIN)
		mat.set_shader_parameter("cache_world_size", CACHE_WORLD_SIZE)
		rect.material = mat
		vp.add_child(rect)
		add_child(vp)

		_viewports.append(vp)
		_cache_materials.append(mat)

func bind_materials(materials: Array) -> void:
	_bound_materials.clear()
	for item in materials:
		if item is ShaderMaterial:
			var mat := item as ShaderMaterial
			_bound_materials.append(mat)
			mat.set_shader_parameter("wind_cache_origin", CACHE_ORIGIN)
			mat.set_shader_parameter("wind_cache_size", CACHE_WORLD_SIZE)
	_sync_textures()

func invalidate() -> void:
	_dirty = true

func tick(delta: float, wind_time: float, wind_dir: Vector2, strength: float, gear: float, recover: float, paused: bool, target_fps: int) -> void:
	_step = 1.0 / float(clampi(target_fps, 8, 30))
	if paused:
		_elapsed = 0.0
	else:
		_elapsed += delta

	if not _initialized:
		_render_cache(0, wind_time, wind_dir, strength, gear, recover)
		_render_cache(1, wind_time, wind_dir, strength, gear, recover)
		_active = 0
		_initialized = true
		_dirty = false
		_elapsed = 0.0
		_sync_textures()
	elif _dirty or (not paused and _elapsed >= _step):
		_elapsed = fposmod(_elapsed, _step)
		_active = 1 - _active
		_render_cache(_active, wind_time, wind_dir, strength, gear, recover)
		_dirty = false
		_sync_textures()

	var blend := 1.0 if paused else clampf(_elapsed / _step, 0.0, 1.0)
	for mat in _bound_materials:
		mat.set_shader_parameter("wind_cache_blend", blend)

func _render_cache(index: int, wind_time: float, wind_dir: Vector2, strength: float, gear: float, recover: float) -> void:
	var mat := _cache_materials[index]
	mat.set_shader_parameter("cache_time", wind_time)
	mat.set_shader_parameter("wind_dir", wind_dir)
	mat.set_shader_parameter("wind_strength", strength)
	mat.set_shader_parameter("wind_gear", gear)
	mat.set_shader_parameter("wind_recover", recover)
	_viewports[index].render_target_update_mode = SubViewport.UPDATE_ONCE

func _sync_textures() -> void:
	if not _initialized:
		return
	var previous := 1 - _active
	var previous_texture := _viewports[previous].get_texture()
	var current_texture := _viewports[_active].get_texture()
	for mat in _bound_materials:
		mat.set_shader_parameter("wind_cache_prev", previous_texture)
		mat.set_shader_parameter("wind_cache_curr", current_texture)
