extends RefCounted

const Processor = preload("res://scripts/workspace/processor.gd")
const RodData = preload("res://scripts/projects/rod_data.gd")
const Diagrams = preload("res://scripts/ui/result_diagrams.gd")
const ResultsPanel = preload("res://scripts/ui/results_panel.gd")
const Config = preload("res://scripts/workspace/constants.gd")
const HANDLE_WIDTH := 35.0
const HANDLE_HEIGHT := 238.0
var w: Variant
var result: Dictionary = {}
var post_mode := false
var transition_progress := 0.0
var transition: Tween
var mode_button: Button
var ready_label: Label
var panel: ResultsPanel
var drawer_button: Button
var drawer_label: Label
var drawer_open := false
var drawer_progress := 0.0
var drawer_tween: Tween
var diagrams: Diagrams
var report_dialog: FileDialog

func _init(workspace: Node) -> void:
	w = workspace

func setup(header: HBoxContainer) -> void:
	mode_button = Button.new()
	mode_button.text = "Препроцессор"
	mode_button.tooltip_text = "Переключить режим работы"
	mode_button.toggle_mode = true
	mode_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mode_button.toggled.connect(set_mode)
	header.add_child(mode_button)
	diagrams = Diagrams.new()
	diagrams.mouse_filter = Control.MOUSE_FILTER_IGNORE
	w.ui.add_child(diagrams)
	diagrams.hide()
	panel = ResultsPanel.new()
	panel.z_index = 20
	panel.report_requested.connect(_show_report)
	panel.close_requested.connect(set_drawer.bind(false))
	w.ui.add_child(panel)
	panel.hide()
	drawer_button = Button.new()
	drawer_button.z_index = 21
	drawer_button.toggle_mode = true
	drawer_button.toggled.connect(set_drawer)
	w.ui.add_child(drawer_button)
	drawer_button.hide()
	drawer_label = Label.new()
	drawer_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	drawer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	drawer_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	drawer_label.add_theme_font_size_override("font_size", 14)
	drawer_label.rotation = -PI / 2.0
	drawer_button.add_child(drawer_label)
	_update_drawer_label()
	report_dialog = FileDialog.new()
	report_dialog.access = FileDialog.ACCESS_FILESYSTEM
	report_dialog.use_native_dialog = true
	report_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	report_dialog.filters = PackedStringArray(["*.txt ; Текстовый отчёт"])
	report_dialog.file_selected.connect(_save_report)
	w.ui.add_child(report_dialog)

func calculate() -> void:
	if w.active_project < 0: return
	w._commit_section_input()
	var calculated := Processor.solve(w.section_parameters, w.point_parameters)
	if calculated.has("error"):
		invalidate()
		w._show_project_error(calculated["error"])
		return
	result = calculated
	diagrams.load_results(w.section_parameters, result["displacements"])
	panel.load_results(w.section_parameters, result)
	ready_label.visible = not post_mode

func set_mode(enabled: bool, animated: bool = true) -> void:
	if enabled and result.is_empty():
		mode_button.set_pressed_no_signal(false)
		if w.active_project >= 0:
			w._show_project_error("Сначала выполните расчёт модели.")
		return
	if enabled == post_mode:
		return
	if transition != null:
		transition.kill()
	post_mode = enabled
	mode_button.set_pressed_no_signal(post_mode)
	mode_button.text = "Постпроцессор" if post_mode else "Препроцессор"
	ready_label.visible = not post_mode and not result.is_empty()
	if post_mode:
		w.rotation_enabled = false
		w.rotation_button.set_pressed_no_signal(false)
		w.rod_controller.reset_rotation()
		w.parameters_controller.variables_button.set_pressed_no_signal(false)
		w.parameters_controller.variables_panel.hide()
		diagrams.reveal = 0.0
		drawer_button.show()
		diagrams.show()
	w.parameters_controller.variables_button.disabled = post_mode or w.active_project < 0
	w.rotation_button.visible = not post_mode
	w.dimensions_button.visible = not post_mode
	w.parameters_panel.visible = not post_mode
	if not post_mode:
		drawer_button.hide()
		set_drawer(false, false)
	w.scheme.visible = not post_mode and w.active_project >= 0
	w.rod_controller.clear_hover()

	var target := 1.0 if post_mode else 0.0
	if not animated:
		_set_transition_progress(target)
		_finish_transition()
		return
	_set_transition_progress(transition_progress)
	transition = w.create_tween().set_parallel()
	transition.tween_method(_set_transition_progress, transition_progress, target, 0.32).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	if post_mode:
		transition.tween_property(diagrams, "reveal", 1.0, 0.90).set_delay(0.18)
	transition.chain().tween_callback(_finish_transition)

func _set_transition_progress(progress: float) -> void:
	transition_progress = progress
	diagrams.modulate.a = progress
	w.ui_controller.layout_model(w.get_viewport().get_visible_rect().size)

func _finish_transition() -> void:
	diagrams.visible = post_mode
	diagrams.reveal = 1.0 if post_mode else 0.0

func invalidate() -> void:
	result = {}
	ready_label.hide()
	if post_mode:
		set_mode(false, false)
	elif diagrams.visible:
		if transition != null:
			transition.kill()
		_set_transition_progress(0.0)
		_finish_transition()

func set_drawer(open: bool, animated: bool = true) -> void:
	if open and not post_mode:
		return
	if drawer_tween != null:
		drawer_tween.kill()
	drawer_open = open
	drawer_button.set_pressed_no_signal(open)
	_update_drawer_label()
	if open:
		panel.show()
	var target := 1.0 if open else 0.0
	if not animated:
		_set_drawer_progress(target)
		_finish_drawer()
		return
	drawer_tween = w.create_tween()
	drawer_tween.tween_method(_set_drawer_progress, drawer_progress, target, 0.28).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	drawer_tween.tween_callback(_finish_drawer)

