extends Control
## Minimal sanity check for the whole pipeline: Deck -> Card -> CardUI
## -> CardTextureCache -> CardRenderPool -> CardMesh3D.
##
## Attach this script to a blank Control node as the root of a new
## scene, assign your CardArt resource to the "Card Art" field in the
## Inspector, then run it (F6). Expected sequence:
##   1. Status label appears, deck count starts at 52.
##   2. A deck (card back + count badge) appears on the right.
##   3. 5 cards deal into a fanned hand on the left, one at a time.
##   4. ~1.5s after dealing, the first card visibly flips over.
##   5. Status settles on "Done."
##
## Where it breaks is diagnostic:
##   - Status immediately shows an error about a missing CardArt ->
##     you didn't assign the "Card Art" export field below in the
##     Inspector before running.
##   - Nothing appears at all / errors about null card_mesh_scene ->
##     the CardRenderPool / CardTextureCache autoloads are registered
##     as bare .gd files instead of .tscn scenes with their @export
##     fields filled in (see chat).
##   - Deck/hand show up but cards render as blank/white -> CardArt's
##     texture slots aren't assigned, or card_material is null.
##   - Cards appear but flip() never visibly rotates -> check your
##     CardRenderRig scene's camera is actually aimed at CardSlot, and
##     that Front/Back materials are opaque (not culled from behind).

@export var card_art: CardArt

var _deck: Deck
var _hand: HandContainer
var _status: Label

func _ready() -> void:
	_status = Label.new()
	_status.position = Vector2(20, 20)
	_status.add_theme_font_size_override("font_size", 18)
	add_child(_status)

	if card_art == null:
		_status.text = "ERROR: assign a CardArt resource to the \"Card Art\" export field on this node before running."
		return

	_deck = Deck.new()
	_deck.position = Vector2(480, 60)
	_deck.art_library = card_art
	add_child(_deck)

	_hand = HandContainer.new()
	_hand.position = Vector2(60, 260)
	_hand.layout = HandContainer.LayoutMode.STACK_SQUARE
	add_child(_hand)

	_deck.card_added.connect(func(_c): _update_status())
	_deck.card_removed.connect(func(_c): _update_status())

	_update_status("Building deck...")
	_deck.build_standard_deck()
	_deck.shuffle()
	_update_status()

	await get_tree().create_timer(0.5).timeout

	for i in 5:
		var drawn: CardUI = _deck.draw_to(_hand)
		if drawn == null:
			_update_status("ERROR: draw_to() returned null -- deck may be empty or wiring is broken")
			return
		await get_tree().create_timer(0.15).timeout

	_update_status("Dealt 5. Flipping card 0 in 1.5s...")
	await get_tree().create_timer(1.5).timeout

	var cards: Array[CardUI] = _hand.get_cards()
	if cards.is_empty():
		_update_status("ERROR: hand has no cards -- draw_to()/add_card() isn't wiring up")
		return

	_update_status("Flipping...")
	await cards[0].flip()
	_update_status("Done.")

func _update_status(extra: String = "") -> void:
	var msg: String = "Deck remaining: %d | Hand: %d" % [
		_deck.get_remaining_count(), _hand.get_card_count()
	]
	if extra != "":
		msg += "\n" + extra
	_status.text = msg
