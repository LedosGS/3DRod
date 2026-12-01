extends RefCounted

const CACHE_PATH := "user://project_folders.cfg"

static func read_folders() -> Dictionary:
	var folders := {"open": "", "save": "", "recent": PackedStringArray()}
	var config := ConfigFile.new()
	if config.load(CACHE_PATH) != OK:
		return folders
	for key in ["open", "save"]:
		var value: Variant = config.get_value("folders", key, "")
		if value is String and DirAccess.dir_exists_absolute(value):
			folders[key] = value
	var saved_recent: Variant = config.get_value("folders", "recent", PackedStringArray())
	if saved_recent is PackedStringArray or saved_recent is Array:
		var recent := PackedStringArray()
		for folder in saved_recent:
			if folder is String and DirAccess.dir_exists_absolute(folder):
				recent.append(folder)
		folders["recent"] = recent
	return folders

static func write_folders(folders: Dictionary, recent: PackedStringArray) -> int:
	var config := ConfigFile.new()
	config.set_value("folders", "open", folders.get("open", ""))
	config.set_value("folders", "save", folders.get("save", ""))
	config.set_value("folders", "recent", recent)
	return config.save(CACHE_PATH)
