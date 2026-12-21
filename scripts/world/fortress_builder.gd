extends Node3D
# No class_name: main.gd loads this by path (like secrets/
# landmarks builders) so a stale global class cache can never
# break the boot parse.
## FortressBuilder — v0.3.9 Dark Fortress 3-level castle interior.
##
## Replaces the old solid Keep box (centre 0,5,-112) with a real
## enterable keep, enlarged northward:
##   footprint x[-14,14], z[-130,-108.2], walls h16, pitched roof
##   Floor 1  entry hall Y0, arched doorway 6.4w x 6.2h in the
##            front wall (face z=-108.2), carpet, pillars,
##            purple braziers, 3 skeleton guards
##   Stairs 1 east side x[6.6,12.6], z-112.5 -> -121.5, Y0 -> Y5
##   Floor 2  north gallery Y5 z[-128.6,-121.5], parapet railing
##            overlooking the hall, 3 elite skeleton guards
##   Stairs 2 west switchback x[-12.6,-6.6], z-121.5 -> -112.5,
##            Y5 -> Y10 (arrives on the SW floor-3 landing)
##   Floor 3  throne hall Y10, dais (top Y10.55) + throne at the
##            north end, Demon King on the dais, gothic windows
## Stairs are 6 m wide visual steps over ONE smooth invisible ramp
## collider each (ArtBuilder._ramp_collision pattern), so the
## player, sprinting and companions climb without snagging.
##
## Built from main.gd right after ArtBuilder.build(self), i.e.
## BEFORE main connects enemy died/damaged signals and before
## PerfManager/Settings quality passes, so the new guards get
## mission/loot/damage-number wiring and the new lights register
## in "quality_lights" (tier 1) like every other builder's.
##
## Two backdrop builders run later in main._ready and their
## masses fill this footprint: LandmarksBuilder's DarkCastleVista
## keep/shoulders/spires (z-115..-129, with collision) and
## SecretsBuilder's CitadelSpires. _relocate_backdrop() is
## deferred to end-of-frame and shifts those masses ~20 m north
## so they loom BEHIND the playable keep instead of inside it;
## the cliff-road approach/gatehouse west of the fortress and
## the castle path/pines are left untouched.

const NameplateScript := preload("res://scripts/world/nameplate.gd")

const DAIS_TOP := 10.55
const BOSS_POS := Vector3(0, DAIS_TOP + 0.02, -125.7)
const DOOR_HALF := 3.2 # doorway x[-3.2,3.2], 6.4 m wide
const DOOR_H := 6.2
const WALL_H := 16.0

var art: ArtBuilder
var _main: Node3D
var _keep: Node3D
var _guards: Array = [] # [{node, home, rect: Rect2(x,z)}]


func setup(main: Node3D, art_builder: ArtBuilder) -> void:
	art = art_builder
	_build(main)


func _build(main: Node3D) -> void:
	_main = main
	var fortress := main.get_node_or_null("DarkFortress") as Node3D
	if fortress == null:
		return
	# Remove/hide the old solid Keep mesh + body.
	for old_name in ["Keep", "KeepBody"]:
		var old := fortress.get_node_or_null(old_name)
		if old != null:
			fortress.remove_child(old)
			old.queue_free()
	# The old perimeter back wall (z=-116) slices through the
	# enlarged keep; replace it with segments beside the keep
	# (keep back wall at z=-129.3 closes the north side).
	for old_name in ["WallBack", "WallBackBody"]:
		var wall := fortress.get_node_or_null(old_name)
		if wall != null:
			fortress.remove_child(wall)
			wall.queue_free()
	_keep = Node3D.new()
	_keep.name = "DarkKeep"
	fortress.add_child(_keep)
	_build_shell()
	_build_floor1()
	_build_staircase(9.6, -112.5, 0.0, -1.0, "Stairs1") # east, up north
	_build_gallery()
	_build_staircase(-9.6, -121.5, 5.0, 1.0, "Stairs2") # west, up south
	_build_floor3()
	_spawn_guards(fortress)
	_place_boss(fortress)
	_resize_boss_trigger(fortress)
	_build_road_lanterns()
	_build_atmosphere()
	# Backdrop masses are built after us (secrets/landmarks hooks
	# later in main._ready); shift them north at end of frame.
	# Guards spawn frozen (see _spawn_guard) so the vista keep
	# collision cannot depenetrate them before relocation;
	# deferred calls run FIFO: relocate, then activate at home.
	_relocate_backdrop.call_deferred()
	_activate_guards.call_deferred()
	_snap_boss_to_dais.call_deferred()


# ------------------------------------------------------------------
# Materials
# ------------------------------------------------------------------

func _stone() -> Material:
	# Desaturated castle stone, albedo in the #363842-#4d4f5c
	# band (texture base ~0.58,0.59,0.66 x this tint).
	return art._mat("castle_stone", Vector3(6, 4, 1),
		Color(0.44, 0.45, 0.48))


func _stone_inner() -> Material:
	return art._mat("stone_brick", Vector3(7, 4, 1),
		Color(0.50, 0.50, 0.52))


func _floor_mat() -> Material:
	return art._mat("marble_checker", Vector3(12, 10, 1),
		Color(0.40, 0.41, 0.46))


func _dark() -> Material:
	return art._flat(Color(0.13, 0.13, 0.16))


func _gold() -> Material:
	return art._mat("gold")


# ------------------------------------------------------------------
# Shell: walls with arched doorway, turrets, roof, facade windows
# ------------------------------------------------------------------

