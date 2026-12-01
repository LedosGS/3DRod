extends RefCounted

const Config = preload("res://scripts/workspace/constants.gd")
const RodData = Config.RodData

var w: Variant
var letter_pattern := RegEx.new()
var fields: Dictionary = {}
var symbol_labels: Dictionary = {}
var step_rows: Dictionary = {}
var step_selectors: Dictionary = {}
var step_indices: Dictionary = {}
var variable_mode := false
var mode_selector: OptionButton
var variable_values := RodData.VARIABLE_DEFAULTS.duplicate()
var variables_scroll: ScrollContainer

const COPY_VALUE := 1000
const LOWER_ORDER := 1001
const RAISE_ORDER := 1002
const PASTE_VALUE := 1003
var shape_selector: OptionButton
var support_selector: OptionButton
var area_summary: Label
var remove_button: Button
var variables_panel: PanelContainer
var variables_button: Button
var variables_grid: GridContainer

func _init(workspace: Node) -> void:
	w = workspace
	letter_pattern.compile("(?i)(?!e)\\p{L}")

func _new_section_parameters(use_variables: bool = false) -> Dictionary:
	var values: Dictionary = variable_values if use_variables and variable_mode else RodData.VARIABLE_DEFAULTS
	var rod := {"length": values["length"], "area": values["area"], "force": 0.0, "sigma": values["sigma"], "elasticity": values["elasticity"]}
	if use_variables and variable_mode:
		for key in ["length", "area", "sigma", "elasticity"]:
			RodData.set_multiplier(rod, key, 1.0)
	return rod

func setup_parameter_forms() -> void:
	_add_section_input("Длина участка", "length", w.section_form)
	var section_geometry := _framed_group(w.section_form, "Сечение")
	shape_selector = _add_choice(section_geometry, "Форма сечения", ["По площади", "Круг", "Прямоугольник", "Треугольник"])
	shape_selector.item_selected.connect(_on_shape_selected)
	for key in ["area", "radius", "width", "height"]:
		_add_section_input(RodData.LABELS[key], key, section_geometry)
	area_summary = _add_label(section_geometry, "")
	var material := _framed_group(w.section_form, "Материал")
	_add_section_input(RodData.LABELS["sigma"], "sigma", material)
	_add_section_input(RodData.LABELS["elasticity"], "elasticity", material)
	_add_section_input(RodData.LABELS["force"], "force", w.section_form)
	remove_button = Button.new()
	remove_button.text = "Удалить участок"
	remove_button.pressed.connect(Callable(w, "_remove_section"))
	w.section_form.add_child(remove_button)
	support_selector = _add_choice(_framed_group(w.node_form, ""), "Опора", ["Без опоры", "Жёсткая заделка", "Шарнирная опора"])
	support_selector.item_selected.connect(_on_support_selected)
	w.node_force_input = _add_section_input(RodData.LABELS["node_force"], "node_force", w.node_form)

func _add_parameter_frame(parent: Control, background: Color, padding: float) -> PanelContainer:
	var frame := PanelContainer.new()
	var style: StyleBoxFlat = w._box(background)
	style.set_border_width_all(1)
	style.border_color = Color("b9c9da")
	for side in [SIDE_LEFT, SIDE_RIGHT, SIDE_TOP, SIDE_BOTTOM]:
		style.set_content_margin(side, padding)
	frame.add_theme_stylebox_override("panel", style)
	parent.add_child(frame)
	return frame

func _framed_group(parent: VBoxContainer, caption: String) -> VBoxContainer:
	var frame := _add_parameter_frame(parent, Color("e3edf7"), 5.0)
	var contents := VBoxContainer.new()
	contents.add_theme_constant_override("separation", 5)
	frame.add_child(contents)
	if not caption.is_empty():
		_add_label(contents, caption)
	return contents

func _add_label(parent: Control, caption: String) -> Label:
	var label := Label.new()
	label.text = caption
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(label)
	return label

func _add_choice(form: VBoxContainer, caption: String, options: Array) -> OptionButton:
	_add_label(form, caption)
	var choice := OptionButton.new()
	choice.fit_to_longest_item = false
	for option in options:
		choice.add_item(option)
	form.add_child(choice)
	return choice

