extends Node3D

const SchemeScript = preload("res://rod_scheme.gd")
const ProjectJSON = preload("res://project_json.gd")
const MIN_SECTIONS := 2
const DEFAULT_VISIBLE_SECTIONS := 6
const HEADER_HEIGHT := 54.0
const ARROW_LENGTH := 0.15
const ARROW_SPACING := 0.35
const MAX_ARROWS_PER_SECTION := 512
const PARAMETER_UNITS := {
	"length": [["м", 1.0], ["см", 0.01], ["мм", 0.001]],
	"area": [["м²", 1.0], ["см²", 0.0001], ["мм²", 0.000001]],
	"force": [["Н", 1.0], ["кН", 1000.0]],
}
const PARAMETER_STEPS := [1.0, 0.1, 0.01]

var section_count := MIN_SECTIONS
var section_parameters: Array[Dictionary] = []
var point_parameters: Array[Dictionary] = []
var section_edges := PackedFloat64Array()
var rod_length := 0.0
var zoom_visible_sections := DEFAULT_VISIBLE_SECTIONS
var gesture_zoom_accum := 0.0
var selected_kind := "section"
var selected_index := 1
var sidebar_expanded := true
var sidebar_tween: Tween
var model_holder: Node3D
var camera: Camera3D
var ui: Control
var sidebar: Control
var projects_scroll: ScrollContainer
var sidebar_button: Button
var parameters_panel: PanelContainer
var parameters_title: Label
var section_form: VBoxContainer
var length_input: SpinBox
var area_input: SpinBox
var force_input: SpinBox
var parameter_inputs: Dictionary = {}
var parameter_unit_indices := {"length": 0, "area": 0, "force": 0}
var parameter_step_indices := {"length": 0, "area": 0, "force": 0}
var parameter_unit_selectors: Dictionary = {}
var parameter_step_selectors: Dictionary = {}
var open_projects: Array[Dictionary] = []
var active_project := -1
var restoring_project := false
var closing_application := false
var exit_project_index := -1
var pending_close_index := -1
var pending_save_index := -1
var close_after_save := false
var projects_list: VBoxContainer
var save_button: Button
var startup_dialog: ConfirmationDialog
var new_project_dialog: ConfirmationDialog
var project_name_edit: LineEdit
var open_dialog: FileDialog
var save_dialog: FileDialog
var close_dialog: ConfirmationDialog
var error_dialog: AcceptDialog
var scheme: Control
var rod_scroll: HScrollBar
var zoom_in_button: Button
var zoom_out_button: Button
var scheme_buttons: Array[Button] = []
var frame_edges: Array[ColorRect] = []

func _ready() -> void:
	for _i in range(section_count):
		section_parameters.append(_new_section_parameters())
	for _i in range(section_count + 1):
		point_parameters.append({})
	_setup_world()
	_setup_ui()
	_rebuild_model()
	_rebuild_scheme()
	_setup_project_dialogs()
	get_tree().auto_accept_quit = false
	get_viewport().size_changed.connect(_layout)
	_layout()
	_show_no_project()
	startup_dialog.call_deferred("popup_centered")

func _input(event: InputEvent) -> void:
	if active_project < 0:
		return
	var gesture_delta := Vector2.ZERO
	var pointer_position := Vector2.ZERO
	if event is InputEventPanGesture:
		pointer_position = event.position
		gesture_delta = event.delta * 0.1
	elif event is InputEventMouseButton and event.pressed:
		pointer_position = event.position
		var amount: float = event.factor if event.factor > 0.0 else 1.0
		match event.button_index:
			MOUSE_BUTTON_WHEEL_LEFT:
				gesture_delta.x = -amount
			MOUSE_BUTTON_WHEEL_RIGHT:
				gesture_delta.x = amount
			MOUSE_BUTTON_WHEEL_UP:
				gesture_delta.y = -amount
			MOUSE_BUTTON_WHEEL_DOWN:
				gesture_delta.y = amount
			_:
				return
	else:
		return

	if pointer_position.y < HEADER_HEIGHT or sidebar.get_global_rect().has_point(pointer_position) or parameters_panel.get_global_rect().has_point(pointer_position):
		return
	if not is_zero_approx(gesture_delta.x):
		rod_scroll.value += gesture_delta.x * _visible_span() * 0.08
	if not is_zero_approx(gesture_delta.y):
		gesture_zoom_accum = clampf(gesture_zoom_accum + gesture_delta.y, -5.0, 5.0)
		while absf(gesture_zoom_accum) >= 1.0:
			var step := 1 if gesture_zoom_accum > 0.0 else -1
			_change_zoom(step)
			gesture_zoom_accum -= step
	get_viewport().set_input_as_handled()

func _setup_world() -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color.html("f0f1f3")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.8, 0.84, 0.9)
	environment.ambient_light_energy = 0.75
	var world_environment := WorldEnvironment.new()
	world_environment.environment = environment
	add_child(world_environment)
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.position = Vector3(0, 0, 15)
	camera.current = true
	add_child(camera)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-35, -30, 0)
	light.light_energy = 1.4
	add_child(light)
	model_holder = Node3D.new()
	add_child(model_holder)

