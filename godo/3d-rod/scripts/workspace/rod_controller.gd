extends RefCounted

const Config = preload("res://scripts/workspace/constants.gd")
const RodData = Config.RodData
const NO_TARGET := Vector2i(-1, -1)
const SECTION_TARGET := 0
const NODE_TARGET := 1
const HOVER_DELAY_MS := 1000

var w: Variant
var physical_edges := PackedFloat64Array()
var view_edges := PackedFloat64Array()
var view_length := 0.0
var model_unit := 1.0
var section_meshes: Array[MeshInstance3D] = []
var profiles: Array[Vector2] = []
var cross_sections: Array[Dictionary] = []
var support_meshes: Dictionary = {}
var max_profile := Vector2.ZERO
var camera_angles := Vector2.ZERO
var rotating := false
var section_material := StandardMaterial3D.new()
var selected_material := StandardMaterial3D.new()
var hovered_section_material: StandardMaterial3D
var hovered_selected_material: StandardMaterial3D
var support_material := StandardMaterial3D.new()
var hovered_support_material: StandardMaterial3D
var guide_mesh := ImmediateMesh.new()
var guide_lines: MeshInstance3D
var guide_material := StandardMaterial3D.new()
var hover_target := NO_TARGET
var hover_pointer := Vector2.ZERO
var hover_started := 0
var hover_dirty := true
var hover_popup: PanelContainer
var hover_label: Label
var box_mesh := BoxMesh.new()
var prism_mesh := PrismMesh.new()
var circle_mesh := CylinderMesh.new()

func _init(workspace: Node) -> void:
	w = workspace
	section_material.albedo_color = Color(0.68, 0.73, 0.79)
	section_material.metallic = 0.25
	section_material.roughness = 0.5
	selected_material.albedo_color = Color.html("487fce")
	selected_material.roughness = 0.5
	hovered_section_material = _highlight_material(section_material)
	hovered_selected_material = _highlight_material(selected_material)
	support_material.albedo_color = Color(0.43, 0.47, 0.52)
	hovered_support_material = _highlight_material(support_material)
	guide_material.albedo_color = Color("657281")
	guide_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	circle_mesh.height = 1.0
	circle_mesh.top_radius = 0.5
	circle_mesh.bottom_radius = 0.5
	circle_mesh.radial_segments = 32

func _highlight_material(material: StandardMaterial3D) -> StandardMaterial3D:
	var highlight := material.duplicate() as StandardMaterial3D
	highlight.albedo_color = material.albedo_color.lerp(Color("bcdcff"), 0.23)
	return highlight

func _setup_world() -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color.html("f0f1f3")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.8, 0.84, 0.9)
	environment.ambient_light_energy = 0.75
	var world_environment := WorldEnvironment.new()
	world_environment.environment = environment
	w.add_child(world_environment)
	w.camera = Camera3D.new()
	w.camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	w.camera.position = Vector3(0, 0, 15)
	w.camera.current = true
	w.add_child(w.camera)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-35, -30, 0)
	light.light_energy = 1.4
	w.add_child(light)
	w.model_holder = Node3D.new()
	w.add_child(w.model_holder)
	guide_lines = MeshInstance3D.new()
	guide_lines.mesh = guide_mesh
	guide_lines.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	w.model_holder.add_child(guide_lines)

func _rebuild_model(invalidate_results: bool = true) -> void:
	if invalidate_results and w.postprocessor != null: w.postprocessor.invalidate()
	var saved_offset := physical_scroll_offset()
	clear_hover()
	section_meshes.clear()
	cross_sections.clear()
	profiles.clear()
	support_meshes.clear()
	max_profile = Vector2.ZERO
	for child in w.model_holder.get_children():
		if child == guide_lines:
			continue
		w.model_holder.remove_child(child)
		child.queue_free()
	_rebuild_edges()
	for i in range(w.section_count):
		var parameters: Dictionary = w.section_parameters[i]
		var length := view_edges[i + 1] - view_edges[i]
		var dimensions := _section_dimensions(parameters) / model_unit
		var left := view_edges[i] - view_length / 2.0
		profiles.append(dimensions)
		max_profile = max_profile.max(dimensions)
		_add_section_mesh(RodData.shape(parameters), dimensions, length, left + length / 2.0)
	_add_supports()
	update_section_highlight()
	restore_scroll_offset(saved_offset)
	w._update_camera()

