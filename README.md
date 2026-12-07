# Station Zero

A 3D sci-fantasy outpost scene built with Godot 4.7 (GL Compatibility).
The project is a self-contained demonstration: an orthographic camera, selectable
structures, small interactive equipment panels, and a baked open lunar
battlefield around a central outpost.

## Run

Open `project.godot` in the Godot editor, or run from the project root:

```sh
godot --path .
```

The main scene is `res://scenes/outpost.tscn`.

## Controls

| Action | Input |
| --- | --- |
| Select an object | Left click |
| Orbit the camera | Left drag |
| Pan the camera | Right drag or Shift + Left drag |
| Zoom | Mouse wheel |
| Reset the view | `R` |
| Toggle auto-orbit | `O` |
| Use a selected object's panel | Click buttons, sliders and toggles |
| Choose a construction blueprint | Click it in the CONSTRUCTION panel |
| Place a structure | Click open terrain after choosing a blueprint |
| Rotate the placement preview | `Q` / `E` or the rotation buttons |
| Toggle demolition | `X` or DEMOLISH STRUCTURE in the CONSTRUCTION panel |
| Demolish a constructed structure | Click it while demolition mode is active |
| Cancel construction / demolition | Right click or `Esc` |
| Restart after defeat | Click RESTART SURVIVAL on the defeat screen |

These bindings live in the project input map (`camera_reset`, `camera_auto_orbit`,
`camera_zoom_in`, `camera_zoom_out`, `select`, `camera_pan`).

## Project layout

- `scenes/` â€” runtime scenes. `outpost.tscn` is the main scene.
- `scenes/models/` â€” reusable baked model scenes.
- `resources/` â€” materials, meshes, moon terrain data, environment resources and
  the baked picking scene. Generated model and scene meshes are compressed
  external `.res` files under `resources/models/meshes/` and `resources/scenes/`.
- `scripts/components/` â€” state-owning outpost equipment, combat unit, navigation and status scripts.
- `scripts/ui/` â€” the panels attached to selected equipment.
- `scripts/tools/` â€” content generators, the model mesh merger, the picking baker
  and the read-only content validator.
- `references/` â€” concept art (ignored by Godot).
- `tmp/` â€” throwaway probes and renders (never committed).

### Shared modules

- `scripts/world_layout.gd` â€” shared outpost, battlefield extent and
  perimeter-spawn layout used by the terrain generators. Equipment placement is
  discovered from the selection metadata in the saved main scene, which remains
  the single source of truth for object transforms; lanes are spawn positions
  around the perimeter, not roads.
- `scripts/terrain_style.gd` â€” terrain seeds, clearing/obstacle tuning, terrain
  colours, material settings and decoration counts used by the generators.
- `scripts/economy.gd` â€” construction materials and the outpost power grid.
  Solar arrays generate energy, powered equipment draws it, and a buffer covers
  a temporary shortfall. Once the buffer is empty, lower-priority loads are shed
  and the buffer is not recharged until the grid can sustain the load again, so
  allocation cannot oscillate between all-on and shedding. The HUD shows
  materials, stored energy, grid output and draw. Starting materials are
  deliberately generous enough to establish an initial defensive perimeter.
- `scripts/build_manager.gd` â€” runtime construction orchestration: mode state,
  input, economy integration, demolition and UI signals. The blueprint catalog
  lives in `scripts/build_catalog.gd`, oriented-footprint validation and
  placement collision in `scripts/build_placement.gd`, and the translucent
  model preview in `scripts/build_preview.gd`. Placing a structure validates
  against terrain height, slope and surrounding obstacles, spends materials,
  adds a collision body for navigation and selection, and refreshes the shared
  navigation grid. `Q` / `E` rotate the preview in 15-degree steps; demolition
  removes a constructed structure for a partial material refund.
  `scripts/ui/build_menu.gd` and `scripts/ui/economy_hud.gd` provide the
  construction panel and resource indicators.
- `scripts/components/battlefield_director.gd` â€” wave-based survival loop. A
  preparation phase counts down between waves, then a progressively stronger
  composition of Mire Brutes, Storm Mantises, Shard Swarms, Phantom Reavers and Sunlance Sentinels spawns at
  dynamic points around the perimeter. Shard Swarms and Phantom Reavers join from wave three as fast flying and ground attackers; Sentinels join later waves as the heavy
  flying beam unit. Active enemies are tracked independently of their spawn
  markers; fallback lanes are discovered through the `enemy_approaches` group,
  not by scene node names. Clearing the wave pays construction materials and
  starts the next preparation phase. Losing the Habitat ends the run and the HUD
  offers a restart. `scripts/ui/survival_hud.gd` shows Habitat integrity, the
  current wave, remaining hostiles and the next-wave countdown.