func _setup_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	ui = Control.new()
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.theme = _make_theme()
	layer.add_child(ui)
	for i in range(6):
		var edge := ColorRect.new()
		edge.color = Color.html("e2e9ee")
		edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ui.add_child(edge)
		frame_edges.append(edge)
	scheme = Control.new()
	scheme.set_script(SchemeScript)
	scheme.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scheme.clip_contents = true
	ui.add_child(scheme)
	rod_scroll = HScrollBar.new()
	rod_scroll.step = 0.0
	rod_scroll.visible = false
	_style_rod_scroll()
	rod_scroll.value_changed.connect(_on_rod_scroll_changed)
	ui.add_child(rod_scroll)
	zoom_out_button = Button.new()
	zoom_out_button.text = "−"
	zoom_out_button.tooltip_text = "Уменьшить масштаб"
	zoom_out_button.pressed.connect(_change_zoom.bind(1))
	ui.add_child(zoom_out_button)
	zoom_in_button = Button.new()
	zoom_in_button.text = "+"
	zoom_in_button.tooltip_text = "Увеличить масштаб"
	zoom_in_button.pressed.connect(_change_zoom.bind(-1))
	ui.add_child(zoom_in_button)
	var header := PanelContainer.new()
	header.name = "Header"
	header.add_theme_stylebox_override("panel", _box(Color.html("f9fbfd")))
	ui.add_child(header)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	header.add_child(row)
	var icon := TextureRect.new()
	icon.texture = load("res://header_icon.png")
	icon.custom_minimum_size = Vector2(88, 44)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	row.add_child(icon)
	var file_menu := MenuButton.new()
	file_menu.text = "Файл"
	file_menu.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var menu := file_menu.get_popup()
	menu.add_item("Новый проект", 0)
	menu.add_item("Открыть проект…", 1)
	menu.add_separator()
	menu.add_item("Сохранить", 2)
	menu.add_item("Сохранить как…", 3)
	menu.add_item("Закрыть проект", 4)
	menu.id_pressed.connect(_on_file_menu)
	save_button = Button.new()
	save_button.icon = load("res://save_icon.svg")
	save_button.expand_icon = true
	save_button.custom_minimum_size = Vector2(36, 32)
	save_button.tooltip_text = "Сохранить проект"
	save_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	save_button.pressed.connect(_save_active_project)
	row.add_child(save_button)
	row.add_child(file_menu)
	var title := Label.new()
	title.text = ""
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(title)
	var calculate := Button.new()
	calculate.text = "Рассчитать"
	calculate.custom_minimum_size = Vector2(120, 32)
	calculate.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	calculate.pressed.connect(_on_calculate)
	row.add_child(calculate)
	sidebar = Control.new()
	sidebar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(sidebar)
	projects_scroll = ScrollContainer.new()
	projects_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sidebar.add_child(projects_scroll)
	projects_list = VBoxContainer.new()
	projects_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	projects_list.add_theme_constant_override("separation", 6)
	projects_scroll.add_child(projects_list)
	var projects_title := Label.new()
	projects_title.text = "Проекты"
	projects_list.add_child(projects_title)
	sidebar_button = Button.new()
	sidebar_button.text = "‹"
	sidebar_button.tooltip_text = "Свернуть проекты"
	sidebar_button.pressed.connect(_toggle_sidebar)
	sidebar.add_child(sidebar_button)
	parameters_panel = PanelContainer.new()
	parameters_panel.add_theme_stylebox_override("panel", _box(Color.html("ecf3fa")))
	ui.add_child(parameters_panel)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	parameters_panel.add_child(scroll)
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 16)
	scroll.add_child(margin)
	var parameters_content := VBoxContainer.new()
	parameters_content.add_theme_constant_override("separation", 10)
	margin.add_child(parameters_content)
	parameters_title = Label.new()
	parameters_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parameters_content.add_child(parameters_title)
	section_form = VBoxContainer.new()
	section_form.add_theme_constant_override("separation", 6)
	parameters_content.add_child(section_form)
	length_input = _add_section_input("Длина участка", "length")
	area_input = _add_section_input("Площадь сечения", "area")
	force_input = _add_section_input("Распределённая сила", "force")
	var force_hint := Label.new()
	force_hint.text = "− влево, + вправо"
	force_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	section_form.add_child(force_hint)
	_update_parameters()

func _new_section_parameters() -> Dictionary:
	return {"length": 1.0, "area": 0.3, "force": 0.0}

func _add_section_input(caption: String, key: String) -> SpinBox:
	var label := Label.new()
	label.text = caption
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	section_form.add_child(label)
	var input := SpinBox.new()
	input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	input.min_value = -1.0e12 if key == "force" else 1.0e-12
	input.max_value = 1.0e12
	input.step = 0.0
	input.custom_arrow_step = 1.0
	input.value_changed.connect(_on_section_parameter_changed.bind(key))
	input.get_line_edit().text_changed.connect(_on_parameter_text_changed.bind(input))
	section_form.add_child(input)
	parameter_inputs[key] = input
	var choices := HBoxContainer.new()
	choices.add_theme_constant_override("separation", 4)
	section_form.add_child(choices)
	var units := OptionButton.new()
	units.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	units.tooltip_text = "Единица измерения"
	for unit in PARAMETER_UNITS[key]:
		units.add_item(unit[0])
	units.select(0)
	units.item_selected.connect(_on_parameter_unit_selected.bind(key))
	parameter_unit_selectors[key] = units
	choices.add_child(units)
	var steps := OptionButton.new()
	steps.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	steps.tooltip_text = "Шаг стрелок справа от поля"
	for caption_text in ["1", "0.1", "0.01"]:
		steps.add_item(caption_text)
	steps.select(0)
	steps.item_selected.connect(_on_parameter_step_selected.bind(key))
	parameter_step_selectors[key] = steps
	choices.add_child(steps)
	var scale_buttons := HBoxContainer.new()
	scale_buttons.add_theme_constant_override("separation", 4)
	section_form.add_child(scale_buttons)
	for multiplier in [10.0, 0.1]:
		var button := Button.new()
		button.text = "×10" if multiplier > 1.0 else "÷10"
		button.tooltip_text = "Умножить значение на 10" if multiplier > 1.0 else "Разделить значение на 10"
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_scale_parameter.bind(key, multiplier))
		scale_buttons.add_child(button)
	return input

