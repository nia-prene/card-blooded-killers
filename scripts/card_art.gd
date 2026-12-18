class_name CardArt
extends Resource
## 3D-material equivalent of the earlier 2D CardArtLibrary. Written to
## match the interface your script already calls (card_material,
## card_front, card_back, get_suit_icon(), get_face_art()) plus the
## get_ace_art() that was missing -- if you already have a CardArt
## resource, just add get_ace_art() to it rather than replacing the
## file; this is here as a drop-in reference/regeneration point.

@export_group("Material Template")
## Duplicated per-slot at paint time (front/back/pips/art each get
## their own instance so their albedo_texture can differ).
@export var card_material: BaseMaterial3D

@export_group("Card Back & Front Base")
@export var card_front: Texture2D
@export var card_back: Texture2D

@export_group("Corner Numbers")
@export var card_font: Font
@export var red_color: Color = Color(0.753, 0.224, 0.169)
@export var black_color: Color = Color(0.11, 0.11, 0.11)

func get_rank_color(card: Card) -> Color:
	return red_color if card.is_red() else black_color

@export_group("Suit Icons")
@export var spades_icon: Texture2D
@export var hearts_icon: Texture2D
@export var diamonds_icon: Texture2D
@export var clubs_icon: Texture2D

@export_group("Face Card Art (big pieces)")
@export var spades_jack: Texture2D
@export var spades_queen: Texture2D
@export var spades_king: Texture2D
@export var hearts_jack: Texture2D
@export var hearts_queen: Texture2D
@export var hearts_king: Texture2D
@export var diamonds_jack: Texture2D
@export var diamonds_queen: Texture2D
@export var diamonds_king: Texture2D
@export var clubs_jack: Texture2D
@export var clubs_queen: Texture2D
@export var clubs_king: Texture2D

@export_group("Ace Art (big pieces)")
@export var spades_ace: Texture2D
@export var hearts_ace: Texture2D
@export var diamonds_ace: Texture2D
@export var clubs_ace: Texture2D

func get_suit_icon(suit: Card.Suit) -> Texture2D:
	match suit:
		Card.Suit.SPADES: return spades_icon
		Card.Suit.HEARTS: return hearts_icon
		Card.Suit.DIAMONDS: return diamonds_icon
		Card.Suit.CLUBS: return clubs_icon
	return null

func get_face_art(suit: Card.Suit, rank: Card.Rank) -> Texture2D:
	match suit:
		Card.Suit.SPADES:
			match rank:
				Card.Rank.JACK: return spades_jack
				Card.Rank.QUEEN: return spades_queen
				Card.Rank.KING: return spades_king
		Card.Suit.HEARTS:
			match rank:
				Card.Rank.JACK: return hearts_jack
				Card.Rank.QUEEN: return hearts_queen
				Card.Rank.KING: return hearts_king
		Card.Suit.DIAMONDS:
			match rank:
				Card.Rank.JACK: return diamonds_jack
				Card.Rank.QUEEN: return diamonds_queen
				Card.Rank.KING: return diamonds_king
		Card.Suit.CLUBS:
			match rank:
				Card.Rank.JACK: return clubs_jack
				Card.Rank.QUEEN: return clubs_queen
				Card.Rank.KING: return clubs_king
	return null

func get_ace_art(suit: Card.Suit) -> Texture2D:
	match suit:
		Card.Suit.SPADES: return spades_ace
		Card.Suit.HEARTS: return hearts_ace
		Card.Suit.DIAMONDS: return diamonds_ace
		Card.Suit.CLUBS: return clubs_ace
	return null
