extends RefCounted

const ENEMY := &"enemy"
const ALLY := &"ally"
const PLAYER := &"player"
const NEUTRAL := &"neutral"

static func normalize(value: Variant) -> StringName:
	var faction := StringName(value)
	if faction == &"":
		return NEUTRAL
	return faction

static func are_friendly(first: StringName, second: StringName) -> bool:
	if first == NEUTRAL or second == NEUTRAL:
		return false
	if first == second:
		return true
	var first_side := _side(first)
	var second_side := _side(second)
	return first_side != &"" and first_side == second_side

static func are_hostile(first: StringName, second: StringName) -> bool:
	if first == NEUTRAL or second == NEUTRAL:
		return false
	return not are_friendly(first, second)

static func _side(faction: StringName) -> StringName:
	match faction:
		PLAYER, ALLY:
			return &"station"
		ENEMY:
			return &"hostile"
		_:
			return &""
