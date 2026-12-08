extends Node3D
## 麦浪 —— 主场景：搭建环境、地形、麦田、人物、镜头与设置界面。

const Terrain = preload("res://scripts/terrain.gd")
const TexLib = preload("res://scripts/tex.gd")
const Landscape = preload("res://scripts/landscape.gd")
const WheatField = preload("res://scripts/wheat.gd")
const SkyEnv = preload("res://scripts/sky_env.gd")
const CameraRig = preload("res://scripts/camera_rig.gd")
const Grass = preload("res://scripts/grass.gd")
const Backdrop = preload("res://scripts/backdrop.gd")
const Walker = preload("res://scripts/walker.gd")
const Wind = preload("res://scripts/wind.gd")
const WindCache = preload("res://scripts/wind_cache.gd")
const Ui = preload("res://scripts/ui.gd")

## 画质预设：麦丛密度、阴影与后处理（实体麦可见距离已从预设独立出来，由「麦丛距离」滑块控制）
const PRESETS := [
	{"name": "低", "density": 0.5, "shadow": false, "shadow_size": 2048, "msaa": false, "ssaa": true, "ssao": false, "glow": true, "vfog": false, "grass": 18.0, "trees": 500.0, "scale": 0.7},
	{"name": "中", "density": 0.7, "shadow": true, "shadow_size": 2048, "msaa": true, "ssaa": true, "ssao": false, "glow": true, "vfog": false, "grass": 30.0, "trees": 700.0, "scale": 0.85},
	{"name": "高", "density": 1.0, "shadow": true, "shadow_size": 4096, "msaa": true, "ssaa": true, "ssao": true, "glow": true, "vfog": false, "grass": 42.0, "trees": 900.0, "scale": 1.0},
	{"name": "极致", "density": 1.3, "shadow": true, "shadow_size": 8192, "msaa": true, "ssaa": true, "ssao": true, "glow": true, "vfog": true, "grass": 60.0, "trees": 1100.0, "scale": 1.0},
]

# 实体麦的可见距离（LOD1 半径）由 settings.wheat_range 决定，超出后由冠层壳的色块接管。
# 该距离独立于画质预设，默认取 120 m（基本覆盖整面山坡）。
# 精细麦（LOD0）半径按此比例从总距离推出，与画质预设原有的 r0/r1 取值保持一致。
const LOD0_RATIO := 0.385

# 镜头位置与朝向的会话存档（退出时写入，下次启动恢复）
const VIEW_PATH := "user://view.cfg"

var terrain: Terrain
var tex: Dictionary
var wind: Wind
var wind_cache: WindCache
var rig: CameraRig
var wheat: WheatField
var grass: Grass
var backdrop: Backdrop
var walker: Walker
var ui: Ui
var sun: DirectionalLight3D
var env: Environment
var ground_mat: ShaderMaterial
var shell_mat: ShaderMaterial
var bed: AudioStreamPlayer
var rustle: AudioStreamPlayer
const BURST_DUR := 0.9
const BURST_RATE_MIN := 1.1
const BURST_G_MIN := 0.55

var burst_starts: Array[float] = []
var bursts: Array[AudioStreamPlayer] = []
var burst_age: Array[float] = []
var burst_base: Array[float] = []
var gust_prev := 0.0
var gust_prev_max := 0.0
var burst_cd := 0.5
var _probes: Array[Vector2] = []
var forward_plus := true
var capture_mode := false

var settings := {
	"preset": 2,
	"shadow": true,
	"msaa": true,
	"ssaa": true,
	"ssao": true,
	"glow": true,
	"vfog": false,
	"cloud_shadow": true,
	"grass": true,
	"backdrop": false,
	"figure": true,
	"audio": true,
	"auto": false,
	"render_scale": 1.0,
	"ssr": false,
	"ssr_max_steps": 64,
	"ssr_fade_in": 0.15,
	"ssr_fade_out": 2.0,
	"ssr_depth_tolerance": 0.5,
	"ssr_half_size": true,
	"wind": 1.5,
	"wind_gear": 1.8,
	"wind_recover": 2.0,
	"wind_cache_fps": 16,
	"sway_amount": 0.3,
	"sway_speed": 1.0,
	"sway_randomness": 0.75,
	"color_variance": 0.35,
	"sun_elev": 25.0,
	"ripe": 0.05,
	"wind_dir": 30.0,
	"wind_pause": false,
	"rustle_gain": 0.85,
	"cam_cruise": false,
	"wheat_range": 120.0,
	"wheat_debug": 0,
}

var opts := {}
var wind_time := 0.0
var cloud_time := 0.0
var wind_dir := Vector2(0.5, -0.866)
var sun_dir := Vector3(0.58, 0.42, 0.70)
var gust_smooth := 0.0
var capture_path := ""
var capture_frame := 30
var seq_dir := ""
var seq_count := 0
var seq_interval_frames := 15
var seq_index := 0
var next_capture_frame := 0
var frame := 0
var _last_usec := 0
var _acc_usec := 0
var _acc_n := 0
var _perf_frames := 0
var _perf_times := PackedFloat32Array()
var _fps_t := 0.0
var _fps_n := 0
var _low_count := 0
var _start_delay := 0.35

