class_name RiggedAnimator
extends Node
## RiggedAnimator — drives KayKit GLB AnimationPlayer (v0.4.6).
## Locomotion feeds speed/grounded/overrides every frame; real
## skeletal Idle/Walking_A/Running_A replace sliding static
## meshes. Arm-override rising edges (player swing, companion /
## enemy attack) trigger melee slice anims synced to the swing;
## block/seated/air/aim map to Blocking/Sit/Jump/Ranged_Aiming.
## One-shot actions (POW, cast, shoot, hit, death) lock briefly.

var _ap: AnimationPlayer
var _class_id: String = "knight"
var _current: String = ""
var _action_until: float = 0.0
var _prev_arm_r: float = 0.0
var _swing_flip: bool = false
var _dead: bool = false


func setup(ap: AnimationPlayer, class_id: String) -> void:
	_ap = ap
	_class_id = class_id
	if _ap != null:
		# Loop locomotion/idle/block; one-shots stay one-shot.
		for anim_name in ["Idle", "Walking_A", "Walking_B",
				"Walking_Backwards", "Running_A", "Running_B",
				"Blocking", "Sit_Floor_Idle", "Sit_Chair_Idle",
				"Jump_Idle", "1H_Ranged_Aiming", "2H_Ranged_Aiming",
				"Spellcasting", "Unarmed_Idle", "2H_Idle"]:
			if _ap.has_animation(anim_name):
				_ap.get_animation(anim_name).loop_mode = \
					Animation.LOOP_LINEAR
		_play("Idle", 1.0)


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


func _play(anim_name: String, speed_scale: float = 1.0) -> void:
	if _ap == null or not _ap.has_animation(anim_name):
		return
	if _current != anim_name:
		_current = anim_name
		_ap.play(anim_name, 0.18, speed_scale)
	else:
		_ap.speed_scale = speed_scale


## One-shot action: "pow", "cast", "shoot", "hit", "death",
## "melee", "block_hit". Locks locomotion until it finishes.
func play_action(kind: String) -> void:
	if _ap == null or _dead and kind != "death":
		return
	var anim_name := ""
	var speed_scale := 1.4
	match kind:
		"pow":
			anim_name = "2H_Melee_Attack_Spin" if _class_id in ["knight", "dwarf"] \
				else "Spellcast_Long"
			speed_scale = 1.1
		"cast":
			anim_name = "Spellcast_Shoot"
		"cast_raise":
			anim_name = "Spellcast_Raise"
		"shoot":
			anim_name = "1H_Ranged_Shoot" if _class_id == "elf" \
				else "Spellcast_Shoot"
			speed_scale = 1.8
		"aim":
			anim_name = "1H_Ranged_Aiming"
			speed_scale = 1.0
		"hit":
			anim_name = "Hit_A"
			speed_scale = 1.8
		"death":
			anim_name = "Death_A"
			speed_scale = 1.0
			_dead = true
		"block_hit":
			anim_name = "Block_Hit"
			speed_scale = 1.8
		_:
			_swing_flip = not _swing_flip
			anim_name = "1H_Melee_Attack_Slice_Diagonal" if _swing_flip \
				else "1H_Melee_Attack_Slice_Horizontal"
			if _class_id == "dwarf":
				anim_name = "2H_Melee_Attack_Slice" if _swing_flip \
					else "2H_Melee_Attack_Chop"
			elif _class_id == "mage":
				anim_name = "Spellcast_Shoot"
			speed_scale = 1.9
	if anim_name == "" or not _ap.has_animation(anim_name):
		return
	_current = anim_name
	_ap.play(anim_name, 0.08, speed_scale)
	_action_until = _now() + _ap.get_animation(anim_name).length \
		/ speed_scale * 0.92


func set_locomotion(speed: float, grounded: bool,
		overrides: Dictionary) -> void:
	if _ap == null or _dead:
		return
	# Melee swing: arm_r override rising edge = attack start.
	var arm_r := float(overrides.get("arm_r_weight", 0.0))
	if arm_r > 0.55 and _prev_arm_r <= 0.55 \
			and float(overrides.get("seated", 0.0)) < 0.5:
		play_action("melee")
	_prev_arm_r = arm_r
	if _now() < _action_until:
		return
	if float(overrides.get("seated", 0.0)) > 0.5:
		_play("Sit_Floor_Idle", 1.0)
	elif not grounded:
		_play("Jump_Idle", 1.0)
	elif bool(overrides.get("aiming", false)):
		_play("1H_Ranged_Aiming" if _class_id == "elf"
			else "Spellcasting", 1.0)
	elif bool(overrides.get("blocking", false)):
		_play("Blocking", 1.0)
	elif speed < 0.25:
		_play("Idle", 1.0)
	elif speed < 4.3:
		_play("Walking_A", clampf(speed / 2.1, 0.7, 1.9))
	else:
		_play("Running_A", clampf(speed / 5.2, 0.8, 1.7))