func _build_shell() -> void:
	var stone := _stone()
	# Perimeter back-wall segments flanking the keep.
	for side in [-1.0, 1.0]:
		art._box(_keep, "PerimeterBackSegment",
			Vector3(side * 19.25, 4.0, -116.0),
			Vector3(5.5, 8.0, 2.0), stone, true)
	# Front wall (centre z=-108.9, faces -108.2 / -109.6) split
	# around the 6.4 x 6.2 doorway; lintel above the opening.
	for side in [-1.0, 1.0]:
		art._box(_keep, "KeepFrontWall",
			Vector3(side * 8.6, WALL_H * 0.5, -108.9),
			Vector3(10.8, WALL_H, 1.4), stone, true)
	art._box(_keep, "KeepFrontLintel",
		Vector3(0, (DOOR_H + WALL_H) * 0.5, -108.9),
		Vector3(DOOR_HALF * 2.0, WALL_H - DOOR_H, 1.4), stone, true)
	# Back + side walls. Interior x[-12.6,12.6], z[-128.6,-109.6].
	art._box(_keep, "KeepBackWall", Vector3(0, WALL_H * 0.5, -129.3),
		Vector3(28.0, WALL_H, 1.4), stone, true)
	for side in [-1.0, 1.0]:
		art._box(_keep, "KeepSideWall",
			Vector3(side * 13.3, WALL_H * 0.5, -119.1),
			Vector3(1.4, WALL_H, 21.6), stone, true)
	# Interior wall lining strips (darker brick read inside).
	for side in [-1.0, 1.0]:
		art._box(_keep, "KeepInnerWall",
			Vector3(side * 12.55, WALL_H * 0.5, -119.1),
			Vector3(0.12, WALL_H, 19.0), _stone_inner())
	art._box(_keep, "KeepInnerBack", Vector3(0, WALL_H * 0.5, -128.55),
		Vector3(25.2, WALL_H, 0.12), _stone_inner())
	# Doorway: threshold flush with the courtyard, columns and an
	# arch of stones on the facade. Nothing solid crosses x[-3.2,3.2]
	# below DOOR_H, so walk/sprint/companions pass cleanly.
	art._box(_keep, "DoorThreshold", Vector3(0, -0.01, -108.6),
		Vector3(7.2, 0.06, 2.6),
		art._mat("cobble", Vector3(4, 1, 1), Color(0.50, 0.50, 0.54)))
	for side in [-1.0, 1.0]:
		art._cyl(_keep, "DoorColumn", Vector3(side * 3.85, DOOR_H * 0.5, -108.1),
			0.46, DOOR_H, _stone_inner(), -1.0, Vector3.ZERO, 12, true)
		art._box(_keep, "DoorCapital",
			Vector3(side * 3.85, DOOR_H + 0.25, -108.1),
			Vector3(1.15, 0.5, 1.15), _gold())
		art._box(_keep, "DoorBase", Vector3(side * 3.85, 0.3, -108.1),
			Vector3(1.15, 0.6, 1.15), stone, true)
	for i in 9:
		var angle := PI * float(i) / 8.0
		art._box(_keep, "ArchStone",
			Vector3(cos(angle) * 3.55, DOOR_H + sin(angle) * 2.6, -108.05),
			Vector3(0.85, 0.7, 0.5), stone, false,
			Vector3(0, 0, angle - PI * 0.5), false)
	art._box(_keep, "ArchKeystone", Vector3(0, DOOR_H + 2.95, -108.05),
		Vector3(0.8, 1.1, 0.55), _gold(), false, Vector3.ZERO, false)
	# Corner turrets with purple cone roofs.
	for tx in [-14.0, 14.0]:
		for tz in [-108.9, -129.3]:
			art._cyl(_keep, "KeepTurret", Vector3(tx, 9.0, tz), 2.2, 18.0,
				stone, -1.0, Vector3.ZERO, 12, true)
			art._cyl(_keep, "KeepTurretCollar", Vector3(tx, 18.1, tz),
				2.55, 0.55, _gold(), -1.0, Vector3.ZERO, 12)
			art._cyl(_keep, "KeepTurretRoof", Vector3(tx, 20.2, tz), 2.75,
				3.8, art._flat(Color(0.16, 0.14, 0.22)), 0.05,
				Vector3.ZERO, 12, true)
			art._sphere(_keep, "KeepTurretOrb", Vector3(tx, 22.35, tz), 0.32,
				art._flat(Color(0.80, 0.35, 1.0), 2.0), Vector3.ONE, false)
	# Pitched roof: two solid slabs, ridge along z at y~19.6,
	# eaves y~15.7 overhanging the side walls.
	var roof_mat := art._mat("shingles", Vector3(10, 12, 1),
		Color(0.34, 0.33, 0.40))
	var slope := atan2(3.9, 14.6)
	for side in [-1.0, 1.0]:
		art._box(_keep, "KeepRoof", Vector3(side * 7.3, 17.65, -119.1),
			Vector3(15.4, 0.35, 22.8), roof_mat, true,
			Vector3(0, 0, -side * slope))
	art._box(_keep, "KeepRidge", Vector3(0, 19.75, -119.1),
		Vector3(0.7, 0.45, 22.8), _gold())
	# Stepped gable infill front/back between wall top and roof.
	for gz in [-108.9, -129.3]:
		for i in 4:
			var w := 24.0 - i * 6.0
			art._box(_keep, "KeepGable", Vector3(0, 16.45 + i * 0.9, gz),
				Vector3(w, 0.95, 1.4), stone, true)
	# Merlons along the front parapet line.
	for i in 9:
		art._box(_keep, "KeepMerlon", Vector3(-12.0 + i * 3.0, 16.45, -108.9),
			Vector3(1.5, 0.9, 1.5), stone)
	# Facade gothic windows (glowing purple) + interior faces.
	for side in [-1.0, 1.0]:
		for wy in [3.4, 8.4, 13.2]:
			_gothic_window(Vector3(side * 8.6, wy, -108.12), 0.0,
				Color(0.85, 0.62, 1.05))
			_gothic_window(Vector3(side * 8.6, wy, -109.68), PI,
				Color(0.85, 0.62, 1.05))


