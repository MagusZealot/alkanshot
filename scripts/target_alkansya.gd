extends Area2D

## Target setup (scale, hitbox) is authored on the scene. Handles hit hooks and a small idle hover so the playfield feels alive.

@export_category("Hover drift")
## When on, the target gently orbits its authored [member Node2D.global_position] in a small ellipse.
@export var hover_enabled: bool = true
## Max hover offset as a fraction of the smaller sprite half-size (or collision radius). [code]0.25[/code] ≈ 25% drift band.
@export_range(0.05, 0.45, 0.01) var hover_amplitude_fraction: float = 0.25
## Angular speed of the Lissajous phase (higher = busier motion).
@export_range(0.1, 2.5, 0.05, "suffix:rad/s") var hover_phase_speed: float = 0.85

var _hover_rest_global: Vector2 = Vector2.ZERO
var _hover_amplitude_px: float = 14.0
var _hover_phase: float = 0.0


func _ready() -> void:
	_hover_rest_global = global_position
	_hover_amplitude_px = _compute_hover_amplitude_px()
	_hover_phase = randf() * TAU
	area_entered.connect(_on_area_entered)


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	if not hover_enabled:
		return
	_hover_phase += delta * hover_phase_speed
	var o := Vector2(cos(_hover_phase * 1.07), sin(_hover_phase * 0.93)) * _hover_amplitude_px
	global_position = _hover_rest_global + o


## Uses sprite bounds or circle collision radius so motion scales with authored art.
func _compute_hover_amplitude_px() -> float:
	var spr := get_node_or_null("Sprite2D") as Sprite2D
	if spr != null and spr.texture != null:
		var sz := spr.texture.get_size() * spr.scale.abs()
		var half_min := 0.5 * minf(sz.x, sz.y)
		return maxf(3.0, hover_amplitude_fraction * half_min)
	var cs := get_node_or_null("CollisionShape2D") as CollisionShape2D
	if cs != null and cs.shape is CircleShape2D:
		var r := (cs.shape as CircleShape2D).radius * maxf(absf(cs.scale.x), absf(cs.scale.y))
		return maxf(3.0, hover_amplitude_fraction * r)
	return maxf(3.0, 14.0 * hover_amplitude_fraction)


func _on_area_entered(area: Area2D) -> void:
	if not (area is PlayerBullet):
		return
	var is_player_bullet := area.is_in_group(PlayerBullet.GROUP_ALKANSHOT_PLAYER_BULLET)
	if is_player_bullet:
		var sp := get_tree().get_first_node_in_group("alkanshot_spawner")
		if sp != null and sp.has_method("on_alkansya_hit"):
			sp.call("on_alkansya_hit")
		ScoreManager.register_player_target_hit()
	else:
		var shooter := ""
		if area is PlayerBullet:
			shooter = (area as PlayerBullet).get_shooter_display_name()
		ScoreManager.register_external_prize_hit(shooter)
	ScoreManager.notify_alkansya_strike_for_frenzy()
