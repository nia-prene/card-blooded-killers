class_name HandContainer
extends Control
## Generic container for a player's hand of cards (CardUI children).
##
## Five display modes:
##   EXPANDED     - cards laid out flat, wrapping into rows every
##                  `column_count` cards. Full card faces shown.
##   FAN_CIRCULAR - cards fanned out along an arc. When `collapsed` is
##                  true, only the top-left corner (suit+rank) of each
##                  card is visible.
##   STACK_SQUARE - cards stacked with a small offset to the lower-right,
##                  like a squared-off pile to the left side of the
##                  table. When `collapsed` is true, only the corner of
##                  each card shows.
##   PILE         - cards stacked with a slight HORIZONTAL-only fan
##                  (less offset than STACK_SQUARE, and no vertical
##                  component at all) -- a compact draw/discard pile
##                  with just enough spread to read as "a stack of
##                  cards" rather than one flat sprite. Only the top
##                  pile_visible_max cards are actually shown; extras
##                  are hidden rather than drawn.
##   ROW          - cards laid out left-to-right with straightforward,
##                  non-fanned, non-rotated spacing -- row_gap controls
##                  the gap beyond each card's own width/height (0 =
##                  flush edge-to-edge, negative = overlap). Wraps into
##                  a new row every column_count cards, same as
##                  EXPANDED.
##
## Selection, drag/drop hookup, and a generic k-combinations utility
## (useful for evaluating poker-style hands, melds, sets, etc -- the
## container itself doesn't know or care what a "combination" means for
## your game) are all included.

signal card_added(card: CardUI)
signal card_removed(card: CardUI)
signal selection_changed(selected: Array)
## Fires on every card press while this hand is interactive,
## regardless of `selectable` -- for direct click-to-act interactions
## (e.g. "click a card here to draw it") that shouldn't also toggle
## selection the way a normal hand's clicks do. Still gated by
## selectable_window like the normal select-toggle path, so "not
## currently interactable at all" stays consistent between the two.
signal card_clicked(card: CardUI)

enum LayoutMode { EXPANDED, FAN_CIRCULAR, STACK_SQUARE, PILE, ROW }

## Seat position of this hand within a larger table/grid of hands (e.g.
## for a multiplayer table where several HandContainers are arranged in
## a grid). Not the position of cards *within* the hand.
@export var column: int = 0
@export var row: int = 0
## Cards-per-row before wrapping in EXPANDED layout. Also handy for
## external layout code placing multiple hands in a grid.
@export var column_count: int = 8

@export var layout: LayoutMode = LayoutMode.EXPANDED
@export var collapsed: bool = false : set = set_collapsed
@export var card_spacing: float = 40.0
@export var fan_radius: float = 260.0
@export var fan_max_angle_deg: float = 50.0
## Approximate card footprint, used only by
## get_layout_position_for_index() to estimate where a card would land
## BEFORE it's actually added (e.g. for CardAnimator's flight target).
## The real layout tween that runs on add_card() uses the actual
## CardUI's own normal_size/corner_size and will correct any small gap
## between this estimate and the real spot.
@export var default_card_size: Vector2 = Vector2(100, 140)
## Color of the whole-hand border glow (see show_border_glow()) --
## distinct from each CardUI's own hover/selected glow, which stays
## red regardless of this.
@export var border_glow_color: Color = Color(1, 1, 1)
@export var stack_offset: Vector2 = Vector2(14, 4)
## Horizontal-only offset per card for PILE layout. Deliberately
## smaller than stack_offset.x (STACK_SQUARE's per-card offset) and
## has no vertical/y component at all -- a slighter, flatter fan than
## STACK_SQUARE.
@export var pile_offset_x: float = 6.0
## Max cards actually shown/positioned in PILE layout -- extras beyond
## this (deeper in the pile) are hidden rather than rendered, so a big
## discard pile or deck doesn't draw/animate dozens of stacked cards.
## Per-hand exported (not a shared const) so a pile that's meant to be
## individually selectable -- where the player needs to actually SEE
## each option -- can show more than a plain "deck-look" pile without
## affecting every other PILE-mode hand in the game.
@export var pile_visible_max: int = 3
## Extra gap between cards in ROW layout, on top of each card's own
## width/height -- 0 means cards sit flush edge-to-edge; negative
## values pull them into overlap (e.g. -15.0 with a 100px-wide card
## gives 15% overlap).
@export var row_gap: float = 8.0
## Additional offset applied on top of ROW's normal grid position,
## scaled by each card's column position WITHIN its row (resets at the
## start of each new wrapped row, same as col itself does) -- e.g.
## Vector2(0, 20) gives a top-left-to-bottom-right diagonal cascade
## instead of a plain horizontal line. Vector2.ZERO (default) disables
## this, matching the original pure horizontal behavior.
@export var row_diagonal_offset: Vector2 = Vector2.ZERO
## Extra offset applied on top of a card's normal layout position when
## it's selected -- e.g. (0, -20) raises it. Applied additively by
## _arrange_*(), not as an absolute override, so it's always relative
## to whatever the active layout actually computed as that card's
## resting spot.
@export var selected_raise: Vector2 = Vector2(0, -20)

