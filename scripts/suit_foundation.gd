class_name SuitFoundation
extends Control
## A specialized, fixed-layout container for ONE suit: 13 slots (Ace
## through King) laid out left-to-right with a slight overlap. Every
## slot starts as a translucent "shadow" of that rank's card -- so the
## whole sequence is visible up front -- and solidifies to full
## opacity the instant that rank is filled in. A filled card keeps
## showing exactly the same sliver width its shadow did; filling it
## doesn't expand it to the full card.
##
## Deliberately NOT a HandContainer: a hand is a dynamic list you
## append to; this is a fixed grid of 13 addressable slots, indexed by
## RANK rather than insertion order. There's no "adding to the end" --
## you fill in whichever rank was just played, in any order (this
## class doesn't enforce Ace-first sequencing; if your game wants
## that, check get_next_needed_rank() before allowing the play).
##
## Reuses CardUI for rendering (so it gets your normal 3D-baked art for
## free), but owns exactly 13 CardUI children for its whole lifetime --
## it never gains or loses nodes, only toggles their state.

@export var suit: Card.Suit = Card.Suit.SPADES
@export var art: CardArt
@export var card_size: Vector2 = Vector2(100, 140)
@export var card_spacing: float = 28.0
@export var shadow_opacity: float = 0.25
@export var reveal_duration: float = 0.25
## Off by default -- like Deck, a foundation normally isn't something
## the player clicks on directly. Turn on for a brief window (e.g.
## "choose which foundation to trash") to make the whole foundation
## clickable; foundation_pressed fires while it's true.
@export var interactive: bool = false : set = set_interactive

signal card_filled(rank: Card.Rank)
signal suit_completed
signal foundation_pressed(foundation: SuitFoundation)

const RANK_ORDER: Array = [
	Card.Rank.ACE, Card.Rank.TWO, Card.Rank.THREE, Card.Rank.FOUR,
	Card.Rank.FIVE, Card.Rank.SIX, Card.Rank.SEVEN, Card.Rank.EIGHT,
	Card.Rank.NINE, Card.Rank.TEN, Card.Rank.JACK, Card.Rank.QUEEN,
	Card.Rank.KING,
]

var _slots: Dictionary = {} # Card.Rank -> CardUI
var _clips: Dictionary = {} # Card.Rank -> Control (this card's own sliver-clip container)
var _filled: Dictionary = {} # Card.Rank -> bool
var _click_catcher: Control
var _choice_glow: Panel
var _hover_glow: Panel

func set_interactive(value: bool) -> void:
	interactive = value
	if is_instance_valid(_click_catcher):
		_click_catcher.mouse_filter = Control.MOUSE_FILTER_STOP if value else Control.MOUSE_FILTER_IGNORE

## Pins this foundation's local origin to a percentage point of its
## PARENT's rect -- x_pct/y_pct are 0.0-1.0. Same behavior as
## HandContainer.place_at_percent() (uses anchors, so it stays correct
## if the parent/viewport resizes); duplicated here rather than shared
## since SuitFoundation deliberately isn't a HandContainer.
func place_at_percent(x_pct: float, y_pct: float) -> void:
	anchor_left = x_pct
	anchor_right = x_pct
	anchor_top = y_pct
	anchor_bottom = y_pct
	offset_left = 0
	offset_right = 0
	offset_top = 0
	offset_bottom = 0

## Shows or hides a persistent white border around this WHOLE
## foundation -- e.g. "you need to pick one of these" while all 4 are
## choosable. Same pattern as HandContainer.show_border_glow(),
## duplicated here since SuitFoundation isn't a HandContainer. Distinct
## from the red hover glow below, which is a separate, temporary
## indicator for whichever specific foundation is currently under the
## cursor.
func show_border_glow(value: bool) -> void:
	if not is_instance_valid(_choice_glow):
		_build_choice_glow()
	_choice_glow.visible = value

func _ready() -> void:
	if _slots.is_empty():
		_build_slots()
		_build_click_catcher()

