extends Area2D

@export var data: Resource
@onready var background_image: Sprite2D = $BackgroundImage

func _ready() -> void:
	background_image.texture = data.background
	