var _cards: Array[CardUI] = []
var _selected: Array[CardUI] = []

## Pins this hand's local origin to a percentage point of its PARENT's
## rect -- x_pct/y_pct are 0.0-1.0 (e.g. 0.5, 0.8 = centered
## horizontally, 80% of the way down). Unlike setting .position
## directly, this uses anchors, so it stays correctly placed if the
## parent/viewport resizes -- no per-frame or resize-signal code
## needed. Requires the parent Control to actually fill the area
## you're computing percentages of (the scene root usually does this
## automatically; a nested Control needs PRESET_FULL_RECT anchors
## itself for its own rect to represent "the screen").
func place_at_percent(x_pct: float, y_pct: float) -> void:
	anchor_left = x_pct
	anchor_right = x_pct
	anchor_top = y_pct
	anchor_bottom = y_pct
	offset_left = 0
	offset_right = 0
	offset_top = 0
	offset_bottom = 0

func _ready() -> void:
	if has_node("/root/DragManager"):
		get_node("/root/DragManager").register_hand(self)

func _exit_tree() -> void:
	if has_node("/root/DragManager"):
		get_node("/root/DragManager").unregister_hand(self)

# ---------------------------------------------------------------------
# Card management
# ---------------------------------------------------------------------

func get_cards() -> Array[CardUI]:
	return _cards.duplicate()

func get_card_count() -> int:
	return _cards.size()

## The underlying Card data for every card currently in this hand
## (selected or not) -- e.g. emptying a discard pile's contents to
## shuffle back into a Deck via add_cards_to_bottom(). Doesn't remove
## anything; combine with clear() if you also want to empty the hand.
func get_all_card_data() -> Array[Card]:
	var data: Array[Card] = []
	for c in _cards:
		if c.card_data:
			data.append(c.card_data)
	return data

## Re-orders this hand's cards according to `comparator` (same contract
## as Array.sort_custom: a function taking two CardUI and returning
## true if the first should come before the second), then re-runs
## layout so the new order is reflected visually.
func sort_cards(comparator: Callable) -> void:
	_cards.sort_custom(comparator)
	_update_layout()
	# Cards physically moved without the mouse moving -- mouse_entered/
	# mouse_exited are edge-triggered on cursor movement, not
	# re-evaluated just because content shifted underneath a stationary
	# cursor. Without this, whichever card was hovered before the sort
	# can keep glowing even though a different card is now actually
	# under the pointer. Clearing everyone's hover avoids showing a
	# wrong glow; the correct card picks it back up the instant the
	# mouse moves even slightly.
	for card in _cards:
		card.clear_hover()

## Randomizes this hand's card order (e.g. a discard pile about to be
## returned to a deck), then re-runs layout so the new order is
## reflected visually. Uses Array.shuffle() directly -- sort_cards()
## with a random comparator is NOT a real shuffle; sort algorithms
## assume a consistent ordering relation, and violating that with
## randomness can bias the result depending on the algorithm's
## stability assumptions. Same hover-staleness fix as sort_cards().
func shuffle_cards() -> void:
	_cards.shuffle()
	_update_layout()
	for card in _cards:
		card.clear_hover()

func get_selected_cards() -> Array[CardUI]:
	return _selected.duplicate()

