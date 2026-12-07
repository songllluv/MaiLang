// ===== 共享风场：阵风带（麦浪）与云影 =====
#include "res://shaders/cloud.gdshaderinc"

global uniform float g_wind_time;      // 风的"相位时间"（秒）
// g_wind_dir（风吹去的方向 xz）定义在 cloud.gdshaderinc
global uniform float g_wind_strength;  // 风力 0..1.5
global uniform float g_wind_gear;    // 麦浪密度：波长与起落速度同步收紧（1 = 原始，越大越密越快）
global uniform float g_wind_recover;   // 麦秆回弹：只加快过峰后回到直立的速度（1 = 原始，越大弹得越快）
global uniform vec3 g_sun_dir;         // 指向太阳
global uniform float g_ripe;           // 麦子成熟度：0 = 青麦  1 = 金黄
// Compatibility 渲染器把 ALBEDO 当作 sRGB（source_color 颜色也不预先转线性），Forward+ 则一律用线性值。
// g_out_srgb 在 Compatibility 下为 1：to_lin() 把颜色统一到线性空间计算，albedo_out() 再以 sRGB 输出。
global uniform float g_out_srgb;
vec3 srgb_decode(vec3 c) {
	c = max(c, vec3(0.0));
	return mix(pow((c + vec3(0.055)) / 1.055, vec3(2.4)), c / 12.92, lessThan(c, vec3(0.04045)));
}
vec3 srgb_encode(vec3 c) {
	c = max(c, vec3(0.0));
	return mix(1.055 * pow(c, vec3(1.0 / 2.4)) - vec3(0.055), c * 12.92, lessThan(c, vec3(0.0031308)));
}
vec3 to_lin(vec3 c) {
	return mix(c, srgb_decode(c), g_out_srgb);
}
vec3 albedo_out(vec3 c) {
	return mix(c, srgb_encode(c), g_out_srgb);
}

uniform sampler2D wind_tex : filter_linear_mipmap, repeat_enable;

// 双缓冲风场缓存：低频更新，高频时间插值。
uniform sampler2D wind_cache_prev : filter_linear, repeat_disable;
uniform sampler2D wind_cache_curr : filter_linear, repeat_disable;
uniform vec2 wind_cache_origin = vec2(-360.0);
uniform float wind_cache_size = 720.0;
uniform float wind_cache_blend = 1.0;

float gust_cached(vec2 p) {
	vec2 uv = (p - wind_cache_origin) / wind_cache_size;
	float a = textureLod(wind_cache_prev, uv, 0.0).r;
	float b = textureLod(wind_cache_curr, uv, 0.0).r;
	return mix(a, b, wind_cache_blend) * 1.5;
}

const float GUST_SPEED = 7.0; // 阵风前沿移动速度 m/s

// 一组滚动波列：前沿陡、后坡缓的周期性阵风。
// g_wind_gear 只压缩波长（等价于把整段节奏按 gear 倍加速）：
// 浪与浪更密，麦子倒下与回弹都更快，波形形状本身不变。
float gust_train(vec2 p, vec2 d, float t, float lambda, float speed, float warp) {
	float gear = max(g_wind_gear, 0.2);
	float rec = max(g_wind_recover, 0.2);
	vec2 q = p - d * (t * speed);
	float s = fract(dot(q, d) * gear / lambda + warp);
	// 阵风前沿（下风一侧）陡：麦子被突然压倒；随后回弹，再是一段平静期。
	// rec 只收窄越过峰值之后的部分（提高幂次、缩短回弹段），倒下节奏不受影响。
	float f = min(0.57 + 0.07 / rec, 0.9);
	return pow(smoothstep(0.0, 0.57, s), 1.2 * rec) * (1.0 - smoothstep(0.57, f, s));
}

// 返回 0..1.5 的阵风强度：>0 表示麦子被压弯
float gust_field(vec2 p) {
	vec2 wd = g_wind_dir;
	vec2 wp = vec2(-wd.y, wd.x);
	float t = g_wind_time;
	// 低频扭曲：波峰线弯曲、间距不均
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

	// 次级细波纹：夹在大阵风带之间的小起伏
	vec2 d3 = normalize(wd + wp * 0.42);
	float c3 = gust_train(p, d3, t, 11.0, GUST_SPEED * 0.85, w.x * 2.2 + w.y * 1.3 + 0.61);
	float a3 = smoothstep(0.3, 0.7, textureLod(wind_tex, p / 90.0 + 0.21, 0.0).b);

	float turb = textureLod(wind_tex, (p - wd * (t * GUST_SPEED * 0.9)) / 37.0, 0.0).a;
	float g = c1 * a1 * 0.95 + c2 * a2 * 0.7 + c3 * a3 * 0.36 + (turb - 0.5) * 0.35 + 0.06;
	float variable_wind = clamp(smoothstep(0.08, 0.85, g) * g_wind_strength, 0.0, 1.5);
	// 保留 12% 的基础风，阵风仍在其上自然起伏；总风力为 0 时保持静风。
	return max(variable_wind, 0.12 * g_wind_strength);
}

// 云影：沿太阳方向把地面点投到云层
float cloud_shadow(vec3 wpos) {
	float t = (CLOUD_ALT - wpos.y) / max(g_sun_dir.y, 0.08);
	vec2 cp = wpos.xz + g_sun_dir.xz * t + g_wind_dir * (g_cloud.z * CLOUD_SPEED);
	float d = cloud_density(cp);
	return 1.0 - g_cloud.y * smoothstep(g_cloud.x - 0.02, g_cloud.x + 0.2, d);
}
