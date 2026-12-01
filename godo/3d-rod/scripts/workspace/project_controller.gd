extends RefCounted

const Config = preload("res://scripts/workspace/constants.gd")

var w: Variant

func _init(workspace: Node) -> void:
	w = workspace

func _setup_project_dialogs() -> void:
	w.startup_dialog = ConfirmationDialog.new()
	w.startup_dialog.title = "Проекты"
	w.startup_dialog.dialog_text = "Создайте новый проект или откройте существующий."
	w.startup_dialog.ok_button_text = "Создать проект"
	w.startup_dialog.get_cancel_button().text = "Отмена"
	w.startup_dialog.add_button("Открыть проект", false, "open")
	w.startup_dialog.confirmed.connect(Callable(w, "_show_new_project_dialog"))
	w.startup_dialog.custom_action.connect(Callable(w, "_on_startup_action"))
	w.ui.add_child(w.startup_dialog)

	w.new_project_dialog = ConfirmationDialog.new()
	w.new_project_dialog.title = "Новый проект"
	w.new_project_dialog.ok_button_text = "Создать"
	w.new_project_dialog.get_cancel_button().text = "Отмена"
	var name_content := VBoxContainer.new()
	w.new_project_dialog.add_child(name_content)
	var name_label := Label.new()
	name_label.text = "Название проекта:"
	name_content.add_child(name_label)
	w.project_name_edit = LineEdit.new()
	w.project_name_edit.custom_minimum_size = Vector2(300, 32)
	name_content.add_child(w.project_name_edit)
	w.new_project_dialog.register_text_enter(w.project_name_edit)
	w.new_project_dialog.confirmed.connect(Callable(w, "_create_project"))
	w.ui.add_child(w.new_project_dialog)

	w.open_dialog = FileDialog.new()
	w.open_dialog.access = FileDialog.ACCESS_FILESYSTEM
	w.open_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	w.open_dialog.filters = PackedStringArray(["*.json ; Проекты JSON", "*.xml ; Проекты XML"])
	w.open_dialog.file_selected.connect(Callable(w, "_open_project_file"))
	w.ui.add_child(w.open_dialog)

	w.save_dialog = FileDialog.new()
	w.save_dialog.access = FileDialog.ACCESS_FILESYSTEM
	w.save_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	w.save_dialog.filters = PackedStringArray(["*.json ; Проекты JSON", "*.xml ; Проекты XML"])
	w.save_dialog.file_selected.connect(Callable(w, "_on_save_file_selected"))
	w.save_dialog.canceled.connect(Callable(w, "_cancel_pending_save"))
	w.ui.add_child(w.save_dialog)

	w.close_dialog = ConfirmationDialog.new()
	w.close_dialog.title = "Несохранённые изменения"
	w.close_dialog.ok_button_text = "Сохранить"
	w.close_dialog.get_cancel_button().text = "Отмена"
	w.close_dialog.add_button("Не сохранять", false, "discard")
	w.close_dialog.confirmed.connect(Callable(w, "_save_before_close"))
	w.close_dialog.custom_action.connect(Callable(w, "_on_close_action"))
	w.close_dialog.canceled.connect(Callable(w, "_cancel_close"))
	w.ui.add_child(w.close_dialog)

	w.error_dialog = AcceptDialog.new()
	w.error_dialog.title = "Ошибка проекта"
	w.error_dialog.ok_button_text = "Понятно"
	w.ui.add_child(w.error_dialog)

func _on_startup_action(action: StringName) -> void:
	if action == &"open":
		w.startup_dialog.hide()
		w._show_open_dialog()

func _show_new_project_dialog() -> void:
	w.project_name_edit.text = "Новый проект"
	w.new_project_dialog.popup_centered()
	w.project_name_edit.grab_focus()
	w.project_name_edit.select_all()

func _show_open_dialog() -> void:
	w.open_dialog.current_dir = w._project_folder("open", OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS))
	w.open_dialog.popup_centered_ratio(0.75)

func _project_folder(kind: String, fallback: String) -> String:
	var folder: String = w.recent_project_folders.get(kind, "")
	return folder if not folder.is_empty() and DirAccess.dir_exists_absolute(folder) else fallback