func add_card(card: CardUI, at_index: int = -1) -> void:
	# Reset visibility unconditionally -- a card arriving here might be
	# carrying card.visible = false from a PREVIOUS hand's PILE layout
	# (which hides cards beyond pile_visible_max). Nothing else ever
	# un-hides it, so without this it stays invisible -- and therefore
	# un-hoverable/un-selectable, since a hidden Control doesn't
	# participate in hit-testing at all -- forever, even in a hand
	# whose layout has no hiding concept. _update_layout() below lets
	# the CURRENT hand's own arrange pass decide the real final state
	# (PILE will re-hide it if it doesn't fit the window; every other
	# mode just leaves it shown).
	card.visible = true
	if card.get_parent() != self:
		if card.get_parent():
			card.get_parent().remove_child(card)
		add_child(card)
	if at_index >= 0 and at_index < _cards.size():
		_cards.insert(at_index, card)
	else:
		_cards.append(card)
	if not card.pressed.is_connected(_on_card_pressed):
		card.pressed.connect(_on_card_pressed)
	if not card.drag_attempt.is_connected(_on_card_drag_attempt):
		card.drag_attempt.connect(_on_card_drag_attempt)
	card_added.emit(card)
	_update_layout()
	_enforce_selectable_window()

func remove_card(card: CardUI) -> CardUI:
	if not _cards.has(card):
		return null
	_cards.erase(card)
	if _selected.has(card):
		_selected.erase(card)
		# Reset the card's OWN selected state, not just this hand's
		# tracking of it -- otherwise a card discarded/moved while
		# selected keeps its glow and raise offset wherever it lands
		# next, since that state lives on the CardUI itself and
		# nothing else ever clears it.
		card.selected = false
	# See _layout_tweens' doc comment -- this card is leaving, so any
	# layout tween still animating it toward a target in THIS hand's
	# local coordinate space needs to stop now, before it gets
	# reparented and that target is misinterpreted elsewhere.
	var layout_tween: Tween = _layout_tweens.get(card)
	if layout_tween and layout_tween.is_valid():
		layout_tween.kill()
	_layout_tweens.erase(card)
	if card.get_parent() == self:
		remove_child(card)
	if card.pressed.is_connected(_on_card_pressed):
		card.pressed.disconnect(_on_card_pressed)
	if card.drag_attempt.is_connected(_on_card_drag_attempt):
		card.drag_attempt.disconnect(_on_card_drag_attempt)
	card_removed.emit(card)
	_update_layout()
	_enforce_selectable_window()
	return card

func clear() -> Array[CardUI]:
	var removed: Array[CardUI] = _cards.duplicate()
	for c in removed:
		remove_card(c)
	return removed

# ---------------------------------------------------------------------
# Selection
# ---------------------------------------------------------------------

func select_card(card: CardUI) -> void:
	if _cards.has(card) and not _selected.has(card):
		_selected.append(card)
		card.selected = true
		selection_changed.emit(get_selected_cards())
		_update_layout()

func deselect_card(card: CardUI) -> void:
	if _selected.has(card):
		_selected.erase(card)
		card.selected = false
		selection_changed.emit(get_selected_cards())
		_update_layout()

func toggle_select(card: CardUI) -> void:
	if _selected.has(card):
		deselect_card(card)
	else:
		select_card(card)

func clear_selection() -> void:
	for c in _selected.duplicate():
		deselect_card(c)

# ---------------------------------------------------------------------
# Combinations
# ---------------------------------------------------------------------

## Every combination of size k from the cards currently in hand -- or,
## if any cards are selected, from just the selected cards. Returns an
## Array of Array[CardUI]. This is intentionally game-agnostic: what
## counts as a useful "combination" (a pair, a flush, a meld...) is for
## your game logic to decide once it has the raw combinations.
func get_combinations(k: int, force_all: bool = false) -> Array:
	var source: Array = _cards if (force_all or _selected.is_empty()) else _selected
	var result: Array = []
	if k <= 0 or k > source.size():
		return result
	_combine(source, k, 0, [], result)
	return result

## The full set of non-empty combinations of every size (2^n - 1 of
## them) -- useful for "find the best possible hand" style evaluation.
## Careful with large hands; this grows exponentially.
func get_all_combinations(force_all: bool = false) -> Array:
	var all: Array = []
	for k in range(1, _cards.size() + 1):
		all.append_array(get_combinations(k, force_all))
	return all

# ---------------------------------------------------------------------
# Poker hand detection -- deliberately SELECTED-ONLY, unlike
# get_combinations()'s "selected, or the whole hand" fallback. Nothing
# selected means an empty set, which every has_*() below correctly
# reads as false rather than silently evaluating the whole hand. Thin
# wrappers around PokerHandEvaluator; see it for the actual logic, or
# to evaluate an arbitrary Array[Card] directly (e.g. an AI hand with
# no CardUI/HandContainer involved).
# ---------------------------------------------------------------------