func _unit_factor(key: String) -> float:
	return float(PARAMETER_UNITS[key][parameter_unit_indices[key]][1])

func _on_parameter_unit_selected(index: int, key: String) -> void:
	_commit_section_input()
	parameter_unit_indices[key] = index
	_refresh_parameter_input(key)
	_mark_project_changed()

func _on_parameter_step_selected(index: int, key: String) -> void:
	_commit_section_input()
	var input: SpinBox = parameter_inputs[key]
	input.custom_arrow_step = PARAMETER_STEPS[index]
	parameter_step_indices[key] = index
	_mark_project_changed()

func _scale_parameter(key: String, multiplier: float) -> void:
	_commit_section_input()
	var input: SpinBox = parameter_inputs[key]
	input.value *= multiplier

func _refresh_parameter_input(key: String) -> void:
	var input: SpinBox = parameter_inputs[key]
	var factor := _unit_factor(key)
	var minimum := -1.0e12 if key == "force" else 1.0e-12
	input.set_block_signals(true)
	input.min_value = minimum / factor
	input.max_value = 1.0e12 / factor
	input.set_value_no_signal(float(section_parameters[selected_index - 1][key]) / factor)
	input.get_line_edit().text = str(input.value)
	input.set_block_signals(false)

func _on_section_parameter_changed(value: float, key: String) -> void:
	if selected_kind == "section" and selected_index >= 1 and selected_index <= section_parameters.size():
		section_parameters[selected_index - 1][key] = value * _unit_factor(key)
		_rebuild_model()
		_layout_scheme()
		_mark_project_changed()

func _on_parameter_text_changed(_text: String, input: SpinBox) -> void:
	if input.get_line_edit().has_focus():
		_mark_project_changed()

func _commit_section_input() -> void:
	if selected_kind != "section":
		return
	for input in [length_input, area_input, force_input]:
		if input.get_line_edit().has_focus():
			input.apply()
			input.get_line_edit().release_focus()

func _box(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(4)
	return style

func _style_rod_scroll() -> void:
	rod_scroll.add_theme_stylebox_override("scroll", _box(Color.html("e2e9ee")))
	rod_scroll.add_theme_stylebox_override("scroll_focus", StyleBoxEmpty.new())
	for state in ["grabber", "grabber_highlight", "grabber_pressed"]:
		var color := Color.html("a8b8ca") if state == "grabber" else Color.html("8fa6bd")
		rod_scroll.add_theme_stylebox_override(state, _box(color))
	var empty_image := Image.create_empty(1, 1, false, Image.FORMAT_RGBA8)
	empty_image.fill(Color.TRANSPARENT)
	var empty_icon := ImageTexture.create_from_image(empty_image)
	for icon in ["increment", "increment_highlight", "increment_pressed", "decrement", "decrement_highlight", "decrement_pressed"]:
		rod_scroll.add_theme_icon_override(icon, empty_icon)

func _make_theme() -> Theme:
	var theme := Theme.new()
	theme.set_color("font_color", "Label", Color.BLACK)
	theme.set_color("font_color", "PopupMenu", Color.BLACK)
	theme.set_color("font_hover_color", "PopupMenu", Color.BLACK)
	theme.set_stylebox("panel", "PopupMenu", _box(Color.html("f9fbfd")))
	theme.set_stylebox("hover", "PopupMenu", _box(Color.html("c9d2e5")))
	theme.set_color("font_color", "LineEdit", Color.BLACK)
	theme.set_color("font_selected_color", "LineEdit", Color.BLACK)
	theme.set_color("caret_color", "LineEdit", Color.BLACK)
	for state in ["normal", "focus", "read_only"]:
		var input_style := _box(Color.html("f9fbfd"))
		input_style.set_border_width_all(1)
		input_style.border_color = Color.BLACK
		input_style.content_margin_left = 6
		input_style.content_margin_right = 6
		input_style.content_margin_top = 4
		input_style.content_margin_bottom = 4
		theme.set_stylebox(state, "LineEdit", input_style)
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color", "font_disabled_color"]:
		theme.set_color(state, "Button", Color.BLACK)
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		var color := Color.html("e2e9ee")
		if state == "hover" or state == "pressed":
			color = Color.html("c9d2e5")
		var style := _box(color)
		style.set_border_width_all(1)
		style.border_color = Color.BLACK
		style.content_margin_left = 8
		style.content_margin_right = 8
		style.content_margin_top = 4
		style.content_margin_bottom = 4
		theme.set_stylebox(state, "Button", style)
	return theme

func _rebuild_model() -> void:
	for child in model_holder.get_children():
		model_holder.remove_child(child)
		child.queue_free()
	section_edges.clear()
	section_edges.append(0.0)
	rod_length = 0.0
	var max_radius := 0.0
	for parameters in section_parameters:
		rod_length += float(parameters["length"])
		section_edges.append(rod_length)
		max_radius = maxf(max_radius, sqrt(float(parameters["area"]) / PI))
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.68, 0.73, 0.79)
	material.metallic = 0.25
	material.roughness = 0.5
	var arrow_material := StandardMaterial3D.new()
	arrow_material.albedo_color = Color.html("b52c2c")
	arrow_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	arrow_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	for i in range(section_count):
		var parameters: Dictionary = section_parameters[i]
		var length: float = parameters["length"]
		var radius := sqrt(float(parameters["area"]) / PI)
		var left := section_edges[i] - rod_length / 2.0
		var cylinder := CylinderMesh.new()
		cylinder.top_radius = radius
		cylinder.bottom_radius = radius
		cylinder.height = length
		cylinder.radial_segments = 32
		cylinder.material = material
		var segment := MeshInstance3D.new()
		segment.mesh = cylinder
		segment.rotation.z = PI / 2.0
		segment.position.x = left + length / 2.0
		model_holder.add_child(segment)
		_add_load_arrows(left, length, radius, float(parameters["force"]), arrow_material)
	var support_material := StandardMaterial3D.new()
	support_material.albedo_color = Color(0.43, 0.47, 0.52)
	for side in [0, 1]:
		var direction := -1.0 if side == 0 else 1.0
		var end_index := 0 if side == 0 else section_count - 1
		var end_radius := sqrt(float(section_parameters[end_index]["area"]) / PI)
		var support_mesh := BoxMesh.new()
		support_mesh.size = Vector3(0.12, maxf(0.8, end_radius * 2.0 + 0.2), maxf(0.55, end_radius * 2.0 + 0.2))
		support_mesh.material = support_material
		var support := MeshInstance3D.new()
		support.mesh = support_mesh
		support.position.x = direction * (rod_length / 2.0 + 0.06)
		model_holder.add_child(support)
	camera.position.z = maxf(15.0, max_radius + 2.0)
	camera.far = maxf(4000.0, camera.position.z + max_radius + 10.0)
	_update_camera()

