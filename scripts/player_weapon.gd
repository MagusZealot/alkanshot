class_name PlayerWeapon
extends Node

## Emitted after a shot consumes ammo and spawns a bullet (used for RTP and other listeners).
signal projectile_fired
## Emitted when [member max_ammo] or current count changes after setup, firing, or [method add_ammo].
signal ammo_changed(current: int, maximum: int)

## Lets [ObstacleSpawner] attach shot-based RTP to the local player weapon.
const GROUP_ALKANSHOT_WEAPON := "alkanshot_weapon"
const GROUP_ALKANSHOT_MATCH_TIME := "alkanshot_match_time"
const MAX_AMMO_CAP := 999
## Multiplier applied to the fire-rate baseline saved in [method _ready] while frenzy mode is active.
const FRENZY_SHOTS_PER_SECOND_MUL := 2.0

const BULLET_SCENE := preload("res://scenes/bullet.tscn")
const MOBILE_TAP_MAX_DURATION_MS := 280
const MOBILE_TAP_MAX_DRAG_PX := 40.0

@export_category("Projectile")
## World speed passed to the bullet [code]start[/code] call.
@export_range(100.0, 2000.0, 10.0, "or_greater", "suffix:u/s") var bullet_speed: float = 920.0
## Uniform scale on top of the bullet scene’s own visuals / hitbox ([code]1[/code] = scene defaults).
@export_range(0.15, 4.0, 0.05, "or_greater") var bullet_size: float = 1.0
## Extra rotation applied to the bullet sprite vs its travel direction (degrees).
@export_range(-360.0, 360.0, 0.5, "suffix:°") var bullet_rotation_offset_deg: float = 90.0

@export_category("Fire rate")
## Shots per second while holding fire; cooldown is [code]1 / shots_per_second[/code]. May be overwritten on ready—see [member sync_fire_rate_to_bullet_animation] and [method set_frenzy_mode].
@export_range(0.5, 60.0, 0.1, "or_greater", "suffix:/s") var shots_per_second: float = 12.0
## When on, replaces [member shots_per_second] in [method _ready] with the flight animation rate read from the bullet packed scene (via [method PlayerBullet.read_flight_animation_speed_from_packed]).
@export var sync_fire_rate_to_bullet_animation: bool = false

@export_category("Ammo")
## Magazine capacity (clamped to [constant MAX_AMMO_CAP] on ready).
@export_range(0, MAX_AMMO_CAP, 1) var max_ammo: int = MAX_AMMO_CAP
## Ammo count when the match starts (clamped to [code]0 .. max_ammo[/code] on ready).
@export_range(0, MAX_AMMO_CAP, 1) var starting_ammo: int = MAX_AMMO_CAP

var _cooldown_left: float = 0.0
var _ammo: int = 0
var _match_time_expired: bool = false
var _shots_per_second_baseline: float = 12.0
var _frenzy_mode: bool = false

## Touchscreen: one shot per quick tap in the upper band (same Y split as path move zone). Ignores hold-to-fire from emulated LMB.
var _mobile_tap_fire_pending: bool = false
## index -> { "t": int msec, "pos": Vector2 }
var _mobile_tap_down: Dictionary = {}


## Stops firing when the match clock hits zero (group [code]alkanshot_match_time[/code]).
func set_alkanshot_time_expired(expired: bool) -> void:
	_match_time_expired = expired


## Doubles effective fire rate from the stored baseline while active (restores baseline when off).
func set_frenzy_mode(active: bool) -> void:
	if _frenzy_mode == active:
		return
	_frenzy_mode = active
	shots_per_second = _shots_per_second_baseline * (FRENZY_SHOTS_PER_SECOND_MUL if active else 1.0)


## Returns [code]{ "current": int, "max": int }[/code] for UI or debug.
func get_ammo_snapshot() -> Dictionary:
	return {"current": _ammo, "max": max_ammo}


## Adds ammo without exceeding [member max_ammo]; emits [signal ammo_changed].
func add_ammo(amount: int) -> void:
	if amount <= 0:
		return
	_ammo = clampi(_ammo + amount, 0, max_ammo)
	ammo_changed.emit(_ammo, max_ammo)


func _ready() -> void:
	add_to_group(GROUP_ALKANSHOT_WEAPON)
	add_to_group(GROUP_ALKANSHOT_MATCH_TIME)
	max_ammo = clampi(max_ammo, 0, MAX_AMMO_CAP)
	starting_ammo = clampi(starting_ammo, 0, max_ammo)
	_ammo = starting_ammo
	ammo_changed.emit(_ammo, max_ammo)
	set_physics_process(not Engine.is_editor_hint())
	if not Engine.is_editor_hint():
		set_process_unhandled_input(true)
	if sync_fire_rate_to_bullet_animation:
		var r := PlayerBullet.read_flight_animation_speed_from_packed(BULLET_SCENE)
		if r > 0.0:
			shots_per_second = r
	_shots_per_second_baseline = shots_per_second
	if _frenzy_mode:
		shots_per_second = _shots_per_second_baseline * FRENZY_SHOTS_PER_SECOND_MUL


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	if _match_time_expired:
		return
	if _mobile_tap_fire_pending and _ammo <= 0:
		_mobile_tap_fire_pending = false
	_cooldown_left = maxf(0.0, _cooldown_left - delta)
	if not _wants_fire():
		return
	if _cooldown_left > 0.0:
		return
	if _ammo <= 0:
		return
	_fire_one_shot()