func _rebuild_edges() -> void:
	var lengths := PackedFloat64Array()
	for parameters in w.section_parameters:
		lengths.append(RodData.value(parameters, "length"))
	var ordered := lengths.duplicate()
	ordered.sort()
	model_unit = ordered[floori(ordered.size() / 2.0)]
	physical_edges = PackedFloat64Array([0.0])
	view_edges = PackedFloat64Array([0.0])
	var total := 0.0
	view_length = 0.0
	for length in lengths:
		total += length
		var relative := length / model_unit
		view_length += relative if w.real_dimensions else _approximate_length(relative)
		physical_edges.append(total)
		view_edges.append(view_length)

func _approximate_length(relative: float) -> float:
	if relative < 0.65:
		return lerpf(0.36, 0.65, sqrt(relative / 0.65))
	if relative > 2.5:
		return 2.5 + 1.5 * (1.0 - sqrt(2.5 / relative))
	return relative

func _section_dimensions(parameters: Dictionary) -> Vector2:
	match RodData.shape(parameters):
		"triangle", "rectangle":
			return Vector2(RodData.value(parameters, "width"), RodData.value(parameters, "height"))
		"circle":
			return Vector2.ONE * (RodData.value(parameters, "radius") * 2.0)
	return Vector2.ONE * (sqrt(RodData.section_area(parameters) / PI) * 2.0)

func _cross_section_root(x: float, dimensions: Vector2, support_size: Vector2 = Vector2.ZERO) -> Node3D:
	var root := Node3D.new()
	root.position.x = x
	w.model_holder.add_child(root)
	cross_sections.append({"node": root, "profile": dimensions, "support_size": support_size})
	return root

func _add_section_mesh(section_shape: String, dimensions: Vector2, length: float, x: float) -> void:
	var segment := MeshInstance3D.new()
	var local_size := Vector3.ZERO
	var orientation := Basis.IDENTITY
	var mesh_length := maxf(length, 1.0e-15)
	match section_shape:
		"rectangle":
			segment.mesh = box_mesh
			local_size = Vector3(mesh_length, dimensions.y, dimensions.x)
		"triangle":
			segment.mesh = prism_mesh
			local_size = Vector3(dimensions.x, dimensions.y, mesh_length)
			orientation = Basis(Vector3.UP, PI / 2.0)
		_:
			segment.mesh = circle_mesh
			local_size = Vector3(dimensions.y, mesh_length, dimensions.x)
			orientation = Basis(Vector3.BACK, PI / 2.0)
	segment.transform = Transform3D(orientation * Basis.from_scale(local_size), Vector3.ZERO)
	var root := _cross_section_root(x, dimensions)
	root.add_child(segment)
	section_meshes.append(segment)

func update_section_highlight() -> void:
	var selected: int = w.selected_index - 1 if w.selected_kind == "section" else -1
	var scheme_ready: bool = w.scheme_buttons.size() == w.section_count * 2 + 3
	for i in range(section_meshes.size()):
		if hover_target == Vector2i(SECTION_TARGET, i):
			section_meshes[i].material_override = hovered_selected_material if i == selected else hovered_section_material
		else:
			section_meshes[i].material_override = selected_material if i == selected else section_material
		if scheme_ready:
			w.scheme_buttons[w.section_count + 1 + i].modulate = Color.html("94b8f5") if i == selected else Color.WHITE
	for index in support_meshes:
		var is_hovered := hover_target == Vector2i(NODE_TARGET, index)
		support_meshes[index].material_override = hovered_support_material if is_hovered else support_material
	if scheme_ready:
		var minus: Button = w.scheme_buttons[w.section_count * 2 + 1]
		minus.tooltip_text = "Удалить выбранный участок" if selected >= 0 else "Удалить последний участок"
	w.rod_overlay.set("selected_node", w.selected_index - 1 if w.selected_kind == "point" else -1)
	w.rod_overlay.set("hovered_node", hover_target.y if hover_target.x == NODE_TARGET else -1)
	w.rod_overlay.queue_redraw()

