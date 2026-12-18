extends Node
## Autoload singleton -- register as "CardTextureCache" in Project
## Settings > Autoload (register it AFTER CardRenderPool, since baking
## borrows a rig from that pool).
##
## Bakes one static front texture per unique (suit, rank) -- not per
## card instance, since two 7s of hearts are pixel-identical -- plus
## one shared back texture. This is what idle cards (deck, hand,
## opponents) actually display; only cards mid-flip touch
## CardRenderPool directly.

@export var card_mesh_scene: PackedScene ## your CardMesh3D.tscn
@export var art: CardArt

var _front_cache: Dictionary = {} # "suit_rank" -> Texture2D
var _back_texture: Texture2D

func _key(card: Card) -> String:
	return "%d_%d" % [card.suit, card.rank]

func is_front_cached(card: Card) -> bool:
	return _front_cache.has(_key(card))

func is_back_cached() -> bool:
	return _back_texture != null

## Returns the cached front texture, baking it first if this is the
## first time this (suit, rank) has been requested. Instant on every
## call after that. Always await this -- it's cheap when cached.
func get_front_texture(card: Card) -> Texture2D:
	var key: String = _key(card)
	if not _front_cache.has(key):
		_front_cache[key] = await _bake_front(card)
	return _front_cache[key]

## Returns the shared back texture, baking it once if needed.
func get_back_texture() -> Texture2D:
	if _back_texture == null:
		_back_texture = await _bake_back()
	return _back_texture

## Bakes every unique (suit, rank) plus the back up front -- call this
## once during a loading screen so no gameplay moment pays the
## first-bake cost. 52 sequential bakes; each borrows the pool briefly
## and releases before the next starts.
func preload_all() -> void:
	for card in Card.full_deck_52():
		await get_front_texture(card)
	await get_back_texture()

func _bake_front(card: Card) -> Texture2D:
	var mesh: CardMesh3D = card_mesh_scene.instantiate()
	return await _photograph(mesh, card)

func _bake_back() -> Texture2D:
	# Every card's back looks the same, so paint a throwaway card just
	# to get a mesh with the right back material, then photograph it
	# rotated to face-down. NOTE: assumes rotating 180 on Y is what
	# shows the back to this rig's camera -- flip the axis/angle here
	# if your model's front/back faces are oriented differently.
	var mesh: CardMesh3D = card_mesh_scene.instantiate()
	return await _photograph(mesh, Card.new(), 180.0)

## Parents `mesh` under a rig BEFORE calling refresh() -- refresh()
## reaches through @onready vars (front/back/pips/etc), which only
## resolve once the node has actually entered the scene tree and
## _ready() has run. Calling refresh() on a bare instantiate()'d node
## hits nulls across the board.
func _photograph(mesh: CardMesh3D, card: Card, y_rotation: float = 0.0) -> Texture2D:
	var rig: CardRenderRig = await CardRenderPool.acquire_async()
	rig.attach_card(mesh)          # enters tree here -- _ready() runs, @onready resolves
	mesh.refresh(card, art)        # safe now
	mesh.rotation_degrees.y = y_rotation
	# Let it actually render before we grab a frame -- one frame is
	# usually enough but two is a cheap safety margin.
	await get_tree().process_frame
	await get_tree().process_frame
	var img: Image = rig.get_texture().get_image()
	var tex: ImageTexture = ImageTexture.create_from_image(img)
	CardRenderPool.release(rig)
	mesh.queue_free()
	return tex
