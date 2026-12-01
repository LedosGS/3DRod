extends Node3D

const Config = preload("res://scripts/workspace/constants.gd")
const UiController = preload("res://scripts/workspace/ui_controller.gd")
const ParametersController = preload("res://scripts/workspace/parameters_controller.gd")
const RodController = preload("res://scripts/workspace/rod_controller.gd")
const Postprocessor = preload("res://scripts/workspace/postprocessor.gd")
const ProjectController = preload("res://scripts/workspace/project_controller.gd")

var ui_controller
var parameters_controller
var rod_controller
var project_controller
var postprocessor

var section_count := Config.MIN_SECTIONS
var section_parameters: Array[Dictionary] = []
var point_parameters: Array[Dictionary] = []
var zoom_visible_sections := Config.DEFAULT_VISIBLE_SECTIONS
var real_dimensions := false
var rotation_enabled := false
var gesture_zoom_accum := 0.0
var parameter_edit_pending := false
var pending_parameter_input: SpinBox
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
var node_form: VBoxContainer
var node_force_input: SpinBox
var validation_popup: PanelContainer
var validation_label: Label
var validation_timer: Timer
var parameter_inputs: Dictionary = {}
var parameter_unit_indices: Dictionary = {}
var parameter_unit_selectors: Dictionary = {}
var open_projects: Array[Dictionary] = []
var recent_project_folders := {"open": "", "save": ""}
var active_project := -1
var restoring_project := false
var closing_application := false
var exit_project_index := -1
var pending_close_index := -1
var pending_save_index := -1
var close_after_save := false
var projects_list: VBoxContainer
var save_button: Button
var file_menu_popup: PopupMenu
var startup_dialog: ConfirmationDialog
var new_project_dialog: ConfirmationDialog
var project_name_edit: LineEdit
var open_dialog: FileDialog
var save_dialog: FileDialog
var close_dialog: ConfirmationDialog
var error_dialog: AcceptDialog
var scheme: Control
var rod_overlay: Control
var rod_scroll: HScrollBar
var view_toolbar: VBoxContainer
var rotation_button: Button
var dimensions_button: Button
var zoom_in_button: Button
var zoom_out_button: Button
var scheme_buttons: Array[Button] = []
var frame_edges: Array[ColorRect] = []

func _ready() -> void:
	ui_controller = UiController.new(self)
	parameters_controller = ParametersController.new(self)
	rod_controller = RodController.new(self)
	project_controller = ProjectController.new(self)
	postprocessor = Postprocessor.new(self)
	recent_project_folders = Config.ProjectCache.read_folders()
	FileDialog.set_recent_list(recent_project_folders["recent"])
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

func _process(_delta: float) -> void:
	if active_project >= 0:
		rod_controller.update_hover(get_viewport().get_mouse_position())

func _input(event: InputEvent) -> void:
	if active_project < 0:
		return
	if rod_controller.handle_rotation_drag(event):
		get_viewport().set_input_as_handled()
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

	var variables_panel: PanelContainer = parameters_controller.variables_panel
	var over_side_panel: bool = postprocessor.contains_pointer(pointer_position) if postprocessor.post_mode else parameters_panel.get_global_rect().has_point(pointer_position)
	if pointer_position.y < Config.HEADER_HEIGHT or sidebar.get_global_rect().has_point(pointer_position) or over_side_panel or view_toolbar.get_global_rect().has_point(pointer_position) or (variables_panel.visible and variables_panel.get_global_rect().has_point(pointer_position)):
		return
	if postprocessor.post_mode and rod_scroll.max_value > rod_scroll.page and not Input.is_key_pressed(KEY_CTRL):
		# A vertical wheel scrolls along the rod while the results are visible.
		gesture_delta.x = gesture_delta.y if is_zero_approx(gesture_delta.x) else gesture_delta.x
		gesture_delta.y = 0.0
	if not is_zero_approx(gesture_delta.x):
		rod_scroll.value += gesture_delta.x * _visible_span() * 0.08
	if not is_zero_approx(gesture_delta.y):
		gesture_zoom_accum = clampf(gesture_zoom_accum + gesture_delta.y, -5.0, 5.0)
		while absf(gesture_zoom_accum) >= 1.0:
			var step := 1 if gesture_zoom_accum > 0.0 else -1
			_change_zoom(step)
			gesture_zoom_accum -= step
	get_viewport().set_input_as_handled()

func _unhandled_input(event: InputEvent) -> void:
	if active_project >= 0 and event is InputEventMouseButton and event.pressed:
		if rod_controller.handle_model_press(event):
			get_viewport().set_input_as_handled()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and is_inside_tree() and not closing_application:
		closing_application = true
		exit_project_index = open_projects.size() - 1
		_continue_application_close()
func _setup_ui() -> void:
	ui_controller._setup_ui()

func _setup_validation_popup() -> void:
	ui_controller._setup_validation_popup()

func _show_parameter_validation(message: String) -> void:
	ui_controller._show_parameter_validation(message)

func _box(color: Color) -> StyleBoxFlat:
	return ui_controller._box(color)

func _style_rod_scroll() -> void:
	ui_controller._style_rod_scroll()

func _make_theme() -> Theme:
	return ui_controller._make_theme()

func _layout() -> void:
	ui_controller._layout()

func _set_frame(index: int, rect: Rect2) -> void:
	ui_controller._set_frame(index, rect)

