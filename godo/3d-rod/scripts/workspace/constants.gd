extends RefCounted

const SchemeScript = preload("res://scripts/ui/rod_scheme.gd")
const ProjectJSON = preload("res://scripts/projects/project_json.gd")
const ProjectXML = preload("res://scripts/projects/project_xml.gd")
const ProjectCache = preload("res://scripts/projects/project_cache.gd")
const RodData = preload("res://scripts/projects/rod_data.gd")
const MIN_SECTIONS := RodData.MIN_SECTIONS
const DEFAULT_VISIBLE_SECTIONS := 6
const HEADER_HEIGHT := 54.0
const LENGTH_UNITS := [["м", 1.0], ["см", 0.01], ["мм", 0.001]]
const PARAMETER_UNITS := {
	"length": LENGTH_UNITS,
	"radius": LENGTH_UNITS,
	"width": LENGTH_UNITS,
	"height": LENGTH_UNITS,
	"area": [["м²", 1.0], ["см²", 0.0001], ["мм²", 0.000001]],
	"sigma": [["МПа", 1.0e6], ["Па", 1.0], ["ГПа", 1.0e9]],
	"elasticity": [["ГПа", 1.0e9], ["Па", 1.0], ["МПа", 1.0e6]],
	"force": [["Н·м", 1.0], ["кН·м", 1000.0]],
	"node_force": [["Н", 1.0], ["кН", 1000.0]],
}
const PARAMETER_STEPS := [1.0, 0.1, 0.01]