func _add_load_arrows(left: float, length: float, radius: float, force: float, material: Material) -> void:
	if is_zero_approx(force):
		return
	var arrow_length := minf(ARROW_LENGTH, length)
	var spacing := maxf(ARROW_SPACING, (length - arrow_length) / (MAX_ARROWS_PER_SECTION - 1))
	var arrow_count := mini(MAX_ARROWS_PER_SECTION, 1 + int(floor((length - arrow_length) / spacing)))
	var first := left + (length - arrow_length - (arrow_count - 1) * spacing) / 2.0
	var z := radius + 0.01
	var shaft_half := minf(0.015, minf(radius * 0.2, arrow_length * 0.1))
	var head_half := minf(0.06, minf(radius * 0.7, arrow_length * 0.4))
	var mesh := ImmediateMesh.new()
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES, material)
	for i in range(arrow_count):
		var x := first + i * spacing
		var tip := x + arrow_length if force > 0.0 else x
		var base := x + arrow_length * 0.6 if force > 0.0 else x + arrow_length * 0.4
		var shaft_start := x if force > 0.0 else base
		var shaft_end := base if force > 0.0 else x + arrow_length
		_add_arrow_triangle(mesh, Vector3(shaft_start, -shaft_half, z), Vector3(shaft_end, -shaft_half, z), Vector3(shaft_end, shaft_half, z))
		_add_arrow_triangle(mesh, Vector3(shaft_start, -shaft_half, z), Vector3(shaft_end, shaft_half, z), Vector3(shaft_start, shaft_half, z))
		_add_arrow_triangle(mesh, Vector3(base, -head_half, z), Vector3(tip, 0.0, z), Vector3(base, head_half, z))
	mesh.surface_end()
	var arrows := MeshInstance3D.new()
	arrows.mesh = mesh
	arrows.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	model_holder.add_child(arrows)

func _add_arrow_triangle(mesh: ImmediateMesh, a: Vector3, b: Vector3, c: Vector3) -> void:
	mesh.surface_add_vertex(a)
	mesh.surface_add_vertex(b)
	mesh.surface_add_vertex(c)

func _update_camera() -> void:
	var view_size := get_viewport().get_visible_rect().size
	if view_size.x > 0.0 and view_size.y > 0.0:
		var span := _visible_span()
		camera.size = span * 3.0 / (view_size.x / view_size.y)
		camera.position.x = -rod_length / 2.0 + _scroll_offset() + span / 2.0

func _scroll_offset() -> float:
	return clampf(rod_scroll.value, 0.0, maxf(0.0, rod_length - _visible_span()))

func _visible_sections() -> int:
	return mini(section_count, zoom_visible_sections)

func _visible_span() -> float:
	return section_edges[_visible_sections()] if section_edges.size() > _visible_sections() else 1.0

func _rebuild_scheme() -> void:
	for button in scheme_buttons:
		button.queue_free()
	scheme_buttons.clear()
	for i in range(section_count + 1):
		var point := _scheme_button(str(i + 1), true)
		point.tooltip_text = "Точка %d" % (i + 1)
		point.pressed.connect(_select_item.bind("point", i + 1))
	for i in range(section_count):
		var section := _scheme_button(str(i + 1), false)
		section.tooltip_text = "Участок %d" % (i + 1)
		section.pressed.connect(_select_item.bind("section", i + 1))
	var minus := _scheme_button("−", true, false)
	minus.tooltip_text = "Удалить последний участок"
	minus.disabled = section_count <= MIN_SECTIONS
	minus.pressed.connect(_remove_section)
	var plus := _scheme_button("+", true, false)
	plus.tooltip_text = "Добавить участок"
	plus.pressed.connect(_add_section)
	_layout_scheme()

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
		button.add_theme_stylebox_override(state, style)
	if inside_scheme:
		scheme.add_child(button)
	else:
		ui.add_child(button)
	scheme_buttons.append(button)
	return button

