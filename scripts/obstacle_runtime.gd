class_name ObstacleRuntime
extends Area2D

## Group name for living obstacles; [ObstacleSpawner] and the HUD use it for counts and queries.
const GROUP_ALKANSHOT_OBSTACLE := "alkanshot_obstacle"

enum RingTier {
	## Outermost orbit band (largest radius).
	OUTER,
	## Middle orbit band.
	MIDDLE,
	## Innermost orbit band (smallest radius).
	INNER,
}

@export_group("Motion")
## Self-rotation while orbiting, in degrees per second. Sign sets direction; usually overridden when the spawner starts an entry.
@export_range(-720.0, 720.0, 1.0, "suffix:°/s") var spin_degrees_per_second: float = 120.0

## Uniform world scale for sprite and hitbox (typically set by [ObstacleSpawner] before entry tweens run).
var _visual_scale: float = 0.36

var _tier: RingTier = RingTier.OUTER
var _orbit_center: Vector2 = Vector2.ZERO
var _radius: float = 100.0
var _orbit_angle: float = 0.0
var _orbit_omega: float = 0.3
var _orbiting: bool = false
## When set, [method _orbit_center_world] tracks this node (e.g. Target Alkansya) so rings follow hover drift.
var _orbit_center_follow: Node2D


## Clamps and stores the uniform draw/hit scale used for tweens and [method start_orbital_immediate].
func set_visual_scale(s: float) -> void:
	_visual_scale = clampf(s, 0.03, 2.5)


## Returns the current visual scale multiplier (see [method set_visual_scale]).
func get_visual_scale() -> float:
	return _visual_scale


## Orbits around [param node]’s live [method Node2D.global_position] (cleared if [code]null[/code]).
func set_orbit_center_follow(node: Node2D) -> void:
	_orbit_center_follow = node


func _orbit_center_world() -> Vector2:
	if _orbit_center_follow != null and is_instance_valid(_orbit_center_follow):
		return _orbit_center_follow.global_position
	return _orbit_center


## Registers this obstacle in [constant GROUP_ALKANSHOT_OBSTACLE] so spawner and HUD can find it.
func _ready() -> void:
	add_to_group(GROUP_ALKANSHOT_OBSTACLE)


## When [member _orbiting] is true, advances polar orbit and applies self-spin each physics tick.
func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	if not _orbiting:
		return
	var c := _orbit_center_world()
	_orbit_angle += _orbit_omega * delta
	global_position = c + Vector2(cos(_orbit_angle), sin(_orbit_angle)) * _radius
	rotation += deg_to_rad(spin_degrees_per_second) * delta


## Records which concentric ring this obstacle belongs to (used for spawn balancing).
func set_tier(tier: RingTier) -> void:
	_tier = tier


## Returns the ring tier set by [method set_tier].
func get_tier() -> RingTier:
	return _tier


## Stops orbital motion without removing the node (position stays where it was).
func stop_orbiting() -> void:
	_orbiting = false


## Snaps onto the orbit immediately: sets spin, orbit parameters, scale, and enables [member _orbiting] with no tween.
func start_orbital_immediate(center: Vector2, radius: float, angle_rad: float, omega_rad: float, spin_deg: float) -> void:
	spin_degrees_per_second = spin_deg
	_orbit_center = center
	_radius = radius
	_orbit_angle = angle_rad
	_orbit_omega = omega_rad
	_orbiting = true
	scale = Vector2.ONE * _visual_scale
	global_position = _orbit_center_world() + Vector2(cos(angle_rad), sin(angle_rad)) * radius


## World-space rectangle of the visible view (camera center ± half viewport), grown for off-screen spawn tests.
func _get_camera_visible_world_rect() -> Rect2:
	var cam := get_viewport().get_camera_2d()
	if cam == null:
		var sz := get_viewport_rect().size
		return Rect2(global_position - sz * 0.5, sz)
	var sz2 := get_viewport_rect().size
	return Rect2(cam.get_screen_center_position() - sz2 * 0.5, sz2)


## Tweens from an off-screen start along a spiral into [param angle_rad] on the orbit, then enables steady orbiting. Optional [param forced_spawn_from_dir] pins the entry side (e.g. shower).
func play_entry_edge_parabola(
	center: Vector2,
	radius: float,
	angle_rad: float,
	omega_rad: float,
	spin_deg: float,
	duration_sec: float = 0.75,
	offscreen_margin_px: float = 90.0,
	tangent_lead_px: float = 260.0,
	forced_spawn_from_dir: Vector2 = Vector2.ZERO,
	whirlpool_turns: float = 1.25
) -> void:
	spin_degrees_per_second = spin_deg
	_orbit_center = center
	var c_snap := _orbit_center_world()
	_radius = radius
	_orbit_angle = angle_rad
	_orbit_omega = omega_rad
	_orbiting = false

	var s := _visual_scale
	scale = Vector2.ONE * (s * 0.35)
	modulate = Color(0.75, 0.78, 0.85, 0.92)

	var radial := Vector2(cos(angle_rad), sin(angle_rad))
	var target := c_snap + radial * radius

	var tangent := Vector2(-radial.y, radial.x)
	if omega_rad < 0.0:
		tangent = -tangent

	var rect := _get_camera_visible_world_rect().grow(maxf(0.0, offscreen_margin_px))

	var start: Vector2
	if forced_spawn_from_dir.length_squared() > 0.0001:
		start = _edge_entry_start_from_forced_side(rect, forced_spawn_from_dir, offscreen_margin_px)
	else:
		start = _edge_entry_start_behind_target(target, tangent, radial, rect, tangent_lead_px, offscreen_margin_px)

	global_position = start

	var v0 := start - c_snap
	var r0 := maxf(1.0, v0.length())
	var a0 := v0.angle()
	var sgn := 1.0 if omega_rad >= 0.0 else -1.0
	var turns_whole := float(int(floor(maxf(0.0, whirlpool_turns))))
	var ang_delta := angle_difference(a0, angle_rad) + sgn * TAU * turns_whole
	var duration := maxf(0.35, duration_sec)

	var tw := create_tween().set_trans(Tween.TRANS_LINEAR)
	tw.tween_method(func(u: float) -> void:
		var t := clampf(u, 0.0, 1.0)
		var ang := a0 + ang_delta * t
		var rr_s := t * t * (3.0 - 2.0 * t)
		var rr := lerpf(r0, radius, rr_s)
		var c_live := _orbit_center_world()
		global_position = c_live + Vector2(cos(ang), sin(ang)) * rr
	, 0.0, 1.0, duration)
	tw.parallel().tween_property(self, "scale", Vector2.ONE * s, duration)
	tw.parallel().tween_property(self, "modulate", Color(1, 1, 1, 1), duration)
	await tw.finished

	var ang_end := a0 + ang_delta
	var cw := _orbit_center_world()
	global_position = cw + Vector2(cos(ang_end), sin(ang_end)) * radius
	modulate = Color.WHITE
	_orbit_angle = ang_end
	_orbit_center = cw
	_orbiting = true