## Gothic arched stained-glass window with iron bars. The
## stained_glass texture is itself an arch (transparent corners,
## alpha-scissored), so the glow reads as an arched window, never
## a pink rectangle; dark recess frame + bars sit over it.
## Local +Z faces the viewer; rot_y orients that to the room.
func _gothic_window(pos: Vector3, rot_y: float, tint: Color) -> void:
	var holder := Node3D.new()
	holder.name = "GothicWindow"
	holder.position = pos
	holder.rotation.y = rot_y
	_keep.add_child(holder)
	# Recessed dark frame behind the glass.
	art._box(holder, "WindowRecess", Vector3(0, 0.05, -0.04),
		Vector3(1.55, 3.25, 0.08), _dark(), false, Vector3.ZERO, false)
	art._box(holder, "WindowGlass", Vector3(0, 0.05, 0.02),
		Vector3(1.32, 3.05, 0.06),
		art._mat("stained_glass", Vector3.ONE, tint, 0.55),
		false, Vector3.ZERO, false)
	# Iron bars over the glass.
	for bx in [-0.44, 0.0, 0.44]:
		art._box(holder, "WindowBarV", Vector3(bx, 0.0, 0.09),
			Vector3(0.055, 2.85, 0.055), _dark(), false,
			Vector3.ZERO, false)
	for by in [-0.85, 0.15, 1.05]:
		art._box(holder, "WindowBarH", Vector3(0, by, 0.09),
			Vector3(1.28, 0.055, 0.055), _dark(), false,
			Vector3.ZERO, false)
	# Arch stones over the top + sill.
	for i in 5:
		var angle := PI * float(i) / 4.0
		art._box(holder, "WindowArchStone",
			Vector3(cos(angle) * 0.82, 1.42 + sin(angle) * 0.62, 0.02),
			Vector3(0.34, 0.30, 0.16), _stone(), false,
			Vector3(0, 0, angle - PI * 0.5), false)
	art._box(holder, "WindowSill", Vector3(0, -1.62, 0.06),
		Vector3(1.75, 0.22, 0.36), _stone(), false, Vector3.ZERO, false)


# ------------------------------------------------------------------
# Floor 1: entry hall
# ------------------------------------------------------------------

func _build_floor1() -> void:
	# Stone floor slab, top Y0.02 (feet never sink into it).
	art._box(_keep, "Floor1Slab", Vector3(0, -0.04, -119.1),
		Vector3(25.2, 0.12, 19.0), _floor_mat(), true)
	# Dark-red carpet from the doorway to the gallery undercroft.
	art._box(_keep, "Floor1Carpet", Vector3(0, 0.035, -115.6),
		Vector3(4.6, 0.03, 12.4),
		art._mat("carpet", Vector3(1, 7, 1), Color(0.58, 0.44, 0.50)),
		false, Vector3.ZERO, false)
	# Tall pillars carrying the floor-3 slab over the hall void.
	for px in [-5.2, 5.2]:
		for pz in [-113.5, -118.0]:
			_pillar(Vector3(px, 0, pz), 9.6)
	# Undercroft pillars beneath the gallery (north strip).
	for px in [-5.2, 5.2]:
		_pillar(Vector3(px, 0, -124.8), 4.6)
	# Purple braziers: 2 lit (tier 1), 2 emissive-only.
	# Flanking the carpet, clear of the east/west stair corridors.
	_brazier(Vector3(-3.4, 0, -112.8), true)
	_brazier(Vector3(3.4, 0, -112.8), true)
	_brazier(Vector3(-4.3, 0, -119.8), false)
	_brazier(Vector3(4.3, 0, -119.8), false)
	# Banners on the inner front wall flanking the doorway.
	art._banner(_keep, Vector3(-8.6, 5.6, -109.45), PI, true, 1.25)
	art._banner(_keep, Vector3(8.6, 5.6, -109.45), PI, true, 1.25)
	art._label(_keep, "Dark Fortress — Entry Hall",
		Vector3(0, 7.1, -109.4), Color(0.95, 0.70, 0.85), 0.008)


func _pillar(base: Vector3, height: float) -> void:
	art._box(_keep, "PillarBase", base + Vector3(0, 0.3, 0),
		Vector3(1.5, 0.6, 1.5), _stone(), true)
	art._cyl(_keep, "Pillar", base + Vector3(0, height * 0.5, 0), 0.56,
		height, _stone_inner(), -1.0, Vector3.ZERO, 12, true)
	art._box(_keep, "PillarCapital", base + Vector3(0, height - 0.22, 0),
		Vector3(1.6, 0.45, 1.6), _gold())


func _brazier(pos: Vector3, with_light: bool) -> void:
	art._cyl(_keep, "KeepBrazierStand", pos + Vector3(0, 0.7, 0), 0.16, 1.4,
		_dark(), -1.0, Vector3.ZERO, 8, true)
	art._cyl(_keep, "KeepBrazierBowl", pos + Vector3(0, 1.52, 0), 0.62, 0.42,
		_dark(), 0.34, Vector3.ZERO, 12, true)
	_layered_flame(pos + Vector3(0, 1.72, 0))
	if with_light:
		art._torch_light(_keep, pos + Vector3(0, 2.5, 0),
			Color(0.68, 0.42, 1.0), 2.4, 17.0, 0)


