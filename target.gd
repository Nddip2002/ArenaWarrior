extends AnimatableBody3D

signal target_hit(points: int, is_bullseye: bool, world_pos: Vector3)
signal target_destroyed

const OUTER_POINTS := 100
const BULLSEYE_POINTS := 250
const BULLSEYE_RADIUS := 0.22

var base_position := Vector3.ZERO
var look_anchor := Vector3(0.0, 1.6, 0.0)
var is_moving := false
var move_speed := 1.8
var move_amplitude := 1.2
var bob_amplitude := 0.35
var time_elapsed := 0.0
var is_destroyed := false
var move_axis := Vector3.RIGHT

@onready var collision_shape: CollisionShape3D = $CollisionShape3D
@onready var visuals: Node3D = $Visuals


func _ready() -> void:
	sync_to_physics = false
	if base_position == Vector3.ZERO:
		base_position = global_position
	_orient_to_center()
	move_axis = global_transform.basis.x.normalized()

	# Smooth pop-in animation when spawning
	visuals.scale = Vector3.ZERO
	var tween := create_tween()
	tween.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(visuals, "scale", Vector3.ONE, 0.2)


func setup(spawn_pos: Vector3, center_target: Vector3, moving: bool, speed_scale: float = 1.0) -> void:
	base_position = spawn_pos
	look_anchor = center_target
	is_moving = moving
	move_speed = randf_range(1.3, 2.2) * speed_scale
	move_amplitude = randf_range(0.9, 1.8)
	bob_amplitude = randf_range(0.2, 0.5)
	time_elapsed = randf() * TAU
	if is_inside_tree():
		global_position = base_position
		_orient_to_center()
		move_axis = global_transform.basis.x.normalized()


func _physics_process(delta: float) -> void:
	if is_destroyed or not is_moving:
		return

	time_elapsed += delta * move_speed
	var horizontal_offset := move_axis * sin(time_elapsed) * move_amplitude
	var vertical_offset := Vector3.UP * cos(time_elapsed * 1.3) * bob_amplitude
	global_position = base_position + horizontal_offset + vertical_offset
	_orient_to_center()


func hit(hit_point: Vector3) -> Dictionary:
	if is_destroyed:
		return {"points": 0, "bullseye": false}

	is_destroyed = true
	collision_shape.set_deferred("disabled", true)

	var local_hit := to_local(hit_point)
	var radial_distance := Vector2(local_hit.x, local_hit.y).length()
	var bullseye := radial_distance <= BULLSEYE_RADIUS
	var points := BULLSEYE_POINTS if bullseye else OUTER_POINTS

	target_hit.emit(points, bullseye, global_position)

	var tween := create_tween()
	tween.tween_property(visuals, "scale", Vector3.ONE * 1.22, 0.05)
	tween.tween_property(visuals, "scale", Vector3.ZERO, 0.11).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tween.tween_callback(_finish_destroy)

	return {"points": points, "bullseye": bullseye}


func _finish_destroy() -> void:
	target_destroyed.emit()
	queue_free()


func _orient_to_center() -> void:
	var dir := look_anchor - global_position
	if Vector2(dir.x, dir.z).length_squared() > 0.001:
		look_at(look_anchor, Vector3.UP)
