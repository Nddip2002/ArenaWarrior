extends CharacterBody3D

signal stats_changed(score: int, hits: int, shots: int, last_points: int, was_bullseye: bool)
signal shot_feedback(did_hit: bool, was_bullseye: bool)
signal mouse_capture_changed(is_captured: bool)
signal view_mode_changed(is_third_person: bool)

const SPEED := 7.0
const ACCELERATION := 45.0
const DECELERATION := 38.0
const JUMP_VELOCITY := 5.5
const MOUSE_SENSITIVITY := 0.0022
const FIRE_COOLDOWN := 0.14

const TPS_SPRING_LENGTH := 2.65
const TPS_SHOULDER_OFFSET := Vector3(0.46, 0.18, 0.0)
const CAMERA_BLEND_SPEED := 12.0

# Rest limb offsets in Male.glb local space (+X forward, +Y up, +Z right, -Z left)
const L_SHOULDER_REST := Vector3(-0.025, 0.53, -0.24)
const L_UPPER_ARM_REST := Vector3(-0.003, -0.12, -0.41)
const L_FOREARM_REST := Vector3(0.018, -0.23, -0.42)

const R_SHOULDER_REST := Vector3(-0.025, 0.53, 0.24)
const R_UPPER_ARM_REST := Vector3(-0.003, -0.12, 0.41)
const R_FOREARM_REST := Vector3(0.018, -0.23, 0.42)

# Grip & muzzle points in Gun / tps_gun local space (-Z barrel forward, +Y sights up)
const GRIP_RIGHT_LOCAL := Vector3(0.0, -0.018, 0.015)
const GRIP_LEFT_LOCAL := Vector3(-0.01, 0.052, -0.225)
const MUZZLE_LOCAL := Vector3(0.0, 0.082, -0.46)

enum {
	BONE_HIPS = 0,
	BONE_SPINE = 1,
	BONE_HEAD = 2,
	BONE_LEFT_UPPER_ARM = 3,
	BONE_LEFT_FOREARM = 4,
	BONE_RIGHT_UPPER_ARM = 5,
	BONE_RIGHT_FOREARM = 6,
	BONE_LEFT_UPPER_LEG = 7,
	BONE_LEFT_LOWER_LEG = 8,
	BONE_RIGHT_UPPER_LEG = 9,
	BONE_RIGHT_LOWER_LEG = 10,
}

var score := 0
var hits := 0
var shots := 0
var fire_timer := 0.0
var is_third_person := false

var gun_rest_position := Vector3.ZERO
var gun_rest_rotation := Vector3.ZERO
var recoil_tween: Tween
var tps_recoil_kick := 0.0

var walk_phase := 0.0
var move_blend := 0.0
var air_blend := 0.0
var land_squash := 0.0
var was_on_floor := true

var male_mesh: MeshInstance3D
var skeleton: Skeleton3D
var tps_gun: Node3D

@onready var character_pivot: Node3D = $CharacterPivot
@onready var male_model: Node3D = $CharacterPivot/MaleModel
@onready var head_pivot: Node3D = $HeadPivot
@onready var spring_arm: SpringArm3D = $HeadPivot/SpringArm3D
@onready var camera: Camera3D = $HeadPivot/SpringArm3D/Camera3D
@onready var raycast: RayCast3D = $HeadPivot/SpringArm3D/Camera3D/RayCast3D
@onready var gun: Node3D = $HeadPivot/SpringArm3D/Camera3D/Gun


func _ready() -> void:
	spring_arm.add_excluded_object(get_rid())
	raycast.add_exception(self)

	gun_rest_position = gun.position
	gun_rest_rotation = gun.rotation

	_setup_fps_viewmodel()
	_setup_character_rig()
	_apply_view_visibility(true)
	_set_mouse_captured(true)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_set_mouse_captured(false)
		return

	if event.is_action_pressed("toggle_view"):
		toggle_view_mode()
		return

	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_set_mouse_captured(true)
			get_viewport().set_input_as_handled()
		return

	if event is InputEventMouseMotion:
		rotate_y(-event.relative.x * MOUSE_SENSITIVITY)
		head_pivot.rotate_x(-event.relative.y * MOUSE_SENSITIVITY)
		var max_pitch := deg_to_rad(72.0) if is_third_person else deg_to_rad(86.0)
		head_pivot.rotation.x = clampf(head_pivot.rotation.x, -max_pitch, max_pitch)

	if event.is_action_pressed("reset_stats"):
		reset_stats()