## Layered brazier flame: three nested offset tongues (deep
## purple -> magenta -> pale core) plus static ember sparks,
## instead of one plain cone. No particles (phone perf).
func _layered_flame(base: Vector3) -> void:
	art._cyl(_keep, "FlameOuter", base + Vector3(0, 0.42, 0), 0.40, 1.05,
		art._flat(Color(0.45, 0.18, 0.85), 2.6), 0.03,
		Vector3(deg_to_rad(4), 0, deg_to_rad(-5)), 8, false, false)
	art._cyl(_keep, "FlameMid", base + Vector3(0.07, 0.38, 0.05), 0.27, 0.88,
		art._flat(Color(0.78, 0.30, 0.95), 3.0), 0.02,
		Vector3(deg_to_rad(-6), 0, deg_to_rad(7)), 8, false, false)
	art._cyl(_keep, "FlameCore", base + Vector3(-0.04, 0.30, -0.03), 0.15, 0.62,
		art._flat(Color(0.95, 0.75, 1.0), 3.4), 0.01,
		Vector3(deg_to_rad(8), 0, deg_to_rad(3)), 7, false, false)
	for i in 6:
		var a := TAU * float(i) / 6.0
		art._sphere(_keep, "BrazierEmber",
			base + Vector3(cos(a) * 0.30, 0.55 + (i % 3) * 0.34,
				sin(a) * 0.30),
			0.045, art._flat(Color(1.0, 0.55, 0.85), 3.2),
			Vector3.ONE, false)


## Ash/fog wisps drifting around the fortress + dead trees +
## ash patches on the courtyard/approach. Cheap: ~10 flattened
## transparent ellipsoids animated in _process, no particles.
var _wisps: Array = [] # [node, base_pos, phase]
var _wisp_time: float = 0.0


func _build_atmosphere() -> void:
	var fog_mat := StandardMaterial3D.new()
	fog_mat.albedo_color = Color(0.60, 0.62, 0.70, 0.15)
	fog_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fog_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var wisp_spots := [Vector3(-9, 0.55, -96), Vector3(8, 0.5, -100),
		Vector3(-4, 0.65, -84), Vector3(12, 0.55, -90),
		Vector3(-15, 0.6, -104), Vector3(16, 0.5, -106),
		Vector3(0, 0.7, -78), Vector3(-19, 0.55, -92),
		Vector3(20, 0.6, -97), Vector3(3, 0.5, -106.5)]
	for i in wisp_spots.size():
		var wisp := art._sphere(_keep, "FogWisp", wisp_spots[i], 1.0,
			fog_mat, Vector3(3.1, 0.38, 1.25), false)
		wisp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_wisps.append([wisp, wisp_spots[i], float(i) * 1.37])
	# Ash patches darkening the courtyard ground.
	for patch in [Vector3(-6, 0.015, -98), Vector3(7, 0.015, -94),
			Vector3(0, 0.015, -104.5), Vector3(-13, 0.015, -90)]:
		art._cyl(_keep, "AshPatch", patch, 2.6, 0.03,
			art._flat(Color(0.16, 0.16, 0.19)), -1.0, Vector3.ZERO, 14,
			false, false)
	# Dead trees flanking the approach/courtyard.
	for tree_pos in [Vector3(-17, 0, -82), Vector3(17, 0, -80),
			Vector3(-26, 0, -96), Vector3(26, 0, -101)]:
		_dead_tree(tree_pos)


func _dead_tree(pos: Vector3) -> void:
	var bark := art._flat(Color(0.14, 0.13, 0.15))
	art._cyl(_keep, "DeadTrunk", pos + Vector3(0, 1.9, 0), 0.26, 3.8,
		bark, 0.10, Vector3(deg_to_rad(3), 0, deg_to_rad(-4)), 7, true)
	for i in 5:
		var a := TAU * float(i) / 5.0 + pos.x
		var branch := art._cyl(_keep, "DeadBranch",
			pos + Vector3(cos(a) * 0.75, 3.3 + (i % 3) * 0.45, sin(a) * 0.75),
			0.07, 1.9, bark, 0.015, Vector3.ZERO, 6)
		branch.rotation = Vector3(sin(a) * 0.95, 0, -cos(a) * 0.95)


func _process(delta: float) -> void:
	if _wisps.is_empty():
		return
	_wisp_time += delta
	for entry in _wisps:
		var wisp := entry[0] as Node3D
		if is_instance_valid(wisp):
			var base: Vector3 = entry[1]
			var phase: float = entry[2]
			wisp.position = base + Vector3(
				sin(_wisp_time * 0.11 + phase) * 2.2, 0,
				cos(_wisp_time * 0.07 + phase) * 0.8)


# ------------------------------------------------------------------
# Staircases: visual steps + one smooth ramp collider + inner rail
# dir = -1 ascends toward -Z (north), +1 ascends toward +Z (south).
# 20 steps, rise 0.25, run 0.45 (9 m run, 5 m rise, ~29 deg).
# ------------------------------------------------------------------

