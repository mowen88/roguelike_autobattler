extends Node2D

signal card_drag_released(card: Node2D, global_pos: Vector2)
signal discards_changed(remaining: int, max_allowed: int)
signal selection_changed(selected: Array[Node2D])
signal three_of_a_kind_matched(matched_cards: Array[Node2D])
signal joker_choice_requested(pair_keys: Array[String], pair_titles: Array[String])
signal _joker_choice_submitted(chosen_key: String)
signal start_wave_requested

const JOKER_CARD_IDS: Array[String] = ["Wild"]
const NON_MATCHABLE_IDS: Array[String] = ["Buff"]

const CARD_COLLISION_MASK: int = 1

@export var card_scene: PackedScene
@export var available_cards: Array[CardData] = []
@export var max_discards: int = 3
@export var max_hand_size: int = 6
@export var max_hand_width: float = 220.0
@export var card_spacing: float = 38.0
@export var pop_in_duration: float = 0.2
@export var card_bottom_position: float = 220.0
@export var match_move_duration: float = 0.25
@export var match_vanish_duration: float = 0.18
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
var _resolving_match: bool = false
var _runtime_weight_mods: Dictionary = {}

@onready var screen_size: Vector2 = get_viewport_rect().size


func _ready() -> void:
	await redraw_hand()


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


func reset_runtime_weights() -> void:
	_runtime_weight_mods.clear()


func set_card_weight_multiplier(card_id: StringName, mult: float) -> void:
	var entry: Dictionary = _get_weight_entry(card_id)
	entry["mult"] = maxf(0.0, mult)


func add_card_weight_bonus(card_id: StringName, delta: float) -> void:
	var entry: Dictionary = _get_weight_entry(card_id)
	entry["add"] = float(entry["add"]) + delta


func get_effective_weight(card: CardData) -> float:
	if card == null:
		return 0.0
	var entry: Dictionary = _get_weight_entry(card.id)
	var base: float = maxf(0.0, card.draw_weight)
	var mult: float = float(entry["mult"])
	var add: float = float(entry["add"])
	return maxf(0.0, base * mult + add)


func _get_weight_entry(card_id: StringName) -> Dictionary:
	if not _runtime_weight_mods.has(card_id):
		_runtime_weight_mods[card_id] = { "mult": 1.0, "add": 0.0 }
	return _runtime_weight_mods[card_id]


func _pick_weighted_card() -> CardData:
	var total_weight: float = 0.0
	var weights: Array[float] = []
	weights.resize(available_cards.size())

	for i in available_cards.size():
		var w: float = get_effective_weight(available_cards[i])
		weights[i] = w
		total_weight += w

	if total_weight <= 0.0:
		return available_cards.pick_random()

	var roll: float = randf() * total_weight
	var running: float = 0.0
	for i in available_cards.size():
		running += weights[i]
		if roll <= running:
			return available_cards[i]

	return available_cards[available_cards.size() - 1]


func redraw_hand(reset_discards: bool = true, check_matches_after: bool = true) -> void:
	if is_animating:
		return

	if reset_discards:
		discards_remaining = max_discards
		discards_changed.emit(discards_remaining, max_discards)

	var had_selection := not selected_cards.is_empty()
	selected_cards.clear()
	if had_selection:
		selection_changed.emit(selected_cards)

	hovered_card = null
	dragged_card = null
	card_dragging_active = false

	for card in hand_cards:
		if is_instance_valid(card):
			card.queue_free()
	hand_cards.clear()

	await _populate_hand()

	if check_matches_after:
		await resolve_three_of_a_kind()


