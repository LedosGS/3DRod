extends RefCounted

const Config = preload("res://scripts/workspace/constants.gd")
const RodData = Config.RodData

var w: Variant
var letter_pattern := RegEx.new()
var fields: Dictionary = {}
var symbolic_labels: Dictionary = {}
var scale_controls: Dictionary = {}
var shape_selector: OptionButton
var support_selector: OptionButton
var area_summary: Label
var remove_button: Button
var variables_panel: PanelContainer
var variables_button: Button
var variables_grid: GridContainer
var variables_empty: Label

func _init(workspace: Node) -> void:
	w = workspace
	letter_pattern.compile("\\p{L}")

func _new_section_parameters() -> Dictionary:
	return {"length": 1.0, "area": 0.3, "force": 0.0, "sigma": 0.0, "elasticity": 0.0}

func setup_parameter_forms() -> void:
	_add_section_input("Длина участка", "length", w.section_form)
	var section_geometry := _framed_group(w.section_form, "Сечение")
	shape_selector = _add_choice(section_geometry, "Форма сечения", ["По площади", "Круг", "Прямоугольник", "Треугольник"])
	shape_selector.item_selected.connect(_on_shape_selected)
	for key in ["area", "radius", "width", "height"]:
		_add_section_input(RodData.LABELS[key], key, section_geometry)
	area_summary = _add_label(section_geometry, "")
	var material := _framed_group(w.section_form, "Материал")
	_add_section_input(RodData.LABELS["sigma"], "sigma", material).tooltip_text = "0 — не задано"
	_add_section_input(RodData.LABELS["elasticity"], "elasticity", material).tooltip_text = "0 — не задано"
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
	input.get_line_edit().focus_entered.connect(_show_editing_precision.bind(input), CONNECT_DEFERRED)
	input.get_line_edit().text_changed.connect(Callable(w, "_on_parameter_text_changed").bind(input))
	input.get_line_edit().focus_exited.connect(Callable(w, "_on_parameter_focus_exited"))
	input.get_line_edit().text_submitted.connect(Callable(w, "_on_parameter_text_submitted"))
	input.get_line_edit().focus_exited.connect(_sync_number_text.bind(input), CONNECT_DEFERRED)
	input.get_line_edit().text_submitted.connect(_sync_number_text.bind(input).unbind(1), CONNECT_DEFERRED)
	return input

func _add_section_input(caption: String, key: String, parent: VBoxContainer) -> SpinBox:
	var frame := _add_parameter_frame(parent, Color("f6faff"), 6.0)
	var form := VBoxContainer.new()
	form.add_theme_constant_override("separation", 4)
	frame.add_child(form)
	fields[key] = frame
	_add_label(form, caption)
	var input := _make_number_input()
	input.value_changed.connect(Callable(w, "_on_section_parameter_changed").bind(key))
	form.add_child(input)
	symbolic_labels[key] = _add_label(form, "")
	w.parameter_inputs[key] = input
	w.parameter_unit_indices[key] = 0
	w.parameter_step_indices[key] = 0
	var choices := HBoxContainer.new()
	choices.add_theme_constant_override("separation", 4)
	form.add_child(choices)
	var units := OptionButton.new()
	units.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	units.fit_to_longest_item = false
	units.tooltip_text = "Единица измерения"
	for unit in Config.PARAMETER_UNITS[key]:
		units.add_item(unit[0])
	units.add_item("Безразмерная")
	units.set_item_tooltip(units.item_count - 1, "Значение можно задать в таблице «Переменные»")
	units.select(0)
	units.item_selected.connect(Callable(w, "_on_parameter_unit_selected").bind(key))
	w.parameter_unit_selectors[key] = units
	choices.add_child(units)
	var steps := OptionButton.new()
	steps.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	steps.tooltip_text = "Шаг стрелок справа от поля"
	for caption_text in ["1", "0.1", "0.01"]:
		steps.add_item(caption_text)
	steps.select(0)
	steps.item_selected.connect(Callable(w, "_on_parameter_step_selected").bind(key))
	w.parameter_step_selectors[key] = steps
	choices.add_child(steps)
	var scale_buttons := HBoxContainer.new()
	scale_controls[key] = scale_buttons
	scale_buttons.add_theme_constant_override("separation", 4)
	form.add_child(scale_buttons)
	for multiplier in [10.0, 0.1]:
		var button := Button.new()
		button.text = "×10" if multiplier > 1.0 else "÷10"
		button.tooltip_text = "Умножить значение на 10" if multiplier > 1.0 else "Разделить значение на 10"
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(Callable(w, "_scale_parameter").bind(key, multiplier))
		scale_buttons.add_child(button)
	if key in ["force", "node_force"]:
		_add_label(form, "− влево, + вправо")
	return input

func _unit_factor(key: String) -> float:
	return float(Config.PARAMETER_UNITS[key][w.parameter_unit_indices[key]][1])