func _add_supports() -> void:
	for i in range(w.section_count + 1):
		var endpoint: bool = i == 0 or i == w.section_count
		var kind := RodData.support(w.point_parameters[i], endpoint)
		if kind == "none":
			continue
		var dimensions := Vector2.ZERO
		if i > 0:
			dimensions = profiles[i - 1]
		if i < w.section_count:
			dimensions = dimensions.max(profiles[i])
		var x := view_edges[i] - view_length / 2.0
		var support := MeshInstance3D.new()
		support_meshes[i] = support
		support.material_override = support_material
		if kind == "fixed":
			var box := BoxMesh.new()
			box.size = Vector3(0.12, maxf(0.8, dimensions.y + 0.2), maxf(0.55, dimensions.x + 0.2))
			support.mesh = box
			support.position.x = -0.06 if i == 0 else (0.06 if endpoint else 0.0)
			_cross_section_root(x, dimensions, Vector2(box.size.z, box.size.y / 2.0)).add_child(support)
		else:
			var prism := PrismMesh.new()
			prism.size = Vector3(0.32, maxf(0.22, dimensions.y * 0.35), maxf(0.28, dimensions.x + 0.1))
			support.mesh = prism
			support.position.y = -(dimensions.y + prism.size.y) / 2.0
			_cross_section_root(x, dimensions, Vector2(prism.size.z, dimensions.y / 2.0 + prism.size.y)).add_child(support)

func _update_camera() -> void:
	var view_size: Vector2 = w.get_viewport().get_visible_rect().size
	if view_size.x <= 0.0 or view_size.y <= 0.0 or view_edges.is_empty():
		return
	var camera: Camera3D = w.camera
	var span := _visible_span()
	var aspect := view_size.x / view_size.y
	var view_height := span * 3.0 / aspect
	if w.real_dimensions:
		var cross_size := max_profile.length() if w.rotation_enabled else max_profile.y
		view_height = maxf(view_height, cross_size * 1.4)
	camera.size = maxf(view_height * lerpf(1.0, 1.25, w.postprocessor.transition_progress), 1.0e-9)
	var world_per_pixel := camera.size / view_size.y
	_fit_cross_sections(world_per_pixel, camera.size)
	var work_area := _workspace_rect(view_size)
	var target := Vector3(-view_length / 2.0 + _scroll_offset() + span / 2.0, 0.0, 0.0)
	camera.rotation = Vector3(camera_angles.y, camera_angles.x, 0.0)
	var largest_profile := max_profile.length() if w.real_dimensions else camera.size
	var distance := maxf(15.0, view_length + largest_profile + 4.0)
	camera.position = target + camera.basis.z * distance
	camera.near = maxf(0.001, distance * 0.001)
	camera.far = distance * 3.0
	var target_screen := work_area.get_center()
	target_screen.y -= work_area.size.y * 0.27 * w.postprocessor.transition_progress
	camera.position += target - camera.project_position(target_screen, distance)
	_update_overlay(view_size, work_area)
	hover_dirty = true

func _fit_cross_sections(world_per_pixel: float, view_height: float) -> void:
	var min_size := world_per_pixel * 8.0
	var max_size := view_height * 0.36
	for item in cross_sections:
		var root: Node3D = item["node"]
		if w.real_dimensions:
			root.scale = Vector3.ONE
			continue
		var dimensions: Vector2 = item["profile"]
		var support_size: Vector2 = item["support_size"]
		var scale_y := _fit_dimension(dimensions.y, max_profile.y, min_size, max_size) / dimensions.y
		var scale_z := _fit_dimension(dimensions.x, max_profile.x, min_size, max_size) / dimensions.x
		if support_size.y > 0.0:
			scale_y = minf(scale_y, (dimensions.y * scale_y / 2.0 + world_per_pixel * 20.0) / support_size.y)
			scale_z = minf(scale_z, (dimensions.x * scale_z + world_per_pixel * 20.0) / support_size.x)
		root.scale = Vector3(1.0, scale_y, scale_z)

func _fit_dimension(value: float, largest: float, minimum: float, maximum: float) -> float:
	var fitted := value
	if largest > maximum:
		fitted = minf(value, maximum * sqrt(value / largest))
	return clampf(fitted, minf(minimum, maximum), maximum)

func _update_overlay(view_size: Vector2, work_area: Rect2) -> void:
	var overlay: Control = w.rod_overlay
	var camera: Camera3D = w.camera
	overlay.size = view_size
	overlay.set("view_rect", work_area)
	var joints: Array[Vector2] = []
	for edge in view_edges:
		joints.append(camera.unproject_position(Vector3(edge - view_length / 2.0, 0.0, 0.0)))
	overlay.set("joints", joints)
	overlay.set("rods", w.section_parameters)
	overlay.set("points", w.point_parameters)
	overlay.set("variable_mode", w.parameters_controller.variable_mode)
	overlay.set("variable_values", w.parameters_controller.variable_values)
	overlay.set("selected_node", w.selected_index - 1 if w.selected_kind == "point" else -1)
	overlay.queue_redraw()
	w.postprocessor.update_diagrams(joints, work_area)
	_update_guides(camera, joints, work_area)

