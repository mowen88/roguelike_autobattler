extends Area2D

@export var card_data: Resource

@onready var background_image: Sprite2D = $BackgroundImage
@onready var title_label: Label = $TitleLabel
@onready var description_label: Label = $DescriptionLabel
@onready var character_image: Sprite2D = $CharacterImage

var card_id: String
var draw_weight: float

func _ready() -> void:
	card_id = card_data.id if card_id else ""
	draw_weight = card_data.draw_weight if draw_weight else 0.0
	background_image.texture = card_data.background if background_image else null
	character_image.texture = card_data.character_image if background_image else null
	title_label.text = card_data.title_string if title_label else ""
	description_label.text = card_data.description_string if description_label else ""
	
