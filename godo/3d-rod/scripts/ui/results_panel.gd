extends PanelContainer

signal report_requested
signal close_requested

const Processor = preload("res://scripts/workspace/processor.gd")
const RodData = preload("res://scripts/projects/rod_data.gd")
const ALL_DATA := 0
const SELECTED_SECTIONS := 2
const FIRST_SECTION_ID := 3
const INK := Color("182a39")

var mode: OptionButton
var section_filter: MenuButton
var node_group: VBoxContainer
var nodes: Tree
var sections: Tree
var strength: Tree
var probe: Tree
var no_sections: Label
var selector: OptionButton
var coordinate: SpinBox
var rods: Array[Dictionary] = []
var displacement := PackedFloat64Array()
var selected_sections: Dictionary = {}
var source_rows: Dictionary = {}
var shown_rows: Dictionary = {}
var headings: Dictionary = {}
var sorts: Dictionary = {}

func _ready() -> void:
	add_theme_stylebox_override("panel", _box(Color("ecf3fa"), 12))
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 8)
	add_child(content)
	var header := HBoxContainer.new()
	content.add_child(header)
	var title := _label(header, "Результаты расчёта")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 17)
	header.add_child(_button("Сохранить отчёт…", func(): report_requested.emit()))
	var close := _button("×", func(): close_requested.emit())
	close.tooltip_text = "Скрыть табличные данные"
	header.add_child(close)

	var tabs := TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tabs.add_theme_stylebox_override("panel", _box(Color("ecf3fa"), 6))
	for key in ["font_selected_color", "font_unselected_color", "font_hovered_color"]:
		tabs.add_theme_color_override(key, INK)
	tabs.add_theme_stylebox_override("tab_selected", _box(Color("c9d9ed"), 6))
	tabs.add_theme_stylebox_override("tab_unselected", _box(Color("e2e9ee"), 6))
	tabs.add_theme_stylebox_override("tab_hovered", _box(Color("d5e2f3"), 6))
	content.add_child(tabs)

	var tables_tab := _tab(tabs, "Таблицы")
	var filters := HBoxContainer.new()
	tables_tab.add_child(filters)
	mode = OptionButton.new()
	for caption in ["Общая таблица", "Только участки", "Выбранные участки"]:
		mode.add_item(caption)
	mode.item_selected.connect(func(_index: int): _refresh_tables())
	filters.add_child(mode)
	section_filter = MenuButton.new()
	filters.add_child(section_filter)
	var popup := section_filter.get_popup()
	popup.max_size = Vector2i(0, 420)
	popup.hide_on_item_selection = false
	popup.hide_on_checkable_item_selection = false
	popup.id_pressed.connect(_change_selection)
	section_filter.hide()

	node_group = VBoxContainer.new()
	tables_tab.add_child(node_group)
	_label(node_group, "Узлы")
	nodes = _table(node_group, ["Узел", "u, м", "|R|, Н"], [52, 94, 94])
	nodes.custom_minimum_size.y = 108
	_label(tables_tab, "Участки · начало, середина и конец")
	sections = _table(tables_tab, ["Участок", "x, м", "|N|, Н", "σ, Па", "u, м"], [72, 78, 84, 84, 88])
	sections.size_flags_vertical = Control.SIZE_EXPAND_FILL
	no_sections = _label(tables_tab, "Выберите участки, чтобы показать их результаты.")
	no_sections.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	no_sections.hide()

	var strength_tab := _tab(tabs, "Прочность")
	strength = _table(strength_tab, ["Участок", "max |σ|, Па", "[σ], Па", "Оценка"], [72, 103, 91, 146])
	strength.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var probe_tab := _tab(tabs, "В сечении")
	selector = OptionButton.new()
	selector.item_selected.connect(_select_section)
	probe_tab.add_child(selector)
	var coordinate_row := HBoxContainer.new()
	probe_tab.add_child(coordinate_row)
	_label(coordinate_row, "Координата x, м")
	coordinate = SpinBox.new()
	coordinate.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	coordinate.step = 0.0
	coordinate.value_changed.connect(_update_probe)
	coordinate_row.add_child(coordinate)
	probe = _table(probe_tab, ["x, м", "|N|, Н", "σ, Па", "u, м"], [81, 92, 92, 92], false)
	probe.custom_minimum_size.y = 73