## A single full-width overlay that catches clicks for the WHOLE
## foundation, rather than wiring into each filled card's own pressed
## signal -- semantically "choose this foundation to trash" is a
## foundation-level choice, not a per-card one, and per-card click
## handling would fight with each card's own selection/hover-glow
## behavior. Added last (on top) purely for input priority; it draws
## nothing itself, so it never visually covers the cards.
func _build_click_catcher() -> void:
	_click_catcher = Control.new()
	_click_catcher.custom_minimum_size = Vector2(get_total_width(), card_size.y)
	_click_catcher.size = _click_catcher.custom_minimum_size
	_click_catcher.mouse_filter = Control.MOUSE_FILTER_STOP if interactive else Control.MOUSE_FILTER_IGNORE
	_click_catcher.gui_input.connect(_on_click_catcher_gui_input)
	_click_catcher.mouse_entered.connect(_on_click_catcher_mouse_entered)
	_click_catcher.mouse_exited.connect(_on_click_catcher_mouse_exited)
	add_child(_click_catcher)

func _on_click_catcher_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			foundation_pressed.emit(self)

func _build_choice_glow() -> void:
	_choice_glow = _build_glow_panel(Color(1, 1, 1), 5, 8.0, 10)
	add_child(_choice_glow)

func _build_hover_glow() -> void:
	_hover_glow = _build_glow_panel(Color(1.0, 0.15, 0.15), 4, 6.0, 8)
	# Above the white choice glow, so hovering one specific foundation
	# during a choice reads clearly as "this one" on top of "pick one".
	_hover_glow.z_index = 1001
	add_child(_hover_glow)

## Shared builder for both glow panels -- same transparent-center,
## border-only StyleBoxFlat approach used throughout this project
## (CardUI's own glow, HandContainer's border glow). No drop-shadow,
## same reasoning as those: a shadow blur reads as a hazy fill at this
## scale rather than a crisp edge.
func _build_glow_panel(color: Color, border_width: int, margin: float, corner_radius: int) -> Panel:
	var panel := Panel.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0)
	style.border_color = color
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(corner_radius)
	panel.add_theme_stylebox_override("panel", style)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.visible = false
	panel.position = Vector2(-margin, -margin)
	panel.size = Vector2(get_total_width() + margin * 2.0, card_size.y + margin * 2.0)
	panel.z_index = 1000
	return panel

## Only ever fires while interactive is true -- _click_catcher's own
## mouse_filter is IGNORE otherwise (see set_interactive()), so hover
## events never reach it when this foundation isn't choosable at all.
func _on_click_catcher_mouse_entered() -> void:
	if not is_instance_valid(_hover_glow):
		_build_hover_glow()
	_hover_glow.visible = true

func _on_click_catcher_mouse_exited() -> void:
	if is_instance_valid(_hover_glow):
		_hover_glow.visible = false

func _build_slots() -> void:
	for i in RANK_ORDER.size():
		var rank: Card.Rank = RANK_ORDER[i]
		var card_data := Card.new()
		card_data.suit = suit
		card_data.rank = rank

		# Every card -- shadow OR filled -- renders ONLY its own exposed
		# sliver via a clip_contents container sized to that strip, for
		# its entire lifetime. No two cards ever share a pixel this way,
		# which is what actually eliminates double-blended transparency
		# among the shadows (not compensating for overlap after the
		# fact -- tried a group-wide opacity approach; still showed
		# banding, likely from small alpha imperfections in the baked
		# card textures compounding across many overlapping layers --
		# but simply not producing any overlap in the first place), and
		# it's ALSO why a filled card keeps showing the same amount as
		# its shadow did: filling it never changes the clip, only the
		# card's own texture/opacity inside that same fixed window.
		# The last card (King) has nothing to its right, so it gets its
		# full width.
		var is_last: bool = i == RANK_ORDER.size() - 1
		var clip_width: float = card_size.x if is_last else card_spacing

		var clip: Control = Control.new()
		clip.clip_contents = true
		clip.position = Vector2(i * card_spacing, 0)
		clip.custom_minimum_size = Vector2(clip_width, card_size.y)
		clip.size = clip.custom_minimum_size
		clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		clip.z_index = i
		add_child(clip)

		var slot: CardUI = CardUI.new()
		slot.normal_size = card_size
		clip.add_child(slot)
		slot.position = Vector2.ZERO
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot.set_card(card_data, art, true)
		slot.modulate.a = shadow_opacity

		_slots[rank] = slot
		_clips[rank] = clip
		_filled[rank] = false

