extends Node
## Outpost resource economy. Construction materials are spent by the build
## system; energy is generated and consumed by powered structures every frame.
##
## Energy is stored in a buffer. While the buffer holds charge, requested
## structures keep running and the reserve drains. Once it is empty the grid
## sheds load by priority so the most important defenses stay online.

signal changed

const POWER_GROUP := &"power_grid"
const ECONOMY_GROUP := &"economy"
const STORAGE_GROUP := &"material_storage"
const ENERGY_EPSILON := 0.001

@export var starting_materials := 1200.0
@export var base_material_capacity := 2000.0
@export var energy_capacity := 160.0
@export var starting_energy := 120.0
@export var base_generation := 0.0

var materials := 0.0
var energy := 0.0

var _generation := 0.0
var _demand := 0.0
var _allocated := 0.0
var _material_capacity := 2000.0
var _shortage := false
var _last_snapshot := {}

func _ready() -> void:
	add_to_group(ECONOMY_GROUP)
	materials = maxf(0.0, starting_materials)
	energy_capacity = maxf(1.0, energy_capacity)
	energy = clampf(starting_energy, 0.0, energy_capacity)
	_material_capacity = maxf(0.0, base_material_capacity)
	materials = minf(materials, _material_capacity)
	_update_grid(0.0)
	_publish(true)

func _process(delta: float) -> void:
	if delta <= 0.0:
		return
	_update_grid(delta)
	_publish()

func get_materials() -> int:
	return floori(materials)

## Materials the outpost can hold. Service crates raise this ceiling.
func get_material_capacity() -> float:
	return _material_capacity

func storage_bonus() -> float:
	return maxf(0.0, _material_capacity - base_material_capacity)

func get_energy() -> float:
	return energy

func get_generation() -> float:
	return _generation

func get_demand() -> float:
	return _demand

func get_allocated() -> float:
	return _allocated

func has_shortage() -> bool:
	return _shortage

func can_afford(cost: float) -> bool:
	return materials + 0.0001 >= maxf(0.0, cost)

## Spends construction material. Returns false and leaves the stock untouched
## when the outpost cannot pay.
func spend(cost: float) -> bool:
	if not can_afford(cost):
		return false
	materials = maxf(0.0, materials - cost)
	_publish(true)
	return true

func add_materials(amount: float) -> void:
	if amount <= 0.0:
		return
	materials = minf(_material_capacity, materials + amount)
	_publish(true)

func energy_fraction() -> float:
	return clampf(energy / maxf(energy_capacity, 0.001), 0.0, 1.0)

func grid_status_text() -> String:
	if _shortage:
		return "POWER DEFICIT"
	if _demand > 0.0 and energy <= 0.01:
		return "RESERVE DRAINING"
	return "GRID STABLE"

func _update_grid(delta: float) -> void:
	var capacity := maxf(0.0, base_material_capacity)
	for node in get_tree().get_nodes_in_group(STORAGE_GROUP):
		if not is_instance_valid(node) or node.is_queued_for_deletion():
			continue
		if node.has_method("storage_capacity"):
			capacity += maxf(0.0, float(node.call("storage_capacity")))
	_material_capacity = capacity
	if materials > _material_capacity:
		materials = _material_capacity

	var consumers: Array[Node] = []
	var requested: Array[Node] = []
	var generation := maxf(0.0, base_generation)
	for node in get_tree().get_nodes_in_group(POWER_GROUP):
		if not is_instance_valid(node) or node.is_queued_for_deletion():
			continue
		if node.has_method("energy_output"):
			generation += maxf(0.0, float(node.energy_output()))
		if node.has_method("get_energy_use") and float(node.get_energy_use()) > 0.0:
			consumers.append(node)
			if node.has_method("is_power_requested") and bool(node.is_power_requested()):
				requested.append(node)
	_generation = generation

	var total_demand := 0.0
	for node in requested:
		total_demand += maxf(0.0, float(node.energy_demand()))
	_demand = total_demand

	requested.sort_custom(func(a: Node, b: Node) -> bool:
		return float(a.get_power_priority()) > float(b.get_power_priority()))

	var deficit := total_demand > generation + 0.0001
	var reserve_available := energy > ENERGY_EPSILON
	var active: Dictionary = {}
	if not deficit or reserve_available:
		# The grid covers the load, or the buffer covers the shortfall.
		for node in requested:
			active[node] = true
	else:
		# The buffer is empty, so shed by priority. While shed, the buffer is
		# deliberately not recharged by any leftover generation: otherwise a
		# few frames of surplus would flip the whole grid back on and the
		# allocation would oscillate between all-on and shedding forever.
		var budget := generation
		for node in requested:
			var need := maxf(0.0, float(node.energy_demand()))
			if need <= budget + 0.0001:
				active[node] = true
				budget -= need
	_allocated = 0.0
	for node in requested:
		if active.has(node):
			_allocated += maxf(0.0, float(node.energy_demand()))

	var was_shortage := _shortage
	for node in consumers:
		var wanted := requested.has(node)
		var powered := bool(active.get(node, false))
		if not wanted:
			# A structure the operator switched off is not asking for power.
			powered = true
		if node.has_method("set_grid_power"):
			node.set_grid_power(powered)

	if delta > 0.0:
		var net := generation - _allocated
		if deficit and not reserve_available:
			net = 0.0
		energy = clampf(energy + net * delta, 0.0, energy_capacity)
	_shortage = deficit and energy <= ENERGY_EPSILON
	if _shortage != was_shortage:
		_publish(true)

func _publish(force := false) -> void:
	var snapshot := {
		"materials": get_materials(),
		"material_capacity": roundi(_material_capacity),
		"energy": roundi(energy),
		"capacity": roundi(energy_capacity),
		"generation": roundi(_generation),
		"demand": roundi(_demand),
		"shortage": _shortage,
	}
	if force or snapshot != _last_snapshot:
		_last_snapshot = snapshot
		changed.emit()
