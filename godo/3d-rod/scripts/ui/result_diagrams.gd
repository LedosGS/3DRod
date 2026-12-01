extends Control

const Processor = preload("res://scripts/workspace/processor.gd")
const RodData = preload("res://scripts/projects/rod_data.gd")
const KEYS := ["n", "stress", "u"]
const TITLES := ["|N(x)|, Н", "σ(x), Па", "u(x), м"]
const COLORS := [Color("bc4242"), Color("8d55b0"), Color("2879b0")]
const SAMPLE_STEPS := 32
const HATCH_STEP := 8.0

var joints: Array[Vector2] = []
var chart_rect := Rect2()
var reveal := 0.0:
	set(value):
		reveal = value
		queue_redraw()
var profiles: Array[Array] = [[], [], []]
var maxima := PackedFloat64Array([0.0, 0.0, 0.0])
var font := ThemeDB.fallback_font

func load_results(rods: Array, displacement: PackedFloat64Array) -> void:
	for chart in range(KEYS.size()):
		profiles[chart].clear()
		maxima[chart] = 0.0
	for i in range(rods.size()):
		var length := RodData.value(rods[i], "length")
		var positions := PackedFloat64Array()
		for j in range(SAMPLE_STEPS + 1):
			positions.append(length * j / SAMPLE_STEPS)
		# Include the exact extremum of u, where N(x) = EA du/dx = 0.
		var q := RodData.value(rods[i], "force")
		if q != 0.0:
			var n_left: float = Processor.sample(rods[i], displacement[i], displacement[i + 1], 0.0).n
			var turning_point := n_left / q
			if turning_point > 0.0 and turning_point < length and turning_point not in positions:
				positions.append(turning_point)
				positions.sort()
		# Keep the unscaled ordinates in double precision until drawing.
		var values := [PackedFloat64Array(), PackedFloat64Array(), PackedFloat64Array()]
		for x in positions:
			var sample := Processor.sample(rods[i], displacement[i], displacement[i + 1], x)
			for chart in range(KEYS.size()):
				var value: float = absf(sample.n) if chart == 0 else sample[KEYS[chart]]
				values[chart].append(value)
				maxima[chart] = maxf(maxima[chart], absf(value))
		for chart in range(KEYS.size()):
			profiles[chart].append({"positions": positions, "length": length, "values": values[chart]})
	queue_redraw()

func _draw() -> void:
	if profiles[0].is_empty() or joints.size() != profiles[0].size() + 1 or chart_rect.size.y < 60.0:
		return
	var left := maxf(chart_rect.position.x, joints[0].x)
	var right := minf(chart_rect.end.x, joints[-1].x)
	if right <= left:
		return
	var height := chart_rect.size.y / KEYS.size()
	for chart in range(KEYS.size()):
		var progress := clampf(reveal * KEYS.size() - chart, 0.0, 1.0)
		if progress <= 0.0:
			break
		var top := chart_rect.position.y + chart * height
		var axis := Vector2(0.0, top + height * 0.50).y
		var amplitude := height * 0.31
		var edge := lerpf(left, right, smoothstep(0.0, 1.0, progress))
		var color: Color = COLORS[chart]
		draw_string(font, Vector2(chart_rect.position.x + 4.0, top + 14.0), TITLES[chart], HORIZONTAL_ALIGNMENT_LEFT, -1, 14, color)
		for i in range(profiles[chart].size()):
			if joints[i + 1].x <= left or joints[i].x >= edge:
				continue
			_draw_section(chart, i, axis, amplitude, left, edge, color)
		draw_line(Vector2(left, axis), Vector2(edge, axis), Color("7c8996"), 1.0)
		draw_string(font, Vector2(chart_rect.position.x + 4.0, top + height - 3.0), "Масштаб: %s%s" % ["" if chart == 0 else "±", _format_number(maxima[chart])], HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("596b7c"))

func _draw_section(chart: int, index: int, axis: float, amplitude: float, clip_left: float, clip_right: float, color: Color) -> void:
	var profile: Dictionary = profiles[chart][index]
	var positions: PackedFloat64Array = profile.positions
	var values: PackedFloat64Array = profile.values
	var left := joints[index].x
	var right := joints[index + 1].x
	var maximum := maxima[chart]
	var fill := Color("f0f1f3").lerp(color, 0.20)
	var hatch := fill.lerp(color, 0.38)
	var previous := Vector2.ZERO
	for j in range(positions.size()):
		var y := axis - (values[j] / maximum * amplitude if maximum > 0.0 else 0.0)
		var point := Vector2(lerpf(left, right, positions[j] / float(profile.length)), y)
		if j > 0 and point.x > previous.x and point.x > clip_left and previous.x < clip_right:
			var a := previous.lerp(point, clampf((clip_left - previous.x) / (point.x - previous.x), 0.0, 1.0))
			var b := previous.lerp(point, clampf((clip_right - previous.x) / (point.x - previous.x), 0.0, 1.0))
			if (a.y < axis and b.y > axis) or (a.y > axis and b.y < axis):
				var crossing := a.lerp(b, (axis - a.y) / (b.y - a.y))
				crossing.y = axis
				_draw_fill(a, crossing, axis, fill)
				_draw_fill(crossing, b, axis, fill)
			else:
				_draw_fill(a, b, axis, fill)
			var hatch_x := ceilf(a.x / HATCH_STEP) * HATCH_STEP
			while hatch_x < b.x:
				var hatch_y := lerpf(a.y, b.y, (hatch_x - a.x) / (b.x - a.x))
				draw_line(Vector2(hatch_x, hatch_y), Vector2(hatch_x, axis), hatch, 1.0)
				hatch_x += HATCH_STEP
			draw_line(a, b, color, 2.0, true)
		previous = point
	if left >= clip_left and left < clip_right:
		draw_string(font, Vector2(left + 2.0, axis + 14.0), "0", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("596b7c"))
	if right >= clip_left and right <= clip_right and right - left >= 40.0:
		draw_string(font, Vector2(right - 25.0, axis + 14.0), "L%d" % (index + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("596b7c"))

func _draw_fill(a: Vector2, b: Vector2, axis: float, color: Color) -> void:
	if b.x - a.x < 0.01:
		return
	var base_a := Vector2(a.x, axis)
	var base_b := Vector2(b.x, axis)
	var colors := PackedColorArray([color, color, color])
	if absf(b.y - axis) >= 0.01:
		draw_primitive(PackedVector2Array([a, b, base_b]), colors, PackedVector2Array())
	if absf(a.y - axis) >= 0.01:
		draw_primitive(PackedVector2Array([a, base_b, base_a]), colors, PackedVector2Array())

func _format_number(value: float) -> String:
	var parts := String.num_scientific(value).split("e")
	if parts.size() == 2:
		return String.num(float(parts[0]), 4) + "e" + parts[1]
	return String.num(value, 4)

