extends Node2D

signal card_drag_released(card: Node2D, global_pos: Vector2)

const CARD_COLLISION_MASK: int = 1

@export var card_scene: PackedScene
@export var available_cards: Array[CardData] = []
@export var max_discards: int = 3
@export var max_hand_size: int = 6
@export var card_spacing: float = 38.0
@export var pop_in_duration: float = 0.2
@export var drag_threshold: float = 4.0
@export var selected_card_lift: float = 6.0

var hand_cards: Array[Node2D] = []
var selected_cards: Array[Node2D] = []
var discards_remaining: int = 0
var card_dragging_active: bool = false
var dragged_card: Node2D = null
var hovered_card: Node2D = null
var drag_offset: Vector2 = Vector2.ZERO
var drag_start_pos: Vector2 = Vector2.ZERO
var is_animating: bool = false

@onready var screen_size: Vector2 = get_viewport_rect().size


func _ready() -> void:
	redraw_hand()

func _process(_delta: float) -> void:
	if not dragged_card:
		card_dragging_active = false
		return

	var target_pos: Vector2 = get_global_mouse_position() - drag_offset

	if not card_dragging_active and target_pos.distance_to(drag_start_pos) >= drag_threshold:
		dragged_card.modulate.a = 0.75
		dragged_card.z_index = 0
		card_dragging_active = true

	if card_dragging_active:
		dragged_card.z_index = 10
		dragged_card.global_position = target_pos.clamp(Vector2.ZERO, screen_size)
	
func _input(event: InputEvent) -> void:
	# Always let an active drag release cleanly, even if a tween is running
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.is_pressed():
		if dragged_card:
			_on_card_released(dragged_card)
			return

	if is_animating:
		return

	if event is InputEventMouseMotion and not dragged_card:
		if hovered_card:
			_on_card_hover_exit(hovered_card)
			_on_card_hover_enter(hovered_card)

	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.is_pressed():
		if dragged_card == null:
			var clicked_card: Node2D = _raycast_check_for_card()
			if clicked_card:
				_on_card_pressed(clicked_card)

	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.is_pressed() and not dragged_card:
		redraw_hand()

func redraw_hand(reset_discards: bool = true) -> void:
	if is_animating:
		return
	
	if reset_discards:
		discards_remaining = max_discards
	
	selected_cards.clear()
	hovered_card = null
	dragged_card = null
	card_dragging_active = false

	for card in hand_cards:
		if is_instance_valid(card):
			card.queue_free()
	hand_cards.clear()

	_populate_hand()

func discard_selected_cards() -> void:
	if is_animating or selected_cards.is_empty() or discards_remaining <= 0:
		return

	var count_to_discard := mini(selected_cards.size(), discards_remaining)
	var indices_to_delete: Array[int] = []

	for i in count_to_discard:
		var card: Node2D = selected_cards[i]
		if not is_instance_valid(card):
			continue
		var idx := hand_cards.find(card)
		if idx != -1 and idx not in indices_to_delete:
			indices_to_delete.append(idx)

	for i in count_to_discard:
		selected_cards.remove_at(0)

	if not indices_to_delete.is_empty():
		_delete_cards_at(indices_to_delete)


func select_card(card: Node2D) -> void:
	if is_animating or not is_instance_valid(card):
		return

	var is_already_selected := card in selected_cards

	if not is_already_selected and selected_cards.size() >= mini(max_discards, discards_remaining):
		return

	is_animating = true
	var tween := create_tween()
	tween.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)

	if not is_already_selected:
		selected_cards.append(card)
		tween.tween_property(card, "position:y", -absf(selected_card_lift), 0.12)
	else:
		selected_cards.erase(card)
		tween.tween_property(card, "position:y", 0.0, 0.12)

	await tween.finished
	is_animating = false


func return_card_to_hand(card: Node2D) -> void:
	if not is_instance_valid(card):
		return
	var idx := hand_cards.find(card)
	if idx == -1:
		return
	var lift_y := -absf(selected_card_lift) if card in selected_cards else 0.0
	card.position = Vector2(idx * card_spacing, lift_y)


func _get_card_rest_global_pos(card: Node2D) -> Vector2:
	var idx := hand_cards.find(card)
	if idx == -1:
		return card.global_position
	var lift_y := -absf(selected_card_lift) if card in selected_cards else 0.0
	return global_position + Vector2(idx * card_spacing, lift_y)


