class_name ReloadButton
extends Control

signal reload_pressed

## [member AnimatedSprite2D.animation] used when the reload offer is available (clickable).
@export var animation_clickable: StringName = &"enabled"
## [member AnimatedSprite2D.animation] used when the offer is hidden or after purchase.
@export var animation_unavailable: StringName = &"disabled"

## Minimum ammo count at or below which the buy offer is shown (paired with [member RELOAD_OFFER_STARTING_FRACTION]).
const RELOAD_OFFER_MIN_COUNT := 20
## Portion of starting ammo used to compute the other threshold: [code]ceil(starting * fraction)[/code].
const RELOAD_OFFER_STARTING_FRACTION := 0.1

var _disabled: bool = true

@onready var _sprite: AnimatedSprite2D = $AnimatedSprite2D


## When [code]true[/code], shows [member animation_unavailable] and ignores mouse input.
var disabled: bool:
	get:
		return _disabled
	set(value):
		if _disabled == value:
			return
		_disabled = value
		_sync_affordance()


## Enables the button when [param current_ammo] is at or below [code]max(RELOAD_OFFER_MIN_COUNT, ceil(starting_ammo * RELOAD_OFFER_STARTING_FRACTION))[/code].
func update_reload_availability(current_ammo: int, starting_ammo: int) -> void:
	var start := maxi(0, starting_ammo)
	var from_starting := ceili(float(start) * RELOAD_OFFER_STARTING_FRACTION)
	var threshold := maxi(RELOAD_OFFER_MIN_COUNT, from_starting)
	disabled = current_ammo > threshold


## Direct enable/disable (e.g. external UI). Prefer [method update_reload_availability] for ammo-driven rules.
func set_reload_enabled(enabled: bool) -> void:
	disabled = not enabled


func _ready() -> void:
	_validate_sprite_frames()
	_update_custom_minimum_from_sprite()
	_sync_affordance()
	if not resized.is_connected(_on_resized):
		resized.connect(_on_resized)
	call_deferred("_on_resized")


func _validate_sprite_frames() -> void:
	if _sprite.sprite_frames == null:
		push_error("ReloadButton: AnimatedSprite2D needs SpriteFrames (set in reload_button.tscn).")
		return
	var sf := _sprite.sprite_frames
	if not sf.has_animation(animation_clickable):
		push_error(
			"ReloadButton: SpriteFrames missing animation '%s' (export animation_clickable)."
			% String(animation_clickable)
		)
	if not sf.has_animation(animation_unavailable):
		push_error(
			"ReloadButton: SpriteFrames missing animation '%s' (export animation_unavailable)."
			% String(animation_unavailable)
		)


## Sets [member Control.custom_minimum_size] from the first frame of [member animation_clickable] so HUD layout matches art.
func _update_custom_minimum_from_sprite() -> void:
	if _sprite.sprite_frames == null:
		return
	if not _sprite.sprite_frames.has_animation(animation_clickable):
		return
	var tex := _sprite.sprite_frames.get_frame_texture(animation_clickable, 0)
	if tex == null:
		return
	custom_minimum_size = tex.get_size()


func _sync_affordance() -> void:
	if not is_node_ready() or _sprite == null or _sprite.sprite_frames == null:
		return
	if not _sprite.sprite_frames.has_animation(animation_clickable):
		return
	if not _sprite.sprite_frames.has_animation(animation_unavailable):
		return
	_sprite.animation = animation_unavailable if _disabled else animation_clickable
	_sprite.frame = 0
	_sprite.stop()
	mouse_filter = Control.MOUSE_FILTER_IGNORE if _disabled else Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = (
		Control.CURSOR_ARROW if _disabled else Control.CURSOR_POINTING_HAND
	)


func _on_resized() -> void:
	if _sprite == null:
		return
	_sprite.position = size * 0.5


func _gui_input(event: InputEvent) -> void:
	if _disabled:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			accept_event()
			_on_pressed()
	elif event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			accept_event()
			_on_pressed()


func _on_pressed() -> void:
	if _disabled:
		return
	disabled = true
	reload_pressed.emit()
