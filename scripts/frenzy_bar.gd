class_name FrenzyBarGauge
extends MarginContainer

signal frenzy_filled

const _MAX_BAR_INSET_PX := 48.0
## Used for "effectively zero" minimum-size and inset checks.
const _MIN_CUSTOM_MIN_EPS := 0.001
const _FILLED_EMIT_THRESHOLD := 0.02
const _AT_MAX_UI_THRESHOLD := 0.05

@export var max_frenzy: float = 100.0
@export var tween_duration_sec: float = 0.3

## When [code]true[/code], the script does not change [code]TrackPanel[/code], [code]FrenzyBarWrap[/code], or [code]FrenzyBar[/code]
## layout (anchors, offsets, size flags, [code]custom_minimum_size[/code] on wrap). Turn off to restore script-driven sizing.
@export var use_scene_layout: bool = true

@export_group("Bar size")
## Width in pixels. When [member use_scene_layout] is [code]false[/code] and [code]TrackPanel.custom_minimum_size[/code] is set on both axes, updates track width.
@export_range(16.0, 256.0, 1.0) var bar_width_pixels: float = 40.0:
	get:
		return _bar_w
	set(v):
		_bar_w = clampf(v, 8.0, 512.0)
		if use_scene_layout:
			return
		if is_node_ready() and _track != null and _track_defines_explicit_minimum():
			var cy := _track.custom_minimum_size.y
			_track.custom_minimum_size = Vector2(_bar_w, cy)
		_queue_apply_bar_dimensions()

## Height in pixels. When [member use_scene_layout] is [code]false[/code] and the track uses [member Control.custom_minimum_size], updates track height.
@export_range(48.0, 720.0, 1.0) var bar_height_pixels: float = 468.0:
	get:
		return _bar_h
	set(v):
		_bar_h = maxf(32.0, v)
		if use_scene_layout:
			return
		if is_node_ready() and _track != null and _track_defines_explicit_minimum():
			var cx := _track.custom_minimum_size.x
			_track.custom_minimum_size = Vector2(cx, _bar_h)
		_queue_apply_bar_dimensions()

## When greater than zero, applies uniform offsets to the bar (ignored when [member use_scene_layout] is [code]true[/code]).
@export_range(0.0, 24.0, 0.5) var bar_inset_pixels: float = 0.0:
	get:
		return _bar_inset
	set(v):
		_bar_inset = clampf(v, 0.0, _MAX_BAR_INSET_PX)
		_queue_apply_bar_insets_only()

## Last settled total (time + strike contribution), clamped to [0, max_frenzy].
var current_frenzy: float = 0.0

var _bar_w: float = 40.0
var _bar_h: float = 468.0
var _bar_inset: float = 0.0

@onready var _track: Panel = $FrenzyVBox/FrenzyBarWrap/TrackPanel
@onready var _bar: TextureProgressBar = $FrenzyVBox/FrenzyBarWrap/FrenzyBar

var _time_fill: float = 0.0
var _strike_fill: float = 0.0
var _tween: Tween
var _tweening_hit: bool = false
var _filled_latched: bool = false


## Connects track resize when driving layout, applies bar geometry once (and deferred), syncs progress limits, and clears fill state.
func _ready() -> void:
	if not use_scene_layout and _track != null and not _track.resized.is_connected(_on_track_resized):
		_track.resized.connect(_on_track_resized)
	if not use_scene_layout:
		_sync_bar_container_flags()
		_apply_bar_dimensions()
		call_deferred("_apply_bar_dimensions")
	_sync_bar_limits()
	if _bar != null:
		_bar.value = 0.0
	current_frenzy = 0.0


## Schedules [method _apply_bar_dimensions] after the node is ready when script-driven layout is enabled.
func _queue_apply_bar_dimensions() -> void:
	if use_scene_layout:
		return
	if is_node_ready():
		_apply_bar_dimensions()
	else:
		call_deferred("_apply_bar_dimensions")


## Schedules [method _apply_bar_insets] after the node is ready when insets change under script-driven layout.
func _queue_apply_bar_insets_only() -> void:
	if use_scene_layout:
		return
	if is_node_ready():
		_apply_bar_insets()
	else:
		call_deferred("_apply_bar_insets")


## Returns [code]true[/code] when the track has a positive [member Control.custom_minimum_size] on both axes (explicit size from inspector or setters).
func _track_defines_explicit_minimum() -> bool:
	if _track == null:
		return false
	var cms := _track.custom_minimum_size
	return cms.x > _MIN_CUSTOM_MIN_EPS and cms.y > _MIN_CUSTOM_MIN_EPS


## Copies track [member Control.custom_minimum_size] into [member bar_width_pixels] / [member bar_height_pixels] backing fields when the track defines an explicit minimum.
func _sync_backing_from_track() -> void:
	if not _track_defines_explicit_minimum():
		return
	var cms := _track.custom_minimum_size
	_bar_w = cms.x
	_bar_h = cms.y


## When the track does not use [member Control.custom_minimum_size], keeps wrap backing dimensions in sync with the laid-out track size.
func _on_track_resized() -> void:
	if use_scene_layout or _track == null or _track_defines_explicit_minimum():
		return
	var sz := _track.size
	if sz.x < 1.0 or sz.y < 1.0:
		return
	if is_equal_approx(sz.x, _bar_w) and is_equal_approx(sz.y, _bar_h):
		return
	_bar_w = sz.x
	_bar_h = sz.y
	_apply_bar_dimensions()


