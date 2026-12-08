shader_type spatial;
render_mode cull_disabled, world_vertex_coords;

// 近/中景小麦丛：顶点着色器里按风场压弯、摇曳
#include "res://shaders/wind.gdshaderinc"

uniform float bend_gain = 0.8;
uniform int wheat_debug_mode = 0; // 0 正常；1 保留顶点变形；2 跳过顶点变形
// 每株麦子的自主摆动参数，由设置面板通过全局 Shader 参数实时控制
global uniform float g_sway_amount;
global uniform float g_sway_speed;
global uniform float g_sway_randomness;
global uniform float g_color_variance;
uniform sampler2D detail_tex : filter_linear_mipmap, repeat_enable;
// 青麦与成熟两套配色，由全局 g_ripe 在两者之间过渡
uniform vec3 col_ear_ripe : source_color = vec3(0.86, 0.70, 0.36);
uniform vec3 col_ear_green : source_color = vec3(0.34, 0.62, 0.30);
uniform vec3 col_ear_green2 : source_color = vec3(0.47, 0.69, 0.33);
uniform vec3 col_stem_low : source_color = vec3(0.29, 0.48, 0.25);
uniform vec3 col_stem_low_ripe : source_color = vec3(0.50, 0.52, 0.27);
uniform vec3 col_stem_high : source_color = vec3(0.42, 0.66, 0.34);
uniform vec3 col_stem_high_ripe : source_color = vec3(0.80, 0.72, 0.45);
uniform vec3 col_leaf : source_color = vec3(0.26, 0.52, 0.26);
uniform vec3 col_leaf_green2 : source_color = vec3(0.36, 0.59, 0.29);
uniform vec3 col_leaf_dry : source_color = vec3(0.79, 0.71, 0.41);
uniform vec3 col_awn : source_color = vec3(0.58, 0.80, 0.50);
uniform vec3 col_awn_ripe : source_color = vec3(0.93, 0.85, 0.60);
uniform vec3 col_gust : source_color = vec3(0.94, 0.86, 0.58);
uniform vec3 col_gust_green : source_color = vec3(0.64, 0.86, 0.56);

varying vec3 v_wpos;
varying vec4 v_col;    // r 部位(0茎 0.5叶 1穗)  g 沿部位  b 麦芒  a 株高
varying vec4 v_info;   // x 阵风  y 弯曲角  z 高度比例  w 随机
varying vec3 v_wn;
varying float v_cs;

vec3 rot_axis(vec3 v, vec3 k, float a) {
	float c = cos(a);
	float s = sin(a);
	return v * c + cross(k, v) * s + k * dot(k, v) * (1.0 - c);
}