func _update_drawer_label() -> void:
	var caption := "Скрыть табличные данные" if drawer_open else "Показать табличные данные"
	drawer_label.text = caption
	drawer_button.tooltip_text = caption

func _set_drawer_progress(progress: float) -> void:
	drawer_progress = progress
	w.ui_controller.layout_model(w.get_viewport().get_visible_rect().size)

func _finish_drawer() -> void:
	panel.visible = drawer_open

func _drawer_width(view_width: float) -> float:
	return minf(570.0, view_width * (0.53 if view_width >= 960.0 else 0.88))

func workspace_right(view_width: float) -> float:
	var occupied := _drawer_width(view_width) * drawer_progress if view_width >= 960.0 else 0.0
	return view_width - HANDLE_WIDTH - 6.0 - occupied

func contains_pointer(pointer: Vector2) -> bool:
	return (drawer_button.visible and drawer_button.get_global_rect().has_point(pointer)) or (panel.visible and panel.get_global_rect().has_point(pointer))

func layout(view_size: Vector2) -> void:
	var content_height := maxf(0.0, view_size.y - Config.HEADER_HEIGHT - 8.0)
	panel.size = Vector2(_drawer_width(view_size.x), content_height)
	var drawer_x := view_size.x - 4.0 - panel.size.x * drawer_progress
	panel.position = Vector2(drawer_x, Config.HEADER_HEIGHT + 4.0)
	var tab_height := minf(HANDLE_HEIGHT, content_height)
	drawer_button.size = Vector2(HANDLE_WIDTH, tab_height)
	drawer_button.position = Vector2(drawer_x - HANDLE_WIDTH, Config.HEADER_HEIGHT + 4.0 + (content_height - tab_height) / 2.0)
	drawer_label.size = Vector2(tab_height, HANDLE_WIDTH)
	drawer_label.position = Vector2(0.0, tab_height)
	diagrams.size = view_size

func update_diagrams(joints: Array[Vector2], work_area: Rect2) -> void:
	if not diagrams.visible:
		return
	diagrams.joints = joints
	var top := work_area.position.y + work_area.size.y * 0.43
	diagrams.chart_rect = Rect2(work_area.position.x, top, work_area.size.x, maxf(0.0, work_area.end.y - top))
	diagrams.queue_redraw()

func make_report() -> String:
	if result.is_empty(): return ""
	var u: PackedFloat64Array = result["displacements"]
	var reactions: PackedFloat64Array = result["reactions"]
	var text := "РАСЧЁТ СТЕРЖНЕВОЙ СИСТЕМЫ\nЕдиницы: м, Н, Па\n\nИСХОДНЫЕ ДАННЫЕ\n"
	for i in range(w.section_count):
		var rod: Dictionary = w.section_parameters[i]
		text += "Участок %d: L=%s м, A=%s м², E=%s Па, q=%s Н/м %s, [σ]=%s Па\n" % [i + 1, ResultsPanel.format_value(RodData.value(rod, "length")), ResultsPanel.format_value(RodData.section_area(rod)), ResultsPanel.format_value(RodData.value(rod, "elasticity")), ResultsPanel.format_value(absf(RodData.value(rod, "force"))), _load_direction(RodData.value(rod, "force")), ResultsPanel.format_value(RodData.value(rod, "sigma"))]
	for i in range(w.point_parameters.size()):
		var point: Dictionary = w.point_parameters[i]
		text += "Узел %d: F=%s Н %s, опора: %s\n" % [i + 1, ResultsPanel.format_value(absf(RodData.value(point, "node_force"))), _load_direction(RodData.value(point, "node_force")), RodData.support(point, i == 0 or i == w.section_count)]
	text += "\nУЗЛЫ: номер | u, м | модуль реакции, Н\n"
	for i in range(u.size()): text += "%d | %s | %s\n" % [i + 1, ResultsPanel.format_value(u[i]), ResultsPanel.format_value(absf(reactions[i]))]
	text += "\nУЧАСТКИ: номер | x, м | модуль N, Н | σ, Па | u, м\n"
	for i in range(w.section_count):
		var rod: Dictionary = w.section_parameters[i]
		var length := RodData.value(rod, "length")
		for j in range(11):
			var x := length * j / 10.0
			var v := Processor.sample(rod, u[i], u[i + 1], x)
			text += "%d | %s | %s | %s | %s\n" % [i + 1, ResultsPanel.format_value(x), ResultsPanel.format_value(absf(v.n)), ResultsPanel.format_value(v.stress), ResultsPanel.format_value(v.u)]
		var left := Processor.sample(rod, u[i], u[i + 1], 0.0)
		var right := Processor.sample(rod, u[i], u[i + 1], length)
		var maximum: float = maxf(absf(left.stress), absf(right.stress))
		var allowable := RodData.value(rod, "sigma")
		text += "  max |σ| = %s Па; %s\n" % [ResultsPanel.format_value(maximum), ("[σ] не задано" if allowable <= 0.0 else ("прочность обеспечена" if maximum <= allowable else "ПРОЧНОСТЬ НЕ ОБЕСПЕЧЕНА"))]
	return text

func _load_direction(value: float) -> String:
	if value == 0.0:
		return ""
	return "(влево)" if value < 0.0 else "(вправо)"

func _show_report() -> void:
	report_dialog.current_file = "report.txt"
	report_dialog.popup_centered_ratio(0.75)

func _save_report(path: String) -> void:
	if path.get_extension().to_lower() != "txt": path += ".txt"
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		w._show_project_error("Не удалось сохранить отчёт: %s" % error_string(FileAccess.get_open_error()))
		return
	file.store_string(make_report())
