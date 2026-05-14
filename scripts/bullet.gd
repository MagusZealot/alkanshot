class_name PlayerBullet
extends Area2D

## Player and NPC projectile: constant flight velocity, [constant ANIM_FLY] / [constant ANIM_EXPLODE] on [AnimatedSprite2D],
## obstacle hits resolved with RTP-based destroy chance then explosion, optional drift-through explode when match time ends,
## and [method read_flight_animation_speed_from_packed] for weapon fire-rate sync. Shared by [code]bullet.tscn[/code] and [code]bullet_npc.tscn[/code].

const BULLET_TEXTURE = preload("res://assets/bullet.png")

## Optional override so other bullet scenes can reuse this script with different textures.
@export var bullet_texture: Texture2D

## Defaults when `start()` is not given overrides (e.g. if spawned from code without weapon).
@export_range(100.0, 2000.0, 10.0, "or_greater") var speed: float = 920.0
@export_range(0.5, 20.0, 0.1, "or_greater") var lifetime_sec: float = 3.0
## Used only if this scene has no SpriteFrames on AnimatedSprite2D (legacy grid build).
@export_range(1, 16, 1) var sheet_columns: int = 4
@export_range(1, 16, 1) var sheet_rows: int = 1
@export_range(0.02, 0.3, 0.01, "or_greater") var explosion_frame_duration: float = 0.06

const BASE_SPRITE_SCALE := Vector2(0.5, 0.5)
const BASE_SHAPE_SIZE := Vector2(4, 8)

const ANIM_FLY := "fly"
const ANIM_EXPLODE := "explode"
## Set for bullets fired by the local player weapon (not NPC cannons).
const GROUP_ALKANSHOT_PLAYER_BULLET := "alkanshot_player_bullet"
## In-flight bullets (added in [method start]); removed when exploding or freed.
const GROUP_ALKANSHOT_ACTIVE_BULLET := "alkanshot_active_bullet"
## Scales spawner [code]get_r_current()[/code] into obstacle destroy probability (then clamped to [code][0,1][/code]).
const RTP_TO_DESTROY_PROBABILITY_MUL := 0.45
## Fallback P(destroy) when no spawner exposes [code]get_r_current()[/code].
const DEFAULT_DESTROY_PROBABILITY := 0.93

## World velocity while in [constant ANIM_FLY] or while drifting during timed explode.
var _velocity: Vector2 = Vector2.ZERO
## Set for NPC cannon bullets so hits can credit the correct leaderboard name.
var _shooter_display_name: String = ""
var _exploding: bool = false
## When true, bullet keeps [member _velocity] during [member ANIM_EXPLODE] (match timer end).
var _drift_while_exploding: bool = false
## True after first [method _ensure_setup]; gates [method _physics_process] until [method start] has run setup.
var _setup_done: bool = false
## [AnimatedSprite2D] scale captured once for [method _apply_visual_and_hit_scale] sizing.
var _idle_sprite_scale: Vector2 = Vector2.ONE
## Rectangle hitbox size captured once (after optional shape duplicate) for scaling with bullet size multiplier.
var _idle_shape_size: Vector2 = Vector2(4, 5.5)


## One-time init: duplicate or build [SpriteFrames], ensure [constant ANIM_FLY] / [constant ANIM_EXPLODE], wire collision signals.
func _ensure_setup() -> void:
	if _setup_done:
		return
	_setup_done = true
	var anim := _animated_sprite()
	_idle_sprite_scale = anim.scale
	_capture_idle_rect_from_collision_shape()
	if anim.sprite_frames != null:
		anim.sprite_frames = anim.sprite_frames.duplicate(true)
		_normalize_fly_explode_animations(anim.sprite_frames)
	else:
		anim.sprite_frames = _build_sprite_frames()

	anim.animation = ANIM_FLY
	anim.play(ANIM_FLY)
	area_entered.connect(_on_area_entered)
	body_entered.connect(_on_body_entered)
	anim.animation_finished.connect(_on_animation_finished)


## Scene child used for flight and explosion visuals.
func _animated_sprite() -> AnimatedSprite2D:
	return $AnimatedSprite2D as AnimatedSprite2D


## Stores idle rectangle size from [CollisionShape2D] and assigns a duplicate shape so later scale edits do not touch the scene resource.
func _capture_idle_rect_from_collision_shape() -> void:
	var col0 := $CollisionShape2D as CollisionShape2D
	if col0 != null and col0.shape is RectangleShape2D:
		var rect := (col0.shape as RectangleShape2D).duplicate() as RectangleShape2D
		_idle_shape_size = rect.size
		col0.shape = rect


