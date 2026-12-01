extends RefCounted

const Config = preload("res://scripts/workspace/constants.gd")
const RodOverlay = preload("res://scripts/ui/rod_overlay.gd")

var w: Variant

func _init(workspace: Node) -> void:
	w = workspace

func _setup_ui() -> void:
	var layer := CanvasLayer.new()
	w.add_child(layer)
	w.ui = Control.new()
	w.ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	w.ui.theme = w._make_theme()
	layer.add_child(w.ui)
	for i in range(6):
		var edge := ColorRect.new()
		edge.color = Color.html("e2e9ee")
		edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		w.ui.add_child(edge)
		w.frame_edges.append(edge)
	w.rod_overlay = RodOverlay.new()
	w.rod_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	w.ui.add_child(w.rod_overlay)
	w.scheme = Control.new()
	w.scheme.set_script(Config.SchemeScript)
	w.scheme.mouse_filter = Control.MOUSE_FILTER_IGNORE
	w.scheme.clip_contents = true
	w.ui.add_child(w.scheme)
	_setup_view_toolbar()
	var header := PanelContainer.new()
	header.name = "Header"
	header.add_theme_stylebox_override("panel", w._box(Color.html("f9fbfd")))
	w.ui.add_child(header)
	_setup_header(header)
	_setup_side_panels()
	w.rod_controller.setup_hover_tooltip()
	w._setup_validation_popup()
	w._update_parameters()

func _setup_view_toolbar() -> void:
	w.view_toolbar = VBoxContainer.new()
	w.view_toolbar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	w.view_toolbar.add_theme_constant_override("separation", 5)
	w.ui.add_child(w.view_toolbar)
	w.rod_scroll = HScrollBar.new()
	w.rod_scroll.step = 0.0
	w.rod_scroll.custom_minimum_size.y = 8.0
	w.rod_scroll.visible = false
	w._style_rod_scroll()
	w.rod_scroll.value_changed.connect(Callable(w, "_on_rod_scroll_changed"))
	w.view_toolbar.add_child(w.rod_scroll)
	var controls := HBoxContainer.new()
	controls.alignment = BoxContainer.ALIGNMENT_CENTER
	controls.mouse_filter = Control.MOUSE_FILTER_IGNORE
	controls.add_theme_constant_override("separation", 6)
	w.view_toolbar.add_child(controls)
	w.zoom_out_button = Button.new()
	w.zoom_out_button.text = "−"
	w.zoom_out_button.custom_minimum_size.x = 28.0
	w.zoom_out_button.tooltip_text = "Уменьшить масштаб"
	w.zoom_out_button.pressed.connect(Callable(w, "_change_zoom").bind(1))
	controls.add_child(w.zoom_out_button)
	w.zoom_in_button = Button.new()
	w.zoom_in_button.text = "+"
	w.zoom_in_button.custom_minimum_size.x = 28.0
	w.zoom_in_button.tooltip_text = "Увеличить масштаб"
	w.zoom_in_button.pressed.connect(Callable(w, "_change_zoom").bind(-1))
	controls.add_child(w.zoom_in_button)
	w.rotation_button = _view_toggle(controls, "Вращение", "Включи и тяни правой кнопкой мыши по модели")
	w.rotation_button.toggled.connect(Callable(w.rod_controller, "toggle_rotation"))
	w.dimensions_button = _view_toggle(controls, "Реальные размеры", "Показать фактические пропорции участка")
	w.dimensions_button.toggled.connect(Callable(w.rod_controller, "toggle_real_dimensions"))

func _view_toggle(controls: HBoxContainer, caption: String, hint: String) -> Button:
	var button := Button.new()
	button.text = caption
	button.tooltip_text = hint
	button.toggle_mode = true
	var active_style: StyleBoxFlat = w._box(Color("a4c3ea"))
	active_style.set_border_width_all(1)
	active_style.border_color = Color("536d88")
	for side in [SIDE_LEFT, SIDE_RIGHT]:
		active_style.set_content_margin(side, 8.0)
	for side in [SIDE_TOP, SIDE_BOTTOM]:
		active_style.set_content_margin(side, 4.0)
	button.add_theme_stylebox_override("pressed", active_style)
	controls.add_child(button)
	return button

