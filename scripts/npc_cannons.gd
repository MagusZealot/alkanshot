class_name NpcCannons
extends Node2D

## Off-screen cannons that fire at the Alkansya on independent timers. [member npc_count] drives obstacle spawner NPC scaling; display names go to [ScoreManager] for the leaderboard.

const NPC_BULLET_SCENE := preload("res://scenes/bullet_npc.tscn")
const NPC_TEXTURE: Texture2D = preload("res://assets/bullet_npc.png")
const GROUP_ALKANSHOT_MATCH_TIME := "alkanshot_match_time"
## Applied to the saved baseline rate in [method _apply_frenzy_shots_per_second] when frenzy is on and weapon sync does not supply a rate.
const FRENZY_SHOTS_PER_SECOND_MUL := 2.0

@export_category("Cannon roster & fire rate")
## How many NPC cannons exist. Each has its own cooldown; used by [ObstacleSpawner] when scaling density and cadence from [code]npc_count[/code].
@export_range(0, 64, 1) var npc_count: int = 6:
	set(value):
		npc_count = maxi(0, value)
		_rebuild_cooldowns()
		if is_node_ready():
			_refresh_npc_shooter_names()

## Shots per second used for per-cannon cooldowns. Changing this or [member npc_count] rebuilds timers. Weapon sync and frenzy may replace the effective rate at runtime (see [method _apply_frenzy_shots_per_second]).
@export_range(0.1, 60.0, 0.1, "or_greater", "suffix:/s") var shots_per_second: float = 3.0:
	set(value):
		shots_per_second = maxf(0.01, value)
		_rebuild_cooldowns()

@export_subgroup("Player weapon sync")
## When on, the node at [member player_weapon_path] supplies [code]shots_per_second[/code] when available (on ready, after frenzy toggles, and while frenzy is active—see [method _apply_frenzy_shots_per_second]).
@export var sync_to_player_weapon: bool = true
## Path to the player [Weapon] (or any node with a [code]shots_per_second[/code] property) used when [member sync_to_player_weapon] is enabled.
@export var player_weapon_path: NodePath = ^"Path2D/PathFollow2D/Player/Weapon"

@export_category("Scene references")
## Path to the player body (fallback spawn reference if there is no camera).
@export var player_path: NodePath = ^"Path2D/PathFollow2D/Player"
## Path to the Alkansya; NPC bullets aim at this node’s global position.
@export var target_path: NodePath = ^"TargetAlkansya"

@export_category("NPC bullet")
## Travel speed passed to the bullet [code]start[/code] method (world units per second).
@export_range(50.0, 2000.0, 10.0, "or_greater", "suffix:u/s") var bullet_speed: float = 400.0
## Visual / hit scale passed to the bullet [code]start[/code] method.
@export_range(0.15, 4.0, 0.05, "or_greater") var bullet_size: float = 3.0
## Extra rotation applied to the bullet sprite vs its travel direction (degrees).
@export_range(-360.0, 360.0, 0.5, "suffix:°") var bullet_rotation_offset_deg: float = 90.0

@export_category("Spawn geometry")
## Extra margin beyond the viewport half-extent when placing spawn points on the screen rim (pixels).
@export_range(0.0, 512.0, 1.0, "suffix:px") var offscreen_margin: float = 80.0
## Half-width of a cone around screen-down ([code]+Y[/code], angle [code]π/2[/code]) where rim spawns are forbidden so shots do not originate from the bottom UI band.
@export_range(15.0, 89.0, 1.0, "suffix:°") var bottom_spawn_exclude_half_width_deg: float = 55.0
## Blend from evenly spaced per-cannon angles ([code]0[/code]) to fully random rim angle ([code]1[/code]).
@export_range(0.0, 1.0, 0.01) var angle_erraticness: float = 1.0
## Cooldown jitter: next delay [code]= base_period * U(1−j, 1+j)[/code] after each shot.
@export_range(0.0, 0.95, 0.01) var fire_rate_jitter: float = 0.45

