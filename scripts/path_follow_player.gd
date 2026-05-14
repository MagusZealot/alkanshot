@tool
extends PathFollow2D

## Drives [PathFollow2D] progress along a parent [Path2D] curve built from three editor anchors (smooth quadratic). Keyboard (A/D) and optional touch drags update a smoothed target ratio. Touch move vs fire tap uses the child Player [CollisionShape2D] when [member use_player_collision_shape_for_move_drag] is on, else [member touch_move_drag_rect] / [member touch_fire_tap_rect] (viewport-normalized).

@export_category("Path shape")
## Left endpoint of the quadratic arc (progress [code]t = 0[/code]).
@export var point_left: Vector2 = Vector2(86, 997)
## Peak control point; the sampled curve passes through here at [code]t = 0.5[/code].
@export var point_peak: Vector2 = Vector2(250, 976)
## Right endpoint of the quadratic arc (progress [code]t = 1[/code]).
@export var point_right: Vector2 = Vector2(414, 997)
## Number of sampled points used to build the parent [Path2D] polyline (more segments = smoother arc).
@export_range(8, 96, 1) var path_curve_segments: int = 40

@export_category("Motion")
## How fast the internal target progress moves per second while holding A (decrease) or D (increase).
@export_range(0.1, 3.0, 0.05, "or_greater", "suffix:/s") var move_speed: float = 0.6
## Blend factor toward the target progress each physics frame: [code]lerp(current, target, min(1, lerp_smoothness * delta))[/code].
@export_range(1.0, 30.0, 0.5, "or_greater") var lerp_smoothness: float = 14.0

@export_category("Touch controls")
## When [code]true[/code], map finger X to progress ratio across the viewport width. When [code]false[/code], add horizontal drag delta scaled by [member drag_pixels_for_full_range].
@export var touch_drag_absolute: bool = true
## When [code]true[/code], a touch **starts** a path drag only if it begins inside the child Player [CollisionShape2D]’s [RectangleShape2D] or [CircleShape2D] in world space (HUD still excluded). When [code]false[/code], uses [member touch_move_drag_rect] only.
@export var use_player_collision_shape_for_move_drag: bool = true
## Viewport-normalized [code](0,0)-(1,1)[/code] rectangle [code](x, y, w, h)[/code] in fractions of the **visible** viewport. Used when [member use_player_collision_shape_for_move_drag] is [code]false[/code], or as fallback if the player has no usable collision shape.
@export var touch_move_drag_rect: Rect2 = Rect2(0, 0.6, 1, 0.4)
## Viewport-normalized rectangle where a **short tap** can arm tap-to-shoot ([PlayerWeapon]). Usually the full width and most of the height; any overlap with [member touch_move_drag_rect] is treated as **move only** (no tap-fire from that pixel).
@export var touch_fire_tap_rect: Rect2 = Rect2(0, 0, 1, 1)
## Horizontal pixels of drag to sweep the full [code]0..1[/code] ratio when [member touch_drag_absolute] is [code]false[/code].
@export_range(50.0, 1200.0, 10.0, "or_greater", "suffix:px") var drag_pixels_for_full_range: float = 420.0

var _current_ratio: float = 0.5
var _target_ratio: float = 0.5

var _drag_active: bool = false
var _drag_index: int = -1
var _drag_start_x: float = 0.0
var _drag_start_ratio: float = 0.5


func _enter_tree() -> void:
	_setup_path_curve()


func _ready() -> void:
	loop = false
	rotates = false
	_current_ratio = 0.5
	_target_ratio = 0.5
	progress_ratio = _current_ratio


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	if not _drag_active:
		_apply_keyboard_target_ratio(delta)

	var t := minf(1.0, lerp_smoothness * delta)
	_current_ratio = lerpf(_current_ratio, _target_ratio, t)
	progress_ratio = _current_ratio


func _apply_keyboard_target_ratio(delta: float) -> void:
	if Input.is_physical_key_pressed(KEY_A):
		_target_ratio = clampf(_target_ratio - move_speed * delta, 0.0, 1.0)
	if Input.is_physical_key_pressed(KEY_D):
		_target_ratio = clampf(_target_ratio + move_speed * delta, 0.0, 1.0)


func _unhandled_input(event: InputEvent) -> void:
	if Engine.is_editor_hint():
		return
	if not DisplayServer.is_touchscreen_available():
		return

	var vp := get_viewport()
	var vp_size := vp.get_visible_rect().size
	if vp_size.x < 1.0 or vp_size.y < 1.0:
		return
	if event is InputEventScreenTouch:
		_handle_screen_touch(event as InputEventScreenTouch, vp_size)
	elif event is InputEventScreenDrag:
		_handle_screen_drag(event as InputEventScreenDrag, vp_size)


func _handle_screen_touch(e: InputEventScreenTouch, vp_size: Vector2) -> void:
	if e.pressed:
		if touch_point_is_in_move_drag_zone(e.position) and not _screen_point_over_match_hud(e.position):
			_drag_active = true
			_drag_index = e.index
			_drag_start_x = e.position.x
			_drag_start_ratio = _target_ratio
			if touch_drag_absolute:
				_target_ratio = clampf(e.position.x / vp_size.x, 0.0, 1.0)
	elif _drag_active and e.index == _drag_index:
		_drag_active = false
		_drag_index = -1