func _layout() -> void:
	var view_size := get_viewport().get_visible_rect().size
	ui.size = view_size
	var header := ui.get_node("Header") as Control
	header.position = Vector2(4, 4)
	header.size = Vector2(maxf(view_size.x - 8, 0), HEADER_HEIGHT - 8)
	var left_width := minf(190.0, view_size.x * 0.2)
	projects_scroll.position = Vector2(12, 12)
	projects_scroll.size = Vector2(maxf(left_width - 16, 0), maxf(view_size.y - HEADER_HEIGHT - 24, 0))
	sidebar.size = Vector2(left_width + 32, maxf(view_size.y - HEADER_HEIGHT, 0))
	if sidebar_tween != null and sidebar_tween.is_running():
		sidebar_tween.kill()
	sidebar.position = Vector2(0 if sidebar_expanded else -left_width, HEADER_HEIGHT)
	sidebar_button.position = Vector2(left_width, 8)
	sidebar_button.size = Vector2(32, 32)
	var right_width := minf(250.0, view_size.x * 0.23)
	parameters_panel.position = Vector2(view_size.x - right_width + 4, HEADER_HEIGHT + 4)
	parameters_panel.size = Vector2(maxf(right_width - 8, 0), maxf(view_size.y - HEADER_HEIGHT - 8, 0))
	_set_frame(0, Rect2(0, 0, view_size.x, 4))
	_set_frame(1, Rect2(0, maxf(view_size.y - 4, 0), view_size.x, 4))
	_set_frame(2, Rect2(0, 0, 4, view_size.y))
	_set_frame(3, Rect2(maxf(view_size.x - 4, 0), 0, 4, view_size.y))
	_set_frame(4, Rect2(view_size.x - right_width, HEADER_HEIGHT, 4, maxf(view_size.y - HEADER_HEIGHT, 0)))
	_set_frame(5, Rect2(0, HEADER_HEIGHT - 4, view_size.x, 8))
	_layout_scheme()
	_update_camera()

func _set_frame(index: int, rect: Rect2) -> void:
	frame_edges[index].position = rect.position
	frame_edges[index].size = rect.size

func _layout_scheme() -> void:
	if active_project < 0:
		return
	if scheme_buttons.size() != section_count * 2 + 3:
		return
	var view_size := get_viewport().get_visible_rect().size
	var width := view_size.x / 3.0
	var left := (view_size.x - width) / 2.0
	var y := HEADER_HEIGHT + (view_size.y - HEADER_HEIGHT) * 0.22
	var visible_sections := _visible_sections()
	var span := _visible_span()
	rod_scroll.set_block_signals(true)
	rod_scroll.max_value = rod_length
	rod_scroll.page = span
	rod_scroll.value = _scroll_offset()
	rod_scroll.set_block_signals(false)
	rod_scroll.visible = section_count >= DEFAULT_VISIBLE_SECTIONS or rod_length > span
	rod_scroll.position = Vector2(left, maxf(HEADER_HEIGHT, view_size.y - 26.0))
	rod_scroll.size = Vector2(width, 8.0)
	var zoom_y := maxf(HEADER_HEIGHT, view_size.y - 36.0)
	zoom_out_button.position = Vector2(left + width + 8.0, zoom_y)
	zoom_out_button.size = Vector2(28, 28)
	zoom_in_button.position = Vector2(left + width + 40.0, zoom_y)
	zoom_in_button.size = Vector2(28, 28)
	zoom_out_button.disabled = visible_sections >= section_count
	zoom_in_button.disabled = visible_sections <= 1
	var diameter := clampf(width / (visible_sections * 2.0) - 2.0, 12.0, 30.0) / 1.5
	var point_size := diameter * 0.8
	var section_size := Vector2(diameter * 1.5, diameter * 0.8)
	var padding := 16.0
	var pixels_per_meter := width / span
	var start := padding - _scroll_offset() * pixels_per_meter
	scheme.position = Vector2(left - padding, y - 24.0)
	scheme.size = Vector2(width + padding * 2.0, 48.0)
	scheme.set("line_start", Vector2(maxf(padding, start), 24.0))
	scheme.set("line_end", Vector2(minf(padding + width, start + rod_length * pixels_per_meter), 24.0))
	scheme.queue_redraw()
	for i in range(section_count + 1):
		_place_button(scheme_buttons[i], Vector2(start + pixels_per_meter * section_edges[i], 24.0), Vector2.ONE * point_size)
	for i in range(section_count):
		var center := (section_edges[i] + section_edges[i + 1]) / 2.0
		_place_button(scheme_buttons[section_count + 1 + i], Vector2(start + pixels_per_meter * center, 24.0), section_size)
	_place_button(scheme_buttons[section_count * 2 + 1], Vector2(left - 42, y), Vector2(30, 30))
	_place_button(scheme_buttons[section_count * 2 + 2], Vector2(left + width + 42, y), Vector2(30, 30))
	_update_camera()

func _on_rod_scroll_changed(_value: float) -> void:
	_layout_scheme()
	_mark_project_changed()

func _change_zoom(delta: int) -> void:
	var old_visible := _visible_sections()
	var requested := clampi(old_visible + delta, 1, section_count)
	if requested == old_visible:
		return
	var center := _scroll_offset() + _visible_span() / 2.0
	zoom_visible_sections = requested
	var new_span := _visible_span()
	rod_scroll.set_block_signals(true)
	rod_scroll.max_value = rod_length
	rod_scroll.page = new_span
	rod_scroll.value = clampf(center - new_span / 2.0, 0.0, rod_length - new_span)
	rod_scroll.set_block_signals(false)
	_layout_scheme()
	_mark_project_changed()

func _place_button(button: Button, center: Vector2, button_size: Vector2) -> void:
	button.add_theme_font_size_override("font_size", int(maxf(8.0, button_size.y * 0.5)))
	button.position = center - button_size / 2.0
	button.size = button_size

