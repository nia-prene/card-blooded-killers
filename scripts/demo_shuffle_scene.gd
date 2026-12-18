extends Control
## Demo: one Deck and three HandContainers arranged around it. Deals an
## opening hand to each, then forever picks a random card from a
## random hand and animates it (random spin + a coin-flip on whether
## to also flip face) into a different random hand.
##
## Setup: attach to a blank Control root in a new scene, assign your
## CardArt resource to the "Card Art" field in the Inspector, run it
## (F6). Requires CardRenderPool, CardTextureCache, and CardAnimator to
## already be registered as autoloads.

@export var card_art: CardArt
@export var initial_deal: int = 5
@export var move_interval_min: float = 0.8
@export var move_interval_max: float = 2.0

var _deck: Deck
var _hands: Array[HandContainer] = []
var _status: Label

func _ready() -> void:
	# place_at_percent() computes against THIS node's rect, so it needs
	# to actually fill the viewport for "50%" to mean the middle of the
	# screen rather than the middle of some smaller default rect.
	set_anchors_preset(Control.PRESET_FULL_RECT)

	_status = Label.new()
	_status.position = Vector2(20, 20)
	_status.add_theme_font_size_override("font_size", 16)
	add_child(_status)

	if card_art == null:
		_status.text = "ERROR: assign a CardArt resource to the \"Card Art\" export field before running."
		return

	_build_table()

	for hand in _hands:
		hand.card_added.connect(func(_c): _update_status())
		hand.card_removed.connect(func(_c): _update_status())

	_update_status("Dealing...")
	_deck.build_standard_deck()
	_deck.shuffle()

	for hand in _hands:
		CardAnimator.deal_cards(_deck, hand, initial_deal, 0.0, false, 0.4, 0.1)
		await get_tree().create_timer(initial_deal * 0.1 + 0.4).timeout

	_update_status("Dealt. Shuffling cards between hands...")
	_run_shuffle_loop()

func _build_table() -> void:
	_deck = Deck.new()
	_deck.place_at_percent(0.5, 0.1)
	_deck.art_library = card_art
	add_child(_deck)

	var hand_a: HandContainer = HandContainer.new()
	hand_a.name = "HandA"
	hand_a.place_at_percent(0.35, 0.8)
	hand_a.layout = HandContainer.LayoutMode.FAN_CIRCULAR
	add_child(hand_a)

	var hand_b: HandContainer = HandContainer.new()
	hand_b.name = "HandB"
	hand_b.place_at_percent(0.05, 0.35)
	hand_b.layout = HandContainer.LayoutMode.STACK_SQUARE
	add_child(hand_b)

	var hand_c: HandContainer = HandContainer.new()
	hand_c.name = "HandC"
	hand_c.place_at_percent(0.85, 0.35)
	hand_c.layout = HandContainer.LayoutMode.STACK_SQUARE
	add_child(hand_c)

	_hands = [hand_a, hand_b, hand_c]

## Runs forever -- stops naturally when the scene/node is freed, since
## the awaited timer signal just never fires again after that.
func _run_shuffle_loop() -> void:
	while true:
		await get_tree().create_timer(randf_range(move_interval_min, move_interval_max)).timeout
		_do_random_move()

func _do_random_move() -> void:
	var sources: Array = _hands.filter(func(h: HandContainer): return h.get_card_count() > 0)
	if sources.is_empty():
		return
	var source: HandContainer = sources[randi() % sources.size()]
	var targets: Array = _hands.filter(func(h: HandContainer): return h != source)
	var target: HandContainer = targets[randi() % targets.size()]

	var cards: Array[CardUI] = source.get_cards()
	var card: CardUI = cards[randi() % cards.size()]

	var spin: float = randf_range(0.0, 2.0)
	var flip: bool = randf() < 0.5
	CardAnimator.move_card(card, source, target, spin, flip, 0.6)

func _update_status(extra: String = "") -> void:
	if _deck == null or _hands.is_empty():
		return
	var msg: String = "Deck: %d" % _deck.get_remaining_count()
	for hand in _hands:
		msg += " | %s: %d" % [hand.name, hand.get_card_count()]
	if extra != "":
		msg += "\n" + extra
	_status.text = msg
