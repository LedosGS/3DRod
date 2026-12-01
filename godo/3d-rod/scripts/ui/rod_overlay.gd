extends Control

const RodData = preload("res://scripts/projects/rod_data.gd")
const NODE_COLOR := Color("dc6a13")
const DISTRIBUTED_COLOR := Color("b52c2c")
const ARROW_LENGTH := 22.0
const LABEL_SIZE := 17

var view_rect := Rect2()
var variable_mode := false
var variable_values: Dictionary = {}
var joints: Array[Vector2] = []
var rods: Array[Dictionary] = []
var points: Array[Dictionary] = []
var selected_node := -1
var hovered_node := -1
var label_font := SystemFont.new()
var label_rects: Array[Rect2] = []

func _ready() -> void:
	label_font.font_names = PackedStringArray(["Segoe UI", "Arial"])

func _draw() -> void:
	if joints.size() != rods.size() + 1 or joints.size() != points.size() or view_rect.size.x < 8.0:
		return
	for i in range(joints.size()):
		var joint := joints[i]
		if view_rect.has_point(joint):
			var color := Color("2866b4") if i == selected_node else Color("a0a9b2")
			if i == hovered_node:
				color = color.lerp(Color("3f7ccc"), 0.45) if i != selected_node else color.lightened(0.22)
			draw_circle(joint, 3.0, color, true, -1.0, true)

	var slots: Array[Vector2i] = []
	slots.resize(rods.size())
	slots.fill(Vector2i(-1, -1))
	for i in range(points.size()):
		var force := RodData.value(points[i], "node_force")
		if force == 0.0:
			continue
		# An outward force at either end keeps its tip on the endpoint.
		if i == 0 or (force > 0.0 and i < rods.size()):
			slots[i] = Vector2i(i, slots[i].y)
		else:
			slots[i - 1] = Vector2i(slots[i - 1].x, i)

	label_rects.clear()
	for i in range(rods.size()):
		_draw_section_loads(i, slots[i])

func _draw_section_loads(index: int, slots: Vector2i) -> void:
	var start := joints[index]
	var finish := joints[index + 1]
	if maxf(start.x, finish.x) < view_rect.position.x or minf(start.x, finish.x) > view_rect.end.x:
		return
	var axis := finish - start
	var span := axis.length()
	if span < 1.0:
		return
	var direction := axis / span
	var has_left := slots.x >= 0
	var has_right := slots.y >= 0
	var force := RodData.value(rods[index], "force")
	var reserve_ratio := 0.20 if force != 0.0 else 0.45
	var reserve := minf(ARROW_LENGTH + 3.0, span * reserve_ratio)
	var left_space := reserve if has_left else 0.0
	var right_space := reserve if has_right else 0.0
	if has_left:
		_draw_node_load(slots.x, start, direction, left_space)
	if has_right:
		_draw_node_load(slots.y, start + direction * (span - right_space), direction, right_space, true)
	if force == 0.0:
		return
	var available := span - left_space - right_space
	var count := clampi(floori(available / (ARROW_LENGTH + 8.0)), 3, 512)
	var step := available / count
	var length := minf(ARROW_LENGTH, step * 0.78)
	var sign_of_load := 1.0 if force > 0.0 else -1.0
	for i in range(count):
		var center := start + direction * (left_space + (float(i) + 0.5) * step)
		_draw_arrow(center, direction * sign_of_load, length, DISTRIBUTED_COLOR)
	var label_anchor := start + direction * (left_space + available / 2.0)
	_draw_caption(label_anchor, _force_caption(rods[index], "force", "Н/м"), DISTRIBUTED_COLOR)

func _draw_node_load(index: int, start: Vector2, axis: Vector2, space: float, at_right: bool = false) -> void:
	var force := RodData.value(points[index], "node_force")
	var length := minf(ARROW_LENGTH, space * 0.86)
	var center := start + axis * (space - length / 2.0 if at_right else length / 2.0)
	_draw_arrow(center, axis if force > 0.0 else -axis, length, NODE_COLOR)
	_draw_caption(center, _force_caption(points[index], "node_force", "Н"), NODE_COLOR)

func _draw_arrow(center: Vector2, direction: Vector2, length: float, color: Color) -> void:
	if length < 0.7:
		return
	var tail := center - direction * length / 2.0
	var tip := center + direction * length / 2.0
	var clip := view_rect.grow(-3.0)
	if not clip.has_point(tail) or not clip.has_point(tip):
		return
	var side := Vector2(-direction.y, direction.x)
	var head := tail + direction * (length * 0.64)
	var shaft_half := minf(2.0, length * 0.16)
	var head_half := minf(4.5, length * 0.34)
	var outline := PackedVector2Array([
		tail - side * shaft_half, head - side * shaft_half, head - side * head_half,
		tip, head + side * head_half, head + side * shaft_half, tail + side * shaft_half,
	])
	if length >= 12.0:
		outline = _round_corners(outline)
	draw_colored_polygon(outline, color)
	if length >= 4.0:
		outline.append(outline[0])
		draw_polyline(outline, Color("404040"), 0.9, true)

func _round_corners(corners: PackedVector2Array) -> PackedVector2Array:
	var outline := PackedVector2Array()
	for i in range(corners.size()):
		var point := corners[i]
		var start := point.lerp(corners[(i + corners.size() - 1) % corners.size()], 0.15)
		var finish := point.lerp(corners[(i + 1) % corners.size()], 0.15)
		outline.append(start)
		outline.append(start.lerp(point, 0.5).lerp(point.lerp(finish, 0.5), 0.5))
		outline.append(finish)
	return outline

func _draw_caption(anchor: Vector2, caption: String, color: Color) -> void:
	if not view_rect.has_point(anchor):
		return
	var metrics := label_font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1.0, LABEL_SIZE)
	if metrics.x > view_rect.size.x - 8.0:
		return
	var left := clampf(anchor.x - metrics.x / 2.0, view_rect.position.x + 4.0, maxf(view_rect.position.x + 4.0, view_rect.end.x - metrics.x - 4.0))
	var box := Rect2(Vector2(left, anchor.y - metrics.y - 9.0), metrics)
	while box.position.y >= view_rect.position.y:
		if not label_rects.any(func(other: Rect2) -> bool: return other.intersects(box)):
			label_rects.append(box.grow(2.0))
			var baseline := box.position + Vector2(0.0, label_font.get_ascent(LABEL_SIZE))
			draw_string_outline(label_font, baseline, caption, HORIZONTAL_ALIGNMENT_LEFT, -1.0, LABEL_SIZE, 3, Color.BLACK)
			draw_string(label_font, baseline, caption, HORIZONTAL_ALIGNMENT_LEFT, -1.0, LABEL_SIZE, color)
			return
		box.position.y -= metrics.y + 4.0

func _force_caption(record: Dictionary, key: String, unit: String) -> String:
	if variable_mode:
		var multiplier := absf(RodData.multiplier(record, key, variable_values[key]))
		var symbol: String = RodData.SYMBOLS[key]
		return symbol if multiplier == 1.0 else "%s × %s" % [String.num_scientific(multiplier), symbol]
	var value := absf(RodData.value(record, key))
	var exponent := floori(log(value) / log(10.0))
	var base := clampi(exponent, -308, 308)
	var digits := roundi(value / pow(10.0, base) * pow(10.0, base - exponent) * 1000.0)
	if digits >= 10000:
		digits = 1000
		exponent += 1
	var formatted := "%d,%03d" % [floori(float(digits) / 1000.0), digits % 1000]
	if exponent != 0:
		formatted += "e%d" % exponent
	return formatted + " " + unit