func _build_staircase(center_x: float, bottom_z: float, bottom_y: float,
		dir: float, node_name: String) -> void:
	var stair := Node3D.new()
	stair.name = node_name
	_keep.add_child(stair)
	var step_mat := art._mat("castle_stone", Vector3(4, 1, 1),
		Color(0.46, 0.47, 0.50))
	for i in 20:
		var top := bottom_y + float(i + 1) * 0.25
		var cz := bottom_z + dir * (float(i) + 0.5) * 0.45
		# Visual stone mass from Y0, NON-solid like the tavern
		# stair: the ramp below is the only collider, so the
		# capsule never snags a step face. The deep parapet
		# wall + keep wall close the sides (no walk-through).
		art._box(stair, "StairStep", Vector3(center_x, top * 0.5, cz),
			Vector3(6.0, top, 0.47), step_mat, false)
		art._box(stair, "StairNosing", Vector3(center_x, top - 0.035, cz),
			Vector3(6.0, 0.07, 0.47), _gold(), false, Vector3.ZERO, false)
	# One smooth invisible ramp over the steps, surface exactly
	# on the step-nosing line: toe (bottom_z - dir*0.45, bottom_y)
	# to top (bottom_z + dir*8.55, bottom_y+5), flush with both
	# floors it joins. rotX positive lowers the +Z end.
	var angle := atan2(5.0, 9.0)
	art._ramp_collision(stair, node_name + "Ramp",
		Vector3(center_x, bottom_y + 2.37, bottom_z + dir * 4.05),
		Vector3(6.0, 0.3, 10.3), Vector3(-dir * angle, 0, 0))
	# Inner parapet: stepped solid wall segments (top ~0.9 m
	# above the steps, bottom buried, ends flush with the
	# floors) so nobody falls into the hall and nobody walks
	# through the visual stair mass from the side. A single
	# rotated box poked its corners into corridor/gallery.
	# Outer side is the keep wall.
	var rail_x := center_x - signf(center_x) * 3.15
	for k in 5:
		var seg_top := bottom_y + float(k + 1) * 1.0 + 0.9
		var seg_z := bottom_z + dir * (0.9 + float(k) * 1.8)
		art._box(stair, "StairRail",
			Vector3(rail_x, (seg_top - 1.0) * 0.5, seg_z),
			Vector3(0.3, seg_top + 1.0, 1.82), _stone(), true)
		art._box(stair, "StairRailTrim",
			Vector3(rail_x, seg_top + 0.07, seg_z),
			Vector3(0.44, 0.14, 1.82), _gold(), false,
			Vector3.ZERO, false)
	# Newel posts at both ends of the rail.
	art._cyl(stair, "StairNewel",
		Vector3(rail_x, bottom_y + 0.75, bottom_z - dir * 0.2), 0.24, 1.5,
		_stone_inner(), -1.0, Vector3.ZERO, 10, true)
	art._sphere(stair, "StairNewelOrb",
		Vector3(rail_x, bottom_y + 1.72, bottom_z - dir * 0.2), 0.26,
		art._flat(Color(0.80, 0.35, 1.0), 1.8), Vector3.ONE, false)
	art._cyl(stair, "StairNewelTop",
		Vector3(rail_x, bottom_y + 5.75, bottom_z + dir * 9.2), 0.24, 1.5,
		_stone_inner(), -1.0, Vector3.ZERO, 10, true)


# ------------------------------------------------------------------
# Floor 2: north gallery overlooking the entry hall
# ------------------------------------------------------------------

func _build_gallery() -> void:
	# Solid slab top Y5, z[-128.6,-121.5]; east end meets Stairs1
	# top, west end is the Stairs2 departure.
	art._box(_keep, "GallerySlab", Vector3(0, 4.8, -125.05),
		Vector3(25.2, 0.4, 7.1), _floor_mat(), true)
	art._box(_keep, "GalleryCarpet", Vector3(0, 5.035, -125.05),
		Vector3(16.0, 0.03, 3.4),
		art._mat("carpet", Vector3(8, 1, 1), Color(0.58, 0.44, 0.50)),
		false, Vector3.ZERO, false)
	# Parapet railing on the south edge between the stair openings
	# (x[-6.6,6.6]); solid, so the overlook is safe.
	art._box(_keep, "GalleryRail", Vector3(0, 5.5, -121.32),
		Vector3(13.2, 1.0, 0.28), _stone(), true)
	art._box(_keep, "GalleryRailTrim", Vector3(0, 6.06, -121.32),
		Vector3(13.4, 0.14, 0.46), _gold(), false, Vector3.ZERO, false)
	for i in 13:
		art._cyl(_keep, "GalleryBaluster",
			Vector3(-6.0 + i * 1.0, 5.5, -121.08), 0.07, 1.0,
			_dark(), -1.0, Vector3.ZERO, 6, false, false)
	# Gallery pillars continue the undercroft columns to floor 3.
	for px in [-5.2, 5.2]:
		_pillar(Vector3(px, 5.0, -124.8), 4.6)
	_brazier(Vector3(-8.5, 5.0, -127.6), true)
	_brazier(Vector3(8.5, 5.0, -127.6), true)
	art._banner(_keep, Vector3(-5.2, 9.2, -128.4), 0.0, true, 1.2)
	art._banner(_keep, Vector3(5.2, 9.2, -128.4), 0.0, true, 1.2)
	art._label(_keep, "Gallery", Vector3(0, 7.6, -122.2),
		Color(0.95, 0.70, 0.85), 0.008)


# ------------------------------------------------------------------
# Floor 3: throne hall + dais + throne
# ------------------------------------------------------------------

