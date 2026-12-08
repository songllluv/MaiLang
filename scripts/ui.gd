extends CanvasLayer
## 设置界面：画质预设、特效开关、风与光、镜头。

signal setting_changed(key: String, value: Variant)
signal preset_selected(index: int)
signal camera_selected(mode: String)
signal quit_requested
signal video_export_requested(path: String, resolution: String, fps: int, duration: int)

const Dial = preload("res://scripts/dial.gd")

const CHECKS := [
	["shadow", "麦田阴影"],
	["msaa", "多重采样抗锯齿"],
	["ssaa", "屏幕抗锯齿"],
	["ssao", "环境光遮蔽"],
	["ssr", "屏幕空间反射（SSR）"],
	["glow", "泛光"],
	["vfog", "体积雾"],
	["cloud_shadow", "云影"],
	["grass", "山脊野草"],
	["backdrop", "远景（树/河/村）"],
	["figure", "行走的人物"],
	["audio", "风声"],
	["auto", "自动降级"],
]

var root: Control
var panel: PanelContainer
var fps_label: Label
var _wheat_debug_option: OptionButton
var toast: Label
var hint: Label
var _preset_buttons: Array[Button] = []
var _checks := {}
var _cam_buttons := {}
var _dial: Dial
var _wind_dir_value: Label
var _wind_slider: HSlider
var _gear_slider: HSlider
var _gear_value: Label
var _rec_slider: HSlider
var _rec_value: Label
var _wind_cache_fps_slider: HSlider
var _wind_cache_fps_value: Label
var _sway_amount_slider: HSlider
var _sway_amount_value: Label
var _sway_speed_slider: HSlider
var _sway_speed_value: Label
var _sway_randomness_slider: HSlider
var _sway_randomness_value: Label
var _color_variance_slider: HSlider
var _color_variance_value: Label
var _gain_slider: HSlider
var _gain_value: Label
var _sun_slider: HSlider
var _ripe_slider: HSlider
var _wind_value: Label
var _sun_value: Label
var _ripe_value: Label
var _scale_slider: HSlider
var _scale_value: Label
var _ssr_steps_slider: HSlider
var _ssr_steps_value: Label
var _ssr_fade_in_slider: HSlider
var _ssr_fade_in_value: Label
var _ssr_fade_out_slider: HSlider
var _ssr_fade_out_value: Label
var _ssr_depth_slider: HSlider
var _ssr_depth_value: Label
var _ssr_half_check: CheckBox
var _range_slider: HSlider
var _range_value: Label
var _pause_check: CheckBox
var _cruise_check: CheckBox
var _quit_btn: Button
var _video_dialog: AcceptDialog
var _video_file_dialog: FileDialog
var _video_resolution: OptionButton
var _video_fps: OptionButton
var _video_duration: SpinBox
var _video_export_settings: Dictionary = {}
var _toast_t := 0.0
var _hint_t := 0.0
var _syncing := false

func _style(bg: Color, radius: int, border: Color = Color(0, 0, 0, 0), bw: int = 0, mx: int = 10, my: int = 6) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	sb.set_border_width_all(bw)
	sb.border_color = border
	sb.content_margin_left = mx
	sb.content_margin_right = mx
	sb.content_margin_top = my
	sb.content_margin_bottom = my
	return sb