func _update_guides(camera: Camera3D, joints: Array[Vector2], work_area: Rect2) -> void:
	guide_mesh.clear_surfaces()
	# Project the screen-vertical guides behind the entire model so the depth buffer masks them.
	var depth := camera.far * 0.8
	var started := false
	for joint in joints:
		if joint.x < work_area.position.x or joint.x > work_area.end.x:
			continue
		var start_y := maxf(joint.y, work_area.position.y)
		if start_y >= work_area.end.y:
			continue
		if not started:
			guide_mesh.surface_begin(Mesh.PRIMITIVE_LINES, guide_material)
			started = true
		var start := camera.project_position(Vector2(joint.x, start_y), depth)
		var finish := camera.project_position(Vector2(joint.x, work_area.end.y), depth)
		guide_mesh.surface_add_vertex(guide_lines.to_local(start))
		guide_mesh.surface_add_vertex(guide_lines.to_local(finish))
	if started:
		guide_mesh.surface_end()

func toggle_real_dimensions(enabled: bool) -> void:
	w.real_dimensions = enabled
	_rebuild_model(false)
	_layout_scheme()
	w._mark_project_changed()

func toggle_rotation(enabled: bool) -> void:
	w.rotation_enabled = enabled
	if not enabled:
		reset_rotation()
	_update_camera()

func reset_rotation() -> void:
	rotating = false
	camera_angles = Vector2.ZERO

func setup_hover_tooltip() -> void:
	hover_popup = PanelContainer.new()
	hover_popup.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hover_popup.z_index = 90
	var style: StyleBoxFlat = w._box(Color("f9fbfd"))
	style.set_border_width_all(1)
	style.border_color = Color("8093a8")
	for side in [SIDE_LEFT, SIDE_RIGHT, SIDE_TOP, SIDE_BOTTOM]:
		style.set_content_margin(side, 6.0)
	hover_popup.add_theme_stylebox_override("panel", style)
	hover_label = Label.new()
	hover_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hover_popup.add_child(hover_label)
	w.ui.add_child(hover_popup)
	hover_popup.hide()

func update_hover(pointer: Vector2) -> void:
	var variables_panel: PanelContainer = w.parameters_controller.variables_panel
	var viewport: Viewport = w.get_viewport()
	if rotating or not w.get_window().has_focus() or w.file_menu_popup.visible or viewport.gui_get_hovered_control() != null:
		clear_hover()
		return
	if (variables_panel.visible and variables_panel.get_global_rect().has_point(pointer)) or w.new_project_dialog.visible or w.open_dialog.visible or w.save_dialog.visible or w.close_dialog.visible or w.error_dialog.visible:
		clear_hover()
		return
	if hover_dirty or pointer != hover_pointer:
		hover_dirty = false
		hover_pointer = pointer
		var target := _pick_model(pointer)
		if hover_target != target:
			hover_target = target
			hover_started = Time.get_ticks_msec()
			hover_popup.hide()
			update_section_highlight()
	if hover_target == NO_TARGET or Time.get_ticks_msec() - hover_started < HOVER_DELAY_MS:
		return
	if not hover_popup.visible:
		hover_label.text = _hover_description(hover_target)
		hover_popup.size = hover_popup.get_combined_minimum_size()
		hover_popup.show()
	var work_area: Rect2 = w.rod_overlay.get("view_rect")
	var hint_position := pointer + Vector2(14.0, 18.0)
	if hint_position.x + hover_popup.size.x > work_area.end.x:
		hint_position.x = pointer.x - hover_popup.size.x - 10.0
	if hint_position.y + hover_popup.size.y > work_area.end.y:
		hint_position.y = pointer.y - hover_popup.size.y - 10.0
	hover_popup.position = hint_position.clamp(work_area.position, (work_area.end - hover_popup.size).max(work_area.position))

func _hover_description(target: Vector2i) -> String:
	var i := target.y
	if target.x == NODE_TARGET:
		var point: Dictionary = w.point_parameters[i]
		var support := RodData.support(point, i == 0 or i == w.section_count)
		var names := {"none": "нет", "fixed": "жёсткая", "pinned": "шарнирная"}
		return "Узел %d\nF = %s Н\nОпора: %s" % [i + 1, String.num_scientific(absf(RodData.value(point, "node_force"))), names.get(support, support)]
	var rod: Dictionary = w.section_parameters[i]
	return "Участок %d\nL = %s м\nA = %s м²\nE = %s Па\n[σ] = %s Па\nq = %s Н/м" % [i + 1, String.num_scientific(RodData.value(rod, "length")), String.num_scientific(RodData.section_area(rod)), String.num_scientific(RodData.value(rod, "elasticity")), String.num_scientific(RodData.value(rod, "sigma")), String.num_scientific(absf(RodData.value(rod, "force")))]

