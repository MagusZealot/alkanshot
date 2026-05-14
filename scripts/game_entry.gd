extends Node

const MAIN_SCENE := "res://scenes/alkan_shot_main.tscn"
const COUNTDOWN_SCENE := preload("res://scenes/countdown_screen.tscn")


func _ready() -> void:
	var cd := COUNTDOWN_SCENE.instantiate()
	add_child(cd)
	cd.countdown_finished.connect(_on_countdown_finished, CONNECT_ONE_SHOT)
	cd.start_countdown()


func _on_countdown_finished() -> void:
	get_tree().change_scene_to_file(MAIN_SCENE)