func _populate_hand() -> void:
	if is_animating:
		return

	if not card_scene or available_cards.is_empty():
		push_warning("Assign Card Scene and Available Cards on HandManager!")
		return

	is_animating = true

	# 1. Bunch existing cards left into their updated slots
	var last_bunch_tween: Tween = null
	for i in hand_cards.size():
		var card: Node2D = hand_cards[i]
		if not is_instance_valid(card):
			continue
		var lift_y := -absf(selected_card_lift) if card in selected_cards else 0.0
		var slot_pos := Vector2(i * card_spacing, lift_y)
		if not card.position.is_equal_approx(slot_pos):
			var bunch_tween := create_tween()
			bunch_tween.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
			bunch_tween.tween_property(card, "position", slot_pos, pop_in_duration)
			last_bunch_tween = bunch_tween

	if last_bunch_tween:
		await last_bunch_tween.finished

	# 2. Spawn new cards into the remaining slots up to max_hand_size
	var last_spawn_tween: Tween = null
	var spawn_index := 0
	while hand_cards.size() < max_hand_size:
		var new_card: Node2D = card_scene.instantiate()
		new_card.card_data = available_cards.pick_random().duplicate()
		add_child(new_card)

		var slot_index := hand_cards.size()
		var target_pos := Vector2(slot_index * card_spacing, 0.0)

		new_card.position = target_pos + Vector2(0.0, 120.0)
		hand_cards.append(new_card)

		var tween := create_tween()
		tween.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
		tween.tween_property(new_card, "position", target_pos, pop_in_duration).set_delay(spawn_index * 0.1)
		last_spawn_tween = tween
		spawn_index += 1

	if last_spawn_tween:
		await last_spawn_tween.finished

	is_animating = false


func _delete_cards_at(indices: Array[int]) -> void:
	if is_animating:
		return

	# Sort descending so removing higher indices doesn't shift lower ones mid-loop
	var sorted_indices := indices.duplicate()
	sorted_indices.sort()
	sorted_indices.reverse()

	var removed_count := 0
	for idx in sorted_indices:
		if idx < 0 or idx >= hand_cards.size():
			continue
		var card: Node2D = hand_cards[idx]
		if hovered_card == card:
			hovered_card = null
		if dragged_card == card:
			dragged_card = null
		selected_cards.erase(card)
		hand_cards.remove_at(idx)
		if is_instance_valid(card):
			card.queue_free()
		removed_count += 1

	discards_remaining = maxi(0, discards_remaining - removed_count)
	_populate_hand()


func _raycast_check_for_card() -> Node2D:
	var space_state: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state
	var parameters: PhysicsPointQueryParameters2D = PhysicsPointQueryParameters2D.new()
	parameters.position = get_global_mouse_position()
	parameters.collide_with_areas = true
	parameters.collision_mask = CARD_COLLISION_MASK

	var results: Array[Dictionary] = space_state.intersect_point(parameters)
	if results.is_empty():
		return null

	# Picks the card actually rendered on top in the scene tree
	var top_card: Node2D = null
	for hit in results:
		var card: Node2D = hit.collider as Node2D
		if card:
			if top_card == null or card.is_greater_than(top_card):
				top_card = card

	return top_card


func _on_card_hover_enter(card: Node2D) -> void:
	card.scale = Vector2(1.1, 1.1) # Or call card.play_hover_enter()


func _on_card_hover_exit(card: Node2D) -> void:
	card.scale = Vector2.ONE # Or call card.play_hover_exit()


func _on_card_pressed(card: Node2D) -> void:
	if dragged_card != null:
		return

	dragged_card = card
	card_dragging_active = false
	drag_start_pos = _get_card_rest_global_pos(card)
	drag_offset = get_global_mouse_position() - card.global_position

func _on_card_released(card: Node2D) -> void:
	var was_dragging := card_dragging_active

	dragged_card = null
	card_dragging_active = false
	card.modulate.a = 1.0
	card.z_index = 0

	if was_dragging:
		card_drag_released.emit(card, card.global_position)
		return

	var lift_y := -absf(selected_card_lift) if card in selected_cards else 0.0
	card.global_position = Vector2(drag_start_pos.x, global_position.y + lift_y)

	select_card(card)
