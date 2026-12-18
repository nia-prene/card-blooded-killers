extends Control
## Full game loop: deal, sort, discard (chips-gated, with a matching
## dealer discard), play poker hands to the suit foundations, and Trash
## (give up your whole hand, sacrifice a foundation as the penalty).
## Win by completely filling all four foundations. The dealer's own
## stock (_deck) is dealt once at setup and never reshuffled -- once
## it's empty, the dealer simply stops matching discards/plays.
##
## Setup: attach to a blank Control root in a new scene, assign your
## CardArt resource to the "Card Art" field in the Inspector, run it.
## Requires CardRenderPool, CardTextureCache, and CardAnimator already
## registered as autoloads.

@export var card_art: CardArt
@export var chip_texture: Texture2D

var _deck: Deck
var _dealer_discard: HandContainer
var _case_file: HandContainer
var _player: HandContainer
var _player_pile: Deck
var _player_discard: HandContainer

var _spades_foundation: SuitFoundation
var _hearts_foundation: SuitFoundation
var _clubs_foundation: SuitFoundation
var _diamonds_foundation: SuitFoundation
var _foundations: Array[SuitFoundation] = []

var _hands: Array[HandContainer] = []
var _status: Label

var play_button: Button
var discard_button: Button
var retry_button: Button
var rank_sort_button: Button
var suit_sort_button: Button
var guess_button: Button
var _guess_overlay: Control
var _guess_rows: Dictionary = {} # Card.Rank -> HandContainer, one per guessable rank
var buttons: Array[Button] = []

## Rule 2/7: starts at 1, +1 each time a poker hand is played.
## Interpreted as ONE DISCARD ACTION (any number of selected cards at
## once), not "one card" -- adjust _on_discard_pressed() if you meant
## the latter.
var _chips: ChipContainer
var _game_won: bool = false
var _setup_complete: bool = false

## Chips earned per hand type played -- your exact numbers, all 9
## recognized hand types now fully specified (Pair explicitly earns 0
## rather than relying on the default). Royal flush and straight flush
## are reachable now that the player can pick up face cards/Aces from
## the unified dealer discard pile.
const CHIP_REWARDS: Dictionary = {
	PokerHandEvaluator.HandType.ROYAL_FLUSH: 3,
	PokerHandEvaluator.HandType.STRAIGHT_FLUSH: 2,
	PokerHandEvaluator.HandType.FOUR_OF_A_KIND: 2,
	PokerHandEvaluator.HandType.FULL_HOUSE: 2,
	PokerHandEvaluator.HandType.FLUSH: 1,
	PokerHandEvaluator.HandType.STRAIGHT: 1,
	PokerHandEvaluator.HandType.THREE_OF_A_KIND: 1,
	PokerHandEvaluator.HandType.TWO_PAIR: 1,
	PokerHandEvaluator.HandType.PAIR: 0,
}

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)

	_status = Label.new()
	_status.position = Vector2(20, 20)
	_status.add_theme_font_size_override("font_size", 16)
	_status.visible = false
	add_child(_status)

	if card_art == null:
		_status.visible = true
		_status.text = "ERROR: assign a CardArt resource to the \"Card Art\" export field before running."
		return

	_build_buttons()
	_build_foundations()
	_build_table()
	_build_chips()
	_build_guess_ui()

	_hands = [_dealer_discard, _case_file, _player, _player_discard]
	for hand in _hands:
		hand.card_added.connect(func(_c): _update_status())
		hand.card_removed.connect(func(_c): _update_status())
	_player.card_added.connect(func(_c): _update_draw_sources_interactive())
	_player.card_removed.connect(func(_c): _update_draw_sources_interactive())

	_player.selection_changed.connect(_on_player_selection_changed)
	for f in _foundations:
		f.card_filled.connect(func(_r): _refresh_button_states())
		f.suit_completed.connect(_on_any_foundation_completed.bind(f))

	# Always-on click-to-draw, capped at 7 -- no phase, no gating of
	# the rest of the game while it's available.
	_player_pile.card_clicked.connect(_on_player_pile_draw_clicked)
	_dealer_discard.card_clicked.connect(_on_dealer_discard_draw_clicked)

	await _start_new_game()

