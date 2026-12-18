class_name CardUI
extends Control
## Displays a Card using CardTextureCache (baked 3D renders) instead of
## the earlier procedural SVG drawing -- but keeps the exact same
## public contract as that version (pressed/drag_attempt signals,
## selected/collapsed setters, normal_size/corner_size, set_card(),
## make_drag_preview()), so HandContainer and Deck need no changes at
## all to keep working.
##
## Idle display just shows the cached static texture. Call flip() for
## an actual animated reveal, which borrows a rig from CardRenderPool
## for the duration and releases it the moment the animation ends.

## Margin the glow outline extends beyond the card's own rect.
const GLOW_MARGIN: float = 6.0

signal pressed(card: CardUI)
signal drag_attempt(card: CardUI, at_position: Vector2)

@export var normal_size: Vector2 = Vector2(100, 140)
@export var corner_size: Vector2 = Vector2(40, 56)
## Fraction of the baked texture's width/height to crop to when
## collapsed, so only the corner (number + pip) shows. Tune to match
## where your corner elements actually sit on the rendered card.
@export var collapsed_crop_fraction: Vector2 = Vector2(0.32, 0.28)
@export var glow_color: Color = Color(1.0, 0.15, 0.15)

var card_data: Card
var art: CardArt
var face_up: bool = true

var selected: bool = false : set = set_selected
var collapsed: bool = false : set = set_collapsed

var _texture_rect: TextureRect
var _glow: Panel
var _hovered: bool = false
var _flip_mesh: CardMesh3D
var _flipping: bool = false

func _ready() -> void:
	if _texture_rect == null:
		# Glow sits BEHIND the texture (added first) and slightly
		# larger than the card, so only its border/shadow ring peeks
		# out around the edges -- the texture on top covers its
		# transparent center. Being a normal child of this CardUI (not
		# some always-on-top overlay), it inherits this card's own
		# z_index, which is exactly why an overlapping higher-z card
		# correctly draws over it -- no special-casing needed for the
		# "obscured when overlapped" requirement.
		_glow = Panel.new()
		var glow_style := StyleBoxFlat.new()
		glow_style.bg_color = Color(0, 0, 0, 0)
		glow_style.border_color = glow_color
		glow_style.set_border_width_all(4)
		glow_style.shadow_color = Color(glow_color, 0.85)
		glow_style.shadow_size = 10
		glow_style.set_corner_radius_all(8)
		_glow.add_theme_stylebox_override("panel", glow_style)
		_glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_glow.visible = false
		add_child(_glow)

		_texture_rect = TextureRect.new()
		_texture_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		_texture_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_texture_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		# Purely visual -- must NOT intercept mouse input. Control's
		# default mouse_filter is STOP, and since this covers the exact
		# same full rect as `self`, leaving it unset meant IT (not the
		# outer CardUI) was "the control under the mouse", so self's
		# own mouse_entered/mouse_exited/gui_input never fired at all.
		_texture_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_texture_rect)
	mouse_filter = Control.MOUSE_FILTER_STOP
	gui_input.connect(_on_gui_input)
	if not mouse_entered.is_connected(_on_mouse_entered):
		mouse_entered.connect(_on_mouse_entered)
		mouse_exited.connect(_on_mouse_exited)
	_refresh()

## Instantly shows this card at rest, no animation -- use for
## dealing/placing cards that don't need a flip reveal.
func set_card(data: Card, library: CardArt = null, face_up_state: bool = true) -> void:
	card_data = data
	if library:
		art = library
	face_up = face_up_state
	if is_inside_tree():
		_refresh()

## Position is deliberately NOT touched here -- it used to hard-set
## position.y to an absolute -20/0, which clobbered whatever Y the
## active layout actually computed for this card (wrong for anything
## but a layout whose resting Y happens to be exactly 0). The raise
## is now applied by HandContainer's _arrange_*() functions instead,
## as an offset on top of the real resting position -- see
## selected_raise / _selection_offset() there. HandContainer's
## select_card()/deselect_card() re-run layout after toggling this,
## so the raise/lower plays as a smooth tween rather than a snap.
func set_selected(value: bool) -> void:
	selected = value
	_update_glow_visibility()

func set_collapsed(value: bool) -> void:
	collapsed = value
	_refresh()

func get_display_text() -> String:
	return card_data.get_label() if card_data else ""

func _refresh() -> void:
	custom_minimum_size = corner_size if collapsed else normal_size
	size = custom_minimum_size
	_update_glow_geometry()
	if card_data == null or art == null or _flipping:
		return # a live rig owns the texture mid-flip; leave it alone
	var tex: Texture2D = await CardTextureCache.get_front_texture(card_data) if face_up else await CardTextureCache.get_back_texture()
	if is_instance_valid(_texture_rect):
		_texture_rect.texture = _apply_collapsed_crop(tex)

