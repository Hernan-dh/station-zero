extends RefCounted

const NOISE_SEED := 1907
const NOISE_FREQUENCY := 0.085
const NOISE_AMPLITUDE := 0.72
const BROAD_NOISE_SEED := 8821
const BROAD_NOISE_FREQUENCY := 0.018
const BROAD_NOISE_AMPLITUDE := 3.4
const MEDIUM_NOISE_SEED := 4412
const MEDIUM_NOISE_FREQUENCY := 0.045
const MEDIUM_NOISE_AMPLITUDE := 0.9
const BASE_HEIGHT := 0.15
const GROUND_LEVEL := 0.08

const CLEARING_START := 9.5
const CLEARING_END := 18.0
const CONSTRUCTION_CLEARING_START := 7.5
const CONSTRUCTION_CLEARING_END := 14.0

const ESCARPMENT_CENTER := Vector2(-13.0, 1.0)
const ESCARPMENT_WIDTH := 4.8
const ESCARPMENT_LENGTH := 19.0
const ESCARPMENT_HEIGHT := 1.4
const SOUTH_RIDGE_CENTER := Vector2(0.0, -14.0)
const SOUTH_RIDGE_WIDTH := 5.0
const SOUTH_RIDGE_HEIGHT := 2.2
const BOWL_DEPTH := 1.6
const BOWL_START := 0.3
const BOWL_END := 0.88
const BOWL_RIM_CENTER := 0.98
const BOWL_RIM_WIDTH := 0.16
const BOWL_RIM_HEIGHT := 0.85

const GRID_COUNT := 73
const GRID_STEP := 1.0
const GRID_ORIGIN := Vector2(36.0, 28.0)
const GRID_JITTER := 0.24
const SHELF_INSET := 0.85
const SHELF_CENTER := Vector2(0.0, 10.0)
const SHELF_RADIUS := Vector2(23.0, 28.0)
const SHELF_POWER := 4.0
# Three times the previous superellipse area: 71 x 82 against 41 x 47.
const EXPANDED_SHELF_RADIUS := Vector2(71.0, 71.0)
const EXPANDED_SHELF_POWER := 3.0
const EXPANDED_SHELF_DEPTH_RADIUS := 82.0
const EXPANDED_SHELF_WOBBLE := 0.035
const EXPANDED_SHELF_WOBBLE_FREQUENCY := 5.0
const EXPANDED_SHELF_WOBBLE_PHASE := 0.7
const EXPANDED_SHELF_WOBBLE_COS := 0.025
const EXPANDED_SHELF_WOBBLE_COS_FREQUENCY := 3.0
const EXPANDED_GROUND_RECT := Rect2i(-84, -84, 168, 168)

const CRATERS := [Vector3(22, 5.5, 10), Vector3(30, 4.0, 32), Vector3(-24, 4.5, 28), Vector3(-32, 6.0, -8), Vector3(8, 5.0, -30), Vector3(40, 5.0, -24), Vector3(-8, 4.0, 58), Vector3(52, 6.0, 10), Vector3(-52, 5.0, -36), Vector3(20, 4.0, -58)]
const LANDMARKS := [Vector3(-11, 4.0, -5), Vector3(-13, 3.5, 9), Vector3(-13, 2.4, 27), Vector3(8, 3.3, -8), Vector3(2, 4.3, -12), Vector3(-5, 5.0, -11), Vector3(12, 2.0, 29), Vector3(18, 2.8, -4), Vector3(-36, 2.8, -32), Vector3(-52, 3.4, -4), Vector3(-46, 2.6, 38), Vector3(-20, 3.8, 62), Vector3(24, 3.2, 54), Vector3(52, 2.9, 28), Vector3(58, 3.6, -8), Vector3(44, 3.0, -46), Vector3(16, 4.0, -62), Vector3(-16, 3.2, -58), Vector3(-60, 2.7, 16), Vector3(36, 3.5, 60)]
const CRYSTAL_COLONIES := [Vector3(-8, 0, 6), Vector3(10, 0, 7), Vector3(10.5, 0, 20), Vector3(-9.5, 0, 21), Vector3(-6, 0, -8), Vector3(-15, 0, 2), Vector3(18, 0, 24), Vector3(-46, 0, 18), Vector3(48, 0, 12), Vector3(30, 0, -40), Vector3(-34, 0, -44), Vector3(10, 0, 52), Vector3(-18, 0, -52), Vector3(58, 0, -28), Vector3(-58, 0, 34)]
const OUTER_ESCARPMENTS := [Vector3(-50, 0, -26), Vector3(-38, 0, -50), Vector3(6, 0, -58), Vector3(44, 0, -52), Vector3(58, 0, -18), Vector3(60, 0, 24), Vector3(38, 0, 52), Vector3(4, 0, 66), Vector3(-34, 0, 58), Vector3(-56, 0, 38), Vector3(-62, 0, 4), Vector3(-30, 0, -62), Vector3(28, 0, -30), Vector3(-26, 0, 32)]
const OUTER_CRYSTAL_COLONIES := [Vector3(-54, 0, -12), Vector3(-44, 0, 46), Vector3(-6, 0, -64), Vector3(30, 0, -54), Vector3(62, 0, 8), Vector3(46, 0, 42), Vector3(-58, 0, -42), Vector3(4, 0, 62), Vector3(22, 0, 64), Vector3(-40, 0, -58)]

