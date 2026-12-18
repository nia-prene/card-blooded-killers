class_name ChipContainer
extends Control
## A visual stack of "chips" (a currency/resource token) laid out left
## to right, each overlapping the previous by `overlap` (default 50%)
## -- the rightmost chip renders on top. Purely a COUNT display; it
## doesn't know or care what the chips are FOR (buying discards,
## scoring, whatever) -- that's entirely up to whatever game code owns
## it.
##
## Assign your chip art to chip_texture once you have it. Until then,
## a plain gold circle placeholder is drawn instead, so the container
## is visually testable before the real asset arrives.

@export var chip_texture: Texture2D
@export var chip_size: Vector2 = Vector2(48, 48)
## Overlap fraction between consecutive chips -- 0.5 (default) means
## each chip covers half of the one before it, leaving only 50% of
## each earlier chip's width visible.
@export var overlap: float = 0.5

signal chip_count_changed(count: int)

var _chip_count: int = 0
var _chip_visuals: Array[Control] = []

func get_chip_count() -> int:
	return _chip_count

func set_chip_count(count: int) -> void:
	_chip_count = max(count, 0)
	_rebuild()
	chip_count_changed.emit(_chip_count)

func add_chips(n: int) -> void:
	set_chip_count(_chip_count + n)

## Attempts to spend `n` chips. All-or-nothing: returns false (and
## spends nothing) if there aren't enough; otherwise deducts them and
## returns true.
func spend_chips(n: int) -> bool:
	if _chip_count < n:
		return false
	set_chip_count(_chip_count - n)
	return true

## Pins this container's local origin to a percentage point of its
## PARENT's rect -- x_pct/y_pct are 0.0-1.0. Same pattern as
## HandContainer/SuitFoundation's own place_at_percent().
func place_at_percent(x_pct: float, y_pct: float) -> void:
	anchor_left = x_pct
	anchor_right = x_pct
	anchor_top = y_pct
	anchor_bottom = y_pct
	offset_left = 0
	offset_right = 0
	offset_top = 0
	offset_bottom = 0

func _rebuild() -> void:
	for visual in _chip_visuals:
		visual.queue_free()
	_chip_visuals.clear()

	var step: float = chip_size.x * (1.0 - overlap)
	for i in _chip_count:
		var chip: Control = _make_chip_visual()
		chip.position = Vector2(i * step, 0)
		chip.z_index = i # rightmost (highest i) renders on top
		add_child(chip)
		_chip_visuals.append(chip)

	var total_width: float = (step * max(_chip_count - 1, 0) + chip_size.x) if _chip_count > 0 else 0.0
	custom_minimum_size = Vector2(total_width, chip_size.y)
	size = custom_minimum_size

func _make_chip_visual() -> Control:
	if chip_texture:
		var sprite: TextureRect = TextureRect.new()
		sprite.custom_minimum_size = chip_size
		sprite.size = chip_size
		sprite.texture = chip_texture
		# Same fix as everywhere else in this project that shows a
		# texture at a specific size: EXPAND_IGNORE_SIZE, or the
		# control's minimum size balloons to the texture's native
		# pixel size (Control's default is EXPAND_KEEP_SIZE).
		sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		sprite.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		sprite.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return sprite

	# Placeholder until chip_texture is assigned.
	var placeholder: Panel = Panel.new()
	placeholder.custom_minimum_size = chip_size
	placeholder.size = chip_size
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.85, 0.65, 0.13)
	style.border_color = Color(0.5, 0.35, 0.05)
	style.set_border_width_all(2)
	style.set_corner_radius_all(int(chip_size.x / 2.0))
	placeholder.add_theme_stylebox_override("panel", style)
	placeholder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return placeholder