void vertex() {
	if (wheat_debug_mode == 2) {
		// 诊断模式：跳过风场采样、麦秆弯曲与云影计算，只保留原始麦株网格。
		v_wpos = VERTEX;
		v_wn = NORMAL;
		v_col = COLOR;
		v_info = vec4(0.0, 0.0, clamp(UV.x, 0.0, 1.0), UV.y);
		v_cs = 1.0;
		return;
	}
	vec3 origin = MODEL_MATRIX[3].xyz;
	float h = clamp(UV.x, 0.0, 1.0);
	float rnd = UV.y;
	float part = COLOR.r;
	float hs = 0.6 + 0.5 * COLOR.a;
	float sc = length(MODEL_MATRIX[1].xyz);
	float L = hs * sc;
	float t = g_wind_time;
	float g = gust_cached(origin.xz);

	// 每株麦子对风向的个体差异
	float ja = (rnd - 0.5) * 1.0 + (INSTANCE_CUSTOM.x - 0.5) * 0.5;
	float cj = cos(ja);
	float sj = sin(ja);
	vec2 wd = g_wind_dir;
	vec2 bd = vec2(wd.x * cj - wd.y * sj, wd.x * sj + wd.y * cj);
	// 静态的个体倒伏
	float la = fract(rnd * 91.7) * 6.2832;
	vec2 ld = vec2(cos(la), sin(la)) * (0.02 + 0.10 * fract(rnd * 13.7));
	// 每株麦子独立的自主摆动：实例/麦秆随机种子决定相位、频率、振幅和方向
	float seed = fract(rnd * 91.7 + INSTANCE_CUSTOM.x * 17.31 + INSTANCE_CUSTOM.y * 53.17);
	float phase = seed * 6.2831853;
	float speed_jitter = mix(1.0 - 0.55 * g_sway_randomness, 1.0 + 0.55 * g_sway_randomness, fract(seed * 17.13));
	float amp_jitter = mix(1.0 - 0.45 * g_sway_randomness, 1.0 + 0.45 * g_sway_randomness, fract(seed * 31.7));
	float sway_speed = g_sway_speed * speed_jitter;
	float sway = sin(t * sway_speed + phase) * 0.72 + sin(t * sway_speed * 1.63 + phase * 1.37) * 0.28;
	float sway_angle = sway * g_sway_amount * amp_jitter;
	float sway_dir_angle = (fract(seed * 13.7) - 0.5) * g_sway_randomness * 1.2;
	vec2 sway_dir = vec2(wd.x * cos(sway_dir_angle) - wd.y * sin(sway_dir_angle), wd.x * sin(sway_dir_angle) + wd.y * cos(sway_dir_angle));
	// 阵风摆动仍由原有风场驱动；自主摆动独立叠加，不依赖阵风强度
	float gust_osc = sin(t * (5.5 + rnd * 3.5) + rnd * 37.0 + INSTANCE_CUSTOM.x * 19.0) * 0.65
			+ sin(t * (10.0 + INSTANCE_CUSTOM.y * 6.0) + rnd * 11.0) * 0.35;
	vec2 bv = bd * (0.04 + g * 0.95 * bend_gain * (0.8 + 0.4 * rnd) + gust_osc * (0.015 + 0.10 * g)) + sway_dir * sway_angle + ld;
	float theta = min(length(bv), 1.35);
	bd = bv / max(length(bv), 1e-4);

	vec3 axis0 = origin + (MODEL_MATRIX * vec4(UV2.x, 0.0, UV2.y, 0.0)).xyz;
	vec3 off = VERTEX - axis0;
	off.y = 0.0;
	vec3 k = vec3(bd.y, 0.0, -bd.x);

	// 麦穗比茎秆软，重穗随风点头
	float ear = step(0.75, part);
	float nod = (0.10 + 0.45 * g) * ear;
	float ds = h * 0.25;
	vec3 acc = vec3(0.0);
	for (int i = 0; i < 4; i++) {
		float u = (float(i) + 0.5) * ds;
		float ph = theta * (0.35 * u + 0.65 * u * u) + nod * smoothstep(0.86, 1.0, u);
		acc += vec3(bd.x * sin(ph), cos(ph), bd.y * sin(ph)) * ds;
	}
	float ph_h = theta * (0.35 * h + 0.65 * h * h) + nod * smoothstep(0.86, 1.0, h);
	VERTEX = axis0 + acc * L + rot_axis(off, k, ph_h);
	// 叶片颤动
	float leaf = step(0.25, part) * (1.0 - ear);
	VERTEX.y += leaf * COLOR.g * sin(t * 13.0 + rnd * 60.0 + COLOR.g * 4.0) * 0.010 * (0.3 + g);

	NORMAL = rot_axis(NORMAL, k, ph_h);
	v_wpos = VERTEX;
	// 云影是低频光照项：移到顶点阶段计算，再插值到片元，减少逐片元纹理采样。
	v_cs = cloud_shadow(VERTEX);
	v_wn = NORMAL;
	v_col = COLOR;
	// 将麦秆自身随机值与 MultiMesh 实例随机值合并，保证不同麦丛也有独立色差。
	v_info = vec4(g, theta, h, fract(rnd + INSTANCE_CUSTOM.x));
}

