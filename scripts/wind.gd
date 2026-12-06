extends RefCounted
## 风场的 CPU 端副本：与 shaders/wind.gdshaderinc 的 gust_field() 保持一致，
## 用于让风声、人物的红领巾随镜头处的阵风同步起伏。

var size := 256
var data := PackedByteArray()

func setup(tex: Texture2D) -> void:
	var img := tex.get_image()
	size = img.get_width()
	data = img.get_data()

func _sample(u: float, v: float, ch: int) -> float:
	u -= floor(u)
	v -= floor(v)
	var fx := u * float(size) - 0.5
	var fy := v * float(size) - 0.5
	var x0 := int(floor(fx))
	var y0 := int(floor(fy))
	var tx := fx - float(x0)
	var ty := fy - float(y0)
	var x1 := posmod(x0 + 1, size)
	var y1 := posmod(y0 + 1, size)
	x0 = posmod(x0, size)
	y0 = posmod(y0, size)
	var a := float(data[(y0 * size + x0) * 4 + ch]) / 255.0
	var b := float(data[(y0 * size + x1) * 4 + ch]) / 255.0
	var c := float(data[(y1 * size + x0) * 4 + ch]) / 255.0
	var d := float(data[(y1 * size + x1) * 4 + ch]) / 255.0
	return lerpf(lerpf(a, b, tx), lerpf(c, d, tx), ty)

func _train(p: Vector2, d: Vector2, t: float, lambda: float, speed: float, warp: float, gear: float, rec: float) -> float:
	var g := maxf(gear, 0.2)
	var k := maxf(rec, 0.2)
	var q := p - d * (t * speed)
	var s := fposmod(q.dot(d) * g / lambda + warp, 1.0)
	var f := minf(0.57 + 0.07 / k, 0.9)
	return pow(smoothstep(0.0, 0.57, s), 1.2 * k) * (1.0 - smoothstep(0.57, f, s))

func gust(p: Vector2, t: float, wd: Vector2, strength: float, gear: float = 1.8, rec: float = 2.0) -> float:
	var wp := Vector2(-wd.y, wd.x)
	var w := Vector2(_sample(p.x / 520.0, p.y / 520.0, 1), _sample(p.x / 520.0, p.y / 520.0, 0)) - Vector2(0.5, 0.5)
	var d1 := (wd + wp * 0.16).normalized()
	var q1 := p - d1 * (t * 7.0)
	var c1 := _train(p, d1, t, 27.0, 7.0, w.x * 1.1 + w.y * 0.4, gear, rec)
	var e1 := _sample(q1.dot(d1) / 420.0, q1.dot(wp) / 520.0, 0)
	var a1 := smoothstep(0.25, 0.62, e1)
	var d2 := (wd - wp * 0.22).normalized()
	var q2 := p - d2 * (t * 7.0 * 1.13)
	var c2 := _train(p, d2, t, 43.0, 7.0 * 1.13, w.y * 1.4 - w.x * 0.5 + 0.37, gear, rec)
	var e2 := _sample(q2.dot(d2) / 500.0 + 0.43, q2.dot(wp) / 600.0 + 0.43, 3)
	var a2 := smoothstep(0.28, 0.64, e2)
	var d3 := (wd + wp * 0.42).normalized()
	var c3 := _train(p, d3, t, 11.0, 7.0 * 0.85, w.x * 2.2 + w.y * 1.3 + 0.61, gear, rec)
	var a3 := smoothstep(0.3, 0.7, _sample(p.x / 90.0 + 0.21, p.y / 90.0 + 0.21, 2))
	var tq := p - wd * (t * 7.0 * 0.9)
	var turb := _sample(tq.x / 37.0, tq.y / 37.0, 3)
	var g := c1 * a1 * 0.95 + c2 * a2 * 0.7 + c3 * a3 * 0.36 + (turb - 0.5) * 0.35 + 0.06
	var variable_wind := clampf(smoothstep(0.08, 0.85, g) * strength, 0.0, 1.5)\n\t# 与 GPU Shader 一致：保留 12% 的基础风，风力归零时不残留风。\n\treturn maxf(variable_wind, 0.12 * strength)