func _build_floor3() -> void:
	# Slab top Y10 in three pieces; the west strip z[-121.5,-112.5]
	# stays open for Stairs2, SW piece is the arrival landing.
	art._box(_keep, "Floor3SlabMain", Vector3(3.0, 9.8, -119.1),
		Vector3(19.2, 0.4, 19.0), _floor_mat(), true)
	art._box(_keep, "Floor3SlabNW", Vector3(-9.6, 9.8, -125.05),
		Vector3(6.0, 0.4, 7.1), _floor_mat(), true)
	art._box(_keep, "Floor3SlabSW", Vector3(-9.6, 9.8, -111.05),
		Vector3(6.0, 0.4, 2.9), _floor_mat(), true)
	# Railing along the stairwell opening's east edge.
	art._box(_keep, "Floor3Rail", Vector3(-6.45, 10.5, -117.0),
		Vector3(0.28, 1.0, 9.0), _stone(), true)
	art._box(_keep, "Floor3RailTrim", Vector3(-6.45, 11.06, -117.0),
		Vector3(0.46, 0.14, 9.0), _gold(), false, Vector3.ZERO, false)
	# Carpet from the hall centre to the dais steps.
	art._box(_keep, "Floor3Carpet", Vector3(0, 10.035, -118.2),
		Vector3(4.6, 0.03, 12.6),
		art._mat("carpet", Vector3(1, 7, 1), Color(0.60, 0.42, 0.52)),
		false, Vector3.ZERO, false)
	for px in [-5.2, 5.2]:
		for pz in [-115.0, -120.0]:
			_pillar(Vector3(px, 10.0, pz), 6.0)
	# Glowing pink/purple gothic windows on both side walls and a
	# tall stained-glass window behind the throne.
	for side in [-1.0, 1.0]:
		for wz in [-114.0, -119.0, -124.0]:
			_gothic_window(Vector3(side * 12.45, 12.9, wz),
				-side * PI * 0.5, Color(1.10, 0.68, 0.95))
	art._box(_keep, "ThroneWindowRecess", Vector3(0, 13.4, -128.52),
		Vector3(5.1, 5.9, 0.08), _dark(), false, Vector3.ZERO, false)
	art._box(_keep, "ThroneWindow", Vector3(0, 13.4, -128.45),
		Vector3(4.6, 5.4, 0.12),
		art._mat("stained_glass", Vector3(2, 2, 1),
			Color(1.05, 0.72, 1.0), 0.55),
		false, Vector3.ZERO, false)
	for bx in [-1.55, -0.52, 0.52, 1.55]:
		art._box(_keep, "ThroneWindowBar", Vector3(bx, 13.2, -128.34),
			Vector3(0.09, 5.2, 0.09), _dark(), false, Vector3.ZERO, false)
	art._box(_keep, "ThroneWindowBarH", Vector3(0, 13.4, -128.34),
		Vector3(4.5, 0.09, 0.09), _dark(), false, Vector3.ZERO, false)
	# Dais (top Y10.55) + carpeted steps with a smooth ramp.
	art._box(_keep, "ThroneDais", Vector3(0, 10.275, -126.7),
		Vector3(11.0, 0.55, 3.8), _floor_mat(), true)
	art._box(_keep, "DaisTrim", Vector3(0, 10.50, -124.85),
		Vector3(11.0, 0.12, 0.18), _gold(), false, Vector3.ZERO, false)
	for i in 2:
		var top := 10.37 - i * 0.19
		art._box(_keep, "DaisStep",
			Vector3(0, (10.0 + top) * 0.5, -124.5 + i * 0.6),
			Vector3(6.0, top - 10.0, 0.62), _stone_inner(), true)
	art._ramp_collision(_keep, "DaisRamp", Vector3(0, 10.16, -124.2),
		Vector3(6.0, 0.25, 1.9), Vector3(atan2(0.55, 1.6), 0, 0))
	_build_throne(Vector3(0, DAIS_TOP, -127.55))
	# Boss lighting: two lit purple braziers flanking the dais,
	# two emissive-only down the hall.
	_brazier(Vector3(-6.8, 10.0, -124.6), true)
	_brazier(Vector3(6.8, 10.0, -124.6), true)
	_brazier(Vector3(-6.8, 10.0, -114.5), false)
	_brazier(Vector3(6.8, 10.0, -114.5), false)
	art._banner(_keep, Vector3(-12.4, 14.6, -117.0), PI * 0.5, true, 1.35)
	art._banner(_keep, Vector3(12.4, 14.6, -117.0), -PI * 0.5, true, 1.35)
	art._label(_keep, "Throne of the Demon King",
		Vector3(0, 15.6, -127.9), Color(1.0, 0.62, 0.72), 0.009)


func _build_throne(base: Vector3) -> void:
	var velvet := art._flat(Color(0.34, 0.05, 0.30))
	art._box(_keep, "ThroneBase", base + Vector3(0, 0.22, 0),
		Vector3(2.5, 0.45, 1.9), _dark(), true)
	art._box(_keep, "ThroneSeat", base + Vector3(0, 0.62, 0.1),
		Vector3(2.1, 0.38, 1.6), velvet, true)
	art._box(_keep, "ThroneBack", base + Vector3(0, 2.1, -0.72),
		Vector3(2.5, 3.8, 0.45), _dark(), true)
	art._box(_keep, "ThroneBackPanel", base + Vector3(0, 2.15, -0.46),
		Vector3(1.8, 3.1, 0.10), velvet, false, Vector3.ZERO, false)
	art._box(_keep, "ThroneBackTrim", base + Vector3(0, 4.05, -0.72),
		Vector3(2.7, 0.22, 0.55), _gold(), false, Vector3.ZERO, false)
	for side in [-1.0, 1.0]:
		art._box(_keep, "ThroneArm", base + Vector3(side * 1.18, 1.05, 0.1),
			Vector3(0.38, 0.3, 1.7), _gold(), true)
		art._cyl(_keep, "ThroneSpike", base + Vector3(side * 1.18, 2.6, -0.72),
			0.30, 3.4, _dark(), 0.02, Vector3.ZERO, 8, true)
		art._sphere(_keep, "ThroneOrb", base + Vector3(side * 1.18, 4.45, -0.72),
			0.24, art._flat(Color(0.95, 0.35, 0.85), 2.0), Vector3.ONE, false)
	art._cyl(_keep, "ThroneCrownSpike", base + Vector3(0, 4.9, -0.72),
		0.42, 1.7, _gold(), 0.02, Vector3.ZERO, 8)
	art._sphere(_keep, "ThroneGem", base + Vector3(0, 3.55, -0.38), 0.30,
		art._flat(Color(0.95, 0.25, 0.75), 2.4), Vector3.ONE, false)


