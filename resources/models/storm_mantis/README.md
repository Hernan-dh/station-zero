# Storm Mantis

Based on the Storm Mantis panel in `references/sz_concept_5.png`.

- Place `res://scenes/storm_mantis.tscn` for the complete presentation: rigged geometry, Idle, Flight, Attack and Death animations, electric sparks, a blue fill light, crackling plasma arcs, attack discharge bolts and selection shapes. The survival waves spawn it around the battlefield perimeter and the shared navigator flies it toward the outpost.
- Use `res://scenes/models/storm_mantis.tscn` for geometry alone. The scene faces local -Z and its origin is the centre of the body, not the ground, so the component can add its hover height. The source GLB faces +Z and is corrected by the wrapper.
- The thirteen-bone skeleton uses rigid weights so chitin plates keep their shape. The clips are `Idle`, `Flight` (movement), `Attack` and `Death`. `Idle` and `Flight` loop; `Attack` coils the scythes and snaps them forward at the shared unit animation impact event, and `Death` tumbles the mantis out of its hover before it is removed.
- Placement uses the shared `combat_unit.gd` contract: health and death, faction groups, target queries, status effects, ability cooldowns and the common Idle, Movement, Attack and Death state machine. The electrical strike is ranged and its damage is deferred until the attack animation reports its impact.
- The `Chain Lightning` ability jumps through up to four nearby hostile units or structures, losing strength with each hop. The discharge arcs follow the whole chain and are drawn in world space so they stay visible from any camera angle. Toggle the component's `lightning_enabled` property to stop the arcs, fill light, discharge bolts and spark glow; the sparks and ImmediateMesh bolts work with the project's Compatibility renderer.
- The component joins the `enemies` group and exposes `health`, `max_health`, `take_damage(amount)`, `is_alive()` and `get_aim_position()`, so automatic defenses such as the Arc Launcher can target it. Defeated mantises stop moving, switch off the lightning and sparks, emit `defeated` and play their death animation.
- Blender source is in `source/storm_mantis.blend`. That directory has `.gdignore` so Godot imports only the exported GLB.

Rebuild from the project root using the installed Blender:

```sh
blender -b --python scripts/tools/build_storm_mantis.py
```

The generator creates both the editable Blender file and the GLB, with no external textures or add-ons. It uses a fixed random seed for repeatable chitin detail.
