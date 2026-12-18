class_name DragDrawLayer
extends Control
## Draws a curved guide line from a dragged card's origin to the
## current cursor position -- the same drag-line feedback used in the
## previous project. Lives as a child of DragManager and is driven by
## it; you shouldn't need to touch this directly.

var drag_manager = null
@export var line_color: Color = Color(1, 1, 1, 0.6)
@export var line_width: float = 3.0
@export var segments: int = 24
@export var curve_strength: float = 0.4

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	visible = false

func _draw() -> void:
	if not drag_manager or not drag_manager.dragging_card:
		return
	var from: Vector2 = drag_manager.get_origin()
	var to: Vector2 = get_viewport().get_mouse_position()
	var control_offset: Vector2 = Vector2(0, -abs(to.y - from.y) * curve_strength)

	var points: PackedVector2Array = PackedVector2Array()
	for i in range(segments + 1):
		var t: float = float(i) / float(segments)
		var p: Vector2 = from.lerp(to, t) + control_offset * sin(t * PI)
		points.append(p)

	draw_polyline(points, line_color, line_width, true)
	draw_circle(to, line_width * 1.5, line_color)
