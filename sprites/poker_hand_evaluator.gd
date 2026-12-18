class_name PokerHandEvaluator
## Static poker-style hand detection over a set of Card (data, not
## CardUI) -- works on any Array[Card], independent of HandContainer.
## HandContainer's own evaluate_selected()/has_*() methods are thin
## wrappers around this, operating on the currently selected cards.
##
## evaluate() classifies the cards AS GIVEN -- it doesn't search
## combinations within a larger set for you (see HandContainer's
## get_combinations()/get_all_combinations() for that). Straight/
## flush/straight-flush/royal-flush only make sense with exactly 5
## cards and are gated on that; the counting-based checks (pair,
## three/four of a kind, two pair) work on any size set.

enum HandType {
	HIGH_CARD, PAIR, TWO_PAIR, THREE_OF_A_KIND, STRAIGHT, FLUSH,
	FULL_HOUSE, FOUR_OF_A_KIND, STRAIGHT_FLUSH, ROYAL_FLUSH,
}

## Classifies `cards` as the single best poker hand type they form.
static func evaluate(cards: Array[Card]) -> HandType:
	var rank_counts: Dictionary = _count_ranks(cards)
	var counts: Array = rank_counts.values()
	counts.sort()
	counts.reverse() # descending, e.g. [3, 2] for a full house

	var is_flush: bool = has_flush(cards)
	var is_straight: bool = has_straight(cards)

	if is_straight and is_flush:
		return HandType.ROYAL_FLUSH if _is_royal(cards) else HandType.STRAIGHT_FLUSH
	if counts.size() > 0 and counts[0] == 4:
		return HandType.FOUR_OF_A_KIND
	if counts.size() > 1 and counts[0] == 3 and counts[1] == 2:
		return HandType.FULL_HOUSE
	if is_flush:
		return HandType.FLUSH
	if is_straight:
		return HandType.STRAIGHT
	if counts.size() > 0 and counts[0] == 3:
		return HandType.THREE_OF_A_KIND
	if counts.size() > 1 and counts[0] == 2 and counts[1] == 2:
		return HandType.TWO_PAIR
	if counts.size() > 0 and counts[0] == 2:
		return HandType.PAIR
	return HandType.HIGH_CARD

## True if any rank appears at least twice. Checks for the GROUPING
## being present, not that it's the exact best hand -- has_pair() on a
## full house is still true, matching how most games actually want to
## ask "is there a pair in here" rather than "is this hand EXACTLY a
## pair and nothing better".
static func has_pair(cards: Array[Card]) -> bool:
	return _max_rank_count(cards) >= 2

static func has_two_pair(cards: Array[Card]) -> bool:
	return _pair_count(cards) >= 2

static func has_three_of_a_kind(cards: Array[Card]) -> bool:
	return _max_rank_count(cards) >= 3

static func has_four_of_a_kind(cards: Array[Card]) -> bool:
	return _max_rank_count(cards) >= 4

static func has_full_house(cards: Array[Card]) -> bool:
	return evaluate(cards) == HandType.FULL_HOUSE

## Exactly 5 cards, all the same suit.
static func has_flush(cards: Array[Card]) -> bool:
	return cards.size() == 5 and _suit_count(cards) == 1

## Exactly 5 cards, consecutive ranks (Ace counts high OR low for a
## wheel: A-2-3-4-5).
static func has_straight(cards: Array[Card]) -> bool:
	if cards.size() != 5:
		return false
	var ranks: Array = []
	for c in cards:
		ranks.append(c.rank)
	ranks.sort()
	if ranks == [Card.Rank.TWO, Card.Rank.THREE, Card.Rank.FOUR, Card.Rank.FIVE, Card.Rank.ACE]:
		return true
	for i in range(1, ranks.size()):
		if int(ranks[i]) != int(ranks[i - 1]) + 1:
			return false
	return true

static func has_straight_flush(cards: Array[Card]) -> bool:
	return has_straight(cards) and has_flush(cards)

static func has_royal_flush(cards: Array[Card]) -> bool:
	return evaluate(cards) == HandType.ROYAL_FLUSH

static func _is_royal(cards: Array[Card]) -> bool:
	var ranks: Array = []
	for c in cards:
		ranks.append(c.rank)
	ranks.sort()
	return ranks == [Card.Rank.TEN, Card.Rank.JACK, Card.Rank.QUEEN, Card.Rank.KING, Card.Rank.ACE]

static func _count_ranks(cards: Array[Card]) -> Dictionary:
	var counts: Dictionary = {}
	for c in cards:
		counts[c.rank] = counts.get(c.rank, 0) + 1
	return counts

static func _max_rank_count(cards: Array[Card]) -> int:
	var best: int = 0
	for v in _count_ranks(cards).values():
		best = max(best, v)
	return best

static func _pair_count(cards: Array[Card]) -> int:
	var pairs: int = 0
	for v in _count_ranks(cards).values():
		if v == 2:
			pairs += 1
	return pairs

static func _suit_count(cards: Array[Card]) -> int:
	var suits: Dictionary = {}
	for c in cards:
		suits[c.suit] = true
	return suits.size()

