class_name Deck
extends HandContainer
## A deck of cards, built on top of HandContainer. Give it a CardArt
## and call build_standard_deck() and it generates all 52 CardUI
## instances on demand as they're drawn -- you never draw or place
## individual cards by hand. CardUI itself displays baked 3D renders
## via CardTextureCache rather than procedural SVG drawing.
##
## peek_count controls how many cards from the top of the pile are
## visible face up (both in the deck's own display and when drawn) --
## see its doc comment below. Cards beyond that window are hidden and
## deal face down.
##
## The draw pile is stored as Card resources (data only), not CardUI
## nodes, until a card is actually drawn -- no point instantiating 52
## Controls you're not showing.

## How many cards from the top of the pile are "peeked" -- visibly
## shown face up, both in the deck's own display and when drawn. 1
## (the default) matches a normal deck: you can see the top card, and
## drawing it deals it face up. Set higher to peek further down (e.g.
## a 3-card look-ahead), or 0 to reveal nothing -- the deck still
## always shows its face-down back whenever it has cards, regardless
## of peek_count; this only controls how many additional cards get
## turned face up on top of that.
## Cards beyond the peek window stay hidden and deal face down until
## earlier peeked cards are drawn off and they enter the window.
@export var peek_count: int = 1
@export var art_library: CardArt
@export var card_scene: PackedScene ## optional custom CardUI scene instead of the default

var _draw_pile: Array[Card] = []
var _count_label: Label

func _ready() -> void:
	super._ready()
	layout = LayoutMode.PILE
	# NOTE: this used to force selectable/draggable to false here as a
	# "sensible default for a deck" -- but _ready() fires when this
	# node ENTERS THE TREE (i.e. during add_child()), which happens
	# AFTER a caller's own property assignments made right after
	# Deck.new(). That meant this silently overwrote whatever the
	# caller had explicitly set (e.g. selectable = true for a deck the
	# player IS meant to click), no matter what they did -- the
	# "override per-instance" comment that used to be here didn't
	# actually work. draggable already defaults to false on
	# HandContainer itself now; callers that want a non-selectable
	# deck (most will, since a deck is normally drawn from via code)
	# should set selectable = false themselves, same as any other
	# HandContainer property -- interactive = false remains the right
	# choice for a deck nothing should ever touch at all, and that
	# still blocks everything regardless of selectable's value.
	_count_label = Label.new()
	_count_label.add_theme_font_size_override("font_size", 16)
	_count_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_count_label)
	_count_label.position = Vector2(0, -22)
	_update_count_label()

## Fills the deck with a standard 52-card set (unshuffled). This is the
## "build it when the deck is created" entry point -- call it once,
## then shuffle().
func build_standard_deck() -> void:
	set_deck_data(Card.full_deck_52())

## Fills the deck from any array of Card resources.
func set_deck_data(cards: Array[Card]) -> void:
	_draw_pile.clear()
	for c in cards:
		_draw_pile.append(c)
	_refresh_deck_visual()

func shuffle() -> void:
	_draw_pile.shuffle()
	_refresh_deck_visual()

func get_remaining_count() -> int:
	return _draw_pile.size()

func is_empty() -> bool:
	return _draw_pile.is_empty()

## Peeks at the top card's data without removing it. Returns null if empty.
func peek_top() -> Card:
	return _draw_pile.back() if not _draw_pile.is_empty() else null

## The inverse of draw_card(): absorbs an already-instantiated CardUI
## (e.g. one that just flew in via CardAnimator, or one you're holding
## for any other reason) into this deck's draw pile as DATA, then
## discards the node. Decks store cards as data until drawn, not as
## live CardUI children the way a plain HandContainer does, so a card
## arriving from elsewhere needs to be converted back rather than just
## parented in. Becomes the new top of the pile (poppable immediately
## by the next draw_card()). No-op if card_ui has no card_data.
func receive_card(card_ui: CardUI) -> void:
	if card_ui.card_data:
		_draw_pile.append(card_ui.card_data)
	if card_ui.get_parent():
		card_ui.get_parent().remove_child(card_ui)
	card_ui.queue_free()
	_refresh_deck_visual()

## Adds a single card's data to the BOTTOM of the pile (index 0) --
## the opposite end from where draw_card() pops (the top, the back of
## the array). Used for returning cards to a deck without letting them
## be drawn again immediately.
func add_to_bottom(card: Card) -> void:
	_draw_pile.insert(0, card)
	_refresh_deck_visual()

## Adds several cards to the bottom at once, preserving their given
## order -- cards[0] ends up deepest, cards.back() ends up just above
## whatever was previously on the bottom. Shuffle the array yourself
## first (Array.shuffle()) if you want them randomized rather than
## added in a specific order.
func add_cards_to_bottom(cards: Array[Card]) -> void:
	for i in range(cards.size() - 1, -1, -1):
		_draw_pile.insert(0, cards[i])
	if not cards.is_empty():
		_refresh_deck_visual()

## Removes the top card and returns it as an instantiated CardUI,
## dealt face up if it was within the peek window (peek_count >= 1 --
## the top card always is, whenever anything is peeked at all) or face
## down otherwise. Call .flip() on it yourself (or use CardAnimator's
## flip=true) if you want an animated reveal instead of it just
## appearing in the state it's dealt in. Returns null if the deck is
## empty.
func draw_card() -> CardUI:
	if _draw_pile.is_empty():
		return null
	var data: Card = _draw_pile.pop_back()
	var card_ui: CardUI = _instantiate_card_ui()
	card_ui.set_card(data, art_library, peek_count > 0)
	_refresh_deck_visual()
	return card_ui

