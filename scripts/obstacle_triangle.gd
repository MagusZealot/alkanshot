extends ObstacleRuntime

## Uses the `SpriteFrames` authored in `obstacle_triangle.tscn`.
const ANIM_IDLE := "default"
const ANIM_DESTROY := "explode"

var _destroying: bool = false

@onready var _anim: AnimatedSprite2D = $AnimatedSprite2D


func _ready() -> void:
	super._ready()
	if _anim.sprite_frames != null:
		# Ensure the destroy animation can finish (signal won't fire on looping anims).
		_anim.sprite_frames = _anim.sprite_frames.duplicate(true)
		if _anim.sprite_frames.has_animation(ANIM_DESTROY):
			_anim.sprite_frames.set_animation_loop(ANIM_DESTROY, false)
	_anim.play(ANIM_IDLE)
	if not _anim.animation_finished.is_connected(_on_animation_finished):
		_anim.animation_finished.connect(_on_animation_finished)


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
