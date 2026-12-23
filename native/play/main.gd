extends Node
## Entry point for the play lane's build. Until the start screen exists it goes straight to the fight named in
## play/data/boot.json, so the build always opens on something playable.

func _ready() -> void:
	var boot: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://play/data/boot.json"))
	var scene: String = boot["scene"]
	print("PLAY boot -> ", scene)
	get_tree().change_scene_to_file.call_deferred(scene)
