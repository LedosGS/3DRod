extends RefCounted

static func read_project(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"error": "Не удалось открыть файл: %s" % error_string(FileAccess.get_open_error())}
	var parser := JSON.new()
	var error := parser.parse(file.get_as_text())
	if error != OK:
		return {"error": "Ошибка JSON, строка %d: %s" % [parser.get_error_line(), parser.get_error_message()]}
	var data: Variant = parser.data
	var problem := validate_project(data)
	if not problem.is_empty():
		return {"error": problem}
	return {"data": data}

static func write_project(path: String, data: Dictionary) -> String:
	var problem := validate_project(data)
	if not problem.is_empty():
		return problem
	var suffix := str(Time.get_ticks_usec())
	var temp_path := path + ".3drod-" + suffix + ".tmp"
	var backup_path := path + ".3drod-" + suffix + ".bak"
	while FileAccess.file_exists(temp_path) or FileAccess.file_exists(backup_path):
		suffix += "x"
		temp_path = path + ".3drod-" + suffix + ".tmp"
		backup_path = path + ".3drod-" + suffix + ".bak"
	var file := FileAccess.open(temp_path, FileAccess.WRITE)
	if file == null:
		return "Не удалось сохранить файл: %s" % error_string(FileAccess.get_open_error())
	var serialized := JSON.stringify(data, "\t", true, true)
	file.store_string(serialized)
	file.flush()
	var error := file.get_error()
	file.close()
	if error != OK:
		DirAccess.remove_absolute(temp_path)
		return "Ошибка записи: %s" % error_string(error)
	var written := FileAccess.open(temp_path, FileAccess.READ)
	if written == null:
		DirAccess.remove_absolute(temp_path)
		return "Не удалось проверить записанный файл."
	var written_text := written.get_as_text()
	written.close()
	if written_text != serialized:
		DirAccess.remove_absolute(temp_path)
		return "Записанный файл неполный; прежний файл не изменён."
	var had_original := FileAccess.file_exists(path)
	if had_original:
		error = DirAccess.rename_absolute(path, backup_path)
		if error != OK:
			DirAccess.remove_absolute(temp_path)
			return "Не удалось сохранить прежний файл: %s" % error_string(error)
	error = DirAccess.rename_absolute(temp_path, path)
	if error != OK:
		if had_original:
			var restore_error := DirAccess.rename_absolute(backup_path, path)
			if restore_error != OK:
				return "Не удалось завершить сохранение. Прежний файл сохранён здесь: %s" % backup_path
		DirAccess.remove_absolute(temp_path)
		return "Не удалось заменить файл: %s" % error_string(error)
	if had_original:
		DirAccess.remove_absolute(backup_path)
	return ""

static func validate_project(data: Variant) -> String:
	if not data is Dictionary:
		return "Проект должен быть объектом JSON."
	if not data.get("name") is String or String(data["name"]).strip_edges().is_empty():
		return "В проекте не указано название."
	if not data.get("settings") is Dictionary:
		return "Некорректные настройки проекта."
	if not data.get("rods") is Array or data["rods"].size() < 2:
		return "В проекте должно быть не менее двух участков."
	if not data.get("points") is Array or data["points"].size() != data["rods"].size() + 1:
		return "Количество точек должно быть на одну больше количества участков."
	for point in data["points"]:
		if not point is Dictionary:
			return "Параметры точки должны быть объектом."
	for rod in data["rods"]:
		if not rod is Dictionary:
			return "Параметры участка должны быть объектом."
		for key in ["length", "area", "force"]:
			var value: Variant = rod.get(key)
			if (typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT) or not is_finite(float(value)):
				return "Некорректное значение параметра участка: %s." % key
			if key != "force" and (float(value) < 1.0e-12 or float(value) > 1.0e12):
				return "Длина и площадь должны быть положительными и находиться в допустимом диапазоне."
			if key == "force" and absf(float(value)) > 1.0e12:
				return "Сила выходит за допустимый диапазон."
	return ""
