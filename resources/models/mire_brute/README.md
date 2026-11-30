# Mire Brute

Based on the Mire Brute panel in `references/sz_concept_5.png`.

- Place `res://scenes/mire_brute.tscn` for the complete presentation: rigged geometry, Idle, movement, attack and death animations, toxin vapor, green fill light, and selection shapes. The survival waves spawn it around the battlefield perimeter and the shared navigator walks it toward the outpost.
- Use `res://scenes/models/mire_brute.tscn` for geometry alone. The scene faces local -Z; its feet rest at Y = 0. The source GLB faces +Z and is corrected by the wrapper.
- The model uses a five-material palette (hide, carapace, horn/bone, lichen and venom) so each spawned brute draws five material primitives instead of thirteen, which matters when a wave fields many brutes.
- The nine-bone skeleton has rigid weights so stone armor keeps its shape. The clips are `Idle`, `Lumber` (movement), `Attack` and `Death`. `Idle` and `Lumber` loop; `Attack` is a two-armed slam whose contact matches the shared unit animation's impact event, and `Death` topples the brute forward before it is removed.
- Placement uses the shared `combat_unit.gd` contract: health and death, faction groups, target queries, status effects, ability cooldowns and the common Idle, Movement, Attack and Death state machine. Melee damage is deferred until the attack animation reports its impact.
- The `Toxic Vapor` ability pulses area damage against nearby hostile units on its own cooldown while the vapor is emitting. Toggle the component's `vapor_enabled` property to stop both the particles and the pulses. The vapor uses CPU particles and works with the project's Compatibility renderer.
- The component joins the `enemies` group and exposes `health`, `max_health`, `take_damage(amount)`, `is_alive()` and `get_aim_position()`, so automatic defenses such as the Arc Launcher can target it. Defeated brutes stop moving, switch off their vapor, emit `defeated` and play their death animation.
- Blender source is in `source/mire_brute.blend`. That directory has `.gdignore` so Godot imports only the exported GLB.

Rebuild from the project root using the installed Blender:

```sh
blender -b --python scripts/tools/build_mire_brute.py
```

The generator creates both the editable Blender file and the GLB, with no external textures or add-ons. It uses a fixed random seed for repeatable armor details.
