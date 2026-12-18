extends CanvasLayer
## Autoload singleton -- register as "CardAnimator". Animates a CardUI
## flying from one place to another (hand-to-hand, or dealt off a
## Deck), with two independent optional flourishes:
##   - spin: a decorative 2D rotation of the card itself during the
##     flight (cheap -- it's the existing baked texture rotating in
##     the screen plane, no render rig needed).
##   - flip: a real face-down/face-up reveal, done by calling the
##     CardUI's own flip() (which borrows a CardRenderRig for the
##     duration and cleans up after itself), running concurrently with
##     the flight tween.
##
## Multiple cards can animate at once: each move_card()/deal_from_deck()
## call is fully self-contained, so just don't await one before
## starting the next (move_cards()/deal_cards() do this for you, with
## an optional stagger for a natural "dealing" cascade).

func _ready() -> void:
	layer = 95 # above normal UI; below DragManager's live-drag ghost (100)

## Cards currently in flight toward each hand but not yet actually
## added to it. Without this, several cards dispatched close together
## (e.g. deal_cards() with stagger < duration) all read the same
## to_hand.get_card_count() and target the identical slot, since none
## of them have landed yet -- they'd converge on one spot instead of
## spreading into consecutive slots.
var _pending_counts: Dictionary = {} # HandContainer -> int

## Moves `card` (an already-visible CardUI, currently a child of
## `from_hand`) to `to_hand`, animating the transit. Returns once the
## card has been added to to_hand and settled into its layout slot.
##
## spin: number of full 360-degree rotations during the flight (0 = none,
##   plain straight-line move).
## flip: if true, the card turns from its current face to the opposite
##   face partway through the flight.
## duration: flight time in seconds.
func move_card(card: CardUI, from_hand: HandContainer, to_hand: HandContainer,
		spin: float = 0.0, flip: bool = false, duration: float = 0.5) -> void:
	if not from_hand.get_cards().has(card):
		return

	var start_global: Vector2 = card.global_position
	from_hand.remove_card(card)
	await _fly(card, start_global, to_hand, spin, flip, duration)

## Moves several cards from one hand to another, with a small stagger
## between each dispatch so they don't move in perfect lockstep. Every
## card except the last is fire-and-forget (stagger only); the last is
## fully awaited so a caller chaining another animation right after
## this one doesn't visually overlap with cards still mid-flight.
func move_cards(cards: Array[CardUI], from_hand: HandContainer, to_hand: HandContainer,
		spin: float = 0.0, flip: bool = false, duration: float = 0.5,
		stagger: float = 0.08) -> void:
	for i in cards.size():
		var is_last: bool = i == cards.size() - 1
		if is_last:
			await move_card(cards[i], from_hand, to_hand, spin, flip, duration)
		else:
			move_card(cards[i], from_hand, to_hand, spin, flip, duration)
			if stagger > 0.0:
				await get_tree().create_timer(stagger).timeout

## Hand-to-hand equivalent of deal_from_deck(): takes the top card off
## `from_hand` (the most recently added -- also the frontmost/rendered-
## on-top card under every layout mode) and animates it flying into
## `to_hand`. Just move_card() with the card picked for you. Returns
## null if from_hand is empty.
##
## NOTE: for a real Deck, use deal_from_deck()/deal_cards() instead --
## this one only ever sees a hand's actual CardUI children, not a
## Deck's internal (mostly-not-instantiated) draw pile, so calling it
## on a Deck would only ever be able to pull from its visible peek
## cards and wouldn't update its draw pile data.
func deal_from_hand(from_hand: HandContainer, to_hand: HandContainer,
		spin: float = 0.0, flip: bool = false, duration: float = 0.5) -> CardUI:
	var cards: Array[CardUI] = from_hand.get_cards()
	if cards.is_empty():
		return null
	var card: CardUI = cards.back()
	await move_card(card, from_hand, to_hand, spin, flip, duration)
	return card

## Hand-to-hand equivalent of deal_cards(): deals `count` cards off the
## top of `from_hand` into `to_hand`, staggered. Stops early (without
## erroring) if from_hand runs out. Same Deck caveat as deal_from_hand().
##
## Every card except the last is dispatched fire-and-forget (staggered
## by `stagger`), preserving the overlapping look within this one deal
## -- but the LAST card is fully awaited before this function returns,
## so a caller doing `await deal_cards_from_hand(...)` then starting a
## DIFFERENT deal right after doesn't visually overlap with cards still
## mid-flight from this one (dispatch-only completion, which is all
## the per-card stagger timer guarantees, was the actual bug behind
## "flying from the wrong place" reports that turned out to be a
## previous phase's cards still landing).
func deal_cards_from_hand(from_hand: HandContainer, to_hand: HandContainer, count: int,
		spin: float = 0.0, flip: bool = false, duration: float = 0.5,
		stagger: float = 0.15) -> void:
	for i in count:
		if from_hand.get_card_count() == 0:
			return
		var is_last: bool = i == count - 1
		if is_last:
			await deal_from_hand(from_hand, to_hand, spin, flip, duration)
		else:
			deal_from_hand(from_hand, to_hand, spin, flip, duration)
			if stagger > 0.0:
				await get_tree().create_timer(stagger).timeout