func _toggle_sidebar() -> void:
	sidebar_expanded = not sidebar_expanded
	sidebar_button.text = "‹" if sidebar_expanded else "›"
	sidebar_button.tooltip_text = "Свернуть проекты" if sidebar_expanded else "Развернуть проекты"
	if sidebar_tween != null and sidebar_tween.is_running():
		sidebar_tween.kill()
	var left_width := sidebar_button.position.x
	sidebar_tween = create_tween()
	sidebar_tween.tween_property(sidebar, "position:x", 0.0 if sidebar_expanded else -left_width, 0.2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_mark_project_changed()

func _select_item(kind: String, index: int) -> void:
	_commit_section_input()
	var changed := selected_kind != kind or selected_index != index
	selected_kind = kind
	selected_index = index
	_update_parameters()
	if changed:
		_mark_project_changed()

func _update_parameters() -> void:
	if selected_kind == "point":
		parameters_title.text = "Параметры точки %d" % selected_index
		section_form.visible = false
	else:
		parameters_title.text = "Параметры участка %d" % selected_index
		section_form.visible = true
		for key in ["length", "area", "force"]:
			_refresh_parameter_input(key)

func _add_section() -> void:
	_commit_section_input()
	section_parameters.append(_new_section_parameters())
	point_parameters.append({})
	section_count += 1
	_rebuild_model()
	_rebuild_scheme()
	_mark_project_changed()

func _remove_section() -> void:
	if section_count <= MIN_SECTIONS:
		return
	_commit_section_input()
	section_parameters.pop_back()
	point_parameters.pop_back()
	section_count -= 1
	selected_index = mini(selected_index, section_count + (1 if selected_kind == "point" else 0))
	_update_parameters()
	_rebuild_model()
	_rebuild_scheme()
	_mark_project_changed()

func _on_calculate() -> void:
	if active_project < 0:
		return
	_commit_section_input()
	parameters_title.text = "Расчёт пока не реализован"

func _setup_project_dialogs() -> void:
	startup_dialog = ConfirmationDialog.new()
	startup_dialog.title = "Проекты"
	startup_dialog.dialog_text = "Создайте новый проект или откройте существующий."
	startup_dialog.ok_button_text = "Создать проект"
	startup_dialog.get_cancel_button().text = "Отмена"
	startup_dialog.add_button("Открыть проект", false, "open")
	startup_dialog.confirmed.connect(_show_new_project_dialog)
	startup_dialog.custom_action.connect(_on_startup_action)
	ui.add_child(startup_dialog)

	new_project_dialog = ConfirmationDialog.new()
	new_project_dialog.title = "Новый проект"
	new_project_dialog.ok_button_text = "Создать"
	new_project_dialog.get_cancel_button().text = "Отмена"
	var name_content := VBoxContainer.new()
	new_project_dialog.add_child(name_content)
	var name_label := Label.new()
	name_label.text = "Название проекта:"
	name_content.add_child(name_label)
	project_name_edit = LineEdit.new()
	project_name_edit.custom_minimum_size = Vector2(300, 32)
	name_content.add_child(project_name_edit)
	new_project_dialog.register_text_enter(project_name_edit)
	new_project_dialog.confirmed.connect(_create_project)
	ui.add_child(new_project_dialog)

	open_dialog = FileDialog.new()
	open_dialog.access = FileDialog.ACCESS_FILESYSTEM
	open_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	open_dialog.filters = PackedStringArray(["*.json ; Проекты JSON"])
	open_dialog.file_selected.connect(_open_project_file)
	ui.add_child(open_dialog)

	save_dialog = FileDialog.new()
	save_dialog.access = FileDialog.ACCESS_FILESYSTEM
	save_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	save_dialog.filters = PackedStringArray(["*.json ; Проекты JSON"])
	save_dialog.file_selected.connect(_on_save_file_selected)
	save_dialog.canceled.connect(_cancel_pending_save)
	ui.add_child(save_dialog)

	close_dialog = ConfirmationDialog.new()
	close_dialog.title = "Несохранённые изменения"
	close_dialog.ok_button_text = "Сохранить"
	close_dialog.get_cancel_button().text = "Отмена"
	close_dialog.add_button("Не сохранять", false, "discard")
	close_dialog.confirmed.connect(_save_before_close)
	close_dialog.custom_action.connect(_on_close_action)
	close_dialog.canceled.connect(_cancel_close)
	ui.add_child(close_dialog)

	error_dialog = AcceptDialog.new()
	error_dialog.title = "Ошибка проекта"
	error_dialog.ok_button_text = "Понятно"
	ui.add_child(error_dialog)

func _on_startup_action(action: StringName) -> void:
	if action == &"open":
		startup_dialog.hide()
		_show_open_dialog()

func _show_new_project_dialog() -> void:
	project_name_edit.text = "Новый проект"
	new_project_dialog.popup_centered()
	project_name_edit.grab_focus()
	project_name_edit.select_all()

func _show_open_dialog() -> void:
	open_dialog.current_dir = OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
	open_dialog.popup_centered_ratio(0.75)

func _create_project() -> void:
	var project_name := project_name_edit.text.strip_edges()
	if project_name.is_empty():
		project_name = "Новый проект"
	var data := {
		"name": project_name,
		"settings": {"points": {}},
		"rods": [_new_section_parameters(), _new_section_parameters()],
		"points": [{}, {}, {}],
	}
	open_projects.append({"data": data, "path": "", "dirty": true})
	_activate_project(open_projects.size() - 1)

func _open_project_file(path: String) -> void:
	var normalized := path.simplify_path()
	for i in range(open_projects.size()):
		var existing: String = open_projects[i]["path"]
		if not existing.is_empty() and existing.simplify_path().to_lower() == normalized.to_lower():
			_activate_project(i)
			return
	var result: Dictionary = ProjectJSON.read_project(normalized)
	if result.has("error"):
		_show_project_error(result["error"])
		return
	open_projects.append({"data": result["data"], "path": normalized, "dirty": false})
	_activate_project(open_projects.size() - 1)

func _capture_active_project() -> void:
	if active_project < 0:
		return
	var data: Dictionary = open_projects[active_project]["data"]
	var settings: Dictionary = data["settings"]
	var units := {}
	var steps := {}
	for key in ["length", "area", "force"]:
		units[key] = PARAMETER_UNITS[key][parameter_unit_indices[key]][0]
		steps[key] = PARAMETER_STEPS[parameter_step_indices[key]]
	settings["units"] = units
	settings["steps"] = steps
	settings["zoom_visible_sections"] = zoom_visible_sections
	settings["scroll_offset"] = _scroll_offset()
	settings["selected_kind"] = selected_kind
	settings["selected_index"] = selected_index
	settings["sidebar_expanded"] = sidebar_expanded
	data["rods"] = section_parameters.duplicate(true)
	data["points"] = point_parameters.duplicate(true)

func _activate_project(index: int) -> void:
	if index < 0 or index >= open_projects.size():
		return
	if active_project == index:
		return
	if active_project >= 0:
		_commit_section_input()
		_capture_active_project()
	active_project = index
	restoring_project = true
	var data: Dictionary = open_projects[index]["data"]
	var settings: Dictionary = data["settings"]
	section_parameters.clear()
	for rod in data["rods"]:
		section_parameters.append(rod.duplicate(true))
	point_parameters.clear()
	for point in data["points"]:
		point_parameters.append(point.duplicate(true))
	section_count = section_parameters.size()
	var units: Variant = settings.get("units", {})
	if not units is Dictionary:
		units = {}
	var steps: Variant = settings.get("steps", {})
	if not steps is Dictionary:
		steps = {}
	for key in ["length", "area", "force"]:
		var unit_index := _unit_setting_index(key, units.get(key, ""))
		var step_index := _step_setting_index(steps.get(key, 1.0))
		parameter_unit_indices[key] = unit_index
		parameter_step_indices[key] = step_index
		var units_control: OptionButton = parameter_unit_selectors[key]
		var steps_control: OptionButton = parameter_step_selectors[key]
		var input: SpinBox = parameter_inputs[key]
		units_control.select(unit_index)
		steps_control.select(step_index)
		input.custom_arrow_step = PARAMETER_STEPS[step_index]
	zoom_visible_sections = _safe_setting_int(settings.get("zoom_visible_sections", DEFAULT_VISIBLE_SECTIONS), 1, maxi(section_count, DEFAULT_VISIBLE_SECTIONS), DEFAULT_VISIBLE_SECTIONS)
	var kind: Variant = settings.get("selected_kind", "section")
	selected_kind = "point" if kind == "point" else "section"
	selected_index = _safe_setting_int(settings.get("selected_index", 1), 1, section_count + (1 if selected_kind == "point" else 0), 1)
	var expanded: Variant = settings.get("sidebar_expanded", true)
	sidebar_expanded = expanded if expanded is bool else true
	sidebar_button.text = "‹" if sidebar_expanded else "›"
	sidebar_button.tooltip_text = "Свернуть проекты" if sidebar_expanded else "Развернуть проекты"
	model_holder.visible = true
	scheme.visible = true
	zoom_out_button.visible = true
	zoom_in_button.visible = true
	rod_scroll.set_block_signals(true)
	rod_scroll.value = 0.0
	rod_scroll.set_block_signals(false)
	_rebuild_model()
	_rebuild_scheme()
	_update_parameters()
	_layout()
	var saved_offset: Variant = settings.get("scroll_offset", 0.0)
	if (typeof(saved_offset) == TYPE_INT or typeof(saved_offset) == TYPE_FLOAT) and is_finite(float(saved_offset)):
		rod_scroll.set_block_signals(true)
		rod_scroll.value = clampf(float(saved_offset), 0.0, maxf(0.0, rod_length - _visible_span()))
		rod_scroll.set_block_signals(false)
	_layout_scheme()
	restoring_project = false
	_refresh_project_list()
	_update_save_button()

func _safe_setting_int(value: Variant, minimum: int, maximum: int, fallback: int) -> int:
	if (typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT) or not is_finite(float(value)):
		return fallback
	return int(clampf(float(value), float(minimum), float(maximum)))

func _unit_setting_index(key: String, value: Variant) -> int:
	if value is String:
		for i in range(PARAMETER_UNITS[key].size()):
			if value == PARAMETER_UNITS[key][i][0]:
				return i
	return _safe_setting_int(value, 0, PARAMETER_UNITS[key].size() - 1, 0)

func _step_setting_index(value: Variant) -> int:
	if typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT:
		for i in range(PARAMETER_STEPS.size()):
			if is_equal_approx(float(value), PARAMETER_STEPS[i]):
				return i
	return 0

func _show_no_project() -> void:
	active_project = -1
	model_holder.visible = false
	scheme.visible = false
	rod_scroll.visible = false
	zoom_in_button.visible = false
	zoom_out_button.visible = false
	for button in scheme_buttons:
		button.visible = false
	section_form.visible = false
	parameters_title.text = "Откройте или создайте проект"
	_refresh_project_list()
	_update_save_button()

func _mark_project_changed() -> void:
	if restoring_project or active_project < 0:
		return
	if not bool(open_projects[active_project]["dirty"]):
		open_projects[active_project]["dirty"] = true
		_refresh_project_list()
	_update_save_button()

func _refresh_project_list() -> void:
	for child in projects_list.get_children():
		if child is Label:
			continue
		projects_list.remove_child(child)
		child.queue_free()
	for i in range(open_projects.size()):
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 2)
		projects_list.add_child(row)
		var project_button := Button.new()
		var data: Dictionary = open_projects[i]["data"]
		project_button.text = ("● " if i == active_project else "") + str(data["name"]) + (" *" if open_projects[i]["dirty"] else "")
		project_button.tooltip_text = str(data["name"])
		project_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		project_button.clip_text = true
		project_button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		project_button.pressed.connect(_activate_project.bind(i))
		row.add_child(project_button)
		var close_button := Button.new()
		close_button.text = "×"
		close_button.tooltip_text = "Закрыть проект"
		close_button.pressed.connect(_request_close_project.bind(i))
		row.add_child(close_button)

