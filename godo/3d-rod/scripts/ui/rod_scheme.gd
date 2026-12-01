extends Control

var line_start := Vector2.ZERO
var line_end := Vector2.ZERO
var connectors := PackedVector2Array()

func _draw() -> void:
	draw_line(line_start, line_end, Color.html("737373"), 2.0, true)
	for i in range(0, connectors.size(), 2):
		draw_line(connectors[i], connectors[i + 1], Color.html("737373"), 1.0, true)