@export_category("Aim & reliability")
## Maximum aim error in degrees; each shot applies a uniform rotation in [code][−max, +max][/code] to the direction toward the target.
@export_range(0.0, 45.0, 0.5, "suffix:°") var aim_max_error_deg: float = 11.0
## Probability a scheduled shot fires no bullet; that cannon’s cooldown still advances (“whiff”).
@export_range(0.0, 0.5, 0.01) var misfire_chance: float = 0.07

var _rng := RandomNumberGenerator.new()
var _cooldowns: Array[float] = []
## Display name per cannon index; passed to each NPC bullet for leaderboard credit.
var _shooter_names: PackedStringArray = PackedStringArray()
var _match_time_expired: bool = false
var _shots_per_second_baseline: float = 3.0
var _frenzy_mode: bool = false


## Called on match nodes in group [code]alkanshot_match_time[/code] when the match clock hits zero; stops NPC firing.
func set_alkanshot_time_expired(expired: bool) -> void:
	_match_time_expired = expired


## Enables or disables frenzy fire-rate behavior and rebuilds cooldowns.
func set_frenzy_mode(active: bool) -> void:
	if _frenzy_mode == active:
		return
	_frenzy_mode = active
	_apply_frenzy_shots_per_second()
	_rebuild_cooldowns()


func _ready() -> void:
	add_to_group(GROUP_ALKANSHOT_MATCH_TIME)
	set_physics_process(not Engine.is_editor_hint())
	_rng.randomize()
	_copy_shots_per_second_from_player_weapon_if_synced()
	_shots_per_second_baseline = shots_per_second
	if _frenzy_mode:
		_apply_frenzy_shots_per_second()
	_rebuild_cooldowns()
	_refresh_npc_shooter_names()


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint() or _match_time_expired:
		return
	var n := maxi(0, npc_count)
	if n <= 0:
		return
	if _cooldowns.size() != n:
		_rebuild_cooldowns()
	var period := _fire_period_seconds()
	var jitter := clampf(fire_rate_jitter, 0.0, 0.95)
	for i in range(n):
		_cooldowns[i] -= delta
		if _cooldowns[i] > 0.0:
			continue
		_fire_from_cannon(i, n)
		_cooldowns[i] += period * _rng.randf_range(1.0 - jitter, 1.0 + jitter)


func _apply_frenzy_shots_per_second() -> void:
	if _copy_shots_per_second_from_player_weapon_if_synced():
		return
	shots_per_second = _shots_per_second_baseline * (FRENZY_SHOTS_PER_SECOND_MUL if _frenzy_mode else 1.0)


## If [member sync_to_player_weapon] and the weapon exposes [code]shots_per_second[/code], copies it into [member shots_per_second]. Returns whether a value was applied.
func _copy_shots_per_second_from_player_weapon_if_synced() -> bool:
	if not sync_to_player_weapon:
		return false
	var w := _get_from_scene(player_weapon_path)
	if w == null or w.get("shots_per_second") == null:
		return false
	shots_per_second = float(w.get("shots_per_second"))
	return true


func _refresh_npc_shooter_names() -> void:
	_shooter_names = ScoreManager.assign_npc_competitors_for_count(maxi(0, npc_count))


func _rebuild_cooldowns() -> void:
	_cooldowns.clear()
	var n := maxi(0, npc_count)
	if n <= 0:
		return
	var period := _fire_period_seconds()
	for i in range(n):
		_cooldowns.append(_rng.randf() * period)


func _fire_period_seconds() -> float:
	return 1.0 / maxf(0.01, shots_per_second)


func _get_from_scene(path: NodePath) -> Node:
	var world := get_tree().current_scene
	if world == null:
		return null
	return world.get_node_or_null(path)


func _get_player() -> Node2D:
	return _get_from_scene(player_path) as Node2D


