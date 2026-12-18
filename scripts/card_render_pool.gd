extends Node
## Autoload singleton -- register as "CardRenderPool" in Project
## Settings > Autoload. Owns a small fixed pool of CardRenderRig
## viewports shared across every card currently mid-animation. Idle
## cards never touch this pool -- they just display a cached static
## texture (front/back baked once per suit+rank, not per instance).
##
## Size the pool to your realistic worst case: how many cards could
## plausibly be flipping/dealing at the exact same moment. A dealing
## animation for a 5-card hand might want ~5; a single "flip to
## reveal" interaction might only ever need 1-2. Bigger pool = more
## simultaneous animations, more baseline viewport memory.

@export var pool_size: int = 6
@export var rig_scene: PackedScene ## your tuned SubViewport+Camera+Light scene, script = CardRenderRig

signal rig_freed

var _rigs: Array[CardRenderRig] = []

func _ready() -> void:
	for i in pool_size:
		var rig: CardRenderRig = rig_scene.instantiate()
		add_child(rig)
		rig.freed.connect(_on_rig_freed)
		_rigs.append(rig)

## Returns a free rig immediately, marking it busy before returning --
## claiming happens atomically here, not left for the caller to do
## later via attach_card(), so there's no window where a rig is
## "found free" but not yet actually reserved. Returns null if every
## rig is currently busy. Use this when you'd rather skip/queue the
## animation yourself than wait.
func acquire() -> CardRenderRig:
	for rig in _rigs:
		if not rig.busy:
			rig.busy = true
			return rig
	return null

## Awaitable version -- resolves as soon as a rig frees up. Safe to
## call even when the pool is fully busy; a burst of simultaneous flip
## requests just queues naturally instead of failing.
##
## Usage: var rig := await CardRenderPool.acquire_async()
func acquire_async() -> CardRenderRig:
	var rig := acquire()
	while rig == null:
		await rig_freed
		rig = acquire()
	return rig

## Call when an animation finishes. Detaches the card and marks the
## rig free again (this also fires rig_freed for anyone waiting).
func release(rig: CardRenderRig) -> void:
	rig.detach_card()

func _on_rig_freed(_rig: CardRenderRig) -> void:
	rig_freed.emit()
