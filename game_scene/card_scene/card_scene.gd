extends Area2D

@export var card_data: Resource

@onready var background_image: Sprite2D = $BackgroundImage
@onready var title_label: Label = $TitleLabel
@onready var description_label: Label = $DescriptionLabel
@onready var character_image: Sprite2D = $CharacterImage


func _ready() -> void:
	background_image.texture = card_data.background if background_image else null
	character_image.texture = card_data.character_image if background_image else null
	title_label.text = card_data.title_string if background_image else ""
	description_label.text = card_data.description_string if description_label else ""
	