func _get_target() -> Node2D:
	return _get_from_scene(target_path) as Node2D


func _get_spawn_center() -> Vector2:
	var cam := get_viewport().get_camera_2d()
	if cam != null:
		return cam.get_screen_center_position()
	var p := _get_player()
	return p.global_position if p != null else global_position


func _get_spawn_radius() -> float:
	var view := get_viewport().get_visible_rect().size
	return 0.5 * maxf(view.x, view.y) + offscreen_margin


## Returns true if angle [param a] (radians) lies in the bottom exclusion cone around screen-down ([code]+Y[/code]).
func _angle_in_bottom_spawn_exclusion(a: float) -> bool:
	var half := deg_to_rad(bottom_spawn_exclude_half_width_deg)
	return absf(angle_difference(PI * 0.5, a)) < half


func _pick_spawn_angle_avoid_bottom(i: int, n: int) -> float:
	var t := clampf(angle_erraticness, 0.0, 1.0)
	var base_angle := (TAU * float(i) / float(maxi(1, n)))
	for _attempt in range(32):
		var random_angle := _rng.randf() * TAU
		var ang := lerp_angle(base_angle, random_angle, t)
		if not _angle_in_bottom_spawn_exclusion(ang):
			return ang
	if t <= 0.001:
		var flipped := wrapf(base_angle + PI, 0.0, TAU)
		if not _angle_in_bottom_spawn_exclusion(flipped):
			return flipped
		return wrapf(base_angle + deg_to_rad(95.0), 0.0, TAU)
	return wrapf(base_angle + PI * 0.75, 0.0, TAU)


func _fire_from_cannon(i: int, n: int) -> void:
	var target := _get_target()
	if target == null:
		return
	var world := get_tree().current_scene
	if world == null:
		return
	if misfire_chance > 0.0 and _rng.randf() < misfire_chance:
		return

	var center := _get_spawn_center()
	var ang := _pick_spawn_angle_avoid_bottom(i, n)
	var dir_from_center := Vector2(cos(ang), sin(ang))
	var spawn_pos := center + dir_from_center * _get_spawn_radius()
	_spawn_bullet(world, spawn_pos, target.global_position, _shooter_display_name_at(i))


func _shooter_display_name_at(cannon_index: int) -> String:
	if cannon_index >= 0 and cannon_index < _shooter_names.size():
		return str(_shooter_names[cannon_index])
	return ""


func _direction_to_target_with_aim_error(origin: Vector2, aim_point: Vector2) -> Vector2:
	var dir := (aim_point - origin).normalized()
	if dir.length_squared() < 0.0001:
		return Vector2.ZERO
	var err_deg := clampf(aim_max_error_deg, 0.0, 45.0)
	if err_deg > 0.0:
		dir = dir.rotated(deg_to_rad(_rng.randf_range(-err_deg, err_deg))).normalized()
	if dir.length_squared() < 0.0001:
		return Vector2.ZERO
	return dir


func _spawn_bullet(world: Node, origin: Vector2, aim_point: Vector2, shooter_display_name: String) -> void:
	var dir := _direction_to_target_with_aim_error(origin, aim_point)
	if dir.length_squared() < 0.0001:
		return

	var bullet := NPC_BULLET_SCENE.instantiate()
	world.add_child(bullet)
	_assign_npc_bullet_texture(bullet)
	if bullet.has_method("start"):
		bullet.call(
			"start",
			origin,
			dir,
			bullet_rotation_offset_deg,
			bullet_speed,
			bullet_size,
			shooter_display_name
		)


func _assign_npc_bullet_texture(bullet: Node) -> void:
	var tex := NPC_TEXTURE
	if bullet is PlayerBullet:
		(bullet as PlayerBullet).bullet_texture = tex
	elif bullet.has_method("set") and bullet.get("bullet_texture") != null:
		bullet.set("bullet_texture", tex)