func _ready() -> void:
	_parse_args()
	_setup_probes()
	var t0 := Time.get_ticks_msec()
	forward_plus = RenderingServer.get_current_rendering_method() == "forward_plus"
	_pick_initial_preset()
	_setup_globals()
	terrain = Terrain.new()
	tex = TexLib.build_all()
	wind = Wind.new()
	wind.setup(tex.wind)
	var sky_d: Dictionary = SkyEnv.build(tex)
	env = sky_d.env
	sun = sky_d.sun
	if not forward_plus:
		# Compatibility 渲染器下天空辐射度明显偏弱，环境光改用固定的天光色补偿
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.70, 0.80, 0.90)
		env.ambient_light_energy = 0.55
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	add_child(sun)
	_build_landscape()
	_build_wheat()
	_apply_wheat_range()
	_build_grass()
	_setup_wind_cache()
	_build_backdrop()
	_build_walker()
	_build_camera()
	_build_audio()
	_build_ui()
	apply_preset(settings.preset, false)
	if opts.has("range"):
		# 命令行覆盖实体麦可见距离，便于对比截图：-- --range=100
		settings.wheat_range = float(opts.range)
		_apply_wheat_range()
	if opts.has("shadow"):
		settings.shadow = opts.shadow == "1"
	apply_settings()
	if opts.has("debug"):
		ground_mat.set_shader_parameter("debug_gust", 1.0)
		shell_mat.set_shader_parameter("debug_gust", 1.0)
	print("[MaiLang] 场景搭建 %d ms  渲染器=%s  预设=%s" % [Time.get_ticks_msec() - t0, RenderingServer.get_current_rendering_method(), PRESETS[settings.preset].name])

func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--"):
			var kv := a.substr(2).split("=", true, 1)
			opts[kv[0]] = kv[1] if kv.size() > 1 else "1"
	if opts.has("capture") or opts.has("capture-seq"):
		capture_mode = true
	if opts.has("capture"):
		capture_path = opts.capture
	if opts.has("perf"):
		capture_mode = true
		_perf_frames = int(opts.perf)
	if opts.has("movie"):
		# 录制预览视频（配合引擎的 --write-movie）：离线渲染不按实时帧率计，关闭自动降级
		settings.auto = false
	if opts.has("capture-seq"):
		seq_dir = opts["capture-seq"]
		seq_count = int(opts.get("seq-count", "12"))
		seq_interval_frames = int(float(opts.get("seq-interval", "0.5")) * 30.0)
	if capture_mode or opts.has("movie"):
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		# 录制时窗口尺寸必须与引擎启动时确定的录制分辨率一致，否则画面会被裁切
		var wh := (opts.get("size", "1920x1080") as String).split("x")
		DisplayServer.window_set_size(Vector2i(int(wh[0]), int(wh[1])))
		if opts.has("movie"):
			print("[MaiLang] 录制窗口=", DisplayServer.window_get_size(), "  画布=", get_viewport().get_visible_rect().size)
		capture_frame = int(opts.get("frames", "30"))
		next_capture_frame = capture_frame

func _pick_initial_preset() -> void:
	if opts.has("quality"):
		settings.preset = clampi(int(opts.quality), 0, PRESETS.size() - 1)
		return
	var t := RenderingServer.get_video_adapter_type()
	if t == RenderingDevice.DEVICE_TYPE_DISCRETE_GPU:
		settings.preset = 2
	elif t == RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU or t == RenderingDevice.DEVICE_TYPE_VIRTUAL_GPU:
		settings.preset = 1
	else:
		settings.preset = 0

## 采样点：中心 + 四向 8 m + 四角约 15 m。
## 只看脚下会让声音滞后——浪离你还有十几米时其实就该听见了。
func _setup_probes() -> void:
	_probes.append(Vector2.ZERO)
	for d in [Vector2(8.0, 0.0), Vector2(-8.0, 0.0), Vector2(0.0, 8.0), Vector2(0.0, -8.0)]:
		_probes.append(d)
	for d in [Vector2(10.6, 10.6), Vector2(-10.6, 10.6), Vector2(10.6, -10.6), Vector2(-10.6, -10.6)]:
		_probes.append(d)

## 滑块走对数刻度：0 → -40 dB（基本只剩风声），1 → 0 dB，2 → +40 dB
func _audio_gain_db() -> float:
	return 40.0 * (clampf(float(settings.rustle_gain), 0.0, 2.0) - 1.0)