func _remember_project_folder(kind: String, path: String) -> void:
	var folder := path.get_base_dir()
	if folder.is_empty() or not DirAccess.dir_exists_absolute(folder):
		return
	w.recent_project_folders[kind] = folder
	var recent := FileDialog.get_recent_list()
	var normalized := folder.simplify_path().to_lower()
	for index in range(recent.size() - 1, -1, -1):
		if recent[index].simplify_path().to_lower() == normalized:
			recent.remove_at(index)
	recent.insert(0, folder)
	if recent.size() > 20:
		recent.resize(20)
	FileDialog.set_recent_list(recent)
	var error: int = Config.ProjectCache.write_folders(w.recent_project_folders, recent)
	if error != OK:
		push_warning("Не удалось сохранить последние папки проектов: %s" % error_string(error))

func _create_project() -> void:
	var project_name: String = w.project_name_edit.text.strip_edges()
	if project_name.is_empty():
		project_name = "Новый проект"
	var data := {
		"settings": {"points": {}},
		"rods": [w._new_section_parameters()],
		"points": [{}, {}],
	}
	w.open_projects.append({"data": data, "draft_name": project_name, "path": "", "dirty": true})
	w._activate_project(w.open_projects.size() - 1)

func _open_project_file(path: String) -> void:
	var normalized := path.simplify_path()
	for i in range(w.open_projects.size()):
		var existing: String = w.open_projects[i]["path"]
		if not existing.is_empty() and existing.simplify_path().to_lower() == normalized.to_lower():
			w._remember_project_folder("open", normalized)
			w._activate_project(i)
			return
	var result: Dictionary = Config.ProjectXML.read_project(normalized) if normalized.get_extension().to_lower() == "xml" else Config.ProjectJSON.read_project(normalized)
	if result.has("error"):
		w._show_project_error(result["error"])
		return
	w._remember_project_folder("open", normalized)
	w.open_projects.append({"data": result["data"], "path": normalized, "dirty": false})
	w._activate_project(w.open_projects.size() - 1)

func _capture_active_project() -> void:
	if w.active_project < 0:
		return
	var data: Dictionary = w.open_projects[w.active_project]["data"]
	var settings: Dictionary = data["settings"]
	var units := {}
	var steps := {}
	for key in Config.RodData.SECTION_FIELDS:
		units[key] = Config.PARAMETER_UNITS[key][w.parameter_unit_indices[key]][0]
		steps[key] = Config.PARAMETER_STEPS[w.parameter_step_indices[key]]
	settings["units"] = units
	settings["steps"] = steps
	var node_settings: Variant = settings.get("points", {})
	if not node_settings is Dictionary:
		node_settings = {}
	var node_units: Variant = node_settings.get("units", {})
	if not node_units is Dictionary:
		node_units = {}
	var node_steps: Variant = node_settings.get("steps", {})
	if not node_steps is Dictionary:
		node_steps = {}
	node_units["force"] = Config.PARAMETER_UNITS["node_force"][w.parameter_unit_indices["node_force"]][0]
	node_steps["force"] = Config.PARAMETER_STEPS[w.parameter_step_indices["node_force"]]
	node_settings["units"] = node_units
	node_settings["steps"] = node_steps
	settings["points"] = node_settings
	settings["zoom_visible_sections"] = w.zoom_visible_sections
	settings["scroll_offset"] = w.rod_controller.physical_scroll_offset()
	settings["real_dimensions"] = w.real_dimensions
	settings["selected_kind"] = w.selected_kind
	settings["selected_index"] = w.selected_index
	settings["sidebar_expanded"] = w.sidebar_expanded
	data["rods"] = w.section_parameters.duplicate(true)
	data["points"] = w.point_parameters.duplicate(true)