func _make_number_input() -> SpinBox:
	var input := SpinBox.new()
	input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	input.step = 0.0
	input.custom_arrow_step = 1.0
	input.select_all_on_focus = true
	input.allow_greater = true
	input.allow_lesser = true
	var editor := input.get_line_edit()
	editor.context_menu_enabled = false
	var menu := PopupMenu.new()
	menu.name = "NumberMenu"
	editor.add_child(menu)
	menu.add_item("Копировать", COPY_VALUE)
	menu.add_item("Вставить", PASTE_VALUE)
	menu.add_separator()
	menu.add_item("Понизить на порядок", LOWER_ORDER)
	menu.add_item("Повысить на порядок", RAISE_ORDER)
	menu.id_pressed.connect(_number_menu_action.bind(input))
	editor.gui_input.connect(_open_number_menu.bind(editor, menu))
	input.get_line_edit().focus_entered.connect(_show_editing_precision.bind(input), CONNECT_DEFERRED)
	input.get_line_edit().text_changed.connect(Callable(w, "_on_parameter_text_changed").bind(input))
	input.get_line_edit().focus_exited.connect(Callable(w, "_on_parameter_focus_exited"))
	input.get_line_edit().text_submitted.connect(Callable(w, "_on_parameter_text_submitted"))
	input.get_line_edit().focus_exited.connect(_sync_number_text.bind(input), CONNECT_DEFERRED)
	input.get_line_edit().text_submitted.connect(_sync_number_text.bind(input).unbind(1), CONNECT_DEFERRED)
	return input

func _open_number_menu(event: InputEvent, editor: LineEdit, menu: PopupMenu) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		editor.accept_event()
		menu.position = Vector2i(editor.get_screen_position() + event.position)
		menu.popup()

func _number_menu_action(id: int, input: SpinBox) -> void:
	var editor := input.get_line_edit()
	if id == COPY_VALUE:
		DisplayServer.clipboard_set(editor.get_selected_text() if editor.has_selection() else editor.text)
	elif id == PASTE_VALUE:
		editor.grab_focus()
		editor.menu_option(LineEdit.MENU_PASTE)
	elif id in [LOWER_ORDER, RAISE_ORDER]:
		input.apply()
		input.value *= 0.1 if id == LOWER_ORDER else 10.0

func _add_section_input(caption: String, key: String, parent: VBoxContainer) -> SpinBox:
	var frame := _add_parameter_frame(parent, Color("f6faff"), 6.0)
	var form := VBoxContainer.new()
	form.add_theme_constant_override("separation", 4)
	frame.add_child(form)
	fields[key] = frame
	_add_label(form, caption)
	var row := HBoxContainer.new()
	form.add_child(row)
	var input := _make_number_input()
	input.value_changed.connect(Callable(w, "_on_section_parameter_changed").bind(key))
	row.add_child(input)
	w.parameter_inputs[key] = input
	w.parameter_unit_indices[key] = 0
	var units := OptionButton.new()
	units.tooltip_text = "Единица измерения"
	for unit in Config.PARAMETER_UNITS[key]:
		units.add_item(unit[0])
	units.item_selected.connect(Callable(w, "_on_parameter_unit_selected").bind(key))
	w.parameter_unit_selectors[key] = units
	row.add_child(units)
	var symbol := Label.new()
	row.add_child(symbol)
	symbol_labels[key] = symbol
	var step_row := HBoxContainer.new()
	form.add_child(step_row)
	var step_label := _add_label(step_row, "Шаг")
	step_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	var steps := OptionButton.new()
	for step in Config.PARAMETER_STEPS:
		steps.add_item(String.num(step, 2))
	steps.tooltip_text = "Шаг стрелок в поле значения"
	steps.item_selected.connect(_on_step_selected.bind(key))
	step_row.add_child(steps)
	step_rows[key] = step_row
	step_selectors[key] = steps
	step_indices[key] = 0
	if key in ["force", "node_force"]:
		var direction := _add_force_direction(form, input)
		direction.toggled.connect(func(_left: bool):
			_update_direction_label(input)
			_on_section_parameter_changed(input.value, key))
	return input

