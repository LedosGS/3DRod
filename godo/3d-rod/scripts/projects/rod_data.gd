extends RefCounted

const MIN_SECTIONS := 1

const SHAPES := ["area", "circle", "rectangle", "triangle"]
const SUPPORTS := ["none", "fixed", "pinned"]
const SECTION_FIELDS := ["length", "area", "radius", "width", "height", "sigma", "elasticity", "force"]
const DIMENSIONS := ["radius", "width", "height"]
const DEFAULTS := {"length": 1.0, "area": 0.3, "radius": 0.3090193616, "width": 0.5477225575, "height": 0.5477225575, "sigma": 0.0, "elasticity": 0.0, "force": 0.0, "node_force": 0.0}
const LABELS := {"length": "Длина", "area": "Площадь", "radius": "Радиус", "width": "Ширина / основание", "height": "Высота", "sigma": "Допускаемое напряжение [σ]", "elasticity": "Модуль упругости E", "force": "Распределённая нагрузка", "node_force": "Сосредоточенная сила"}
const SYMBOLS := {"length": "L", "area": "A", "radius": "r", "width": "b", "height": "h", "sigma": "σ", "elasticity": "E", "force": "q", "node_force": "F"}
const MAX_LENGTH := 100.0
const MAX_AREA := 1000.0
const MAX_FORCE := 1.0e12
const MAX_PRESSURE := 1.0e15
const MIN_GEOMETRY := 1.0e-12

static func shape(rod: Dictionary) -> String:
	var value: Variant = rod.get("shape", "area")
	return value if value in SHAPES else "area"

static func shape_fields(section_shape: String) -> Array:
	match section_shape:
		"circle": return ["radius"]
		"rectangle", "triangle": return ["width", "height"]
		_: return ["area"]

static func support(point: Dictionary, endpoint: bool) -> String:
	return point.get("support", "fixed" if endpoint else "none")

static func value(record: Dictionary, key: String) -> float:
	var field := "force" if key == "node_force" else key
	return float(record.get(field, DEFAULTS[key]))

static func is_symbolic(record: Dictionary, key: String) -> bool:
	var symbols: Variant = record.get("symbols", {})
	return symbols is Dictionary and symbols.get(key, false) == true

static func symbol(key: String, index: int) -> String:
	return "%s%d" % [SYMBOLS[key], index + 1]

static func section_area(rod: Dictionary) -> float:
	match shape(rod):
		"circle": return PI * value(rod, "radius") ** 2
		"rectangle": return value(rod, "width") * value(rod, "height")
		"triangle": return value(rod, "width") * value(rod, "height") / 2.0
		_: return value(rod, "area")

static func is_geometry(key: String) -> bool:
	return key in ["length", "area", "radius", "width", "height"]

static func limit(key: String) -> float:
	match key:
		"length", "radius", "width", "height": return MAX_LENGTH
		"area": return MAX_AREA
		"sigma", "elasticity": return MAX_PRESSURE
		_: return MAX_FORCE