func _activate_project(index: int) -> void:
	if index < 0 or index >= w.open_projects.size():
		return
	if w.active_project == index:
		return
	if w.active_project >= 0:
		w._commit_section_input()
		w._capture_active_project()
	w.active_project = index
	w.restoring_project = true
	var data: Dictionary = w.open_projects[index]["data"]
	var settings: Dictionary = data["settings"]
	w.section_parameters.clear()
	for rod in data["rods"]:
		w.section_parameters.append(rod.duplicate(true))
	w.point_parameters.clear()
	for point in data["points"]:
		w.point_parameters.append(point.duplicate(true))
	w.section_count = w.section_parameters.size()
	var units: Variant = settings.get("units", {})
	if not units is Dictionary:
		units = {}
	var steps: Variant = settings.get("steps", {})
	if not steps is Dictionary:
		steps = {}
	for key in Config.RodData.SECTION_FIELDS:
		var unit_index: int = w._unit_setting_index(key, units.get(key, ""))
		var step_index: int = w._step_setting_index(steps.get(key, 1.0))
		w.parameter_unit_indices[key] = unit_index
		w.parameter_step_indices[key] = step_index
		var units_control: OptionButton = w.parameter_unit_selectors[key]
		var steps_control: OptionButton = w.parameter_step_selectors[key]
		var input: SpinBox = w.parameter_inputs[key]
		units_control.select(unit_index)
		steps_control.select(step_index)
		input.custom_arrow_step = Config.PARAMETER_STEPS[step_index]
	var node_settings: Variant = settings.get("points", {})
	if not node_settings is Dictionary:
		node_settings = {}
	var node_units: Variant = node_settings.get("units", {})
	if not node_units is Dictionary:
		node_units = {}
	var node_steps: Variant = node_settings.get("steps", {})
	if not node_steps is Dictionary:
		node_steps = {}
	var node_unit_index: int = w._unit_setting_index("node_force", node_units.get("force", ""))
	var node_step_index: int = w._step_setting_index(node_steps.get("force", 1.0))
	w.parameter_unit_indices["node_force"] = node_unit_index
	w.parameter_step_indices["node_force"] = node_step_index
	var node_unit_control: OptionButton = w.parameter_unit_selectors["node_force"]
	var node_step_control: OptionButton = w.parameter_step_selectors["node_force"]
	node_unit_control.select(node_unit_index)
	node_step_control.select(node_step_index)
	w.node_force_input.custom_arrow_step = Config.PARAMETER_STEPS[node_step_index]
	w.zoom_visible_sections = w._safe_setting_int(settings.get("zoom_visible_sections", Config.DEFAULT_VISIBLE_SECTIONS), 1, maxi(w.section_count, Config.DEFAULT_VISIBLE_SECTIONS), Config.DEFAULT_VISIBLE_SECTIONS)
	w.real_dimensions = settings.get("real_dimensions", false) == true
	w.dimensions_button.set_pressed_no_signal(w.real_dimensions)
	w.rotation_button.set_pressed_no_signal(false)
	w.rotation_enabled = false
	w.rod_controller.reset_rotation()
	var kind: Variant = settings.get("selected_kind", "section")
	w.selected_kind = "point" if kind == "point" else "section"
	w.selected_index = w._safe_setting_int(settings.get("selected_index", 1), 1, w.section_count + (1 if w.selected_kind == "point" else 0), 1)
	var expanded: Variant = settings.get("sidebar_expanded", true)
	w.sidebar_expanded = expanded if expanded is bool else true
	w.sidebar_button.text = "‹" if w.sidebar_expanded else "›"
	w.sidebar_button.tooltip_text = "Свернуть проекты" if w.sidebar_expanded else "Развернуть проекты"
	w.model_holder.visible = true
	w.scheme.visible = true
	w.rod_overlay.show()
	w.view_toolbar.show()
	w.zoom_out_button.visible = true
	w.zoom_in_button.visible = true
	w.rod_scroll.set_block_signals(true)
	w.rod_scroll.value = 0.0
	w.rod_scroll.set_block_signals(false)
	w._rebuild_model()
	w._rebuild_scheme()
	w._update_parameters()
	w._layout()
	var saved_offset: Variant = settings.get("scroll_offset", 0.0)
	if (typeof(saved_offset) == TYPE_INT or typeof(saved_offset) == TYPE_FLOAT) and is_finite(float(saved_offset)):
		w.rod_controller.restore_scroll_offset(float(saved_offset))
	w._layout_scheme()
	w.restoring_project = false
	w.parameters_controller.refresh_variables()
	w._refresh_project_list()
	w._update_save_button()

func _safe_setting_int(value: Variant, minimum: int, maximum: int, fallback: int) -> int:
	if (typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT) or not is_finite(float(value)):
		return fallback
	return int(clampf(float(value), float(minimum), float(maximum)))

func _unit_setting_index(key: String, value: Variant) -> int:
	if value is String:
		if key == "force" and value in ["Н", "кН"]:
			value += "·м"
		for i in range(Config.PARAMETER_UNITS[key].size()):
			if value == Config.PARAMETER_UNITS[key][i][0]:
				return i
	return w._safe_setting_int(value, 0, Config.PARAMETER_UNITS[key].size() - 1, 0)

