extends PanelContainer

enum DockEdge { NONE, LEFT, RIGHT, TOP, BOTTOM }

const INITIAL_SIZE := Vector2(360.0, 280.0)
const MIN_SIZE := Vector2(260.0, 160.0)
const MIN_VISIBLE_SPACE := 64.0
const EDGE_HIT_SIZE := 6.0
const SNAP_ZONE_SIZE := 32.0
const HOVER_COLOR := Color(0.34, 0.72, 1.0, 0.95)

var _dock_edge := DockEdge.NONE
var _floating_size := INITIAL_SIZE
var _interaction := ""
var _hover_mode := ""
var _drag_offset := Vector2.ZERO

var _press_mouse_position := Vector2.ZERO
var _press_position := Vector2.ZERO
var _press_size := Vector2.ZERO

@onready var _snap_overlay: Node = get_node("../SnapZones")
@onready var _drag_handle: Control = get_node("MarginContainer/Content/Header/HeaderLayout/DragHandle")
@onready var _close_button: Button = get_node("MarginContainer/Content/Header/HeaderLayout/CloseButton")


func _ready() -> void:
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	size = INITIAL_SIZE
	var viewport_size := get_viewport_rect().size
	position = Vector2(
		maxf((viewport_size.x - size.x) * 0.5, 16.0),
		maxf((viewport_size.y - size.y) * 0.5, 16.0)
	)
	_floating_size = size
	_keep_floating_visible()
	var content := get_node("MarginContainer") as Control
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child in content.find_children("*", "Control", true, false):
		var child_control := child as Control
		if child_control != null and not (child_control is Button):
			child_control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_close_button.pressed.connect(_on_close_pressed)
	get_viewport().size_changed.connect(_on_viewport_resized)


func _input(event: InputEvent) -> void:
	var mouse_position := get_global_mouse_position()

	if event is InputEventMouseButton:
		if event.button_index != MOUSE_BUTTON_LEFT:
			return

		if event.pressed:
			if not get_global_rect().has_point(mouse_position):
				return

			var local_mouse := mouse_position - global_position
			var resize_mode := _get_resize_mode(local_mouse)
			if not resize_mode.is_empty():
				_begin_resize(resize_mode, mouse_position)
			elif _is_drag_handle_hit(mouse_position):
				_begin_move(mouse_position, local_mouse)
			else:
				return
			get_viewport().set_input_as_handled()
		elif not _interaction.is_empty():
			if _interaction == "move":
				_finish_move(mouse_position)
			_interaction = ""
			_update_hover(mouse_position)
			get_viewport().set_input_as_handled()

	elif event is InputEventMouseMotion:
		if _interaction == "move":
			position = mouse_position - _drag_offset
			_keep_floating_visible()
			_snap_overlay.call("set_drag_state", true, _get_snap_edge(mouse_position))
			get_viewport().set_input_as_handled()
		elif _interaction.begins_with("resize:"):
			_resize_window(mouse_position, _interaction.trim_prefix("resize:"))
			get_viewport().set_input_as_handled()
		else:
			_update_hover(mouse_position)


func _begin_move(mouse_position: Vector2, local_mouse: Vector2) -> void:
	if _dock_edge != DockEdge.NONE:
		_dock_edge = DockEdge.NONE
		size = _floating_size
		_drag_offset = Vector2(
			clampf(local_mouse.x, 0.0, size.x),
			clampf(local_mouse.y, 0.0, size.y)
		)
		position = mouse_position - _drag_offset
	else:
		_drag_offset = local_mouse

	_interaction = "move"
	_snap_overlay.call("set_drag_state", true, DockEdge.NONE)


func _begin_resize(resize_mode: String, mouse_position: Vector2) -> void:
	_interaction = "resize:" + resize_mode
	_press_mouse_position = mouse_position
	_press_position = position
	_press_size = size


func _finish_move(mouse_position: Vector2) -> void:
	var snap_edge := _get_snap_edge(mouse_position)
	_snap_overlay.call("set_drag_state", false, DockEdge.NONE)

	if snap_edge != DockEdge.NONE:
		_floating_size = size
		_dock_edge = snap_edge
		_apply_dock_geometry()
	else:
		_dock_edge = DockEdge.NONE
		_floating_size = size
		_keep_floating_visible()