func _update_save_button() -> void:
	var dirty := active_project >= 0 and bool(open_projects[active_project]["dirty"])
	save_button.disabled = not dirty
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		var color := Color.html("c7cbd0") if state == "disabled" else Color.html("ec7777")
		if state == "hover" or state == "pressed":
			color = Color.html("df5555")
		var style := _box(color)
		style.set_border_width_all(1)
		style.border_color = Color.BLACK
		style.content_margin_left = 6
		style.content_margin_right = 6
		style.content_margin_top = 4
		style.content_margin_bottom = 4
		save_button.add_theme_stylebox_override(state, style)

func _on_file_menu(id: int) -> void:
	match id:
		0: _show_new_project_dialog()
		1: _show_open_dialog()
		2: _save_active_project()
		3:
			if active_project >= 0:
				_start_save(active_project, true, false)
		4:
			if active_project >= 0:
				_request_close_project(active_project)

func _save_active_project() -> void:
	if active_project >= 0:
		_start_save(active_project, false, false)

func _start_save(index: int, save_as: bool, close_after: bool) -> void:
	if index < 0 or index >= open_projects.size():
		return
	if index == active_project:
		_commit_section_input()
		_capture_active_project()
	var path: String = open_projects[index]["path"]
	if path.is_empty() or save_as:
		pending_save_index = index
		close_after_save = close_after
		save_dialog.current_dir = path.get_base_dir() if not path.is_empty() else OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
		save_dialog.current_file = path.get_file() if not path.is_empty() else "project.json"
		save_dialog.popup_centered_ratio(0.75)
	else:
		_write_project_file(index, path, close_after)