func clear_hover() -> void:
	hover_dirty = true
	if hover_target == NO_TARGET:
		return
	hover_target = NO_TARGET
	hover_popup.hide()
	update_section_highlight()

func handle_rotation_drag(event: InputEvent) -> bool:
	if not rotating:
		return false
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and not event.pressed:
		rotating = false
		return true
	if event is InputEventMouseMotion:
		if (event.button_mask & MOUSE_BUTTON_MASK_RIGHT) == 0:
			rotating = false
			return false
		camera_angles += Vector2(-event.relative.x, -event.relative.y) * 0.008
		camera_angles.x = wrapf(camera_angles.x, -PI, PI)
		camera_angles.y = clampf(camera_angles.y, -PI * 0.45, PI * 0.45)
		_update_camera()
		return true
	return false

func handle_model_press(event: InputEventMouseButton) -> bool:
	var rect: Rect2 = w.rod_overlay.get("view_rect")
	if not rect.has_point(event.position):
		return false
	if event.button_index == MOUSE_BUTTON_RIGHT and w.rotation_enabled:
		rotating = true
		clear_hover()
		return true
	if event.button_index != MOUSE_BUTTON_LEFT or w.postprocessor.post_mode:
		return false
	var target := _pick_model(event.position)
	if target == NO_TARGET:
		return false
	w._select_item("point" if target.x == NODE_TARGET else "section", target.y + 1)
	return true

func _pick_model(pointer: Vector2) -> Vector2i:
	var rect: Rect2 = w.rod_overlay.get("view_rect")
	if not rect.has_point(pointer):
		return NO_TARGET
	var joints: Array[Vector2] = w.rod_overlay.get("joints")
	var marker := -1
	var marker_distance := INF
	for i in range(joints.size()):
		var reach := 7.0
		if i > 0:
			reach = minf(reach, joints[i].distance_to(joints[i - 1]) * 0.35)
		if i + 1 < joints.size():
			reach = minf(reach, joints[i].distance_to(joints[i + 1]) * 0.35)
		var distance := pointer.distance_to(joints[i])
		if distance <= maxf(2.0, reach) and distance < marker_distance:
			marker = i
			marker_distance = distance
	if marker >= 0:
		return Vector2i(NODE_TARGET, marker)

	var camera: Camera3D = w.camera
	var origin := camera.project_ray_origin(pointer)
	var direction := camera.project_ray_normal(pointer)
	var section_index := -1
	var nearest_section := INF
	for i in range(section_meshes.size()):
		var distance := _intersect_mesh(section_meshes[i], origin, direction)
		if distance < nearest_section:
			section_index = i
			nearest_section = distance

	var support_index := -1
	var nearest_support := nearest_section
	for i in support_meshes:
		var distance := _intersect_mesh(support_meshes[i], origin, direction)
		if distance < nearest_support:
			support_index = i
			nearest_support = distance
	if support_index >= 0:
		return Vector2i(NODE_TARGET, support_index)

	if section_index >= 0:
		var hit_position := origin + direction * nearest_section
		var hit_x := hit_position.x + view_length / 2.0
		var left_distance := absf(hit_x - view_edges[section_index])
		var right_distance := absf(hit_x - view_edges[section_index + 1])
		var section_length := view_edges[section_index + 1] - view_edges[section_index]
		var view_height: float = w.get_viewport().get_visible_rect().size.y
		var tolerance := minf(section_length * 0.22, camera.size / maxf(1.0, view_height) * 6.0)
		if minf(left_distance, right_distance) <= tolerance:
			var node := section_index if left_distance <= right_distance else section_index + 1
			return Vector2i(NODE_TARGET, node)
		return Vector2i(SECTION_TARGET, section_index)
	return NO_TARGET