## Picks a world point just outside the grown viewport on the side given by [param forced_dir] (for edge/shower entries).
func _edge_entry_start_from_forced_side(rect: Rect2, forced_dir: Vector2, offscreen_margin_px: float) -> Vector2:
	var d := forced_dir.normalized()
	var c := rect.get_center()
	var half := rect.size * 0.5
	var t_hit := 0.0
	if absf(d.x) > absf(d.y):
		t_hit = (half.x / maxf(0.0001, absf(d.x)))
	else:
		t_hit = (half.y / maxf(0.0001, absf(d.y)))
	return c + d * (t_hit + maxf(0.0, offscreen_margin_px))


## Default edge start: slightly “behind” the slot along orbit tangent, pushed outward until outside [param rect].
func _edge_entry_start_behind_target(
	target: Vector2,
	tangent: Vector2,
	radial: Vector2,
	rect: Rect2,
	tangent_lead_px: float,
	offscreen_margin_px: float
) -> Vector2:
	var start := target - tangent.normalized() * maxf(0.0, tangent_lead_px) + radial * maxf(0.0, offscreen_margin_px)
	if rect.has_point(start):
		var push := maxf(120.0, tangent_lead_px * 0.75 + offscreen_margin_px)
		start = start - tangent.normalized() * push
		if rect.has_point(start):
			start = start + radial * (push + offscreen_margin_px)
	return start


## Already on the orbit radius but tiny/faded; tweens scale and alpha up while collisions are disabled, then restores collision state.
func play_entry_deep_space(
	center: Vector2,
	radius: float,
	angle_rad: float,
	omega_rad: float,
	spin_deg: float,
	rise_duration_sec: float = 1.5,
	start_scale_mul: float = 0.1,
	start_alpha: float = 0.72
) -> void:
	spin_degrees_per_second = spin_deg
	_orbit_center = center
	_radius = radius
	_orbit_angle = angle_rad
	_orbit_omega = omega_rad

	var prev_layer := collision_layer
	var prev_mask := collision_mask
	var prev_monitoring := monitoring
	var prev_monitorable := monitorable
	collision_layer = 0
	collision_mask = 0
	monitoring = false
	monitorable = false

	var s := _visual_scale
	var sm := clampf(start_scale_mul, 0.0, 0.45)
	scale = Vector2.ONE * (s * sm)
	var a := clampf(start_alpha, 0.0, 1.0)
	modulate = Color(0.32, 0.35, 0.4, a)
	var c_live0 := _orbit_center_world()
	global_position = c_live0 + Vector2(cos(angle_rad), sin(angle_rad)) * radius
	_orbiting = true

	var t := maxf(0.05, rise_duration_sec)
	var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "scale", Vector2.ONE * s, t)
	tw.tween_property(self, "modulate", Color(1, 1, 1, 1), t)
	await tw.finished

	_orbit_center = _orbit_center_world()
	collision_layer = prev_layer
	collision_mask = prev_mask
	monitoring = prev_monitoring
	monitorable = prev_monitorable


## Starts at [param center] (Alkansya), tweens position and scale out to the inner-ring slot, then starts orbiting.
func play_entry_inner_circle(center: Vector2, radius: float, angle_rad: float, omega_rad: float, spin_deg: float) -> void:
	spin_degrees_per_second = spin_deg
	_orbit_center = center
	_radius = radius
	_orbit_angle = angle_rad
	_orbit_omega = omega_rad
	_orbiting = false
	global_position = _orbit_center_world()
	var s := _visual_scale
	scale = Vector2.ONE * (s * 0.55)
	modulate = Color(1.05, 1.02, 0.95, 1.0)
	var radial_slot := Vector2(cos(angle_rad), sin(angle_rad))
	var tw := create_tween().set_parallel(true)
	tw.tween_method(func(u: float) -> void:
		var t := clampf(u, 0.0, 1.0)
		global_position = _orbit_center_world() + radial_slot * radius * t
	, 0.0, 1.0, 0.42).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "scale", Vector2.ONE * s, 0.42).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	await tw.finished
	modulate = Color.WHITE
	var cw := _orbit_center_world()
	_orbit_angle = angle_rad
	global_position = cw + Vector2(cos(_orbit_angle), sin(_orbit_angle)) * radius
	_orbit_center = cw
	_orbiting = true