func _tab(tabs: TabContainer, title: String) -> VBoxContainer:
	var tab := VBoxContainer.new()
	tab.name = title
	tab.add_theme_constant_override("separation", 6)
	tabs.add_child(tab)
	return tab

func _box(color: Color, padding: int = 0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = Color("a9bbcf")
	style.set_border_width_all(1)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		style.set_content_margin(side, padding)
	return style

func _label(parent: Control, title: String) -> Label:
	var label := Label.new()
	label.text = title
	parent.add_child(label)
	return label

func _button(title: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = title
	button.pressed.connect(action)
	return button

func _table(parent: Control, titles: Array, widths: Array, sortable: bool = true) -> Tree:
	var table := Tree.new()
	table.columns = titles.size()
	table.column_titles_visible = true
	table.hide_root = true
	table.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	table.add_theme_font_size_override("font_size", 13)
	table.add_theme_font_size_override("title_button_font_size", 13)
	table.add_theme_color_override("font_color", INK)
	table.add_theme_color_override("font_selected_color", INK)
	table.add_theme_color_override("title_button_color", INK)
	table.add_theme_stylebox_override("panel", _box(Color("f9fbfd")))
	for state in ["title_button_normal", "title_button_hover", "title_button_pressed"]:
		table.add_theme_stylebox_override(state, _box(Color("dce7f2"), 4))
	parent.add_child(table)
	headings[table] = titles
	for i in range(titles.size()):
		table.set_column_custom_minimum_width(i, widths[i])
		table.set_column_title(i, titles[i])
	if sortable:
		table.column_title_clicked.connect(_sort_column.bind(table))
	return table

func load_results(model: Array[Dictionary], result: Dictionary) -> void:
	rods = model
	displacement = result["displacements"]
	var reactions: PackedFloat64Array = result["reactions"]
	var node_rows: Array = []
	for i in range(displacement.size()):
		node_rows.append([i + 1, displacement[i], absf(reactions[i])])
	var section_rows: Array = []
	var strength_rows: Array = []
	selected_sections.clear()
	selector.clear()
	var popup := section_filter.get_popup()
	popup.clear()
	popup.add_item("Выбрать все", 0)
	popup.add_item("Снять выбор", 1)
	popup.add_separator()
	for i in range(rods.size()):
		var length := RodData.value(rods[i], "length")
		var maximum := 0.0
		for x in [0.0, length / 2.0, length]:
			var sample := _sample(i, x)
			section_rows.append([i + 1, x, absf(sample.n), sample.stress, sample.u])
			maximum = maxf(maximum, absf(sample.stress))
		var limit := RodData.value(rods[i], "sigma")
		strength_rows.append([i + 1, maximum, limit, strength_status(maximum, limit)])
		var title := "Участок %d" % (i + 1)
		selected_sections[i + 1] = true
		selector.add_item(title)
		popup.add_check_item(title, FIRST_SECTION_ID + i)
		popup.set_item_checked(popup.item_count - 1, true)
	source_rows[nodes] = node_rows
	source_rows[sections] = section_rows
	source_rows[strength] = strength_rows
	selector.select(0)
	_select_section(0)
	_refresh_tables()

func _sample(index: int, x: float) -> Dictionary:
	return Processor.sample(rods[index], displacement[index], displacement[index + 1], x)

func _select_section(index: int) -> void:
	if index < 0 or index >= rods.size():
		return
	coordinate.set_block_signals(true)
	coordinate.max_value = RodData.value(rods[index], "length")
	coordinate.value = 0.0
	coordinate.set_block_signals(false)
	_update_probe(0.0)

func _update_probe(x: float) -> void:
	if selector.selected < 0 or selector.selected >= rods.size():
		return
	var sample := _sample(selector.selected, x)
	shown_rows[probe] = [[x, absf(sample.n), sample.stress, sample.u]]
	_render(probe)

func _change_selection(id: int) -> void:
	if id < FIRST_SECTION_ID:
		for number in selected_sections:
			selected_sections[number] = id == 0
	else:
		var number := id - FIRST_SECTION_ID + 1
		selected_sections[number] = not selected_sections[number]
	var popup := section_filter.get_popup()
	for number in selected_sections:
		popup.set_item_checked(popup.get_item_index(FIRST_SECTION_ID + number - 1), selected_sections[number])
	_refresh_tables()

func _refresh_tables() -> void:
	if not source_rows.has(nodes):
		return
	node_group.visible = mode.selected == ALL_DATA
	var filtering := mode.selected == SELECTED_SECTIONS
	section_filter.visible = filtering
	shown_rows[nodes] = source_rows[nodes]
	if filtering:
		shown_rows[sections] = source_rows[sections].filter(func(row: Array) -> bool: return selected_sections[row[0]])
		shown_rows[strength] = source_rows[strength].filter(func(row: Array) -> bool: return selected_sections[row[0]])
		var count := selected_sections.values().count(true)
		section_filter.text = "Участки: %d из %d" % [count, rods.size()]
	else:
		shown_rows[sections] = source_rows[sections]
		shown_rows[strength] = source_rows[strength]
	no_sections.visible = shown_rows[sections].is_empty()
	for table in [nodes, sections, strength]:
		_render(table)

func _sort_column(column: int, mouse_button: int, table: Tree) -> void:
	if mouse_button != MOUSE_BUTTON_LEFT:
		return
	var current: Vector2i = sorts.get(table, Vector2i(-1, 1))
	sorts[table] = Vector2i(column, -current.y if current.x == column else 1)
	_render(table)

func _render(table: Tree) -> void:
	var rows: Array = shown_rows.get(table, []).duplicate()
	var sorting: Vector2i = sorts.get(table, Vector2i(-1, 1))
	for i in range(table.columns):
		var arrow := ""
		if sorting.x == i:
			arrow = " ↑" if sorting.y > 0 else " ↓"
		table.set_column_title(i, headings[table][i] + arrow)
	if sorting.x >= 0:
		rows.sort_custom(func(a: Array, b: Array) -> bool:
			if a[sorting.x] != b[sorting.x]:
				return a[sorting.x] < b[sorting.x] if sorting.y > 0 else a[sorting.x] > b[sorting.x]
			if a[0] != b[0]:
				return a[0] < b[0]
			return a[1] < b[1])
	table.clear()
	var root := table.create_item()
	for i in range(rows.size()):
		var item := table.create_item(root)
		var row: Array = rows[i]
		for column in range(row.size()):
			var value: Variant = row[column]
			var caption := str(value) if value is int or value is String else format_value(float(value))
			if table == strength and column == 2 and value == 0.0:
				caption = "—"
			item.set_text(column, caption)
			item.set_tooltip_text(column, caption)
			if value is float:
				item.set_text_alignment(column, HORIZONTAL_ALIGNMENT_RIGHT)
			if table == strength and column == 3 and row[2] > 0.0:
				item.set_custom_color(column, Color("a1262e") if row[1] > row[2] else Color("236641"))
			if i % 2 == 1:
				item.set_custom_bg_color(column, Color("eaf1f8"))

static func format_value(value: float) -> String:
	var parts := String.num_scientific(value).split("e")
	if parts.size() == 2:
		return String.num(float(parts[0]), 5) + "e" + parts[1]
	return String.num(value, 5)

static func strength_status(maximum: float, limit: float) -> String:
	if limit <= 0.0:
		return "[σ] не задано"
	return "В норме" if maximum <= limit else "Превышено"