## Resets every hand/deck/foundation to empty, then deals a fresh game
## from scratch -- shared by _ready() (first launch) and Retry
## (restart mid-game, at any point including after a win). Everything
## _ready() builds once (the nodes themselves, signal connections) is
## untouched here; only the game STATE they hold gets reset.
func _start_new_game() -> void:
	for button in buttons:
		button.disabled = true
		button.visible = false
	_game_won = false
	_setup_complete = false
	_guess_overlay.visible = false # defensive -- shouldn't be reachable while open, but don't leave a stale reset mid-guess

	_player.clear()
	_player_discard.clear()
	_dealer_discard.clear()
	_case_file.clear()
	_player_pile.set_deck_data([]) # also resets its own draw-pile data, not just what's visible
	for f in _foundations:
		for rank in SuitFoundation.RANK_ORDER:
			f.trash_slot(rank) # no-ops on an already-empty slot
	_chips.set_chip_count(0)
	_player.interactive = false

	_update_status("Dealing...")
	_deck.build_standard_deck()

	await _commit_crime()
	await _gather_suspects()
	await _brief_detective()
	await _hide_evidence()

	_setup_complete = true
	_player.interactive = true
	_update_draw_sources_interactive() # applies the real, hand-size-based state now that setup's done
	_chips.add_chips(1) # rule 2's original "one discard" -> one starting chip
	for button in buttons:
		button.visible = true
	# _refresh_button_states() only ever manages discard_button/play_button
	# -- these need re-enabling explicitly, or they'd stay stuck
	# disabled from the loop at the top of this function forever.
	retry_button.disabled = false
	rank_sort_button.disabled = false
	suit_sort_button.disabled = false
	_refresh_button_states()
	_update_status("Your move.")

# ---------------------------------------------------------------------
# Setup
# ---------------------------------------------------------------------

func _build_buttons() -> void:
	play_button = _make_button("Play", 0.05, 0.85, _on_play_pressed)
	discard_button = _make_button("Discard", 0.05, 0.9, _on_discard_pressed)
	retry_button = _make_button("Retry", 0.05, 0.95, _on_retry_pressed)
	rank_sort_button = _make_button("Rank", 0.20, 0.55, _on_rank_sort_pressed)
	suit_sort_button = _make_button("Suit", 0.26, 0.55, _on_suit_sort_pressed)

func _make_button(label: String, x_pct: float, y_pct: float, callback: Callable) -> Button:
	var b := Button.new()
	b.text = label
	b.visible = false
	add_child(b)
	UIPlacement.place_at_percent(b, x_pct, y_pct, true)
	b.pressed.connect(callback)
	buttons.append(b)
	return b

## Placed near the Discard button, since chips are what pay for it --
## reposition freely once you see the full table laid out.
func _build_chips() -> void:
	_chips = ChipContainer.new()
	_chips.chip_texture = chip_texture
	_chips.place_at_percent(0.6, 0.4)
	add_child(_chips)

	# Static reference showing what each hand is worth -- built
	# directly from CHIP_REWARDS (whose insertion order is already
	# best-to-worst) so it can never drift out of sync with the actual
	# values. Split into two columns after Flush (5 hands in the first
	# column, 4 in the second) since a plain Label can't do
	# multi-column text on its own -- two side-by-side labels instead.
	# Positioned with some breathing room to the right of the chip
	# stack's own anchor point, since the stack itself grows rightward
	# as chips are added.
	var hand_types: Array = CHIP_REWARDS.keys()
	var split: int = hand_types.find(PokerHandEvaluator.HandType.FLUSH) + 1
	var left_label := _make_chip_legend_column(hand_types.slice(0, split))
	UIPlacement.place_at_percent(left_label, 0.72, 0.38, false)
	var right_label := _make_chip_legend_column(hand_types.slice(split))
	UIPlacement.place_at_percent(right_label, 0.85, 0.38, false)

func _make_chip_legend_column(hand_types: Array) -> Label:
	var lines: Array = []
	for hand_type in hand_types:
		lines.append("%s: %d" % [_hand_type_display_name(hand_type), CHIP_REWARDS[hand_type]])
	var label := Label.new()
	label.text = "\n".join(lines)
	label.add_theme_font_size_override("font_size", 14)
	add_child(label)
	return label

## "FOUR_OF_A_KIND" -> "Four Of A Kind" -- String.capitalize() already
## replaces underscores with spaces and title-cases each word.
func _hand_type_display_name(t: PokerHandEvaluator.HandType) -> String:
	return PokerHandEvaluator.HandType.keys()[t].capitalize()

# ---------------------------------------------------------------------
# Guess (accuse the Case File -- costs 3 chips, correct guess wins)
# ---------------------------------------------------------------------

