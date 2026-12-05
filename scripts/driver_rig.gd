# Loaded with preload() by main3d.gd (no class_name: new global classes need an editor import to register).
extends RefCounted
## Driver animation (step A5), done in code without a skeleton.
##   * Torso sways about the pelvis: leans into the corner under lateral g, pitches forward under braking.
##   * Head turns into the corner (looks where the kart is going), tilts a little with the body, and stays level-ish.
##   * Each arm is two rigid pieces (Arm_x_Upper pivots at the shoulder, Arm_x_Fore at the elbow) posed with
##     two-bone IK so the gloves stay on the steering-wheel rim as the wheel turns.
## Needs the Joint_* markers and Arm_* parts exported by tools/blender/build_driver.py; if any is missing
## setup() returns false and the driver is simply left static.
## Frame: the kart model's own (X forward, Y up, Z right). The pivot rotations below use that frame.

const FOLLOW := 9.0              # 1/s: how quickly the body follows the forces
const TORSO_ROLL_K := 0.0020     # rad per m/s^2 of lateral acceleration (leans INTO the corner)
const MAX_TORSO_ROLL := 0.09     # rad, about 5 deg
const TORSO_PITCH_K := 0.0040    # rad per m/s^2 of braking (forward) / acceleration (back)
const MAX_TORSO_PITCH := 0.08
const HEAD_YAW_K := 0.9          # head yaw per rad of road-wheel steer
const MAX_HEAD_YAW := 0.40
const HEAD_ROLL_K := 0.0010      # extra head tilt into the corner on top of the torso
const MAX_HEAD_ROLL := 0.10
const HEAD_PITCH_COUNTER := 0.7  # the head resists pitching with the torso
const TUCK_PITCH := 0.22         # rad of extra forward lean at full tuck (simple hook: kart.tuck 0..1; the driver-model rebuild can replace this)

var ok := false
var _pelvis_pivot := Node3D.new()
var _neck_pivot := Node3D.new()
var _pelvis_pos := Vector3.ZERO
var _neck_pos := Vector3.ZERO
var _arms: Array[Dictionary] = []
var _roll := 0.0
var _pitch := 0.0
var _yaw := 0.0
var _head_roll := 0.0


func setup(model: Node3D, wheel: Node3D) -> bool:
	var torso := model.find_child("Driver_Torso", true, false) as Node3D
	var helmet := model.find_child("Helmet", true, false) as Node3D
	var jp := model.find_child("Joint_Pelvis", true, false) as Node3D
	var jn := model.find_child("Joint_Neck", true, false) as Node3D
	if torso == null or helmet == null or jp == null or jn == null or wheel == null:
		return false
	var found: Array[Dictionary] = []
	for side in ["L", "R"]:
		var up := model.find_child("Arm_%s_Upper" % side, true, false) as Node3D
		var fo := model.find_child("Arm_%s_Fore" % side, true, false) as Node3D
		var js := model.find_child("Joint_Shoulder_%s" % side, true, false) as Node3D
		var je := model.find_child("Joint_Elbow_%s" % side, true, false) as Node3D
		var jh := model.find_child("Joint_Hand_%s" % side, true, false) as Node3D
		if up == null or fo == null or js == null or je == null or jh == null:
			return false
		var s0 := js.position
		var e0 := je.position
		var h0 := jh.position
		var axis := (h0 - s0).normalized()
		var pole := (e0 - s0) - axis * (e0 - s0).dot(axis)   # which way the elbow bends, from the rest pose
		found.append({
			"up": up, "fo": fo, "s0": s0, "e0": e0, "h0": h0,
			"l1": (e0 - s0).length(), "l2": (h0 - e0).length(),
			"pole": pole.normalized(),
			"hand_local": wheel.transform.affine_inverse() * h0,   # grip point in the wheel's own space
		})
	_pelvis_pos = jp.position
	_neck_pos = jn.position
	# Torso and helmet move under pivots (children keep their own transforms, so the pose starts unchanged).
	var parent := torso.get_parent()
	_pelvis_pivot.name = "DriverPelvisPivot"
	_neck_pivot.name = "DriverNeckPivot"
	parent.add_child(_pelvis_pivot)
	_pelvis_pivot.add_child(_neck_pivot)
	var tt := torso.transform
	torso.get_parent().remove_child(torso)
	_pelvis_pivot.add_child(torso)
	torso.transform = tt
	var ht := helmet.transform
	helmet.get_parent().remove_child(helmet)
	_neck_pivot.add_child(helmet)
	helmet.transform = ht
	_arms = found
	ok = true
	return true


