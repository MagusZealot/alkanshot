extends Area2D

@export_range(-720.0, 720.0, 1.0) var spin_degrees_per_second: float = 120.0


func _process(delta: float) -> void:
	rotation += deg_to_rad(spin_degrees_per_second) * delta