const SCREE_COUNT := 320
const SCREE_RECT := Rect2(-27, -20, 54, 60)
const SCREE_CLEAR_RADIUS := 7.5
const SCREE_MIN_SCALE := 0.18
const SCREE_MAX_SCALE := 0.8
const SCREE_SCALE_X := 1.5
const SCREE_Y_OFFSET := -0.1
const OUTER_SCREE_COUNT := 1200
const OUTER_SCREE_RECT := Rect2(-64, -74, 128, 148)
const OUTER_SCREE_SCALE := 1.5
const OUTER_SCREE_MIN := 0.2
const OUTER_SCREE_MAX := 0.9

const ROCK_CLUSTERS := [Vector3(-32, 0, -16), Vector3(26, 0, 26), Vector3(-22, 0, 38), Vector3(22, 0, -40), Vector3(-50, 0, -30), Vector3(48, 0, 44), Vector3(4, 0, 50), Vector3(-6, 0, -52)]
const ROCK_CLUSTER_COUNT := 12
const ROCK_CLUSTER_RADIUS := 4.0
const ROCK_CLUSTER_SCALE_MIN := 0.5
const ROCK_CLUSTER_SCALE_MAX := 1.3

const LANE_CLEARANCE := 2.6
const CONSTRUCTION_OBSTACLE_CLEARANCE := 2.8
const OUTPOST_OBSTACLE_CLEARANCE := 9.0

const CRATER_RIM_COUNT := 24
const CRATER_RIM_HEIGHT_OFFSET := -0.28
const CRATER_RIM_SCALE := Vector3(0.62, 0.14, 0.55)
const CRATER_RIM_MAX_Y := 0.35
const CRYSTAL_COUNT := 7
const CRYSTAL_OFFSET := Vector2(0.9, 0.8)
const CRYSTAL_SCALE := Vector3(0.286, 0.544, 0.286)
const CRYSTAL_MAX_Y := 1.428
const CRYSTAL_ROTATION := Vector3(0.15, 0.2, 0.15)
const CRYSTAL_Y_OFFSET := -0.08
const CRYSTAL_LIGHT_HEIGHT := 1.1
const CRYSTAL_LIGHT_COLOR := Color("10a6b3")
const CRYSTAL_LIGHT_ENERGY := 0.35
const CRYSTAL_LIGHT_RANGE := 4.2

const HABITAT_FOUNDATION_POSITION := Vector3(0, -0.13, 0)
const HABITAT_FOUNDATION_SIZE := Vector3(5.2, 0.4, 4.8)
const TERRACE_TAPER := 0.38
const TERRACE_LAYER_HEIGHT_SCALE := 0.94
const TERRACE_FRACTURES := 8
const TERRACE_SLAB_OFFSET := Vector3(0.16, 0, 0)
const TERRACE_FRACTURE_RADIUS := 0.82
const TERRACE_FRACTURE_INSET := -0.06
const TERRACE_FRACTURE_SCALE := Vector2(0.23, 0.24)
const TERRACE_FRACTURE_HEIGHT := Vector2(0.85, 1.15)
const TERRACE_SEAM_OFFSET := Vector3(0.13, -0.02, 0)
const TERRACE_SEAM_SCALE := Vector2(0.94, 0.94)
const TERRACE_SEAM_HEIGHT := 0.12
const TERRACE_MIN_SEAM_HEIGHT := 1.0