## Draws the top card off `deck` and animates it flying (from the
## deck's own position) into `to_hand`. Returns the CardUI once it's
## settled, or null if the deck was empty.
func deal_from_deck(deck: Deck, to_hand: HandContainer,
		spin: float = 0.0, flip: bool = false, duration: float = 0.5) -> CardUI:
	var card: CardUI = deck.draw_card()
	if card == null:
		return null
	await fly_from_deck(card, deck, to_hand, spin, flip, duration)
	return card

## Same flight as deal_from_deck(), but for a card you already pulled
## yourself -- e.g. via deck.draw_matching()/draw_specific() rather
## than the top card. `card` should not be parented anywhere yet
## (fresh out of draw_matching()/draw_specific()/draw_card()).
func fly_from_deck(card: CardUI, deck: Deck, to_hand: HandContainer,
		spin: float = 0.0, flip: bool = false, duration: float = 0.5) -> void:
	await _fly(card, deck.global_position, to_hand, spin, flip, duration)

## The "I already have the cards" counterpart to deal_cards(): flies a
## whole list of already-drawn cards (e.g. from
## deck.draw_all_of_rank()/draw_all_matching()) into `to_hand`,
## staggered, instead of drawing `count` fresh ones off the top itself.
## Every card except the last is fire-and-forget; the last is fully
## awaited before this returns -- same reasoning as deal_cards()/
## deal_cards_from_hand()/move_cards(): keeps the overlapping look
## within this batch without it bleeding into whatever you await next.
func fly_cards_from_deck(cards: Array[CardUI], deck: Deck, to_hand: HandContainer,
		spin: float = 0.0, flip: bool = false, duration: float = 0.5,
		stagger: float = 0.15) -> void:
	for i in cards.size():
		var is_last: bool = i == cards.size() - 1
		if is_last:
			await fly_from_deck(cards[i], deck, to_hand, spin, flip, duration)
		else:
			fly_from_deck(cards[i], deck, to_hand, spin, flip, duration)
			if stagger > 0.0:
				await get_tree().create_timer(stagger).timeout

## Deals `count` cards off `deck` into `to_hand`, staggered. Stops
## early (without erroring) if the deck runs out. Same "last card fully
## awaited" behavior as deal_cards_from_hand() -- see its doc comment.
func deal_cards(deck: Deck, to_hand: HandContainer, count: int,
		spin: float = 0.0, flip: bool = false, duration: float = 0.5,
		stagger: float = 0.15) -> void:
	for i in count:
		if deck.is_empty():
			return
		var is_last: bool = i == count - 1
		if is_last:
			await deal_from_deck(deck, to_hand, spin, flip, duration)
		else:
			deal_from_deck(deck, to_hand, spin, flip, duration)
			if stagger > 0.0:
				await get_tree().create_timer(stagger).timeout

## Shared flight logic: reparents `card` into this overlay layer at
## `start_global`, flies it to wherever to_hand's layout says the next
## (reserved, not just currently-occupied) card slot is, then hands it
## off to to_hand for real.
## Flies `card` (an already-visible CardUI, currently in `from_hand`)
## into its designated slot in `foundation` -- the card's RANK decides
## where it lands, not insertion order. Returns false immediately, no
## animation, if the card's suit doesn't match the foundation or that
## slot's already filled. On success, the flown node is discarded once
## it arrives -- the foundation reveals the play through its OWN
## always-present slot CardUI (see SuitFoundation), the same "hand off
## data, discard the traveling node" pattern Deck.receive_card() uses.
func play_into_foundation(card: CardUI, from_hand: HandContainer,
		foundation: SuitFoundation, duration: float = 0.4) -> bool:
	if card.card_data == null or card.card_data.suit != foundation.suit:
		return false
	if not foundation.is_slot_empty(card.card_data.rank):
		return false

	var card_data: Card = card.card_data
	var start_global: Vector2 = card.global_position
	var start_rotation: float = card.rotation
	from_hand.remove_card(card)

	var prev_mouse_filter: int = card.mouse_filter
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.clear_hover()
	if card.get_parent():
		card.get_parent().remove_child(card)
	add_child(card)
	card.global_position = start_global
	# from_hand might be a rotated layout (e.g. _player's FAN_CIRCULAR)
	# -- every other flight function resets rotation to 0 once landed;
	# this one never did, so a card played straight from a fanned hand
	# kept its fan-angle tilt for the whole flight into the foundation.
	card.rotation = start_rotation

	var target_global: Vector2 = foundation.get_slot_global_position(card_data.rank)
	var tween: Tween = create_tween()
	tween.set_parallel(true)
	tween.tween_property(card, "global_position", target_global, duration) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if start_rotation != 0.0:
		tween.tween_property(card, "rotation", 0.0, duration) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	await tween.finished

	card.rotation = 0.0
	foundation.fill_slot(card_data)
	card.mouse_filter = prev_mouse_filter
	card.queue_free()
	return true