func _add_force_direction(parent: Control, input: SpinBox) -> Button:
	var direction := Button.new()
	direction.toggle_mode = true
	direction.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	parent.add_child(direction)
	input.set_meta("force_direction", direction)
	_update_direction_label(input)
	return direction

func _update_direction_label(input: SpinBox) -> void:
	var direction: Button = input.get_meta("force_direction")
	direction.text = "←" if direction.button_pressed else "→"
	direction.tooltip_text = "Изменить направление"

func _set_force_direction(input: SpinBox, signed_value: float) -> void:
	if input.has_meta("force_direction"):
		var direction: Button = input.get_meta("force_direction")
		direction.set_pressed_no_signal(signed_value < 0.0)
		_update_direction_label(input)

func _signed_input(input: SpinBox, value: float) -> float:
	if not input.has_meta("force_direction"):
		return value
	var direction: Button = input.get_meta("force_direction")
	if value < 0.0:
		_set_force_direction(input, value)
	return -absf(value) if direction.button_pressed else absf(value)

func _unit_factor(key: String) -> float:
	return float(Config.PARAMETER_UNITS[key][w.parameter_unit_indices[key]][1])

func _on_parameter_unit_selected(index: int, key: String) -> void:
	w._commit_section_input()
	w.parameter_unit_indices[key] = index
	_refresh_parameter_input(key)
	w._mark_project_changed()

func restore_step(key: String, value: Variant) -> void:
	var index := 0
	if typeof(value) in [TYPE_INT, TYPE_FLOAT]:
		for i in range(Config.PARAMETER_STEPS.size()):
			if is_equal_approx(float(value), Config.PARAMETER_STEPS[i]):
				index = i
				break
	step_indices[key] = index

func _on_step_selected(index: int, key: String) -> void:
	w._commit_section_input()
	step_indices[key] = index
	w.parameter_inputs[key].custom_arrow_step = Config.PARAMETER_STEPS[index]
	w._mark_project_changed()

func _refresh_parameter_input(key: String) -> void:
	var input: SpinBox = w.parameter_inputs[key]
	var record := _selected_record(key)
	var units: OptionButton = w.parameter_unit_selectors[key]
	units.select(w.parameter_unit_indices[key])
	units.visible = not variable_mode
	step_rows[key].visible = not variable_mode
	step_selectors[key].select(step_indices[key])
	input.custom_arrow_step = 1.0 if variable_mode else Config.PARAMETER_STEPS[step_indices[key]]
	var symbol: Label = symbol_labels[key]
	symbol.visible = variable_mode
	symbol.text = "× " + RodData.SYMBOLS[key]
	input.tooltip_text = "Множитель переменной" if variable_mode else ""
	var value := RodData.multiplier(record, key, variable_values[key]) if variable_mode else RodData.value(record, key) / _unit_factor(key)
	_set_force_direction(input, value)
	_show_number(input, value)
	_sync_number_text.call_deferred(input)

func _selected_record(key: String) -> Dictionary:
	if key == "node_force":
		return w.point_parameters[w.selected_index - 1]
	return w.section_parameters[w.selected_index - 1]

func _number_text(value: float, editing: bool = false) -> String:
	var magnitude := absf(value)
	if value == 0.0 or (magnitude >= 1.0e-5 and magnitude < 1.0e6):
		return String.num(value, 16 if editing else 8)
	if editing:
		return String.num_scientific(value)
	var exponent := clampi(floori(log(magnitude) / log(10.0)), -308, 308)
	var mantissa := String.num(value / pow(10.0, exponent), 5)
	return "%se%d" % [mantissa, exponent]

func _show_number(input: SpinBox, value: float) -> void:
	input.set_value_no_signal(absf(value) if input.has_meta("force_direction") else value)
	var editor := input.get_line_edit()
	editor.text = _number_text(input.value, editor.has_focus())