func _intersect_mesh(mesh: MeshInstance3D, origin: Vector3, direction: Vector3) -> float:
	var transform := mesh.global_transform.affine_inverse()
	var local_direction := (transform.basis * direction).normalized()
	var local_origin := transform * origin
	if mesh.get_aabb().intersects_ray(local_origin, local_direction) == null:
		return INF
	var triangles := mesh.mesh.generate_triangle_mesh()
	if triangles == null:
		return INF
	var hit := triangles.intersect_ray(local_origin, local_direction)
	if hit.is_empty():
		return INF
	return (mesh.to_global(hit["position"]) - origin).dot(direction)

func _workspace_rect(view_size: Vector2) -> Rect2:
	var project_width: float = w.sidebar_button.position.x
	var progress := 0.0
	if project_width > 0.0:
		progress = clampf(1.0 + w.sidebar.position.x / project_width, 0.0, 1.0)
	var left := clampf(lerpf(4.0, w.sidebar.size.x, progress), 0.0, view_size.x)
	var right_edge := lerpf(w.parameters_panel.position.x, w.postprocessor.workspace_right(view_size.x), w.postprocessor.transition_progress)
	var right := clampf(right_edge, left, view_size.x)
	var bottom := clampf(w.view_toolbar.position.y - 4.0, Config.HEADER_HEIGHT, maxf(Config.HEADER_HEIGHT, view_size.y))
	return Rect2(left, Config.HEADER_HEIGHT, right - left, bottom - Config.HEADER_HEIGHT)

func _scroll_offset() -> float:
	return clampf(w.rod_scroll.value, 0.0, maxf(0.0, view_length - _visible_span()))

func physical_scroll_offset() -> float:
	return _convert_offset(_scroll_offset(), view_edges, physical_edges)

func restore_scroll_offset(offset: float) -> void:
	var span := _visible_span()
	w.rod_scroll.set_block_signals(true)
	w.rod_scroll.max_value = view_length
	w.rod_scroll.page = span
	w.rod_scroll.value = clampf(_convert_offset(offset, physical_edges, view_edges), 0.0, maxf(0.0, view_length - span))
	w.rod_scroll.set_block_signals(false)

func _convert_offset(offset: float, source: PackedFloat64Array, destination: PackedFloat64Array) -> float:
	for i in range(1, source.size()):
		var span := source[i] - source[i - 1]
		if span > 0.0 and offset <= source[i]:
			var fraction := clampf((offset - source[i - 1]) / span, 0.0, 1.0)
			return lerpf(destination[i - 1], destination[i], fraction)
	return destination[-1] if not destination.is_empty() else 0.0

func _visible_sections() -> int:
	return mini(w.section_count, w.zoom_visible_sections)

func _visible_span() -> float:
	var count := _visible_sections()
	return maxf(view_edges[count], 1.0e-12) if view_edges.size() > count else 1.0

func _rebuild_scheme() -> void:
	for button in w.scheme_buttons:
		button.get_parent().remove_child(button)
		button.queue_free()
	w.scheme_buttons.clear()
	for i in range(w.section_count + 1):
		var point: Button = w._scheme_button(str(i + 1), true)
		point.tooltip_text = "Узел %d" % (i + 1)
		point.pressed.connect(Callable(w, "_select_item").bind("point", i + 1))
	for i in range(w.section_count):
		var section: Button = w._scheme_button(str(i + 1), false)
		section.tooltip_text = "Участок %d" % (i + 1)
		section.pressed.connect(Callable(w, "_select_item").bind("section", i + 1))
	var minus: Button = w._scheme_button("−", true, false)
	minus.tooltip_text = "Удалить выбранный участок"
	minus.disabled = w.section_count <= Config.MIN_SECTIONS
	minus.pressed.connect(Callable(w, "_remove_section"))
	var plus: Button = w._scheme_button("+", true, false)
	plus.tooltip_text = "Добавить участок"
	plus.pressed.connect(Callable(w, "_add_section"))
	update_section_highlight()
	w._layout_scheme()

func _scheme_button(caption: String, round: bool, inside_scheme: bool = true) -> Button:
	var button := Button.new()
	button.text = caption
	button.focus_mode = Control.FOCUS_NONE
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color.html("e2e9ee") if state == "normal" else Color.html("c9d2e5")
		if state == "disabled":
			style.bg_color = Color.html("e5e8eb")
		style.set_border_width_all(1)
		style.border_color = Color.BLACK
		style.set_corner_radius_all(20 if round else 3)
		if inside_scheme:
			style.content_margin_left = 2
			style.content_margin_right = 2
			style.content_margin_top = 2
			style.content_margin_bottom = 2
		button.add_theme_stylebox_override(state, style)
	if inside_scheme:
		w.scheme.add_child(button)
	else:
		w.ui.add_child(button)
	w.scheme_buttons.append(button)
	return button