func _resize_window(mouse_position: Vector2, resize_mode: String) -> void:
	if _dock_edge != DockEdge.NONE:
		_resize_docked_window(mouse_position - _press_mouse_position)
		return

	var viewport_size := get_viewport_rect().size
	var drag_delta := mouse_position - _press_mouse_position
	var left := _press_position.x
	var top := _press_position.y
	var right := _press_position.x + _press_size.x
	var bottom := _press_position.y + _press_size.y
	var min_width := minf(MIN_SIZE.x, viewport_size.x)
	var min_height := minf(MIN_SIZE.y, viewport_size.y)

	if resize_mode.contains("w"):
		left = clampf(_press_position.x + drag_delta.x, 0.0, right - min_width)
	if resize_mode.contains("e"):
		right = clampf(right + drag_delta.x, left + min_width, viewport_size.x)
	if resize_mode.contains("n"):
		top = clampf(_press_position.y + drag_delta.y, 0.0, bottom - min_height)
	if resize_mode.contains("s"):
		bottom = clampf(bottom + drag_delta.y, top + min_height, viewport_size.y)

	position = Vector2(left, top)
	size = Vector2(right - left, bottom - top)
	_floating_size = size


func _resize_docked_window(drag_delta: Vector2) -> void:
	var viewport_size := get_viewport_rect().size
	var min_width := minf(MIN_SIZE.x, viewport_size.x)
	var max_width := maxf(min_width, viewport_size.x - MIN_VISIBLE_SPACE)
	var min_height := minf(MIN_SIZE.y, viewport_size.y)
	var max_height := maxf(min_height, viewport_size.y - MIN_VISIBLE_SPACE)

	match _dock_edge:
		DockEdge.LEFT:
			_floating_size.x = clampf(_press_size.x + drag_delta.x, min_width, max_width)
		DockEdge.RIGHT:
			_floating_size.x = clampf(_press_size.x - drag_delta.x, min_width, max_width)
		DockEdge.TOP:
			_floating_size.y = clampf(_press_size.y + drag_delta.y, min_height, max_height)
		DockEdge.BOTTOM:
			_floating_size.y = clampf(_press_size.y - drag_delta.y, min_height, max_height)

	_apply_dock_geometry()


func _get_resize_mode(local_mouse: Vector2) -> String:
	var near_left := local_mouse.x <= EDGE_HIT_SIZE
	var near_right := local_mouse.x >= size.x - EDGE_HIT_SIZE
	var near_top := local_mouse.y <= EDGE_HIT_SIZE
	var near_bottom := local_mouse.y >= size.y - EDGE_HIT_SIZE

	match _dock_edge:
		DockEdge.LEFT:
			return "e" if near_right else ""
		DockEdge.RIGHT:
			return "w" if near_left else ""
		DockEdge.TOP:
			return "s" if near_bottom else ""
		DockEdge.BOTTOM:
			return "n" if near_top else ""

	if near_top and near_left:
		return "nw"
	if near_top and near_right:
		return "ne"
	if near_bottom and near_left:
		return "sw"
	if near_bottom and near_right:
		return "se"
	if near_left:
		return "w"
	if near_right:
		return "e"
	if near_top:
		return "n"
	if near_bottom:
		return "s"
	return ""


func _get_snap_edge(mouse_position: Vector2) -> int:
	var viewport_rect := get_viewport_rect()
	var distances := [
		{"edge": DockEdge.LEFT, "distance": mouse_position.x - viewport_rect.position.x},
		{"edge": DockEdge.RIGHT, "distance": viewport_rect.end.x - mouse_position.x},
		{"edge": DockEdge.TOP, "distance": mouse_position.y - viewport_rect.position.y},
		{"edge": DockEdge.BOTTOM, "distance": viewport_rect.end.y - mouse_position.y},
	]
	var closest_edge: int = DockEdge.NONE
	var closest_distance := SNAP_ZONE_SIZE + 1.0
	for candidate in distances:
		var distance: float = candidate["distance"]
		if distance >= 0.0 and distance < closest_distance:
			closest_distance = distance
			closest_edge = int(candidate["edge"])
	return closest_edge


