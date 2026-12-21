# Knightbound: Chill Kingdom (Godot 4, v0.3)

Open-world medieval knight RPG scaffold: a peaceful kingdom hub, a
meadow and forest to roam, a dark fortress, a princess to rescue and
a Demon King to defeat — with a seamless **Chill Mode** for relaxed
free-roam, one shared player rig for **FPP / TPP / OpenXR VR**, a
stained-glass **throne hall** to explore, and optional **side
missions** from the mission board — do missions if you want, or
just chill.

Retro low-poly 3D with pixel-art textures (PS1 / pixel-3D look),
Compatibility renderer, no paid or external assets. Placeholder
geometry and runtime-generated pixel textures throughout.

## Open the project

1. Install **Godot 4.3 or newer** (standard build, not .NET).
2. Open Godot, choose **Import**, select this folder's `project.godot`.
3. Press **F5** (Run Project). The main scene is `scenes/main.tscn`.

No manual setup is needed: input actions, autoloads, renderer and XR
settings are already in `project.godot`, and
`openxr_action_map.tres` (Godot's default action map) is included.

## Controls

| Action | Keyboard / mouse | Gamepad | VR |
|---|---|---|---|
| Move | W A S D | Left stick | Left thumbstick |
| Look | Mouse | — | Head tracking |
| Turn | Mouse | — | Right thumbstick (snap turn) |
| Sprint | Shift | LT | — |
| Jump | Space | A / Cross | — |
| Interact / talk | E | X / Square | — |
| Attack (sword) | Left mouse | RB | — |
| Block (shield) | Right mouse (hold) | LB (hold) | Left trigger (hold) |
| **Mission / Chill Mode** | **C** | Back / Select | — |
| **FPP / TPP camera** | **T** | Left stick click | — (VR stays FPP) |
| **Mission board** | **M** | RB | — |
| Whistle (call horse) | H | Y / Triangle | — |
| Mount / dismount | F (near horse) | B / Circle | — |
| Rest | E at a campfire | X at a campfire | — |
| Save / Load | F5 / F9 | — | — |
| Pause | Esc | Start | — |
| **FPP / VR toggle** | **V** | — | — |

All bindings live in `project.godot` under `[input]`; change them in
Project Settings → Input Map.

### Phone / tablet (touch)

On touch devices an overlay appears automatically
(`scripts/ui/touch_controls.gd`): left-thumb virtual joystick to
move (push to the rim to sprint), drag the right side of the screen
to look, and buttons for **ATK**, **BLK** (hold), **JUMP**, **USE**
(talk / interact / advance dialogue), **CHILL** (Mission/Chill
toggle), **CAM** (FPP/TPP camera), **QUEST** (mission board),
**HORSE** (mount/dismount), **CALL** (whistle) and pause.
Buttons feed the same Input actions as keyboard/mouse. Force the
overlay on desktop with the `--touch-controls` user argument.

An Android preset is in `export_presets.cfg` (arm64-v8a, landscape,
immersive). Export a debug APK with the Godot 4.3 templates and an
Android SDK configured in Editor Settings:

```sh
godot --headless --path . --export-debug "Android" ../exports/knight-rpg-chill.apk
```

## Mission Mode and Chill Mode

Press **C** anywhere in free roam. One world, one player, two policies:

- **Mission Mode** — quest tracker and objective visible, goblins
  aggro on sight, adventure music hook active.
- **Chill Mode** — quest UI hidden (progress kept), enemies stay
  passive unless you damage them, ambient music hook active, no
  timers anywhere. Ride the horse, sit by the campfire, watch the
  day/night cycle.

Toggling is blocked during dialogue and the boss fight. Toggling to
Chill mid-fight makes calm enemies de-aggro and walk home.

## FPP, TPP and VR

Press **T** (or the **CAM** touch button) to switch between
first-person (hands, sword and shield in view) and third-person:
a spring-arm orbit camera behind the armoured knight, with
procedural walk/run/attack/block animation and a seated pose on
the horse. Drag-look orbits; movement is camera-relative and the
knight turns toward where he runs. Combat, interaction, dialogue
and riding work in both cameras, and the choice is saved.

## FPP and VR

The player is one `CharacterBody3D` with an `XROrigin3D` inside it;
the `XRCamera3D` is both the FPP camera and the VR head.

- With an OpenXR headset connected, VR starts automatically:
  head tracking, left-thumbstick locomotion, right-thumbstick snap
  turn (30°, comfort vignette hook), horizon locking while riding.
- Without a headset the game falls back to mouse-look FPP silently.
- **V** toggles at runtime. Turning VR on requires a real headset
  runtime; otherwise you stay in FPP with a console warning.

VR comfort options live on the player (`use_snap_turn`,
`snap_turn_degrees`, `smooth_turn_speed` in
`scripts/player/player.gd`).

## The world

- **Kingdom hub** (spawn): timber houses, well, market stalls,
  lamps, mission board, Elder Rowan (first quest), Mira the Baker,
  campfire, your horse.
- **Throne hall** (west of the plaza): enter through the big double
  doors — stained-glass windows, banners, pillars, red carpet,
  braziers, King Aldric on his throne and two royal guards.
- **Whispering Meadow** (north): stream and bridge, pond and
  waterfall, checkpoint ring, trees, flowers, two goblins.
  Mountains and drifting clouds ring the whole valley.
- **Dark Fortress** (far north): walls, towers, gate, Princess Elia,
  and the Demon King arena. Entering the arena forces Mission Mode
  and starts the boss fight.

Quest chain: talk to Elder Rowan → rescue Princess Elia → defeat the
Demon King. Every step is optional and untimed; Chill Mode never
loses progress.

### Side missions (always optional)

Open the **mission board** in the hub, press **M**, or tap
**QUEST**: Meadow Guard (defeat goblins), Fresh Bread Delivery
(Mira → Elder), Royal Audience (greet the King), Meadow Ride
(ride through the golden ring), Star Shards (collect 5 crystals)
and A Quiet Rest (campfire). Accept and track any of them; the
tracker and the floating gold marker follow your tracked mission,
and completion pays gold plus a heal. In Chill Mode the tracker,
marker and gold counter hide and nothing is ever forced.

## Test each milestone

1. **Player rig** — F5, walk the hub with WASD + mouse, sprint,
   jump. With a headset: confirm VR starts, thumbstick moves you,
   snap turn works. Press V to switch back to FPP.
2. **World** — walk the road north through the meadow to the
   fortress gate. Watch the sun move; the cycle is 10 minutes a day.
3. **Chill Mode** — walk near a goblin in Mission Mode (it aggros),
   press C (it de-aggros, quest UI hides), press C again (UI back).
4. **Horse** — E/F near the horse to mount, WASD to steer and set
   gait, Shift at full forward for gallop, F to dismount, walk away
   and press H to whistle it back.
5. **Combat** — left mouse swings (stamina cost), hold right mouse
   to block. Let a goblin hit you blocked and unblocked; HP and
   stamina bars respond. Death respawns you at the hub.
6. **Quests** — talk to Elder Rowan (E, then E/Space through lines),
   follow the tracker north, talk to Princess Elia in the fortress.
7. **Boss** — step into the arena: boss bar appears, mode locks to
   Mission. Below half HP he enrages. Defeat sets the ending flag.
8. **Save/load** — F5 anywhere, move somewhere else, F9: position,
   HP, mode, quest state and time of day restore.
9. **Campfire** — E at the campfire at night: time jumps to 07:00
   and HP refills.
10. **Throne hall** — follow the red carpet west through the double
    doors; talk to King Aldric and the guards.
11. **TPP camera** — press T, drag to orbit, run and swing; mount
    the horse and ride in TPP; press T again for FPP hands.
12. **Side missions** — M opens the board; accept Meadow Guard,
    track it, follow the gold marker; press C and confirm the
    marker/tracker hide while progress is kept.

Automated logic tests (mode toggle, quest chain, save round-trip,
combat math, de-aggro, mount/dismount, rest, boss defeat):

```bash
godot --headless --path . --script res://tests/run_tests.gd
```

## Project structure

```text
scenes/     main, player rig, characters, world blockouts, UI
scripts/    autoload (GameState, SaveSystem, AudioManager),
            player, characters, systems (quests, dialogue),
            world (day/night, campfire, pixel materials,
            art_builder v0.2 visuals, mission props), ui
assets/     textures, models, audio, fonts (empty; placeholders
            are generated in code so the repo stays text-only)
data/       quest and dialogue data mirrors for designers
tests/      headless logic tests
tools/      build_scenes.gd — regenerates every .tscn;
            capture.gd — xvfb screenshot capture for art QA
```

Scenes were generated by `tools/build_scenes.gd` and are ordinary
Godot scenes: edit them in the editor freely. Re-running the builder
overwrites scene files, so only re-run it if you want the original
blockout back. Dialogue and pause UI are built in code by
`scripts/ui/hud.gd`; `scenes/ui/dialogue_box.tscn` and
`pause_menu.tscn` are placeholders pointing there.

## v0.3 — open-world update

**World (south → north):** Emberford starter village (spawn, safe
zone with palisade + guards, blacksmith / alchemist / magic shop,
inn, fields) → north road (shrine, ruins, goblin camps) →
Willowmere riverside hamlet → Glowing Mushroom Forest + outpost
(Red Imps, Spore Brutes) → river bridge → Stonepeak mountain town
(west) → capital gates + throne hall → Whispering Meadow →
Torchlit Stone Dungeon (Skeleton Knights, Dungeon Key, Princess
Elia's cell) → Dark Fortress (sealed until Elia is rescued).
Settlements are safe zones: monsters never spawn or chase inside;
they leash back at the boundary. At night the **Demon Blood Moon**
rises — grinning crimson moon, purple cosmic sky, brighter monster
eyes and extra night spawns in Mission Mode; Chill stays peaceful.

**Systems:** title screen + knight name entry (used in intro,
dialogue, quests, HUD, save), skippable story intro, settings
(graphics quality, FPS limit, FPP/TPP, sword grip one/two/reverse,
look sensitivity, day/night speed, music/SFX volume+mute, ambience,
FPS counter), shops + economy (weapon/armor tiers with visible
model change, potions/tonics/scrolls, sellable loot, copper/silver/
gold coin drops converting 100 copper = 1 gold), physical glowing
loot drops, powers (Power Slash, Whirlwind, Dash, Heal Light, Fire
Blade, Shield Bash) + leveling/XP, world map (N / MAP button) with
fast travel to discovered places, compass + objective distance,
combat feedback (world HP bars, floating damage numbers with yellow
crits, hit-flash, knockback, particles, red damage vignette +
camera shake, block sparks).

**Controls added:** Q potion, G / 1–6 powers, I bag/powers/travel,
N world map. Touch adds POTION, POW, BAG and MAP buttons.

**Audio:** everything is procedural — synthesized SFX (swings,
hits, block clang, enemy voices per type, footsteps by surface,
hoofbeats, UI, loot, potions), day birds / night crickets + owl
ambience, generative chill/mission/boss music, positional campfire/
water/forge loops, buses Master/Music/SFX/Ambience. The title/intro
theme is an **original** ambient composition generated by
`tools/generate_intro_theme.py` (64 s loop, Bm9–Gmaj7–Dmaj7–Aadd9,
sparse piano-like notes + pads + reverb; not based on any existing
track). It writes `assets/audio/intro_theme.ogg` (gitignored
binary — run the script once after cloning; the APK ships with it).
Replace that file with your own theme anytime; AudioManager loads
`res://assets/audio/intro_theme.ogg|mp3|wav` with loop + fades.

**Performance (v0.3.1):** smoothness first. The title/menus freeze
and hide the 3D world behind a painted 2D backdrop (the live village
behind the title was the menu lag: ~5,000 draw calls). In game,
`scripts/world/perf_manager.gd` caps OmniLights to the nearest few,
sleeps far enemies/NPCs, culls labels/particles/shadow casters by
distance and tier, and runs an **Auto** quality governor (Settings →
Graphics Quality: Auto/Low/Medium/High/Ultra; Auto steps resolution
scale 0.6–1.0, MSAA and shadows to hold the FPS limit). FPS counter
toggle is in Settings. Probe: `tools/perf_probe.gd` under xvfb.
Play Store prep (AAB preset, icons, signing checklist): PLAYSTORE.md.

**Earned powers, nameplates, moody day (v0.3.1):** powers unlock by
level milestone (Power Slash Lv2, Dash Lv3, Shield Bash Lv4,
Whirlwind Lv5, Fire Blade Lv6), quest reward (Road Guard →
Whirlwind, Shrine Pilgrim → Heal Light, Royal Audience → Fire
Blade), or Magic Shop training (150–260g) — walking into a place
only hints at how its power is earned. NPC/enemy nameplates are
small and fade out by 12 m (4×/sec checks, `scripts/world/
nameplate.gd`). Daytime materials are earthy/desaturated with
warmer lantern glow, and mountains are wide fog-blended ridges
instead of sharp pyramids.

## Roadmap

- Real low-poly models and pixel textures replacing placeholders
- Sword/shield VR controller tracking and swing physics
- NavMesh pathfinding for enemies and horse recall
- More quests, NPC schedules, shops, inventory
- Boss arena doors, phases with adds, ending cutscene
- Export presets: desktop FPP, OpenXR (Quest/PCVR)

## GitHub

This folder is the repository root. It is text-only (no binary
assets), so it can be pushed as a single snapshot commit.

## v0.3.4 — painted moon + parchment map (binary assets)

Two user-supplied images are used directly:

- `assets/textures/demon_moon.jpg` (1024×1024, ~175 KB) — the Demon
  Moon: one additive billboard quad in `day_night_cycle.gd`, so the
  black background disappears into the deep blue/purple night sky.
- `assets/textures/kingdom_map.jpg` (2048×1152, ~770 KB) — the world
  map background in `scripts/ui/world_map.gd`: drag to pan, pinch /
  scroll / double-tap to zoom, gold pins (5 villages + other places)
  tap to fast-travel, player arrow + quest diamond over the artwork.

**Snapshot-push warning:** the GitHub snapshot is text-only, so these
JPGs (and the audio/icon binaries) do **not** travel with a snapshot
push. The `.jpg.import` files are text and can be pushed. After
cloning / pulling a snapshot, copy the images back in before
exporting, then re-import:

```sh
cp <your-copies>/demon_moon.jpg  assets/textures/demon_moon.jpg
cp <your-copies>/kingdom_map.jpg assets/textures/kingdom_map.jpg
godot --headless --path . --import --quit   # regenerates .godot/imported
```

Without the JPGs the game still runs (plain crimson moon disc +
hand-drawn diagram map fallbacks), but the APK must ship with them:
check both files exist before every export.