## Builds the (initially hidden) Guess button, the full-screen overlay,
## and its four rank rows -- all built once here and reused every time
## the overlay opens, rather than rebuilt from scratch each guess.
func _build_guess_ui() -> void:
	guess_button = Button.new()
	guess_button.text = "Solve Case"
	guess_button.visible = false
	add_child(guess_button)
	UIPlacement.place_at_percent(guess_button, 0.18, 0.075, true)
	guess_button.pressed.connect(_on_guess_button_pressed)
	buttons.append(guess_button)

	_guess_overlay = Control.new()
	_guess_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_guess_overlay.visible = false
	# z_index=2000 -- comfortably above anything else in the scene
	# (SuitFoundation's own glow panels top out around 1000) so this
	# reliably renders above EVERYTHING regardless of sibling order.
	# z_as_relative defaults to true, so every child inherits/adds to
	# this automatically.
	_guess_overlay.z_index = 2000
	add_child(_guess_overlay)

	# Invisible, full-screen click-blocker -- keeps a guess uncancelable
	# (no clicking the foundations or other buttons once committed,
	# same as before) even though the VISIBLE dimming below only
	# covers the upper-left region, leaving the suit foundations
	# (stacked around x=0.6-1.0, y=0.55+) fully visible and undimmed.
	var click_blocker := Control.new()
	click_blocker.set_anchors_preset(Control.PRESET_FULL_RECT)
	click_blocker.mouse_filter = Control.MOUSE_FILTER_STOP
	_guess_overlay.add_child(click_blocker)

	# Visible dimming, extending from the top-left corner to exactly
	# where the chip legend labels start (x=0.72, see _build_chips())
	# and where the highest foundation (Spades) starts (y=0.55, see
	# _build_foundations()) -- so it reaches right up to both without
	# covering either.
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.15, 0.15, 0.15, 0.75)
	backdrop.anchor_left = 0.0
	backdrop.anchor_right = 0.72
	backdrop.anchor_top = 0.0
	backdrop.anchor_bottom = 0.55
	backdrop.offset_left = 0
	backdrop.offset_right = 0
	backdrop.offset_top = 0
	backdrop.offset_bottom = 0
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_guess_overlay.add_child(backdrop)

	# Content centered within that same upper-left region (its
	# horizontal center is 0.19; vertical space spread across the
	# region's own 0.0-0.58 span). Exact bounds/spacing here are a
	# reasonable estimate, not verified against a running build --
	# nudge these percentages if anything overlaps or feels cramped
	# once you see it rendered.
	# 2 columns x 2 rows -- Jack/Queen in column 0, King/Ace in column
	# 1 -- with a margin between columns equal to SuitFoundation's own
	# card_spacing (28px by default): that's literally the width of a
	# card's exposed sliver in a foundation's own overlapping display,
	# which is what "the size of the visible card during a foundation
	# overlap" means. All 4 rows share one anchor point (this grid's
	# own top-left corner); each one's actual position is that anchor
	# plus its (column, row) offset in real pixels, computed from the
	# row's own overlap/cascade geometry -- HandContainer doesn't track
	# its own size, so there's no anchor-based centering to lean on
	# here, only direct position math.
	var grid_col_row: Dictionary = {
		Card.Rank.JACK: Vector2(0, 0),
		Card.Rank.QUEEN: Vector2(0, 1),
		Card.Rank.KING: Vector2(1, 0),
		Card.Rank.ACE: Vector2(1, 1),
	}
	var card_size: Vector2 = _case_file.default_card_size
	var step_x: float = card_size.x * 0.85 # matches the -0.15 row_gap proportion used in _build_guess_row()
	var row_width: float = step_x * 3 + card_size.x
	var row_height: float = card_size.y + (card_size.y * 0.15) * 3 # 3 diagonal steps across 4 cards
	var margin: float = _spades_foundation.card_spacing
	# The two rows stacked within each column overlap by the same
	# proportion the cards within a row do (step_x above is 0.85 of
	# card width for the same reason). This has to be based on a
	# single card's height, not row_height (the diagonal cascade's
	# full span) -- comparing two same-position cards across rows
	# (e.g. row 1's Spades against row 2's Spades, since both sit at
	# the same horizontal offset within their own row) is what actually
	# determines whether they visually overlap, and that comparison
	# only involves one card's height on each side.
	var vertical_step: float = card_size.y * 0.85

	for rank in grid_col_row:
		var row: HandContainer = _build_guess_row(rank)
		UIPlacement.place_at_percent(row, 0.03, 0.05, false)
		var col_row: Vector2 = grid_col_row[rank]
		row.position += Vector2(col_row.x * (row_width + margin), col_row.y * vertical_step)
		_guess_rows[rank] = row