func _on_parameter_unit_selected(index: int, key: String) -> void:
	w._commit_section_input()
	var record := _selected_record(key)
	var was_symbolic := RodData.is_symbolic(record, key)
	var symbolic: bool = index == Config.PARAMETER_UNITS[key].size()
	var symbols: Variant = record.get("symbols", {})
	if not symbols is Dictionary:
		symbols = {}
	if symbolic:
		symbols[key] = true
	else:
		symbols.erase(key)
		w.parameter_unit_indices[key] = index
	if symbols.is_empty():
		record.erase("symbols")
	else:
		record["symbols"] = symbols
	_refresh_parameter_input(key)
	if was_symbolic != symbolic:
		w._rebuild_model()
		refresh_variables()
	w._mark_project_changed()

func _on_parameter_step_selected(index: int, key: String) -> void:
	w._commit_section_input()
	var input: SpinBox = w.parameter_inputs[key]
	input.custom_arrow_step = Config.PARAMETER_STEPS[index]
	w.parameter_step_indices[key] = index
	w._mark_project_changed()

func _scale_parameter(key: String, multiplier: float) -> void:
	w._commit_section_input()
	var input: SpinBox = w.parameter_inputs[key]
	input.value *= multiplier

func _refresh_parameter_input(key: String) -> void:
	var input: SpinBox = w.parameter_inputs[key]
	var record := _selected_record(key)
	var symbolic := RodData.is_symbolic(record, key)
	var units: OptionButton = w.parameter_unit_selectors[key]
	var steps: OptionButton = w.parameter_step_selectors[key]
	units.select(Config.PARAMETER_UNITS[key].size() if symbolic else w.parameter_unit_indices[key])
	input.visible = not symbolic
	steps.visible = not symbolic
	scale_controls[key].visible = not symbolic
	var symbol_label: Label = symbolic_labels[key]
	symbol_label.visible = symbolic
	if symbolic:
		symbol_label.text = "%s · таблица «Переменные»" % RodData.symbol(key, w.selected_index - 1)
	var factor: float = w._unit_factor(key)
	_configure_input(input, RodData.value(record, key), RodData.limit(key), factor)

func _configure_input(input: SpinBox, value: float, limit: float, factor: float) -> void:
	input.set_block_signals(true)
	input.min_value = -limit / factor
	input.max_value = maxf(limit, value) / factor
	_show_number(input, value / factor)
	input.set_block_signals(false)

func _selected_record(key: String) -> Dictionary:
	if key == "node_force":
		return w.point_parameters[w.selected_index - 1]
	return w.section_parameters[w.selected_index - 1]

func _number_text(value: float, editing: bool = false) -> String:
	var text := String.num(value, 16 if editing else 8)
	if value == 0.0 or float(text) != 0.0:
		return text
	# Keep small nonzero values distinguishable from zero in any unit.
	var scientific := String.num_scientific(value)
	if editing:
		return scientific
	var parts := scientific.to_lower().split("e")
	return "%se%s" % [String.num(float(parts[0]), 8), parts[1]] if parts.size() == 2 else text

func _show_number(input: SpinBox, value: float) -> void:
	input.set_value_no_signal(value)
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
	_save_number(_selected_record(key), key, value, w._unit_factor(key), w.parameter_inputs[key])

func _save_number(record: Dictionary, key: String, value: float, factor: float, input: SpinBox) -> void:
	_sync_number_text.call_deferred(input)
	var previous := RodData.value(record, key)
	if not is_finite(value):
		_show_number(input, previous / factor)
		w._show_parameter_validation("Введи конечное число")
		w._set_parameter_edit_pending(false)
		return
	var canonical := value * factor
	var original := previous / factor
	var same_value := value == original
	if w.pending_parameter_input != input and not same_value:
		same_value = value == float(_number_text(original)) or value == float(_number_text(original, true))
	if same_value:
		_show_number(input, previous / factor)
		if w.pending_parameter_input == input:
			w._set_parameter_edit_pending(false)
		return
	var limit := RodData.limit(key)
	var message := ""
	if absf(canonical) > limit and not is_equal_approx(absf(canonical), limit):
		message = "Максимум: %s %s" % [_number_text(limit), _base_unit(key)]
	elif (RodData.is_geometry(key) or key in ["sigma", "elasticity"]) and canonical < 0.0:
		message = "%s: значение не может быть отрицательным" % RodData.LABELS[key]
	elif RodData.is_geometry(key) and canonical < RodData.MIN_GEOMETRY:
		message = "%s: значение должно быть больше нуля" % RodData.LABELS[key]
	canonical = clampf(canonical, -limit, limit)
	var data_key := "force" if key == "node_force" else key
	if message.is_empty() and key in RodData.DIMENSIONS:
		var candidate := record.duplicate()
		candidate[data_key] = canonical
		var area := RodData.section_area(candidate)
		if area > RodData.MAX_AREA or area < RodData.MIN_GEOMETRY:
			message = "Площадь сечения должна быть больше нуля и не превышать 1000 м²"
	if not message.is_empty():
		_show_number(input, previous / factor)
		w._show_parameter_validation(message)
		w._set_parameter_edit_pending(false)
		return
	record[data_key] = canonical
	if key in RodData.DIMENSIONS:
		record["area"] = RodData.section_area(record)
		if w.selected_kind == "section":
			_update_area_summary(w.section_parameters[w.selected_index - 1])
	_show_number(input, canonical / factor)
	w._rebuild_model()
	w._layout_scheme()
	w._set_parameter_edit_pending(false)
	w._mark_project_changed()