func _selected_data() -> Array[Card]:
	var data: Array[Card] = []
	for c in _selected:
		if c.card_data:
			data.append(c.card_data)
	return data

func evaluate_hand() -> PokerHandEvaluator.HandType:
	return PokerHandEvaluator.evaluate(_selected_data())

func has_pair() -> bool:
	return PokerHandEvaluator.has_pair(_selected_data())

func has_two_pair() -> bool:
	return PokerHandEvaluator.has_two_pair(_selected_data())

func has_three_of_a_kind() -> bool:
	return PokerHandEvaluator.has_three_of_a_kind(_selected_data())

func has_four_of_a_kind() -> bool:
	return PokerHandEvaluator.has_four_of_a_kind(_selected_data())

func has_full_house() -> bool:
	return PokerHandEvaluator.has_full_house(_selected_data())

func has_flush() -> bool:
	return PokerHandEvaluator.has_flush(_selected_data())

func has_straight() -> bool:
	return PokerHandEvaluator.has_straight(_selected_data())

func has_straight_flush() -> bool:
	return PokerHandEvaluator.has_straight_flush(_selected_data())

func has_royal_flush() -> bool:
	return PokerHandEvaluator.has_royal_flush(_selected_data())

## "Loose" versions -- see PokerHandEvaluator's doc comments on these:
## work on any selection size (2+), checking whether the pattern
## exists as a subset within it, rather than requiring the whole
## selection to be exactly that shape.
func has_n_of_a_kind(n: int) -> bool:
	return PokerHandEvaluator.has_n_of_a_kind(_selected_data(), n)

func has_straight_loose(min_length: int = 5) -> bool:
	return PokerHandEvaluator.has_straight_loose(_selected_data(), min_length)

func has_straight_flush_loose(min_length: int = 5) -> bool:
	return PokerHandEvaluator.has_straight_flush_loose(_selected_data(), min_length)

func has_royal_flush_loose() -> bool:
	return PokerHandEvaluator.has_royal_flush_loose(_selected_data())

func has_flush_loose() -> bool:
	return PokerHandEvaluator.has_flush_loose(_selected_data())

func _combine(source: Array, k: int, start: int, current: Array, result: Array) -> void:
	if current.size() == k:
		result.append(current.duplicate())
		return
	for i in range(start, source.size()):
		current.append(source[i])
		_combine(source, k, i + 1, current, result)
		current.pop_back()

# ---------------------------------------------------------------------
# Layout
# ---------------------------------------------------------------------

func set_collapsed(value: bool) -> void:
	collapsed = value
	_update_layout()

func set_layout_mode(mode: LayoutMode) -> void:
	layout = mode
	_update_layout()

## Returns the LOCAL position this hand's current layout would
## place a card at `index`, if the hand had `hypothetical_count` cards
## total. Doesn't touch any card nodes -- purely a query, used by
## CardAnimator to pick a flight target before the card actually
## arrives. Uses default_card_size as a stand-in for the real CardUI's
## size (unknown until it's actually here); the settle-tween that runs
## when the card is really added will smooth over any small gap.
func get_layout_position_for_index(index: int, hypothetical_count: int) -> Vector2:
	match layout:
		LayoutMode.EXPANDED:
			var cols: int = max(column_count, 1)
			var col: int = index % cols
			var r: int = index / cols
			return Vector2(col * card_spacing, r * (default_card_size.y * 0.3))
		LayoutMode.FAN_CIRCULAR:
			if hypothetical_count <= 0:
				return Vector2.ZERO
			var center: Vector2 = Vector2(size.x * 0.5, size.y + fan_radius * 0.6)
			var total_angle: float = deg_to_rad(fan_max_angle_deg)
			var t: float = 0.5 if hypothetical_count == 1 else float(index) / float(hypothetical_count - 1)
			var angle: float = -total_angle * 0.5 + t * total_angle
			var card_half: Vector2 = default_card_size * 0.5
			return center + Vector2(sin(angle), -cos(angle)) * fan_radius - card_half
		LayoutMode.STACK_SQUARE:
			return stack_offset * index
		LayoutMode.PILE:
			# The incoming card is always the newest -> always visible,
			# always frontmost -> last slot in the (capped) window.
			var visible_count: int = min(hypothetical_count, pile_visible_max)
			var slot: int = visible_count - 1
			return Vector2(pile_offset_x * slot, 0.0)
		LayoutMode.ROW:
			var cols: int = max(column_count, 1)
			var col: int = index % cols
			var r: int = index / cols
			var step_x: float = default_card_size.x + row_gap
			var step_y: float = default_card_size.y + row_gap
			return Vector2(col * step_x, r * step_y) + row_diagonal_offset * col
	return Vector2.ZERO