func _physics_process(delta: float) -> void:
	if fire_timer > 0.0:
		fire_timer -= delta

	var on_floor_now := is_on_floor()
	if not on_floor_now:
		velocity += get_gravity() * delta

	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		if (Input.is_action_just_pressed("jump") or Input.is_action_just_pressed("ui_accept")) and on_floor_now:
			velocity.y = JUMP_VELOCITY

		if Input.is_action_just_pressed("shoot") and fire_timer <= 0.0:
			_shoot()

		var input_dir := Input.get_vector("move_left", "move_right", "move_forward", "move_backward")
		var direction := (transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)).normalized()
		if direction:
			velocity.x = move_toward(velocity.x, direction.x * SPEED, ACCELERATION * delta)
			velocity.z = move_toward(velocity.z, direction.z * SPEED, ACCELERATION * delta)
		else:
			velocity.x = move_toward(velocity.x, 0.0, DECELERATION * delta)
			velocity.z = move_toward(velocity.z, 0.0, DECELERATION * delta)
	else:
		velocity.x = move_toward(velocity.x, 0.0, DECELERATION * delta)
		velocity.z = move_toward(velocity.z, 0.0, DECELERATION * delta)

	var pre_land_vel_y := velocity.y
	move_and_slide()

	var landed_now := is_on_floor()
	if landed_now and not was_on_floor and pre_land_vel_y < -2.0:
		land_squash = clampf(-pre_land_vel_y / 12.0, 0.08, 0.24)
	was_on_floor = landed_now

	_update_camera_rig(delta)
	_update_character_animation(delta)


func toggle_view_mode() -> void:
	is_third_person = not is_third_person
	var max_pitch := deg_to_rad(72.0) if is_third_person else deg_to_rad(86.0)
	head_pivot.rotation.x = clampf(head_pivot.rotation.x, -max_pitch, max_pitch)
	_apply_view_visibility(false)
	view_mode_changed.emit(is_third_person)


func _update_camera_rig(delta: float) -> void:
	var target_len := TPS_SPRING_LENGTH if is_third_person else 0.0
	var target_offset := TPS_SHOULDER_OFFSET if is_third_person else Vector3.ZERO
	var t := 1.0 - exp(-CAMERA_BLEND_SPEED * delta)

	spring_arm.spring_length = lerpf(spring_arm.spring_length, target_len, t)
	spring_arm.position = spring_arm.position.lerp(target_offset, t)
	_apply_view_visibility(false)


func _apply_view_visibility(force_snap: bool) -> void:
	if force_snap:
		spring_arm.spring_length = TPS_SPRING_LENGTH if is_third_person else 0.0
		spring_arm.position = TPS_SHOULDER_OFFSET if is_third_person else Vector3.ZERO

	var show_body := is_third_person or spring_arm.spring_length > 0.45
	if male_mesh:
		male_mesh.cast_shadow = (
			GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			if show_body
			else GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		)
	if tps_gun:
		_set_meshes_shadow_mode(
			tps_gun,
			GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			if show_body
			else GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		)
	if gun:
		gun.visible = not show_body


func _setup_fps_viewmodel() -> void:
	var fps_thompson := gun.get_node_or_null("ThompsonModel")
	if fps_thompson:
		_set_meshes_shadow_mode(fps_thompson, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)

	var hands := gun.get_node_or_null("FirstPersonHands")
	if hands == null:
		return

	# Align FPS right & left forearms seamlessly from Thompson grips back toward shoulders
	var r_wrist := GRIP_RIGHT_LOCAL + Vector3(0.005, -0.015, 0.02)
	var r_elbow := Vector3(0.14, -0.15, 0.30)
	_align_limb_segment(hands.get_node_or_null("RightForearm"), r_wrist, r_elbow)
	_align_limb_segment(hands.get_node_or_null("RightCuff"), r_wrist.lerp(r_elbow, 0.52), r_elbow)

	var l_wrist := GRIP_LEFT_LOCAL + Vector3(-0.015, -0.01, 0.015)
	var l_elbow := Vector3(-0.28, -0.17, 0.10)
	_align_limb_segment(hands.get_node_or_null("LeftForearm"), l_wrist, l_elbow)
	_align_limb_segment(hands.get_node_or_null("LeftCuff"), l_wrist.lerp(l_elbow, 0.52), l_elbow)


