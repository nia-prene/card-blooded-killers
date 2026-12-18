class_name Card
extends Resource
## Pure data for a playing card: suit + rank only. No visuals, no
## scene-tree dependency -- CardMesh3D (a Node3D) reads one of these
## plus a CardArt to paint itself. Safe to create in bulk (Card.new(),
## full_deck_52()) for deck/hand data without touching the scene tree.

enum Suit { SPADES, HEARTS, DIAMONDS, CLUBS }
enum Rank {
	TWO = 2, THREE, FOUR, FIVE, SIX, SEVEN, EIGHT, NINE, TEN,
	JACK, QUEEN, KING, ACE
}

@export var suit: Suit = Suit.SPADES
@export var rank: Rank = Rank.ACE

func get_suit_name() -> String:
	match suit:
		Suit.SPADES: return "Spades"
		Suit.HEARTS: return "Hearts"
		Suit.DIAMONDS: return "Diamonds"
		Suit.CLUBS: return "Clubs"
	return ""

func get_label() -> String:
	match rank:
		Rank.JACK: return "J"
		Rank.QUEEN: return "Q"
		Rank.KING: return "K"
		Rank.ACE: return "A"
		_: return str(int(rank))

func is_red() -> bool:
	return suit == Suit.HEARTS or suit == Suit.DIAMONDS

func is_black() -> bool:
	return suit == Suit.SPADES or suit == Suit.CLUBS

func is_face_card() -> bool:
	return rank == Rank.JACK or rank == Rank.QUEEN or rank == Rank.KING

func is_ace() -> bool:
	return rank == Rank.ACE

func is_rank(check_rank : Rank) -> bool:
	return rank == check_rank

func is_number_card() -> bool:
	return int(rank) >= 2 and int(rank) <= 10

func to_dict() -> Dictionary:
	return {"suit": suit, "rank": rank}

static func from_dict(d: Dictionary) -> Card:
	var card := Card.new()
	card.suit = d.get("suit", Suit.SPADES)
	card.rank = d.get("rank", Rank.ACE)
	return card

## Builds a standard 52-card deck, unshuffled.
static func full_deck_52() -> Array[Card]:
	var cards: Array[Card] = []
	for s in Suit.values():
		for r in Rank.values():
			var card := Card.new()
			card.suit = s
			card.rank = r
			cards.append(card)
	return cards