func _update_layout() -> void:
	match layout:
		LayoutMode.EXPANDED:
			_arrange_expanded()
		LayoutMode.FAN_CIRCULAR:
			_arrange_fan_circular()
		LayoutMode.STACK_SQUARE:
			_arrange_stack_square()
		LayoutMode.PILE:
			_arrange_pile()
		LayoutMode.ROW:
			_arrange_row()
	_sync_sibling_order_to_z_index()
	_update_border_glow_geometry()

## Godot's GUI input hit-testing for overlapping Controls follows
## SIBLING ORDER in the scene tree -- z_index only controls visual
## draw order, it has no effect on which overlapping control actually
## receives a click or hover. Without this, z_index (set by each
## _arrange_*() above, including the selected-card boost) can make a
## card LOOK like it's on top while a totally different card --
## whichever happens to be later in raw child order, which is set once
## at add_child() time and never otherwise touched -- is the one that
## actually gets the input. This is what breaks after sort_cards():
## the _cards array reorders (and z_index follows it), but the real
## scene-tree children never move on their own. Keeps the two in sync
## by physically reordering children to ascending z_index, so the last
## (highest-priority-for-input) child is also the one rendered on top.
func _sync_sibling_order_to_z_index() -> void:
	var ordered: Array[CardUI] = _cards.duplicate()
	ordered.sort_custom(func(a, b): return a.z_index < b.z_index)
	for i in ordered.size():
		move_child(ordered[i], i)

# ---------------------------------------------------------------------
# Whole-hand border glow -- distinct from each card's own glow. For
# framing the ENTIRE container (e.g. "click here to draw"), not one
# card. Built lazily since most hands never use it.
# ---------------------------------------------------------------------

var _border_glow: Panel

## Shows or hides a glowing border around this whole hand's current
## bounding area (computed from its visible cards, or default_card_size
## if empty). Re-run this (or just leave it visible) whenever cards are
## added/removed -- _update_layout() keeps its geometry current
## automatically while it's shown.
func show_border_glow(value: bool) -> void:
	if not is_instance_valid(_border_glow):
		_build_border_glow()
	_border_glow.visible = value
	if value:
		_update_border_glow_geometry()

func _build_border_glow() -> void:
	_border_glow = Panel.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0)
	style.border_color = border_glow_color
	style.set_border_width_all(5)
	style.set_corner_radius_all(12)
	# No shadow -- a soft drop-shadow here reads as a hazy translucent
	# fill over the whole card at this scale rather than a crisp edge,
	# which is specifically not the look this is meant to have.
	_border_glow.add_theme_stylebox_override("panel", style)
	_border_glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_border_glow.visible = false
	_border_glow.z_index = 999 # comfortably above any card's z_index; ignored for input (see mouse_filter above)
	add_child(_border_glow)

func _update_border_glow_geometry() -> void:
	if not is_instance_valid(_border_glow) or not _border_glow.visible:
		return
	var bounds: Rect2 = _compute_visible_bounds()
	var margin: float = 12.0
	_border_glow.position = bounds.position - Vector2(margin, margin)
	_border_glow.size = bounds.size + Vector2(margin, margin) * 2.0

## Bounding box of only the currently VISIBLE cards -- PILE's hidden
## overflow cards carry stale/arbitrary positions (see _arrange_pile()),
## so including them would give a wrong, oversized box.
func _compute_visible_bounds() -> Rect2:
	var visible_cards: Array = []
	for c in _cards:
		if c.visible:
			visible_cards.append(c)
	if visible_cards.is_empty():
		return Rect2(Vector2.ZERO, default_card_size)
	var result: Rect2 = Rect2(visible_cards[0].position, visible_cards[0].size)
	for i in range(1, visible_cards.size()):
		result = result.merge(Rect2(visible_cards[i].position, visible_cards[i].size))
	return result