# ------------------------------------------------------------------
# Guards: skeleton type only exists (no dark-knight/archer type in
# CharacterVisuals.build_enemy_type), so floor-2 elites are larger,
# tougher skeletons. Spawned before main wires enemy signals.
# ------------------------------------------------------------------

func _spawn_guards(fortress: Node3D) -> void:
	var floor1_rect := Rect2(-5.9, -120.8, 11.8, 10.4)
	var gallery_rect := Rect2(-11.8, -127.8, 23.6, 5.6)
	_spawn_guard(fortress, "FortressGuardF1A", Vector3(-3.8, 0.02, -115.5),
		150.0, 20.0, 3.3, 1.08, "Fortress Skeleton", 1, floor1_rect)
	_spawn_guard(fortress, "FortressGuardF1B", Vector3(3.8, 0.02, -115.5),
		150.0, 20.0, 3.3, 1.08, "Fortress Skeleton", 1, floor1_rect)
	_spawn_guard(fortress, "FortressGuardF1C", Vector3(0, 0.02, -119.3),
		165.0, 21.0, 3.3, 1.12, "Fortress Skeleton", 1, floor1_rect)
	_spawn_guard(fortress, "FortressGuardF2A", Vector3(-4.5, 5.02, -124.9),
		195.0, 24.0, 3.5, 1.16, "Elite Skeleton Guard", 2, gallery_rect)
	_spawn_guard(fortress, "FortressGuardF2B", Vector3(4.5, 5.02, -124.9),
		195.0, 24.0, 3.5, 1.16, "Elite Skeleton Guard", 2, gallery_rect)
	_spawn_guard(fortress, "FortressGuardF2C", Vector3(0, 5.02, -126.9),
		215.0, 25.0, 3.5, 1.20, "Elite Skeleton Guard", 2, gallery_rect)


func _spawn_guard(parent: Node, node_name: String, pos: Vector3,
		hp: float, damage: float, speed: float, scale_factor: float,
		display_name: String, floor_no: int, rect: Rect2) -> void:
	var enemy_scene := load("res://scenes/characters/enemy.tscn") as PackedScene
	if enemy_scene == null:
		return
	var enemy := enemy_scene.instantiate() as CharacterBody3D
	enemy.name = node_name
	enemy.position = pos
	enemy.rotation.y = PI # face south, toward the doorway/stairs
	enemy.scale = Vector3.ONE * scale_factor
	enemy.set("max_hp", hp)
	enemy.set("attack_damage", damage)
	enemy.set("move_speed", speed)
	enemy.set("aggro_range", 11.0)
	enemy.set("enemy_type", "skeleton")
	enemy.set("display_name", display_name)
	enemy.set_meta("enemy_type", "skeleton")
	enemy.set_meta("fortress_floor", floor_no)
	parent.add_child(enemy)
	# Frozen until backdrop relocation (see _build): no physics,
	# no collision layer, so overlapping vista masses cannot
	# shove the guard out of its post before they move north.
	enemy.set_physics_process(false)
	enemy.collision_layer = 0
	# Same capsule-bottom fix ArtBuilder applies to scene enemies
	# (shape y 0.95 -> 0.90 so origin == floor surface).
	var shape := enemy.get_node_or_null("CollisionShape3D") as CollisionShape3D
	if shape != null:
		shape.position.y = 0.90
	CharacterVisuals.strip_old_visuals(enemy)
	CharacterVisuals.build_enemy_type(enemy, "skeleton")
	var label := enemy.get_node_or_null("NameLabel") as Label3D
	if label != null:
		label.text = display_name
		NameplateScript.style(label, NameplateScript.ENEMY_COLOR)
		label.position.y = 2.62
	_guards.append({"node": enemy, "home": pos, "rect": rect})


func _activate_guards() -> void:
	for entry in _guards:
		var guard := entry["node"] as CharacterBody3D
		if is_instance_valid(guard):
			guard.global_position = entry["home"]
			guard.velocity = Vector3.ZERO
			guard.collision_layer = 1
			guard.set_physics_process(true)


## Guard floor discipline. EnemyAI aggro/wander ignores Y, so
## without this gallery guards would aggro the player in the hall
## below and wander off the balcony, and hall guards would chase
## up the stairs. Unprovoked guards stay in their floor rect and
## stay passive while the player is on another floor; a provoked
## guard (player attacked it) may pursue anywhere.
func _physics_process(_delta: float) -> void:
	if _guards.is_empty():
		return
	var player := get_tree().get_first_node_in_group("player") as Node3D
	for entry in _guards:
		var guard := entry["node"] as CharacterBody3D
		if not is_instance_valid(guard) or bool(guard.get("provoked")):
			continue
		var home: Vector3 = entry["home"]
		var rect: Rect2 = entry["rect"]
		var pos := guard.global_position
		if pos.y < home.y - 2.0 or pos.y > home.y + 3.0:
			guard.global_position = home
			guard.velocity = Vector3.ZERO
			continue
		pos.x = clampf(pos.x, rect.position.x, rect.position.x + rect.size.x)
		pos.z = clampf(pos.z, rect.position.y, rect.position.y + rect.size.y)
		guard.global_position = pos
		if player != null and absf(player.global_position.y - home.y) > 3.0:
			guard.set("state", 0) # EnemyAI.State.IDLE
			guard.velocity = Vector3(0, guard.velocity.y, 0)