func _setup_globals() -> void:
	if opts.has("elev"):
		settings.sun_elev = float(opts.elev)
	if opts.has("wind"):
		settings.wind_dir = fposmod(float(opts.wind), 360.0)
	if opts.has("strength"):
		settings.wind = float(opts.strength)
	if opts.has("gear"):
		settings.wind_gear = clampf(float(opts.gear), 0.6, 3.0)
	if opts.has("recover"):
		settings.wind_recover = clampf(float(opts.recover), 0.5, 3.0)
	if opts.has("ripe"):
		settings.ripe = clampf(float(opts.ripe), 0.0, 1.0)
	if opts.has("sway"):
		settings.sway_amount = clampf(float(opts.sway), 0.0, 1.0)
	if opts.has("sway-speed"):
		settings.sway_speed = clampf(float(opts["sway-speed"]), 0.2, 2.5)
	if opts.has("sway-randomness"):
		settings.sway_randomness = clampf(float(opts["sway-randomness"]), 0.0, 1.0)
	if opts.has("color-variance"):
		settings.color_variance = clampf(float(opts["color-variance"]), 0.0, 1.0)
	if opts.has("wind-pause"):
		settings.wind_pause = opts["wind-pause"] == "1"
	if opts.has("wind-cache-fps"):
		settings.wind_cache_fps = clampi(int(opts["wind-cache-fps"]), 8, 30)
	RenderingServer.global_shader_parameter_set("g_ripe", settings.ripe)
	RenderingServer.global_shader_parameter_set("g_out_srgb", 0.0 if forward_plus else 1.0)
	RenderingServer.global_shader_parameter_set("g_cloud", Vector4(0.60, 0.62, 0.0, 0.0))
	_apply_wind()

func _set_common(mat: ShaderMaterial) -> void:
	mat.set_shader_parameter("wind_tex", tex.wind)
	mat.set_shader_parameter("cloud_tex", tex.cloud)

func _build_landscape() -> void:
	ground_mat = ShaderMaterial.new()
	ground_mat.shader = load("res://shaders/ground.gdshader")
	_set_common(ground_mat)
	ground_mat.set_shader_parameter("detail_tex", tex.detail)
	var m0 := MeshInstance3D.new()
	m0.mesh = Landscape.build_grid(terrain, Landscape.MAIN_X0, Landscape.MAIN_X1, Landscape.MAIN_Z0, Landscape.MAIN_Z1, 1.0)
	m0.material_override = ground_mat
	m0.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(m0)
	var m1 := MeshInstance3D.new()
	m1.mesh = Landscape.build_outer(terrain)
	m1.material_override = ground_mat
	m1.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(m1)
	shell_mat = ShaderMaterial.new()
	shell_mat.shader = load("res://shaders/canopy.gdshader")
	_set_common(shell_mat)
	shell_mat.set_shader_parameter("canopy_tex", tex.canopy)
	shell_mat.set_shader_parameter("detail_tex", tex.detail)
	var sh := MeshInstance3D.new()
	sh.mesh = Landscape.build_grid(terrain, -166.0, 166.0, -16.0, 124.0, 1.0)
	sh.material_override = shell_mat
	sh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(sh)

func _build_wheat() -> void:
	wheat = WheatField.new()
	wheat.shell_mat = shell_mat
	wheat.setup(terrain, tex)
	add_child(wheat)

func _build_grass() -> void:
	grass = Grass.new()
	grass.setup(terrain, tex)
	add_child(grass)

func _setup_wind_cache() -> void:
	wind_cache = WindCache.new()
	add_child(wind_cache)
	wind_cache.setup(tex.wind)
	wind_cache.bind_materials([wheat.mat0, wheat.mat1, grass.mat, shell_mat, ground_mat])

func _build_backdrop() -> void:
	backdrop = Backdrop.new()
	backdrop.setup(terrain, tex)
	add_child(backdrop)

func _build_walker() -> void:
	walker = Walker.new()
	add_child(walker)

func _build_camera() -> void:
	rig = CameraRig.new()
	rig.terrain = terrain
	add_child(rig)
	if opts.has("cam"):
		var c: String = opts.cam
		if c == "tour":
			rig.mode = "walk"
			rig.start_tour()
		else:
			rig.mode = c
		rig._fade = 0.0
		rig._fade_target = 0.0
		rig._fade_rect.color.a = 0.0
	elif capture_mode:
		rig.set_fade(0.0, true)
	else:
		rig.set_fade(1.0, true)
	if not capture_mode and not opts.has("cam"):
		# 恢复上次的镜头位置与朝向（命令行指定 --cam 时以命令行为准）
		_load_view()
	else:
		rig.set_cruise(bool(settings.get("cam_cruise", false)))
	if opts.has("x"):
		rig.walk_x = float(opts.x)
	if opts.has("t"):
		rig.t = float(opts.t)
		wind_time = float(opts.t)
		cloud_time = float(opts.t)
	if capture_mode or opts.has("movie"):
		wheat.generate_all()
	elif not opts.has("cam"):
		# 开场黑场期间先把镜头附近的麦丛生成好（低机位在坡腰、手动机位可能在任意处，取实际机位）
		var fp: Vector3 = rig._shot(rig.mode).origin
		if rig.mode == "free" and rig._free_init:
			fp = rig._free_pos
		elif not rig.cruise and rig._man_init:
			fp = rig._man_pos
		wheat.set_focus(fp)
		wheat.generate_near(75.0)