func _layout_scheme() -> void:
	if w.active_project < 0:
		return
	if w.scheme_buttons.size() != w.section_count * 2 + 3:
		return
	var editing: bool = not w.postprocessor.post_mode
	var minus: Button = w.scheme_buttons[-2]
	var plus: Button = w.scheme_buttons[-1]
	minus.visible = editing
	plus.visible = editing
	var view_size: Vector2 = w.get_viewport().get_visible_rect().size
	var work_area := _workspace_rect(view_size)
	var width := view_size.x / 3.0
	var action_gap := clampf(work_area.size.x * 0.10, 16.0, 42.0)
	if editing:
		width = clampf(width, 1.0, maxf(1.0, work_area.size.x - 2.0 * (action_gap + 15.0)))
	var center_x := work_area.get_center().x
	var left := center_x - width / 2.0
	var y := Config.HEADER_HEIGHT + (view_size.y - Config.HEADER_HEIGHT) * 0.22
	var visible_sections: int = w._visible_sections()
	var span: float = w._visible_span()
	w.rod_scroll.set_block_signals(true)
	w.rod_scroll.max_value = view_length
	w.rod_scroll.page = span
	w.rod_scroll.value = w._scroll_offset()
	w.rod_scroll.set_block_signals(false)
	w.rod_scroll.visible = w.section_count >= Config.DEFAULT_VISIBLE_SECTIONS or view_length > span
	var toolbar_minimum: Vector2 = w.view_toolbar.get_combined_minimum_size()
	var toolbar_width := maxf(width, toolbar_minimum.x)
	w.view_toolbar.size = Vector2(toolbar_width, toolbar_minimum.y)
	w.view_toolbar.position = Vector2(center_x - toolbar_width / 2.0, maxf(Config.HEADER_HEIGHT, view_size.y - toolbar_minimum.y - 10.0))
	w.zoom_out_button.disabled = visible_sections >= w.section_count
	w.zoom_in_button.disabled = visible_sections <= 1
	if w.postprocessor.post_mode:
		w._update_camera()
		return
	var diameter := clampf(width / (visible_sections * 2.0) - 2.0, 12.0, 30.0) / 1.5
	var point_size := diameter * 0.8
	var section_size := Vector2(diameter * 1.5, diameter * 0.8)
	var padding := 16.0
	var pixels_per_meter := width / span
	var start: float = padding - w._scroll_offset() * pixels_per_meter
	_layout_scheme_items(start, pixels_per_meter, padding, width, left, y, point_size, section_size)
	w._place_button(minus, Vector2(left - action_gap, y), Vector2(30, 30))
	w._place_button(plus, Vector2(left + width + action_gap, y), Vector2(30, 30))
	w._update_camera()