## One row of 4 guessable cards (all 4 suits of `rank`), laid out
## exactly like the Case File -- same ROW layout, same overlap and
## diagonal cascade -- and suited to the same order the Suit sort
## button uses. Selectable/hoverable via the normal HandContainer
## mechanic, but constrained to exactly one selection at a time via
## _on_guess_row_selection_changed() below (HandContainer itself is
## built for multi-select, since that's what playing a poker hand
## needs elsewhere).
func _build_guess_row(rank: Card.Rank) -> HandContainer:
	var row := HandContainer.new()
	row.layout = HandContainer.LayoutMode.ROW
	# Full size, same as the Case File itself -- gap/diagonal computed
	# at the same 15% proportions the Case File uses.
	row.default_card_size = _case_file.default_card_size
	row.row_gap = -0.15 * row.default_card_size.x
	row.row_diagonal_offset = Vector2(0, 0.15 * row.default_card_size.y)
	row.interactive = true
	row.selectable = true
	row.draggable = false
	_guess_overlay.add_child(row)

	var suits: Array = SUIT_SORT_ORDER.keys()
	suits.sort_custom(func(a, b): return SUIT_SORT_ORDER[a] < SUIT_SORT_ORDER[b])
	for suit in suits:
		var data := Card.new()
		data.suit = suit
		data.rank = rank
		var card_ui := CardUI.new()
		card_ui.normal_size = row.default_card_size
		card_ui.set_card(data, card_art, true)
		row.add_card(card_ui)

	row.selection_changed.connect(_on_guess_row_selection_changed.bind(row))
	return row

func _on_guess_button_pressed() -> void:
	if guess_button.disabled:
		return
	if not _chips.spend_chips(3):
		return

	for rank in _guess_rows:
		_guess_rows[rank].clear_selection()
	_guess_overlay.visible = true

## Keeps each row down to exactly one selected card -- deselecting an
## older one the instant a new one is picked in the same row. The
## deselect_card() call below re-triggers this same signal; the
## size() <= 1 check makes that recursive call a no-op once cleanup's
## done, rather than looping.
func _on_guess_row_selection_changed(selected: Array, row: HandContainer) -> void:
	if selected.size() > 1:
		var keep: CardUI = selected[-1]
		for card in selected:
			if card != keep:
				row.deselect_card(card)
		return
	_check_guess_complete()

## Resolves the guess automatically the instant all 4 rows have a
## pick -- no separate submit step. Correct guess (all 4 ranks' suits
## match the actual Case File cards) reveals the whole Case File and
## wins the game outright. A wrong guess just closes the overlay --
## the 3 chips are already spent, and play continues normally.
func _check_guess_complete() -> void:
	for rank in _guess_rows:
		if _guess_rows[rank].get_selected_cards().is_empty():
			return

	var correct: bool = true
	for rank in _guess_rows:
		var guessed: Array[CardUI] = _guess_rows[rank].get_selected_cards()
		var actual: Card = _get_case_file_card(rank)
		if guessed.is_empty() or actual == null or actual.suit != guessed[0].card_data.suit:
			correct = false
			break

	_guess_overlay.visible = false

	if correct:
		for card_ui in _case_file.get_cards():
			if not card_ui.face_up:
				await card_ui.flip(0.4)
		_on_game_won()
	else:
		retry_button.disabled = false
		rank_sort_button.disabled = false
		suit_sort_button.disabled = false
		_refresh_button_states()
		_update_status("Wrong guess -- 3 chips gone. Keep playing.")

func _get_case_file_card(rank: Card.Rank) -> Card:
	for card_ui in _case_file.get_cards():
		if card_ui.card_data and card_ui.card_data.rank == rank:
			return card_ui.card_data
	return null