func _sync_number_text(input: SpinBox) -> void:
	if is_instance_valid(input) and w.pending_parameter_input != input:
		var editor := input.get_line_edit()
		editor.text = _number_text(input.value, editor.has_focus())

func _show_editing_precision(input: SpinBox) -> void:
	if not is_instance_valid(input) or not input.get_line_edit().has_focus() or w.pending_parameter_input == input:
		return
	_sync_number_text(input)
	input.get_line_edit().select_all()

func _on_section_parameter_changed(value: float, key: String) -> void:
	if w.active_project < 0 or w.restoring_project:
		return
	if (key == "node_force") != (w.selected_kind == "point"):
		return
	var record := _selected_record(key)
	var input: SpinBox = w.parameter_inputs[key]
	var factor: float = variable_values[key] if variable_mode else _unit_factor(key)
	var previous := RodData.multiplier(record, key, factor) if variable_mode else RodData.value(record, key) / factor
	value = _signed_input(input, value)
	if _unchanged_input(input, value, previous):
		return
	var resolved := value * factor
	var problem := _parameter_problem(key, resolved, record)
	if problem.is_empty() and value < 0.0 and key in ["sigma", "elasticity"]:
		problem = "Множитель не может быть отрицательным"
	if not problem.is_empty():
		_reject_input(input, previous, problem)
		return
	_write_parameter(record, key, resolved, value if variable_mode else null)
	if key in RodData.DIMENSIONS:
		_update_area_summary(record)
	_finish_value_change(input, value)

func _parameter_problem(key: String, value: float, record: Dictionary = {}) -> String:
	if not is_finite(value):
		return "Введите конечное число"
	var limit := RodData.limit(key)
	if absf(value) > limit:
		return "Максимум: %s %s" % [_number_text(limit), _base_unit(key)]
	if value < 0.0 and (RodData.is_geometry(key) or key in ["sigma", "elasticity"]):
		return "%s: значение не может быть отрицательным" % RodData.LABELS[key]
	if RodData.is_geometry(key) and value < RodData.MIN_GEOMETRY:
		return "%s: значение должно быть больше нуля" % RodData.LABELS[key]
	if key in RodData.DIMENSIONS and not record.is_empty():
		var candidate := record.duplicate()
		candidate[key] = value
		var area := RodData.section_area(candidate)
		if area > RodData.MAX_AREA or area < RodData.MIN_GEOMETRY:
			return "Площадь сечения должна быть больше нуля и не превышать 1000 м²"
	return ""

func _write_parameter(record: Dictionary, key: String, value: float, coefficient: Variant) -> void:
	record[RodData.field(key)] = value
	RodData.set_multiplier(record, key, coefficient)
	if key in RodData.DIMENSIONS:
		record["area"] = RodData.section_area(record)
		RodData.set_multiplier(record, "area", null)

func _unchanged_input(input: SpinBox, value: float, previous: float) -> bool:
	_sync_number_text.call_deferred(input)
	if value != previous and (w.pending_parameter_input == input or value not in [float(_number_text(previous)), float(_number_text(previous, true))]):
		return false
	_show_number(input, previous)
	if w.pending_parameter_input == input:
		w._set_parameter_edit_pending(false)
	return true

func _reject_input(input: SpinBox, previous: float, message: String) -> void:
	_set_force_direction(input, previous)
	_show_number(input, previous)
	w._show_parameter_validation(message)
	w._set_parameter_edit_pending(false)

func _finish_value_change(input: SpinBox, value: float) -> void:
	_show_number(input, value)
	w._rebuild_model()
	w._layout_scheme()
	w._set_parameter_edit_pending(false)
	w._mark_project_changed()

func _base_unit(key: String) -> String:
	if key in ["sigma", "elasticity"]:
		return "Па"
	return Config.PARAMETER_UNITS[key][0][0]