func _align_limb_segment(seg: Node3D, p_from: Vector3, p_to: Vector3) -> void:
	if seg == null:
		return
	var dir := p_to - p_from
	var axis_y := dir.normalized()
	var axis_x := axis_y.cross(Vector3.UP).normalized()
	if axis_x.length_squared() < 0.001:
		axis_x = Vector3.RIGHT
	var axis_z := axis_x.cross(axis_y).normalized()
	seg.transform = Transform3D(Basis(axis_x, axis_y, axis_z), (p_from + p_to) * 0.5)


func _setup_character_rig() -> void:
	male_mesh = _find_first_mesh_instance(male_model)
	if male_mesh == null or male_mesh.mesh == null:
		return

	skeleton = Skeleton3D.new()
	skeleton.name = "ProceduralSkeleton"

	_add_bone("Hips", -1, Vector3(0.0, 1.05, 0.0))
	_add_bone("Spine", BONE_HIPS, Vector3(0.0, 0.30, 0.0))
	_add_bone("Head", BONE_SPINE, Vector3(0.0, 0.68, 0.0))
	_add_bone("LeftUpperArm", BONE_SPINE, L_SHOULDER_REST)
	_add_bone("LeftForearm", BONE_LEFT_UPPER_ARM, L_UPPER_ARM_REST)
	_add_bone("RightUpperArm", BONE_SPINE, R_SHOULDER_REST)
	_add_bone("RightForearm", BONE_RIGHT_UPPER_ARM, R_UPPER_ARM_REST)
	_add_bone("LeftUpperLeg", BONE_HIPS, Vector3(0.0, -0.05, -0.14))
	_add_bone("LeftLowerLeg", BONE_LEFT_UPPER_LEG, Vector3(0.0, -0.46, 0.0))
	_add_bone("RightUpperLeg", BONE_HIPS, Vector3(0.0, -0.05, 0.14))
	_add_bone("RightLowerLeg", BONE_RIGHT_UPPER_LEG, Vector3(0.0, -0.46, 0.0))

	var skinned_mesh := _build_skinned_mesh(male_mesh.mesh)
	var mesh_parent := male_mesh.get_parent()
	var mesh_local_xform := male_mesh.transform
	mesh_parent.add_child(skeleton)
	skeleton.transform = mesh_local_xform

	mesh_parent.remove_child(male_mesh)
	skeleton.add_child(male_mesh)
	male_mesh.transform = Transform3D.IDENTITY
	male_mesh.mesh = skinned_mesh
	male_mesh.skeleton = NodePath("..")
	male_mesh.skin = skeleton.create_skin_from_rest_transforms()
	male_mesh.custom_aabb = AABB(Vector3(-1.6, -0.4, -1.6), Vector3(3.2, 3.4, 3.2))

	_setup_tps_gun()
	_update_character_animation(0.0)


func _add_bone(bone_name: String, parent_idx: int, rest_origin: Vector3) -> void:
	var idx := skeleton.add_bone(bone_name)
	if parent_idx >= 0:
		skeleton.set_bone_parent(idx, parent_idx)
	skeleton.set_bone_rest(idx, Transform3D(Basis.IDENTITY, rest_origin))
	skeleton.set_bone_pose_position(idx, rest_origin)
	skeleton.set_bone_pose_rotation(idx, Quaternion.IDENTITY)