func _layout_scheme_items(start: float, pixels_per_meter: float, padding: float, width: float, left: float, y: float, point_size: float, section_size: Vector2) -> void:
	var items: Array = []
	var row_ends: Array[float] = []
	var font_size := int(maxf(10.0, point_size * 0.5))
	var row_height := 26.0
	var min_offset := 0.0
	var max_offset := 0.0
	var extra_padding := 0.0
	for i in range(w.section_count + 1):
		var node_button: Button = w.scheme_buttons[i]
		items.append({"button": node_button, "x": start + pixels_per_meter * view_edges[i], "size": Vector2.ONE * point_size, "round": true})
		if i < w.section_count:
			var section_button: Button = w.scheme_buttons[w.section_count + 1 + i]
			var center := (view_edges[i] + view_edges[i + 1]) / 2.0
			items.append({"button": section_button, "x": start + pixels_per_meter * center, "size": section_size, "round": false})
	for item in items:
		var button: Button = item["button"]
		button.add_theme_font_size_override("font_size", font_size)
		var minimum: Vector2 = button.get_combined_minimum_size()
		var button_size: Vector2 = item["size"]
		button_size = button_size.max(minimum)
		if item["round"]:
			button_size = Vector2.ONE * maxf(button_size.x, button_size.y)
		var x: float = item["x"]
		button.visible = x >= padding and x <= padding + width
		if not button.visible:
			continue
		item["actual_size"] = button_size
		row_height = maxf(row_height, button_size.y + 4.0)
		extra_padding = maxf(extra_padding, button_size.x / 2.0 + 2.0 - padding)
	var rows_above := floori(maxf(0.0, y - Config.HEADER_HEIGHT - row_height / 2.0) / row_height)
	for item in items:
		var button: Button = item["button"]
		if not button.visible:
			continue
		var x: float = item["x"]
		var button_size: Vector2 = item["actual_size"]
		var item_left := x - button_size.x / 2.0
		var item_right := x + button_size.x / 2.0
		var row := 0
		while row < row_ends.size() and item_left < row_ends[row] + 3.0:
			row += 1
		if row == row_ends.size():
			row_ends.append(item_right)
		else:
			row_ends[row] = item_right
		var offset := 0.0
		if row > 0:
			if row <= rows_above * 2:
				var level := floori((float(row) + 1.0) / 2.0)
				offset = float(level) * row_height * (-1.0 if row % 2 == 1 else 1.0)
			else:
				offset = float(row - rows_above) * row_height
		min_offset = minf(min_offset, offset)
		max_offset = maxf(max_offset, offset)
		item["offset"] = offset
	var vertical_margin := row_height / 2.0 + 2.0
	var baseline := vertical_margin - min_offset
	w.scheme.position = Vector2(left - padding - extra_padding, y - baseline)
	w.scheme.size = Vector2(width + (padding + extra_padding) * 2.0, max_offset - min_offset + vertical_margin * 2.0)
	w.scheme.set("line_start", Vector2(maxf(padding, start) + extra_padding, baseline))
	w.scheme.set("line_end", Vector2(minf(padding + width, start + view_length * pixels_per_meter) + extra_padding, baseline))
	var connectors := PackedVector2Array()
	for item in items:
		var button: Button = item["button"]
		if not button.visible:
			continue
		var x: float = item["x"] + extra_padding
		var offset: float = item["offset"]
		var actual_size: Vector2 = item["actual_size"]
		button.position = Vector2(x, baseline + offset) - actual_size / 2.0
		button.size = actual_size
		if offset != 0.0:
			connectors.append(Vector2(x, baseline))
			connectors.append(Vector2(x, baseline + offset))
	w.scheme.set("connectors", connectors)
	w.scheme.queue_redraw()

func _on_rod_scroll_changed(_value: float) -> void:
	w._layout_scheme()
	w._mark_project_changed()

func _change_zoom(delta: int) -> void:
	var old_visible: int = w._visible_sections()
	var requested: int = clampi(old_visible + delta, 1, w.section_count)
	if requested == old_visible:
		return
	var center: float = w._scroll_offset() + w._visible_span() / 2.0
	w.zoom_visible_sections = requested
	var new_span: float = w._visible_span()
	w.rod_scroll.set_block_signals(true)
	w.rod_scroll.max_value = view_length
	w.rod_scroll.page = new_span
	w.rod_scroll.value = clampf(center - new_span / 2.0, 0.0, maxf(0.0, view_length - new_span))
	w.rod_scroll.set_block_signals(false)
	w._layout_scheme()
	w._mark_project_changed()

func _place_button(button: Button, center: Vector2, button_size: Vector2) -> void:
	button.add_theme_font_size_override("font_size", int(maxf(8.0, button_size.y * 0.5)))
	button.position = center - button_size / 2.0
	button.size = button_size

func _add_section() -> void:
	if w.active_project < 0 or w.postprocessor.post_mode:
		return
	w._commit_section_input()
	w.section_parameters.append(w.parameters_controller._new_section_parameters(true))
	w.point_parameters.append({})
	w.section_count += 1
	w._rebuild_model()
	w._rebuild_scheme()
	w._update_parameters()
	w.parameters_controller.refresh_variables()
	w._mark_project_changed()

func _remove_section() -> void:
	if w.active_project < 0 or w.postprocessor.post_mode or w.section_count <= Config.MIN_SECTIONS:
		return
	w._commit_section_input()
	var last: int = w.section_count - 1
	var removed: int = w.selected_index - 1 if w.selected_kind == "section" else last
	# Keep the outside endpoint when shortening the right end.
	var removed_node := removed if removed == last else removed + 1
	w.section_parameters.remove_at(removed)
	w.point_parameters.remove_at(removed_node)
	w.section_count -= 1
	if w.selected_kind == "point" and w.selected_index > removed_node + 1:
		w.selected_index -= 1
	w.selected_index = mini(w.selected_index, w.section_count + (1 if w.selected_kind == "point" else 0))
	w._update_parameters()
	w._rebuild_model()
	w._rebuild_scheme()
	w.parameters_controller.refresh_variables()
	w._mark_project_changed()
