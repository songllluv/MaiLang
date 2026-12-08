shader_type spatial;
render_mode world_vertex_coords, cull_back;

// 中远景麦田"冠层壳"：在近景几何淡出后升起，用程序化纹理表现密集的麦穗层
#include "res://shaders/wind.gdshaderinc"

uniform sampler2D canopy_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_tex : filter_linear_mipmap, repeat_enable;
uniform float shell_height = 0.78;
uniform float fade_start = 8.0;
uniform float fade_end = 15.0;
uniform float debug_gust = 0.0;
uniform int wheat_debug_mode = 0; // 0 正常；1 保留风动；2 跳过风动
// 青麦与成熟两套配色，由全局 g_ripe 在两者之间过渡
uniform vec3 col_ear_ripe : source_color = vec3(0.86, 0.70, 0.36);
uniform vec3 col_ear_green : source_color = vec3(0.34, 0.62, 0.30);
uniform vec3 col_ear_green2 : source_color = vec3(0.47, 0.69, 0.33);
uniform vec3 col_leaf : source_color = vec3(0.26, 0.52, 0.26);
uniform vec3 col_leaf_green2 : source_color = vec3(0.36, 0.59, 0.29);
uniform vec3 col_leaf_dry : source_color = vec3(0.79, 0.71, 0.41);
uniform vec3 col_gust : source_color = vec3(0.94, 0.86, 0.58);
uniform vec3 col_gust_green : source_color = vec3(0.64, 0.86, 0.56);

varying vec3 v_wpos;
varying vec3 v_tn;
varying vec4 v_info;  // x 阵风  y 淡入系数  z/w 预留
varying float v_cs;
varying float v_sh;

void vertex() {
	float dist = length(VERTEX - CAMERA_POSITION_WORLD);
	float f = smoothstep(fade_start, fade_end, dist) * COLOR.r;
	// varying 只能在 vertex 阶段写入；诊断模式下提前给光照项赋默认值。
	v_cs = 1.0;
	v_sh = 1.0;
	if (wheat_debug_mode == 2) {
		// 保留冠层壳的抬升与淡入轮廓，只跳过风场采样和顶点风动。
		VERTEX.y += shell_height * f;
		v_tn = NORMAL;
		v_wpos = VERTEX;
		v_info = vec4(0.0, f, 0.0, 0.0);
		return;
	}
	float g = gust_cached(VERTEX.xz);
	VERTEX.y += shell_height * f * (1.0 - 0.18 * g);
	VERTEX.xz += g_wind_dir * (0.24 * g * f);
	// 压弯后的冠层上表面朝向上风方向
	NORMAL = normalize(NORMAL - vec3(g_wind_dir.x, 0.0, g_wind_dir.y) * (0.55 * g * f));
	v_tn = NORMAL;
	v_wpos = VERTEX;
	v_info = vec4(g, f, 0.0, 0.0);
}