func build(settings: Dictionary, preset_names: Array, forward_plus: bool) -> void:
	layer = 20
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei", "PingFang SC", "Noto Sans CJK SC", "Source Han Sans SC", "WenQuanYi Micro Hei", "SimHei"])
	var th := Theme.new()
	th.default_font = font
	th.default_font_size = 17
	th.set_color("font_color", "Label", Color(0.94, 0.93, 0.89))
	th.set_stylebox("normal", "Button", _style(Color(1, 1, 1, 0.07), 7))
	th.set_stylebox("hover", "Button", _style(Color(1, 1, 1, 0.16), 7))
	th.set_stylebox("pressed", "Button", _style(Color(0.86, 0.66, 0.26, 0.95), 7))
	th.set_stylebox("hover_pressed", "Button", _style(Color(0.92, 0.72, 0.30, 0.98), 7))
	th.set_stylebox("focus", "Button", _style(Color(0, 0, 0, 0), 7))
	th.set_color("font_color", "Button", Color(0.94, 0.93, 0.89))
	th.set_color("font_hover_color", "Button", Color(1, 1, 1))
	th.set_color("font_pressed_color", "Button", Color(0.10, 0.08, 0.04))
	th.set_color("font_hover_pressed_color", "Button", Color(0.10, 0.08, 0.04))
	th.set_stylebox("normal", "CheckBox", _style(Color(1, 1, 1, 0.04), 6))
	th.set_stylebox("hover", "CheckBox", _style(Color(1, 1, 1, 0.10), 6))
	th.set_stylebox("pressed", "CheckBox", _style(Color(0.86, 0.66, 0.26, 0.20), 6))
	th.set_stylebox("hover_pressed", "CheckBox", _style(Color(0.86, 0.66, 0.26, 0.30), 6))
	th.set_color("font_color", "CheckBox", Color(0.92, 0.91, 0.87))
	th.set_color("font_hover_color", "CheckBox", Color(1, 1, 1))
	th.set_color("font_pressed_color", "CheckBox", Color(0.98, 0.86, 0.52))
	th.set_color("font_hover_pressed_color", "CheckBox", Color(0.98, 0.86, 0.52))
	th.set_color("font_disabled_color", "CheckBox", Color(0.55, 0.55, 0.55))

	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = th
	add_child(root)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 22)
	root.add_child(margin)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(row)

	panel = PanelContainer.new()
	panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	panel.custom_minimum_size = Vector2(540, 0)
	panel.custom_maximum_size.y = minf(760.0, root.get_viewport_rect().size.y * 0.78)
	panel.add_theme_stylebox_override("panel", _style(Color(0.05, 0.06, 0.08, 0.80), 14, Color(1.0, 0.85, 0.5, 0.28), 1, 20, 16))
	row.add_child(panel)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	scroll.custom_minimum_size.y = minf(760.0, root.get_viewport_rect().size.y * 0.78)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 9)
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(vb)

	# 标题
	var head := HBoxContainer.new()
	vb.add_child(head)
	var title := Label.new()
	title.text = "麦浪"
	title.add_theme_font_size_override("font_size", 26)
	title.add_theme_color_override("font_color", Color(0.96, 0.82, 0.46))
	head.add_child(title)
	var sub := Label.new()
	sub.text = "  设置"
	sub.add_theme_font_size_override("font_size", 16)
	sub.add_theme_color_override("font_color", Color(0.75, 0.74, 0.70))
	sub.size_flags_vertical = Control.SIZE_SHRINK_END
	head.add_child(sub)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	fps_label = Label.new()
	fps_label.text = "-- FPS"
	fps_label.add_theme_font_size_override("font_size", 15)
	fps_label.add_theme_color_override("font_color", Color(0.75, 0.80, 0.74))
	fps_label.size_flags_vertical = Control.SIZE_SHRINK_END
	head.add_child(fps_label)
	_quit_btn = Button.new()
	_quit_btn.text = "退出"
	_quit_btn.focus_mode = Control.FOCUS_NONE
	_quit_btn.add_theme_font_size_override("font_size", 15)
	_quit_btn.custom_minimum_size = Vector2(58, 0)
	_quit_btn.size_flags_vertical = Control.SIZE_SHRINK_END
	_quit_btn.pressed.connect(func() -> void: quit_requested.emit())
	head.add_child(_quit_btn)

	# 导出入口固定在面板顶部，避免被长设置列表挤出屏幕。
	var export_btn := Button.new()
	export_btn.text = "视频导出…"
	export_btn.custom_minimum_size.y = 36
	export_btn.focus_mode = Control.FOCUS_NONE
	export_btn.pressed.connect(_open_video_export)
	vb.add_child(export_btn)

	# 分类设置：各页只承载一组相关选项，避免所有参数挤在同一条长列表中。
	var tabs := TabContainer.new()
	tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tabs.custom_minimum_size.y = 560
	tabs.add_theme_constant_override("side_margin", 8)
	vb.add_child(tabs)
	var graphics_page := _make_page(tabs, "画质")
	var wheat_page := _make_page(tabs, "麦田")
	var wind_page := _make_page(tabs, "风场")
	var environment_page := _make_page(tabs, "环境")
	var camera_page := _make_page(tabs, "镜头")

	# 画质预设
	graphics_page.add_child(_section("画质预设"))
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 6)
	graphics_page.add_child(hb)
	var pg := ButtonGroup.new()
	for i in preset_names.size():
		var b := Button.new()
		b.text = preset_names[i]
		b.toggle_mode = true
		b.button_group = pg
		b.focus_mode = Control.FOCUS_NONE
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var idx := i
		b.pressed.connect(func() -> void:
			if not _syncing:
				preset_selected.emit(idx))
		hb.add_child(b)
		_preset_buttons.append(b)

	# 图形特效
	graphics_page.add_child(_section("渲染特效"))
	var graphics_grid := GridContainer.new()
	graphics_grid.columns = 2
	graphics_grid.add_theme_constant_override("h_separation", 10)
	graphics_grid.add_theme_constant_override("v_separation", 2)
	graphics_page.add_child(graphics_grid)

	# 麦株 Shader 诊断：用于区分顶点变形与片元/光照着色成本。
	graphics_page.add_child(_section("麦株性能诊断"))
	_wheat_debug_option = OptionButton.new()
	_wheat_debug_option.add_item("正常渲染", 0)
	_wheat_debug_option.add_item("极简着色（保留风动）", 1)
	_wheat_debug_option.add_item("极简几何（关闭风动）", 2)
	_wheat_debug_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_wheat_debug_option.tooltip_text = "仅用于性能对比。极简着色保留顶点风动；极简几何跳过麦株顶点变形和云影。"
	_wheat_debug_option.item_selected.connect(func(index: int) -> void:
		if not _syncing:
			setting_changed.emit("wheat_debug", index))
	graphics_page.add_child(_wheat_debug_option)
	var wheat_debug_hint := Label.new()
	wheat_debug_hint.text = "覆盖近景 LOD0、中景 LOD1 与远景冠层壳。正常 → 极简着色，估算片元/纹理/光照开销；极简着色 → 极简几何，估算风场与顶点变形开销。"
	wheat_debug_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	wheat_debug_hint.add_theme_font_size_override("font_size", 13)
	wheat_debug_hint.add_theme_color_override("font_color", Color(0.65, 0.65, 0.62))
	graphics_page.add_child(wheat_debug_hint)

	# 场景与环境开关
	environment_page.add_child(_section("场景与环境"))
	var environment_grid := GridContainer.new()
	environment_grid.columns = 2
	environment_grid.add_theme_constant_override("h_separation", 10)
	environment_grid.add_theme_constant_override("v_separation", 2)
	environment_page.add_child(environment_grid)
	for item in CHECKS:
		var key: String = item[0]
		var cb := CheckBox.new()
		cb.text = item[1]
		cb.focus_mode = Control.FOCUS_NONE
		cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if not forward_plus and (key == "ssao" or key == "ssr" or key == "vfog" or key == "ssaa" or key == "shadow"):
			cb.disabled = true
			cb.tooltip_text = "当前渲染器（Compatibility）不支持该特效"
		cb.toggled.connect(func(on: bool) -> void:
			if not _syncing:
				setting_changed.emit(key, on))
		if key in ["shadow", "msaa", "ssaa", "ssao", "ssr", "glow", "vfog"]:
			graphics_grid.add_child(cb)
		else:
			environment_grid.add_child(cb)
		_checks[key] = cb

	# 渲染分辨率
	var rr := _slider_row("渲染分辨率（FSR）", "render_scale", 0.5, 1.0, 0.05, "pct")
	_scale_slider = rr.slider
	_scale_value = rr.value
	_scale_slider.tooltip_text = "Forward+ 使用 FSR 1.0；数值越低，内部渲染分辨率越低，GPU 负担通常越小"
	graphics_page.add_child(rr.row)

	# SSR 专业参数：直接映射 Godot Environment / RenderingServer 的真实参数。
	graphics_page.add_child(_section("屏幕空间反射 · 高级参数"))
	var ssr_hint := Label.new()
	ssr_hint.text = "仅 Forward+ 支持。步进次数越高越精细、开销越大；半分辨率更快，但反射边缘可能更粗糙。"
	ssr_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ssr_hint.add_theme_font_size_override("font_size", 13)
	ssr_hint.add_theme_color_override("font_color", Color(0.65, 0.65, 0.62))
	graphics_page.add_child(ssr_hint)
	var ssteps := _slider_row("最大步进", "ssr_max_steps", 8.0, 256.0, 8.0, "int")
	_ssr_steps_slider = ssteps.slider
	_ssr_steps_value = ssteps.value
	_ssr_steps_slider.tooltip_text = "屏幕空间反射射线的最大步进次数；数值越高越可能命中远处反射，但 GPU 开销也越大"
	graphics_page.add_child(ssteps.row)
	var sfin := _slider_row("淡入距离", "ssr_fade_in", 0.0, 2.0, 0.05, "f2")
	_ssr_fade_in_slider = sfin.slider
	_ssr_fade_in_value = sfin.value
	_ssr_fade_in_slider.tooltip_text = "从反射材质过渡到屏幕空间反射的距离"
	graphics_page.add_child(sfin.row)
	var sfout := _slider_row("淡出距离", "ssr_fade_out", 0.0, 8.0, 0.05, "f2")
	_ssr_fade_out_slider = sfout.slider
	_ssr_fade_out_value = sfout.value
	_ssr_fade_out_slider.tooltip_text = "从屏幕空间反射过渡回环境/探针反射的距离"
	graphics_page.add_child(sfout.row)
	var sdepth := _slider_row("深度容差", "ssr_depth_tolerance", 0.05, 2.0, 0.05, "f2")
	_ssr_depth_slider = sdepth.slider
	_ssr_depth_value = sdepth.value
	_ssr_depth_slider.tooltip_text = "深度命中容差；过大会引入错误命中，过小可能造成反射断裂"
	graphics_page.add_child(sdepth.row)
	_ssr_half_check = CheckBox.new()
	_ssr_half_check.text = "半分辨率 SSR（更快，细节较低）"
	_ssr_half_check.focus_mode = Control.FOCUS_NONE
	_ssr_half_check.toggled.connect(func(on: bool) -> void:
		if not _syncing:
			setting_changed.emit("ssr_half_size", on))
	graphics_page.add_child(_ssr_half_check)
	var ssr_reset := Button.new()
	ssr_reset.text = "恢复 SSR 默认参数"
	ssr_reset.focus_mode = Control.FOCUS_NONE
	ssr_reset.pressed.connect(func() -> void:
		if not _syncing:
			setting_changed.emit("ssr", false)
			setting_changed.emit("ssr_max_steps", 64)
			setting_changed.emit("ssr_fade_in", 0.15)
			setting_changed.emit("ssr_fade_out", 2.0)
			setting_changed.emit("ssr_depth_tolerance", 0.5)
			setting_changed.emit("ssr_half_size", true))
	graphics_page.add_child(ssr_reset)

	# 麦田外观与细节
	wheat_page.add_child(_section("麦田外观"))
	# 实体麦可见距离
	var dr := _slider_row("麦丛距离", "wheat_range", 8.0, 120.0, 1.0, "m")
	_range_slider = dr.slider
	_range_value = dr.value
	_range_slider.tooltip_text = "实体麦的可见距离：超出该范围的麦田改由冠层色块表现"
	wheat_page.add_child(dr.row)

	# 风与光
	wind_page.add_child(_section("风场参数"))
	var wd := HBoxContainer.new()
	wd.add_theme_constant_override("separation", 10)
	_dial = Dial.new()
	_dial.angle_changed.connect(func(deg: float) -> void:
		if not _syncing:
			setting_changed.emit("wind_dir", deg))
	wd.add_child(_dial)
	var dcol := VBoxContainer.new()
	dcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dcol.add_theme_constant_override("separation", 3)
	_wind_dir_value = Label.new()
	_wind_dir_value.add_theme_font_size_override("font_size", 20)
	_wind_dir_value.add_theme_color_override("font_color", Color(0.96, 0.82, 0.46))
	dcol.add_child(_wind_dir_value)
	var dh := Label.new()
	dh.text = "风向\n按住圆盘拖拽即可旋转\n0° 为画面上方，顺时针增大"
	dh.add_theme_font_size_override("font_size", 13)
	dh.add_theme_color_override("font_color", Color(0.62, 0.62, 0.60))
	dcol.add_child(dh)
	wd.add_child(dcol)
	wind_page.add_child(wd)
	var wr := _slider_row("风力", "wind", 0.0, 1.5, 0.01)
	_wind_slider = wr.slider
	_wind_value = wr.value
	wind_page.add_child(wr.row)
	var gg := _slider_row("麦浪密度", "wind_gear", 0.6, 3.0, 0.05, "gear")
	_gear_slider = gg.slider
	_gear_value = gg.value
	_gear_slider.tooltip_text = "把整段节奏按倍数压缩：浪更密，倒下与弹起同时变快；1.0 为原始节奏"
	wind_page.add_child(gg.row)
	var rc := _slider_row("麦秆回弹", "wind_recover", 0.5, 3.0, 0.05, "gear")
	_rec_slider = rc.slider
	_rec_value = rc.value
	_rec_slider.tooltip_text = "收窄麦子保持倒伏的时间窗：峰值位置不变，但更晚开始弯、更早完全立起，能及时响应下一波"
	wind_page.add_child(rc.row)
	var wf := _slider_row("风场更新频率", "wind_cache_fps", 8.0, 30.0, 2.0, "fps")
	_wind_cache_fps_slider = wf.slider
	_wind_cache_fps_value = wf.value
	_wind_cache_fps_slider.tooltip_text = "风场缓存的模拟更新频率；两次模拟之间对缓存结果做时间插值。较低频率可减少重复顶点计算，但过低可能损失细节"
	wind_page.add_child(wf.row)
	var sa := _slider_row("自主摆幅", "sway_amount", 0.0, 1.0, 0.01, "rad")
	_sway_amount_slider = sa.slider
	_sway_amount_value = sa.value
	_sway_amount_slider.tooltip_text = "每株麦子不依赖阵风的独立摆动幅度；0 为关闭，1 rad 为约 57°"
	wind_page.add_child(sa.row)
	var ss := _slider_row("自主摆速", "sway_speed", 0.2, 2.5, 0.05, "gear")
	_sway_speed_slider = ss.slider
	_sway_speed_value = ss.value
	_sway_speed_slider.tooltip_text = "独立摆动的基础速度倍数；每株麦子还会有随机速度偏差"
	wind_page.add_child(ss.row)
	var sv := _slider_row("个体差异", "sway_randomness", 0.0, 1.0, 0.05, "pct")
	_sway_randomness_slider = sv.slider
	_sway_randomness_value = sv.value
	_sway_randomness_slider.tooltip_text = "控制不同麦株之间的速度、幅度和摆动方向差异"
	wind_page.add_child(sv.row)
	var cv := _slider_row("颜色方差", "color_variance", 0.0, 1.0, 0.01, "pct")
	_color_variance_slider = cv.slider
	_color_variance_value = cv.value
	_color_variance_slider.tooltip_text = "控制不同麦株的色调差异；0 为统一麦色，数值越高深浅与青黄差异越明显"
	wheat_page.add_child(cv.row)
	var gn := _slider_row("脚下刷刷声（只管响度）", "rustle_gain", 0.0, 1.5, 0.05, "gear")
	_gain_slider = gn.slider
	_gain_value = gn.value
	_gain_slider.tooltip_text = "整体响度，按分贝比例缩放：0 为完全关闭近场触发并把循环沙沙压到几乎听不见，1 为基准，1.5 约 +20 dB。触发看 15 m 内最活跃的一点（浪先到远处就先起声），响度按距离加权，由远及近变响"
	environment_page.add_child(gn.row)
	var sr := _slider_row("太阳高度", "sun_elev", 8.0, 50.0, 0.5, "deg")
	_sun_slider = sr.slider
	_sun_value = sr.value
	environment_page.add_child(sr.row)
	var pr := _slider_row("麦色", "ripe", 0.0, 1.0, 0.01, "pct")
	_ripe_slider = pr.slider
	_ripe_value = pr.value
	wheat_page.add_child(pr.row)
	_pause_check = CheckBox.new()
	_pause_check.text = "暂停风（空格）"
	_pause_check.focus_mode = Control.FOCUS_NONE
	_pause_check.toggled.connect(func(on: bool) -> void:
		if not _syncing:
			setting_changed.emit("wind_pause", on))
	wind_page.add_child(_pause_check)

	# 镜头
	camera_page.add_child(_section("镜头"))
	var cg := GridContainer.new()
	cg.columns = 3
	cg.add_theme_constant_override("h_separation", 6)
	cg.add_theme_constant_override("v_separation", 6)
	camera_page.add_child(cg)
	var cg_group := ButtonGroup.new()
	for item in [["walk", "山脊漫步"], ["follow", "跟随"], ["low", "麦田低机位"], ["wide", "全景"], ["free", "自由视角"], ["tour", "自动巡演"]]:
		var b := Button.new()
		b.text = item[1]
		b.toggle_mode = true
		b.button_group = cg_group
		b.focus_mode = Control.FOCUS_NONE
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var m: String = item[0]
		b.pressed.connect(func() -> void:
			if not _syncing:
				camera_selected.emit(m))
		cg.add_child(b)
		_cam_buttons[m] = b
	_cruise_check = CheckBox.new()
	_cruise_check.text = "自动巡航（镜头持续向前推进）"
	_cruise_check.focus_mode = Control.FOCUS_NONE
	_cruise_check.toggled.connect(func(on: bool) -> void:
		if not _syncing:
			setting_changed.emit("cam_cruise", on))
	camera_page.add_child(_cruise_check)

	var foot := Label.new()
	foot.text = "H 隐藏界面 · 1–5 切换镜头 · F 全屏 · G 切换青麦 / 金黄\nEsc 仅释放鼠标，退出请用右上角「退出」按钮\n巡航关闭：点击画面锁定鼠标转向 · WASD / 方向键移动 · E / Q 升降"
	foot.add_theme_font_size_override("font_size", 13)
	foot.add_theme_color_override("font_color", Color(0.62, 0.62, 0.60))
	camera_page.add_child(foot)

	# 视频导出由独立 Godot Movie Maker 进程完成。
	_build_video_export_dialog(root)

	# 隐藏界面后的提示
	hint = Label.new()
	hint.text = "按 H 打开设置"
	hint.add_theme_font_size_override("font_size", 15)
	hint.add_theme_color_override("font_color", Color(1, 1, 1, 0.75))
	hint.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	hint.offset_left = -140
	hint.offset_right = -24
	hint.offset_top = 20
	hint.visible = false
	root.add_child(hint)

	# 顶部提示条
	toast = Label.new()
	toast.text = ""
	toast.add_theme_font_size_override("font_size", 18)
	toast.add_theme_color_override("font_color", Color(1.0, 0.93, 0.72))
	toast.add_theme_stylebox_override("normal", _style(Color(0.05, 0.06, 0.08, 0.78), 10, Color(1.0, 0.85, 0.5, 0.3), 1, 18, 8))
	toast.set_anchors_preset(Control.PRESET_CENTER_TOP)
	toast.offset_top = 26
	toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
	toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast.modulate.a = 0.0
	toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(toast)

	sync(settings, "")


