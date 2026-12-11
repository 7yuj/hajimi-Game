extends Control

signal stable_era_changed(active: bool)

const UI := preload("res://scripts/ui/ui_tokens.gd")
const SUN_SHADER := preload("res://scripts/ui/title_sun.gdshader")
const MASSES := [1.55, 1.0, 0.62]
const RADII := [62.0, 36.0, 20.0]
const COLORS := [Color("#b52e18"), Color("#ffad53"), Color("#e2f5ff")]
const TRAIL_COLORS := [Color("#d24124"), Color("#ed9954"), Color("#a6d7ff")]
const SAMPLE_TIME := 0.065
const TRAIL_POINTS := 64
const TRAIL_ALPHAS := [0.52, 0.11, 0.045]
const TRAIL_WIDTHS := [1.9, 4.5, 9.0]

var _points: Array[Vector2] = [Vector2(-2.78, -0.36), Vector2(0.0, 0.26), Vector2(2.67, -0.65)]
var _speeds: Array[Vector2] = [Vector2(-0.22, 0.35), Vector2(0.07, -0.53), Vector2(0.23, 0.32)]
var _trails: Array[PackedVector2Array] = []
var _trail_cursor := 0
var _until_sample := SAMPLE_TIME
var _disks: Array[ColorRect] = []
var _active_age := 0.0
var _era_left := 0.0
var _era_cooldown := 0.0
var _sophon := -1
var _sophon_age := 0.0
var _arrival := 0.0
var _arrival_fade := 1.0
var _low_quality := false


func _ready() -> void:
	var initial_points := _points.duplicate()
	var initial_speeds := _speeds.duplicate()
	for step in range((TRAIL_POINTS - 1) * 4):
		_integrate(-SAMPLE_TIME / 4.0)
	for index in range(MASSES.size()):
		var history := PackedVector2Array()
		history.resize(TRAIL_POINTS)
		_trails.append(history)
		var disk := ColorRect.new()
		disk.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var material := ShaderMaterial.new()
		material.shader = SUN_SHADER
		material.set_shader_parameter("sun_color", COLORS[index])
		material.set_shader_parameter("seed", 1.75 * index + 1.0)
		disk.material = material
		add_child(disk)
		_disks.append(disk)
	for sample in range(TRAIL_POINTS):
		_record_sample()
		for step in range(4):
			_integrate(SAMPLE_TIME / 4.0)
	_points.assign(initial_points)
	_speeds.assign(initial_speeds)
	clip_contents = true
	resized.connect(_update_visuals)
	set_physics_process(false)
	_update_visuals()


func set_low_quality(value: bool) -> void:
	_low_quality = value
	queue_redraw()


func set_arrival(progress: float, fade: float) -> void:
	_arrival = progress
	_arrival_fade = fade
	_update_visuals()


func _physics_process(delta: float) -> void:
	_integrate(delta)
	_until_sample -= delta
	if _until_sample <= 0.0:
		_record_sample()
		_until_sample += SAMPLE_TIME

	_active_age += delta
	_era_cooldown = maxf(_era_cooldown - delta, 0.0)
	if _era_left > 0.0:
		_era_left = maxf(_era_left - delta, 0.0)
		if _era_left == 0.0:
			stable_era_changed.emit(false)
	elif _active_age > 4.0 and _era_cooldown == 0.0 and _alignment() < 0.085:
		_era_left = 4.0
		_era_cooldown = 13.0
		stable_era_changed.emit(true)

	if _sophon >= 0:
		_sophon_age += delta
		if _sophon_age >= 2.75:
			_sophon = -1
	_update_visuals()


func _integrate(delta: float) -> void:
	for index in range(MASSES.size()):
		var point := _points[index]
		var acceleration := Vector2(-0.095 * point.x, -0.31 * point.y)
		for other in range(MASSES.size()):
			if index == other:
				continue
			var separation := _points[other] - point
			var distance_squared := separation.length_squared() + 0.38
			acceleration += separation * (0.50 * MASSES[other] / (distance_squared * sqrt(distance_squared)))
		_speeds[index] += acceleration * delta
	for index in range(MASSES.size()):
		_points[index] += _speeds[index] * delta


func _record_sample() -> void:
	for index in range(MASSES.size()):
		_trails[index][_trail_cursor] = _points[index]
	_trail_cursor = (_trail_cursor + 1) % TRAIL_POINTS