func _build_table() -> void:
	_deck = Deck.new()
	_deck.peek_count = 0
	_deck.place_at_percent(0.4, 0.1)
	_deck.art_library = card_art
	_deck.interactive = false
	add_child(_deck)

	# All dealer discards land here now, regardless of rank -- face
	# cards and Aces included, and the player can freely draw any of
	# them like any other card. See _dealer_discard_matching().
	_dealer_discard = HandContainer.new()
	_dealer_discard.name = "Dealer Discard"
	_dealer_discard.place_at_percent(0.6, 0.1)
	_dealer_discard.layout = HandContainer.LayoutMode.PILE
	_dealer_discard.interactive = false # turned on once dealing finishes -- see _update_draw_sources_interactive()
	_dealer_discard.selectable = true
	_dealer_discard.draggable = false
	_dealer_discard.selectable_window = 7
	# Same spacing SuitFoundation uses for its rows -- PILE's own
	# default (6.0) is deliberately subtle for a normal deck-like look,
	# too tight for a pile the player actually needs to pick a specific
	# card out of. pile_visible_max matched to selectable_window so
	# every card that's actually selectable is also visible, not just
	# the first 3 of the 7.
	_dealer_discard.pile_offset_x = 28.0
	_dealer_discard.pile_visible_max = 7
	add_child(_dealer_discard)

	_player = HandContainer.new()
	_player.name = "Player Hand"
	_player.place_at_percent(0.25, 0.9)
	_player.layout = HandContainer.LayoutMode.FAN_CIRCULAR
	_player.interactive = false # turned on once dealing finishes
	add_child(_player)

	_player_pile = Deck.new()
	_player_pile.name = "Player Pile"
	_player_pile.art_library = card_art
	_player_pile.peek_count = 0
	_player_pile.place_at_percent(0.40, 0.7)
	# Turned on once dealing finishes -- see _update_draw_sources_interactive(),
	# which is wired to _player's own card_added/card_removed signals
	# and wouldn't fire at all yet during setup (_commit_crime(),
	# _gather_suspects(), and the start of _brief_detective() all run
	# before _player has received a single card), so starting these
	# true here left both this and _dealer_discard clickable for the
	# entire setup sequence, before the game had even finished dealing.
	# selectable is what enables the red hover glow via
	# _hand_allows_hover_glow(); actual click behavior is entirely
	# driven by card_clicked below, any incidental select-toggle is
	# harmless since the card flies away immediately (remove_card()
	# already clears selected state).
	_player_pile.interactive = false
	_player_pile.selectable = true
	add_child(_player_pile)

	_player_discard = HandContainer.new()
	_player_discard.name = "Player Discard"
	_player_discard.place_at_percent(0.5, 0.7)
	_player_discard.layout = HandContainer.LayoutMode.PILE
	_player_discard.interactive = false
	add_child(_player_discard)

	_case_file = HandContainer.new()
	_case_file.name = "Case File"
	_case_file.place_at_percent(0.025, 0.1)
	_case_file.layout = HandContainer.LayoutMode.ROW
	# Negative row_gap pulls cards into overlap -- 15% of card width.
	_case_file.row_gap = -0.15 * _case_file.default_card_size.x
	# Diagonal cascade, top-left to bottom-right -- 15% of card height
	# shifted down per column, same proportion as the horizontal overlap.
	_case_file.row_diagonal_offset = Vector2(0, 0.15 * _case_file.default_card_size.y)
	_case_file.interactive = false
	add_child(_case_file)

func _build_foundations() -> void:
	var sliver_height: float = 40.0
	var y_pct_increment: float = sliver_height / size.y
	var x_pct: float = 0.6
	var y_pct: float = 0.55

	_spades_foundation = _make_foundation(Card.Suit.SPADES, sliver_height, x_pct, y_pct, false)
	y_pct += y_pct_increment
	_hearts_foundation = _make_foundation(Card.Suit.HEARTS, sliver_height, x_pct, y_pct, false)
	y_pct += y_pct_increment
	_clubs_foundation = _make_foundation(Card.Suit.CLUBS, sliver_height, x_pct, y_pct, false)
	y_pct += y_pct_increment
	_diamonds_foundation = _make_foundation(Card.Suit.DIAMONDS, sliver_height, x_pct, y_pct, true)

	_foundations = [_spades_foundation, _hearts_foundation, _clubs_foundation, _diamonds_foundation]

func _make_foundation(suit: Card.Suit, sliver_height: float, x_pct: float, y_pct: float, is_last: bool) -> SuitFoundation:
	var f := SuitFoundation.new()
	f.suit = suit
	f.art = card_art
	f.interactive = false # nothing in the game turns this on anymore; SuitFoundation's click/hover/glow features are unused but left intact
	var wrapper: Control = SuitFoundation.wrap_for_vertical_stack(f, sliver_height, is_last)
	UIPlacement.place_at_percent(wrapper, x_pct, y_pct)
	add_child(wrapper)
	return f

func _get_foundation_for_suit(suit: Card.Suit) -> SuitFoundation:
	match suit:
		Card.Suit.SPADES: return _spades_foundation
		Card.Suit.HEARTS: return _hearts_foundation
		Card.Suit.CLUBS: return _clubs_foundation
		Card.Suit.DIAMONDS: return _diamonds_foundation
	return null

# ---------------------------------------------------------------------
# Initial deal (unchanged from before)
# ---------------------------------------------------------------------

func _commit_crime() -> void:
	_deck.shuffle()
	var location = _deck.draw_matching(func(c): return c.is_rank(Card.Rank.JACK))
	var victim = _deck.draw_matching(func(c): return c.is_rank(Card.Rank.QUEEN))
	var killer = _deck.draw_matching(func(c): return c.is_rank(Card.Rank.KING))
	var weapon = _deck.draw_matching(func(c): return c.is_rank(Card.Rank.ACE))

	var case_file = [location, victim, killer, weapon]
	for card in case_file:
		await CardAnimator.fly_from_deck(card, _deck, _case_file, 0, false, 0.25)