func _make_page(tabs: TabContainer, title: String) -> VBoxContainer:
	var page := VBoxContainer.new()
	page.name = title
	page.add_theme_constant_override("separation", 12)
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tabs.add_child(page)
	return page


func _build_video_export_dialog(parent: Control) -> void:
	_video_dialog = AcceptDialog.new()
	_video_dialog.title = "视频导出"
	_video_dialog.dialog_text = "设置输出规格。导出会启动独立渲染进程，当前场景不会被录制过程占用。"
	_video_dialog.min_size = Vector2i(520, 270)
	parent.add_child(_video_dialog)

	var form := VBoxContainer.new()
	form.add_theme_constant_override("separation", 10)
	_video_dialog.add_child(form)

	# 两列布局：分辨率与帧率并排，时长放在下一行。
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 8)
	form.add_child(grid)

	var resolution_field := VBoxContainer.new()
	var resolution_label := Label.new()
	resolution_label.text = "分辨率"
	resolution_field.add_child(resolution_label)
	_video_resolution = OptionButton.new()
	_video_resolution.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_video_resolution.add_item("640 × 360")
	_video_resolution.add_item("854 × 480")
	_video_resolution.add_item("1280 × 720")
	_video_resolution.add_item("1600 × 900")
	_video_resolution.add_item("1920 × 1080")
	_video_resolution.select(2)
	resolution_field.add_child(_video_resolution)
	grid.add_child(resolution_field)

	var fps_field := VBoxContainer.new()
	var fps_label := Label.new()
	fps_label.text = "帧率"
	fps_field.add_child(fps_label)
	_video_fps = OptionButton.new()
	_video_fps.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_video_fps.add_item("24 FPS")
	_video_fps.add_item("30 FPS")
	_video_fps.add_item("60 FPS")
	_video_fps.select(1)
	fps_field.add_child(_video_fps)
	grid.add_child(fps_field)

	var duration_field := VBoxContainer.new()
	var duration_label := Label.new()
	duration_label.text = "时长"
	duration_field.add_child(duration_label)
	_video_duration = SpinBox.new()
	_video_duration.min_value = 1
	_video_duration.max_value = 300
	_video_duration.step = 1
	_video_duration.value = 10
	_video_duration.suffix = " 秒"
	_video_duration.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	duration_field.add_child(_video_duration)
	grid.add_child(duration_field)

	var hint := Label.new()
	hint.text = "低配电脑建议先选 640×360 或 854×480、24 FPS。分辨率越高，导出耗时越长。"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", 13)
	hint.add_theme_color_override("font_color", Color(0.65, 0.65, 0.62))
	form.add_child(hint)

	_video_file_dialog = FileDialog.new()
	_video_file_dialog.title = "保存导出视频"
	_video_file_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	_video_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_video_file_dialog.add_filter("*.ogv", "OGV 视频")
	_video_file_dialog.current_file = "MaiLang.ogv"
	parent.add_child(_video_file_dialog)
	_video_dialog.confirmed.connect(_choose_video_output)
	_video_file_dialog.file_selected.connect(_on_video_output_selected)

