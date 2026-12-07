shader_type spatial;
render_mode cull_disabled, world_vertex_coords;

// 山脊小路两旁的野草
#include "res://shaders/wind.gdshaderinc"

uniform sampler2D detail_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 col_base : source_color = vec3(0.30, 0.36, 0.16);
uniform vec3 col_tip : source_color = vec3(0.62, 0.64, 0.30);
uniform vec3 col_dry : source_color = vec3(0.80, 0.72, 0.42);

varying vec3 v_wpos;
varying vec4 v_info;  // x 阵风  y 高度比例  z 随机  w 干枯程度
varying float v_cs;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	float h = UV.x;
	float rnd = UV.y;
	float t = g_wind_time;
	float g = gust_cached(origin.xz);
	float osc = sin(t * (7.0 + rnd * 5.0) + rnd * 30.0 + INSTANCE_CUSTOM.x * 20.0);
	vec2 bend = g_wind_dir * (0.10 + g * 0.9 + osc * (0.05 + 0.16 * g));
	float amt = h * h;
	VERTEX.xz += bend * amt * 0.42;
	VERTEX.y -= dot(bend, bend) * amt * 0.16;
	NORMAL = normalize(NORMAL + vec3(bend.x, 0.0, bend.y) * 0.6);
	v_wpos = VERTEX;
	float dry = textureLod(detail_tex, origin.xz / 7.0, 0.0).r;
	v_info = vec4(g, h, rnd, dry);
}

void fragment() {
	float h = v_info.y;
	float dry = clamp(v_info.w * 1.4 - 0.25 + (v_info.z - 0.5) * 0.5, 0.0, 1.0);
	vec3 tip = mix(to_lin(col_tip), to_lin(col_dry), dry);
	vec3 col = mix(to_lin(col_base), tip, smoothstep(0.0, 0.9, h));
	ALBEDO = albedo_out(col);
	ROUGHNESS = 0.7;
	SPECULAR = 0.25;
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(mix(NORMAL, vec3(0.0, 1.0, 0.0), 0.5)), 0.0)).xyz);
	AO = mix(0.35, 1.0, smoothstep(0.0, 0.7, h));
	v_cs = cloud_shadow(v_wpos);
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	float wrap = clamp(ndl * 0.6 + 0.4, 0.0, 1.0);
	vec3 lc = LIGHT_COLOR / PI * ATTENUATION * v_cs * mix(0.35, 1.0, smoothstep(0.0, 0.8, v_info.y));
	DIFFUSE_LIGHT += ALBEDO * wrap * lc;
	float back = pow(clamp(dot(VIEW, -LIGHT), 0.0, 1.0), 2.5);
	DIFFUSE_LIGHT += ALBEDO * vec3(1.1, 1.05, 0.7) * back * 0.6 * lc;
}