func _gather_suspects() -> void:
	var jacks: Array[CardUI] = _deck.draw_all_of_rank(Card.Rank.JACK)
	var queens: Array[CardUI] = _deck.draw_all_of_rank(Card.Rank.QUEEN)
	var kings: Array[CardUI] = _deck.draw_all_of_rank(Card.Rank.KING)
	var aces: Array[CardUI] = _deck.draw_all_of_rank(Card.Rank.ACE)
	var suspects = jacks + queens + kings + aces
	await CardAnimator.fly_cards_from_deck(suspects, _deck, _dealer_discard, 0, false, 0.25, 0.05)

func _brief_detective() -> void:
	_deck.shuffle()
	await CardAnimator.deal_cards(_deck, _player_pile, _deck.get_remaining_count() / 2, 1, false, .5, .05)
	await CardAnimator.deal_cards(_player_pile, _player, 7, .5, true)

## Rule 1's "dealer has all face cards" is just a flourish here: every
## suspect immediately goes right back into the shared deck, which
## afterward doubles as the DEALER's ongoing stock pile for the rest
## of the game (see _on_discard_pressed()) -- no separate "_dealer_pile"
## needed, since _brief_detective() already left the untouched half of
## the deck sitting there for exactly that purpose.
func _hide_evidence() -> void:
	await CardAnimator.deal_cards_from_hand(_dealer_discard, _deck, _dealer_discard.get_card_count(), 0, false, .25, .05)
	_deck.shuffle()

# ---------------------------------------------------------------------
# Sort
# ---------------------------------------------------------------------

func _on_rank_sort_pressed() -> void:
	_player.sort_cards(_compare_rank_then_suit)

func _on_suit_sort_pressed() -> void:
	_player.sort_cards(_compare_suit_then_rank)

## Explicit sort priority for suits -- Card.Suit's own enum declaration
## order (SPADES, HEARTS, DIAMONDS, CLUBS) doesn't match the order
## wanted for sorting a hand, so this maps each suit to its own
## independent priority instead of relying on the raw enum value.
const SUIT_SORT_ORDER: Dictionary = {
	Card.Suit.SPADES: 0,
	Card.Suit.DIAMONDS: 1,
	Card.Suit.CLUBS: 2,
	Card.Suit.HEARTS: 3,
}

func _suit_sort_priority(suit: Card.Suit) -> int:
	return SUIT_SORT_ORDER.get(suit, 99)

func _compare_suit_then_rank(a: CardUI, b: CardUI) -> bool:
	var suit_a: int = _suit_sort_priority(a.card_data.suit)
	var suit_b: int = _suit_sort_priority(b.card_data.suit)
	if suit_a != suit_b:
		return suit_a < suit_b
	return a.card_data.rank < b.card_data.rank

func _compare_rank_then_suit(a: CardUI, b: CardUI) -> bool:
	if a.card_data.rank != b.card_data.rank:
		return a.card_data.rank < b.card_data.rank
	return _suit_sort_priority(a.card_data.suit) < _suit_sort_priority(b.card_data.suit)

# ---------------------------------------------------------------------
# Discard
# ---------------------------------------------------------------------

func _on_discard_pressed() -> void:
	var selected: Array[CardUI] = _player.get_selected_cards()
	if selected.is_empty():
		return
	if not _chips.spend_chips(1):
		return

	var count: int = selected.size()

	# spin=0.5 -> a half rotation as each card flies out. stagger is
	# deliberately kept just above _player.settle_duration -- any
	# faster and a card later in the batch could get its start
	# position captured while it's still mid-reflow from an earlier
	# card's removal (see HandContainer.settle_duration's doc comment).
	var stagger: float = _player.settle_duration + 0.02
	await CardAnimator.move_cards(selected, _player, _player_discard, 0.5, false, 0.4, stagger)

	# Bug fix: if _player_pile was already empty before this discard
	# (so there was no visible card left to click, meaning
	# _on_player_pile_draw_clicked()'s own refill check could never
	# fire again), discarding into _player_discard is the OTHER way
	# it can go from "empty" to "has cards to reshuffle" -- so it
	# needs this same check too, or the player's pile stays stuck
	# empty forever even with cards sitting right there in discard.
	if _player_pile.is_empty():
		await _refill_player_pile()

	# Rule 5: dealer discards a matching count from their own stock
	# (the untouched half of _deck left over from _brief_detective(),
	# which is a full mix again after _hide_evidence() reshuffled the
	# suspects back in). Routed per-card by rank -- see
	# _dealer_discard_matching().
	if count > 0 and not _deck.is_empty():
		var actual_count: int = min(count, _deck.get_remaining_count())
		await _dealer_discard_matching(actual_count)

	_refresh_button_states()

