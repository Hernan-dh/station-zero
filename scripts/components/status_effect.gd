extends Resource

@export var id: StringName = &"effect"
@export_range(0.0, 120.0) var duration := 3.0
@export var max_stacks := 1
@export_range(0.02, 10.0) var tick_interval := 1.0
@export var damage_per_tick := 0.0
@export_range(0.0, 10.0) var move_speed_multiplier := 1.0
@export_range(0.0, 10.0) var cooldown_rate_multiplier := 1.0
@export_range(0.0, 10.0) var damage_taken_multiplier := 1.0
@export_range(0.0, 10.0) var damage_dealt_multiplier := 1.0
@export var stun := false
var source: Node

var remaining := 0.0
var stacks := 1
var _tick_timer := 0.0

func begin(origin: Node = null) -> void:
	source = origin
	stacks = maxi(stacks, 1)
	remaining = maxf(duration, 0.0)
	_tick_timer = 0.0

func copy_for(origin: Node = null) -> Resource:
	var effect := duplicate(false) as Resource
	effect.set("stacks", 1)
	effect.call("begin", origin)
	return effect

func refresh(origin: Node = null, add_stack := true) -> void:
	source = origin
	if add_stack and max_stacks > 1:
		stacks = mini(max_stacks, stacks + 1)
	remaining = maxf(remaining, duration)

func advance(delta: float) -> float:
	remaining = maxf(0.0, remaining - delta)
	if damage_per_tick <= 0.0:
		return 0.0
	_tick_timer += delta
	var interval := maxf(tick_interval, 0.02)
	var ticks := int(_tick_timer / interval)
	if ticks <= 0:
		return 0.0
	_tick_timer -= float(ticks) * interval
	return damage_per_tick * float(ticks * stacks)

func modifier(property: StringName) -> float:
	var value := float(get(property))
	if is_equal_approx(value, 1.0):
		return 1.0
	return pow(maxf(value, 0.0), stacks)

func is_expired() -> bool:
	return remaining <= 0.0

func remaining_fraction() -> float:
	if duration <= 0.0:
		return 0.0
	return clampf(remaining / duration, 0.0, 1.0)