# ---------------------------------------------------------------------
# "Loose" versions: work on ANY number of cards (2+), checking whether
# the pattern exists as a SUBSET somewhere within the given cards,
# rather than requiring the whole set to be exactly that shape --
# useful for hands bigger than 5 (e.g. a 7-card hold'em-style hand)
# where you want "is there a straight IN here", not "are these five
# cards, specifically, a straight". Separate from the strict versions
# above (which evaluate() depends on for standard 5-card poker
# ranking), so these don't change evaluate()'s behavior.
# ---------------------------------------------------------------------

## True if any rank appears at least `n` times. Generalizes
## has_pair()/has_three_of_a_kind()/has_four_of_a_kind() to arbitrary n
## (e.g. 5+ of a kind in a game with duplicate cards or wildcards).
static func has_n_of_a_kind(cards: Array[Card], n: int) -> bool:
	return _max_rank_count(cards) >= n

## Length of the longest run of consecutive ranks present among the
## given cards (0 if none, 1 if only isolated ranks with no
## neighbors). Deduplicates ranks first (several cards of the same
## rank only count once) and accounts for the Ace playing low
## (A-2-3-...) as well as high.
static func get_longest_straight_run(cards: Array[Card]) -> int:
	var ranks: Dictionary = {}
	for c in cards:
		ranks[int(c.rank)] = true
	if ranks.has(int(Card.Rank.ACE)):
		ranks[1] = true # Ace can also anchor a low run (A-2-3-...)

	var longest: int = 0
	for value in ranks.keys():
		# Only measure a run from its actual start (nothing already
		# extends it from value - 1), so each run gets counted once.
		if ranks.has(value - 1):
			continue
		var length: int = 0
		var v: int = value
		while ranks.has(v):
			length += 1
			v += 1
		longest = max(longest, length)
	return longest

## True if a run of at least `min_length` consecutive ranks exists
## ANYWHERE among the given cards' ranks. Defaults to 5 (a full
## straight); pass a smaller min_length to catch partial runs too --
## e.g. has_straight_loose(cards, 3) counts a bare 2-3-4, and
## has_straight_loose(cards, 2) counts even just 2-3. Works with as
## few as 2 cards; doesn't require the selection to number exactly 5.
static func has_straight_loose(cards: Array[Card], min_length: int = 5) -> bool:
	return get_longest_straight_run(cards) >= min_length

## Length of the longest same-suit consecutive-rank run present among
## the given cards (0 if none).
static func get_longest_straight_flush_run(cards: Array[Card]) -> int:
	var by_suit: Dictionary = {} # Card.Suit -> Array[Card]
	for c in cards:
		if not by_suit.has(c.suit):
			by_suit[c.suit] = []
		by_suit[c.suit].append(c)
	var longest: int = 0
	for suit_cards in by_suit.values():
		longest = max(longest, get_longest_straight_run(suit_cards))
	return longest

## True if any suit has a run of at least `min_length` consecutive
## ranks among the given cards. Defaults to 5 (a full straight flush);
## pass a smaller min_length for partial runs -- e.g.
## has_straight_flush_loose(cards, 3) counts a bare 2C-3C-4C, and
## has_straight_flush_loose(cards, 2) counts even just 2C-3C.
static func has_straight_flush_loose(cards: Array[Card], min_length: int = 5) -> bool:
	return get_longest_straight_flush_run(cards) >= min_length

## True if any suit has all of 10, J, Q, K, A present among the given
## cards.
static func has_royal_flush_loose(cards: Array[Card]) -> bool:
	var ranks_by_suit: Dictionary = {} # Card.Suit -> Dictionary(rank -> true)
	for c in cards:
		if not ranks_by_suit.has(c.suit):
			ranks_by_suit[c.suit] = {}
		ranks_by_suit[c.suit][c.rank] = true
	var royal: Array = [Card.Rank.TEN, Card.Rank.JACK, Card.Rank.QUEEN, Card.Rank.KING, Card.Rank.ACE]
	for ranks_present in ranks_by_suit.values():
		var has_all: bool = true
		for r in royal:
			if not ranks_present.has(r):
				has_all = false
				break
		if has_all:
			return true
	return false

## True if any suit has at least 5 cards among the given cards
## (doesn't require the selection to number exactly 5).
static func has_flush_loose(cards: Array[Card]) -> bool:
	var suit_counts: Dictionary = {}
	for c in cards:
		suit_counts[c.suit] = suit_counts.get(c.suit, 0) + 1
	for v in suit_counts.values():
		if v >= 5:
			return true
	return false

## Given exactly 5 ranks known to form a straight (as validated by
## has_straight()), returns their positions in SuitFoundation's
## canonical ring order [ACE, TWO, THREE, ..., KING] as a sorted
## [low_index, high_index] pair. Because the player's hand can only
## ever contain ranks 2-10 (every face card and Ace lives in the
## dealer's pile from the start), a played straight flush is always a
## simple non-wrapping run here -- no separate wheel/high-ace handling
## needed. Used by the rescue mechanic to walk the ring outward with
## wraparound in both directions -- see SuitFoundation.RANK_ORDER.
static func get_straight_ring_bounds(ranks: Array) -> Array:
	var indices: Array = []
	for r in ranks:
		indices.append(SuitFoundation.RANK_ORDER.find(r))
	indices.sort()
	return [indices[0], indices[indices.size() - 1]]
