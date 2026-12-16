class_name CardData
extends Resource

@export var id: String
@export_range(0.0, 100.0, 0.1) var draw_weight: float = 1.0
@export var background: Texture2D
@export var title_string: String
@export var character_image: Texture2D
@export var description_string: String
