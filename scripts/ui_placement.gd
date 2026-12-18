class_name UIPlacement
## Tiny static utility: percentage-based Control placement.
##
## HandContainer.place_at_percent() and SuitFoundation.place_at_percent()
## predate this and keep their own inline copies (so existing code
## calling them directly is unaffected) -- this exists for everything
## else that needs the same thing, like the plain wrapper Control
## SuitFoundation.wrap_for_vertical_stack() returns.

## Pins `control`'s origin to a percentage point of its PARENT's rect
## -- x_pct/y_pct are 0.0-1.0. Uses anchors, so it stays correctly
## placed if the parent/viewport resizes. Same caveat as the
## HandContainer/SuitFoundation versions: the parent needs to actually
## fill the area you're computing percentages of.
##
## centered = false (default): the control's TOP-LEFT corner sits at
## the percentage point, growing right/down from there. Correct for
## things like HandContainer/SuitFoundation, whose own internal
## layouts are built assuming (0,0) is a starting corner, not a
## center -- but almost certainly NOT what you want for a generic
## widget like a Button, which would end up visually offset down-and-
## right from where "50%, 50%" sounds like it should be.
##
## centered = true: the control's actual CENTER sits at the percentage
## point instead, by growing equally in both directions from the
## anchor -- what you want for a Button/Label/anything you're placing
## by its own visual center rather than a corner.
static func place_at_percent(control: Control, x_pct: float, y_pct: float, centered: bool = false) -> void:
	control.anchor_left = x_pct
	control.anchor_right = x_pct
	control.anchor_top = y_pct
	control.anchor_bottom = y_pct
	control.offset_left = 0
	control.offset_right = 0
	control.offset_top = 0
	control.offset_bottom = 0
	if centered:
		control.grow_horizontal = Control.GROW_DIRECTION_BOTH
		control.grow_vertical = Control.GROW_DIRECTION_BOTH
