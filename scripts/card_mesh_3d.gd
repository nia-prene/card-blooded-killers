class_name CardMesh3D
extends Node3D
## The 3D visual for a card: the mesh hierarchy (front/back faces,
## corner numbers, corner pips, big face/ace art, numbered-card pip
## grid) plus the logic to paint it from a Card (data) + CardArt
## (textures/material template).
##
## Owns no camera, light, or viewport -- a CardRenderRig photographs
## it. Also doesn't permanently own a Card/CardArt: refresh(card, art)
## repaints this mesh to represent whichever card needs rendering next,
## so a handful of these can be reused across many cards instead of
## needing one CardMesh3D per Card.
##
## Path assumption: this script expects Front/Back/etc as DIRECT
## children of this node (no CardModel wrapper in between). If your
## scene still nests them under a CardModel node, either flatten it or
## change the @onready paths below to $CardModel/Front etc.

@onready var front: MeshInstance3D = $Front
@onready var back: MeshInstance3D = $Back
@onready var label_top_left: Label3D = $LabelTopLeft
@onready var label_bottom_right: Label3D = $LabelBottomRight
@onready var pip_top_left: MeshInstance3D = $PipTopLeft
@onready var pip_bottom_right: MeshInstance3D = $PipBottomRight
@onready var face_art: MeshInstance3D = $Art
@onready var pips: Node3D = $Pips

## Indices are fixed named pip slots (0-14), not row-major grid
## positions -- each rank just activates a subset of them. Requires
## the Pips node's children to be in ascending slot order (child 0 =
## slot 0, child 1 = slot 1, ...).
static var pip_patterns: Dictionary = {
	Card.Rank.TWO:   [1, 4],
	Card.Rank.THREE: [0, 1, 4],
	Card.Rank.FOUR:  [1, 2, 3, 4],
	Card.Rank.FIVE:  [0, 1, 2, 3, 4],
	Card.Rank.SIX:   [1, 4, 7, 9, 10, 12],
	Card.Rank.SEVEN: [0, 1, 4, 7, 9, 10, 12],
	Card.Rank.EIGHT: [5, 6, 7, 9, 10, 12, 13, 14],
	Card.Rank.NINE:  [0, 5, 6, 7, 9, 10, 12, 13, 14],
	Card.Rank.TEN:   [5, 6, 7, 8, 9, 10, 11, 12, 13, 14],
}

var last_card: Card
var last_art: CardArt

## Paints this mesh to represent `card` using `art`. Call any time a
## reused CardMesh3D needs to become a different card.
func refresh(card: Card, art: CardArt) -> void:
	last_card = card
	last_art = art

	var front_material: BaseMaterial3D = art.card_material.duplicate()
	front_material.albedo_texture = art.card_front
	front.material_override = front_material

	var back_material: BaseMaterial3D = art.card_material.duplicate()
	back_material.albedo_texture = art.card_back
	back.material_override = back_material

	var pip_material: BaseMaterial3D = art.card_material.duplicate()
	pip_material.albedo_texture = art.get_suit_icon(card.suit)
	pip_top_left.material_override = pip_material
	pip_bottom_right.material_override = pip_material

	var rank_color: Color = art.get_rank_color(card)
	label_top_left.text = card.get_label()
	label_top_left.font = art.card_font
	label_top_left.modulate = rank_color
	label_bottom_right.text = card.get_label()
	label_bottom_right.font = art.card_font
	label_bottom_right.modulate = rank_color

	pips.hide()
	face_art.hide()

	if card.is_number_card():
		pips.show()
		var pip_nodes: Array = pips.get_children().filter(func(n): return n is MeshInstance3D)
		for pip: MeshInstance3D in pip_nodes:
			pip.hide()
			pip.material_override = pip_material
		for active_pip in pip_patterns.get(card.rank, []):
			if active_pip < pip_nodes.size():
				pip_nodes[active_pip].show()

	elif card.is_face_card():
		face_art.show()
		var art_material: BaseMaterial3D = art.card_material.duplicate()
		art_material.albedo_texture = art.get_face_art(card.suit, card.rank)
		face_art.material_override = art_material

	elif card.is_ace():
		# Previously missing entirely -- Aces got no art and never had
		# pips/face_art visibility set, so they'd inherit whatever
		# state the mesh happened to already be in.
		face_art.show()
		var art_material: BaseMaterial3D = art.card_material.duplicate()
		art_material.albedo_texture = art.get_ace_art(card.suit)
		face_art.material_override = art_material
