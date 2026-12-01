extends RefCounted

const ProjectJSON = preload("res://scripts/projects/project_json.gd")
const MAX_DEPTH := 128

static func write_project(path: String, data: Dictionary) -> String:
	var problem := ProjectJSON.validate_project(data)
	if not problem.is_empty():
		return problem
	var encoded := _encode_element("project", data, "", 0)
	if encoded.has("error"):
		return encoded["error"]
	var text: String = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" + encoded["text"]
	return ProjectJSON.write_text_safely(path, text)

static func _encode_element(tag: String, value: Variant, attributes: String, depth: int) -> Dictionary:
	if depth > MAX_DEPTH:
		return {"error": "Слишком большая вложенность данных проекта."}
	var indent := "\t".repeat(depth)
	var kind := ""
	match typeof(value):
		TYPE_DICTIONARY: kind = "object"
		TYPE_ARRAY: kind = "array"
		TYPE_STRING: kind = "string"
		TYPE_INT, TYPE_FLOAT: kind = "number"
		TYPE_BOOL: kind = "boolean"
		TYPE_NIL: kind = "null"
		_: return {"error": "Неподдерживаемый тип данных в проекте."}
	if typeof(value) == TYPE_FLOAT and not is_finite(value):
		return {"error": "Проект содержит нечисловое значение."}
	var opening := "%s<%s%s type=\"%s\">" % [indent, tag, attributes, kind]
	if value is Dictionary:
		var content := opening + "\n"
		for key in value:
			if not key is String:
				return {"error": "Ключи параметров проекта должны быть строками."}
			var key_text: String = key
			var key_attribute := " key=\"%s\"" % key_text.xml_escape(true)
			for i in range(key_text.length()):
				var code := key_text.unicode_at(i)
				if code < 32 or code == 0xfffe or code == 0xffff:
					key_attribute = " key_json=\"%s\"" % JSON.stringify(key_text).xml_escape(true)
					break
			var child := _encode_element("entry", value[key], key_attribute, depth + 1)
			if child.has("error"):
				return child
			content += child["text"]
		return {"text": content + "%s</%s>\n" % [indent, tag]}
	if value is Array:
		var content := opening + "\n"
		for item in value:
			var child := _encode_element("item", item, "", depth + 1)
			if child.has("error"):
				return child
			content += child["text"]
		return {"text": content + "%s</%s>\n" % [indent, tag]}
	var scalar := JSON.stringify(value, "", true, true)
	return {"text": opening + scalar.xml_escape() + "</%s>\n" % tag}

static func read_project(path: String) -> Dictionary:
	var parser := XMLParser.new()
	var error := parser.open(path)
	if error != OK:
		return {"error": "Не удалось открыть XML-файл: %s" % error_string(error)}
	var root: Dictionary = {}
	while true:
		error = parser.read()
		if error == ERR_FILE_EOF:
			break
		if error != OK:
			return {"error": "Не удалось прочитать XML-файл: %s" % error_string(error)}
		match parser.get_node_type():
			XMLParser.NODE_ELEMENT:
				if not root.is_empty() or parser.get_node_name() != "project":
					return {"error": "Некорректный корневой элемент XML-проекта."}
				root = _read_element(parser, 0)
				if root.has("error"):
					return root
			XMLParser.NODE_ELEMENT_END:
				return {"error": "Неожиданный закрывающий элемент XML."}
			XMLParser.NODE_TEXT:
				if not parser.get_node_data().strip_edges().is_empty():
					return {"error": "Лишний текст вне проекта в XML-файле."}
	if root.is_empty():
		return {"error": "XML-файл не содержит проект."}
	var data: Variant = root["value"]
	var problem := ProjectJSON.validate_project(data)
	if not problem.is_empty():
		return {"error": problem}
	return {"data": data}

static func _read_element(parser: XMLParser, depth: int) -> Dictionary:
	if depth > MAX_DEPTH:
		return {"error": "Слишком большая вложенность XML-проекта."}
	var tag := parser.get_node_name()
	var kind := parser.get_named_attribute_value_safe("type")
	if kind not in ["object", "array", "string", "number", "boolean", "null"]:
		return {"error": "Неизвестный тип данных в XML-проекте."}
	var object_data := {}
	var array_data := []
	var scalar := ""
	if not parser.is_empty():
		while true:
			var error := parser.read()
			if error != OK:
				return {"error": "XML-проект обрывается до закрывающего элемента."}
			match parser.get_node_type():
				XMLParser.NODE_ELEMENT:
					var child_tag := parser.get_node_name()
					if (kind == "object" and child_tag != "entry") or (kind == "array" and child_tag != "item") or kind not in ["object", "array"]:
						return {"error": "Некорректный вложенный элемент XML-проекта."}
					var key := ""
					if kind == "object":
						if parser.has_attribute("key_json"):
							var key_parser := JSON.new()
							if key_parser.parse(parser.get_named_attribute_value("key_json")) != OK or not key_parser.data is String:
								return {"error": "Некорректное имя параметра XML-проекта."}
							key = key_parser.data
						elif parser.has_attribute("key"):
							key = parser.get_named_attribute_value("key")
						else:
							return {"error": "В XML-проекте отсутствует имя параметра."}
						if object_data.has(key):
							return {"error": "Параметр XML-проекта указан дважды."}
					var child := _read_element(parser, depth + 1)
					if child.has("error"):
						return child
					if kind == "object":
						object_data[key] = child["value"]
					else:
						array_data.append(child["value"])
				XMLParser.NODE_TEXT:
					var text := parser.get_node_data()
					if kind in ["object", "array"] and not text.strip_edges().is_empty():
						return {"error": "Лишний текст внутри XML-проекта."}
					scalar += text
				XMLParser.NODE_ELEMENT_END:
					if parser.get_node_name() != tag:
						return {"error": "Не совпадают открывающий и закрывающий элементы XML."}
					break
	if kind == "object":
		return {"value": object_data}
	if kind == "array":
		return {"value": array_data}
	var json := JSON.new()
	if json.parse(scalar) != OK:
		return {"error": "Некорректное значение в XML-проекте."}
	var result: Variant = json.data
	var valid := (kind == "string" and result is String) or (kind == "number" and typeof(result) in [TYPE_INT, TYPE_FLOAT]) or (kind == "boolean" and result is bool) or (kind == "null" and result == null)
	if not valid:
		return {"error": "Тип значения XML-проекта не соответствует данным."}
	return {"value": result}