func _on_save_file_selected(path: String) -> void:
	if path.get_extension().to_lower() != "json":
		path += ".json"
	var index := pending_save_index
	var should_close := close_after_save
	pending_save_index = -1
	close_after_save = false
	_write_project_file(index, path.simplify_path(), should_close)

func _write_project_file(index: int, path: String, should_close: bool) -> void:
	if index < 0 or index >= open_projects.size():
		closing_application = false
		return
	for i in range(open_projects.size()):
		var existing: String = open_projects[i]["path"]
		if i != index and not existing.is_empty() and existing.simplify_path().to_lower() == path.simplify_path().to_lower():
			closing_application = false
			_show_project_error("Этот файл уже открыт в другом проекте.")
			return
	var error: String = ProjectJSON.write_project(path, open_projects[index]["data"])
	if not error.is_empty():
		closing_application = false
		_show_project_error(error)
		return
	open_projects[index]["path"] = path
	open_projects[index]["dirty"] = false
	_refresh_project_list()
	_update_save_button()
	if should_close:
		_finish_close_decision(index)

func _cancel_pending_save() -> void:
	pending_save_index = -1
	close_after_save = false
	closing_application = false
	exit_project_index = -1

func _show_project_error(message: String) -> void:
	error_dialog.dialog_text = message
	error_dialog.popup_centered()

func _request_close_project(index: int) -> void:
	if index < 0 or index >= open_projects.size():
		closing_application = false
		return
	if index == active_project:
		_commit_section_input()
		_capture_active_project()
	if bool(open_projects[index]["dirty"]):
		pending_close_index = index
		var data: Dictionary = open_projects[index]["data"]
		close_dialog.dialog_text = "Сохранить изменения в проекте «%s»?" % str(data["name"])
		close_dialog.popup_centered()
	else:
		_finish_close_decision(index)

func _save_before_close() -> void:
	var index := pending_close_index
	pending_close_index = -1
	_start_save(index, false, true)

func _on_close_action(action: StringName) -> void:
	if action == &"discard":
		var index := pending_close_index
		pending_close_index = -1
		close_dialog.hide()
		_finish_close_decision(index)

func _cancel_close() -> void:
	pending_close_index = -1
	closing_application = false
	exit_project_index = -1

func _finish_close_decision(index: int) -> void:
	if closing_application:
		exit_project_index = index - 1
		_continue_application_close()
	else:
		_close_project_now(index)

func _close_project_now(index: int) -> void:
	if index < 0 or index >= open_projects.size():
		closing_application = false
		return
	var was_active := index == active_project
	open_projects.remove_at(index)
	if was_active:
		active_project = -1
		if open_projects.is_empty():
			_show_no_project()
		else:
			_activate_project(mini(index, open_projects.size() - 1))
	else:
		if index < active_project:
			active_project -= 1
		_refresh_project_list()
		_update_save_button()
func _continue_application_close() -> void:
	if exit_project_index < 0:
		get_tree().quit()
	else:
		_request_close_project(exit_project_index)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and is_inside_tree() and not closing_application:
		closing_application = true
		exit_project_index = open_projects.size() - 1
		_continue_application_close()
