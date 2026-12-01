extends Camera3D

@export var orbit_sensitivity := 0.008
@export var zoom_factor := 0.12
@export var min_distance := 0.15
@export var max_distance := 100.0

var _target := Vector3.ZERO
var _distance := 8.0
var _yaw := 0.0
var _pitch := 0.35
var _dragging := false


func _ready() -> void:
	var offset := global_position - _target
	_distance = maxf(offset.length(), min_distance)
	if _distance > 0.0:
		_yaw = -atan2(offset.x, offset.z)
		_pitch = asin(clampf(offset.y / _distance, -1.0, 1.0))
	_apply_camera_transform()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_MIDDLE:
			_dragging = event.pressed
			Input.mouse_mode = (
				Input.MOUSE_MODE_CAPTURED if _dragging else Input.MOUSE_MODE_VISIBLE
			)
			get_viewport().set_input_as_handled()
			return

		if not event.pressed:
			return

		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_distance *= 1.0 - clampf(zoom_factor, 0.01, 0.8)
			_distance = maxf(_distance, min_distance)
			_apply_camera_transform()
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_distance *= 1.0 + clampf(zoom_factor, 0.01, 0.8)
			_distance = minf(_distance, max_distance)
			_apply_camera_transform()
			get_viewport().set_input_as_handled()

	elif event is InputEventMouseMotion and _dragging:
		_yaw -= event.relative.x * orbit_sensitivity
		_pitch += event.relative.y * orbit_sensitivity
		_pitch = clampf(_pitch, deg_to_rad(-85.0), deg_to_rad(85.0))
		_apply_camera_transform()
		get_viewport().set_input_as_handled()


func focus_on(model_root: Node3D) -> void:
	var bounds := _get_model_bounds(model_root)
	_target = bounds.get_center()
	_distance = clampf(maxf(bounds.size.length() * 1.35, 1.0), min_distance, max_distance)
	_apply_camera_transform()


func _get_model_bounds(model_root: Node3D) -> AABB:
	var mesh_nodes: Array[Node] = []
	if model_root is MeshInstance3D:
		mesh_nodes.append(model_root)
	mesh_nodes.append_array(model_root.find_children("*", "MeshInstance3D", true, false))

	var found_mesh := false
	var combined_bounds := AABB()
	for node in mesh_nodes:
		var mesh_instance := node as MeshInstance3D
		if mesh_instance == null or mesh_instance.mesh == null:
			continue

		var world_bounds := mesh_instance.global_transform * mesh_instance.get_aabb()
		if found_mesh:
			combined_bounds = combined_bounds.merge(world_bounds)
		else:
			combined_bounds = world_bounds
			found_mesh = true

	if found_mesh:
		return combined_bounds
	return AABB(model_root.global_position - Vector3.ONE * 0.5, Vector3.ONE)


func _apply_camera_transform() -> void:
	var cos_pitch := cos(_pitch)
	var direction := Vector3(
		cos_pitch * sin(_yaw),
		sin(_pitch),
		cos_pitch * cos(_yaw)
	)
	global_position = _target + direction * _distance
	look_at(_target, Vector3.UP)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT and _dragging:
		_dragging = false
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
