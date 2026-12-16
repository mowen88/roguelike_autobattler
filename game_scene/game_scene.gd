extends Node2D

signal wave_started

@onready var hand_manager: Node2D = $HandManager
@onready var choice_container: HBoxContainer = $UICanvas/ChoiceContainer
@onready var play_button: Button = $UICanvas/PlayButton
@onready var discard_button: Button = $UICanvas/DiscardButton
@onready var discards_label: Label = $UICanvas/DiscardsLabel
@onready var advance_button: Button = $UICanvas/AdvanceButton

func _ready() -> void:
	choice_container.visible = false
	play_button.disabled = true

	hand_manager.joker_choice_requested.connect(_on_joker_choice_requested)
	hand_manager.card_drag_released.connect(_on_card_drag_released)
	hand_manager.discards_changed.connect(_on_discards_changed)
	hand_manager.selection_changed.connect(_on_selection_changed)

	discard_button.pressed.connect(hand_manager.discard_selected_cards)
	play_button.pressed.connect(_on_play_button_pressed)
	advance_button.pressed.connect(_on_advance_button_pressed)

	_on_discards_changed(hand_manager.discards_remaining, hand_manager.max_discards)
	_refresh_action_buttons()


func _on_discards_changed(remaining: int, max_allowed: int) -> void:
	discards_label.text = "Discards left: %d/%d" % [remaining, max_allowed]
	_refresh_action_buttons()

func _on_selection_changed(_selected: Array[Node2D]) -> void:
	_refresh_action_buttons()

func _on_advance_button_pressed() -> void:
	if hand_manager.is_animating:
		return

	advance_button.disabled = true
	hand_manager.start_wave_requested.emit()
	wave_started.emit()

	# Placeholder until autobattle phase is wired in: redraw hand for the next wave
	await hand_manager.redraw_hand()
	advance_button.disabled = false

func _on_joker_choice_requested(pair_keys: Array[String], pair_titles: Array[String]) -> void:
	for child in choice_container.get_children():
		child.queue_free()

	choice_container.visible = true

	for i in pair_keys.size():
		var btn := Button.new()
		btn.text = "Complete %s" % pair_titles[i]
		var key_copy: String = pair_keys[i]
		btn.pressed.connect(func() -> void:
			choice_container.visible = false
			for child in choice_container.get_children():
				child.queue_free()
			hand_manager.submit_joker_choice(key_copy)
		)
		choice_container.add_child(btn)

func _refresh_action_buttons() -> void:
	var rem: int = hand_manager.discards_remaining
	discard_button.disabled = rem <= 0
	play_button.disabled = false
	
func _on_card_drag_released(card: Node2D, global_pos: Vector2) -> void:
	if not is_instance_valid(card):
		return

	var screen_pos: Vector2 = get_viewport().get_canvas_transform() * global_pos
	var discard_rect: Rect2 = discard_button.get_global_rect().grow(2.0)
	var play_rect: Rect2 = play_button.get_global_rect().grow(2.0)

	if play_rect.has_point(screen_pos):
		if not hand_manager.is_buff_card(card):
			hand_manager.return_card_to_hand(card)
			return
		if hand_manager.is_animating:
			hand_manager.return_card_to_hand(card)
			return
		await _activate_buff_cards([card])
		return

	if discard_rect.has_point(screen_pos) and not discard_button.disabled:
		await hand_manager.discard_card(card)
		return

	hand_manager.return_card_to_hand(card)

func _on_play_button_pressed() -> void:
	if hand_manager.is_animating:
		return

	# Snapshot selection before consuming cards so the loop stays safe
	var buffs_to_play: Array[Node2D] = hand_manager.selected_cards.duplicate()
	if buffs_to_play.is_empty():
		return

	await _activate_buff_cards(buffs_to_play)


func _activate_buff_cards(cards: Array[Node2D]) -> void:
	var valid_buffs: Array[Node2D] = []
	for card in cards:
		if not is_instance_valid(card) or not hand_manager.is_buff_card(card):
			continue

		valid_buffs.append(card)

		# TODO(buffs): Activate buff effect for `card` here (e.g., unit stat boost,
		# extra discard, draw weight tweak, or combat modifier).
		print("Activating buff card: ", card.get("card_data"))

	if valid_buffs.is_empty():
		return

	await hand_manager.consume_buff_cards(valid_buffs)
	_refresh_action_buttons()
