extends CanvasLayer
## Autoload singleton -- register this script as "DragManager" in
## Project Settings > Autoload. Handles picking a card up out of its
## HandContainer, following the mouse with a ghost preview, drawing the
## drag-line feedback (via DragDrawLayer), and dropping the card into
## whichever registered HandContainer is under the cursor on release.
##
## (No class_name here on purpose -- this node is meant to be referred
## to by its autoload name "DragManager", not instantiated directly.)

var dragging_card: CardUI = null
var source_hand: HandContainer = null

var _preview: Control = null
var _origin_pos: Vector2 = Vector2.ZERO
var _registered_hands: Array[HandContainer] = []
var _draw_layer: DragDrawLayer

func _ready() -> void:
	layer = 100
	_draw_layer = DragDrawLayer.new()
	_draw_layer.drag_manager = self
	add_child(_draw_layer)

func register_hand(hand: HandContainer) -> void:
	if not _registered_hands.has(hand):
		_registered_hands.append(hand)

func unregister_hand(hand: HandContainer) -> void:
	_registered_hands.erase(hand)

func start_drag(card: CardUI, from_hand: HandContainer) -> void:
	if dragging_card:
		cancel_drag()
	dragging_card = card
	source_hand = from_hand
	_origin_pos = card.get_global_rect().get_center()

	_preview = card.make_drag_preview()
	add_child(_preview)
	_update_preview_position()

	card.modulate.a = 0.35
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.clear_hover() # mouse_filter alone won't fire mouse_exited if
	# this card was already being hovered right when it got picked up
	_draw_layer.visible = true
	_draw_layer.queue_redraw()

func _process(_delta: float) -> void:
	if dragging_card:
		_update_preview_position()
		_draw_layer.queue_redraw()

func _update_preview_position() -> void:
	if _preview:
		_preview.global_position = get_viewport().get_mouse_position() - _preview.size * 0.5

func get_origin() -> Vector2:
	return _origin_pos

## Ends the drag. If a target hand is given (and differs from the
## source), the card is moved there. Otherwise the drag is treated as
## a cancel and the card stays in its source hand.
func end_drag(target_hand: HandContainer = null) -> bool:
	if not dragging_card:
		return false
	var success: bool = false
	if target_hand and target_hand != source_hand:
		source_hand.remove_card(dragging_card)
		dragging_card.modulate.a = 1.0
		dragging_card.mouse_filter = Control.MOUSE_FILTER_STOP
		target_hand.add_card(dragging_card)
		success = true
	else:
		dragging_card.modulate.a = 1.0
		dragging_card.mouse_filter = Control.MOUSE_FILTER_STOP
	_cleanup()
	return success

func cancel_drag() -> void:
	if dragging_card:
		dragging_card.modulate.a = 1.0
		dragging_card.mouse_filter = Control.MOUSE_FILTER_STOP
	_cleanup()

func _cleanup() -> void:
	if _preview:
		_preview.queue_free()
		_preview = null
	dragging_card = null
	source_hand = null
	_draw_layer.visible = false

## _input (not _unhandled_input) is deliberate: _unhandled_input only
## receives events nothing else consumed, and every CardUI has
## mouse_filter = STOP -- since the dragged card itself is still
## sitting at its original position the whole time (only a separate
## ghost preview follows the cursor), releasing over ANY card
## (including the one being dragged) would swallow the release event
## before it ever reached here, leaving the drag stuck forever.
## _input fires before GUI dispatch, so it sees the release regardless
## of what's underneath. Not calling set_input_as_handled() means
## normal clicks (when nothing is being dragged) still pass through
## to GUI processing completely unaffected.
func _input(event: InputEvent) -> void:
	if not dragging_card:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
			var mouse_pos: Vector2 = get_viewport().get_mouse_position()
			var target: HandContainer = null
			for hand in _registered_hands:
				if hand.get_global_rect().has_point(mouse_pos):
					target = hand
					break
			end_drag(target)
	elif event is InputEventKey:
		var k := event as InputEventKey
		if k.pressed and k.keycode == KEY_ESCAPE:
			cancel_drag()