func resolve_three_of_a_kind() -> void:
	if is_animating or _resolving_match:
		return

	_resolving_match = true

	while true:
		var matched_any_in_current_hand := false

		# 1. Resolve all 3-of-a-kind matches currently in hand before drawing new cards
		while true:
			var matched_cards: Array[Node2D] = await _find_three_of_a_kind_or_prompt()
			if matched_cards.size() < 3:
				break

			matched_any_in_current_hand = true
			is_animating = true
			three_of_a_kind_matched.emit(matched_cards)

			var selection_changed_in_match := false
			for card in matched_cards:
				if card in selected_cards:
					selected_cards.erase(card)
					selection_changed_in_match = true
				if hovered_card == card:
					hovered_card = null
				if dragged_card == card:
					dragged_card = null
					card_dragging_active = false
				if is_instance_valid(card):
					card.z_index = 20
					card.modulate.a = 1.0

			if selection_changed_in_match:
				selection_changed.emit(selected_cards)

			var center_screen_pos: Vector2 = get_viewport_rect().size * 0.5
			var target_global_pos: Vector2 = get_canvas_transform().affine_inverse() * center_screen_pos

			# Tween matched cards to the centre of the screen
			var move_tween := create_tween()
			move_tween.set_parallel(true)
			move_tween.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
			for card in matched_cards:
				if is_instance_valid(card):
					move_tween.tween_property(card, "global_position", target_global_pos, match_move_duration)
			await move_tween.finished

			# Tween x scale to 0 so they disappear
			var vanish_tween := create_tween()
			vanish_tween.set_parallel(true)
			vanish_tween.set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
			for card in matched_cards:
				if is_instance_valid(card):
					vanish_tween.tween_property(card, "scale:x", 0.0, match_vanish_duration)
			await vanish_tween.finished

			# Remove and free only the matched cards; keep the rest of hand_cards intact
			for card in matched_cards:
				hand_cards.erase(card)
				if is_instance_valid(card):
					card.queue_free()

			# Bunch remaining hand cards into their new indices before checking again
			await _bunch_hand_cards()
			is_animating = false

		# 2. Only spawn replacement cards once no more matches exist in the current hand
		if not matched_any_in_current_hand:
			break

		if hand_cards.size() < max_hand_size:
			await _populate_hand()
		else:
			break

	is_animating = false
	_resolving_match = false


func _find_three_of_a_kind_or_prompt() -> Array[Node2D]:
	var buckets: Dictionary = {} # String -> Array[Node2D]
	var jokers: Array[Node2D] = []

	for card in hand_cards:
		if not is_instance_valid(card):
			continue

		var key: String = _get_card_match_key(card)
		# Skip empty IDs and Buff cards completely
		if key.is_empty() or key in NON_MATCHABLE_IDS:
			continue

		if key in JOKER_CARD_IDS:
			jokers.append(card)
			continue

		if not buckets.has(key):
			buckets[key] = []
		buckets[key].append(card)

		# 1. Exact 3-of-a-kind takes priority without consuming a Joker
		if buckets[key].size() == 3:
			var exact_match: Array[Node2D] = []
			for c in buckets[key]:
				exact_match.append(c as Node2D)
			return exact_match

	# 2. No natural 3-of-a-kind found; check if we have a Joker + at least one pair
	if jokers.is_empty():
		return []

	var pair_keys: Array[String] = []
	for key in buckets.keys():
		if (buckets[key] as Array).size() >= 2:
			pair_keys.append(key)

	if pair_keys.is_empty():
		# Optional: if 2+ Jokers exist with no pairs, let 2 Jokers pair with a single unit card
		if jokers.size() >= 2 and not buckets.is_empty():
			var single_keys: Array[String] = []
			for key in buckets.keys():
				single_keys.append(key)

			if single_keys.size() == 1:
				var single_group: Array = buckets[single_keys[0]]
				return [single_group[0] as Node2D, jokers[0], jokers[1]]

			is_animating = true
			var chosen_single: String = await _prompt_joker_pair_choice(single_keys, buckets)
			var chosen_single_group: Array = buckets[chosen_single]
			return [chosen_single_group[0] as Node2D, jokers[0], jokers[1]]

		return []

	# Only 1 pair in hand -> auto-complete with the first Joker
	if pair_keys.size() == 1:
		var chosen_group: Array = buckets[pair_keys[0]]
		return [chosen_group[0] as Node2D, chosen_group[1] as Node2D, jokers[0]]

	# 2+ pairs in hand -> pause input and prompt player to choose which pair to complete
	is_animating = true
	var chosen_key: String = await _prompt_joker_pair_choice(pair_keys, buckets)
	var selected_group: Array = buckets[chosen_key]
	return [selected_group[0] as Node2D, selected_group[1] as Node2D, jokers[0]]