## 按 settings.wheat_range 更新实体麦的可见距离：只改 GPU 剔除范围与冠层淡入位置，不重建麦田
func _apply_wheat_range() -> void:
	var r1 := clampf(float(settings.wheat_range), 8.0, 120.0)
	settings.wheat_range = r1
	if wheat != null:
		wheat.set_ranges(r1 * LOD0_RATIO, r1)

## 退出时保存镜头位置与朝向（录制与截图模式不写盘，避免污染）
func _save_view() -> void:
	if rig == null or capture_mode or opts.has("movie"):
		return
	var cf := ConfigFile.new()
	cf.set_value("view", "mode", rig.mode)
	cf.set_value("view", "wind_dir", settings.wind_dir)
	cf.set_value("view", "cruise", rig.cruise)
	cf.set_value("view", "tour", rig.tour_enabled)
	cf.set_value("view", "walk_x", rig.walk_x)
	cf.set_value("view", "walk_dir", rig.walk_dir)
	cf.set_value("view", "t", rig.t)
	cf.set_value("view", "man_init", rig._man_init)
	cf.set_value("view", "man_x", rig._man_pos.x)
	cf.set_value("view", "man_y", rig._man_pos.y)
	cf.set_value("view", "man_z", rig._man_pos.z)
	cf.set_value("view", "man_yaw", rig._man_yaw)
	cf.set_value("view", "man_pitch", rig._man_pitch)
	cf.set_value("view", "man_eye", rig._man_eye)
	cf.set_value("view", "free_init", rig._free_init)
	cf.set_value("view", "free_x", rig._free_pos.x)
	cf.set_value("view", "free_y", rig._free_pos.y)
	cf.set_value("view", "free_z", rig._free_pos.z)
	cf.set_value("view", "free_yaw", rig._free_yaw)
	cf.set_value("view", "free_pitch", rig._free_pitch)
	cf.save(VIEW_PATH)

## 读取上次的镜头位置与朝向
func _load_view() -> void:
	var cf := ConfigFile.new()
	if cf.load(VIEW_PATH) != OK:
		return
	rig.mode = str(cf.get_value("view", "mode", rig.mode))
	var cr := bool(cf.get_value("view", "cruise", settings.cam_cruise))
	rig.cruise = cr
	settings.cam_cruise = cr
	rig.walk_x = float(cf.get_value("view", "walk_x", rig.walk_x))
	rig.walk_dir = float(cf.get_value("view", "walk_dir", rig.walk_dir))
	rig.t = float(cf.get_value("view", "t", rig.t))
	rig._man_init = bool(cf.get_value("view", "man_init", false))
	rig._man_pos = Vector3(float(cf.get_value("view", "man_x", 0.0)), float(cf.get_value("view", "man_y", 0.0)), float(cf.get_value("view", "man_z", 0.0)))
	rig._man_yaw = float(cf.get_value("view", "man_yaw", 0.0))
	rig._man_pitch = float(cf.get_value("view", "man_pitch", 0.0))
	rig._man_eye = float(cf.get_value("view", "man_eye", 1.55))
	rig._free_init = bool(cf.get_value("view", "free_init", false))
	rig._free_pos = Vector3(float(cf.get_value("view", "free_x", 0.0)), float(cf.get_value("view", "free_y", 0.0)), float(cf.get_value("view", "free_z", 0.0)))
	rig._free_yaw = float(cf.get_value("view", "free_yaw", 0.0))
	rig._free_pitch = float(cf.get_value("view", "free_pitch", 0.0))
	settings.wind_dir = fposmod(float(cf.get_value("view", "wind_dir", settings.wind_dir)), 360.0)
	_apply_wind()
	if bool(cf.get_value("view", "tour", false)):
		rig.tour_enabled = true
		rig._tour_index = maxi(rig.TOUR.find(rig.mode), 0)
		rig._tour_t = 0.0

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		# 退出时（退出按钮、Esc 之外的 quit、窗口关闭）都会走到这里
		_save_view()

func _build_audio() -> void:
	bed = _make_player("res://audio/wind_bed.wav", -18.0)
	rustle = _make_player("res://audio/wheat_rustle.wav", -40.0)
	# 近场瞬态：不额外做素材，直接从同一条背景沙沙里截几段出来，按事件触发播放
	_pick_burst_starts()
	for i in 4:
		var p := AudioStreamPlayer.new()
		p.volume_db = -16.0
		add_child(p)
		bursts.append(p)
		burst_age.append(-1.0)
		burst_base.append(-16.0)
	if capture_mode:
		AudioServer.set_bus_mute(0, true)