func _build_skinned_mesh(src_mesh: Mesh) -> ArrayMesh:
	var out_mesh := ArrayMesh.new()
	var surf_count := src_mesh.get_surface_count()

	for s in range(surf_count):
		var st := SurfaceTool.new()
		st.create_from(src_mesh, s)
		var arrays := st.commit_to_arrays()
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var vcount := verts.size()

		var bones := PackedInt32Array()
		var weights := PackedFloat32Array()
		bones.resize(vcount * 4)
		weights.resize(vcount * 4)

		for i in range(vcount):
			var v := verts[i]
			var abs_z := absf(v.z)
			var w_head := _smoothstep(1.98, 2.10, v.y) * (1.0 - _smoothstep(0.20, 0.28, abs_z))
			var arm_t := _smoothstep(0.22, 0.34, abs_z) * _smoothstep(1.30, 1.44, v.y)
			var forearm_t := _smoothstep(0.57, 0.73, abs_z)

			var l_arm := arm_t if v.z < 0.0 else 0.0
			var r_arm := arm_t if v.z >= 0.0 else 0.0

			var rem := maxf(0.0, 1.0 - w_head - l_arm - r_arm)
			var leg_t := 1.0 - _smoothstep(0.92, 1.08, v.y)
			var body_rem := rem * (1.0 - leg_t)
			var leg_rem := rem * leg_t

			var spine_t := _smoothstep(1.12, 1.38, v.y)
			var w_spine := body_rem * spine_t
			var w_hips := body_rem * (1.0 - spine_t)

			var right_side := _smoothstep(-0.04, 0.04, v.z)
			var lower_leg_t := 1.0 - _smoothstep(0.46, 0.62, v.y)

			var l_leg := leg_rem * (1.0 - right_side)
			var r_leg := leg_rem * right_side

			var cand_bones := [
				BONE_HIPS,
				BONE_SPINE,
				BONE_HEAD,
				BONE_LEFT_UPPER_ARM,
				BONE_LEFT_FOREARM,
				BONE_RIGHT_UPPER_ARM,
				BONE_RIGHT_FOREARM,
				BONE_LEFT_UPPER_LEG,
				BONE_LEFT_LOWER_LEG,
				BONE_RIGHT_UPPER_LEG,
				BONE_RIGHT_LOWER_LEG,
			]
			var cand_weights := [
				w_hips,
				w_spine,
				w_head,
				l_arm * (1.0 - forearm_t),
				l_arm * forearm_t,
				r_arm * (1.0 - forearm_t),
				r_arm * forearm_t,
				l_leg * (1.0 - lower_leg_t),
				l_leg * lower_leg_t,
				r_leg * (1.0 - lower_leg_t),
				r_leg * lower_leg_t,
			]

			var top_b := [0, 0, 0, 0]
			var top_w := [0.0, 0.0, 0.0, 0.0]
			for c in range(cand_bones.size()):
				var cw: float = cand_weights[c]
				if cw <= 0.0001:
					continue
				for slot in range(4):
					if cw > top_w[slot]:
						for shift in range(3, slot, -1):
							top_w[shift] = top_w[shift - 1]
							top_b[shift] = top_b[shift - 1]
						top_w[slot] = cw
						top_b[slot] = cand_bones[c]
						break

			var w_sum: float = top_w[0] + top_w[1] + top_w[2] + top_w[3]
			if w_sum <= 0.0001:
				top_b[0] = BONE_HIPS
				top_w[0] = 1.0
				w_sum = 1.0

			var base := i * 4
			for slot in range(4):
				bones[base + slot] = top_b[slot]
				weights[base + slot] = top_w[slot] / w_sum

		arrays[Mesh.ARRAY_BONES] = bones
		arrays[Mesh.ARRAY_WEIGHTS] = weights
		out_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var mat := src_mesh.surface_get_material(s)
		if mat:
			out_mesh.surface_set_material(s, mat)

	return out_mesh


func _setup_tps_gun() -> void:
	var spine_mount := BoneAttachment3D.new()
	spine_mount.name = "SpineWeaponMount"
	spine_mount.bone_idx = BONE_SPINE
	skeleton.add_child(spine_mount)

	tps_gun = Node3D.new()
	tps_gun.name = "ThirdPersonThompson"
	spine_mount.add_child(tps_gun)

	var fps_thompson := gun.get_node_or_null("ThompsonModel")
	if fps_thompson:
		var tps_model := fps_thompson.duplicate()
		tps_gun.add_child(tps_model)
		_set_meshes_shadow_mode(tps_model, GeometryInstance3D.SHADOW_CASTING_SETTING_ON)