func _arrange_expanded() -> void:
	# EXPANDED never collapses cards down to corner-only -- that's what
	# the fan/stack modes are for.
	var cols: int = max(column_count, 1)
	for i in _cards.size():
		var card: CardUI = _cards[i]
		var col: int = i % cols
		var r: int = i / cols
		var target: Vector2 = Vector2(col * card_spacing, r * (card.normal_size.y * 0.3))
		card.visible = true # this mode never hides cards
		card.rotation = 0.0
		card.z_index = i
		card.set_collapsed(false)
		_move_card(card, target + _selection_offset(card), 0.0)

func _arrange_fan_circular() -> void:
	var n: int = _cards.size()
	if n == 0:
		return
	var center: Vector2 = Vector2(size.x * 0.5, size.y + fan_radius * 0.6)
	var total_angle: float = deg_to_rad(fan_max_angle_deg)
	for i in n:
		var card: CardUI = _cards[i]
		var t: float = 0.5 if n == 1 else float(i) / float(n - 1)
		var angle: float = -total_angle * 0.5 + t * total_angle
		var card_half: Vector2 = (card.corner_size if collapsed else card.normal_size) * 0.5
		var pos: Vector2 = center + Vector2(sin(angle), -cos(angle)) * fan_radius - card_half
		card.visible = true # this mode never hides cards
		card.z_index = i
		card.set_collapsed(collapsed)
		_move_card(card, pos + _selection_offset(card), angle)

func _arrange_stack_square() -> void:
	for i in _cards.size():
		var card: CardUI = _cards[i]
		var pos: Vector2 = stack_offset * i
		card.visible = true # this mode never hides cards
		card.z_index = i
		card.set_collapsed(collapsed)
		_move_card(card, pos + _selection_offset(card), 0.0)

## Cards fan out slightly along X only -- no vertical offset, and less
## horizontal spread than STACK_SQUARE. Only the top pile_visible_max
## cards (or fewer, if the pile has less than that) are actually shown
## -- anything deeper is hidden rather than drawn. The visible ones are
## reindexed to their position WITHIN that window (not their absolute
## position in the full pile), so offsets/z-order stay small and
## correct regardless of how many cards are hidden underneath.
##
## Repositioning is always instant (snap), never tweened -- unlike the
## other layout modes. pile_offset_x is small enough by default that a
## snap isn't visually jarring, and critically, tweening here opened a
## real bug: removing the topmost card shifts EVERY remaining visible
## card's slot by one, and anything that reads a shifting card's
## global_position (e.g. CardAnimator dealing several cards off this
## pile faster than the tween's settle time) could catch it mid-shift
## and get a bogus, wrong position instead of its real resting spot.
## Snapping removes the race entirely rather than needing the timing
## to work out.
func _arrange_pile() -> void:
	var total: int = _cards.size()
	var visible_count: int = min(total, pile_visible_max)
	var first_visible: int = total - visible_count
	for i in total:
		var card: CardUI = _cards[i]
		var is_visible: bool = i >= first_visible
		card.visible = is_visible
		if not is_visible:
			continue
		var slot: int = i - first_visible
		card.z_index = slot
		card.set_collapsed(collapsed)
		card.position = Vector2(pile_offset_x * slot, 0.0) + _selection_offset(card)
		card.rotation = 0.0

## Cards laid out left-to-right with straightforward, non-fanned,
## non-rotated spacing (row_gap controls gap vs. overlap -- see its own
## doc comment). Wraps into a new row every column_count cards, same
## as EXPANDED.
func _arrange_row() -> void:
	var cols: int = max(column_count, 1)
	for i in _cards.size():
		var card: CardUI = _cards[i]
		var col: int = i % cols
		var r: int = i / cols
		var step_x: float = card.normal_size.x + row_gap
		var step_y: float = card.normal_size.y + row_gap
		var target: Vector2 = Vector2(col * step_x, r * step_y) + row_diagonal_offset * col
		card.visible = true # this mode never hides cards
		card.rotation = 0.0
		card.z_index = i
		card.set_collapsed(false)
		_move_card(card, target + _selection_offset(card), 0.0)

## Deselects any currently-selected card that has fallen outside
## selectable_window as a result of cards being added/removed. Called
## from add_card()/remove_card() (not from _update_layout() itself,
## since deselect_card() triggers its own _update_layout() pass --
## calling this from inside _update_layout() would recurse).
func _enforce_selectable_window() -> void:
	if selectable_window < 0:
		return
	var threshold: int = _cards.size() - selectable_window
	for card in _selected.duplicate():
		if _cards.find(card) < threshold:
			deselect_card(card)

