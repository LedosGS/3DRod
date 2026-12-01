extends Control

enum DockEdge { NONE, LEFT, RIGHT, TOP, BOTTOM }

const ZONE_SIZE := 32.0
const ZONE_COLOR := Color(0.26, 0.58, 0.95, 0.18)
const EDGE_COLOR := Color(0.36, 0.72, 1.0, 0.9)

var _drag_active := false
var _hovered_edge := DockEdge.NONE


func set_drag_state(dragging: bool, hovered_edge: int) -> void:
	if _drag_active == dragging and _hovered_edge == hovered_edge:
		return

	_drag_active = dragging
	_hovered_edge = hovered_edge
	queue_redraw()


func _draw() -> void:
	if not _drag_active or _hovered_edge == DockEdge.NONE:
		return

	var zone_rect: Rect2
	var edge_rect: Rect2
	match _hovered_edge:
		DockEdge.LEFT:
			zone_rect = Rect2(Vector2.ZERO, Vector2(ZONE_SIZE, size.y))
			edge_rect = Rect2(Vector2(ZONE_SIZE - 3.0, 0.0), Vector2(3.0, size.y))
		DockEdge.RIGHT:
			zone_rect = Rect2(Vector2(size.x - ZONE_SIZE, 0.0), Vector2(ZONE_SIZE, size.y))
			edge_rect = Rect2(Vector2(size.x - ZONE_SIZE, 0.0), Vector2(3.0, size.y))
		DockEdge.TOP:
			zone_rect = Rect2(Vector2.ZERO, Vector2(size.x, ZONE_SIZE))
			edge_rect = Rect2(Vector2(0.0, ZONE_SIZE - 3.0), Vector2(size.x, 3.0))
		DockEdge.BOTTOM:
			zone_rect = Rect2(Vector2(0.0, size.y - ZONE_SIZE), Vector2(size.x, ZONE_SIZE))
			edge_rect = Rect2(Vector2(0.0, size.y - ZONE_SIZE), Vector2(size.x, 3.0))
		_:
			return

	draw_rect(zone_rect, ZONE_COLOR, true)
	draw_rect(edge_rect, EDGE_COLOR, true)
