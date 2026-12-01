extends SceneTree

const Processor = preload("res://scripts/workspace/processor.gd")

func near(actual: float, expected: float, tolerance: float = 1.0e-8) -> void:
	assert(absf(actual - expected) <= tolerance * maxf(1.0, absf(expected)), "%s != %s" % [actual, expected])

func _initialize() -> void:
	var rod := {"length": 2.0, "area": 0.5, "elasticity": 200.0, "force": 0.0}
	var r := Processor.solve([rod], [{"support": "fixed"}, {"support": "none", "force": 10.0}])
	assert(not r.has("error"))
	near(r.displacements[1], 0.2)
	near(r.reactions[0], -10.0)
	var v := Processor.sample(rod, r.displacements[0], r.displacements[1], 1.0)
	near(v.n, 10.0)
	near(v.stress, 20.0)
	near(v.u, 0.1)
	rod.force = 4.0
	r = Processor.solve([rod], [{"support": "fixed"}, {"support": "fixed"}])
	near(r.reactions[0], -4.0)
	near(r.reactions[1], -4.0)
	v = Processor.sample(rod, r.displacements[0], r.displacements[1], 1.0)
	near(v.n, 0.0)
	near(v.u, 0.02)
	near(Processor.sample(rod, 0.0, 0.0, 0.0).n, 4.0)
	near(Processor.sample(rod, 0.0, 0.0, 2.0).n, -4.0)
	var rods := [{"length": 1.0, "area": 1.0, "elasticity": 100.0}, {"length": 1.0, "area": 1.0, "elasticity": 200.0}]
	r = Processor.solve(rods, [{"support": "fixed"}, {"support": "none"}, {"support": "none", "force": 10.0}])
	near(r.displacements[1], 0.1)
	near(r.displacements[2], 0.15)
	assert(Processor.solve([rod], [{"support": "none"}, {"support": "none"}]).has("error"))
	rod.elasticity = 0.0
	assert(Processor.solve([rod], [{"support": "fixed"}, {"support": "none"}]).has("error"))
	print("PROCESSOR TESTS PASSED")
	call_deferred("_test_workspace")

func _test_workspace() -> void:
	var scene = load("res://scenes/workspace.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	scene.startup_dialog.hide()
	scene._create_project()
	scene._add_section()
	scene.section_parameters[0]["elasticity"] = 200.0
	scene.section_parameters[0]["force"] = 12.0
	scene.point_parameters[2]["support"] = "none"
	scene.point_parameters[2]["force"] = 10.0
	scene._on_calculate()
	assert(not scene.postprocessor.post_mode)
	assert(not scene.postprocessor.result.is_empty())
	_click_button(scene.scheme_buttons[-1])
	assert(scene.section_count == 3)
	assert(scene.postprocessor.result.is_empty())
	scene._select_item("section", 3)
	_click_button(scene.scheme_buttons[-2])
	assert(scene.section_count == 2)
	scene._select_item("point", 3)
	scene.node_force_input.value = -10.0
	assert(scene.node_force_input.value == 10.0)
	assert(scene.point_parameters[2].force == -10.0)
	var direction: Button = scene.node_force_input.get_meta("force_direction")
	assert(direction.text == "←")
	direction.button_pressed = false
	assert(scene.point_parameters[2].force == 10.0)
	scene._on_calculate()
	scene.postprocessor.mode_button.button_pressed = true
	assert(scene.postprocessor.post_mode)
	assert(not scene.postprocessor.panel.visible)
	assert(scene.postprocessor.drawer_button.visible)
	assert(not scene.parameters_panel.visible)
	assert(not scene.rotation_button.visible and not scene.dimensions_button.visible)
	assert(not scene.scheme_buttons[-1].visible and not scene.scheme_buttons[-2].visible)
	scene.postprocessor.drawer_button.button_pressed = true
	await create_timer(0.32).timeout
	var panel = scene.postprocessor.panel
	assert(panel.visible and scene.postprocessor.drawer_progress == 1.0)
	assert(panel.nodes.get_root().get_child_count() == 3)
	var first_reaction: float = scene.postprocessor.result.reactions[0]
	assert(first_reaction < 0.0)
	near(float(panel.nodes.get_root().get_first_child().get_text(2)), absf(first_reaction), 1.0e-5)
	assert(panel.sections.get_root().get_child_count() == 6)
	panel.mode.select(1)
	panel.mode.item_selected.emit(1)
	assert(not panel.node_group.visible)
	assert(panel.sections.get_root().get_child_count() == 6)
	panel.mode.select(2)
	panel.mode.item_selected.emit(2)
	panel.section_filter.get_popup().id_pressed.emit(panel.FIRST_SECTION_ID)
	assert(panel.sections.get_root().get_child_count() == 3)
	assert(panel.sections.get_root().get_first_child().get_text(0) == "2")
	var choices: PopupMenu = panel.section_filter.get_popup()
	assert(not choices.is_item_checked(choices.get_item_index(panel.FIRST_SECTION_ID)))
	assert(panel.strength.get_root().get_child_count() == 1)
	panel.mode.select(0)
	panel.mode.item_selected.emit(0)
	panel.sections.column_title_clicked.emit(2, MOUSE_BUTTON_LEFT)
	var minimum: float = float(panel.sections.get_root().get_first_child().get_text(2))
	panel.sections.column_title_clicked.emit(2, MOUSE_BUTTON_LEFT)
	var maximum: float = float(panel.sections.get_root().get_first_child().get_text(2))
	assert(minimum < maximum)
	panel.selector.select(1)
	panel.selector.item_selected.emit(1)
	panel.coordinate.value = 0.25
	assert(float(panel.probe.get_root().get_first_child().get_text(0)) == 0.25)
	assert(scene.postprocessor.make_report().contains("УЧАСТКИ"))
	assert(scene.postprocessor.make_report().contains("ИСХОДНЫЕ ДАННЫЕ"))
	panel.close_requested.emit()
	await create_timer(0.32).timeout
	assert(not panel.visible and scene.postprocessor.drawer_progress == 0.0)
	scene.rod_controller.toggle_real_dimensions(true)
	assert(scene.postprocessor.post_mode)
	await process_frame
	scene.postprocessor.set_mode(false)
	assert(scene.parameters_panel.visible)
	assert(scene.rotation_button.visible and scene.dimensions_button.visible)
	assert(not scene.postprocessor.drawer_button.visible)
	assert(not scene.postprocessor.panel.visible)
	assert(not scene.postprocessor.result.is_empty())
	_click_button(scene.scheme_buttons[-1])
	assert(scene.section_count == 3)
	assert(scene.postprocessor.result.is_empty())
	scene._select_item("section", 3)
	_click_button(scene.scheme_buttons[-2])
	assert(scene.section_count == 2)
	print("WORKSPACE TESTS PASSED")
	quit()



func _click_button(button: Button) -> void:
	assert(button.is_visible_in_tree() and not button.disabled)
	var press := InputEventMouseButton.new()
	press.position = button.get_global_rect().get_center()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	root.push_input(press, true)
	var release := press.duplicate() as InputEventMouseButton
	release.pressed = false
	root.push_input(release, true)