func _apply_collapsed_crop(base_tex: Texture2D) -> Texture2D:
	if not collapsed or base_tex == null:
		return base_tex
	var atlas := AtlasTexture.new()
	atlas.atlas = base_tex
	atlas.region = Rect2(Vector2.ZERO, base_tex.get_size() * collapsed_crop_fraction)
	return atlas

## Native Godot behavior does the "only one card outlined" work for
## us: with mouse_filter = STOP (set in _ready()), overlapping sibling
## Controls only ever deliver mouse_entered/mouse_exited to whichever
## one is actually topmost under the cursor at that pixel -- a card
## partly covered by another never gets a spurious hover from the
## covered region, and hover correctly transfers to it once the mouse
## reaches a patch where it's genuinely on top (e.g. a fanned edge).
func _on_mouse_entered() -> void:
	_hovered = true
	_update_glow_visibility()

func _on_mouse_exited() -> void:
	_hovered = false
	_update_glow_visibility()

func _update_glow_visibility() -> void:
	if not is_instance_valid(_glow):
		return
	# selected always glows regardless of interactivity -- that's a
	# deliberate state the game can still set programmatically on a
	# locked-down hand. Hover glow, though, implies "you can do
	# something here" -- misleading if the hand doesn't actually allow
	# selecting or dragging, so it's gated on that.
	var hover_glow: bool = _hovered and _hand_allows_hover_glow()
	_glow.visible = hover_glow or selected

func _hand_allows_hover_glow() -> bool:
	var parent := get_parent()
	if parent is HandContainer:
		return parent.interactive and (parent.selectable or parent.draggable)
	# Not currently parented in a hand -- most commonly this means
	# mid-flight via CardAnimator (reparented into CardAnimator's own
	# CanvasLayer for the duration). Never glow in that state; the
	# card isn't somewhere the player can act on it yet.
	return false

## Forces hover off and refreshes glow. mouse_filter = IGNORE (set by
## CardAnimator at the start of a flight) blocks FUTURE hover events
## but doesn't retroactively fire mouse_exited -- so if this card was
## already being hovered the instant it got picked up for a flight,
## _hovered would otherwise stay stuck true for the whole trip with
## nothing to naturally clear it. Call this whenever a card is about
## to leave normal mouse-interaction context.
func clear_hover() -> void:
	_hovered = false
	_update_glow_visibility()

func _update_glow_geometry() -> void:
	if not is_instance_valid(_glow):
		return
	_glow.position = Vector2(-GLOW_MARGIN, -GLOW_MARGIN)
	_glow.size = size + Vector2(GLOW_MARGIN, GLOW_MARGIN) * 2.0

## Plays a real flip animation -- borrows a rig from CardRenderPool for
## `duration` seconds, ends on the opposite face_up state. No-op if
## already mid-flip or not yet configured via set_card().
func flip(duration: float = 0.4) -> void:
	if _flipping or card_data == null or art == null:
		return
	_flipping = true

	_flip_mesh = CardTextureCache.card_mesh_scene.instantiate()

	var rig: CardRenderRig = await CardRenderPool.acquire_async()
	rig.attach_card(_flip_mesh)             # enters tree here -- @onready resolves
	_flip_mesh.refresh(card_data, art)      # safe now
	_flip_mesh.rotation_degrees.y = 0.0 if face_up else 180.0
	_texture_rect.texture = rig.get_texture()

	var target_y: float = 180.0 if face_up else 0.0
	var tween: Tween = create_tween()
	await tween.tween_property(_flip_mesh, "rotation_degrees:y", target_y, duration).finished

	face_up = not face_up
	CardRenderPool.release(rig)
	_flip_mesh.queue_free()
	_flip_mesh = null
	_flipping = false
	_refresh()

func make_drag_preview() -> Control:
	var preview: Control = Control.new()
	preview.custom_minimum_size = size
	preview.size = size
	preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview.modulate.a = 0.85

	var rect: TextureRect = TextureRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.texture = _texture_rect.texture if _texture_rect else null
	preview.add_child(rect)

	return preview

## Mouse must move at least this far (px, while held) before a press
## counts as a drag rather than an ordinary click. Without this, any
## sub-pixel jitter during a plain click could engage full drag state.
const DRAG_THRESHOLD_PX: float = 8.0

var _press_active: bool = false
var _press_start_pos: Vector2 = Vector2.ZERO
var _drag_started: bool = false

func _on_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_press_active = true
				_drag_started = false
				_press_start_pos = get_global_mouse_position()
				pressed.emit(self)
			else:
				_press_active = false
				_drag_started = false
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _press_active and (mm.button_mask & MOUSE_BUTTON_MASK_LEFT):
			if _drag_started:
				drag_attempt.emit(self, get_global_mouse_position())
			elif get_global_mouse_position().distance_to(_press_start_pos) >= DRAG_THRESHOLD_PX:
				_drag_started = true
				drag_attempt.emit(self, get_global_mouse_position())
