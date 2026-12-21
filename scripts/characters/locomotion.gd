class_name Locomotion
extends RefCounted
## Locomotion — shared procedural walk/run animator (v0.3.1).
##
## Replaces the old single-pivot limb swing (hip/shoulder only,
## phase = time * speed, feet sliding) with a proper gait:
##
##  * Distance-driven phase: phase advances by metres travelled
##    divided by the cycle distance for the current speed, so the
##    feet stay planted on the ground instead of skating.
##  * Stance hip curve is asin-shaped so the planted foot moves
##    backward at a constant ground speed (no foot sliding).
##  * Knee bend (loading response + big swing flexion), ankle
##    flatten in stance / toe-off push / swing dorsiflexion,
##    arm counter-swing with elbow bend, torso bob/lean/roll/yaw,
##    head stabilisation, idle breathing, jump/fall/land poses,
##    sprint = longer stride + shorter stance fraction + flight.
##  * foot_planted(side) signal at each heel strike for footstep
##    audio and view-model bob sync.
##
## setup() generically restructures a CharacterVisuals model:
## below-knee children move into a ShinPivot, below-elbow children
## (sword/shield/spear/staff included, so held items follow the
## forearm) into a ForearmPivot, boots into a FootPivot, the upper
## body into an UpperPivot (unless a TorsoPivot already exists)
## and head parts into a HeadPivot. Horse legs get the same
## treatment (cannon + fetlock pivots) and a walk/trot/gallop
## gait blend.
##
## pose() / horse_pose() are pure functions of (phase, speed, ...)
## so tests can verify the gait math headlessly.
##
## Sign conventions (characters face -Z):
##  hip/shoulder rotation.x > 0 swings the limb forward,
##  knee rotation.x < 0 is flexion (shin folds backward),
##  elbow rotation.x > 0 is flexion (forearm folds forward),
##  ankle rotation.x > 0 is toe-up (dorsiflexion),
##  torso lean rotation.x < 0 leans forward.

signal foot_planted(side: int) ## 0 = left, 1 = right (horse: leg index)

const POSE_KEYS := [
	"hip_l", "hip_r", "knee_l", "knee_r", "ankle_l", "ankle_r",
	"shoulder_l", "shoulder_r", "elbow_l", "elbow_r",
	"arm_out_l", "arm_out_r", "leg_spread_l", "leg_spread_r",
	"bob_y", "root_y", "lean", "roll", "yaw",
	"head_pitch", "head_yaw", "head_roll",
]

const HEAD_PARTS := [
	"HelmetDome", "FacePlate", "HelmetSkirt", "Visor", "VisorPoint", "Breath",
	"Nasal", "BrowBand", "Plume", "Head", "Jaw", "Hair", "HairBack",
	"Eye", "Ear", "Brow", "Nose", "Mouth", "Beard", "Moustache",
	"HatBrim", "HatTop", "CrownBand", "CrownSpike", "CrownGem",
	"Skull", "EyeSocket", "EyeL", "EyeR", "CheekGuard",
	"NasalCavity", "Tooth", "ToothLow", "NasalGuard", "Horn",
	"HornMid", "HornTip", "Fang", "FangDown", "GlowEye", "Snout",
	"Mohawk", "Tusk", "HeadSpike",
]
const HEAD_ANCHORS := ["Head", "HelmetDome", "Skull"]
const FOOT_PARTS := [
	"Boot", "BootToe", "Shoe", "Foot", "ToeClaw", "Toe", "RootToe",
	"Hoof", "Fetlock",
]
## Held items always follow the forearm, even if their centre sits
## above the elbow (spear shaft, staff gem, ...).
const HELD_PARTS := [
	"Sword", "Shield", "SpearShaft", "SpearTip", "SpearPennant",
	"Staff", "StaffGem", "StaffRing", "Basket", "BasketHandle",
	"Bread", "Club", "ClubHead",
	# Weapon anchors at the fists: always follow the forearm so
	# the drawn sword (under RightHand only) bends with the elbow.
	"RightHand", "LeftHand",
]

var phase: float = 0.0 ## Gait cycle 0..1 (0 = left plant, 0.5 = right).
var weight: float = 0.0 ## Smoothed gait blend 0 (idle) .. 1 (moving).
var current_pose: Dictionary = {}

var _root: Node3D
var _style: String = "biped"
var _opts: Dictionary = {}
var _leg_l: Node3D
var _leg_r: Node3D
var _shin_l: Node3D
var _shin_r: Node3D
var _foot_l: Node3D
var _foot_r: Node3D
var _arm_l: Node3D
var _arm_r: Node3D
var _fore_l: Node3D
var _fore_r: Node3D
var _upper: Node3D
var _head: Node3D
var _horse_legs: Dictionary = {} ## name -> [hip, shin, foot]
var _horse_neck: Node3D
var _horse_head: Node3D
var _horse_tail: Node3D
var _rest: Dictionary = {} ## node -> rest rotation
var _base_y: float = 0.0
var _idle_time: float = 0.0
var _air_blend: float = 0.0
var _seated_blend: float = 0.0
var _land_timer: float = 0.0
var _land_amount: float = 0.0
var _was_grounded: bool = true
var _override_blend: Dictionary = {"arm_l": 0.0, "arm_r": 0.0}
var _capes: Array = [] ## [node, rest_rotation] cape/cloak pivots
var _idle_seed: float = 0.0 ## per-character idle phase offset


# ------------------------------------------------------------------
# Pure gait math
# ------------------------------------------------------------------