func _on_parameter_text_changed(text: String, input: SpinBox) -> void:
	var editor := input.get_line_edit()
	if not editor.has_focus() or w.active_project < 0 or w.restoring_project:
		return
	var matches := letter_pattern.search_all(text)
	if not matches.is_empty():
		var caret := editor.caret_column
		var removed_before := 0
		for letter in matches:
			if letter.get_start() < caret:
				removed_before += mini(letter.get_end(), caret) - letter.get_start()
		var cleaned := letter_pattern.sub(text, "", true)
		editor.text = cleaned
		editor.caret_column = clampi(caret - removed_before, 0, cleaned.length())
		w._show_parameter_validation("Введите число")
	w.pending_parameter_input = input
	w._set_parameter_edit_pending(true)

func _on_parameter_focus_exited() -> void:
	w.call_deferred("_finish_pending_parameter_edit")

func _on_parameter_text_submitted(_text: String) -> void:
	w.call_deferred("_finish_pending_parameter_edit")

func _finish_pending_parameter_edit() -> void:
	w._set_parameter_edit_pending(false)

func _set_parameter_edit_pending(pending: bool) -> void:
	if not pending:
		w.pending_parameter_input = null
	if w.parameter_edit_pending == pending:
		return
	w.parameter_edit_pending = pending
	if w.active_project >= 0:
		w._refresh_project_list()
		w._update_save_button()

func _commit_section_input() -> void:
	if w.selected_kind != "section" and w.selected_kind != "point":
		return
	var edited_input: SpinBox = w.pending_parameter_input
	if is_instance_valid(edited_input):
		edited_input.apply()
		if edited_input.get_line_edit().has_focus():
			edited_input.get_line_edit().release_focus()
	for input in w.parameter_inputs.values():
		if input != edited_input and input.get_line_edit().has_focus():
			input.apply()
			input.get_line_edit().release_focus()
	w._set_parameter_edit_pending(false)

func _select_item(kind: String, index: int) -> void:
	w._commit_section_input()
	var changed: bool = w.selected_kind != kind or w.selected_index != index
	w.selected_kind = kind
	w.selected_index = index
	w._update_parameters()
	if changed:
		w.rod_controller.update_section_highlight()
		w._mark_project_changed()

func _update_parameters() -> void:
	if w.selected_kind == "point":
		w.parameters_title.text = "Параметры узла %d" % w.selected_index
		w.section_form.visible = false
		w.node_form.visible = true
		var endpoint: bool = w.selected_index == 1 or w.selected_index == w.section_count + 1
		var point: Dictionary = w.point_parameters[w.selected_index - 1]
		support_selector.select(RodData.SUPPORTS.find(RodData.support(point, endpoint)))
		w._refresh_parameter_input("node_force")
	else:
		w.parameters_title.text = "Параметры участка %d" % w.selected_index
		w.section_form.visible = true
		w.node_form.visible = false
		var rod: Dictionary = w.section_parameters[w.selected_index - 1]
		var section_shape := RodData.shape(rod)
		var shape_fields := RodData.shape_fields(section_shape)
		shape_selector.select(RodData.SHAPES.find(section_shape))
		for key in RodData.SECTION_FIELDS:
			var visible: bool = (key != "area" and key not in RodData.DIMENSIONS) or key in shape_fields
			fields[key].visible = visible
			if visible:
				w._refresh_parameter_input(key)
		_update_area_summary(rod)
		remove_button.disabled = w.section_count <= Config.MIN_SECTIONS
		remove_button.tooltip_text = "В проекте должен остаться один участок" if remove_button.disabled else ""

func _update_area_summary(rod: Dictionary) -> void:
	area_summary.visible = RodData.shape(rod) != "area"
	area_summary.text = "Площадь: %s м²" % _number_text(RodData.section_area(rod))