func _base_unit(key: String) -> String:
	if key in ["sigma", "elasticity"]:
		return "Па"
	return Config.PARAMETER_UNITS[key][0][0]

func _on_parameter_text_changed(text: String, input: SpinBox) -> void:
	if input.get_line_edit().has_focus() and w.active_project >= 0 and not w.restoring_project:
		var editor := input.get_line_edit()
		var matches := letter_pattern.search_all(text)
		if not matches.is_empty():
			var caret := editor.caret_column
			var removed_before := 0
			for result in matches:
				if result.get_start() < caret:
					removed_before += mini(result.get_end(), caret) - result.get_start()
			var cleaned := letter_pattern.sub(text, "", true)
			editor.text = cleaned
			editor.caret_column = clampi(caret - removed_before, 0, cleaned.length())
			w._show_parameter_validation("Буквы вводить нельзя")
			if cleaned == _number_text(input.value, true):
				return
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
	var candidate := rod.duplicate()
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
	variables_button.text = "Переменные"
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
	var scroll := ScrollContainer.new()
	margin.add_child(scroll)
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(content)
	variables_empty = _add_label(content, "Выбери «Безразмерная» в списке единиц у нужного параметра.")
	variables_grid = GridContainer.new()
	variables_grid.columns = 3
	variables_grid.add_theme_constant_override("h_separation", 12)
	variables_grid.add_theme_constant_override("v_separation", 5)
	content.add_child(variables_grid)

func layout_variables_panel(view_size: Vector2) -> void:
	var panel_width := minf(540.0, maxf(0.0, view_size.x - 16.0))
	variables_panel.position = Vector2((view_size.x - panel_width) / 2.0, Config.HEADER_HEIGHT + 4.0)
	variables_panel.size = Vector2(panel_width, minf(310.0, maxf(0.0, view_size.y - Config.HEADER_HEIGHT - 12.0)))

func _toggle_variables(open: bool) -> void:
	w._commit_section_input()
	variables_panel.visible = open
	if open:
		refresh_variables()

func refresh_variables() -> void:
	var has_project: bool = w.active_project >= 0
	variables_button.disabled = not has_project
	if not has_project:
		variables_button.set_pressed_no_signal(false)
		variables_panel.hide()
	if not variables_panel.visible:
		return
	variables_panel.move_to_front()
	w.validation_popup.move_to_front()
	for child in variables_grid.get_children():
		variables_grid.remove_child(child)
		child.queue_free()
	for title in ["Переменная", "Параметр", "Значение"]:
		_add_label(variables_grid, title)
	for i in range(w.section_parameters.size()):
		var rod: Dictionary = w.section_parameters[i]
		var active_shape_fields := RodData.shape_fields(RodData.shape(rod))
		for key in RodData.SECTION_FIELDS:
			if (key == "area" or key in RodData.DIMENSIONS) and key not in active_shape_fields:
				continue
			if RodData.is_symbolic(rod, key):
				_add_variable_row(rod, key, i)
	for i in range(w.point_parameters.size()):
		var point: Dictionary = w.point_parameters[i]
		if RodData.is_symbolic(point, "node_force"):
			_add_variable_row(point, "node_force", i)
	variables_grid.visible = variables_grid.get_child_count() > 3
	variables_empty.visible = not variables_grid.visible

func _add_variable_row(record: Dictionary, key: String, index: int) -> void:
	_add_label(variables_grid, RodData.symbol(key, index))
	var location := "Узел" if key == "node_force" else "Участок"
	var caption := _add_label(variables_grid, "%s %d · %s" % [location, index + 1, RodData.LABELS[key]])
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var input := _make_number_input()
	input.custom_minimum_size.x = 105.0
	input.tooltip_text = "Значение для модели в базовой единице: %s" % _base_unit(key)
	_add_parameter_frame(variables_grid, Color("f6faff"), 3.0).add_child(input)
	_configure_input(input, RodData.value(record, key), RodData.limit(key), 1.0)
	input.value_changed.connect(_on_variable_changed.bind(record, key, input))

func _on_variable_changed(value: float, record: Dictionary, key: String, input: SpinBox) -> void:
	if w.active_project >= 0 and not w.restoring_project:
		_save_number(record, key, value, 1.0, input)

func _on_calculate() -> void:
	if w.active_project < 0:
		return
	w._commit_section_input()
	w.parameters_title.text = "Расчёт пока не реализован"