static func _smoothstep(edge0: float, edge1: float, x: float) -> float:
	var t := clampf((x - edge0) / maxf(edge1 - edge0, 0.0001), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


## Hip swing amplitude (radians) for a ground speed.
static func hip_amplitude(speed: float, amplitude_scale: float = 1.0) -> float:
	return clampf((0.28 + speed * 0.11) * amplitude_scale, 0.2, 1.02)


## Fraction of the cycle a foot spends on the ground. Walking has
## double support (> 0.5); running has a flight phase (< 0.5).
static func stance_fraction(speed: float) -> float:
	return clampf(0.62 - speed * 0.04, 0.32, 0.62)


## Metres travelled per full gait cycle (two steps). Derived from
## the stance constraint: the planted foot travels 2*L*sin(A)
## backward during stance, which lasts stance_fraction of the
## cycle, at exactly ground speed. Advancing phase by
## distance / cycle_distance therefore plants the feet.
static func cycle_distance(speed: float, leg_length: float = 0.96,
		amplitude_scale: float = 1.0) -> float:
	var amp := hip_amplitude(speed, amplitude_scale)
	return 2.0 * leg_length * sin(amp) / stance_fraction(speed)


static func step_length(speed: float, leg_length: float = 0.96,
		amplitude_scale: float = 1.0) -> float:
	return cycle_distance(speed, leg_length, amplitude_scale) * 0.5


## Smooth keyframe interpolation. keys: [[phase, value], ...]
## sorted, first at 0, last at 1 (wrapping handled by caller
## duplicating the first value at 1).
static func _keys(q: float, keys: Array) -> float:
	q = clampf(q, 0.0, 1.0)
	for i in keys.size() - 1:
		var a: Array = keys[i]
		var b: Array = keys[i + 1]
		if q <= float(b[0]):
			var span := maxf(float(b[0]) - float(a[0]), 0.0001)
			var t := _smoothstep(0.0, 1.0, (q - float(a[0])) / span)
			return lerpf(float(a[1]), float(b[1]), t)
	return float(keys[keys.size() - 1][1])


## One leg's [hip, knee, ankle] at local cycle phase q
## (q = 0 heel strike, stance until q = sf, then swing).
static func _leg_curve(q: float, speed: float, amp: float, sf: float) -> Array:
	q = fposmod(q, 1.0)
	var run := clampf((speed - 2.2) / 4.2, 0.0, 1.0)
	var hip: float
	if q < sf:
		# Stance: foot x = L*sin(hip) moves linearly backward at
		# ground speed -> asin of a linear ramp. No sliding.
		hip = asin(clampf(sin(amp) * (1.0 - 2.0 * q / sf), -1.0, 1.0))
	else:
		# Swing: smooth return from back to front.
		var s := (q - sf) / maxf(1.0 - sf, 0.01)
		hip = -amp * cos(PI * s)
	# Knee flexion (positive magnitude here, applied negative):
	# small at plant, loading-response bend, near-straight
	# midstance, then the big swing fold for foot clearance.
	var mid_swing := sf + (1.0 - sf) * 0.45
	var knee_flex := _keys(q, [
		[0.0, 0.14],
		[0.12, 0.34 + 0.22 * run],
		[sf * 0.55, 0.09],
		[sf * 0.85, 0.34 + 0.3 * run],
		[sf, 0.58 + 0.5 * run],
		[mid_swing, 1.02 + 0.85 * run],
		[0.9, 0.3],
		[1.0, 0.14],
	])
	# Foot pitch in world terms (toe-up positive): heel strike
	# toe-up, flat through stance, toe-off push, swing recovery.
	var foot_pitch := _keys(q, [
		[0.0, 0.2],
		[0.1, 0.0],
		[sf * 0.72, 0.0],
		[sf, -0.62 - 0.25 * run],
		[mid_swing, -0.18],
		[0.92, 0.12],
		[1.0, 0.2],
	])
	var ankle := foot_pitch - hip + knee_flex
	return [hip, -knee_flex, ankle]


## Full biped pose. weight blends idle breathing <-> gait.
## opts: leg_length, amplitude_scale, arm_l_factor, arm_r_factor.
static func pose(cycle_phase: float, speed: float, gait_weight: float,
		idle_time: float, opts: Dictionary = {}) -> Dictionary:
	var amp_scale := float(opts.get("amplitude_scale", 1.0))
	var arm_l_factor := float(opts.get("arm_l_factor", 1.0))
	var arm_r_factor := float(opts.get("arm_r_factor", 1.0))
	var w := clampf(gait_weight, 0.0, 1.0)
	var amp := hip_amplitude(speed, amp_scale)
	var sf := stance_fraction(speed)
	var run := clampf((speed - 2.2) / 4.2, 0.0, 1.0)
	var leg_l := _leg_curve(cycle_phase, speed, amp, sf)
	var leg_r := _leg_curve(cycle_phase + 0.5, speed, amp, sf)
	# Idle: breathing + slow weight shift, arms hang with a slight
	# elbow bend. Amplitudes are sized to READ at phone distance
	# (v0.3.4: standing NPCs/guards looked frozen/statue-like) —
	# still a handful of sin()s, no extra per-frame cost class.
	var breathe := sin(idle_time * 1.7)
	var shift := sin(idle_time * 0.37)
	var idle := {
		"hip_l": shift * 0.02, "hip_r": -shift * 0.02,
		"knee_l": -0.05 - maxf(shift, 0.0) * 0.05,
		"knee_r": -0.05 - maxf(-shift, 0.0) * 0.05,
		"ankle_l": 0.05, "ankle_r": 0.05,
		"shoulder_l": breathe * 0.055 + shift * 0.03,
		"shoulder_r": -breathe * 0.055 - shift * 0.03,
		"elbow_l": 0.2 + breathe * 0.04, "elbow_r": 0.2 - breathe * 0.04,
		"arm_out_l": 0.02 + breathe * 0.02,
		"arm_out_r": 0.02 - breathe * 0.02,
		"leg_spread_l": 0.02, "leg_spread_r": 0.02,
		"bob_y": breathe * 0.011, "root_y": 0.0,
		"lean": -0.02 + breathe * 0.014, "roll": shift * 0.028,
		"yaw": shift * 0.035,
		"head_pitch": -breathe * 0.02,
		"head_yaw": sin(idle_time * 0.43) * 0.08,
		"head_roll": shift * 0.02,
	}
	# Arms counter-swing against the same-side leg; elbows bend
	# more as speed rises and when the arm swings forward. Held
	# items (sword/shield/spear) damp the swing via the factors.
	var arm_amp := 0.55 + 0.3 * run
	var shoulder_l := float(leg_r[0]) * arm_amp * arm_l_factor
	var shoulder_r := float(leg_l[0]) * arm_amp * arm_r_factor
	var elbow_base := 0.32 + 0.55 * run
	var elbow_l := lerpf(0.16, elbow_base, arm_l_factor) \
		+ maxf(shoulder_l, 0.0) * 0.45
	var elbow_r := lerpf(0.16, elbow_base, arm_r_factor) \
		+ maxf(shoulder_r, 0.0) * 0.45
	# Two body dips per cycle (loading after each plant), highest
	# at midstance; sprinting adds a flight rise.
	var bob_amp := 0.022 + 0.038 * run
	var bob := -bob_amp * (0.5 + 0.5 * cos(TAU * 2.0 * (cycle_phase - 0.07))) \
		+ run * 0.03 * maxf(sin(TAU * 2.0 * cycle_phase), 0.0)
	var lean := -(0.045 + clampf(speed * 0.02, 0.0, 0.17))
	var roll := sin(TAU * cycle_phase) * (0.035 + 0.03 * run)
	var yaw := sin(TAU * cycle_phase) * 0.09
	var gait := {
		"hip_l": leg_l[0], "hip_r": leg_r[0],
		"knee_l": leg_l[1], "knee_r": leg_r[1],
		"ankle_l": leg_l[2], "ankle_r": leg_r[2],
		"shoulder_l": shoulder_l, "shoulder_r": shoulder_r,
		"elbow_l": elbow_l, "elbow_r": elbow_r,
		"arm_out_l": 0.04 + 0.1 * run, "arm_out_r": 0.04 + 0.1 * run,
		"leg_spread_l": 0.015, "leg_spread_r": 0.015,
		"bob_y": bob, "root_y": 0.0,
		"lean": lean, "roll": roll, "yaw": yaw,
		# Head counter-rotates against torso lean/roll/yaw so the
		# gaze stays level while the body works underneath.
		"head_pitch": -lean * 0.72, "head_yaw": -yaw * 0.55,
		"head_roll": -roll * 0.65,
	}
	return _blend(idle, gait, w)


## Airborne pose: front leg reaching, back leg trailing, arms
## out for balance; tucks more while rising, reaches while falling.
static func air_pose(vertical_velocity: float) -> Dictionary:
	var rising := clampf(vertical_velocity / 6.0, -1.0, 1.0)
	return {
		"hip_l": 0.62 + 0.25 * rising, "hip_r": -0.38,
		"knee_l": -0.95 - 0.3 * maxf(rising, 0.0), "knee_r": -0.35,
		"ankle_l": 0.35, "ankle_r": -0.5,
		"shoulder_l": 0.85, "shoulder_r": 0.65,
		"elbow_l": 0.5, "elbow_r": 0.7,
		"arm_out_l": 0.55, "arm_out_r": 0.55,
		"leg_spread_l": 0.06, "leg_spread_r": 0.06,
		"bob_y": 0.0, "root_y": 0.0,
		"lean": -0.12 - 0.08 * rising, "roll": 0.0, "yaw": 0.0,
		"head_pitch": 0.1, "head_yaw": 0.0, "head_roll": 0.0,
	}


## Landing crouch (amount 0..1): hips/knees fold, body dips,
## arms swing forward to absorb.
static func land_pose(amount: float) -> Dictionary:
	var a := clampf(amount, 0.0, 1.0)
	return {
		"hip_l": 0.55 * a, "hip_r": 0.55 * a,
		"knee_l": -0.95 * a, "knee_r": -0.95 * a,
		"ankle_l": 0.45 * a, "ankle_r": 0.45 * a,
		"shoulder_l": 0.7 * a, "shoulder_r": 0.7 * a,
		"elbow_l": 0.4, "elbow_r": 0.4,
		"arm_out_l": 0.15 * a, "arm_out_r": 0.15 * a,
		"leg_spread_l": 0.05, "leg_spread_r": 0.05,
		"bob_y": 0.0, "root_y": -0.16 * a,
		"lean": -0.28 * a, "roll": 0.0, "yaw": 0.0,
		"head_pitch": 0.2 * a, "head_yaw": 0.0, "head_roll": 0.0,
	}


## Mounted seated pose with gait-synced bounce.
static func seated_pose(bounce_phase: float, speed: float) -> Dictionary:
	var speed_factor := clampf(speed / 5.5, 0.0, 1.15)
	var bounce := (0.5 - 0.5 * cos(TAU * 2.0 * bounce_phase)) \
		* 0.045 * speed_factor
	var sway := sin(TAU * bounce_phase) * 0.02 * speed_factor
	return {
		"hip_l": 1.16, "hip_r": 1.16,
		"knee_l": -1.28, "knee_r": -1.28,
		"ankle_l": 0.3, "ankle_r": 0.3,
		"shoulder_l": 0.52, "shoulder_r": 0.52,
		"elbow_l": 0.58, "elbow_r": 0.58,
		"arm_out_l": 0.1, "arm_out_r": 0.1,
		"leg_spread_l": 0.34, "leg_spread_r": 0.34,
		"bob_y": bounce, "root_y": -0.52,
		"lean": -0.07 - 0.05 * speed_factor, "roll": sway, "yaw": 0.0,
		"head_pitch": 0.06, "head_yaw": 0.0, "head_roll": -sway * 0.6,
	}


static func _blend(a: Dictionary, b: Dictionary, t: float) -> Dictionary:
	var out := {}
	for key in POSE_KEYS:
		out[key] = lerpf(float(a.get(key, 0.0)), float(b.get(key, 0.0)), t)
	return out


# ------------------------------------------------------------------
# Horse gait (pure)
# ------------------------------------------------------------------

static func horse_amplitude(speed: float) -> float:
	return clampf(0.34 + speed * 0.045, 0.38, 0.82)


static func horse_stance_fraction(speed: float) -> float:
	return clampf(0.62 - speed * 0.034, 0.27, 0.6)


static func horse_cycle_distance(speed: float, leg_length: float = 1.24) -> float:
	return 2.0 * leg_length * sin(horse_amplitude(speed)) \
		/ horse_stance_fraction(speed)


## Leg phase offsets per gait. Walk is a 4-beat lateral sequence,
## trot 2-beat diagonal pairs, gallop hind pair then front pair.
static func horse_offsets(gait: String) -> Dictionary:
	match gait:
		"trot":
			return {"LegFL": 0.0, "LegBR": 0.0, "LegFR": 0.5, "LegBL": 0.5}
		"gallop":
			return {"LegBL": 0.0, "LegBR": 0.13, "LegFL": 0.52, "LegFR": 0.65}
		_:
			return {"LegBL": 0.0, "LegFL": 0.25, "LegBR": 0.5, "LegFR": 0.75}


## Gait blend weights [walk, trot, gallop] for a speed.
static func horse_gait_weights(speed: float) -> Array:
	var trot := _smoothstep(2.6, 4.2, speed) * (1.0 - _smoothstep(6.8, 8.6, speed))
	var gallop := _smoothstep(6.8, 8.6, speed)
	var walk := clampf(1.0 - trot - gallop, 0.0, 1.0)
	return [walk, trot, gallop]


## One horse leg [swing, knee/hock, fetlock] at local phase q.
## Front knees fold the cannon backward; hind hocks fold it
## forward under the body during swing.
static func _horse_leg_curve(q: float, speed: float, front: bool) -> Array:
	q = fposmod(q, 1.0)
	var amp := horse_amplitude(speed) * (1.0 if front else 1.08)
	var sf := horse_stance_fraction(speed)
	var swing: float
	if q < sf:
		swing = asin(clampf(sin(amp) * (1.0 - 2.0 * q / sf), -1.0, 1.0))
	else:
		var s := (q - sf) / maxf(1.0 - sf, 0.01)
		swing = -amp * cos(PI * s)
	var mid_swing := sf + (1.0 - sf) * 0.45
	var fold := _keys(q, [
		[0.0, 0.08],
		[sf * 0.5, 0.14],
		[sf, 0.4],
		[mid_swing, 0.95 + clampf(speed * 0.05, 0.0, 0.45)],
		[0.92, 0.18],
		[1.0, 0.08],
	])
	var knee := -fold if front else fold * 0.85
	# Fetlock: dips under load in stance, extends at toe-off.
	var fetlock := _keys(q, [
		[0.0, 0.1],
		[sf * 0.45, 0.34],
		[sf, -0.42],
		[mid_swing, 0.28],
		[1.0, 0.1],
	])
	return [swing, knee, fetlock]


## Full horse pose: per-leg angles blended across gaits plus
## body bob/pitch/roll. Keys: leg name -> [swing, knee, fetlock],
## plus "bob_y", "pitch", "roll".
static func horse_pose(cycle_phase: float, speed: float,
		gait_weight: float) -> Dictionary:
	var weights := horse_gait_weights(speed)
	var gaits := ["walk", "trot", "gallop"]
	var out := {}
	for leg_name in ["LegFL", "LegFR", "LegBL", "LegBR"]:
		var front: bool = leg_name.begins_with("LegF")
		var acc := [0.0, 0.0, 0.0]
		for g in 3:
			var w := float(weights[g])
			if w <= 0.001:
				continue
			var offset := float(horse_offsets(gaits[g])[leg_name])
			var curve := _horse_leg_curve(cycle_phase + offset, speed, front)
			for i in 3:
				acc[i] += float(curve[i]) * w
		for i in 3:
			acc[i] *= gait_weight
		out[leg_name] = acc
	var gallop_w := float(weights[2])
	var trot_w := float(weights[1])
	# Walk/trot bob twice per cycle; gallop rocks once with a
	# suspension rise and strong pitch.
	var bob := -(0.02 + 0.035 * trot_w) \
		* (0.5 + 0.5 * cos(TAU * 2.0 * cycle_phase)) \
		+ gallop_w * 0.11 * sin(TAU * (cycle_phase - 0.18))
	var pitch := gallop_w * 0.13 * sin(TAU * (cycle_phase - 0.1)) \
		+ (1.0 - gallop_w) * 0.018 * sin(TAU * 2.0 * cycle_phase)
	var roll := sin(TAU * cycle_phase) * 0.022 * float(weights[0])
	out["bob_y"] = bob * gait_weight
	out["pitch"] = pitch * gait_weight
	out["roll"] = roll * gait_weight
	return out


# ------------------------------------------------------------------
# Setup: restructure a built model with real joint pivots
# ------------------------------------------------------------------

## Attach to a CharacterVisuals root ("Visuals" biped or horse
## "Body"). opts: style ("biped"/"horse"), leg_length,
## amplitude_scale, arm_l_factor, arm_r_factor (auto-detected
## from held items when omitted), head_stabilize (default true).
func setup(root: Node3D, opts: Dictionary = {}):
	_root = root
	_opts = opts.duplicate()
	_style = String(opts.get("style", "biped"))
	_base_y = root.position.y
	if _style == "horse":
		for leg_name in ["LegFL", "LegFR", "LegBL", "LegBR"]:
			var leg := root.get_node_or_null(leg_name) as Node3D
			if leg == null:
				continue
			var shin := _add_joint(leg, ["Knee"], "ShinPivot", -0.62, [])
			var foot := _add_foot_pivot(shin)
			_horse_legs[leg_name] = [leg, shin, foot]
			_store_rest(leg)
			_store_rest(shin)
			_store_rest(foot)
		if not _opts.has("leg_length"):
			_opts["leg_length"] = 1.24
		_horse_neck = root.get_node_or_null("NeckPivot") as Node3D
		_horse_head = _find_named(root, "HeadPivot")
		_horse_tail = root.get_node_or_null("TailPivot") as Node3D
		_store_rest(root)
		_store_rest(_horse_neck)
		_store_rest(_horse_head)
		_store_rest(_horse_tail)
		_idle_seed = fposmod(absf(root.get_instance_id() % 628) * 0.01, TAU)
		return self

	if root.has_meta("rigged"):
		_idle_seed = fposmod(absf(root.get_instance_id() % 628) * 0.01, TAU)
		return self
	_leg_l = _find_named(root, "LegL")
	_leg_r = _find_named(root, "LegR")
	_arm_l = _find_named(root, "ArmL")
	_arm_r = _find_named(root, "ArmR")
	# Upper body pivot: reuse TorsoPivot (enemies), else wrap all
	# non-leg children so lean/roll/yaw move torso+arms+head
	# without turning the feet. Models without leg pivots (gown,
	# robe, seated king) keep a static torso; arms still animate.
	_upper = root.get_node_or_null("TorsoPivot") as Node3D
	if _upper == null and _leg_l != null and _leg_r != null:
		_upper = root.get_node_or_null("UpperPivot") as Node3D
		if _upper == null:
			_upper = Node3D.new()
			_upper.name = "UpperPivot"
			_upper.position = Vector3(0, _leg_l.position.y + 0.02, 0)
			root.add_child(_upper)
			for child in root.get_children():
				if child == _upper or child == _leg_l or child == _leg_r:
					continue
				if child is Node3D:
					var pos := (child as Node3D).position
					root.remove_child(child)
					_upper.add_child(child)
					(child as Node3D).position = pos - _upper.position
	if _leg_l != null:
		_shin_l = _add_joint(_leg_l, ["Knee", "KneeKnot"], "ShinPivot", -0.45, [])
		_foot_l = _add_foot_pivot(_shin_l)
	if _leg_r != null:
		_shin_r = _add_joint(_leg_r, ["Knee", "KneeKnot"], "ShinPivot", -0.45, [])
		_foot_r = _add_foot_pivot(_shin_r)
	if _arm_l != null:
		_fore_l = _add_joint(_arm_l, ["Elbow", "ElbowKnot"], "ForearmPivot",
			-0.4, HELD_PARTS)
	if _arm_r != null:
		_fore_r = _add_joint(_arm_r, ["Elbow", "ElbowKnot"], "ForearmPivot",
			-0.4, HELD_PARTS)
	if bool(opts.get("head_stabilize", true)):
		_head = _add_head_pivot()
	# Auto-damp arm swing for held items unless caller overrides.
	if not _opts.has("arm_l_factor"):
		_opts["arm_l_factor"] = _held_factor(_arm_l, 0.25)
	if not _opts.has("arm_r_factor"):
		_opts["arm_r_factor"] = _held_factor(_arm_r, 0.35)
	if not _opts.has("leg_length"):
		var hip_y := _leg_l.position.y if _leg_l != null else 0.96
		_opts["leg_length"] = hip_y * root.scale.y
	_collect_capes(root)
	_idle_seed = fposmod(absf(root.get_instance_id() % 628) * 0.01, TAU)
	for node in [_leg_l, _leg_r, _shin_l, _shin_r, _foot_l, _foot_r,
			_arm_l, _arm_r, _fore_l, _fore_r, _upper, _head]:
		_store_rest(node)
	return self


func _held_factor(arm: Node3D, held_factor: float) -> float:
	if arm == null:
		return 1.0
	# Long held items (spear/staff) stay near-vertical; shields
	# and baskets are carried steady against the body.
	for steady_name in ["SpearShaft", "Staff"]:
		if _find_named(arm, steady_name) != null:
			return 0.14
	for carried_name in ["Shield", "Basket"]:
		if _find_named(arm, carried_name) != null:
			return 0.22
	for held_name in HELD_PARTS:
		if _find_named(arm, held_name) != null:
			return held_factor
	return 1.0


func _store_rest(node: Node3D) -> void:
	if node != null and not _rest.has(node):
		_rest[node] = node.rotation


func _rest_rotation(node: Node3D) -> Vector3:
	return _rest.get(node, Vector3.ZERO)


static func _find_named(node: Node, target: String) -> Node3D:
	if node == null:
		return null
	if node.name == target and node is Node3D:
		return node as Node3D
	for child in node.get_children():
		var found := _find_named(child, target)
		if found != null:
			return found
	return null


## Create (or reuse) a joint pivot inside a limb and reparent the
## below-joint children into it, preserving their local offsets.
func _add_joint(limb: Node3D, joint_names: Array, pivot_name: String,
		default_joint_y: float, always_move: Array) -> Node3D:
	var existing := limb.get_node_or_null(pivot_name) as Node3D
	if existing != null:
		return existing
	var joint_y := default_joint_y
	var joint_z := 0.0
	for child in limb.get_children():
		if child.name in joint_names and child is Node3D:
			joint_y = (child as Node3D).position.y
			joint_z = (child as Node3D).position.z
			break
	var pivot := Node3D.new()
	pivot.name = pivot_name
	pivot.position = Vector3(0, joint_y, joint_z)
	limb.add_child(pivot)
	for child in limb.get_children():
		if child == pivot or not (child is Node3D):
			continue
		if child.name in joint_names:
			continue # Knee/elbow sphere stays with the upper limb.
		var node := child as Node3D
		if node.position.y < joint_y - 0.03 or node.name in always_move:
			var pos := node.position
			limb.remove_child(node)
			pivot.add_child(node)
			node.position = pos - pivot.position
	return pivot


## Boot/shoe/hoof children of the shin move into a FootPivot at
## ankle height so the foot can flatten / toe-off independently.
func _add_foot_pivot(shin: Node3D) -> Node3D:
	if shin == null:
		return null
	var existing := shin.get_node_or_null("FootPivot") as Node3D
	if existing != null:
		return existing
	var foot_parts: Array = []
	var top_y := -INF
	for child in shin.get_children():
		if child.name in FOOT_PARTS and child is Node3D:
			foot_parts.append(child)
			top_y = maxf(top_y, (child as Node3D).position.y)
	if foot_parts.is_empty():
		return null
	var pivot := Node3D.new()
	pivot.name = "FootPivot"
	pivot.position = Vector3(0, top_y + 0.05, 0)
	shin.add_child(pivot)
	for node in foot_parts:
		var pos := (node as Node3D).position
		shin.remove_child(node)
		pivot.add_child(node)
		(node as Node3D).position = pos - pivot.position
	return pivot


## Wrap head parts (direct children of the upper pivot or root)
## into a HeadPivot at neck height for gaze stabilisation.
func _add_head_pivot() -> Node3D:
	var host: Node3D = _upper if _upper != null else _root
	var existing := host.get_node_or_null("HeadPivot") as Node3D
	if existing != null:
		return existing
	var parts: Array = []
	var anchor_y := INF
	var min_y := INF
	for child in host.get_children():
		if child.name in HEAD_PARTS and child is Node3D:
			parts.append(child)
			min_y = minf(min_y, (child as Node3D).position.y)
			if child.name in HEAD_ANCHORS:
				anchor_y = minf(anchor_y, (child as Node3D).position.y)
	if parts.size() < 2:
		return null
	var neck_y := (anchor_y - 0.2) if anchor_y != INF else (min_y - 0.04)
	var pivot := Node3D.new()
	pivot.name = "HeadPivot"
	pivot.position = Vector3(0, neck_y, 0)
	host.add_child(pivot)
	for node in parts:
		var pos := (node as Node3D).position
		host.remove_child(node)
		pivot.add_child(node)
		(node as Node3D).position = pos - pivot.position
	return pivot


# ------------------------------------------------------------------
# Per-frame update
# ------------------------------------------------------------------

## Advance and apply the pose. forward_speed is signed ground
## speed along the model's facing (negative = backpedalling).
## overrides may contain:
##   "seated": float weight (mounted pose)
##   "bounce_phase": float (horse gait phase for seated bounce)
##   "arm_l"/"arm_r": Vector3(shoulder_x, arm_out, elbow)
##   "arm_l_weight"/"arm_r_weight": float (attack/block blend)
func update(delta: float, forward_speed: float, grounded: bool = true,
		vertical_velocity: float = 0.0,
		overrides: Dictionary = {}) -> Dictionary:
	if _root == null or delta <= 0.0:
		return current_pose
	_idle_time += delta
	var speed := absf(forward_speed)
	var target_weight := _smoothstep(0.12, 0.85, speed) if grounded else 0.0
	weight = move_toward(weight, target_weight,
		delta * (7.0 if target_weight > weight else 5.0))
	if _style == "horse":
		return _update_horse(delta, forward_speed, grounded)
	# Landing detection for the crouch absorb.
	if grounded and not _was_grounded and vertical_velocity < -2.0:
		_land_amount = clampf(-vertical_velocity / 9.0, 0.3, 1.0)
		_land_timer = 0.38
	_was_grounded = grounded
	_land_timer = maxf(0.0, _land_timer - delta)
	var air_target := 0.0 if grounded else 1.0
	_air_blend = move_toward(_air_blend, air_target,
		delta * (11.0 if air_target > _air_blend else 13.0))
	var seated_target := clampf(float(overrides.get("seated", 0.0)), 0.0, 1.0)
	_seated_blend = move_toward(_seated_blend, seated_target, delta * 8.0)
	# Distance-driven phase (frozen-ish in the air / seated).
	var leg_length := float(_opts.get("leg_length", 0.96))
	var amp_scale := float(_opts.get("amplitude_scale", 1.0))
	var advance := forward_speed * delta \
		/ cycle_distance(maxf(speed, 0.4), leg_length, amp_scale)
	if not grounded:
		advance *= 0.12
	var prev_phase := phase
	phase = fposmod(phase + advance, 1.0)
	if grounded and weight > 0.45 and speed > 0.5 and _seated_blend < 0.5:
		_emit_plants(prev_phase, advance)
	var p := pose(phase, speed, weight, _idle_time, _opts)
	if _air_blend > 0.001:
		p = _blend(p, air_pose(vertical_velocity), _air_blend)
	if _land_timer > 0.0:
		var land_t := sin(PI * (1.0 - _land_timer / 0.38)) * _land_amount
		p = _blend(p, land_pose(1.0), clampf(land_t, 0.0, 1.0))
	if _seated_blend > 0.001:
		var bounce_phase := float(overrides.get("bounce_phase", phase))
		p = _blend(p, seated_pose(bounce_phase, speed), _seated_blend)
	# Arm overrides (attack/block) blend over the gait so combat
	# works while moving; legs keep walking underneath.
	for side_key in ["arm_l", "arm_r"]:
		var target := clampf(float(overrides.get(side_key + "_weight", 0.0)),
			0.0, 1.0)
		_override_blend[side_key] = move_toward(
			float(_override_blend[side_key]), target, delta * 16.0)
		var blend_w := float(_override_blend[side_key])
		if blend_w > 0.001 and overrides.has(side_key):
			var o: Vector3 = overrides[side_key]
			var suffix := "_l" if side_key == "arm_l" else "_r"
			p["shoulder" + suffix] = lerpf(float(p["shoulder" + suffix]), o.x, blend_w)
			p["arm_out" + suffix] = lerpf(float(p["arm_out" + suffix]), o.y, blend_w)
			p["elbow" + suffix] = lerpf(float(p["elbow" + suffix]), o.z, blend_w)
	current_pose = p
	if _root.has_meta("rigged"):
		var animator := _root.get_node_or_null("RiggedAnimator")
		if animator != null:
			var ov := overrides.duplicate()
			ov["seated"] = _seated_blend
			animator.set_locomotion(speed, grounded, ov)
		_root.position.y = _base_y
		_root.rotation = Vector3.ZERO
		return p
	_apply(p)
	_apply_life(speed)
	return p


## Cape/cloak pivots anywhere under the model (knight CapeL/R
## shoulder pivots, elf Cloak, skeleton/demon Cape mesh).
func _collect_capes(node: Node) -> void:
	for child in node.get_children():
		if child is Node3D and child.name in ["CapeL", "CapeR", "Cloak", "Cape"]:
			if not (child.name == "Cape" and node.name in ["CapeL", "CapeR"]):
				_capes.append([child, (child as Node3D).rotation])
		_collect_capes(child)


## Living idle + cloth: breathing head turns/look-arounds when
## standing (guards/villagers never freeze as mannequins), held
## weapon sway, and cape panels trailing/swaying with gait speed
## without covering the legs (split panels, hem above knees).
func _apply_life(speed: float) -> void:
	var idle_w := 1.0 - weight
	if _head != null and idle_w > 0.02:
		# Slow look left/right with pauses (sin^3 dwells at centre),
		# small nods — a posted guard scanning the road. Runs for
		# every standing character (NPCs, guards, night posts)
		# whenever update() is called; seeded per character so a
		# row of guards never scans in sync.
		var look := sin(_idle_time * 0.42 + _idle_seed)
		_head.rotation.y += look * look * look * 0.42 * idle_w
		_head.rotation.x += sin(_idle_time * 0.83 + _idle_seed) * 0.06 * idle_w
		_head.rotation.z += sin(_idle_time * 0.31 + _idle_seed) * 0.04 * idle_w
	# Shoulder micro-sway so arms are never statue-still standing.
	if _arm_l != null and idle_w > 0.02:
		_arm_l.rotation.x += sin(_idle_time * 1.7 + _idle_seed) * 0.03 * idle_w
	if _arm_r != null and idle_w > 0.02:
		_arm_r.rotation.x -= sin(_idle_time * 1.7 + _idle_seed) * 0.03 * idle_w
	# Weapon/arm sway: breathing when idle, counter-sway walking.
	var sway := sin(_idle_time * 1.7 + _idle_seed) * 0.05 * idle_w \
		+ sin(TAU * phase) * 0.05 * weight
	if _fore_r != null:
		_fore_r.rotation.z += sway
	if _fore_l != null:
		_fore_l.rotation.z -= sway * 0.7
	for entry in _capes:
		var cape := entry[0] as Node3D
		if not is_instance_valid(cape):
			continue
		var rest: Vector3 = entry[1]
		var trail := clampf(speed * 0.09, 0.0, 0.42)
		cape.rotation.x = rest.x - trail \
			+ sin(TAU * phase * 1.0 + _idle_seed) * 0.07 * weight \
			+ sin(_idle_time * 1.3 + _idle_seed) * 0.025 * idle_w
		cape.rotation.z = rest.z \
			+ sin(TAU * phase + _idle_seed) * 0.055 * weight \
			+ sin(_idle_time * 0.9 + _idle_seed) * 0.02 * idle_w


func _emit_plants(prev_phase: float, advance: float) -> void:
	if advance > 0.0:
		var end := prev_phase + advance
		if prev_phase < 0.5 and end >= 0.5:
			foot_planted.emit(1)
		if end >= 1.0:
			foot_planted.emit(0)
	elif advance < 0.0:
		var end := prev_phase + advance
		if prev_phase >= 0.5 and end < 0.5:
			foot_planted.emit(1)
		if end < 0.0:
			foot_planted.emit(0)


func _apply(p: Dictionary) -> void:
	_root.position.y = _base_y + float(p["bob_y"]) + float(p["root_y"])
	if _root.has_meta("hero_glb"):
		# Static GLB hero (no skeleton): weighty bob/lean/roll/yaw
		# sway sells the stride; idle breathing when standing.
		var idle_w := 1.0 - weight
		_root.rotation.x = float(p["lean"]) * 0.8 \
			+ sin(TAU * phase * 2.0) * 0.035 * weight
		_root.rotation.z = float(p["roll"]) * 1.6 \
			+ sin(TAU * phase) * 0.045 * weight
		_root.rotation.y = float(p["yaw"]) \
			+ sin(TAU * phase) * 0.06 * weight \
			+ sin(_idle_time * 0.5 + _idle_seed) * 0.05 * idle_w
		_root.position.y += absf(sin(TAU * phase)) * 0.045 * weight \
			+ sin(_idle_time * 1.7 + _idle_seed) * 0.008 * idle_w
	_apply_limb(_leg_l, float(p["hip_l"]), float(p["leg_spread_l"]), -1.0)
	_apply_limb(_leg_r, float(p["hip_r"]), float(p["leg_spread_r"]), 1.0)
	_apply_joint(_shin_l, float(p["knee_l"]))
	_apply_joint(_shin_r, float(p["knee_r"]))
	_apply_joint(_foot_l, float(p["ankle_l"]))
	_apply_joint(_foot_r, float(p["ankle_r"]))
	_apply_limb(_arm_l, float(p["shoulder_l"]), float(p["arm_out_l"]), -1.0)
	_apply_limb(_arm_r, float(p["shoulder_r"]), float(p["arm_out_r"]), 1.0)
	_apply_joint(_fore_l, float(p["elbow_l"]))
	_apply_joint(_fore_r, float(p["elbow_r"]))
	if _upper != null:
		var rest := _rest_rotation(_upper)
		_upper.rotation = rest + Vector3(float(p["lean"]),
			float(p["yaw"]), float(p["roll"]))
	if _head != null:
		var rest := _rest_rotation(_head)
		_head.rotation = rest + Vector3(float(p["head_pitch"]),
			float(p["head_yaw"]), float(p["head_roll"]))


## Limb pivot: swing on X, rest spread plus pose spread on Z.
## spread_sign: legs spread outward is +Z for left / -Z for right;
## arms the opposite (rest rotation.z already encodes the side).
func _apply_limb(limb: Node3D, swing: float, spread: float,
		spread_sign: float) -> void:
	if limb == null:
		return
	var rest := _rest_rotation(limb)
	# Swing is relative to the rest pose (e.g. the seated king's
	# arms rest angled onto the throne rests).
	limb.rotation = Vector3(rest.x + swing, rest.y,
		rest.z + spread * spread_sign)


func _apply_joint(joint: Node3D, angle: float) -> void:
	if joint == null:
		return
	var rest := _rest_rotation(joint)
	joint.rotation = Vector3(rest.x + angle, rest.y, rest.z)


func _update_horse(delta: float, forward_speed: float,
		grounded: bool) -> Dictionary:
	var speed := absf(forward_speed)
	var leg_length := float(_opts.get("leg_length", 1.24))
	var advance := forward_speed * delta \
		/ horse_cycle_distance(maxf(speed, 0.4), leg_length)
	var prev_phase := phase
	phase = fposmod(phase + advance, 1.0)
	if grounded and weight > 0.4 and speed > 0.4:
		# Hoofbeats at each leg's plant, using the dominant gait.
		var weights := horse_gait_weights(speed)
		var gait := "walk"
		if float(weights[2]) > 0.5:
			gait = "gallop"
		elif float(weights[1]) > 0.5:
			gait = "trot"
		var offsets := horse_offsets(gait)
		var leg_index := 0
		for leg_name in ["LegFL", "LegFR", "LegBL", "LegBR"]:
			var plant_at := fposmod(1.0 - float(offsets[leg_name]), 1.0)
			var crossed := false
			if advance > 0.0:
				crossed = prev_phase < plant_at \
					and prev_phase + advance >= plant_at \
					or (plant_at == 0.0 and prev_phase + advance >= 1.0)
			if crossed:
				foot_planted.emit(leg_index)
			leg_index += 1
	var p := horse_pose(phase, speed, weight)
	current_pose = p
	var rest := _rest_rotation(_root)
	_root.position.y = _base_y + float(p["bob_y"])
	_root.rotation = rest + Vector3(float(p["pitch"]), 0.0, float(p["roll"]))
	for leg_name in _horse_legs:
		var joints: Array = _horse_legs[leg_name]
		var angles: Array = p[leg_name]
		_apply_limb(joints[0], float(angles[0]), 0.0, 1.0)
		_apply_joint(joints[1], float(angles[1]))
		_apply_joint(joints[2], float(angles[2]))
	# Neck/head bob + tail sway (v0.3.4): walk/trot nod with the
	# stride, gallop rocks harder; idle = slow head drift and
	# fly-swish tail bursts. A few sin()s, seeded per horse.
	var gallop_w := float(horse_gait_weights(speed)[2])
	var bob_amp := (0.045 + 0.075 * gallop_w) * weight
	var bob := sin(TAU * phase - 0.6) * bob_amp
	var idle_w := 1.0 - weight
	if _horse_neck != null:
		_horse_neck.rotation = _rest_rotation(_horse_neck) + Vector3(
			bob + sin(_idle_time * 0.5 + _idle_seed) * 0.035 * idle_w,
			sin(_idle_time * 0.34 + _idle_seed) * 0.07 * idle_w, 0)
	if _horse_head != null:
		_horse_head.rotation = _rest_rotation(_horse_head) + Vector3(
			-bob * 0.72 + sin(_idle_time * 0.83 + _idle_seed) * 0.03 * idle_w,
			sin(_idle_time * 0.27 + _idle_seed) * 0.09 * idle_w, 0)
	if _horse_tail != null:
		var swish := sin(_idle_time * 2.3 + _idle_seed)
		swish = swish * swish * swish * 0.35 * idle_w
		_horse_tail.rotation = _rest_rotation(_horse_tail) + Vector3(
			sin(TAU * phase) * 0.08 * weight,
			0,
			sin(TAU * phase * 0.5 + _idle_seed) * 0.16 * weight
			+ swish + sin(_idle_time * 0.9 + _idle_seed) * 0.06 * idle_w)
	return p


## Force the gait phase (capture tools / deterministic tests).
func set_phase(value: float) -> void:
	phase = fposmod(value, 1.0)