func _step_setting_index(value: Variant) -> int:
	if typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT:
		for i in range(Config.PARAMETER_STEPS.size()):
			if is_equal_approx(float(value), Config.PARAMETER_STEPS[i]):
				return i
	return 0

func _show_no_project() -> void:
	w.active_project = -1
	w.parameter_edit_pending = false
	w.pending_parameter_input = null
	w.model_holder.visible = false
	w.scheme.visible = false
	w.rod_overlay.hide()
	w.view_toolbar.hide()
	w.rod_controller.clear_hover()
	w.rod_controller.reset_rotation()
	w.rod_scroll.visible = false
	w.zoom_in_button.visible = false
	w.zoom_out_button.visible = false
	for button in w.scheme_buttons:
		button.visible = false
	w.section_form.visible = false
	w.node_form.visible = false
	w.parameters_title.text = "Откройте или создайте проект"
	w.parameters_controller.refresh_variables()
	w._refresh_project_list()
	w._update_save_button()

func _mark_project_changed() -> void:
	if w.restoring_project or w.active_project < 0:
		return
	if not bool(w.open_projects[w.active_project]["dirty"]):
		w.open_projects[w.active_project]["dirty"] = true
		w._refresh_project_list()
	w._update_save_button()

func _refresh_project_list() -> void:
	for child in w.projects_list.get_children():
		if child is Label:
			continue
		w.projects_list.remove_child(child)
		child.queue_free()
	for i in range(w.open_projects.size()):
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 2)
		w.projects_list.add_child(row)
		var project_button := Button.new()
		var project_name := _project_name(w.open_projects[i])
		var changed: bool = bool(w.open_projects[i]["dirty"]) or (i == w.active_project and w.parameter_edit_pending)
		project_button.text = ("● " if i == w.active_project else "") + project_name + (" *" if changed else "")
		project_button.tooltip_text = project_name
		project_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		project_button.clip_text = true
		project_button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		project_button.pressed.connect(Callable(w, "_activate_project").bind(i))
		row.add_child(project_button)
		var close_button := Button.new()
		close_button.text = "×"
		close_button.tooltip_text = "Закрыть проект"
		close_button.pressed.connect(Callable(w, "_request_close_project").bind(i))
		row.add_child(close_button)

func _project_name(project: Dictionary) -> String:
	var path: String = project["path"]
	return path.get_file().get_basename() if not path.is_empty() else project.get("draft_name", "Новый проект")

func _update_save_button() -> void:
	var has_project: bool = w.active_project >= 0 and w.active_project < w.open_projects.size()
	var dirty: bool = has_project and (bool(w.open_projects[w.active_project]["dirty"]) or w.parameter_edit_pending)
	w.save_button.disabled = not dirty
	w.file_menu_popup.set_item_disabled(w.file_menu_popup.get_item_index(2), not dirty)
	w.file_menu_popup.set_item_disabled(w.file_menu_popup.get_item_index(3), not has_project)
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		var color := Color.html("c7cbd0") if state == "disabled" else Color.html("ec7777")
		if state == "hover" or state == "pressed":
			color = Color.html("df5555")
		var style: StyleBoxFlat = w._box(color)
		style.set_border_width_all(1)
		style.border_color = Color.BLACK
		style.content_margin_left = 6
		style.content_margin_right = 6
		style.content_margin_top = 4
		style.content_margin_bottom = 4
		w.save_button.add_theme_stylebox_override(state, style)

func _on_file_menu(id: int) -> void:
	match id:
		0: w._show_new_project_dialog()
		1: w._show_open_dialog()
		2: w._save_active_project()
		3:
			if w.active_project >= 0:
				w._start_save(w.active_project, true, false)
		4:
			if w.active_project >= 0:
				w._request_close_project(w.active_project)

func _save_active_project() -> void:
	if w.active_project >= 0:
		w._start_save(w.active_project, false, false)

