shader_type canvas_item;
render_mode unshaded;

// 低分辨率风场缓存：每次只在设定的模拟步长到达时渲染一次。
uniform sampler2D wind_tex : filter_linear, repeat_enable;
uniform vec2 wind_dir = vec2(0.5, -0.866);
uniform float wind_strength = 1.5;
uniform float wind_gear = 1.8;
uniform float wind_recover = 2.0;
uniform float cache_time = 0.0;
uniform vec2 cache_origin = vec2(-360.0);
uniform float cache_world_size = 720.0;

const float GUST_SPEED = 7.0;

float gust_train(vec2 p, vec2 d, float t, float lambda, float speed, float warp) {
	float gear = max(wind_gear, 0.2);
	float rec = max(wind_recover, 0.2);
	vec2 q = p - d * (t * speed);
	float s = fract(dot(q, d) * gear / lambda + warp);
	float f = min(0.57 + 0.07 / rec, 0.9);
	return pow(smoothstep(0.0, 0.57, s), 1.2 * rec) * (1.0 - smoothstep(0.57, f, s));
}

float gust_field(vec2 p) {
	vec2 wd = wind_dir;
	vec2 wp = vec2(-wd.y, wd.x);
	float t = cache_time;
	vec2 w = textureLod(wind_tex, p / 520.0, 0.0).gb - 0.5;

	vec2 d1 = normalize(wd + wp * 0.16);
	vec2 q1 = p - d1 * (t * GUST_SPEED);
	float c1 = gust_train(p, d1, t, 27.0, GUST_SPEED, w.x * 1.1 + w.y * 0.4);
	float e1 = textureLod(wind_tex, vec2(dot(q1, d1) / 420.0, dot(q1, wp) / 520.0), 0.0).r;
	float a1 = smoothstep(0.25, 0.62, e1);

	vec2 d2 = normalize(wd - wp * 0.22);
	vec2 q2 = p - d2 * (t * GUST_SPEED * 1.13);
	float c2 = gust_train(p, d2, t, 43.0, GUST_SPEED * 1.13, w.y * 1.4 - w.x * 0.5 + 0.37);
	float e2 = textureLod(wind_tex, vec2(dot(q2, d2) / 500.0, dot(q2, wp) / 600.0) + 0.43, 0.0).a;
	float a2 = smoothstep(0.28, 0.64, e2);

	vec2 d3 = normalize(wd + wp * 0.42);
	float c3 = gust_train(p, d3, t, 11.0, GUST_SPEED * 0.85, w.x * 2.2 + w.y * 1.3 + 0.61);
	float a3 = smoothstep(0.3, 0.7, textureLod(wind_tex, p / 90.0 + 0.21, 0.0).b);

	vec2 tq = p - wd * (t * GUST_SPEED * 0.9);
	float turb = textureLod(wind_tex, tq / 37.0, 0.0).a;
	float g = c1 * a1 * 0.95 + c2 * a2 * 0.7 + c3 * a3 * 0.36 + (turb - 0.5) * 0.35 + 0.06;
	float variable_wind = clamp(smoothstep(0.08, 0.85, g) * wind_strength, 0.0, 1.5);
	return max(variable_wind, 0.12 * wind_strength);
}

void fragment() {
	vec2 world_pos = cache_origin + UV * cache_world_size;
	float gust = gust_field(world_pos);
	COLOR = vec4(gust / 1.5, 0.0, 0.0, 1.0);
}