## Draws `count` cards off the top of _deck one at a time and flies
## each into _dealer_discard, face up -- every rank now, face cards
## and Aces included, since there's no separate face-card pile
## anymore. Stops early (does nothing further) once _deck runs dry --
## the dealer's stock is played once and never reshuffled, so once
## it's empty there's genuinely nothing left to give. Staggered, last
## card fully awaited (same reasoning as CardAnimator's own batch
## functions).
func _dealer_discard_matching(count: int) -> void:
	# Non-interactive for the whole staggered sequence -- otherwise a
	# card that's already landed is immediately clickable/selectable
	# while later cards are still flying in, which looks and feels
	# broken. break (not return) inside the loop so this always gets
	# restored at the end regardless of how the loop exits.
	_dealer_discard.interactive = false
	for i in count:
		if _deck.is_empty():
			break
		var card_ui: CardUI = _deck.draw_card()
		var is_last: bool = i == count - 1
		if is_last:
			await CardAnimator.fly_from_deck(card_ui, _deck, _dealer_discard, 0.0, true, 0.4)
		else:
			CardAnimator.fly_from_deck(card_ui, _deck, _dealer_discard, 0.0, true, 0.4)
			await get_tree().create_timer(0.08).timeout
	_update_draw_sources_interactive()

# ---------------------------------------------------------------------
# Play
# ---------------------------------------------------------------------

## True if `selected` is a legal x-of-a-kind (2-4 matching-rank cards),
## straight (5), or flush (5), AND every card's own suit-foundation
## slot for its rank is actually still free (so a legal-looking hand
## can still be blocked if someone already filled that exact slot).
func _selection_is_playable(selected: Array) -> bool:
	if selected.size() < 2:
		return false
	var data: Array[Card] = []
	for c in selected:
		if c.card_data:
			data.append(c.card_data)
	if data.size() != selected.size():
		return false

	var recognized: bool = false
	if data.size() <= 4 and PokerHandEvaluator.has_n_of_a_kind(data, data.size()):
		recognized = true
	elif data.size() == 4 and PokerHandEvaluator.has_two_pair(data):
		recognized = true
	elif data.size() == 5 and (PokerHandEvaluator.has_straight(data) or PokerHandEvaluator.has_flush(data) or PokerHandEvaluator.has_full_house(data)):
		recognized = true
	if not recognized:
		return false

	for c in data:
		var f: SuitFoundation = _get_foundation_for_suit(c.suit)
		if f == null or not f.is_slot_empty(c.rank):
			return false
	return true

func _on_player_selection_changed(selected: Array) -> void:
	play_button.disabled = not _selection_is_playable(selected)

func _on_play_pressed() -> void:
	var selected: Array[CardUI] = _player.get_selected_cards()
	if not _selection_is_playable(selected):
		return

	var data: Array[Card] = []
	for c in selected:
		data.append(c.card_data)

	for i in selected.size():
		var card_ui: CardUI = selected[i]
		var f: SuitFoundation = _get_foundation_for_suit(card_ui.card_data.suit)
		var is_last: bool = i == selected.size() - 1
		if is_last:
			await CardAnimator.play_into_foundation(card_ui, _player, f, 0.4)
		else:
			CardAnimator.play_into_foundation(card_ui, _player, f, 0.4)
			await get_tree().create_timer(0.08).timeout

	# Rule 7 (chip version): award chips based on the hand type played.
	var hand_type: PokerHandEvaluator.HandType = PokerHandEvaluator.evaluate(data)
	var reward: int = CHIP_REWARDS.get(hand_type, 0)
	if reward > 0:
		_chips.add_chips(reward)

	_refresh_button_states()

## Fires once per foundation as each one completes. First reveals any
## Case File card that shares this foundation's suit (a payoff for the
## otherwise-decorative Case File once you've actually finished a
## suit), then checks the overall win condition -- every foundation
## complete, which only actually triggers on whichever completion
## happens to be the last one.
func _on_any_foundation_completed(completed_foundation: SuitFoundation) -> void:
	for card_ui in _case_file.get_cards():
		var data: Card = card_ui.card_data
		if data and data.suit == completed_foundation.suit and not card_ui.face_up:
			await card_ui.flip(0.4)

	for f in _foundations:
		if not f.is_complete():
			return
	_on_game_won()