void fragment() {
	float f = v_info.y;
	if (f < 0.04) {
		discard;
	}
	if (wheat_debug_mode > 0) {
		// 跳过冠层纹理、细节纹理、遮挡估算和云影采样。
		ALBEDO = vec3(0.72, 0.76, 0.68);
		ROUGHNESS = 1.0;
		SPECULAR = 0.0;
		NORMAL = normalize((VIEW_MATRIX * vec4(vec3(0.0, 1.0, 0.0), 0.0)).xyz);
		AO = 1.0;
		return;
	}
	vec2 p = v_wpos.xz;
	float g = clamp(v_info.x, 0.0, 1.2);
	vec2 uv = (p - g_wind_dir * (0.22 * g)) / 2.2;
	float e = 1.5 / 256.0;
	vec4 c0 = texture(canopy_tex, uv);
	float hx = texture(canopy_tex, uv + vec2(e, 0.0)).r;
	float hz = texture(canopy_tex, uv + vec2(0.0, e)).r;
	float hgt = c0.r;

	// 朝太阳方向取样，估计麦穗之间的相互遮挡
	vec2 sdir = normalize(g_sun_dir.xz + vec2(1e-4, 0.0));
	float hs = texture(canopy_tex, uv + sdir * (0.07)).r;
	v_sh = 1.0 - 0.75 * smoothstep(0.0, 0.35, hs - hgt - 0.05);

	float patch = texture(detail_tex, p / 120.0).r;
	float patch2 = texture(detail_tex, p / 31.0 + 0.37).g;
	float ripe_raw = 0.62 + (patch - 0.5) * 1.5 + (patch2 - 0.5) * 0.6 + (c0.g - 0.5) * 0.45;
	// 成熟度越高，片与片之间的差异越小：金黄一端基本全黄
	float ripe = clamp(g_ripe * (1.0 + (ripe_raw - 0.62) * mix(1.6, 0.6, g_ripe)), 0.0, 1.0);
	// 青麦阶段的斑驳：深浅、黄绿不一的片
	float mott = clamp(0.5 + (patch - 0.5) * 1.3 + (patch2 - 0.5) * 0.7 + (c0.g - 0.5) * 0.5, 0.0, 1.0);
	vec3 c_ear = mix(mix(to_lin(col_ear_green), to_lin(col_ear_green2), mott), to_lin(col_ear_ripe), ripe) * (0.85 + 0.3 * c0.b);
	vec3 c_leaf = mix(mix(to_lin(col_leaf), to_lin(col_leaf_green2), mott), to_lin(col_leaf_dry), ripe);
	vec3 col = mix(c_leaf * 0.78, c_ear, smoothstep(0.2, 0.7, hgt));
	col *= mix(0.45, 1.0, smoothstep(0.05, 0.75, hgt));
	float lum = dot(col, vec3(0.5, 0.4, 0.1)) * 2.0;
	// 平静处麦穗直立、互相遮挡，偏暗；被风压弯处露出较浅的叶背与茎秆
	col *= mix(0.84, 1.0, smoothstep(0.0, 0.55, g));
	col = mix(col, mix(to_lin(col_gust_green), to_lin(col_gust), ripe) * (0.55 + 0.45 * lum), clamp(g, 0.0, 1.0) * 0.34);
	if (debug_gust > 0.5) {
		col = vec3(g);
	}

	ALBEDO = albedo_out(col);
	// 麦穗层是粗糙的漫反射面：几乎不反光
	ROUGHNESS = 0.92;
	SPECULAR = 0.05;
	vec3 wn = normalize(v_tn + vec3((hgt - hx) * 5.0, 0.0, (hgt - hz) * 5.0));
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	AO = mix(0.45, 1.0, smoothstep(0.0, 0.7, hgt));
	v_cs = cloud_shadow(v_wpos);
}

void light() {
	if (wheat_debug_mode > 0) {
		DIFFUSE_LIGHT = ALBEDO * LIGHT_COLOR * ATTENUATION;
		SPECULAR_LIGHT = vec3(0.0);
		return;
	}
	float ndl = dot(NORMAL, LIGHT);
	float diff = clamp(ndl * 0.8 + 0.2, 0.0, 1.0);
	vec3 lc = LIGHT_COLOR / PI * ATTENUATION * v_cs * v_sh;
	DIFFUSE_LIGHT += ALBEDO * diff * lc;
	float g = clamp(v_info.x, 0.0, 1.0);
	// 逆光时麦叶略有透光（很弱）
	float back = pow(clamp(dot(VIEW, -LIGHT), 0.0, 1.0), 2.0);
	DIFFUSE_LIGHT += ALBEDO * vec3(1.05, 1.0, 0.8) * back * (0.06 + 0.12 * g) * lc;
	// 只有极弱的宽高光：麦浪的明暗来自漫反射与遮挡，不是反光
	vec3 hv = normalize(VIEW + LIGHT);
	float sp = pow(max(dot(NORMAL, hv), 0.0), 8.0);
	SPECULAR_LIGHT += vec3(1.0, 0.93, 0.78) * sp * (0.012 + 0.04 * g) * lc;
}
