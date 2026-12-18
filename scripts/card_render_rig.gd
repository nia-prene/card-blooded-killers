class_name CardRenderRig
extends SubViewport
## A reusable "photo booth": your already-tuned SubViewport + Camera3D +
## Light3D. CardRenderPool checks these out to whichever CardMesh3D
## needs to be actively rendered (mid-flip, mid-deal, etc) and reclaims
## them once the animation settles.
##
## Attach this script directly to your existing SubViewport scene --
## the one with your camera/light already dialed in. No new node
## structure required; it just needs *a* Node3D child to park cards
## under, which it will create for you if one isn't already there.

signal freed(rig: CardRenderRig)

var busy: bool = false
var current_card: Node3D = null

@onready var _slot: Node3D = _find_or_create_slot()

func _ready() -> void:
	# SubViewport shares its parent's World3D by default. Since the
	# pool runs several rigs side by side, without this every rig's
	# camera renders every OTHER rig's currently-attached card too --
	# which is exactly what "ghost cards baked into some textures"
	# looks like when two bakes happen concurrently.
	own_world_3d = true

func _find_or_create_slot() -> Node3D:
	for child in get_children():
		if child is Node3D and child.name == "CardSlot":
			return child
	var slot := Node3D.new()
	slot.name = "CardSlot"
	add_child(slot)
	return slot

## Parks a CardMesh3D in front of this rig's camera and starts
## rendering every frame. Unconditionally clears everything under
## _slot first -- not just current_card -- so a mesh that somehow got
## left behind (an error mid-bake, a skipped detach_card(), etc) can
## never linger and bleed into a later render.
func attach_card(card_mesh: Node3D) -> void:
	for child in _slot.get_children():
		_slot.remove_child(child)
		child.queue_free()
	current_card = card_mesh
	if card_mesh.get_parent():
		card_mesh.get_parent().remove_child(card_mesh)
	_slot.add_child(card_mesh)
	card_mesh.transform = Transform3D.IDENTITY
	busy = true
	render_target_update_mode = SubViewport.UPDATE_ALWAYS

## Releases the current card and stops rendering. Does NOT free the
## card_mesh -- caller decides whether to pool it, reparent it
## elsewhere, or queue_free() it.
func detach_card() -> void:
	if current_card and current_card.get_parent() == _slot:
		_slot.remove_child(current_card)
	current_card = null
	busy = false
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	freed.emit(self)