func _get_card_match_key(card: Node2D) -> String:
	var data: Variant = card.get("card_data")
	if data is CardData:
		return String((data as CardData).id)
	return ""


func discard_card(card: Node2D) -> void:
	if is_animating or discards_remaining <= 0 or not is_instance_valid(card):
		return
	var idx := hand_cards.find(card)
	if idx != -1:
		await _delete_cards_at([idx])

func discard_selected_cards() -> void:
	if is_animating or selected_cards.is_empty() or discards_remaining <= 0:
		return

	var ordered_candidates: Array[Node2D] = []
	for card in selected_cards:
		if is_instance_valid(card) and not is_buff_card(card):
			ordered_candidates.append(card)
	for card in selected_cards:
		if is_instance_valid(card) and is_buff_card(card):
			ordered_candidates.append(card)

	var count_to_discard := mini(ordered_candidates.size(), discards_remaining)
	var indices_to_delete: Array[int] = []
	var selection_changed_in_discard := false

	for i in count_to_discard:
		var card: Node2D = ordered_candidates[i]
		var idx := hand_cards.find(card)
		if idx != -1 and idx not in indices_to_delete:
			indices_to_delete.append(idx)
		if card in selected_cards:
			selected_cards.erase(card)
			selection_changed_in_discard = true

	if selection_changed_in_discard:
		selection_changed.emit(selected_cards)

	if not indices_to_delete.is_empty():
		await _delete_cards_at(indices_to_delete)

func submit_joker_choice(chosen_key: String) -> void:
	_joker_choice_submitted.emit(chosen_key)


func _prompt_joker_pair_choice(pair_keys: Array[String], buckets: Dictionary) -> String:
	var pair_titles: Array[String] = []
	for key in pair_keys:
		var sample_card: Node2D = buckets[key][0]
		var data: Variant = sample_card.get("card_data")
		var label_text: String = key.capitalize()
		if data is CardData and not (data as CardData).title_string.is_empty():
			label_text = (data as CardData).title_string
		pair_titles.append(label_text)

	joker_choice_requested.emit(pair_keys, pair_titles)
	var chosen_key: String = await _joker_choice_submitted
	return chosen_key


func select_card(card: Node2D) -> void:
	if is_animating or not is_instance_valid(card):
		return

	var is_already_selected := card in selected_cards

	if not is_already_selected and not is_buff_card(card):
		var non_buff_selected_count := 0
		for selected in selected_cards:
			if is_instance_valid(selected) and not is_buff_card(selected):
				non_buff_selected_count += 1

		if non_buff_selected_count >= discards_remaining:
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
	selection_changed.emit(selected_cards)

func is_buff_card(card: Node2D) -> bool:
	if not is_instance_valid(card):
		return false
	var data: Variant = card.get("card_data")
	if data is CardData:
		return String((data as CardData).id) in NON_MATCHABLE_IDS
	return false


func consume_buff_cards(cards: Array[Node2D]) -> void:
	if is_animating or cards.is_empty():
		return

	var indices_to_remove: Array[int] = []
	for card in cards:
		if not is_instance_valid(card):
			continue
		var idx := hand_cards.find(card)
		if idx != -1 and idx not in indices_to_remove:
			indices_to_remove.append(idx)

	if indices_to_remove.is_empty():
		return

	indices_to_remove.sort()
	indices_to_remove.reverse()

	var selection_changed_in_consume := false
	for idx in indices_to_remove:
		var card: Node2D = hand_cards[idx]
		if hovered_card == card:
			hovered_card = null
		if dragged_card == card:
			dragged_card = null
			card_dragging_active = false
		if card in selected_cards:
			selected_cards.erase(card)
			selection_changed_in_consume = true
		hand_cards.remove_at(idx)
		if is_instance_valid(card):
			card.queue_free()

	if selection_changed_in_consume:
		selection_changed.emit(selected_cards)

	await _populate_hand()
	await resolve_three_of_a_kind()