func _open_video_export() -> void:
	_video_dialog.popup_centered()

func _choose_video_output() -> void:
	var resolution: String = ["640x360", "854x480", "1280x720", "1600x900", "1920x1080"][_video_resolution.selected]
	var fps: int = [24, 30, 60][_video_fps.selected]
	_video_export_settings = {
		"resolution": resolution,
		"fps": fps,
		"duration": int(_video_duration.value),
	}
	_video_file_dialog.popup_centered_ratio(0.72)

func _on_video_output_selected(path: String) -> void:
	video_export_requested.emit(
		path,
		str(_video_export_settings.resolution),
		int(_video_export_settings.fps),
		int(_video_export_settings.duration)
	)

func _section(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 14)
	l.add_theme_color_override("font_color", Color(0.86, 0.72, 0.42))
	return l

func _slider_row(label: String, key: String, lo: float, hi: float, step: float, fmt: String = "f2") -> Dictionary:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var l := Label.new()
	l.text = label
	l.custom_minimum_size = Vector2(72, 0)
	row.add_child(l)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.focus_mode = Control.FOCUS_NONE
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(s)
	var v := Label.new()
	v.custom_minimum_size = Vector2(52, 0)
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(v)
	s.value_changed.connect(func(val: float) -> void:
		v.text = _fmt_value(fmt, val)
		if not _syncing:
			setting_changed.emit(key, val))
	return {"row": row, "slider": s, "value": v}