# ------------------------------------------------------------------
# Boss placement + arena trigger (floor 3 only)
# ------------------------------------------------------------------

func _place_boss(fortress: Node3D) -> void:
	var boss := fortress.get_node_or_null("DemonKing") as CharacterBody3D
	if boss == null:
		return
	# Capsule bottom fix (shape centre 1.5, height 2.9 -> bottom
	# floated 5 cm over the origin) so origin == dais surface.
	var shape := boss.get_node_or_null("CollisionShape3D") as CollisionShape3D
	if shape != null:
		shape.position.y = 1.45
	boss.global_position = BOSS_POS
	boss.rotation.y = PI # face south down the throne hall
	boss.velocity = Vector3.ZERO


## Exact raycast snap onto the dais once physics is flushed
## (builder runs inside main._ready; bodies added this frame are
## not raycast-visible yet). Boss never hovers, never courtyard.
func _snap_boss_to_dais() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	var boss := get_tree().get_first_node_in_group("boss") as CharacterBody3D
	if boss == null or bool(boss.get("is_active")):
		return
	var space := get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(
		BOSS_POS + Vector3(0, 3.0, 0), BOSS_POS + Vector3(0, -2.0, 0), 1)
	query.exclude = [boss.get_rid()]
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return
	var hit_pos: Vector3 = hit["position"]
	var hit_normal: Vector3 = hit["normal"]
	if hit_normal.y < 0.5:
		return
	boss.global_position = Vector3(BOSS_POS.x, hit_pos.y + 0.02, BOSS_POS.z)
	boss.velocity = Vector3.ZERO


func _resize_boss_trigger(fortress: Node3D) -> void:
	var trigger := fortress.get_node_or_null("BossArenaTrigger") as Area3D
	if trigger == null:
		return
	# Floor 3 only: y[10.9,14.5] over the whole keep footprint.
	# Gallery (Y5) and entry hall (Y0) can never trip it. Bottom
	# at 10.9 so the capsule first overlaps near the Stairs2 top
	# (player Y>9.1), past main.gd's Y>=8.5 floor gate — with a
	# lower bottom, body_entered fired mid-stairs, was gated
	# out, and never refired inside the volume.
	trigger.position = Vector3(0, 12.7, -119.1)
	for child in trigger.get_children():
		if child is CollisionShape3D:
			var box := BoxShape3D.new()
			box.size = Vector3(25.2, 3.6, 19.4)
			(child as CollisionShape3D).shape = box
			(child as CollisionShape3D).position = Vector3.ZERO


# ------------------------------------------------------------------
# Road lanterns: capital -> fortress + dungeon branch (the
# Emberford->capital stretch already has lamps in OpenWorldBuilder)
# ------------------------------------------------------------------

func _build_road_lanterns() -> void:
	var lanterns := Node3D.new()
	lanterns.name = "RoadLanterns"
	add_child(lanterns)
	for pos in [Vector3(4.6, 0, 16), Vector3(-4.6, 0, -8),
			Vector3(4.6, 0, -32), Vector3(-4.6, 0, -56),
			Vector3(4.6, 0, -76), Vector3(13, 0, -77),
			Vector3(21, 0, -83)]:
		art._cyl(lanterns, "RoadLanternPost", pos + Vector3(0, 1.5, 0),
			0.09, 3.0, _dark(), -1.0, Vector3.ZERO, 8, true)
		art._box(lanterns, "RoadLanternGlass", pos + Vector3(0, 3.25, 0),
			Vector3(0.38, 0.5, 0.38),
			art._mat("window_glow", Vector3.ONE,
				Color(1.1, 0.85, 0.6), 0.7),
			false, Vector3.ZERO, false)
		art._cyl(lanterns, "RoadLanternCap", pos + Vector3(0, 3.72, 0),
			0.48, 0.42, _dark(), 0.05, Vector3.ZERO, 4)
		art._torch_light(lanterns, pos + Vector3(0, 3.3, 0),
			Color(1.0, 0.68, 0.38), 1.15, 12.0, 1)


# ------------------------------------------------------------------
# Backdrop relocation (deferred; see header). Moves only the
# vista/citadel masses that filled the keep footprint, ~20 m
# north, preserving the looming skyline behind the playable keep.
# ------------------------------------------------------------------

func _relocate_backdrop() -> void:
	if _main == null:
		return
	var citadel := _main.find_child("CitadelSpires", true, false) as Node3D
	if citadel != null and not citadel.has_meta("fortress_relocated"):
		citadel.set_meta("fortress_relocated", true)
		citadel.position.z -= 18.0
	var vista := _main.find_child("DarkCastleVista", true, false) as Node3D
	if vista == null or vista.has_meta("fortress_relocated"):
		return
	vista.set_meta("fortress_relocated", true)
	var move_names := ["Keep", "KeepShoulderL", "KeepShoulderR",
		"SpireTower", "SpireRoof", "SpireOrb", "CrimsonWindow"]
	for child in vista.get_children():
		if child is StaticBody3D:
			# LandmarkCollision: shape carries the mass centre.
			for sub in child.get_children():
				if sub is CollisionShape3D \
						and (sub as CollisionShape3D).position.z < -110.0:
					(sub as CollisionShape3D).position.z -= 20.0
		elif child is Node3D and String(child.name) in move_names:
			var node := child as Node3D
			if node.position.z < -110.0:
				node.position.z -= 20.0