- `scripts/components/battlefield_navigation.gd` â€” runtime navigation facade
  used by enemy locomotion and construction. Terrain sampling lives in
  `navigation_terrain.gd`, obstacle occupancy and connected-component/routing
  logic in `navigation_graph.gd`, and shared visible-bounds/collision helpers in
  `scripts/geometry_utils.gd`. The terrain height field is sampled on a coarse
  grid in frame-sized chunks so startup never performs a single synchronous
  physics stall; the baked heights are reused by every route. Only an obstacle
  change that actually alters walkable topology rebuilds connectivity. Routes
  either reach the habitat or point at the nearest reachable structure blocking
  the way, so layered defenses are attacked from the outside in. Add future
  buildings to the `display_name` contract or to the `navigation_obstacles` /
  `defenses` groups so they are included; scene roots that must be ignored use
  the `navigation_ignore` group instead of a hardcoded name list.
- `scripts/components/structure_health.gd` and
  `scripts/components/damageable_structure.gd` â€” reusable health, damage and
  destruction for buildings, fortifications and the Habitat. Destroyed
  structures leave the navigation grid immediately so enemies resume advancing.
  The equipment components inherit the same damage contract.
- `scripts/components/combat_unit.gd` â€” the reusable unit base for ground and
  flying actors of any faction. It owns health and death, faction groups, target
  acquisition, basic attack execution, ability cooldowns, status effects and the
  shared animation state machine. `mire_brute.gd`, `storm_mantis.gd`,
  `sunlance_sentinel.gd`, `shard_swarm.gd`, `phantom_reaver.gd` and the Portal Gate's `reinforcement.gd` all extend it,
  so allied and enemy units share the same gameplay contract. Units join
  `combat_units`, `units`, their `faction_*` group and the legacy `enemies` or
  `allies` group used by the HUD, defenses and waves. Enemies auto-engage hostile units they encounter while
  advancing, then resume their route to the Habitat when the fight is over. The
  Mire Brute adds a heavy melee slam and a toxic vapor ability that pulses area
  damage against nearby hostile units while its vapor is emitting. The Shard Swarm launches orbiting crystals at distant hostiles; expended fragments regenerate over time. The Storm
  Mantis adds a ranged electrical strike and a chain lightning ability that jumps
  through nearby hostile units and structures. The Sunlance Sentinel is a heavy
  hovering beam unit whose Solar Judgement ability calls down a damaging column
  of light on a cluster of hostiles. Attack cooldowns, range, faction checks and
  line of sight live in the shared base.
- `scripts/components/enemy_navigator.gd` â€” reusable ground and flight locomotion
  for units that use the battlefield grid. Actors keep their own speed; the
  navigator handles path following, terrain height, flight clearance, turning and
  local separation. Its `forward_axis` export says which local direction the
  model faces, so units turn their model toward travel and their target rather
  than moving backwards. Combat logic is deliberately absent: the unit controller
  chooses a target, and the navigator only closes to the attack range when asked.
  Attack cooldowns and damage never run in the navigator.
- `scripts/components/unit_animation.gd` â€” the common Idle, Movement, Attack and
  Death state machine. It discovers `Idle`, movement clips (`Walk`, `Run`,
  `Lumber`, `Flight` and similar), `Attack` and `Death`, falls back gracefully
  when a clip is absent, and emits the attack impact event that synchronises
  damage with the animation's impact frame. Interrupted attacks are cancelled
  before their impact, so stuns and deaths never deal queued damage.
- `scripts/components/status_effect.gd` and
  `scripts/components/unit_ability.gd` â€” data-driven status effects (damage over
  time, movement and cooldown modifiers, stun, stacking) and reusable special
  abilities with range, target validation, area damage, healing and cooldowns.
  `scripts/components/combat_faction.gd` and
  `scripts/components/combat_targeting.gd` provide the faction relationships,
  nearest/area hostile queries, structure targeting, line-of-sight rays and
  common damage delivery used by units, abilities, turrets and support
  structures. Damageable buildings carry a station faction, so enemy targeting
  can consider them alongside allied and enemy units.
- `scripts/component_style.gd` â€” shared runtime visual tuning for the equipment
  components.
- `scripts/component_setup.gd` â€” shared per-instance material duplication for
  equipment models.
- `scripts/model_style.gd` â€” shared seeds, palettes and placement tuning for the
  baked equipment and entrance models.
- `scripts/interface_style.gd` â€” UI colours, font sizes, panel sizes, offsets and
  shared panel/button/slider/progress setup, including the construction preview
  palette. The selection and control panels share the same width. The outpost
  interface binds equipment panels through one type registry instead of
  per-building wiring, and blueprint readouts are generated from their numeric
  cost/power/storage fields so text cannot drift from balance data.
- `scripts/metadata.gd` â€” the selection/content metadata contract (`display_name`,
  `selection_ignore`, `attachment_path`, `occupied`, `entrance`, etc.) plus a
  validation pass that reports malformed metadata instead of silently hiding it.

## Base-defense roles

Every outpost building now has a gameplay function in the survival loop, and
selecting one shows its live statistics and operational status:

| Building | Role |
| --- | --- |
| Habitat | Central objective; the run ends if it falls, and it can be repaired with construction materials. |
| Solar Array | Generates power for the outpost grid. |
| Navigation Beacon | Detects approaching hostiles and feeds target coordinates to Arc Launchers, extending their range. |
| Communications Array | Provides advance wave intel; Communications Antennas extend coverage to later waves. |
| Arc Launcher | Automatically tracks and fires on nearby enemies. |
| Shield Generator | Absorbs damage aimed at nearby allied structures until its shield is overloaded. |
| Portal Gate | Summons allied aether constructs; automatic summoning can be toggled during combat. |
| Aether Relay | Accelerates the ability cooldowns of nearby structures (Arc, Shield, Portal, Sunfall). |
| Sunfall Array | Calls a targeted orbital area strike on the densest hostile cluster in range. |
| Fortifications | Destructible barriers that block ground routes until they are breached. |
| Service Crates | Extend construction-material storage capacity while they stand. |

The shared support links live in `scripts/components/support_network.gd`; the
new roles are implemented by `solar_array.gd`, `service_crate.gd`,
`communications_antenna.gd`, `fortification.gd`, `habitat.gd` and
`reinforcement.gd` under `scripts/components/`, with matching panels in
`scripts/ui/`.

## Rebuilding content

Run Godot from the project root, once per generator, in this order:

```sh
godot --headless --path . --script res://scripts/tools/build_outpost.gd
godot --headless --path . --script res://scripts/tools/build_habitat_entrances.gd
godot --headless --path . --script res://scripts/tools/build_portal_gate.gd
godot --headless --path . --script res://scripts/tools/build_aether_relay.gd
godot --headless --path . --script res://scripts/tools/build_sunfall_array.gd
godot --headless --path . --script res://scripts/tools/build_shield_generator.gd
godot --headless --path . --script res://scripts/tools/merge_baked_models.gd
godot --headless --path . --script res://scripts/tools/build_battlefield.gd
godot --headless --path . --script res://scripts/tools/bake_picking.gd
```

Rebuilds are transactional: generated meshes and scenes are written to a
staging area under `tmp/` and only moved into place when the whole generator
succeeds. A failed generation, validation or save leaves the previous resources
untouched; a failed commit restores every replaced or removed file. Verify the
failure paths with the deterministic headless check (exit code 0 means pass):

```sh
godot --headless --path . --script res://scripts/tools/check_rebuild_safety.gd
```

## Validating saved content

Run the read-only regression check after editing or regenerating content:

```sh
godot --headless --path . --script res://scripts/tools/check_content.gd
```

It verifies that every scene dependency exists, every generated external mesh
loads and is referenced, the selection metadata follows the shared contract, and
every baked picking body still attaches to a live `Node3D` with a valid collision
shape. It never saves scenes or resources. Failures name the file to restore or
the generator to rerun, and the exit code is nonzero when anything is wrong.

The environment generator builds roughly three times the previous shelf area as
one open battlefield, entirely in memory, then saves only runtime scenes. The
central outpost plateau, layered strata, crystals and habitat foundation keep
their original proportions. Around them the generator adds rolling noise, crater
fields, rock clusters, fractured escarpments and broad graded construction
clearings, and rejects decorations that would block a lane, clearing or the
outpost. Static terrain decorations are merged into one mesh per material and
terrain and cliff meshes are saved as compressed external resources under
`resources/scenes/moon_surface_expanded/` and `resources/moon/`; terrain
materials are shared external resources in `resources/moon/materials/`, so the
generators and baked scenes reference the same materials.

`build_battlefield.gd` also saves `scenes/battlefield.tscn`, which contains
perimeter spawn markers, the runtime navigation node and a `WaveDirector` that
runs the preparation and survival waves. The markers remain useful fallbacks,
but wave spawn positions are chosen dynamically around the perimeter. There are
no road ribbons, guide posts, approach labels, fixed paths or fixed defensive
build sites. Re-run `bake_picking.gd` after changing outpost geometry, saved
transforms or selection metadata; see `resources/picking/README.md`.

Model generators merge static mesh nodes into one mesh per material while
keeping animated pivots, protected meshes and `display_name`-tagged subtrees
intact. Pivots and protected meshes are marked with metadata instead of a
filename table, so adding or renaming a model does not require editing the
merger. Airlocks, gates and other selectable owners therefore keep geometry that
picking can attach to. Generated meshes are saved once as compressed external
resources, keeping the text scenes small. Run `merge_baked_models.gd` for
hand-authored equipment models and `dedupe_scene_resources.gd` to collapse
identical mesh and material subresources in place.

The Mire Brute, Storm Mantis and Sunlance Sentinel are built separately with
Blender:

```sh
blender -b --python scripts/tools/build_mire_brute.py
blender -b --python scripts/tools/build_storm_mantis.py
blender -b --python scripts/tools/build_sunlance_sentinel.py
```

See `resources/models/mire_brute/README.md`,
`resources/models/storm_mantis/README.md` and
`resources/models/sunlance_sentinel/README.md` for details.