## 近场刷刷声不另建资源：直接用背景流本身，记下 3 个互不相同的起播位置（秒），
## 播放时从那里开始，到点由 _fade_bursts 主动停——避免构造子流丢失声道信息。
func _pick_burst_starts() -> void:
	var src := rustle.stream as AudioStreamWAV
	if src == null:
		return
	var total: float = src.get_length()
	if total < BURST_DUR * 4.0:
		return
	for v in 3:
		burst_starts.append(total * (float(v) + 0.4) / 3.8)

func _make_player(path: String, vol: float) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	if ResourceLoader.exists(path):
		var s := load(path) as AudioStreamWAV
		if s != null:
			s.loop_mode = AudioStreamWAV.LOOP_FORWARD
			s.loop_begin = 0
			s.loop_end = int(s.get_length() * s.mix_rate)
			p.stream = s
	p.volume_db = vol
	add_child(p)
	if p.stream != null:
		p.play()
	return p

func _build_ui() -> void:
	var names: Array = []
	for p in PRESETS:
		names.append(p.name)
	ui = Ui.new()
	add_child(ui)
	ui.build(settings, names, forward_plus)
	ui.setting_changed.connect(_on_setting_changed)
	ui.preset_selected.connect(func(i: int) -> void: apply_preset(i, true))
	ui.camera_selected.connect(_select_camera)
	ui.quit_requested.connect(func() -> void: get_tree().quit())
	ui.video_export_requested.connect(_start_video_export)
	rig.mode_changed.connect(func(_m: String) -> void: ui.sync(settings, "tour" if rig.tour_enabled else rig.mode))
	if (capture_mode or opts.has("movie")) and opts.get("ui", "1") == "0":
		ui.visible = false


## 在独立 Godot 进程中使用 Movie Maker 离线渲染，避免录制过程拖慢当前交互场景。
func _start_video_export(path: String, resolution: String, fps: int, duration: int) -> void:
	_save_view()
	if not path.to_lower().ends_with(".ogv"):
		path += ".ogv"
	var frames := fps * duration
	var args := PackedStringArray([
		"--path", ProjectSettings.globalize_path("res://"),
		"--write-movie", path,
		"--fixed-fps", str(fps),
		"--resolution", resolution,
		"--quit-after", str(frames),
		"--",
		"--movie",
		"--size=" + resolution,
		"--frames=" + str(fps),
		"--ui=0",
		"--quality=" + str(settings.preset),
		"--range=" + str(settings.wheat_range),
		"--shadow=" + ("1" if settings.shadow else "0"),
		"--elev=" + str(settings.sun_elev),
		"--wind=" + str(settings.wind_dir),
		"--strength=" + str(settings.wind),
		"--gear=" + str(settings.wind_gear),
		"--recover=" + str(settings.wind_recover),
		"--ripe=" + str(settings.ripe),
		"--sway=" + str(settings.sway_amount),
		"--sway-speed=" + str(settings.sway_speed),
		"--sway-randomness=" + str(settings.sway_randomness),
		"--color-variance=" + str(settings.color_variance),
		"--wind-pause=" + ("1" if settings.wind_pause else "0"),
		"--wind-cache-fps=" + str(settings.wind_cache_fps),
		"--t=" + str(wind_time),
	])
	var pid := OS.create_process(OS.get_executable_path(), args)
	if pid < 0:
		ui.show_toast("无法启动视频渲染进程，请确认当前由 Godot 编辑器运行")
		push_error("[MaiLang] 无法启动 Movie Maker 进程")
		return
	ui.show_toast("已启动离线渲染：%d 帧，%d FPS" % [frames, fps])
	print("[MaiLang] Movie Maker PID=", pid, " output=", path, " resolution=", resolution, " fps=", fps, " frames=", frames)

func _select_camera(m: String) -> void:
	if m == "tour":
		rig.start_tour()
	else:
		rig.set_mode(m)
	ui.sync(settings, "tour" if rig.tour_enabled else rig.mode)

func _on_setting_changed(key: String, value: Variant) -> void:
	settings[key] = value
	if key == "wind":
		_apply_wind()
	elif key == "sun_elev":
		_apply_sun()
	elif key == "ripe":
		RenderingServer.global_shader_parameter_set("g_ripe", settings.ripe)
		ui.sync(settings, "tour" if rig.tour_enabled else rig.mode)
	elif key == "cam_cruise":
		rig.set_cruise(value)
		ui.sync(settings, "tour" if rig.tour_enabled else rig.mode)
	elif key == "rustle_gain":
		ui.sync(settings, "tour" if rig.tour_enabled else rig.mode)
	elif key == "wind_recover":
		_apply_wind()
		ui.sync(settings, "tour" if rig.tour_enabled else rig.mode)
	elif key == "wind_gear":
		_apply_wind()
		ui.sync(settings, "tour" if rig.tour_enabled else rig.mode)
	elif key == "wind_dir":
		_apply_wind()
		ui.sync(settings, "tour" if rig.tour_enabled else rig.mode)
	elif key == "wheat_range":
		_apply_wheat_range()
		ui.sync(settings, "tour" if rig.tour_enabled else rig.mode)
	elif key == "render_scale":
		apply_settings()
		ui.sync(settings, "tour" if rig.tour_enabled else rig.mode)
	else:
		apply_settings()
	if key == "wind_pause":
		ui.sync(settings, "tour" if rig.tour_enabled else rig.mode)
	# 所有参数变更后统一回写控件，确保批量恢复默认值时滑块与复选框同步。
	if ui != null:
		ui.sync(settings, "tour" if rig.tour_enabled else rig.mode)