func _update_character_animation(delta: float) -> void:
	var horiz_vel := Vector2(velocity.x, velocity.z)
	var speed_ratio := clampf(horiz_vel.length() / SPEED, 0.0, 1.0)

	move_blend = move_toward(move_blend, speed_ratio, delta * 8.0)
	air_blend = move_toward(air_blend, 0.0 if is_on_floor() else 1.0, delta * 9.0)
	land_squash = move_toward(land_squash, 0.0, delta * 2.2)
	tps_recoil_kick = move_toward(tps_recoil_kick, 0.0, delta * 7.5)

	if move_blend > 0.02 and is_on_floor():
		walk_phase = fposmod(walk_phase + delta * (4.0 + 7.5 * move_blend), TAU)
	else:
		walk_phase = fposmod(walk_phase + delta * 1.8, TAU)

	# Subtle FPS viewmodel walk bob when grounded
	if gun and gun.visible and (recoil_tween == null or not recoil_tween.is_running()):
		var bob_x := sin(walk_phase) * 0.011 * move_blend * (1.0 - air_blend)
		var bob_y := absf(cos(walk_phase)) * -0.011 * move_blend * (1.0 - air_blend)
		gun.position = gun.position.lerp(gun_rest_position + Vector3(bob_x, bob_y, 0.0), 1.0 - exp(-14.0 * delta))

	if skeleton == null:
		return

	var ground_factor := 1.0 - air_blend
	var stride := sin(walk_phase) * 0.62 * move_blend * ground_factor
	var l_knee_walk := -maxf(0.0, -cos(walk_phase)) * 0.78 * move_blend * ground_factor
	var r_knee_walk := -maxf(0.0, cos(walk_phase)) * 0.78 * move_blend * ground_factor

	var l_hip_angle := lerpf(stride, 0.36, air_blend) + land_squash * 0.45
	var r_hip_angle := lerpf(-stride, 0.22, air_blend) + land_squash * 0.45
	var l_knee_angle := lerpf(l_knee_walk, -0.62, air_blend) - land_squash * 0.85
	var r_knee_angle := lerpf(r_knee_walk, -0.48, air_blend) - land_squash * 0.85

	var bob_y := absf(cos(walk_phase)) * 0.045 * move_blend * ground_factor - land_squash * 0.16
	skeleton.set_bone_pose_position(BONE_HIPS, Vector3(0.0, 1.05 + bob_y, 0.0))

	# Local velocity lean on CharacterPivot
	var local_vel := global_transform.basis.inverse() * Vector3(velocity.x, 0.0, velocity.z)
	var target_lean_x := clampf(local_vel.z / SPEED, -1.0, 1.0) * 0.055
	var target_lean_z := clampf(-local_vel.x / SPEED, -1.0, 1.0) * 0.065
	if delta > 0.0:
		var lean_t := 1.0 - exp(-10.0 * delta)
		character_pivot.rotation.x = lerpf(character_pivot.rotation.x, target_lean_x, lean_t)
		character_pivot.rotation.z = lerpf(character_pivot.rotation.z, target_lean_z, lean_t)

	var aim_pitch := head_pivot.rotation.x
	var forward_lean := -0.07 * move_blend * ground_factor
	var spine_pitch := aim_pitch * 0.34 + forward_lean

	skeleton.set_bone_pose_rotation(
		BONE_SPINE,
		Quaternion(Vector3(0.0, 0.0, 1.0), spine_pitch)
	)
	skeleton.set_bone_pose_rotation(
		BONE_HEAD,
		Quaternion(Vector3(0.0, 0.0, 1.0), aim_pitch * 0.56)
	)

	# Position & aim Thompson in Spine local space around right shoulder pocket, then solve 2-bone IK for both arms
	if tps_gun:
		var rem_pitch := (aim_pitch - spine_pitch) + tps_recoil_kick * 0.32
		var q_gun_pitch := Quaternion(Vector3(0.0, 0.0, 1.0), rem_pitch)
		var shoulder_pivot := Vector3(0.02, 0.52, 0.14)

		var gun_fwd := (q_gun_pitch * Vector3(1.0, 0.0, -0.02)).normalized()
		var gun_up := (q_gun_pitch * Vector3.UP).normalized()
		var recoil_back := gun_fwd * (-tps_recoil_kick * 0.30)
		var gun_bob := Vector3(
			0.0,
			sin(walk_phase * 2.0) * 0.012 * move_blend * ground_factor,
			cos(walk_phase) * 0.008 * move_blend * ground_factor
		)
		var gun_origin := shoulder_pivot + (q_gun_pitch * Vector3(0.39, -0.04, 0.0)) + recoil_back + gun_bob
		# MaleModel is scaled 0.8, so 1.25 restores 1:1 world scale on the Thompson
		tps_gun.transform = Transform3D(Basis.looking_at(gun_fwd, gun_up).scaled(Vector3.ONE * 1.25), gun_origin)

		var r_grip_spine := tps_gun.transform * GRIP_RIGHT_LOCAL
		var l_grip_spine := tps_gun.transform * GRIP_LEFT_LOCAL

		var r_pole_spine := shoulder_pivot + (q_gun_pitch * Vector3(0.08, -0.38, 0.46))
		var l_pole_spine := shoulder_pivot + (q_gun_pitch * Vector3(0.16, -0.40, -0.50))

		_solve_two_bone_arm_ik(
			BONE_RIGHT_UPPER_ARM,
			BONE_RIGHT_FOREARM,
			R_SHOULDER_REST,
			R_UPPER_ARM_REST,
			R_FOREARM_REST,
			r_grip_spine,
			r_pole_spine
		)
		_solve_two_bone_arm_ik(
			BONE_LEFT_UPPER_ARM,
			BONE_LEFT_FOREARM,
			L_SHOULDER_REST,
			L_UPPER_ARM_REST,
			L_FOREARM_REST,
			l_grip_spine,
			l_pole_spine
		)

	# Legs & Knees
	skeleton.set_bone_pose_rotation(BONE_LEFT_UPPER_LEG, Quaternion(Vector3(0.0, 0.0, 1.0), l_hip_angle))
	skeleton.set_bone_pose_rotation(BONE_LEFT_LOWER_LEG, Quaternion(Vector3(0.0, 0.0, 1.0), l_knee_angle))
	skeleton.set_bone_pose_rotation(BONE_RIGHT_UPPER_LEG, Quaternion(Vector3(0.0, 0.0, 1.0), r_hip_angle))
	skeleton.set_bone_pose_rotation(BONE_RIGHT_LOWER_LEG, Quaternion(Vector3(0.0, 0.0, 1.0), r_knee_angle))