func _update_hover(mouse_position: Vector2) -> void:
	var new_hover_mode := ""
	if get_global_rect().has_point(mouse_position):
		var local_mouse := mouse_position - global_position
		var resize_mode := _get_resize_mode(local_mouse)
		if not resize_mode.is_empty():
			new_hover_mode = "resize:" + resize_mode
		elif _is_drag_handle_hit(mouse_position):
			new_hover_mode = "move"

	if new_hover_mode == _hover_mode:
		return

	_hover_mode = new_hover_mode
	match _hover_mode:
		"move":
			mouse_default_cursor_shape = Control.CURSOR_MOVE
		"resize:n", "resize:s":
			mouse_default_cursor_shape = Control.CURSOR_VSIZE
		"resize:e", "resize:w":
			mouse_default_cursor_shape = Control.CURSOR_HSIZE
		"resize:nw", "resize:se":
			mouse_default_cursor_shape = Control.CURSOR_FDIAGSIZE
		"resize:ne", "resize:sw":
			mouse_default_cursor_shape = Control.CURSOR_BDIAGSIZE
		_:
			mouse_default_cursor_shape = Control.CURSOR_ARROW
	queue_redraw()


func _draw() -> void:
	if not _hover_mode.begins_with("resize:"):
		return

	var mode := _hover_mode.trim_prefix("resize:")
	if mode.contains("w"):
		draw_line(Vector2(1.0, 0.0), Vector2(1.0, size.y), HOVER_COLOR, 3.0)
	if mode.contains("e"):
		draw_line(Vector2(size.x - 1.0, 0.0), Vector2(size.x - 1.0, size.y), HOVER_COLOR, 3.0)
	if mode.contains("n"):
		draw_line(Vector2(0.0, 1.0), Vector2(size.x, 1.0), HOVER_COLOR, 3.0)
	if mode.contains("s"):
		draw_line(Vector2(0.0, size.y - 1.0), Vector2(size.x, size.y - 1.0), HOVER_COLOR, 3.0)


func _apply_dock_geometry() -> void:
	var viewport_size := get_viewport_rect().size
	var min_width := minf(MIN_SIZE.x, viewport_size.x)
	var min_height := minf(MIN_SIZE.y, viewport_size.y)
	var max_width := maxf(min_width, viewport_size.x - MIN_VISIBLE_SPACE)
	var max_height := maxf(min_height, viewport_size.y - MIN_VISIBLE_SPACE)
	var dock_width := clampf(_floating_size.x, min_width, max_width)
	var dock_height := clampf(_floating_size.y, min_height, max_height)

	match _dock_edge:
		DockEdge.LEFT:
			position = Vector2.ZERO
			size = Vector2(dock_width, viewport_size.y)
		DockEdge.RIGHT:
			position = Vector2(viewport_size.x - dock_width, 0.0)
			size = Vector2(dock_width, viewport_size.y)
		DockEdge.TOP:
			position = Vector2.ZERO
			size = Vector2(viewport_size.x, dock_height)
		DockEdge.BOTTOM:
			position = Vector2(0.0, viewport_size.y - dock_height)
			size = Vector2(viewport_size.x, dock_height)


func _keep_floating_visible() -> void:
	var viewport_size := get_viewport_rect().size
	size.x = minf(size.x, viewport_size.x)
	size.y = minf(size.y, viewport_size.y)
	_floating_size = size
	position.x = clampf(position.x, 0.0, maxf(0.0, viewport_size.x - size.x))
	position.y = clampf(position.y, 0.0, maxf(0.0, viewport_size.y - size.y))


func _is_drag_handle_hit(mouse_position: Vector2) -> bool:
	return _drag_handle.get_global_rect().has_point(mouse_position)


func _on_close_pressed() -> void:
	queue_free()


func _on_viewport_resized() -> void:
	if _dock_edge == DockEdge.NONE:
		_keep_floating_visible()
	else:
		_apply_dock_geometry()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_interaction = ""
		_snap_overlay.call("set_drag_state", false, DockEdge.NONE)
		_hover_mode = ""
		mouse_default_cursor_shape = Control.CURSOR_ARROW
		queue_redraw()
