extends Button

const BLENDER_EXECUTABLE := "blender"
const BLENDER_SCRIPT_PATH := "D:\\курсач\\build_rod.py"
const MODEL_PATH := "res://models/rod.fbx"

var _blender_thread: Thread
var _model_instance: Node

func _ready() -> void:
	pressed.connect(_on_pressed)


func _process(_delta: float) -> void:
	if _blender_thread == null or _blender_thread.is_alive():
		return

	var result: Dictionary = _blender_thread.wait_to_finish()
	_blender_thread = null
	disabled = false

	for output_line in result.get("output", []):
		var message := str(output_line).strip_edges()
		if not message.is_empty():
			print(message)

	var exit_code: int = result.get("exit_code", -1)
	if exit_code != 0:
		text = "Ошибка генерации"
		push_error("Blender завершился с кодом %d." % exit_code)
		return

	if _load_rod_model():
		text = "Модель загружена"


func _on_pressed() -> void:
	if _blender_thread != null:
		return

	var arguments := PackedStringArray([
		"--background",
		"--python-exit-code",
		"1",
		"--python",
		BLENDER_SCRIPT_PATH,
	])
	var thread := Thread.new()
	var start_error := thread.start(_run_blender.bind(arguments))
	if start_error != OK:
		disabled = false
		text = "Ошибка запуска"
		push_error("Не удалось запустить поток генерации Blender: %s." % error_string(start_error))
		return

	_blender_thread = thread
	disabled = true
	text = "Генерация модели..."
	print("Генерация модели запущена в фоновом режиме.")


func _run_blender(arguments: PackedStringArray) -> Dictionary:
	var output: Array[String] = []
	var exit_code := OS.execute(BLENDER_EXECUTABLE, arguments, output, true, false)
	return {
		"exit_code": exit_code,
		"output": output,
	}


func _exit_tree() -> void:
	if _blender_thread != null:
		_blender_thread.wait_to_finish()
		_blender_thread = null


func _load_rod_model() -> bool:
	var model_file_path := ProjectSettings.globalize_path(MODEL_PATH)
	if not FileAccess.file_exists(model_file_path):
		text = "FBX не найден"
		push_error("После генерации не найден файл модели: %s" % model_file_path)
		return false

	var fbx_document := FBXDocument.new()
	var fbx_state := FBXState.new()
	var load_error := fbx_document.append_from_file(model_file_path, fbx_state)
	if load_error != OK:
		text = "Ошибка загрузки FBX"
		push_error(
			"Не удалось загрузить FBX: %s (%s)."
			% [model_file_path, error_string(load_error)]
		)
		return false

	var model_scene := fbx_document.generate_scene(fbx_state)
	if model_scene == null:
		text = "Ошибка загрузки FBX"
		push_error("Godot не смог создать сцену из файла: %s" % model_file_path)
		return false

	var model_holder := get_tree().current_scene.get_node_or_null("ModelHolder") as Node3D
	if model_holder == null:
		text = "Нет ModelHolder"
		push_error("В текущей сцене не найден узел Node3D с именем ModelHolder.")
		return false

	if is_instance_valid(_model_instance):
		_model_instance.queue_free()

	model_holder.add_child(model_scene)
	_model_instance = model_scene

	var orbit_camera := get_tree().current_scene.get_node_or_null("Camera3D") as Camera3D
	if orbit_camera != null and orbit_camera.has_method("focus_on"):
		orbit_camera.focus_on(model_scene as Node3D)

	return true