func _toggle_sidebar() -> void:
	ui_controller._toggle_sidebar()

func _new_section_parameters() -> Dictionary:
	return parameters_controller._new_section_parameters()

func _unit_factor(key: String) -> float:
	return parameters_controller._unit_factor(key)

func _on_parameter_unit_selected(index: int, key: String) -> void:
	parameters_controller._on_parameter_unit_selected(index, key)

func _refresh_parameter_input(key: String) -> void:
	parameters_controller._refresh_parameter_input(key)

func _on_section_parameter_changed(value: float, key: String) -> void:
	parameters_controller._on_section_parameter_changed(value, key)

func _on_parameter_text_changed(_text: String, input: SpinBox) -> void:
	parameters_controller._on_parameter_text_changed(_text, input)

func _on_parameter_focus_exited() -> void:
	parameters_controller._on_parameter_focus_exited()

func _on_parameter_text_submitted(_text: String) -> void:
	parameters_controller._on_parameter_text_submitted(_text)

func _finish_pending_parameter_edit() -> void:
	parameters_controller._finish_pending_parameter_edit()

func _set_parameter_edit_pending(pending: bool) -> void:
	parameters_controller._set_parameter_edit_pending(pending)

func _commit_section_input() -> void:
	parameters_controller._commit_section_input()

func _select_item(kind: String, index: int) -> void:
	parameters_controller._select_item(kind, index)

func _update_parameters() -> void:
	parameters_controller._update_parameters()

func _on_calculate() -> void:
	parameters_controller._on_calculate()

func _setup_world() -> void:
	rod_controller._setup_world()

func _rebuild_model() -> void:
	rod_controller._rebuild_model()

func _update_camera() -> void:
	rod_controller._update_camera()

func _scroll_offset() -> float:
	return rod_controller._scroll_offset()

func _visible_sections() -> int:
	return rod_controller._visible_sections()

func _visible_span() -> float:
	return rod_controller._visible_span()

func _rebuild_scheme() -> void:
	rod_controller._rebuild_scheme()

func _scheme_button(caption: String, round: bool, inside_scheme: bool = true) -> Button:
	return rod_controller._scheme_button(caption, round, inside_scheme)

func _layout_scheme() -> void:
	rod_controller._layout_scheme()

func _on_rod_scroll_changed(_value: float) -> void:
	rod_controller._on_rod_scroll_changed(_value)

func _change_zoom(delta: int) -> void:
	rod_controller._change_zoom(delta)

func _place_button(button: Button, center: Vector2, button_size: Vector2) -> void:
	rod_controller._place_button(button, center, button_size)

func _add_section() -> void:
	rod_controller._add_section()

func _remove_section() -> void:
	rod_controller._remove_section()

func _setup_project_dialogs() -> void:
	project_controller._setup_project_dialogs()

func _on_startup_action(action: StringName) -> void:
	project_controller._on_startup_action(action)

func _show_new_project_dialog() -> void:
	project_controller._show_new_project_dialog()

func _show_open_dialog() -> void:
	project_controller._show_open_dialog()

func _project_folder(kind: String, fallback: String) -> String:
	return project_controller._project_folder(kind, fallback)

func _remember_project_folder(kind: String, path: String) -> void:
	project_controller._remember_project_folder(kind, path)

func _create_project() -> void:
	project_controller._create_project()

func _open_project_file(path: String) -> void:
	project_controller._open_project_file(path)

func _capture_active_project() -> void:
	project_controller._capture_active_project()

func _activate_project(index: int) -> void:
	project_controller._activate_project(index)

func _safe_setting_int(value: Variant, minimum: int, maximum: int, fallback: int) -> int:
	return project_controller._safe_setting_int(value, minimum, maximum, fallback)

func _unit_setting_index(key: String, value: Variant) -> int:
	return project_controller._unit_setting_index(key, value)

func _show_no_project() -> void:
	project_controller._show_no_project()

func _mark_project_changed() -> void:
	project_controller._mark_project_changed()

func _refresh_project_list() -> void:
	project_controller._refresh_project_list()

func _update_save_button() -> void:
	project_controller._update_save_button()

func _on_file_menu(id: int) -> void:
	project_controller._on_file_menu(id)

func _save_active_project() -> void:
	project_controller._save_active_project()

func _start_save(index: int, save_as: bool, close_after: bool) -> void:
	project_controller._start_save(index, save_as, close_after)

func _on_save_file_selected(path: String) -> void:
	project_controller._on_save_file_selected(path)

func _write_project_file(index: int, path: String, should_close: bool) -> void:
	project_controller._write_project_file(index, path, should_close)

func _cancel_pending_save() -> void:
	project_controller._cancel_pending_save()

func _show_project_error(message: String) -> void:
	project_controller._show_project_error(message)

func _request_close_project(index: int) -> void:
	project_controller._request_close_project(index)

func _save_before_close() -> void:
	project_controller._save_before_close()

func _on_close_action(action: StringName) -> void:
	project_controller._on_close_action(action)

func _cancel_close() -> void:
	project_controller._cancel_close()

func _finish_close_decision(index: int) -> void:
	project_controller._finish_close_decision(index)

func _close_project_now(index: int) -> void:
	project_controller._close_project_now(index)

func _continue_application_close() -> void:
	project_controller._continue_application_close()