func _solve_two_bone_arm_ik(
	upper_bone: int,
	forearm_bone: int,
	shoulder_pos: Vector3,
	upper_rest: Vector3,
	forearm_rest: Vector3,
	target_pos: Vector3,
	pole_pos: Vector3
) -> void:
	var l1 := upper_rest.length()
	var l2 := forearm_rest.length()
	var to_target := target_pos - shoulder_pos
	var raw_dist := to_target.length()
	if raw_dist < 0.0001:
		return

	var dist := clampf(raw_dist, absf(l1 - l2) + 0.02, (l1 + l2) - 0.01)
	var dir := to_target / raw_dist

	var to_pole := pole_pos - shoulder_pos
	var pole_perp := to_pole - dir * to_pole.dot(dir)
	if pole_perp.length_squared() < 0.0001:
		pole_perp = Vector3(0.0, -1.0, 0.0) - dir * dir.y
	var pole_dir := pole_perp.normalized()

	var a := (l1 * l1 - l2 * l2 + dist * dist) / (2.0 * dist)
	var h := sqrt(maxf(0.0, l1 * l1 - a * a))

	var elbow_pos := shoulder_pos + dir * a + pole_dir * h
	var clamped_hand := shoulder_pos + dir * dist

	var desired_upper := (elbow_pos - shoulder_pos).normalized()
	var q_upper := Quaternion(upper_rest.normalized(), desired_upper)

	var desired_forearm_spine := (clamped_hand - elbow_pos).normalized()
	var desired_forearm_local := (q_upper.inverse() * desired_forearm_spine).normalized()
	var q_forearm := Quaternion(forearm_rest.normalized(), desired_forearm_local)

	skeleton.set_bone_pose_rotation(upper_bone, q_upper)
	skeleton.set_bone_pose_rotation(forearm_bone, q_forearm)