func _handle_screen_drag(d: InputEventScreenDrag, vp_size: Vector2) -> void:
	if not _drag_active or d.index != _drag_index:
		return
	if _screen_point_over_match_hud(d.position):
		_drag_active = false
		_drag_index = -1
		return
	if touch_drag_absolute:
		_target_ratio = clampf(d.position.x / vp_size.x, 0.0, 1.0)
	else:
		var dx := d.position.x - _drag_start_x
		_target_ratio = clampf(_drag_start_ratio + (dx / maxf(1.0, drag_pixels_for_full_range)), 0.0, 1.0)


## Samples the quadratic through [member point_left], [member point_peak], and [member point_right] at [param t] in [code][0, 1][/code].
func _sample_quadratic_path(t: float) -> Vector2:
	var tc := clampf(t, 0.0, 1.0)
	var p0 := point_left
	var p1 := point_peak
	var p2 := point_right
	var qc := 2.0 * p1 - 0.5 * p0 - 0.5 * p2
	var u := 1.0 - tc
	return u * u * p0 + 2.0 * u * tc * qc + tc * tc * p2


func _setup_path_curve() -> void:
	var path := get_parent() as Path2D
	if path == null:
		push_error("PathFollow2D parent must be a Path2D.")
		return
	var c := Curve2D.new()
	var n := maxi(2, path_curve_segments)
	for i in range(n + 1):
		var tt := float(i) / float(n)
		c.add_point(_sample_quadratic_path(tt), Vector2.ZERO, Vector2.ZERO)
	c.bake_interval = 4.0
	path.curve = c


## Maps [param screen_px] (viewport pixels) to [code](0..1, 0..1)[/code] inside [method Viewport.get_visible_rect].
func touch_zone_point_normalized(screen_px: Vector2) -> Vector2:
	var vp := get_viewport()
	var vr := vp.get_visible_rect()
	var sz := vr.size
	if sz.x < 0.001 or sz.y < 0.001:
		return Vector2.ZERO
	return Vector2(
		(screen_px.x - vr.position.x) / sz.x,
		(screen_px.y - vr.position.y) / sz.y
	)


func _touch_rect_clamped_to_viewport(r: Rect2) -> Rect2:
	var p := Vector2(clampf(r.position.x, 0.0, 1.0), clampf(r.position.y, 0.0, 1.0))
	var br := p + Vector2(maxf(r.size.x, 0.0001), maxf(r.size.y, 0.0001))
	br.x = clampf(br.x, 0.0, 1.0)
	br.y = clampf(br.y, 0.0, 1.0)
	return Rect2(p, br - p)


## [code]true[/code] when the point should start a path drag: Player [CollisionShape2D] hit when [member use_player_collision_shape_for_move_drag] is on, else [member touch_move_drag_rect]. HUD is checked separately by callers.
func touch_point_is_in_move_drag_zone(screen_px: Vector2) -> bool:
	if use_player_collision_shape_for_move_drag and _player_move_collision_shape_ready():
		return _world_point_in_player_move_collision(_screen_px_to_world_2d(screen_px))
	return _touch_rect_clamped_to_viewport(touch_move_drag_rect).has_point(touch_zone_point_normalized(screen_px))


## [code]true[/code] when the point is inside [member touch_fire_tap_rect] but not in the **move** region ([method touch_point_is_in_move_drag_zone]).
func touch_point_is_in_fire_tap_zone(screen_px: Vector2) -> bool:
	if touch_point_is_in_move_drag_zone(screen_px):
		return false
	var n := touch_zone_point_normalized(screen_px)
	return _touch_rect_clamped_to_viewport(touch_fire_tap_rect).has_point(n)


func _screen_px_to_world_2d(screen_px: Vector2) -> Vector2:
	var vp := get_viewport()
	return vp.get_canvas_transform().affine_inverse() * screen_px


func _player_move_collision_shape_ready() -> bool:
	var col := _get_player_collision_shape()
	if col == null or col.shape == null:
		return false
	return col.shape is RectangleShape2D or col.shape is CircleShape2D


func _get_player_collision_shape() -> CollisionShape2D:
	var player := get_node_or_null("Player") as Node2D
	if player == null:
		return null
	return player.get_node_or_null("CollisionShape2D") as CollisionShape2D


func _world_point_in_player_move_collision(world_pt: Vector2) -> bool:
	var col := _get_player_collision_shape()
	if col == null or col.shape == null:
		return false
	if col.shape is RectangleShape2D:
		var rect_shape := col.shape as RectangleShape2D
		var half := rect_shape.size * 0.5
		var xf := col.global_transform
		var poly := PackedVector2Array(
			[
				xf * Vector2(-half.x, -half.y),
				xf * Vector2(half.x, -half.y),
				xf * Vector2(half.x, half.y),
				xf * Vector2(-half.x, half.y),
			]
		)
		return Geometry2D.is_point_in_polygon(world_pt, poly)
	if col.shape is CircleShape2D:
		var circ := col.shape as CircleShape2D
		var local_pt := col.global_transform.affine_inverse() * world_pt
		return local_pt.length_squared() <= circ.radius * circ.radius
	return false


## Mirrors [method PlayerWeapon._screen_point_over_match_hud_pos]: touch is over the match HUD ([code]alkanshot_match_hud[/code]) so path drags do not fight UI / reload.
func _screen_point_over_match_hud(screen_px: Vector2) -> bool:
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
