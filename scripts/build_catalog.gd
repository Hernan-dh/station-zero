extends RefCounted
## Construction catalog data. Keeping names, costs, power figures, scene paths
## and descriptions here keeps balance/content edits out of the runtime
## placement, preview and input code in build_manager.gd.

const BLUEPRINTS := [
	{
		"id": "wall",
		"name": "Outpost Wall",
		"node_name": "OutpostWall",
		"scene": preload("res://scenes/models/outpost_wall.tscn"),
		"cost": 35,
		"energy_use": 0.0,
		"energy_generation": 0.0,
		"defense": true,
		"detail": "Destructible barrier. Blocks ground routes until enemies break through.",
	},
	{
		"id": "arc",
		"name": "Arc Launcher",
		"node_name": "ArcLauncher",
		"scene": preload("res://scenes/arc_launcher.tscn"),
		"cost": 160,
		"energy_use": 4.0,
		"energy_generation": 0.0,
		"defense": true,
		"detail": "Automatic arc turret.{power} Navigation Beacon extends its range.",
	},
	{
		"id": "shield",
		"name": "Shield Generator",
		"node_name": "ShieldGenerator",
		"scene": preload("res://scenes/shield_generator.tscn"),
		"cost": 220,
		"energy_use": 6.0,
		"energy_generation": 0.0,
		"defense": true,
		"detail": "Absorbs damage aimed at nearby allied structures.{power}",
	},
	{
		"id": "solar",
		"name": "Solar Array",
		"node_name": "SolarArray",
		"scene": preload("res://scenes/models/solar_array.tscn"),
		"cost": 140,
		"energy_use": 0.0,
		"energy_generation": 18.0,
		"defense": false,
		"detail": "Solar array.{power}",
	},
	{
		"id": "beacon",
		"name": "Navigation Beacon",
		"node_name": "NavigationBeacon",
		"scene": preload("res://scenes/navigation_beacon.tscn"),
		"cost": 90,
		"energy_use": 2.0,
		"energy_generation": 0.0,
		"defense": false,
		"detail": "Detects nearby hostiles and extends Arc Launcher range.{power}",
	},
	{
		"id": "comms",
		"name": "Communications Array",
		"node_name": "CommunicationsArray",
		"scene": preload("res://scenes/communications_array.tscn"),
		"cost": 130,
		"energy_use": 2.0,
		"energy_generation": 0.0,
		"defense": false,
		"detail": "Provides advance wave intel.{power} Antennas extend coverage.",
	},
	{
		"id": "antenna",
		"name": "Communications Antenna",
		"node_name": "CommunicationsAntenna",
		"scene": preload("res://scenes/models/communications_antenna.tscn"),
		"cost": 60,
		"energy_use": 1.5,
		"energy_generation": 0.0,
		"defense": false,
		"detail": "Extends Communications Array coverage by one wave.{power}",
	},
	{
		"id": "relay",
		"name": "Aether Relay",
		"node_name": "AetherRelay",
		"scene": preload("res://scenes/aether_relay.tscn"),
		"cost": 120,
		"energy_use": 3.0,
		"energy_generation": 0.0,
		"defense": false,
		"detail": "Accelerates nearby structure cooldowns.{power}",
	},
	{
		"id": "sunfall",
		"name": "Sunfall Array",
		"node_name": "SunfallArray",
		"scene": preload("res://scenes/sunfall_array.tscn"),
		"cost": 320,
		"energy_use": 8.0,
		"energy_generation": 0.0,
		"defense": true,
		"detail": "Calls an orbital area strike on the densest hostile cluster.{power}",
	},
	{
		"id": "portal",
		"name": "Portal Gate",
		"node_name": "PortalGate",
		"scene": preload("res://scenes/portal_gate.tscn"),
		"cost": 280,
		"energy_use": 5.0,
		"energy_generation": 0.0,
		"defense": false,
		"detail": "Summons allied aether constructs during combat.{power}",
	},
	{
		"id": "crate",
		"name": "Service Crate",
		"node_name": "ServiceCrate",
		"scene": preload("res://scenes/models/service_crate.tscn"),
		"cost": 50,
		"energy_use": 0.0,
		"energy_generation": 0.0,
		"stored_capacity": 400.0,
		"defense": false,
		"detail": "Raises construction-material storage capacity by {capacity} while it stands.",
	},
]


static func definitions() -> Array:
	var result: Array = []
	for blueprint in BLUEPRINTS:
		var resolved: Dictionary = blueprint.duplicate()
		resolved["detail"] = describe(blueprint)
		result.append(resolved)
	return result


## Full readout built from the numeric fields, so a balance edit cannot leave
## the description quoting a stale power draw, generation or storage value.
static func describe(blueprint: Dictionary) -> String:
	var text := str(blueprint.get("detail", ""))
	var draw := float(blueprint.get("energy_use", 0.0))
	var generation := float(blueprint.get("energy_generation", 0.0))
	var power := ""
	if draw > 0.0:
		power = " Draws %d power." % roundi(draw)
	elif generation > 0.0:
		power = " Generates %d power." % roundi(generation)
	text = text.replace("{power}", power)
	text = text.replace("{capacity}", str(roundi(float(blueprint.get("stored_capacity", 0.0)))))
	return text