func _get_slot_x(index: int, total_count: int) -> float:
	if total_count <= 1:
		return 0.0
	var ideal_span: float = float(total_count - 1) * card_spacing
	var span: float = minf(ideal_span, maxf(0.0, max_hand_width))
	var step: float = span / float(total_count - 1)
	return float(index) * step


func _get_slot_position(index: int, total_count: int, lift_y: float = 0.0) -> Vector2:
	return Vector2(_get_slot_x(index, total_count), lift_y)


func return_card_to_hand(card: Node2D) -> void:
	if not is_instance_valid(card):
		return
	var idx := hand_cards.find(card)
	if idx == -1:
		return
	var lift_y := -absf(selected_card_lift) if card in selected_cards else 0.0
	card.position = _get_slot_position(idx, hand_cards.size(), lift_y)


func _get_card_rest_global_pos(card: Node2D) -> Vector2:
	var idx := hand_cards.find(card)
	if idx == -1:
		return card.global_position
	var lift_y := -absf(selected_card_lift) if card in selected_cards else 0.0
	return global_position + _get_slot_position(idx, hand_cards.size(), lift_y)


func _bunch_hand_cards() -> void:
	var count := hand_cards.size()
	var last_bunch_tween: Tween = null
	for i in count:
		var card: Node2D = hand_cards[i]
		if not is_instance_valid(card):
			continue
		var lift_y := -absf(selected_card_lift) if card in selected_cards else 0.0
		var slot_pos := _get_slot_position(i, count, lift_y)
		if not card.position.is_equal_approx(slot_pos):
			var bunch_tween := create_tween()
			bunch_tween.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
			bunch_tween.tween_property(card, "position", slot_pos, pop_in_duration)
			last_bunch_tween = bunch_tween

	if last_bunch_tween:
		await last_bunch_tween.finished


func _populate_hand() -> void:
	if is_animating:
		return

	if not card_scene or available_cards.is_empty():
		push_warning("Assign Card Scene and Available Cards on HandManager!")
		return

	is_animating = true

	var final_count := maxi(hand_cards.size(), max_hand_size)

	# 1. Bunch existing cards into their target slots for final_count
	var last_bunch_tween: Tween = null
	for i in hand_cards.size():
		var card: Node2D = hand_cards[i]
		if not is_instance_valid(card):
			continue
		var lift_y := -absf(selected_card_lift) if card in selected_cards else 0.0
		var slot_pos := _get_slot_position(i, final_count, lift_y)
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
		new_card.card_data = _pick_weighted_card().duplicate()
		add_child(new_card)

		var slot_index := hand_cards.size()
		var target_pos := _get_slot_position(slot_index, final_count, 0.0)

		new_card.position = target_pos + Vector2(0.0, card_bottom_position)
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

	var selection_changed_in_delete := false
	var removed_count := 0
	for idx in sorted_indices:
		if idx < 0 or idx >= hand_cards.size():
			continue
		var card: Node2D = hand_cards[idx]
		if hovered_card == card:
			hovered_card = null
		if dragged_card == card:
			dragged_card = null
		if card in selected_cards:
			selected_cards.erase(card)
			selection_changed_in_delete = true
		hand_cards.remove_at(idx)
		if is_instance_valid(card):
			card.queue_free()
		removed_count += 1

	if selection_changed_in_delete:
		selection_changed.emit(selected_cards)

	discards_remaining = maxi(0, discards_remaining - removed_count)
	discards_changed.emit(discards_remaining, max_discards)
	await _populate_hand()
	await resolve_three_of_a_kind()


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