func _fmt_value(fmt: String, val: float) -> String:
	match fmt:
		"deg":
			return "%d°" % int(round(val))
		"pct":
			return "%d%%" % int(round(val * 100.0))
		"m":
			return "%d m" % int(round(val))
		"rad":
			return "%.3f" % val
		"int":
			return "%d" % int(round(val))
		"fps":
			return "%d FPS" % int(round(val))
		"gear":
			return "\u00d7%.2f" % val
	return "%.2f" % val

## 用设置同步控件状态（不触发信号）
func sync(settings: Dictionary, cam_mode: String) -> void:
	_syncing = true
	if _wheat_debug_option != null:
		_wheat_debug_option.select(clampi(int(settings.get("wheat_debug", 0)), 0, 2))
	for i in _preset_buttons.size():
		_preset_buttons[i].button_pressed = (i == int(settings.preset))
	for key in _checks:
		(_checks[key] as CheckBox).button_pressed = bool(settings.get(key, false))
	_dial.set_angle(float(settings.get("wind_dir", 30.0)), true)
	_wind_dir_value.text = "%d°" % int(round(float(settings.get("wind_dir", 30.0))))
	_wind_slider.value = settings.wind
	_wind_value.text = "%.2f" % settings.wind
	_gear_slider.value = float(settings.get("wind_gear", 1.8))
	_gear_value.text = "\u00d7%.2f" % float(settings.get("wind_gear", 1.8))
	_rec_slider.value = float(settings.get("wind_recover", 2.0))
	_rec_value.text = "\u00d7%.2f" % float(settings.get("wind_recover", 2.0))
	_wind_cache_fps_slider.value = float(settings.get("wind_cache_fps", 16))
	_wind_cache_fps_value.text = "%d FPS" % int(settings.get("wind_cache_fps", 16))
	_sway_amount_slider.value = float(settings.get("sway_amount", 0.3))
	_sway_amount_value.text = _fmt_value("rad", float(settings.get("sway_amount", 0.3)))
	_sway_speed_slider.value = float(settings.get("sway_speed", 1.0))
	_sway_speed_value.text = _fmt_value("gear", float(settings.get("sway_speed", 1.0)))
	_sway_randomness_slider.value = float(settings.get("sway_randomness", 0.75))
	_sway_randomness_value.text = _fmt_value("pct", float(settings.get("sway_randomness", 0.75)))
	_color_variance_slider.value = float(settings.get("color_variance", 0.35))
	_color_variance_value.text = _fmt_value("pct", float(settings.get("color_variance", 0.35)))
	_gain_slider.value = float(settings.get("rustle_gain", 1.0))
	_gain_value.text = "\u00d7%.2f" % float(settings.get("rustle_gain", 1.0))
	_sun_slider.value = settings.sun_elev
	_sun_value.text = "%d°" % int(round(settings.sun_elev))
	_ripe_slider.value = float(settings.get("ripe", 0.0))
	_ripe_value.text = _fmt_value("pct", float(settings.get("ripe", 0.0)))
	_scale_slider.value = settings.render_scale
	_scale_value.text = "%d%%" % int(round(float(settings.render_scale) * 100.0))
	_ssr_steps_slider.value = float(settings.get("ssr_max_steps", 64))
	_ssr_steps_value.text = "%d" % int(settings.get("ssr_max_steps", 64))
	_ssr_fade_in_slider.value = float(settings.get("ssr_fade_in", 0.15))
	_ssr_fade_in_value.text = "%.2f" % float(settings.get("ssr_fade_in", 0.15))
	_ssr_fade_out_slider.value = float(settings.get("ssr_fade_out", 2.0))
	_ssr_fade_out_value.text = "%.2f" % float(settings.get("ssr_fade_out", 2.0))
	_ssr_depth_slider.value = float(settings.get("ssr_depth_tolerance", 0.5))
	_ssr_depth_value.text = "%.2f" % float(settings.get("ssr_depth_tolerance", 0.5))
	_ssr_half_check.button_pressed = bool(settings.get("ssr_half_size", true))
	var wr := clampf(float(settings.get("wheat_range", 36.0)), 8.0, 120.0)
	_range_slider.value = wr
	_range_value.text = "%d m" % int(round(wr))
	_pause_check.button_pressed = settings.wind_pause
	_cruise_check.button_pressed = bool(settings.get("cam_cruise", false))
	var sel := "tour" if cam_mode == "tour" else cam_mode
	for m in _cam_buttons:
		(_cam_buttons[m] as Button).button_pressed = (m == sel)
	_syncing = false

func toggle() -> void:
	panel.visible = not panel.visible
	hint.visible = not panel.visible
	_hint_t = 6.0
	hint.modulate.a = 1.0

func set_fps(fps: float) -> void:
	fps_label.text = "%d FPS" % int(round(fps))

func show_toast(text: String) -> void:
	toast.text = text
	_toast_t = 3.5
	toast.modulate.a = 1.0

func _process(delta: float) -> void:
	if _toast_t > 0.0:
		_toast_t -= delta
		toast.modulate.a = clampf(_toast_t / 0.6, 0.0, 1.0)
	if hint.visible and _hint_t > 0.0:
		_hint_t -= delta
		hint.modulate.a = clampf(0.35 + _hint_t / 6.0 * 0.65, 0.35, 1.0)