func _shoot() -> void:
	fire_timer = FIRE_COOLDOWN
	shots += 1
	_play_recoil()
	_spawn_muzzle_flash()

	raycast.force_raycast_update()
	if raycast.is_colliding():
		var hit_point := raycast.get_collision_point()
		var collider := raycast.get_collider()

		if collider != null and collider.has_method("hit"):
			var result: Dictionary = collider.hit(hit_point)
			var pts: int = result.get("points", 0)
			var bullseye: bool = result.get("bullseye", false)
			if pts > 0:
				hits += 1
				score += pts
				_spawn_impact_spark(hit_point, Color(1.0, 0.85, 0.2) if bullseye else Color(1.0, 0.35, 0.25), 0.14)
				shot_feedback.emit(true, bullseye)
				stats_changed.emit(score, hits, shots, pts, bullseye)
				return

		_spawn_impact_spark(hit_point, Color(0.85, 0.9, 1.0), 0.07)

	shot_feedback.emit(false, false)
	stats_changed.emit(score, hits, shots, 0, false)


func _play_recoil() -> void:
	tps_recoil_kick = 0.20

	if recoil_tween and recoil_tween.is_running():
		recoil_tween.kill()

	gun.position = gun_rest_position + Vector3(0.0, 0.015, 0.065)
	gun.rotation = gun_rest_rotation + Vector3(0.11, 0.0, 0.0)

	recoil_tween = create_tween().set_parallel(true)
	recoil_tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	recoil_tween.tween_property(gun, "position", gun_rest_position, 0.11)
	recoil_tween.tween_property(gun, "rotation", gun_rest_rotation, 0.11)


func _spawn_muzzle_flash() -> void:
	var active_gun: Node3D = tps_gun if (is_third_person and tps_gun != null) else gun
	if active_gun == null:
		return

	var flash_pos := active_gun.to_global(MUZZLE_LOCAL)
	var flash := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.045
	sphere.height = 0.09
	sphere.radial_segments = 8
	sphere.rings = 4

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.82, 0.32)
	sphere.material = mat
	flash.mesh = sphere
	flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var flash_parent: Node = get_parent() if get_parent() != null else self
	flash_parent.add_child(flash)
	flash.global_position = flash_pos

	var tween := flash.create_tween()
	tween.tween_property(flash, "scale", Vector3.ZERO, 0.055).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_callback(flash.queue_free)


func _spawn_impact_spark(world_pos: Vector3, spark_color: Color, radius: float) -> void:
	var spark := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 2.0
	sphere.radial_segments = 12
	sphere.rings = 6

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = spark_color
	sphere.material = mat
	spark.mesh = sphere

	var spark_parent: Node = get_parent() if get_parent() != null else self
	spark_parent.add_child(spark)
	spark.global_position = world_pos

	var tween := spark.create_tween()
	tween.tween_property(spark, "scale", Vector3.ZERO, 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_callback(spark.queue_free)


func reset_stats() -> void:
	score = 0
	hits = 0
	shots = 0
	stats_changed.emit(score, hits, shots, 0, false)


func _set_mouse_captured(captured: bool) -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if captured else Input.MOUSE_MODE_VISIBLE
	mouse_capture_changed.emit(captured)


func _find_first_mesh_instance(root: Node) -> MeshInstance3D:
	if root is MeshInstance3D:
		return root
	for child in root.get_children():
		var found := _find_first_mesh_instance(child)
		if found != null:
			return found
	return null


func _set_meshes_shadow_mode(root: Node, mode: GeometryInstance3D.ShadowCastingSetting) -> void:
	if root is MeshInstance3D:
		root.cast_shadow = mode
	for child in root.get_children():
		_set_meshes_shadow_mode(child, mode)


func _smoothstep(edge0: float, edge1: float, x: float) -> float:
	var t := clampf((x - edge0) / (edge1 - edge0), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)
