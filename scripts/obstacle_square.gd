extends ObstacleRuntime

const TEXTURE := preload("res://assets/obstacle_square.png")

## Horizontal strip: frame 0 = intact, frames 1–5 = destruction (see `obstacle_square.png`).
const DESTROY_FRAME_COUNT := 6
const ANIM_IDLE := "idle"
const ANIM_DESTROY := "destroy"

@export_range(0.02, 0.4, 0.01) var destroy_frame_duration_sec: float = 0.09

var _destroying: bool = false

@onready var _anim: AnimatedSprite2D = $AnimatedSprite2D


func _ready() -> void:
	super._ready()
	_anim.sprite_frames = _build_sprite_frames()
	_anim.play(ANIM_IDLE)
	if not _anim.animation_finished.is_connected(_on_animation_finished):
		_anim.animation_finished.connect(_on_animation_finished)


func _build_sprite_frames() -> SpriteFrames:
	var tex: Texture2D = TEXTURE
	var full := tex.get_image()
	if full == null:
		push_error("ObstacleSquare: obstacle_square.png has no image data for slicing.")
		return SpriteFrames.new()
	var w: int = full.get_width()
	var h: int = full.get_height()
	var n := DESTROY_FRAME_COUNT
	var sf := SpriteFrames.new()

	sf.add_animation(ANIM_IDLE)
	sf.set_animation_loop(ANIM_IDLE, true)
	var x0_idle := int(floor(0.0 * float(w) / float(n)))
	var x1_idle := int(floor(1.0 * float(w) / float(n)))
	var idle_chunk := full.get_region(Rect2i(x0_idle, 0, x1_idle - x0_idle, h))
	sf.add_frame(ANIM_IDLE, ImageTexture.create_from_image(idle_chunk), 1.0)

	sf.add_animation(ANIM_DESTROY)
	sf.set_animation_loop(ANIM_DESTROY, false)
	for i in range(n):
		var x0 := int(floor(float(i) * float(w) / float(n)))
		var x1 := int(floor(float(i + 1) * float(w) / float(n)))
		var chunk := full.get_region(Rect2i(x0, 0, x1 - x0, h))
		sf.add_frame(ANIM_DESTROY, ImageTexture.create_from_image(chunk), destroy_frame_duration_sec)
	return sf


func _on_animation_finished() -> void:
	if not _destroying:
		return
	if _anim.animation != ANIM_DESTROY:
		return
	queue_free()


## Called by [PlayerBullet] instead of [method Node.queue_free] so this obstacle can play out.
func on_destroyed_by_bullet() -> void:
	if _destroying:
		return
	_destroying = true
	remove_from_group(GROUP_ALKANSHOT_OBSTACLE)
	# Called from bullet collision signals; defer physics property changes.
	set_deferred("collision_layer", 0)
	set_deferred("collision_mask", 0)
	set_deferred("monitoring", false)
	set_deferred("monitorable", false)
	_anim.play(ANIM_DESTROY)
