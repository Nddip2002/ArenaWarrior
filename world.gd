extends Node3D

const TARGET_SCENE := preload("res://target.tscn")

const ACTIVE_TARGET_COUNT := 6
const MIN_SPAWN_RADIUS := 8.0
const MAX_SPAWN_RADIUS := 16.5
const MIN_SPAWN_HEIGHT := 1.4
const MAX_SPAWN_HEIGHT := 4.2
const MIN_TARGET_SPACING := 4.2
const RESPAWN_DELAY := 0.35
const MOVING_TARGET_CHANCE := 0.45

const COLOR_CROSSHAIR_IDLE := Color(0.95, 0.98, 1.0, 0.9)
const COLOR_CROSSHAIR_HIT := Color(0.3, 1.0, 0.5, 1.0)
const COLOR_CROSSHAIR_BULLSEYE := Color(1.0, 0.84, 0.15, 1.0)

var crosshair_tween: Tween
var popup_tween: Tween

@onready var player: CharacterBody3D = $Player
@onready var targets_container: Node3D = $Targets
@onready var score_label: Label = $HUD/StatsPanel/Margin/VBox/ScoreLabel
@onready var hits_label: Label = $HUD/StatsPanel/Margin/VBox/HitsLabel
@onready var accuracy_label: Label = $HUD/StatsPanel/Margin/VBox/AccuracyLabel
@onready var bullseye_count_label: Label = $HUD/StatsPanel/Margin/VBox/BullseyeLabel
@onready var crosshair_root: Control = $HUD/CrosshairCenter/CrosshairRoot
@onready var hit_popup_label: Label = $HUD/HitPopupLabel
@onready var pause_prompt: Label = $HUD/PausePrompt

var bullseye_total := 0


func _ready() -> void:
	randomize()
	player.stats_changed.connect(_on_player_stats_changed)
	player.shot_feedback.connect(_on_player_shot_feedback)
	player.mouse_capture_changed.connect(_on_mouse_capture_changed)

	_set_crosshair_color(COLOR_CROSSHAIR_IDLE)
	hit_popup_label.modulate.a = 0.0
	pause_prompt.visible = false

	for i in range(ACTIVE_TARGET_COUNT):
		_spawn_target()


func _spawn_target() -> void:
	if not is_inside_tree():
		return

	var target := TARGET_SCENE.instantiate()
	var spawn_pos := _pick_spawn_position()
	var should_move := randf() < MOVING_TARGET_CHANCE
	var look_point := Vector3(player.global_position.x, 1.65, player.global_position.z)

	target.position = spawn_pos
	target.setup(spawn_pos, look_point, should_move)
	targets_container.add_child(target)
	target.target_destroyed.connect(_on_target_destroyed)


func _pick_spawn_position() -> Vector3:
	var center := Vector3.ZERO
	var candidate := Vector3(0.0, 2.0, -12.0)

	for attempt in range(24):
		var angle := randf() * TAU
		var radius := randf_range(MIN_SPAWN_RADIUS, MAX_SPAWN_RADIUS)
		var height := randf_range(MIN_SPAWN_HEIGHT, MAX_SPAWN_HEIGHT)
		candidate = center + Vector3(cos(angle) * radius, height, sin(angle) * radius)

		# Avoid spawning right on top of the player if they walked near the ring
		if candidate.distance_to(player.global_position) < 5.5:
			continue

		var too_close := false
		for existing in targets_container.get_children():
			if existing is Node3D and existing.global_position.distance_to(candidate) < MIN_TARGET_SPACING:
				too_close = true
				break

		if not too_close:
			return candidate

	return candidate


func _on_target_destroyed() -> void:
	if not is_inside_tree():
		return
	await get_tree().create_timer(RESPAWN_DELAY).timeout
	if is_inside_tree():
		_spawn_target()


func _on_player_stats_changed(score: int, hits: int, shots: int, last_points: int, was_bullseye: bool) -> void:
	if shots == 0 and hits == 0 and score == 0:
		bullseye_total = 0
	elif was_bullseye and last_points > 0:
		bullseye_total += 1

	score_label.text = "SCORE: %d" % score
	hits_label.text = "HITS: %d / %d" % [hits, shots]
	var accuracy := (float(hits) / float(shots) * 100.0) if shots > 0 else 0.0
	accuracy_label.text = "ACCURACY: %.0f%%" % accuracy
	bullseye_count_label.text = "BULLSEYES: %d" % bullseye_total

	if last_points > 0:
		_show_hit_popup(last_points, was_bullseye)


func _on_player_shot_feedback(did_hit: bool, was_bullseye: bool) -> void:
	if crosshair_tween and crosshair_tween.is_running():
		crosshair_tween.kill()

	if did_hit:
		var flash_col := COLOR_CROSSHAIR_BULLSEYE if was_bullseye else COLOR_CROSSHAIR_HIT
		_set_crosshair_color(flash_col)
		crosshair_root.scale = Vector2(1.45, 1.45) if was_bullseye else Vector2(1.25, 1.25)
	else:
		crosshair_root.scale = Vector2(1.1, 1.1)

	crosshair_tween = create_tween().set_parallel(true)
	crosshair_tween.tween_property(crosshair_root, "scale", Vector2.ONE, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	crosshair_tween.tween_method(_set_crosshair_color, crosshair_root.get_meta("current_color", COLOR_CROSSHAIR_IDLE), COLOR_CROSSHAIR_IDLE, 0.18)


func _show_hit_popup(points: int, was_bullseye: bool) -> void:
	if popup_tween and popup_tween.is_running():
		popup_tween.kill()

	if was_bullseye:
		hit_popup_label.text = "+%d  BULLSEYE!" % points
		hit_popup_label.modulate = COLOR_CROSSHAIR_BULLSEYE
	else:
		hit_popup_label.text = "+%d" % points
		hit_popup_label.modulate = COLOR_CROSSHAIR_HIT

	popup_tween = create_tween()
	popup_tween.tween_interval(0.35)
	popup_tween.tween_property(hit_popup_label, "modulate:a", 0.0, 0.25)


func _set_crosshair_color(col: Color) -> void:
	crosshair_root.set_meta("current_color", col)
	for child in crosshair_root.get_children():
		if child is ColorRect:
			child.color = col


func _on_mouse_capture_changed(is_captured: bool) -> void:
	pause_prompt.visible = not is_captured