const ARCH_BLOCKS := 13
const ARCH_BASE_XZ := Vector2(-13.0, -1.0)
const ARCH_RADIUS := 3.7
const ARCH_HEIGHT := 4.7
const ARCH_BASE_HEIGHT := 0.1
const ARCH_SCALE := Vector3(1.05, 1.23, 1.1)

const SHELF_WALL_LEVELS := [0.0, 0.48, 0.53, 1.0]
const SHELF_WALL_DEPTH := -4.5
const SHELF_WALL_INSET := 0.97
const SHELF_WALL_TINT := 0.08

const SLAB_RING := 8
const SLAB_RADIUS := Vector2(0.87, 1.12)
const SLAB_TOP_SCALE := 0.9
const SLAB_TOP_OFFSET := Vector3(0.07, 1, -0.04)
const SLAB_SEED := 17
const CRATER_SLAB_SEED := 80
const ARCH_SLAB_SEED := 299
const TERRACE_SLAB_SEED := 100
const OUTER_SLAB_SEED := 71

const ROCK_POINTED_SEGMENTS := 5
const ROCK_ROUND_SEGMENTS := 7
const ROCK_SIDE_SCALE := 0.7
const ROCK_SIDE_OFFSET := Vector3(0.12, 0.8, 0)
const ROCK_TIP := Vector3(0.24, 1.8, 0.06)
const ROCK_ROUND_TIP_Y := 1.12
const ROCK_FACET_COLOR := Color("493089")
const ROCK_FACET_DARKEN := 0.18
const ROCK_FACET_LIGHTEN := 0.15

const ESCARPMENT_TERRACE_WIDTH := 4.6
const ESCARPMENT_DEPTH := 3.0
const ESCARPMENT_HEIGHT_FACTOR := 0.83
const ESCARPMENT_OFFSET := -0.35
const ESCARPMENT_LAYERS := 4
const OUTER_ESCARPMENT_WIDTH := 4.4
const OUTER_ESCARPMENT_BASE_HEIGHT := 2.0
const OUTER_ESCARPMENT_HEIGHT_STEP := 0.7
const OUTER_ESCARPMENT_DEPTH := 3.0
const OUTER_ESCARPMENT_OFFSET := -0.25
const OUTER_CRYSTAL_OFFSET := 1.0
const OUTER_CRYSTAL_SCALE := Vector3(0.286, 0.6, 0.286)
const OUTER_CRYSTAL_MAX_Y := 1.4
const OUTER_CRYSTAL_HEIGHT_OFFSET := -0.08
const OUTER_CRYSTAL_CLEARANCE := 2.0
const OUTER_SCREE_CLEARANCE := 1.2
const OUTER_SCREE_HEIGHT_OFFSET := -0.1
const OUTER_ESCARPMENT_CLEARANCE := 5.0
const OUTER_CRYSTAL_SHELF_SCALE := 1.07

const DARK_MATERIAL := preload("res://resources/moon/materials/terrain_dark.tres")
const AMBER_MATERIAL := preload("res://resources/moon/materials/terrain_amber.tres")
const STONE_MATERIAL := preload("res://resources/moon/materials/terrain_stone.tres")
const CRYSTAL_MATERIAL := preload("res://resources/moon/materials/terrain_crystal.tres")
const SEAM_MATERIAL := preload("res://resources/moon/materials/terrain_seam.tres")
const TERRACE_MATERIALS := [preload("res://resources/moon/materials/terrain_terrace_0.tres"), preload("res://resources/moon/materials/terrain_terrace_1.tres"), preload("res://resources/moon/materials/terrain_terrace_2.tres"), preload("res://resources/moon/materials/terrain_terrace_3.tres")]
const ARCH_MATERIALS := [preload("res://resources/moon/materials/terrain_arch_0.tres"), preload("res://resources/moon/materials/terrain_arch_1.tres")]
const SHELF_WALL_COLORS := [Color("393449"), Color("925e4b"), Color("28283c")]
const SHELF_COLOR := Color("494457")
const SHELF_LIGHT_COLOR := Color("655b70")
const SHELF_TINT_START := 0.25
const SHELF_TINT_END := 0.55
const SHELF_DARKEN := 0.08

const SEED := 60128