func _on_shape_selected(index: int) -> void:
	w._commit_section_input()
	var rod: Dictionary = w.section_parameters[w.selected_index - 1]
	var area := RodData.section_area(rod)
	var section_shape: String = RodData.SHAPES[index]
	var candidate := rod.duplicate(true)
	candidate["shape"] = section_shape
	candidate["area"] = area
	for key in RodData.shape_fields(section_shape):
		if candidate.has(key):
			continue
		match key:
			"radius": candidate[key] = sqrt(area / PI)
			"width", "height": candidate[key] = sqrt(area * (2.0 if section_shape == "triangle" else 1.0))
	var new_area := RodData.section_area(candidate)
	if section_shape != "area" and (new_area > RodData.MAX_AREA or new_area < RodData.MIN_GEOMETRY):
		shape_selector.select(RodData.SHAPES.find(RodData.shape(rod)))
		w._show_parameter_validation("Площадь выбранного сечения выходит за допустимые пределы")
		return
	candidate["area"] = new_area
	rod.merge(candidate, true)
	if new_area != area:
		RodData.set_multiplier(rod, "area", null)
	w._update_parameters()
	w._rebuild_model()
	refresh_variables()
	w._mark_project_changed()

func _on_support_selected(index: int) -> void:
	w._commit_section_input()
	w.point_parameters[w.selected_index - 1]["support"] = RodData.SUPPORTS[index]
	w._rebuild_model()
	w._mark_project_changed()

func setup_variables_panel(header: HBoxContainer) -> void:
	variables_button = Button.new()
	variables_button.text = "Таблица"
	variables_button.toggle_mode = true
	variables_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	variables_button.toggled.connect(_toggle_variables)
	header.add_child(variables_button)

	variables_panel = PanelContainer.new()
	variables_panel.visible = false
	variables_panel.z_index = 10
	var style: StyleBoxFlat = w._box(Color.html("f9fbfd"))
	style.set_border_width_all(1)
	style.border_color = Color.html("8093a8")
	variables_panel.add_theme_stylebox_override("panel", style)
	w.ui.add_child(variables_panel)
	var margin := MarginContainer.new()
	for side in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 12)
	variables_panel.add_child(margin)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 8)
	margin.add_child(content)
	mode_selector = OptionButton.new()
	mode_selector.add_item("Метрическая система")
	mode_selector.add_item("Переменные")
	mode_selector.item_selected.connect(_set_variable_mode)
	content.add_child(mode_selector)
	variables_scroll = ScrollContainer.new()
	variables_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(variables_scroll)
	variables_grid = GridContainer.new()
	variables_grid.columns = 3
	variables_grid.add_theme_constant_override("h_separation", 12)
	variables_grid.add_theme_constant_override("v_separation", 5)
	variables_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	variables_scroll.add_child(variables_grid)

func layout_variables_panel(view_size: Vector2) -> void:
	var panel_width := minf(580.0, maxf(0.0, view_size.x - 16.0))
	variables_panel.position = Vector2((view_size.x - panel_width) / 2.0, Config.HEADER_HEIGHT + 4.0)
	var preferred_height := 400.0 if variable_mode else mode_selector.get_combined_minimum_size().y + 24.0
	variables_panel.size = Vector2(panel_width, minf(preferred_height, maxf(0.0, view_size.y - Config.HEADER_HEIGHT - 12.0)))

func _toggle_variables(open: bool) -> void:
	w._commit_section_input()
	variables_panel.visible = open
	if open:
		refresh_variables()

func _set_variable_mode(mode: int) -> void:
	w._commit_section_input()
	variable_mode = mode == 1
	if variable_mode:
		_ensure_variable_bases()
	w._update_parameters()
	w.rod_controller._update_camera()
	refresh_variables()
	w._mark_project_changed()

func restore_variables(settings: Dictionary) -> void:
	variable_mode = settings.get("variable_mode", false) == true
	variable_values = RodData.VARIABLE_DEFAULTS.duplicate()
	var saved: Variant = settings.get("variable_values", {})
	if saved is Dictionary:
		for key in RodData.VARIABLE_DEFAULTS:
			var value: Variant = saved.get(key)
			if typeof(value) in [TYPE_INT, TYPE_FLOAT] and _parameter_problem(key, float(value)).is_empty():
				variable_values[key] = float(value)
	# Older projects stored one variable value per element. Their resolved values
	# are kept and become multipliers of the common bases.
	for record in w.section_parameters:
		record.erase("variables")
	for record in w.point_parameters:
		record.erase("variables")
	if variable_mode:
		_ensure_variable_bases()

