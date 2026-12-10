extends Node2D

@onready var hand_manager: Node2D = $HandManager
@onready var discard_button: Button = $DiscardButton

func _ready() -> void:
	discard_button.pressed.connect(hand_manager.discard_selected_cards)
	hand_manager.card_drag_released.connect(_on_card_drag_released)

func _on_card_drag_released(card: Node2D, global_pos: Vector2) -> void:
	
	# if not landed on a relevant character, we return and just run below return card to hand
	
	hand_manager.return_card_to_hand(card)
	
	
	
