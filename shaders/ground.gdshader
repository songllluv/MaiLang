shader_type spatial;
render_mode world_vertex_coords;

// 地表：山脊小路、山脊草带、麦田土壤、山脚外的田野与远山
#include "res://shaders/wind.gdshaderinc"

uniform sampler2D detail_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float debug_gust = 0.0;

varying vec3 v_wpos;
varying vec4 v_mask;  // r 麦田  g 小路  b 谷地田野  a 远山
varying float v_cs;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

vec3 valley_fields(vec2 p, float n_lo) {
	vec2 q = p / vec2(120.0, 64.0);
	float row = floor(q.y);
	float rw = 1.0 + hash12(vec2(row, 3.7)) * 1.6;
	float xx = q.x / rw + hash12(vec2(row, 9.1)) * 13.0;
	float colm = floor(xx);
	vec2 f = vec2(fract(xx), fract(q.y));
	float rnd = hash12(vec2(colm, row) + 0.5);
	vec3 c;
	if (rnd < 0.28) { c = vec3(0.13, 0.24, 0.07); }
	else if (rnd < 0.50) { c = vec3(0.27, 0.33, 0.11); }
	else if (rnd < 0.74) { c = vec3(0.50, 0.40, 0.16); }
	else if (rnd < 0.88) { c = vec3(0.22, 0.16, 0.10); }
	else { c = vec3(0.36, 0.40, 0.17); }
	c *= 0.85 + 0.3 * n_lo;
	float edge = min(min(f.x, 1.0 - f.x) * rw * 120.0, min(f.y, 1.0 - f.y) * 64.0);
	c = mix(vec3(0.10, 0.15, 0.06), c, smoothstep(0.8, 2.5, edge));
	float rows_dir = rnd > 0.5 ? p.x : p.y;
	c *= 1.0 + 0.025 * sin(rows_dir * 1.6);
	return c;
}

void vertex() {
	v_wpos = VERTEX;
	v_mask = COLOR;
}

void fragment() {
	vec2 p = v_wpos.xz;
	float n_lo = texture(detail_tex, p / 83.0).a;
	float n_mid = texture(detail_tex, p / 9.1).r;
	float n_hi = texture(detail_tex, p / 1.3).g;
	float n_cell = texture(detail_tex, p / 2.3).b;

	vec3 soil = mix(vec3(0.070, 0.052, 0.036), vec3(0.15, 0.115, 0.078), n_hi);
	soil = mix(soil, vec3(0.20, 0.16, 0.11), smoothstep(0.6, 0.9, n_cell) * 0.5);
	vec3 path = mix(vec3(0.19, 0.17, 0.12), vec3(0.35, 0.31, 0.225), n_mid);
	path = mix(path, vec3(0.14, 0.12, 0.09), smoothstep(0.55, 0.85, n_cell) * 0.55);
	vec3 grass = mix(vec3(0.085, 0.12, 0.045), vec3(0.19, 0.21, 0.085), n_mid);
	grass = mix(grass, vec3(0.30, 0.27, 0.13), smoothstep(0.40, 0.80, n_lo) * 0.6);
	grass *= 0.85 + 0.3 * n_hi;

	vec3 col = grass;
	if (v_mask.b > 0.001) {
		col = mix(col, valley_fields(p, n_lo), v_mask.b);
	}
	if (v_mask.a > 0.001) {
		vec3 forest = mix(vec3(0.055, 0.10, 0.045), vec3(0.11, 0.17, 0.075), n_lo);
		col = mix(col, forest, v_mask.a);
	}
	col = mix(col, soil, v_mask.r);
	col = mix(col, path, v_mask.g);
	if (debug_gust > 0.5) {
		col = vec3(gust_cached(p));
	}
	ALBEDO = albedo_out(col);
	ROUGHNESS = 0.95;
	SPECULAR = 0.08;
	v_cs = cloud_shadow(v_wpos);
}

void light() {
	float ndl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	DIFFUSE_LIGHT += ALBEDO * ndl * LIGHT_COLOR / PI * ATTENUATION * v_cs;
}