func _selection_offset(card: CardUI) -> Vector2:
	return selected_raise if card.selected else Vector2.ZERO

## How long the settle tween takes when a card's layout position changes
## (moving to a new fan/stack slot, reflowing after a sibling is
## added/removed, etc). Exposed so callers doing batch operations
## against this hand (e.g. CardAnimator.move_cards()) can pick a
## stagger >= this value -- staggering FASTER than this risks capturing
## a card's global_position mid-reflow (while it's still tweening
## toward its new slot after an earlier card in the same batch was
## removed), landing on a stale in-between value instead of its real
## resting spot.
@export var settle_duration: float = 0.18

## The tween currently moving each card for LAYOUT purposes (as
## opposed to CardAnimator's own flight tweens). Tracked so a card
## leaving this hand -- see remove_card() -- can have its own
## in-progress layout tween killed immediately. Without this, an old
## layout tween keeps running in the background after the card's been
## reparented elsewhere (e.g. by CardAnimator mid-flight), still
## writing to the card's `position` toward a target computed in THIS
## hand's local coordinate space -- which, once the card has a
## different parent, gets interpreted in THAT parent's coordinate
## space instead, typically landing near the origin. This is exactly
## what caused a card played alongside an earlier one in the same
## _on_play_pressed() call to visibly start its flight from the wrong
## spot: removing the first card re-triggers this hand's own layout
## pass on every card still here, including ones about to be played
## next, and the ~0.08s stagger between plays is shorter than
## settle_duration, so that reflow tween is often still running when
## the next card gets pulled out.
var _layout_tweens: Dictionary = {} # CardUI -> Tween

func _move_card(card: CardUI, target_pos: Vector2, target_rot: float) -> void:
	var existing: Tween = _layout_tweens.get(card)
	if existing and existing.is_valid():
		existing.kill()
	var tween: Tween = create_tween()
	tween.set_parallel(true)
	tween.tween_property(card, "position", target_pos, settle_duration).set_trans(Tween.TRANS_SINE)
	tween.tween_property(card, "rotation", target_rot, settle_duration).set_trans(Tween.TRANS_SINE)
	_layout_tweens[card] = tween

# ---------------------------------------------------------------------
# Signal handlers
# ---------------------------------------------------------------------

## These three only gate MOUSE-driven interaction (a click, a drag
## start) -- programmatic control (select_card()/deselect_card(),
## CardAnimator, add_card()/remove_card(), etc) is never affected, so
## game logic can still fully drive a hand the player can't touch --
## e.g. a Deck the player shouldn't be able to drag cards off of, or
## an opponent's hand they shouldn't be able to click into.

## Master switch. False disables ALL mouse interaction below
## regardless of selectable/draggable's own values.
@export var interactive: bool = true
## If true (and interactive), clicking a card in this hand toggles its
## selection.
@export var selectable: bool = true
## If true (and interactive), cards in this hand can be picked up and
## dragged elsewhere. Defaults to false -- most games built on this
## kit (including the one currently using it) drive everything through
## click-to-select instead and never touch the drag mechanic at all;
## opt individual hands in explicitly if you actually use it.
@export var draggable: bool = false
## If >= 0, only the most recently added `selectable_window` cards
## (i.e. index >= card_count - selectable_window, the ones stacked
## most recently / frontmost in a PILE) are selectable by click --
## older ones are still visible but clicking them does nothing. As
## more cards get added, the window slides forward and cards that fall
## out of it are automatically deselected (see _enforce_selectable_window()).
## -1 (default) means no restriction. Only gates the click-to-select
## path -- draggable and programmatic select_card() are unaffected.
@export var selectable_window: int = -1

func _on_card_pressed(card: CardUI) -> void:
	if not interactive:
		return
	if selectable_window >= 0:
		var idx: int = _cards.find(card)
		if idx < _cards.size() - selectable_window:
			return # too deep in the pile, not currently interactable at all
	card_clicked.emit(card)
	if selectable:
		toggle_select(card)

func _on_card_drag_attempt(card: CardUI, _at_position: Vector2) -> void:
	if not (interactive and draggable):
		return
	if has_node("/root/DragManager"):
		var drag_mgr = get_node("/root/DragManager")
		if drag_mgr.dragging_card == null:
			drag_mgr.start_drag(card, self)