## Draws multiple cards at once, e.g. draw_cards(5) for an opening
## hand. Stops early (without erroring) if the deck runs out partway
## through -- check the returned array's size if that matters to you.
## For an animated version (cards flying into a hand), use
## CardAnimator.deal_cards() instead -- this one just hands you the
## nodes, unparented, with no motion.
func draw_cards(count: int) -> Array[CardUI]:
	var drawn: Array[CardUI] = []
	for i in count:
		var card: CardUI = draw_card()
		if card == null:
			break
		drawn.append(card)
	return drawn

## Convenience: draws a card and adds it directly to a target hand.
func draw_to(target_hand: HandContainer) -> CardUI:
	var card_ui: CardUI = draw_card()
	if card_ui:
		target_hand.add_card(card_ui)
	return card_ui

## Removes one specific card (by suit + rank) from anywhere in the
## deck -- not just the top -- and returns it as an instantiated
## CardUI, face up or down depending on whether it was within the peek
## window (see draw_matching()). Returns null if that card isn't in
## the deck (either already drawn, or never was in it).
func draw_specific(suit: Card.Suit, rank: Card.Rank) -> CardUI:
	return draw_matching(func(c: Card): return c.suit == suit and c.rank == rank)

## Removes the first card for which `predicate` returns true,
## searching from the top of the pile down. Dealt face up if it was
## within the peek window at its position in the pile, face down
## otherwise. Returns null if nothing matches. draw_specific() is just
## this with an exact suit/rank predicate; use this directly for
## anything looser, e.g. draw_matching(func(c): return c.is_ace()).
func draw_matching(predicate: Callable) -> CardUI:
	for i in range(_draw_pile.size() - 1, -1, -1):
		if predicate.call(_draw_pile[i]):
			var data: Card = _draw_pile[i]
			var was_peeked: bool = i >= _draw_pile.size() - peek_count
			_draw_pile.remove_at(i)
			var card_ui: CardUI = _instantiate_card_ui()
			card_ui.set_card(data, art_library, was_peeked)
			_refresh_deck_visual()
			return card_ui
	return null

## Removes EVERY card for which `predicate` returns true, searching
## top to bottom, and returns them all as instantiated CardUI (each
## face up/down per its own position in the peek window at the moment
## it's pulled). Empty array if nothing matches. draw_all_of_rank() is
## just this with a rank predicate; use this directly for anything
## looser, e.g. draw_all_matching(func(c): return c.is_red()).
func draw_all_matching(predicate: Callable) -> Array[CardUI]:
	var drawn: Array[CardUI] = []
	for i in range(_draw_pile.size() - 1, -1, -1):
		if predicate.call(_draw_pile[i]):
			var data: Card = _draw_pile[i]
			var was_peeked: bool = i >= _draw_pile.size() - peek_count
			_draw_pile.remove_at(i)
			var card_ui: CardUI = _instantiate_card_ui()
			card_ui.set_card(data, art_library, was_peeked)
			drawn.append(card_ui)
	if not drawn.is_empty():
		_refresh_deck_visual()
	return drawn

## Removes every card of the given rank (any suit) from the pile --
## e.g. pulling all four Jacks out at once. Empty array if none remain.
func draw_all_of_rank(rank: Card.Rank) -> Array[CardUI]:
	return draw_all_matching(func(c: Card): return c.rank == rank)

## True if a card matching suit + rank is still somewhere in the deck.
func has_card(suit: Card.Suit, rank: Card.Rank) -> bool:
	for c in _draw_pile:
		if c.suit == suit and c.rank == rank:
			return true
	return false

func _instantiate_card_ui() -> CardUI:
	return card_scene.instantiate() if card_scene else CardUI.new()

func _refresh_deck_visual() -> void:
	for c in get_cards():
		remove_card(c)

	var pile_size: int = _draw_pile.size()
	if pile_size > 0:
		var visible_peek: int = max(min(peek_count, pile_size), 0)

		# Face-down card behind the peek stack, so the deck ALWAYS
		# reads as "a deck" when it has cards -- shown regardless of
		# peek_count (including 0), not just when something's hidden
		# beneath a nonzero peek window. peek_count only controls how
		# many ADDITIONAL cards get revealed face-up on top of this;
		# it was never meant to control whether the deck is visible
		# at all.
		if pile_size > visible_peek:
			var back_data: Card = _draw_pile[pile_size - visible_peek - 1]
			var back_card: CardUI = _instantiate_card_ui()
			back_card.set_card(back_data, art_library, false)
			add_card(back_card)

		# Peeked cards, face up, deepest-in-the-window first so the
		# actual top card of the pile is added (and therefore drawn on
		# top) last.
		if visible_peek > 0:
			for i in range(pile_size - visible_peek, pile_size):
				var data: Card = _draw_pile[i]
				var peek_card: CardUI = _instantiate_card_ui()
				peek_card.set_card(data, art_library, true)
				add_card(peek_card)

	_update_count_label()

func _update_count_label() -> void:
	_count_label.text = "x%d" % _draw_pile.size()