void fragment() {
	if (wheat_debug_mode > 0) {
		// 诊断模式：统一纯色，跳过纹理采样、成熟度/色差、麦穗细节与 AO。
		ALBEDO = vec3(0.72, 0.76, 0.68);
		ROUGHNESS = 1.0;
		SPECULAR = 0.0;
		NORMAL = vec3(0.0, 1.0, 0.0);
		AO = 1.0;
		return;
	}
	float part = v_col.r;
	float along = v_col.g;
	float awn = v_col.b;
	float h = v_info.z;
	float rnd = v_info.w;
	float g = clamp(v_info.x, 0.0, 1.2);

	vec2 pxz = v_wpos.xz;
	float patch = texture(detail_tex, pxz / 120.0).r;
	float patch2 = texture(detail_tex, pxz / 31.0 + 0.37).g;
	float ripe_raw = 0.62 + (patch - 0.5) * 1.5 + (patch2 - 0.5) * 0.6 + (rnd - 0.5) * 0.4;
	// 成熟度越高，片与片之间的差异越小：金黄一端基本全黄
	float ripe = clamp(g_ripe * (1.0 + (ripe_raw - 0.62) * mix(1.6, 0.6, g_ripe)), 0.0, 1.0);
	// 青麦阶段的斑驳：深浅、黄绿不一的片
	float mott = clamp(0.5 + (patch - 0.5) * 1.3 + (patch2 - 0.5) * 0.7 + (rnd - 0.5) * 0.6, 0.0, 1.0);

	vec3 c_stem = mix(mix(to_lin(col_stem_low), to_lin(col_stem_high), smoothstep(0.15, 0.95, h)), mix(to_lin(col_stem_low_ripe), to_lin(col_stem_high_ripe), smoothstep(0.15, 0.95, h)), ripe);
	vec3 c_leaf = mix(mix(to_lin(col_leaf), to_lin(col_leaf_green2), mott), to_lin(col_leaf_dry), ripe) * mix(1.05, 0.80, along);
	vec3 ear_c = mix(mix(to_lin(col_ear_green), to_lin(col_ear_green2), mott), to_lin(col_ear_ripe), ripe);
	vec3 c_ear = mix(ear_c * 0.88, ear_c * 1.06, along);
	vec3 col = c_stem;
	if (part > 0.25) { col = c_leaf; }
	if (part > 0.75) { col = c_ear; }
	vec3 c_awn = mix(to_lin(col_awn), to_lin(col_awn_ripe), ripe);
	col = mix(col, c_awn, awn);

	// 低成本麦株色差：复用已有随机值，仅做 RGB 微偏移，不增加纹理采样。
	float color_shift = (rnd * 2.0 - 1.0) * g_color_variance;
	col *= vec3(1.0 + color_shift * 0.20, 1.0 + color_shift * 0.07, 1.0 - color_shift * 0.16);

	// 近看麦穗：小穗的明暗纹理与边缘的麦芒光晕
	float dist = length(v_wpos - CAMERA_POSITION_WORLD);
	float nearf = clamp(1.0 - dist / 9.0, 0.0, 1.0);
	if (part > 0.75 && awn < 0.5) {
		float spk = 0.5 + 0.5 * sin(along * 150.0 + rnd * 6.0);
		col *= mix(1.0, 0.90 + 0.13 * spk, nearf);
		vec3 vn = normalize((VIEW_MATRIX * vec4(normalize(v_wn), 0.0)).xyz);
		float rim = pow(1.0 - abs(dot(vn, VIEW)), 2.0);
		col = mix(col, c_awn, rim * 0.45 * nearf);
	}

	// 被风压弯的麦子露出较浅的叶背与茎秆
	float top = smoothstep(0.25, 1.0, h);
	col = mix(col, mix(to_lin(col_gust_green), to_lin(col_gust), ripe) * (0.55 + 0.45 * dot(col, vec3(0.5, 0.4, 0.1)) * 2.0), clamp(g, 0.0, 1.0) * 0.32 * top);

	ALBEDO = albedo_out(col);
	// 麦叶与麦穗是粗糙的漫反射面：几乎不反光
	ROUGHNESS = 0.92;
	SPECULAR = 0.05;
	// 法线向"上"混合：让整片麦田受光柔和统一
	vec3 wn = normalize(mix(normalize(v_wn), vec3(0.0, 1.0, 0.0), 0.62));
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	// 冠层内部越低越暗
	AO = mix(0.22, 1.0, smoothstep(0.05, 0.85, h));
}

void light() {
	if (wheat_debug_mode > 0) {
		DIFFUSE_LIGHT = ALBEDO * LIGHT_COLOR * ATTENUATION;
		SPECULAR_LIGHT = vec3(0.0);
		return;
	}
	float ndl = dot(NORMAL, LIGHT);
	float wrap = clamp(ndl * 0.7 + 0.3, 0.0, 1.0);
	float h = v_info.z;
	float occ = mix(0.30, 1.0, smoothstep(0.1, 0.9, h));
	vec3 lc = LIGHT_COLOR / PI * ATTENUATION * v_cs * occ;
	DIFFUSE_LIGHT += ALBEDO * wrap * lc;
	// 逆光时薄叶片与麦芒略有透光
	float back = pow(clamp(dot(VIEW, -LIGHT), 0.0, 1.0), 2.5);
	DIFFUSE_LIGHT += ALBEDO * vec3(1.05, 1.0, 0.78) * back * (0.16 + 0.14 * clamp(v_info.x, 0.0, 1.0)) * lc;
	// 蜡质叶面只有很弱的一点光泽
	vec3 hv = normalize(VIEW + LIGHT);
	float sp = pow(max(dot(NORMAL, hv), 0.0), 12.0);
	SPECULAR_LIGHT += vec3(1.0, 0.95, 0.8) * sp * 0.05 * (0.4 + 0.9 * v_info.x) * lc;
}