## Sizes the wrap, fills the track in the wrap, syncs bar flags, and applies insets when this script owns layout.
func _apply_bar_dimensions() -> void:
	if use_scene_layout or not is_inside_tree():
		return
	var wrap_ctrl := get_node_or_null("FrenzyVBox/FrenzyBarWrap") as Control
	if wrap_ctrl == null or _track == null or _bar == null:
		return
	_sync_backing_from_track()
	if _track_defines_explicit_minimum():
		var cms := _track.custom_minimum_size
		wrap_ctrl.custom_minimum_size = cms
	else:
		wrap_ctrl.custom_minimum_size = Vector2(_bar_w, _bar_h)
	_layout_track_fill_wrap()
	_sync_bar_container_flags()
	_apply_bar_insets()


## Makes the track fill [code]FrenzyBarWrap[/code] with expand fill flags (used when [member use_scene_layout] is [code]false[/code]).
func _layout_track_fill_wrap() -> void:
	_track.set_anchors_preset(Control.PRESET_FULL_RECT)
	_track.offset_left = 0.0
	_track.offset_top = 0.0
	_track.offset_right = 0.0
	_track.offset_bottom = 0.0
	_track.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_track.size_flags_vertical = Control.SIZE_EXPAND_FILL


## Centers the bar horizontally and lets it expand vertically inside the track.
func _sync_bar_container_flags() -> void:
	if _bar == null:
		return
	_bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_bar.size_flags_vertical = Control.SIZE_EXPAND_FILL


## Applies symmetric shrink offsets on the bar from [member bar_inset_pixels], or clears offsets when inset is zero.
func _apply_bar_insets() -> void:
	if use_scene_layout or _bar == null:
		return
	if bar_inset_pixels <= _MIN_CUSTOM_MIN_EPS:
		_bar.offset_left = 0.0
		_bar.offset_top = 0.0
		_bar.offset_right = 0.0
		_bar.offset_bottom = 0.0
		return
	var inset := clampf(_bar_inset, 0.0, _MAX_BAR_INSET_PX)
	_bar.offset_left = inset
	_bar.offset_top = inset
	_bar.offset_right = -inset
	_bar.offset_bottom = -inset


## Sets [member TextureProgressBar.max_value] from [member max_frenzy] and a small step for smooth display.
func _sync_bar_limits() -> void:
	if _bar == null:
		return
	_bar.max_value = maxf(0.01, max_frenzy)
	_bar.step = 0.1


## Stops tweens, clears time/strike splits and latched full state, and zeros the visible bar.
func reset_gauge() -> void:
	_kill_tween()
	_tweening_hit = false
	_time_fill = 0.0
	_strike_fill = 0.0
	current_frenzy = 0.0
	_filled_latched = false
	if _bar != null:
		_bar.value = 0.0


## Instant update for the time-driven portion (called every frame from HUD). Clamps strike room and refreshes the bar unless a hit tween is running.
func set_time_fill_points(points: float) -> void:
	_time_fill = clampf(points, 0.0, max_frenzy)
	_strike_fill = minf(_strike_fill, maxf(0.0, max_frenzy - _time_fill))
	if not _tweening_hit:
		_apply_instant_from_state()


## Adds strike fill, clamps it to remaining room above time fill, then tweens the bar to the combined total (replaces any running hit tween).
func add_frenzy(amount: float) -> void:
	if amount <= 0.0:
		return
	var room := maxf(0.0, max_frenzy - _time_fill)
	_strike_fill = clampf(_strike_fill + amount, 0.0, room)
	var dest := _clamped_frenzy_total()
	current_frenzy = dest
	if is_equal_approx(_bar.value, dest):
		_tweening_hit = false
		_check_filled(dest)
		return
	_kill_tween()
	_tweening_hit = true
	_tween = create_tween()
	_tween.tween_property(_bar, "value", dest, tween_duration_sec).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tween.finished.connect(_on_hit_tween_finished, CONNECT_ONE_SHOT)


## Returns [code]true[/code] when the bar value is at or essentially at [member max_frenzy] (UI threshold for callers).
func is_at_or_above_max() -> bool:
	if _bar == null:
		return false
	return _bar.value >= max_frenzy - _AT_MAX_UI_THRESHOLD


## Stops and clears the hit tween reference so gauge state can be overwritten safely.
func _kill_tween() -> void:
	if _tween != null:
		if _tween.is_running():
			_tween.kill()
	_tween = null


## After a strike tween completes, snaps display to [member _time_fill] + [member _strike_fill] and re-evaluates full latch.
func _on_hit_tween_finished() -> void:
	_tweening_hit = false
	_apply_instant_from_state()


## Sets [member TextureProgressBar.value] and [member current_frenzy] to the clamped time+strike total and emits [signal frenzy_filled] once per fill.
func _apply_instant_from_state() -> void:
	if _bar == null:
		return
	var dest := _clamped_frenzy_total()
	_bar.value = dest
	current_frenzy = dest
	_check_filled(dest)


## Emits [signal frenzy_filled] once when total crosses the fill threshold; clears latch when below.
func _check_filled(dest: float) -> void:
	if dest >= max_frenzy - _FILLED_EMIT_THRESHOLD:
		if not _filled_latched:
			_filled_latched = true
			frenzy_filled.emit()
	else:
		_filled_latched = false


## Returns [member _time_fill] + [member _strike_fill] clamped to [code][0, max_frenzy][/code].
func _clamped_frenzy_total() -> float:
	return clampf(_time_fill + _strike_fill, 0.0, max_frenzy)
