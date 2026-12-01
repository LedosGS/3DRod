extends RefCounted

const RodData = preload("res://scripts/projects/rod_data.gd")

# Linear axial finite elements in SI units. Both supported end types restrain axial motion.
static func solve(rods: Array, points: Array) -> Dictionary:
	var n := points.size()
	if rods.is_empty() or n != rods.size() + 1:
		return {"error": "Некорректная схема: число узлов должно быть на единицу больше числа участков."}
	var diagonal := PackedFloat64Array()
	var off := PackedFloat64Array()
	var loads := PackedFloat64Array()
	diagonal.resize(n)
	off.resize(n - 1)
	loads.resize(n)
	var fixed: Array[bool] = []
	var any_fixed := false
	for i in range(n):
		loads[i] = RodData.value(points[i], "node_force")
		if not is_finite(loads[i]): return {"error": "Узел %d: нагрузка F должна быть конечной." % (i + 1)}
		var restrained := RodData.support(points[i], i == 0 or i == n - 1) != "none"
		fixed.append(restrained)
		any_fixed = any_fixed or restrained
	if not any_fixed:
		return {"error": "Конструкция не закреплена: задайте хотя бы одну опору."}
	for i in range(n - 1):
		var rod: Dictionary = rods[i]
		var length := RodData.value(rod, "length")
		var area := RodData.section_area(rod)
		var elasticity := RodData.value(rod, "elasticity")
		var q := RodData.value(rod, "force")
		if not is_finite(length) or not is_finite(area) or not is_finite(elasticity) or not is_finite(q) or length <= 0.0 or area <= 0.0 or elasticity <= 0.0:
			return {"error": "Участок %d: длина L, площадь A и модуль E должны быть конечными и больше нуля." % (i + 1)}
		var k := elasticity * area / length
		if not is_finite(k) or k <= 0.0:
			return {"error": "Участок %d: недопустимая жёсткость EA/L." % (i + 1)}
		diagonal[i] += k
		diagonal[i + 1] += k
		off[i] = -k
		loads[i] += q * length / 2.0
		loads[i + 1] += q * length / 2.0
	# Impose zero displacements without altering the saved equilibrium equations.
	var d := diagonal.duplicate()
	var upper := off.duplicate()
	var rhs := loads.duplicate()
	for i in range(n):
		if fixed[i]:
			d[i] = 1.0
			rhs[i] = 0.0
			if i > 0: upper[i - 1] = 0.0
			if i < n - 1: upper[i] = 0.0
	for i in range(1, n):
		var factor := upper[i - 1] / d[i - 1]
		d[i] -= factor * upper[i - 1]
		rhs[i] -= factor * rhs[i - 1]
		if not is_finite(d[i]) or d[i] <= 0.0:
			return {"error": "Не удалось решить систему: проверьте жёсткости и закрепления."}
	var displacement := PackedFloat64Array()
	displacement.resize(n)
	displacement[n - 1] = rhs[n - 1] / d[n - 1]
	for i in range(n - 2, -1, -1):
		displacement[i] = (rhs[i] - upper[i] * displacement[i + 1]) / d[i]
	var reactions := PackedFloat64Array()
	reactions.resize(n)
	for i in range(n):
		if not is_finite(displacement[i]):
			return {"error": "Расчёт вышел за допустимый диапазон чисел."}
		var residual := diagonal[i] * displacement[i] - loads[i]
		if i > 0: residual += off[i - 1] * displacement[i - 1]
		if i < n - 1: residual += off[i] * displacement[i + 1]
		reactions[i] = residual if fixed[i] else 0.0
	return {"displacements": displacement, "reactions": reactions}

static func sample(rod: Dictionary, u0: float, u1: float, x: float) -> Dictionary:
	var length := RodData.value(rod, "length")
	var area := RodData.section_area(rod)
	var e := RodData.value(rod, "elasticity")
	var q := RodData.value(rod, "force")
	x = clampf(x, 0.0, length)
	var u := u0 + x / length * (u1 - u0) + q * x * (length - x) / (2.0 * e * area)
	var force := e * area / length * (u1 - u0) + q * (length / 2.0 - x)
	return {"u": u, "n": force, "stress": force / area}