func _setup_header(header: PanelContainer) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	header.add_child(row)
	var icon := TextureRect.new()
	icon.texture = load("res://assets/icons/header_icon.png")
	icon.custom_minimum_size = Vector2(88, 44)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	row.add_child(icon)
	var file_menu := MenuButton.new()
	file_menu.text = "Файл"
	file_menu.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var menu := file_menu.get_popup()
	w.file_menu_popup = menu
	menu.add_item("Новый проект", 0)
	menu.add_item("Открыть проект…", 1)
	menu.add_separator()
	menu.add_item("Сохранить", 2)
	menu.add_item("Сохранить как…", 3)
	menu.add_item("Закрыть проект", 4)
	menu.id_pressed.connect(Callable(w, "_on_file_menu"))
	w.save_button = Button.new()
	w.save_button.icon = load("res://assets/icons/save_icon.svg")
	w.save_button.expand_icon = true
	w.save_button.custom_minimum_size = Vector2(36, 32)
	w.save_button.tooltip_text = "Сохранить проект"
	w.save_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	w.save_button.pressed.connect(Callable(w, "_save_active_project"))
	row.add_child(w.save_button)
	row.add_child(file_menu)
	w.parameters_controller.setup_variables_panel(row)
	w.postprocessor.setup(row)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	var ready_label := Label.new()
	ready_label.text = "Расчёт готов"
	ready_label.add_theme_font_size_override("font_size", 13)
	ready_label.hide()
	row.add_child(ready_label)
	w.postprocessor.ready_label = ready_label
	var calculate := Button.new()
	calculate.text = "Рассчитать"
	calculate.custom_minimum_size = Vector2(120, 32)
	calculate.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	calculate.pressed.connect(Callable(w, "_on_calculate"))
	row.add_child(calculate)

func _setup_side_panels() -> void:
	w.sidebar = Control.new()
	w.sidebar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	w.ui.add_child(w.sidebar)
	w.projects_scroll = ScrollContainer.new()
	w.projects_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	w.sidebar.add_child(w.projects_scroll)
	w.projects_list = VBoxContainer.new()
	w.projects_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	w.projects_list.add_theme_constant_override("separation", 6)
	w.projects_scroll.add_child(w.projects_list)
	var projects_title := Label.new()
	projects_title.text = "Проекты"
	w.projects_list.add_child(projects_title)
	w.sidebar_button = Button.new()
	w.sidebar_button.text = "‹"
	w.sidebar_button.tooltip_text = "Свернуть проекты"
	w.sidebar_button.pressed.connect(Callable(w, "_toggle_sidebar"))
	w.sidebar.add_child(w.sidebar_button)
	w.parameters_panel = PanelContainer.new()
	w.parameters_panel.add_theme_stylebox_override("panel", w._box(Color.html("ecf3fa")))
	w.ui.add_child(w.parameters_panel)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	w.parameters_panel.add_child(scroll)
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 16)
	scroll.add_child(margin)
	var parameters_content := VBoxContainer.new()
	parameters_content.add_theme_constant_override("separation", 10)
	margin.add_child(parameters_content)
	w.parameters_title = Label.new()
	w.parameters_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parameters_content.add_child(w.parameters_title)
	w.section_form = VBoxContainer.new()
	w.section_form.add_theme_constant_override("separation", 6)
	parameters_content.add_child(w.section_form)
	w.node_form = VBoxContainer.new()
	w.node_form.add_theme_constant_override("separation", 6)
	parameters_content.add_child(w.node_form)
	w.parameters_controller.setup_parameter_forms()

func _setup_validation_popup() -> void:
	w.validation_popup = PanelContainer.new()
	w.validation_popup.mouse_filter = Control.MOUSE_FILTER_IGNORE
	w.validation_popup.z_index = 100
	var style: StyleBoxFlat = w._box(Color.html("fff5ef"))
	style.set_border_width_all(1)
	style.border_color = Color.html("a73730")
	style.content_margin_left = 8
	style.content_margin_right = 8
	style.content_margin_top = 5
	style.content_margin_bottom = 5
	w.validation_popup.add_theme_stylebox_override("panel", style)
	w.validation_label = Label.new()
	w.validation_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	w.validation_popup.add_child(w.validation_label)
	w.ui.add_child(w.validation_popup)
	w.validation_popup.hide()
	w.validation_timer = Timer.new()
	w.validation_timer.one_shot = true
	w.validation_timer.timeout.connect(Callable(w.validation_popup, "hide"))
	w.ui.add_child(w.validation_timer)

func _show_parameter_validation(message: String) -> void:
	w.validation_label.text = message
	w.validation_popup.size = w.validation_popup.get_combined_minimum_size()
	var screen_size: Vector2 = w.get_viewport().get_visible_rect().size
	var cursor: Vector2 = w.get_viewport().get_mouse_position()
	var popup_position := cursor + Vector2(16, 20)
	if popup_position.x + w.validation_popup.size.x > screen_size.x:
		popup_position.x = cursor.x - w.validation_popup.size.x - 16
	if popup_position.y + w.validation_popup.size.y > screen_size.y:
		popup_position.y = cursor.y - w.validation_popup.size.y - 16
	w.validation_popup.position = Vector2(
		clampf(popup_position.x, 0.0, maxf(0.0, screen_size.x - w.validation_popup.size.x)),
		clampf(popup_position.y, 0.0, maxf(0.0, screen_size.y - w.validation_popup.size.y))
	)
	w.validation_popup.show()
	w.validation_timer.start(2.5)