func _alignment() -> float:
	var ab := _points[1] - _points[0]
	var ac := _points[2] - _points[0]
	return absf(ab.cross(ac)) / maxf(maxf(ab.length_squared(), ac.length_squared()), 0.1)


func _unit() -> float:
	var viewport_size := get_viewport_rect().size
	return minf(viewport_size.x / 1280.0, viewport_size.y / 720.0)


func _screen(point: Vector2, index: int) -> Vector2:
	var unit := _unit()
	# Project the orbit into the upper display area, including clearance for the halo.
	var clearance := minf(float(RADII[index]) * 1.42 * unit + 7.0, size.y * 0.43)
	var center_y := size.y * 0.55
	var half_range := maxf(1.0, minf(center_y - clearance, size.y - clearance - center_y))
	var y := center_y + half_range * tanh(81.0 * point.y * unit / half_range)
	return Vector2(size.x * 0.5 + 116.0 * point.x * unit, y)


func _sun_position(index: int) -> Vector2:
	var end := _screen(_points[index], index)
	return end + Vector2((index - 1) * 95.0, -170.0) * _unit() * (1.0 - _arrival)


func _unfold_amount() -> float:
	return smoothstep(0.0, 0.56, _sophon_age) * (1.0 - smoothstep(1.96, 2.75, _sophon_age))


func open_sophon_at(screen_point: Vector2) -> bool:
	if _arrival < 0.96 or _sophon >= 0:
		return false
	for index in range(MASSES.size()):
		var hit_radius := maxf(RADII[index] * _unit(), 32.0)
		if screen_point.distance_to(_sun_position(index)) <= hit_radius:
			_sophon = index
			_sophon_age = 0.0
			return true
	return false


func _update_visuals() -> void:
	for index in range(_disks.size()):
		var disk := _disks[index]
		var diameter: float = RADII[index] * _unit() * 5.8
		disk.size = Vector2.ONE * diameter
		disk.position = _sun_position(index) - disk.size * 0.5
		disk.modulate.a = _arrival_fade * (1.0 - _unfold_amount() if index == _sophon else 1.0)
	queue_redraw()


func _draw() -> void:
	if _trails.is_empty() or _arrival_fade <= 0.0:
		return
	var unit := _unit()
	var layers := 1 if _low_quality else 3
	for index in range(MASSES.size()):
		var history := _trails[index]
		var previous := _screen(history[_trail_cursor], index)
		for sample in range(1, TRAIL_POINTS + 1):
			var point := _screen(history[(_trail_cursor + sample) % TRAIL_POINTS], index) if sample < TRAIL_POINTS else _sun_position(index)
			var strength := pow(float(sample) / TRAIL_POINTS, 1.7) * _arrival * _arrival_fade
			var trail_color: Color = TRAIL_COLORS[index]
			for layer in range(layers, 0, -1):
				var alpha := TRAIL_ALPHAS[layer - 1] as float
				var width := TRAIL_WIDTHS[layer - 1] as float
				draw_line(previous, point, Color(trail_color, alpha * strength), maxf(width * unit, 1.0), true)
			previous = point

	if _sophon >= 0:
		_draw_sophon(_sun_position(_sophon), RADII[_sophon] * unit, _unfold_amount())


func _draw_sophon(center: Vector2, radius: float, unfold: float) -> void:
	var ink := Color(COLORS[_sophon].lerp(UI.CYAN, 0.72), 0.75 * sqrt(unfold))
	for line in range(9):
		var latitude := lerpf(-1.0, 1.0, line / 8.0)
		var row := PackedVector2Array()
		var column := PackedVector2Array()
		for point in range(25):
			var longitude := lerpf(-1.0, 1.0, point / 24.0)
			row.append(center + _grid_point(longitude, latitude, radius, unfold))
			column.append(center + _grid_point(latitude, longitude, radius, unfold))
		draw_polyline(row, ink, 1.0, true)
		draw_polyline(column, ink, 1.0, true)


func _grid_point(u: float, v: float, radius: float, unfold: float) -> Vector2:
	var globe := Vector2(sin(u * PI * 0.5) * cos(v * PI * 0.5), sin(v * PI * 0.5))
	var grid := Vector2(u * 1.75, v * 0.90 + (1.0 - u * u) * 0.08)
	return globe.lerp(grid, unfold) * radius