func _on_game_won() -> void:
	_game_won = true
	for button in buttons:
		button.disabled = true
	retry_button.disabled = false # winning shouldn't lock out restarting
	_update_status("All four foundations complete -- you win!")

# ---------------------------------------------------------------------
# Always-on click-to-draw -- draw back up to 7 whenever you want, no
# phase, nothing else locked out while it's available.
# ---------------------------------------------------------------------

## Both draw sources (the player's own pile and the dealer's discard)
## lose their hover glow and click-to-draw the instant the player's
## hand reaches 7 -- drawing further would be pointless, so there's
## nothing left to invite a click on. Re-enabled automatically the
## moment the hand drops back below 7 via a play or discard, since
## this is wired to _player's own card_added/card_removed signals.
##
## Guarded by _setup_complete: those same signals fire once per card
## during the INITIAL 7-card deal too, each time with a card count
## still under 7 until the last one lands -- without this guard, that
## would flip both sources briefly interactive partway through the
## deal, before the game's even finished setting up.
func _update_draw_sources_interactive() -> void:
	if not _setup_complete:
		_player_pile.interactive = false
		_dealer_discard.interactive = false
		return
	var hand_has_room: bool = _player.get_card_count() < 7
	_player_pile.interactive = hand_has_room
	_dealer_discard.interactive = hand_has_room

## _player_pile only ever shows ONE visible card (its face-down "back"
## representation, per Deck's own display rules) -- the clicked `card`
## reference is just that placeholder, not a real per-card choice, so
## it's ignored here in favor of properly drawing the actual top card
## through Deck's real draw mechanism.
func _on_player_pile_draw_clicked(_card: CardUI) -> void:
	if _player.get_card_count() >= 7:
		return
	# flip=true -- _player_pile deals face-down (peek_count=0); without
	# flipping, cards the player draws into their OWN hand would stay
	# face down.
	await CardAnimator.deal_from_deck(_player_pile, _player, 0.0, true, 0.4)
	if _player_pile.is_empty():
		await _refill_player_pile()

## Shuffles the player's discard pile and flies it all back into
## _player_pile. No-op if the discard is also empty (genuinely nothing
## left to reshuffle). Called from two places that can each cause
## _player_pile to go from empty to refillable: drawing (which can
## trigger this the instant the last card's taken) and discarding
## (which can add cards to _player_discard while _player_pile was
## already sitting empty).
func _refill_player_pile() -> void:
	if _player_discard.get_card_count() == 0:
		return
	_player_discard.shuffle_cards()
	# flip=true -- these cards are face up in _player_discard; flip
	# them face down as they fly, matching a deck's own face-down look
	# (peek_count=0), rather than vanishing while still showing their face.
	await CardAnimator.deal_cards_from_hand(_player_discard, _player_pile, _player_discard.get_card_count(), 0.0, true, 0.4, 0.08)

## Unlike _player_pile, the Dealer's Discard shows several genuinely
## distinct cards -- `card` here really is the player's choice.
## flip=false: these cards already flipped face-up on arrival in
## _dealer_discard (see _dealer_discard_matching()), no need to
## re-flip on the way into the player's hand.
func _on_dealer_discard_draw_clicked(card: CardUI) -> void:
	if _player.get_card_count() >= 7:
		return
	await CardAnimator.move_card(card, _dealer_discard, _player, 0.0, false, 0.4)

# ---------------------------------------------------------------------
# Retry (replaces the old "Trash"/"Fold")
# ---------------------------------------------------------------------

# ---------------------------------------------------------------------

func _refresh_button_states() -> void:
	if _game_won:
		return
	discard_button.disabled = _chips.get_chip_count() <= 0
	guess_button.disabled = _chips.get_chip_count() < 3
	play_button.disabled = not _selection_is_playable(_player.get_selected_cards())

## Resets and re-deals the whole game via _start_new_game() -- always
## enabled, even mid-hand or after a win (see _on_game_won(), which
## re-enables this one specifically after disabling everything else).
## Disabled like every other button for the duration of the reset
## itself, so a second click can't land mid-shuffle.
func _on_retry_pressed() -> void:
	await _start_new_game()

# ---------------------------------------------------------------------
# Status
# ---------------------------------------------------------------------

func _update_status(extra: String = "") -> void:
	if _deck == null:
		return
	var msg: String = "Deck: %d | Chips: %d" % [_deck.get_remaining_count(), _chips.get_chip_count()]
	for hand in _hands:
		msg += " | %s: %d" % [hand.name, hand.get_card_count()]
	if extra != "":
		msg += "\n" + extra
	_status.text = msg