## Ensures `fly` (in flight) and `explode` (on hit) exist. If the scene only has `default` (or one strip), `fly` uses the first frame only; `explode` uses all frames.
func _normalize_fly_explode_animations(sf: SpriteFrames) -> void:
	if sf.has_animation(ANIM_FLY) and sf.has_animation(ANIM_EXPLODE):
		sf.set_animation_loop(ANIM_FLY, true)
		sf.set_animation_loop(ANIM_EXPLODE, false)
		return

	var src := _animation_name_for_normalize_source(sf)
	if src.is_empty():
		return
	var frames_src := src

	if not sf.has_animation(ANIM_FLY):
		sf.add_animation(ANIM_FLY)
		sf.set_animation_loop(ANIM_FLY, true)
		sf.set_animation_speed(ANIM_FLY, sf.get_animation_speed(frames_src))
		sf.add_frame(ANIM_FLY, sf.get_frame_texture(frames_src, 0), sf.get_frame_duration(frames_src, 0))

	if not sf.has_animation(ANIM_EXPLODE):
		sf.add_animation(ANIM_EXPLODE)
		sf.set_animation_loop(ANIM_EXPLODE, false)
		sf.set_animation_speed(ANIM_EXPLODE, sf.get_animation_speed(frames_src))
		for i in range(sf.get_frame_count(frames_src)):
			sf.add_frame(
				ANIM_EXPLODE,
				sf.get_frame_texture(frames_src, i),
				sf.get_frame_duration(frames_src, i)
			)


## Prefer [code]default[/code], then [constant ANIM_FLY], then first listed name — matches original strip resolution for [method _normalize_fly_explode_animations].
static func _animation_name_for_normalize_source(sf: SpriteFrames) -> String:
	if sf.has_animation("default"):
		return "default"
	if sf.has_animation(ANIM_FLY):
		return ANIM_FLY
	if sf.get_animation_names().size() > 0:
		return str(sf.get_animation_names()[0])
	return ""


## Fallback when the node has no [member AnimatedSprite2D.sprite_frames]: slices [member bullet_texture] or [constant BULLET_TEXTURE] by [member sheet_columns] / [member sheet_rows].
func _build_sprite_frames():
	var tex: Texture2D = bullet_texture if bullet_texture != null else BULLET_TEXTURE
	var fw := tex.get_width() / sheet_columns
	var fh := tex.get_height() / sheet_rows
	var sf := SpriteFrames.new()
	sf.add_animation(ANIM_FLY)
	sf.set_animation_loop(ANIM_FLY, true)
	var fly_atlas := AtlasTexture.new()
	fly_atlas.atlas = tex
	fly_atlas.region = Rect2(0, 0, fw, fh)
	sf.add_frame(ANIM_FLY, fly_atlas, 1.0)

	sf.add_animation(ANIM_EXPLODE)
	sf.set_animation_loop(ANIM_EXPLODE, false)
	var n := sheet_columns * sheet_rows
	for i in range(n):
		var c := i % sheet_columns
		var r := int(i / sheet_columns)
		var at := AtlasTexture.new()
		at.atlas = tex
		at.region = Rect2(c * fw, r * fh, fw, fh)
		sf.add_frame(ANIM_EXPLODE, at, explosion_frame_duration)
	return sf


## Any overlapping [Area2D]: obstacles may be destroyed by RTP roll; bullet always begins explosion afterward.
func _on_area_entered(area: Area2D) -> void:
	if _exploding:
		return
	if area.is_in_group(ObstacleRuntime.GROUP_ALKANSHOT_OBSTACLE):
		_try_destroy_obstacle_on_hit(area)
	_begin_explosion(false)


## If roll succeeds vs [method _get_live_rtp_for_obstacle_destroy], notifies or frees the obstacle.
func _try_destroy_obstacle_on_hit(area: Area2D) -> void:
	var p := _get_live_rtp_for_obstacle_destroy()
	if randf() > p:
		return
	if area.has_method("on_destroyed_by_bullet"):
		area.call("on_destroyed_by_bullet")
	else:
		area.queue_free()


## Solid bodies (e.g. static geometry): explode without obstacle RTP logic.
func _on_body_entered(_body: Node2D) -> void:
	if _exploding:
		return
	_begin_explosion(false)


## P(destroy) from [code]alkanshot_spawner[/code] [code]get_r_current()[/code]: [constant RTP_TO_DESTROY_PROBABILITY_MUL] [code]*[/code] R, clamped to [code][0,1][/code]; else [constant DEFAULT_DESTROY_PROBABILITY].
func _get_live_rtp_for_obstacle_destroy() -> float:
	var sp := get_tree().get_first_node_in_group("alkanshot_spawner")
	if sp != null and sp.has_method("get_r_current"):
		return clampf(RTP_TO_DESTROY_PROBABILITY_MUL * float(sp.call("get_r_current")), 0.0, 1.0)
	return DEFAULT_DESTROY_PROBABILITY