func _variable_records(key: String) -> Array[Dictionary]:
	if key == "node_force":
		return w.point_parameters
	if key != "area" and key not in RodData.DIMENSIONS:
		return w.section_parameters
	var sections: Array[Dictionary] = []
	for rod in w.section_parameters:
		if key in RodData.shape_fields(RodData.shape(rod)):
			sections.append(rod)
	return sections

func _ensure_variable_bases() -> void:
	for key in variable_values:
		var base: float = variable_values[key]
		for record in _variable_records(key):
			var resolved := RodData.value(record, key)
			if resolved != 0.0 and (base == 0.0 or not is_finite(resolved / base)):
				variable_values[key] = RodData.VARIABLE_DEFAULTS[key]
				break

func refresh_variables() -> void:
	var has_project: bool = w.active_project >= 0
	variables_button.disabled = not has_project or w.postprocessor.post_mode
	if not has_project:
		variables_button.set_pressed_no_signal(false)
		variables_panel.hide()
	if not variables_panel.visible:
		return
	mode_selector.select(1 if variable_mode else 0)
	variables_scroll.visible = variable_mode
	layout_variables_panel(w.get_viewport().get_visible_rect().size)
	variables_panel.move_to_front()
	w.validation_popup.move_to_front()
	for child in variables_grid.get_children():
		variables_grid.remove_child(child)
		child.queue_free()
	if not variable_mode:
		return
	for title in ["Переменная", "Параметр", "Значение"]:
		var heading := _add_label(variables_grid, title)
		heading.autowrap_mode = TextServer.AUTOWRAP_OFF
	for key in RodData.SECTION_FIELDS + ["node_force"]:
		if not _variable_records(key).is_empty():
			_add_variable_row(key)

func _add_variable_row(key: String) -> void:
	var symbol := _add_label(variables_grid, RodData.SYMBOLS[key])
	symbol.autowrap_mode = TextServer.AUTOWRAP_OFF
	var caption := _add_label(variables_grid, RodData.LABELS[key])
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	caption.custom_minimum_size.x = 165.0
	var input := _make_number_input()
	input.custom_minimum_size.x = 125.0
	var unit: Array = Config.PARAMETER_UNITS[key][0]
	input.tooltip_text = "Общее значение переменной в %s" % unit[0]
	var row := HBoxContainer.new()
	_add_parameter_frame(variables_grid, Color("f6faff"), 3.0).add_child(row)
	row.add_child(input)
	var factor := float(unit[1])
	if key in ["force", "node_force"]:
		var direction := _add_force_direction(row, input)
		direction.toggled.connect(func(_left: bool):
			_update_direction_label(input)
			_on_table_value_changed(input.value, key, input, factor))
	var value: float = variable_values[key] / factor
	_set_force_direction(input, value)
	_show_number(input, value)
	input.value_changed.connect(_on_table_value_changed.bind(key, input, factor))

func _on_table_value_changed(value: float, key: String, input: SpinBox, factor: float) -> void:
	if w.active_project < 0 or w.restoring_project or not variable_mode:
		return
	var base: float = variable_values[key]
	var previous := base / factor
	value = _signed_input(input, value)
	if _unchanged_input(input, value, previous):
		return
	var new_base := value * factor
	var problem := _parameter_problem(key, new_base)
	if not problem.is_empty():
		_reject_input(input, previous, problem)
		return
	var records := _variable_records(key)
	var multipliers := PackedFloat64Array()
	for record in records:
		var coefficient := RodData.multiplier(record, key, base)
		problem = _parameter_problem(key, coefficient * new_base, record)
		if not problem.is_empty():
			_reject_input(input, previous, problem)
			return
		multipliers.append(coefficient)
	# Validate every affected element before changing any of them.
	variable_values[key] = new_base
	for i in range(records.size()):
		_write_parameter(records[i], key, multipliers[i] * new_base, multipliers[i])
	if w.selected_kind == "section" and key in RodData.DIMENSIONS:
		_update_area_summary(w.section_parameters[w.selected_index - 1])
	_finish_value_change(input, value)

func _on_calculate() -> void:
	w.postprocessor.calculate()