func _unhandled_input(event: InputEvent) -> void:
	if Engine.is_editor_hint():
		return
	if not DisplayServer.is_touchscreen_available():
		return
	if not event is InputEventScreenTouch:
		return
	var e := event as InputEventScreenTouch
	if e.pressed:
		if _screen_point_over_match_hud_pos(e.position):
			return
		if _is_screen_in_fire_tap_zone(e.position):
			_mobile_tap_down[e.index] = {"t": Time.get_ticks_msec(), "pos": e.position}
		return
	if not _mobile_tap_down.has(e.index):
		return
	var down: Dictionary = _mobile_tap_down[e.index]
	_mobile_tap_down.erase(e.index)
	if _screen_point_over_match_hud_pos(e.position):
		return
	var dt: int = Time.get_ticks_msec() - int(down["t"])
	var dist: float = e.position.distance_to(down["pos"] as Vector2)
	if dt <= MOBILE_TAP_MAX_DURATION_MS and dist <= MOBILE_TAP_MAX_DRAG_PX:
		_mobile_tap_fire_pending = true


func _path_follow_for_touch_zones() -> PathFollow2D:
	var player := get_parent()
	if player == null:
		return null
	return player.get_parent() as PathFollow2D


func _is_screen_in_fire_tap_zone(screen_pos: Vector2) -> bool:
	var pf := _path_follow_for_touch_zones()
	if pf != null and pf.has_method("touch_point_is_in_fire_tap_zone"):
		return bool(pf.call("touch_point_is_in_fire_tap_zone", screen_pos))
	var vp := get_viewport()
	var h: float = vp.get_visible_rect().size.y
	if h < 1.0:
		return false
	return screen_pos.y < h * 0.6


func _wants_fire() -> bool:
	if DisplayServer.is_touchscreen_available():
		return _mobile_tap_fire_pending
	if _desktop_fire_blocked_by_match_hud():
		return false
	return Input.is_action_pressed("fire") or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)


## No shots while the pointer is over the match HUD ([member CanvasLayer] in group [code]alkanshot_match_hud[/code]).
func _desktop_fire_blocked_by_match_hud() -> bool:
	return _screen_point_over_match_hud_pos(get_viewport().get_mouse_position())


func _screen_point_over_match_hud_pos(screen_px: Vector2) -> bool:
	var vp := get_viewport()
	var hover: Control = vp.gui_get_hovered_control()
	if hover != null:
		var n: Node = hover
		while n != null:
			if n.is_in_group("alkanshot_match_hud"):
				return true
			n = n.get_parent()
	var hud := vp.get_tree().get_first_node_in_group("alkanshot_match_hud") as CanvasLayer
	if hud == null:
		return false
	for child in hud.get_children():
		if child is Control and (child as Control).get_global_rect().has_point(screen_px):
			return true
	return false


func _fire_one_shot() -> void:
	var player := get_parent() as Area2D
	if player == null or not player.has_method("get_fire_direction"):
		_clear_mobile_tap_fire_pending()
		return
	var muzzle := player.get_node_or_null("Muzzle") as Marker2D
	if muzzle == null:
		_clear_mobile_tap_fire_pending()
		return
	var dir: Vector2 = player.get_fire_direction()
	var bullet: Node2D = BULLET_SCENE.instantiate()
	var world := get_tree().current_scene
	if world == null:
		bullet.queue_free()
		_clear_mobile_tap_fire_pending()
		return
	world.add_child(bullet)
	_tag_player_bullet(bullet)
	if bullet.has_method("start"):
		bullet.call(
			"start",
			muzzle.global_position,
			dir,
			bullet_rotation_offset_deg,
			bullet_speed,
			bullet_size
		)
	_ammo = maxi(0, _ammo - 1)
	ammo_changed.emit(_ammo, max_ammo)
	projectile_fired.emit()
	_cooldown_left = 1.0 / maxf(0.01, shots_per_second)
	_clear_mobile_tap_fire_pending()


func _clear_mobile_tap_fire_pending() -> void:
	if DisplayServer.is_touchscreen_available():
		_mobile_tap_fire_pending = false


func _tag_player_bullet(bullet: Node2D) -> void:
	if bullet is PlayerBullet:
		(bullet as PlayerBullet).add_to_group(PlayerBullet.GROUP_ALKANSHOT_PLAYER_BULLET)