## After [constant ANIM_EXPLODE] finishes while exploding, remove the bullet from the tree.
func _on_animation_finished() -> void:
	if _exploding:
		queue_free()


## Match clock hit 00:00: play explode while continuing straight-line motion.
func alkanshot_match_time_fizzle() -> void:
	if _exploding:
		return
	_begin_explosion(true)


func _begin_explosion(keep_velocity: bool) -> void:
	_exploding = true
	_drift_while_exploding = keep_velocity
	if not keep_velocity:
		_velocity = Vector2.ZERO
	if is_inside_tree():
		remove_from_group(GROUP_ALKANSHOT_ACTIVE_BULLET)
	# Called from `area_entered` often; defer physics changes to avoid "Function blocked during in/out signal".
	_disable_collision_deferred()
	var anim := _animated_sprite()
	anim.play(ANIM_EXPLODE)


## Clears layers and monitoring on the next frame so this is safe when called from [signal Area2D.area_entered].
func _disable_collision_deferred() -> void:
	set_deferred("collision_layer", 0)
	set_deferred("collision_mask", 0)
	set_deferred("monitoring", false)
	set_deferred("monitorable", false)


## Leaderboard / credit string for NPC-fired bullets; empty for local player shots when unused.
func get_shooter_display_name() -> String:
	return _shooter_display_name


## Puts the bullet in flight: position, aim, optional speed/size overrides, [member GROUP_ALKANSHOT_ACTIVE_BULLET], and lifetime timer.
func start(
	origin: Vector2,
	direction: Vector2,
	rotation_offset_deg: float,
	bullet_speed: float = -1.0,
	bullet_size_multiplier: float = 1.0,
	shooter_display_name: String = ""
) -> void:
	_ensure_setup()
	_shooter_display_name = shooter_display_name
	global_position = origin
	var dir := direction.normalized()
	var spd := speed if bullet_speed < 0.0 else bullet_speed
	_velocity = dir * spd
	rotation = dir.angle() + deg_to_rad(rotation_offset_deg)
	var sm := maxf(0.05, bullet_size_multiplier)
	_apply_visual_and_hit_scale(sm)
	add_to_group(GROUP_ALKANSHOT_ACTIVE_BULLET)
	get_tree().create_timer(lifetime_sec).timeout.connect(_on_lifetime_timeout)


## Multiplies captured idle sprite scale and rectangle hitbox by [param size_mul] (minimum [code]0.05[/code]).
func _apply_visual_and_hit_scale(size_mul: float) -> void:
	var anim := _animated_sprite()
	if anim != null:
		anim.scale = _idle_sprite_scale * size_mul
		anim.play(ANIM_FLY)
	var col := $CollisionShape2D as CollisionShape2D
	if col != null and col.shape is RectangleShape2D:
		(col.shape as RectangleShape2D).size = _idle_shape_size * size_mul


## Reads [SpriteFrames] animation speed from a bullet [PackedScene] (instantiated and freed) for syncing weapon [code]shots_per_second[/code].
static func read_flight_animation_speed_from_packed(packed: PackedScene) -> float:
	var inst := packed.instantiate()
	var rate := 3.0
	var anim := inst.get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if anim != null and anim.sprite_frames != null:
		var anim_name := _animation_name_for_rate_read(anim.sprite_frames)
		if not anim_name.is_empty():
			rate = maxf(0.1, anim.sprite_frames.get_animation_speed(anim_name))
	inst.queue_free()
	return rate


## Prefer [constant ANIM_FLY], then [code]default[/code], then first listed — matches original [method read_flight_animation_speed_from_packed] resolution.
static func _animation_name_for_rate_read(sf: SpriteFrames) -> String:
	if sf.has_animation(ANIM_FLY):
		return ANIM_FLY
	if sf.has_animation("default"):
		return "default"
	if sf.get_animation_names().size() > 0:
		return str(sf.get_animation_names()[0])
	return ""


## Frees the bullet if still in flight when [member lifetime_sec] elapses.
func _on_lifetime_timeout() -> void:
	if _exploding:
		return
	queue_free()


## Moves by [member _velocity]; when exploding with [member _drift_while_exploding], continues straight during the explode animation.
func _physics_process(delta: float) -> void:
	if not _setup_done:
		return
	if _exploding:
		if _drift_while_exploding:
			global_position += _velocity * delta
		return
	global_position += _velocity * delta