## Call once per frame after the steering wheel's transform has been set for this frame.
func update(delta: float, kart: KartPhysics, wheel: Node3D) -> void:
	if not ok:
		return
	var k := 1.0 - exp(-FOLLOW * delta) if delta > 0.0 else 1.0
	var a_lat := kart.yaw_rate * kart.speed
	_roll = lerpf(_roll, clampf(a_lat * TORSO_ROLL_K, -MAX_TORSO_ROLL, MAX_TORSO_ROLL), k)
	_pitch = lerpf(_pitch, clampf(kart.ax_body * TORSO_PITCH_K, -MAX_TORSO_PITCH, MAX_TORSO_PITCH) + kart.tuck * TUCK_PITCH, k)
	_yaw = lerpf(_yaw, clampf(-kart.steer * HEAD_YAW_K, -MAX_HEAD_YAW, MAX_HEAD_YAW), k)
	_head_roll = lerpf(_head_roll, clampf(a_lat * HEAD_ROLL_K, -MAX_HEAD_ROLL, MAX_HEAD_ROLL), k)
	var fwd := Vector3(1.0, 0.0, 0.0)     # roll axis (model forward)
	var side := Vector3(0.0, 0.0, 1.0)    # pitch axis (model right)
	var rt := Basis(fwd, _roll) * Basis(side, _pitch)
	_pelvis_pivot.transform = Transform3D(rt, _pelvis_pos - rt * _pelvis_pos)
	var rh := Basis(Vector3.UP, _yaw) * Basis(fwd, _head_roll) * Basis(side, -_pitch * HEAD_PITCH_COUNTER)
	_neck_pivot.transform = Transform3D(rh, _neck_pos - rh * _neck_pos + Vector3(0.05, -0.07, 0.0) * kart.tuck)   # head dips forward and down in a tuck
	for a in _arms:
		_pose_arm(a, wheel)


func _pose_arm(a: Dictionary, wheel: Node3D) -> void:
	var l1: float = a["l1"]
	var l2: float = a["l2"]
	var s: Vector3 = _pelvis_pivot.transform * (a["s0"] as Vector3)        # shoulder rides on the torso
	var h: Vector3 = wheel.transform * (a["hand_local"] as Vector3)        # grip point on the turning wheel
	var d := h - s
	var dist := clampf(d.length(), absf(l1 - l2) + 0.002, l1 + l2 - 0.002)
	var dir := d.normalized()
	var along := (l1 * l1 - l2 * l2 + dist * dist) / (2.0 * dist)
	var height := sqrt(maxf(l1 * l1 - along * along, 0.0))
	var pole: Vector3 = _pelvis_pivot.transform.basis * (a["pole"] as Vector3)
	pole = (pole - dir * pole.dot(dir)).normalized()
	var e := s + dir * along + pole * height
	var hand := s + dir * dist
	var up_node: Node3D = a["up"]
	var fo_node: Node3D = a["fo"]
	var s0: Vector3 = a["s0"]
	var e0: Vector3 = a["e0"]
	var h0: Vector3 = a["h0"]
	up_node.transform = Transform3D(_aim(e0 - s0, e - s), s)
	fo_node.transform = Transform3D(_aim(h0 - e0, hand - e), e)


## Rotation that turns the rest direction into the current one (shortest arc).
func _aim(rest: Vector3, now: Vector3) -> Basis:
	return Basis(Quaternion(rest.normalized(), now.normalized()))
