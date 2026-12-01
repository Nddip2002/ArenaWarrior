extends CharacterBody3D

signal stats_changed(score: int, hits: int, shots: int, last_points: int, was_bullseye: bool)
signal shot_feedback(did_hit: bool, was_bullseye: bool)
signal mouse_capture_changed(is_captured: bool)

const SPEED := 7.0
const ACCELERATION := 45.0
const DECELERATION := 38.0
const JUMP_VELOCITY := 5.5
const MOUSE_SENSITIVITY := 0.0022
const FIRE_COOLDOWN := 0.14

var score := 0
var hits := 0
var shots := 0
var fire_timer := 0.0
var gun_rest_position := Vector3.ZERO
var gun_rest_rotation := Vector3.ZERO
var recoil_tween: Tween

@onready var camera: Camera3D = $Camera3D
@onready var raycast: RayCast3D = $Camera3D/RayCast3D
@onready var gun: Node3D = $Camera3D/Gun
@onready var body_mesh: MeshInstance3D = $MeshInstance3D


func _ready() -> void:
	if body_mesh:
		body_mesh.visible = false
	gun_rest_position = gun.position
	gun_rest_rotation = gun.rotation
	_set_mouse_captured(true)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_set_mouse_captured(false)
		return

	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_set_mouse_captured(true)
			get_viewport().set_input_as_handled()
		return

	if event is InputEventMouseMotion:
		rotate_y(-event.relative.x * MOUSE_SENSITIVITY)
		camera.rotate_x(-event.relative.y * MOUSE_SENSITIVITY)
		camera.rotation.x = clampf(camera.rotation.x, -deg_to_rad(88.0), deg_to_rad(88.0))

	if event.is_action_pressed("reset_stats"):
		reset_stats()


func _physics_process(delta: float) -> void:
	if fire_timer > 0.0:
		fire_timer -= delta

	if not is_on_floor():
		velocity += get_gravity() * delta

	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		if (Input.is_action_just_pressed("jump") or Input.is_action_just_pressed("ui_accept")) and is_on_floor():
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

	move_and_slide()


func _shoot() -> void:
	fire_timer = FIRE_COOLDOWN
	shots += 1
	_play_recoil()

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
	if recoil_tween and recoil_tween.is_running():
		recoil_tween.kill()

	gun.position = gun_rest_position + Vector3(0.0, 0.018, 0.075)
	gun.rotation = gun_rest_rotation + Vector3(0.14, 0.0, 0.0)

	recoil_tween = create_tween().set_parallel(true)
	recoil_tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	recoil_tween.tween_property(gun, "position", gun_rest_position, 0.12)
	recoil_tween.tween_property(gun, "rotation", gun_rest_rotation, 0.12)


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