func _box(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(4)
	return style

func _style_rod_scroll() -> void:
	w.rod_scroll.add_theme_stylebox_override("scroll", w._box(Color.html("e2e9ee")))
	w.rod_scroll.add_theme_stylebox_override("scroll_focus", StyleBoxEmpty.new())
	for state in ["grabber", "grabber_highlight", "grabber_pressed"]:
		var color := Color.html("a8b8ca") if state == "grabber" else Color.html("8fa6bd")
		w.rod_scroll.add_theme_stylebox_override(state, w._box(color))
	var empty_image := Image.create_empty(1, 1, false, Image.FORMAT_RGBA8)
	empty_image.fill(Color.TRANSPARENT)
	var empty_icon := ImageTexture.create_from_image(empty_image)
	for icon in ["increment", "increment_highlight", "increment_pressed", "decrement", "decrement_highlight", "decrement_pressed"]:
		w.rod_scroll.add_theme_icon_override(icon, empty_icon)

func _make_theme() -> Theme:
	var theme := Theme.new()
	theme.set_color("font_color", "Label", Color.BLACK)
	theme.set_color("font_color", "PopupMenu", Color.BLACK)
	theme.set_color("font_hover_color", "PopupMenu", Color.BLACK)
	theme.set_stylebox("panel", "PopupMenu", w._box(Color.html("f9fbfd")))
	theme.set_stylebox("hover", "PopupMenu", w._box(Color.html("c9d2e5")))
	theme.set_color("font_color", "LineEdit", Color.BLACK)
	theme.set_color("font_selected_color", "LineEdit", Color.BLACK)
	theme.set_color("caret_color", "LineEdit", Color.BLACK)
	for state in ["normal", "focus", "read_only"]:
		var input_style: StyleBoxFlat = w._box(Color.html("f9fbfd"))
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
		var style: StyleBoxFlat = w._box(color)
		style.set_border_width_all(1)
		style.border_color = Color.BLACK
		style.content_margin_left = 8
		style.content_margin_right = 8
		style.content_margin_top = 4
		style.content_margin_bottom = 4
		theme.set_stylebox(state, "Button", style)
	return theme

func _layout() -> void:
	var view_size: Vector2 = w.get_viewport().get_visible_rect().size
	w.ui.size = view_size
	var header: Control = w.ui.get_node("Header") as Control
	header.position = Vector2(4, 4)
	header.size = Vector2(maxf(view_size.x - 8, 0), Config.HEADER_HEIGHT - 8)
	w.parameters_controller.layout_variables_panel(view_size)
	var left_width := minf(190.0, view_size.x * 0.2)
	w.projects_scroll.position = Vector2(12, 12)
	w.projects_scroll.size = Vector2(maxf(left_width - 16, 0), maxf(view_size.y - Config.HEADER_HEIGHT - 24, 0))
	w.sidebar.size = Vector2(left_width + 32, maxf(view_size.y - Config.HEADER_HEIGHT, 0))
	if w.sidebar_tween != null and w.sidebar_tween.is_running():
		w.sidebar_tween.kill()
	w.sidebar.position = Vector2(0 if w.sidebar_expanded else -left_width, Config.HEADER_HEIGHT)
	w.sidebar_button.position = Vector2(left_width, 8)
	w.sidebar_button.size = Vector2(32, 32)
	w._set_frame(0, Rect2(0, 0, view_size.x, 4))
	w._set_frame(1, Rect2(0, maxf(view_size.y - 4, 0), view_size.x, 4))
	w._set_frame(2, Rect2(0, 0, 4, view_size.y))
	w._set_frame(3, Rect2(maxf(view_size.x - 4, 0), 0, 4, view_size.y))
	w._set_frame(5, Rect2(0, Config.HEADER_HEIGHT - 4, view_size.x, 8))
	layout_model(view_size)

func layout_model(view_size: Vector2) -> void:
	var editor_width := minf(250.0, view_size.x * 0.23)
	w.parameters_panel.position = Vector2(view_size.x - editor_width + 4.0, Config.HEADER_HEIGHT + 4.0)
	w.parameters_panel.size = Vector2(maxf(editor_width - 8.0, 0.0), maxf(view_size.y - Config.HEADER_HEIGHT - 8.0, 0.0))
	w.postprocessor.layout(view_size)
	w.frame_edges[4].visible = not w.postprocessor.post_mode
	w._set_frame(4, Rect2(view_size.x - editor_width, Config.HEADER_HEIGHT, 4, maxf(view_size.y - Config.HEADER_HEIGHT, 0)))
	w._layout_scheme()

func _set_frame(index: int, rect: Rect2) -> void:
	w.frame_edges[index].position = rect.position
	w.frame_edges[index].size = rect.size

func _toggle_sidebar() -> void:
	w.sidebar_expanded = not w.sidebar_expanded
	w.sidebar_button.text = "‹" if w.sidebar_expanded else "›"
	w.sidebar_button.tooltip_text = "Свернуть проекты" if w.sidebar_expanded else "Развернуть проекты"
	if w.sidebar_tween != null and w.sidebar_tween.is_running():
		w.sidebar_tween.kill()
	var left_width: float = w.sidebar_button.position.x
	w.sidebar_tween = w.create_tween()
	w.sidebar_tween.tween_method(_set_sidebar_position, w.sidebar.position.x, 0.0 if w.sidebar_expanded else -left_width, 0.2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	w._mark_project_changed()

func _set_sidebar_position(x: float) -> void:
	w.sidebar.position.x = x
	w._layout_scheme()