## 应用画质预设。rebuild=true 时按新密度重新生成麦田（由近及远渐进完成）。
func apply_preset(i: int, rebuild: bool) -> void:
	var p: Dictionary = PRESETS[i]
	settings.preset = i
	for k in ["shadow", "msaa", "ssaa", "ssao", "glow", "vfog"]:
		settings[k] = p[k]
	if not forward_plus:
		settings.ssao = false
		settings.vfog = false
		settings.ssaa = false
		settings.shadow = false
	settings.render_scale = p.scale
	grass.set_visible_range(p.grass)
	backdrop.set_tree_range(p.trees)
	RenderingServer.directional_shadow_atlas_set_size(int(p.shadow_size), true)
	if rebuild and absf(wheat.density - float(p.density)) > 0.001:
		wheat.density = p.density
		wheat.rebuild(rig.cam.global_position if rig != null else Vector3.ZERO)
	apply_settings()
	if ui != null:
		ui.sync(settings, "tour" if rig.tour_enabled else rig.mode)

func apply_settings() -> void:
	if not forward_plus:
		# Compatibility 渲染器把带阴影的平行光放在叠加通道里渲染：光照先做 sRGB 编码再与底图相加，
		# 自定义光照会被冲白且无法用单一系数补偿，因此该渲染器下不启用阴影贴图（麦田自身的遮挡与明暗不受影响）
		settings.shadow = false
	var vp := get_viewport()
	vp.msaa_3d = Viewport.MSAA_4X if settings.msaa else Viewport.MSAA_DISABLED
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA if (settings.ssaa and forward_plus) else Viewport.SCREEN_SPACE_AA_DISABLED
	# Forward+ 使用 FSR 1.0 将低分辨率 3D 画面重建到窗口分辨率；Compatibility 回退到双线性缩放。
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if forward_plus else Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = settings.render_scale
	RenderingServer.global_shader_parameter_set("g_color_variance", float(settings.color_variance))
	# 两个 LOD 共用诊断模式，避免不同距离下测试结果不一致。
	if wheat != null:
		wheat.mat0.set_shader_parameter("wheat_debug_mode", int(settings.wheat_debug))
		wheat.mat1.set_shader_parameter("wheat_debug_mode", int(settings.wheat_debug))
	if shell_mat != null:
		shell_mat.set_shader_parameter("wheat_debug_mode", int(settings.wheat_debug))
	sun.shadow_enabled = settings.shadow
	wheat.set_shadows(settings.shadow, false)
	env.ssao_enabled = settings.ssao and forward_plus
	env.ssr_enabled = settings.ssr and forward_plus
	env.ssr_max_steps = int(settings.ssr_max_steps)
	env.ssr_fade_in = float(settings.ssr_fade_in)
	env.ssr_fade_out = float(settings.ssr_fade_out)
	env.ssr_depth_tolerance = float(settings.ssr_depth_tolerance)
	RenderingServer.environment_set_ssr_half_size(bool(settings.ssr_half_size))
	env.glow_enabled = settings.glow
	env.volumetric_fog_enabled = settings.vfog and forward_plus
	grass.visible = settings.grass
	backdrop.visible = settings.backdrop
	_apply_wind()
	_apply_sun()

func _apply_wind() -> void:
	var wa := deg_to_rad(float(settings.wind_dir))
	wind_dir = Vector2(sin(wa), -cos(wa))
	RenderingServer.global_shader_parameter_set("g_wind_strength", settings.wind)
	RenderingServer.global_shader_parameter_set("g_wind_dir", wind_dir)
	RenderingServer.global_shader_parameter_set("g_wind_gear", float(settings.wind_gear))
	RenderingServer.global_shader_parameter_set("g_wind_recover", float(settings.wind_recover))
	RenderingServer.global_shader_parameter_set("g_sway_amount", float(settings.sway_amount))
	RenderingServer.global_shader_parameter_set("g_sway_speed", float(settings.sway_speed))
	RenderingServer.global_shader_parameter_set("g_sway_randomness", float(settings.sway_randomness))
	if wind_cache != null:
		wind_cache.invalidate()

