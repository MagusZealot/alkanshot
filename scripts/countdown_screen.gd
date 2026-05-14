extends CanvasLayer

signal countdown_finished

@export var countdown_time: int = 5
@export var outer_speed: float = 3.0
@export var inner_speed: float = -4.5
## Extra horizontal offset for the digit "1" so it lines up with the rings (narrow glyph / 7-segment shape).
@export var digit_one_nudge_px: float = -28.0

@onready var outer_ring: TextureRect = $CenterContainer/OuterRingGraphic
@onready var inner_ring: TextureRect = $CenterContainer/InnerRingGraphic
@onready var _number_slot: Control = $CenterContainer/NumberSlot
@onready var _number_label: Label = $CenterContainer/NumberSlot/NumberLabel
@onready var _tick_timer: Timer = $TickTimer

var _remaining: int = 0
var _pop_tween: Tween

const _FONT_DSEG7 := "res://assets/fonts/dseg7/DSEG7-Classic-MINI/DSEG7ClassicMini-Regular.ttf"
const _DIGITS_FOR_SLOT_SIZE := ["2", "3", "4", "5"]
const _POP_SCALE := Vector2(1.2, 1.2)
const _POP_HALF_DURATION_SEC := 0.1


## Wires signals, hides the layer until [method start_countdown], sizes the digit slot, and centers ring pivots.
func _ready() -> void:
	_apply_digital_font()
	_tick_timer.timeout.connect(_on_tick_timer_timeout)
	visible = false
	_number_label.resized.connect(_center_number_in_slot)
	_number_slot.resized.connect(_center_number_in_slot)
	_apply_digit_slot_size()
	call_deferred("_center_number_in_slot")
	await get_tree().process_frame
	_update_ring_pivots()


## Rotates the decorative rings while the countdown overlay is visible.
func _process(delta: float) -> void:
	if not visible:
		return
	outer_ring.rotation += outer_speed * delta
	inner_ring.rotation += inner_speed * delta


## Shows the layer, resets state from [member countdown_time], and starts one-second ticks (or finishes immediately if time is 0).
func start_countdown() -> void:
	_kill_pop_tween_if_running()
	_tick_timer.stop()
	_remaining = maxi(0, countdown_time)
	_number_label.scale = Vector2.ONE
	_set_displayed_number(_remaining)
	_update_ring_pivots()
	visible = true
	if _remaining <= 0:
		_finish_without_ticks()
		return
	_tick_timer.wait_time = 1.0
	_tick_timer.start()


## Fires once per second: decrements the displayed number, plays a pop tween until zero, then finishes.
func _on_tick_timer_timeout() -> void:
	_remaining -= 1
	_set_displayed_number(_remaining)
	if _remaining > 0:
		_pop_number_label()
	else:
		_finish_without_ticks()


## Stops timers/tweens, emits [signal countdown_finished], and removes this node from the tree.
func _finish_without_ticks() -> void:
	_tick_timer.stop()
	_kill_pop_tween_if_running()
	countdown_finished.emit()
	queue_free()


## Loads the 7-segment font and applies it to the number label, with warnings if the resource is missing or wrong type.
func _apply_digital_font() -> void:
	var digital_font: Resource = load(_FONT_DSEG7)
	if digital_font is Font:
		_number_label.add_theme_font_override("font", digital_font)
	elif digital_font != null:
		push_warning("CountdownScreen: expected Font at %s" % _FONT_DSEG7)
	else:
		push_warning("CountdownScreen: missing font %s" % _FONT_DSEG7)


## Sets [member _number_slot] minimum size from the widest/tallest sample digits so layout does not jump between numbers.
func _apply_digit_slot_size() -> void:
	var saved_text := _number_label.text
	var max_w := 0.0
	var max_h := 0.0
	for d in _DIGITS_FOR_SLOT_SIZE:
		_number_label.text = d
		var m := _number_label.get_minimum_size()
		max_w = maxf(max_w, m.x)
		max_h = maxf(max_h, m.y)
	_number_label.text = saved_text
	_number_slot.custom_minimum_size = Vector2(max_w, max_h)


## Updates the label text for the current countdown value and recenters it in the slot.
func _set_displayed_number(value: int) -> void:
	_number_label.text = str(value)
	_center_number_in_slot()


## Horizontally and vertically centers the label in the slot, applies the digit-1 nudge, and sets scale pivot to the label center.
func _center_number_in_slot() -> void:
	var nudge := digit_one_nudge_px if _remaining == 1 else 0.0
	_number_label.position.x = (_number_slot.size.x - _number_label.size.x) * 0.5 + nudge
	_number_label.position.y = (_number_slot.size.y - _number_label.size.y) * 0.5
	_number_label.pivot_offset = _number_label.size * 0.5


## Places each ring's rotation pivot at its visual center so [member outer_speed] / [member inner_speed] spin correctly.
func _update_ring_pivots() -> void:
	outer_ring.pivot_offset = outer_ring.size * 0.5
	inner_ring.pivot_offset = inner_ring.size * 0.5


## Brief scale-up then bounce-back on the number label for each tick before zero.
func _pop_number_label() -> void:
	_kill_pop_tween_if_running()
	_pop_tween = create_tween()
	_pop_tween.set_parallel(false)
	_number_label.scale = Vector2.ONE
	_pop_tween.tween_property(
		_number_label, "scale", _POP_SCALE, _POP_HALF_DURATION_SEC
	).set_trans(Tween.TRANS_SPRING).set_ease(Tween.EASE_OUT)
	_pop_tween.tween_property(
		_number_label, "scale", Vector2.ONE, _POP_HALF_DURATION_SEC
	).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)


## Stops the label pop tween so a new countdown or tick does not stack tweens on the same node.
func _kill_pop_tween_if_running() -> void:
	if _pop_tween != null and _pop_tween.is_running():
		_pop_tween.kill()