## True once all 13 ranks are filled.
func is_complete() -> bool:
	return not _filled.values().has(false)

## Fills in the slot for `card`'s rank -- must match this foundation's
## suit. Fades the shadow up to full opacity rather than snapping.
## Stays inside the same clip it had as a shadow -- see _build_slots()
## -- so it shows exactly as much of the card as the shadow did, not
## the full card. Returns false (does nothing) if the card doesn't
## belong here or that slot's already filled.
func fill_slot(card: Card) -> bool:
	if card.suit != suit:
		return false
	if _filled.get(card.rank, false):
		return false

	var slot: CardUI = _slots[card.rank]
	slot.mouse_filter = Control.MOUSE_FILTER_STOP
	slot.set_card(card, art, true)

	var tween: Tween = create_tween()
	tween.tween_property(slot, "modulate:a", 1.0, reveal_duration)

	_filled[card.rank] = true
	card_filled.emit(card.rank)
	if not _filled.values().has(false):
		suit_completed.emit()
	return true

## The inverse of fill_slot(): removes the filled card at `rank` (if
## any), reverting that slot back to its shadow state, and returns the
## removed Card data (e.g. to route it to a discard pile). Returns
## null if that slot wasn't filled.
func trash_slot(rank: Card.Rank) -> Card:
	if not _filled.get(rank, false):
		return null

	var slot: CardUI = _slots[rank]
	var removed_data: Card = slot.card_data

	slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var shadow_data := Card.new()
	shadow_data.suit = suit
	shadow_data.rank = rank
	slot.set_card(shadow_data, art, true)
	slot.modulate.a = shadow_opacity

	_filled[rank] = false
	return removed_data

## Trashes every currently-filled slot, resetting them all to shadows,
## and returns the removed cards' data in rank order (e.g. to fly them
## all to a discard pile). Empty array if nothing was filled.
func trash_all() -> Array[Card]:
	var removed: Array[Card] = []
	for rank in RANK_ORDER:
		var data: Card = trash_slot(rank)
		if data:
			removed.append(data)
	return removed

## True if `rank` hasn't been filled in yet.
func is_slot_empty(rank: Card.Rank) -> bool:
	return not _filled.get(rank, false)

## The next rank still needed, in Ace-to-King order. Null if complete.
## Only useful if your game wants to enforce sequential filling --
## this class itself doesn't require it.
func get_next_needed_rank() -> Variant:
	for rank in RANK_ORDER:
		if not _filled.get(rank, false):
			return rank
	return null

## Global screen position of a given rank's slot -- used by
## CardAnimator.play_into_foundation() to know where to fly a card to.
func get_slot_global_position(rank: Card.Rank) -> Vector2:
	var slot: CardUI = _slots.get(rank)
	return slot.global_position if slot else global_position

## Total width of the full 13-card row: 12 gaps of card_spacing, plus
## the final (King) card's full width.
func get_total_width() -> float:
	return (RANK_ORDER.size() - 1) * card_spacing + card_size.x

## Wraps `foundation` in a clip_contents container showing only its
## top `sliver_height` px -- for stacking several SuitFoundations
## vertically with slight overlap using the same principle _build_slots()
## already uses horizontally: no two translucent things share a pixel,
## so there's nothing left to double-blend. Overlapping the raw
## foundations directly (or wrapping them in anything that DOESN'T
## clip, like a plain Control or a CanvasGroup) would reproduce the
## same banding this was built to avoid.
##
## Call this BEFORE adding `foundation` to the scene tree -- add the
## returned wrapper instead, in the same spot you'd have added the
## foundation. Position the WRAPPER, not the foundation (its position
## gets reset to (0,0) inside the wrapper).
##
## Pass show_full = true for the bottom-most foundation in the stack --
## it has nothing below it to peek out from under, so it should render
## completely rather than being clipped.
static func wrap_for_vertical_stack(foundation: SuitFoundation,
		sliver_height: float, show_full: bool = false) -> Control:
	var clip: Control = Control.new()
	clip.clip_contents = true
	var height: float = foundation.card_size.y if show_full else sliver_height
	clip.custom_minimum_size = Vector2(foundation.get_total_width(), height)
	clip.size = clip.custom_minimum_size
	clip.add_child(foundation)
	foundation.position = Vector2.ZERO
	return clip