func _start_save(index: int, save_as: bool, close_after: bool) -> void:
	if index < 0 or index >= w.open_projects.size():
		return
	if index == w.active_project:
		w._commit_section_input()
		w._capture_active_project()
	var path: String = w.open_projects[index]["path"]
	if path.is_empty() or save_as:
		w.pending_save_index = index
		w.close_after_save = close_after
		var fallback := path.get_base_dir() if not path.is_empty() else OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
		w.save_dialog.current_dir = w._project_folder("save", fallback)
		w.save_dialog.clear_filters()
		w.save_dialog.filters = PackedStringArray(["*.json ; Проекты JSON", "*.xml ; Проекты XML"])
		if path.is_empty():
			var suggested_name := _project_name(w.open_projects[index]).validate_filename()
			if suggested_name.get_extension().to_lower() in ["json", "xml"]:
				suggested_name = suggested_name.get_basename()
			w.save_dialog.current_file = suggested_name + ".json"
		else:
			w.save_dialog.current_file = path.get_file()
		w.save_dialog.popup_centered_ratio(0.75)
	else:
		w._write_project_file(index, path, close_after)

func _on_save_file_selected(path: String) -> void:
	if path.get_extension().to_lower() not in ["json", "xml"]:
		path += ".json"
		if FileAccess.file_exists(path):
			w._cancel_pending_save()
			w._show_project_error("Файл уже существует. Укажите имя с расширением .json, чтобы подтвердить замену.")
			return
	var index: int = w.pending_save_index
	var should_close: bool = w.close_after_save
	w.pending_save_index = -1
	w.close_after_save = false
	w._write_project_file(index, path.simplify_path(), should_close)

func _write_project_file(index: int, path: String, should_close: bool) -> void:
	if index < 0 or index >= w.open_projects.size():
		w.closing_application = false
		return
	for i in range(w.open_projects.size()):
		var existing: String = w.open_projects[i]["path"]
		if i != index and not existing.is_empty() and existing.simplify_path().to_lower() == path.simplify_path().to_lower():
			w.closing_application = false
			w._show_project_error("Этот файл уже открыт в другом проекте.")
			return
	var data: Dictionary = w.open_projects[index]["data"]
	var error: String
	if path.get_extension().to_lower() == "xml":
		var xml_data := data.duplicate()
		xml_data["name"] = path.get_file().get_basename()
		error = Config.ProjectXML.write_project(path, xml_data)
	else:
		error = Config.ProjectJSON.write_project(path, data)
	if not error.is_empty():
		w.closing_application = false
		w._show_project_error(error)
		return
	w._remember_project_folder("save", path)
	w.open_projects[index]["path"] = path
	w.open_projects[index]["dirty"] = false
	w._refresh_project_list()
	w._update_save_button()
	if should_close:
		w._finish_close_decision(index)

func _cancel_pending_save() -> void:
	w.pending_save_index = -1
	w.close_after_save = false
	w.closing_application = false
	w.exit_project_index = -1

func _show_project_error(message: String) -> void:
	w.error_dialog.dialog_text = message
	w.error_dialog.popup_centered()

func _request_close_project(index: int) -> void:
	if index < 0 or index >= w.open_projects.size():
		w.closing_application = false
		return
	if index == w.active_project:
		w._commit_section_input()
		w._capture_active_project()
	if bool(w.open_projects[index]["dirty"]):
		w.pending_close_index = index
		w.close_dialog.dialog_text = "Сохранить изменения в проекте «%s»?" % _project_name(w.open_projects[index])
		w.close_dialog.popup_centered()
	else:
		w._finish_close_decision(index)

func _save_before_close() -> void:
	var index: int = w.pending_close_index
	w.pending_close_index = -1
	w._start_save(index, false, true)

func _on_close_action(action: StringName) -> void:
	if action == &"discard":
		var index: int = w.pending_close_index
		w.pending_close_index = -1
		w.close_dialog.hide()
		w._finish_close_decision(index)

func _cancel_close() -> void:
	w.pending_close_index = -1
	w.closing_application = false
	w.exit_project_index = -1

func _finish_close_decision(index: int) -> void:
	if w.closing_application:
		w.exit_project_index = index - 1
		w._continue_application_close()
	else:
		w._close_project_now(index)

func _close_project_now(index: int) -> void:
	if index < 0 or index >= w.open_projects.size():
		w.closing_application = false
		return
	var was_active: bool = index == w.active_project
	w.open_projects.remove_at(index)
	if was_active:
		w.active_project = -1
		if w.open_projects.is_empty():
			w._show_no_project()
		else:
			w._activate_project(mini(index, w.open_projects.size() - 1))
	else:
		if index < w.active_project:
			w.active_project -= 1
		w._refresh_project_list()
		w._update_save_button()
func _continue_application_close() -> void:
	if w.exit_project_index < 0:
		w.get_tree().quit()
	else:
		w._request_close_project(w.exit_project_index)

