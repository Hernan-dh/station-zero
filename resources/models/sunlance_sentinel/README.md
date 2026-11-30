# Sunlance Sentinel

Based on the Sunlance Sentinel panel in `references/sz_concept_5.png`.

- Place `res://scenes/sunlance_sentinel.tscn` for the complete presentation:
  rigged ivory-and-gold geometry, its halo and solar shaft, Idle, Flight,
  Attack and Death animations, ember motes, core and halo lights, golden beam
  strikes, the Solar Judgement pillar and selection shapes. The survival waves
  spawn it as a heavy flying enemy from the fourth wave onward.
- Use `res://scenes/models/sunlance_sentinel.tscn` for geometry alone. The
  scene faces local -Z and its origin is the centre of the hovering body, not
  the ground, so the component adds its hover height. The source GLB faces +Z
  and is corrected by the wrapper.
- The model uses a six-material palette (ivory, polished ivory, gold, dark
  bronze, white-hot sunfire and molten amber) so each spawned sentinel draws a
  handful of primitives instead of one per feather.
- The eleven-bone skeleton uses rigid weights so the layered wing blades and
  armour keep their shape. The clips are `Idle`, `Flight` (movement), `Attack`
  and `Death`. `Idle` and `Flight` loop; `Attack` gathers the wings, then
  thrusts the reactor forward at the shared unit animation impact event, and
  `Death` lets the light gutter out and the sentinel tumble out of its hover.
- Placement uses the shared `combat_unit.gd` contract: health and death, faction
  groups, target queries, status effects, ability cooldowns and the common Idle,
  Movement, Attack and Death state machine. The long golden beam is a ranged
  attack, and its damage is deferred until the attack animation reports its
  impact.
- The `Solar Judgement` ability calls a column of light onto the nearest group
  of hostiles, damaging every unit and structure inside its radius. The beam and
  judgement effects are drawn with ImmediateMesh triangles in world space, so
  they stay visible from any camera angle. Toggle the component's
  `beam_enabled` property to stop the beam, pillar, embers and lights; the
  effects work with the project's Compatibility renderer.
- The component joins the `enemies` and `enemy_models` groups and exposes
  `health`, `max_health`, `take_damage(amount)`, `is_alive()` and
  `get_aim_position()`, so automatic defenses such as the Arc Launcher can
  target it. Defeated sentinels stop moving, switch off their light, emit
  `defeated` and play their death animation.
- Blender source is in `source/sunlance_sentinel.blend`. That directory has
  `.gdignore` so Godot imports only the exported GLB.

Rebuild from the project root using the installed Blender:

```sh
blender -b --python scripts/tools/build_sunlance_sentinel.py
```

The generator creates both the editable Blender file and the GLB, with no
external textures or add-ons. It uses a fixed random seed for repeatable armour
details.
