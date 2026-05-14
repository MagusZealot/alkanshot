extends "res://scripts/player_face_mouse.gd"

## Drives [AnimatedSprite2D] [code]idle[/code] / [code]shoot[/code] cycles when [PlayerWeapon] fires.

@onready var _sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var _weapon: PlayerWeapon = $Weapon


func _ready() -> void:
	if _sprite != null:
		_sprite.play(&"idle")
		if not _sprite.animation_finished.is_connected(_on_sprite_animation_finished):
			_sprite.animation_finished.connect(_on_sprite_animation_finished)
	if _weapon != null and not _weapon.projectile_fired.is_connected(_on_projectile_fired):
		_weapon.projectile_fired.connect(_on_projectile_fired)


func _on_projectile_fired() -> void:
	if _sprite == null or _sprite.sprite_frames == null:
		return
	if not _sprite.sprite_frames.has_animation(&"shoot"):
		return
	_sprite.play(&"shoot")


func _on_sprite_animation_finished() -> void:
	if _sprite == null:
		return
	if _sprite.animation == &"shoot":
		_sprite.play(&"idle")