## Trashes every played card in `foundation` (reverting its slots to
## shadows immediately) and flies each one, staggered, into `to_hand`
## -- e.g. the Trash penalty: move a foundation's plays to the
## dealer's face-card discard, face DOWN. face_up defaults to true
## (matching earlier behavior); pass false when the destination is
## meant to hide them, like a face-down discard pile. Every card
## except the last is fire-and-forget; the last is fully awaited
## before this returns, same reasoning as deal_cards().
func trash_foundation_to_hand(foundation: SuitFoundation, to_hand: HandContainer,
		duration: float = 0.4, stagger: float = 0.1, face_up: bool = true) -> void:
	var ranks_to_trash: Array = []
	for rank in SuitFoundation.RANK_ORDER:
		if not foundation.is_slot_empty(rank):
			ranks_to_trash.append(rank)

	for i in ranks_to_trash.size():
		var rank = ranks_to_trash[i]
		var start_global: Vector2 = foundation.get_slot_global_position(rank)
		var data: Card = foundation.trash_slot(rank)
		if data == null:
			continue

		var card_ui: CardUI = CardUI.new()
		card_ui.set_card(data, foundation.art, face_up)

		var is_last: bool = i == ranks_to_trash.size() - 1
		if is_last:
			await _fly(card_ui, start_global, to_hand, 0.0, false, duration)
		else:
			_fly(card_ui, start_global, to_hand, 0.0, false, duration)
			if stagger > 0.0:
				await get_tree().create_timer(stagger).timeout

func _fly(card: CardUI, start_global: Vector2, to_hand: HandContainer,
		spin: float, flip: bool, duration: float) -> void:
	var prev_mouse_filter: int = card.mouse_filter
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.clear_hover() # see clear_hover()'s doc comment -- mouse_filter
	# alone won't fire mouse_exited if this card was already hovered

	if card.get_parent():
		card.get_parent().remove_child(card)
	add_child(card)
	card.global_position = start_global

	# Reserve a slot ahead of any card(s) already in flight to this
	# hand, so concurrent arrivals spread into consecutive positions
	# instead of all aiming at the same spot.
	var pending: int = _pending_counts.get(to_hand, 0)
	_pending_counts[to_hand] = pending + 1
	var index: int = to_hand.get_card_count() + pending
	var hypothetical_count: int = index + 1

	var target_local: Vector2 = to_hand.get_layout_position_for_index(index, hypothetical_count)
	var target_global: Vector2 = to_hand.global_position + target_local

	if flip:
		card.flip(duration) # fire-and-forget -- owns its own rig/cleanup

	# Round to a whole number of turns -- a fractional spin (e.g. 1.37)
	# would land the card mid-rotation, and the hard "rotation = 0.0"
	# reset below would then visibly snap it the rest of the way
	# instead of the turn completing smoothly. Rounding to zero still
	# counts as "spin was requested" -> bump to one full turn rather
	# than silently doing nothing.
	var whole_spins: float = roundf(spin)
	if spin != 0.0 and whole_spins == 0.0:
		whole_spins = 1.0 if spin > 0.0 else -1.0

	var tween: Tween = create_tween()
	tween.set_parallel(true)
	tween.tween_property(card, "global_position", target_global, duration) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if whole_spins != 0.0:
		tween.tween_property(card, "rotation", card.rotation + TAU * whole_spins, duration) \
			.set_trans(Tween.TRANS_LINEAR)
	await tween.finished

	card.rotation = 0.0
	card.mouse_filter = prev_mouse_filter

	if to_hand is Deck:
		# Decks store cards as DATA, not live CardUI children -- hand
		# the card's underlying data off to the deck's draw pile and
		# let it discard the flown-in node, rather than parenting the
		# node in like a normal hand card.
		(to_hand as Deck).receive_card(card)
	else:
		# Reparent into to_hand and set its LOCAL position to match
		# where it visually already is BEFORE add_card() runs its own
		# settle tween. add_child() alone doesn't preserve visual
		# position -- the card's `position` value is reinterpreted
		# relative to the new parent, which is what caused the "hops in
		# from offscreen" jump. Setting it here means to_hand.add_card()
		# sees the parent already correct (skips its own reparent) and
		# starts its settle tween from very close to the real target,
		# not from a stale jumped spot.
		if card.get_parent():
			card.get_parent().remove_child(card)
		to_hand.add_child(card)
		card.position = target_local
		to_hand.add_card(card)

	_pending_counts[to_hand] = max(0, _pending_counts.get(to_hand, 0) - 1)