func _apply_sun() -> void:
	var el := deg_to_rad(settings.sun_elev)
	var az := deg_to_rad(40.0)
	sun_dir = Vector3(sin(az) * cos(el), sin(el), cos(az) * cos(el))
	sun.basis = Basis.looking_at(-sun_dir, Vector3.UP)
	RenderingServer.global_shader_parameter_set("g_sun_dir", sun_dir)
	var k1 := clampf((settings.sun_elev - 8.0) / 17.0, 0.0, 1.0)
	var k2 := clampf((settings.sun_elev - 25.0) / 20.0, 0.0, 1.0)
	var c1 := Color(1.0, 0.62, 0.36).lerp(Color(1.0, 0.86, 0.66), k1)
	sun.light_color = c1.lerp(Color(1.0, 0.97, 0.92), k2)
	sun.light_energy = lerpf(lerpf(2.0, 2.9, k1), 3.3, k2)
	env.fog_light_color = Color(0.80, 0.68, 0.60).lerp(Color(0.62, 0.71, 0.83), k1)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var ke := event as InputEventKey
		match ke.keycode:
			KEY_H:
				ui.toggle()
			KEY_1:
				_select_camera("walk")
			KEY_2:
				_select_camera("follow")
			KEY_3:
				_select_camera("low")
			KEY_4:
				_select_camera("wide")
			KEY_5:
				_select_camera("free")
			KEY_T:
				_select_camera("tour")
			KEY_SPACE:
				_on_setting_changed("wind_pause", not settings.wind_pause)
			KEY_G:
				_on_setting_changed("ripe", 0.0 if settings.ripe > 0.5 else 1.0)
				ui.show_toast("麦色：%s" % ("金黄" if settings.ripe > 0.5 else "青麦"))
			KEY_F, KEY_F11:
				var w := get_window()
				w.mode = Window.MODE_WINDOWED if w.mode == Window.MODE_FULLSCREEN else Window.MODE_FULLSCREEN
			KEY_ESCAPE:
				# Esc 只用于释放锁定的鼠标，退出用界面右上角的「退出」按钮
				rig.release_mouse()

func _process(delta: float) -> void:
	if not settings.wind_pause:
		wind_time += delta
	cloud_time += delta
	RenderingServer.global_shader_parameter_set("g_wind_time", wind_time)
	if wind_cache != null:
		wind_cache.tick(delta, wind_time, wind_dir, float(settings.wind), float(settings.wind_gear), float(settings.wind_recover), bool(settings.wind_pause), int(settings.wind_cache_fps))
	RenderingServer.global_shader_parameter_set("g_cloud", Vector4(0.60, 0.62 if settings.cloud_shadow else 0.0, cloud_time, 0.0))
	if rig != null:
		var p := rig.walker_pos()
		var fwd := rig.walker_fwd()
		walker.global_position = p
		walker.rotation.y = atan2(fwd.x, fwd.z)
		walker.visible = settings.figure and rig.mode != "walk"
		var cp := rig.cam.global_position
		wheat.set_focus(cp)
		var g := _local_gust(Vector2(cp.x, cp.z))
		var gx := _local_gust_max(Vector2(cp.x, cp.z))
		var rate := (gx - gust_prev_max) / maxf(delta, 0.0001)
		gust_prev = g
		gust_prev_max = gx
		gust_smooth = lerpf(gust_smooth, g, 1.0 - exp(-delta * 6.5))
		_tick_burst(delta, g, gx, rate)
		walker.animate(delta, 0.0 if (settings.wind_pause or not rig.cruise) else 1.0, gust_smooth)
		if not capture_mode and _start_delay > 0.0:
			_start_delay -= delta
			if _start_delay <= 0.0:
				rig.set_fade(0.0)
	_update_audio(delta)
	_update_fps(delta)
	frame += 1
	var now := Time.get_ticks_usec()
	if frame > 40:
		_acc_usec += now - _last_usec
		_acc_n += 1
		if _perf_frames > 0:
			_perf_times.append(float(now - _last_usec) / 1000.0)
			if _perf_times.size() >= _perf_frames:
				_report_perf()
	_last_usec = now
	if capture_path != "" and frame >= capture_frame:
		_capture()
	if seq_dir != "" and seq_index < seq_count and frame >= next_capture_frame:
		next_capture_frame = frame + seq_interval_frames
		_capture_seq(seq_index)
		seq_index += 1

## 相机周围一片区域的平均阵风强度（近处权重大）。
## 只取一个点不够：最短的浪只有约 6 m，单点容易落在两浪之间的平静段；
## 只用 4 m 也不够：浪还没到脚下就该起声了，所以按距离加权铺到 15 m。
func _local_gust(p: Vector2) -> float:
	var gear := float(settings.wind_gear)
	var rec := float(settings.wind_recover)
	var sum := 0.0
	var wsum := 0.0
	for pt in _probes:
		var d: float = pt.length()
		var w: float = 1.0 / (1.0 + pow(d / 7.0, 2.0))
		sum += wind.gust(p + pt, wind_time, wind_dir, settings.wind, gear, rec) * w
		wsum += w
	return sum / maxf(wsum, 0.001)

## 15 m 内最活跃的那一点：浪的上沿先扫到远处，触发就看它，
## 响度仍按加权均值走，所以是“先起声、再由远及近变响”。
func _local_gust_max(p: Vector2) -> float:
	var gear := float(settings.wind_gear)
	var rec := float(settings.wind_recover)
	var best := 0.0
	for pt in _probes:
		best = maxf(best, wind.gust(p + pt, wind_time, wind_dir, settings.wind, gear, rec))
	return best

