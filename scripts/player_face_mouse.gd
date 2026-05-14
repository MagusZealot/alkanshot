extends Area2D

## Rotates the player ship to face the aim point: mouse on desktop; on touchscreens only touches in the parent [PathFollow2D] script’s fire-tap zone steer aim so the move strip can slide without aiming. When no aim touch is active, aim does not follow emulated mouse.

@export_category("Aiming")
## Added to the aim vector angle so sprite “forward” matches your art ([code]0°[/code] = +X). Default [code]90°[/code] = art facing up ([code]−Y[/code]).
@export_range(-360.0, 360.0, 0.5, "suffix:°") var aim_rotation_offset_deg: float = 90.0

var _last_fire_direction: Vector2 = Vector2.RIGHT
var _touch_aim_screen_pos: Vector2 = Vector2.ZERO
var _touch_aim_active: bool = false
var _touch_index: int = -1


func _unhandled_input(event: InputEvent) -> void:
	if Engine.is_editor_hint():
		return
	if not DisplayServer.is_touchscreen_available():
		return

	if event is InputEventScreenTouch:
		_handle_screen_touch(event as InputEventScreenTouch)
	elif event is InputEventScreenDrag:
		_handle_screen_drag(event as InputEventScreenDrag)


func _is_screen_in_aim_zone(screen_pos: Vector2) -> bool:
	var pf := get_parent()
	if pf != null and pf.has_method("touch_point_is_in_fire_tap_zone"):
		return bool(pf.call("touch_point_is_in_fire_tap_zone", screen_pos))
	var vp := get_viewport()
	var h: float = vp.get_visible_rect().size.y
	if h < 1.0:
		return false
	return screen_pos.y < h * 0.6


func _handle_screen_touch(e: InputEventScreenTouch) -> void:
	if e.pressed:
		if not _is_screen_in_aim_zone(e.position):
			return
		_touch_index = e.index
		_touch_aim_active = true
		_touch_aim_screen_pos = e.position
	elif e.index == _touch_index:
		_touch_aim_active = false
		_touch_index = -1


func _handle_screen_drag(d: InputEventScreenDrag) -> void:
	if _touch_aim_active and d.index == _touch_index:
		_touch_aim_screen_pos = d.position


func _process(_delta: float) -> void:
	if Engine.is_editor_hint():
		return
	var aim_world_pos := _get_aim_world_position()
	_update_rotation_from_aim(aim_world_pos)


func _get_aim_world_position() -> Vector2:
	if DisplayServer.is_touchscreen_available():
		if _touch_aim_active:
			return get_viewport().get_canvas_transform().affine_inverse() * _touch_aim_screen_pos
		# Do not use emulated mouse while dragging in the move band only — it would steer the cannon.
		return global_position + _last_fire_direction * 1000.0
	return get_global_mouse_position()


func _update_rotation_from_aim(aim_world_pos: Vector2) -> void:
	var raw := aim_world_pos - global_position
	var aim := raw
	if aim.length_squared() < 0.0001:
		aim = _last_fire_direction
	else:
		if aim.y > 0.0:
			aim = Vector2(aim.x, 0.0)
		if aim.length_squared() < 0.0001:
			aim = Vector2(signf(_last_fire_direction.x) if absf(_last_fire_direction.x) > 0.001 else 1.0, 0.0)
		aim = aim.normalized()
	_last_fire_direction = aim
	rotation = aim.angle() + deg_to_rad(aim_rotation_offset_deg)


## Normalized world-space direction from this ship toward the current aim (upper half-plane). Use with [PlayerWeapon] / bullets.
func get_fire_direction() -> Vector2:
	return _last_fire_direction