## 浪的前沿扫到附近时触发一次刷刷声：
## 判据是 15 m 内最活跃那一点的上升沿（按每秒变化量算，与帧率无关），加最短间隔防止连发。
func _tick_burst(delta: float, g: float, gx: float, rate: float) -> void:
	burst_cd -= delta
	if burst_starts.is_empty() or settings.wind_pause or not settings.audio:
		return
	var gain := float(settings.rustle_gain)
	if gain <= 0.005 or burst_cd > 0.0 or rate < BURST_RATE_MIN or gx < BURST_G_MIN:
		return
	var p: AudioStreamPlayer = null
	for b in bursts:
		if not b.playing:
			p = b
			break
	if p == null:
		return
	var idx := bursts.find(p)
	var slot := randi() % burst_starts.size()
	p.stream = rustle.stream
	p.pitch_scale = randf_range(0.84, 1.18)
	# 越强的浪、越陡的前沿越响；滑块做整体增益
	var amp := -26.0 + 5.0 * clampf(g, 0.0, 1.5) + 1.2 * clampf(rate, 0.5, 4.0) + _audio_gain_db()
	burst_base[idx] = clampf(amp, -70.0, -15.0)
	burst_age[idx] = 0.0
	p.volume_db = burst_base[idx]
	p.play(burst_starts[slot])
	burst_cd = 0.5

## 播放中的近场段做淡入淡出，避免切片处出现咔哒声
func _fade_bursts(delta: float) -> void:
	for i in bursts.size():
		if burst_age[i] < 0.0:
			continue
		burst_age[i] += delta
		var a: float = burst_age[i]
		if a >= BURST_DUR:
			bursts[i].stop()
			burst_age[i] = -1.0
			continue
		var g := 1.0
		if a < 0.03:
			g = a / 0.03
		elif a > BURST_DUR - 0.45:
			g = maxf((BURST_DUR - a) / 0.45, 0.0)
		bursts[i].volume_db = burst_base[i] + 20.0 * log(clampf(g, 0.004, 1.0)) / log(10.0)

func _update_audio(delta: float) -> void:
	if bed == null or bed.stream == null:
		return
	var on: bool = settings.audio
	if bed.stream_paused == on:
		bed.stream_paused = not on
		rustle.stream_paused = not on
	# gust_smooth 已经平滑过，这里不再串第二级：两级平滑会把声音推到画面之后约 1 秒
	bed.volume_db = -17.0 + gust_smooth * 5.0
	# 滑块同时管住循环层与近场触发层，否则拉低了还是听到同一股沙沙
	var gdb := _audio_gain_db()
	_fade_bursts(delta)
	rustle.volume_db = -40.0 + 12.0 * gust_smooth + gdb
	rustle.pitch_scale = 0.96 + gust_smooth * 0.06

func _update_fps(delta: float) -> void:
	_fps_t += delta
	_fps_n += 1
	if _fps_t < 0.5:
		return
	var fps := float(_fps_n) / _fps_t
	_fps_t = 0.0
	_fps_n = 0
	if ui != null:
		ui.set_fps(fps)
	if capture_mode or not settings.auto or frame < 240 or not DisplayServer.window_is_focused():
		return
	if fps < 27.0:
		_low_count += 1
	else:
		_low_count = 0
	if _low_count >= 6 and settings.preset > 0:
		_low_count = 0
		apply_preset(settings.preset - 1, true)
		ui.show_toast("帧率偏低，已自动降低画质：%s" % PRESETS[settings.preset].name)

func _report_perf() -> void:
	_perf_frames = 0
	var a := _perf_times.duplicate()
	a.sort()
	var sum := 0.0
	for v in a:
		sum += v
	var avg := sum / float(a.size())
	print("[MaiLang] perf 预设=%s  avg=%.2f ms (%.1f FPS)  median=%.2f  p95=%.2f  min=%.2f  prims=%d  draws=%d" % [PRESETS[settings.preset].name, avg, 1000.0 / avg, a[a.size() / 2], a[int(float(a.size()) * 0.95)], a[0], RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)])
	get_tree().quit()

func _capture_seq(i: int) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(seq_dir)
	img.save_png("%s/seq_%03d.png" % [seq_dir, i])
	if i == seq_count - 1:
		print("[MaiLang] seq done, avg frame %.2f ms, prims=%d, draws=%d" % [float(_acc_usec) / float(maxi(_acc_n, 1)) / 1000.0, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)])
		get_tree().quit()

func _capture() -> void:
	var path := capture_path
	capture_path = ""
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var dir := path.get_base_dir()
	if dir != "":
		DirAccess.make_dir_recursive_absolute(dir)
	img.save_png(path)
	print("[MaiLang] saved ", path, " ", img.get_size(), "  draw_calls=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), "  prims=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
	get_tree().quit()
