extends CanvasLayer

## Match overlay: countdown timer, prize pool and earned PHP, ammo and reload, top-N room leaderboard,
## frenzy gauge (time + per-hit fill) and frenzy propagation to weapon/NPCs/spawner, and end-of-match flow
## (clearing projectiles/obstacles, [member GAME_END_SCENE] overlay, play again to entry scene).
##
## Leaderboard data rows use scene [Label]s named [code]R1[/code]–[code]R5[/code], [code]N1[/code]–[code]N5[/code], [code]S1[/code]–[code]S5[/code]
## under [code]Leaderboard/VBoxContainer/GridContainer[/code] (after the header row). Layout and fonts are editor-owned;
## code only sets [member Label.text] and a temporary highlight color on the name column for the player row.
const LEADERBOARD_TOP_N := 5
const _LB_ROW_COLOR_PLAYER := Color(1, 0.9, 0.22, 1)

const START_TIME_SEC := 60.0
## Bar reaches 100% from time alone when this many seconds remain (linear over the prior window).
const FRENZY_FULL_TIME_REMAINING_SEC := 10.0
const WEAPON_NODE := ^"Path2D/PathFollow2D/Player/Weapon"
const NPC_NODE_NAME := ^"NpcCannons"
const WEAPON_GROUP := "alkanshot_weapon"
const GAME_END_SCENE := preload("res://scenes/game_end_screen.tscn")
const GAME_ENTRY_SCENE := "res://scenes/game_entry.tscn"
## Nodes in this group must implement [method set_alkanshot_time_expired].
const MATCH_TIME_LISTENERS := &"alkanshot_match_time"
## [PlayerWeapon] suppresses fire when the pointer is over this layer (see [method _screen_point_over_match_hud]).
const MATCH_HUD_GROUP := &"alkanshot_match_hud"
const _FONT_VCR := "res://assets/fonts/vcr_osd_mono/VCR_OSD_MONO_1.001.ttf"

@export_group("Frenzy bar")
## Each Alkansya hit adds (this value divided by player count) to the 0–100 frenzy bar, stacked with the time-based fill.
@export_range(0.1, 100.0, 0.1) var frenzy_hit_bar_increment: float = 10.0

@onready var _prize_title: Label = $TopUI/PrizePoolPanel/PrizeTitle
@onready var _prize_value: Label = $TopUI/PrizePoolPanel/PrizeValue
@onready var _earned_title: Label = $TopUI/EarnedPanel/EarnedTitle
@onready var _earned_value: Label = $TopUI/EarnedPanel/EarnedValue
@onready var _time_label: Label = $TimerCorner/TimeLabel
@onready var _ammo_label: Label = $AmmoCorner/AmmoBox/AmmoLabel
@onready var _ammo_count: Label = $AmmoCorner/AmmoBox/AmmoCount
@onready var _leaderboard_title: Label = $Leaderboard/VBoxContainer/Title
@onready var _reload_button: ReloadButton = $ReloadButton
@onready var _lb_grid: GridContainer = $Leaderboard/VBoxContainer/GridContainer
@onready var _frenzy_gauge: FrenzyBarGauge = $FrenzyGaugeContainer
@onready var _frenzy_title: Label = $FrenzyBarTitle

## Seconds remaining in the match; [method _process] decrements until zero.
var _time_left: float = START_TIME_SEC
## When true, match end has run once (timer hit zero, listeners notified, end screen shown).
var _time_expired_announced := false
## True after the frenzy bar has filled and frenzy gameplay modifiers are active until time runs out.
var _frenzy_gameplay_active: bool = false
## Copied from [Label] FrenzyBarTitle in the scene on startup; not overwritten by code except frenzy-active variant.
var _frenzy_title_idle_text: String = ""

var _lb_rank_labels: Array[Label] = []
var _lb_name_labels: Array[Label] = []
var _lb_score_labels: Array[Label] = []
var _weapon: Node
var _game_end_screen: CanvasLayer = null
var _font_overlay: Font
var _last_hud_reload_pack_ms: int = -100000
const _HUD_RELOAD_INPUT_DEBOUNCE_MS := 120


## Binds [ScoreManager] and frenzy gauge signals, applies fonts, seeds economy/time UI, and defers weapon hookup
## so the current scene’s weapon exists.
func _ready() -> void:
	add_to_group(String(MATCH_HUD_GROUP))
	set_process_input(true)
	_apply_overlay_font()
	if _frenzy_title != null:
		_frenzy_title_idle_text = _frenzy_title.text.strip_edges()
	_bind_leaderboard_rows_if_needed()
	if not ScoreManager.npc_competitors_registered.is_connected(_on_npc_competitors_registered):
		ScoreManager.npc_competitors_registered.connect(_on_npc_competitors_registered)
	if not ScoreManager.npc_leaderboard_changed.is_connected(update_ui):
		ScoreManager.npc_leaderboard_changed.connect(update_ui)

	ScoreManager.prize_pool_changed.connect(_on_prize_pool_changed)
	ScoreManager.earned_changed.connect(_on_earned_changed)
	if not ScoreManager.alkansya_strike_frenzy.is_connected(_on_alkansya_strike_frenzy):
		ScoreManager.alkansya_strike_frenzy.connect(_on_alkansya_strike_frenzy)
	if _frenzy_gauge != null and not _frenzy_gauge.frenzy_filled.is_connected(_on_frenzy_gauge_filled):
		_frenzy_gauge.frenzy_filled.connect(_on_frenzy_gauge_filled)
	_on_prize_pool_changed(ScoreManager.prize_pool_php)
	_on_earned_changed(ScoreManager.earned_php)
	_time_left = START_TIME_SEC
	_frenzy_gameplay_active = false
	if _frenzy_gauge != null:
		_frenzy_gauge.reset_gauge()
	_refresh_frenzy_label_text()
	_refresh_time_label()
	_refresh_frenzy_bar()
	call_deferred("_deferred_reset_frenzy_gameplay")
	call_deferred("_connect_weapon_ammo")
	## NpcCannons may have registered before this node connected; also handles late signal.
	_on_npc_competitors_registered()
	if _reload_button != null and not _reload_button.reload_pressed.is_connected(_on_reload_pressed):
		_reload_button.reload_pressed.connect(_on_reload_pressed)


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			_try_reload_on_hud_pointer(mb.position)
	elif event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			_try_reload_on_hud_pointer(st.position)


## True when [param screen_px] lies over this HUD (hovered control under this layer, or any direct [Control] child’s global rect).
func _screen_point_over_match_hud(screen_px: Vector2) -> bool:
	var hover: Control = get_viewport().gui_get_hovered_control()
	if hover != null:
		return _control_is_under_this_hud(hover)
	for child in get_children():
		if child is Control and (child as Control).get_global_rect().has_point(screen_px):
			return true
	return false


func _control_is_under_this_hud(c: Control) -> bool:
	var n: Node = c
	while n != null:
		if n == self:
			return true
		n = n.get_parent()
	return false


func _is_hover_descendant_of_reload_button(hover: Control) -> bool:
	if _reload_button == null:
		return false
	var n: Node = hover
	while n != null:
		if n == _reload_button:
			return true
		n = n.get_parent()
	return false


## Pointer down on match HUD (but not on [member _reload_button] alone — it uses [signal ReloadButton.reload_pressed]): consumes the reload offer if active.
func _try_reload_on_hud_pointer(screen_px: Vector2) -> void:
	if not _screen_point_over_match_hud(screen_px):
		return
	var hover: Control = get_viewport().gui_get_hovered_control()
	if hover != null and _is_hover_descendant_of_reload_button(hover):
		return
	if hover == null and _reload_button != null and _reload_button.get_global_rect().has_point(screen_px):
		return
	if _reload_button != null and _reload_button.disabled:
		return
	if _weapon == null or not _weapon.has_method("add_ammo"):
		return
	var now := Time.get_ticks_msec()
	if now - _last_hud_reload_pack_ms < _HUD_RELOAD_INPUT_DEBOUNCE_MS:
		return
	_last_hud_reload_pack_ms = now
	_weapon.call("add_ammo", 50)
	if _reload_button != null:
		_reload_button.disabled = true


## Refreshes leaderboard layout after NPC slots are known (also used when NPCs register before HUD is ready).
func _on_npc_competitors_registered() -> void:
	_bind_leaderboard_rows_if_needed()
	update_ui()


## Sorts NPCs plus the player by score and fills the grid’s top [constant LEADERBOARD_TOP_N] rows; highlights the player name.
func update_ui() -> void:
	if _lb_rank_labels.is_empty():
		return
	var entries: Array[Dictionary] = []
	for npc_name in ScoreManager.get_registered_npc_names():
		var nm := str(npc_name)
		entries.append({
			"name": nm,
			"score": ScoreManager.get_npc_hit_count(nm),
			"is_player": false,
		})
	entries.append({
		"name": "You",
		"score": ScoreManager.earned_php,
		"is_player": true,
	})
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["score"]) > int(b["score"]))
	var n_show := mini(LEADERBOARD_TOP_N, entries.size())
	for i in LEADERBOARD_TOP_N:
		if i < n_show:
			_lb_rank_labels[i].text = str(i + 1)
			_lb_name_labels[i].text = str(entries[i]["name"])
			var is_player_row := bool(entries[i].get("is_player", false))
			var sc: int = int(entries[i]["score"])
			_lb_score_labels[i].text = ScoreFormatting.format_commas_no_currency(sc) if is_player_row else str(sc)
			_set_lb_row_colors(i, is_player_row)
		else:
			_lb_rank_labels[i].text = ""
			_lb_name_labels[i].text = ""
			_lb_score_labels[i].text = ""
			_set_lb_row_colors(i, false)


## Clears custom colors except a gold tint on the name label when [param highlight_player_name] is true.
func _set_lb_row_colors(row: int, highlight_player_name: bool) -> void:
	if row < 0 or row >= _lb_rank_labels.size():
		return
	_lb_rank_labels[row].remove_theme_color_override(&"font_color")
	_lb_score_labels[row].remove_theme_color_override(&"font_color")
	if highlight_player_name:
		_lb_name_labels[row].add_theme_color_override(&"font_color", _LB_ROW_COLOR_PLAYER)
	else:
		_lb_name_labels[row].remove_theme_color_override(&"font_color")


## Caches references to [code]R*[/code] / [code]N*[/code] / [code]S*[/code] labels under the leaderboard grid (once per run).
func _bind_leaderboard_rows_if_needed() -> void:
	if _lb_rank_labels.size() == LEADERBOARD_TOP_N:
		return
	var ranks: Array[Label] = []
	var names: Array[Label] = []
	var scores: Array[Label] = []
	for i in range(1, LEADERBOARD_TOP_N + 1):
		var rk: Label = _lb_grid.get_node_or_null("R%d" % i) as Label
		var nm: Label = _lb_grid.get_node_or_null("N%d" % i) as Label
		var sc: Label = _lb_grid.get_node_or_null("S%d" % i) as Label
		if rk == null or nm == null or sc == null:
			push_error(
				"HUD: Leaderboard needs R1..R5, N1..N5, S1..S5 as Labels under GridContainer (missing row %d)." % i
			)
			return
		ranks.append(rk)
		names.append(nm)
		scores.append(sc)
	_lb_rank_labels = ranks
	_lb_name_labels = names
	_lb_score_labels = scores


## Loads the shared VCR font and applies it to top-bar, timer, ammo, frenzy title, and all leaderboard labels.
func _apply_overlay_font() -> void:
	var res: Resource = load(_FONT_VCR)
	if not res is Font:
		push_warning("HUD: overlay font missing or invalid at %s" % _FONT_VCR)
		return
	_font_overlay = res
	var labels: Array[Label] = [
		_prize_title,
		_prize_value,
		_earned_title,
		_earned_value,
		_frenzy_title,
		_leaderboard_title,
		_time_label,
		_ammo_label,
		_ammo_count,
	]
	for lbl: Label in labels:
		if lbl != null:
			lbl.add_theme_font_override("font", _font_overlay)
	if _lb_grid != null:
		for c in _lb_grid.get_children():
			if c is Label:
				(c as Label).add_theme_font_override("font", _font_overlay)


## Counts down [member _time_left], updates timer and frenzy bar; on first expiry notifies [constant MATCH_TIME_LISTENERS],
## clears match entities, and shows the end screen.
func _process(delta: float) -> void:
	if _time_left > 0.0:
		_time_left = maxf(0.0, _time_left - delta)
	_refresh_time_label()
	_refresh_frenzy_bar()
	if _time_left <= 0.0 and not _time_expired_announced:
		_time_expired_announced = true
		_apply_frenzy_mode(false)
		_frenzy_gameplay_active = false
		_refresh_frenzy_label_text()
		get_tree().call_group(MATCH_TIME_LISTENERS, "set_alkanshot_time_expired", true)
		_trigger_match_end_fx()
		_show_game_end_screen()


## Ensures frenzy visuals/gameplay start off after the scene tree is ready (avoids ordering issues in [method _ready]).
func _deferred_reset_frenzy_gameplay() -> void:
	_apply_frenzy_mode(false)


## Fizzles player bullets in flight and destroys or triggers destruction on alkanshot obstacles when time expires.
func _trigger_match_end_fx() -> void:
	get_tree().call_group(PlayerBullet.GROUP_ALKANSHOT_ACTIVE_BULLET, "alkanshot_match_time_fizzle")
	var obstacles: Array[Node] = get_tree().get_nodes_in_group(ObstacleRuntime.GROUP_ALKANSHOT_OBSTACLE)
	for n in obstacles:
		if not is_instance_valid(n):
			continue
		if n.has_method("on_destroyed_by_bullet"):
			n.call("on_destroyed_by_bullet")
		else:
			n.queue_free()


## Builds full-room leaderboard data from [ScoreManager], instantiates [member GAME_END_SCENE] once, and wires [code]play_again_pressed[/code].
func _show_game_end_screen() -> void:
	if _game_end_screen != null and is_instance_valid(_game_end_screen):
		return
	var entries: Array[Dictionary] = []
	for npc_name in ScoreManager.get_registered_npc_names():
		var nm := str(npc_name)
		var hits := ScoreManager.get_npc_hit_count(nm)
		entries.append({
			"name": nm,
			"earned": hits,
			"is_player": false,
		})
	entries.append({
		"name": "You",
		"earned": ScoreManager.earned_php,
		"is_player": true,
	})
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["earned"]) > int(b["earned"]))
	var lb_rows: Array[Dictionary] = []
	var player_rank := 1
	for i in entries.size():
		var e: Dictionary = entries[i]
		var rank := i + 1
		if bool(e.get("is_player", false)):
			player_rank = rank
		lb_rows.append({
			"rank": rank,
			"name": str(e["name"]),
			"earned": int(e["earned"]),
			"is_player": bool(e.get("is_player", false)),
		})
	var player_data := {
		"earned": ScoreManager.earned_php,
		"rank": player_rank,
	}
	var inst := GAME_END_SCENE.instantiate() as CanvasLayer
	_game_end_screen = inst
	var host := get_tree().current_scene
	if host == null:
		host = get_tree().root
	host.add_child(inst)
	if inst.has_signal("play_again_pressed") and not inst.play_again_pressed.is_connected(_on_game_end_play_again):
		inst.play_again_pressed.connect(_on_game_end_play_again)
	inst.populate_end_screen(player_data, lb_rows)


## Drops the end overlay, resets match economy on the autoload, and returns to the entry scene.
func _on_game_end_play_again() -> void:
	_game_end_screen = null
	ScoreManager.reset_match_economy()
	get_tree().change_scene_to_file(GAME_ENTRY_SCENE)


## Locates the player weapon under the current scene or [constant WEAPON_GROUP], subscribes to [code]ammo_changed[/code], and syncs initial counts.
func _connect_weapon_ammo() -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	var w: Node = scene.get_node_or_null(^"Path2D/PathFollow2D/Player/Weapon")
	if w == null:
		w = get_tree().get_first_node_in_group(WEAPON_GROUP)
	if w != null and w.has_signal("ammo_changed"):
		_weapon = w
		if not w.ammo_changed.is_connected(_on_ammo_changed):
			w.ammo_changed.connect(_on_ammo_changed)
		if w.has_method("get_ammo_snapshot"):
			var snap: Variant = w.call("get_ammo_snapshot")
			if snap is Dictionary:
				_on_ammo_changed(int(snap.get("current", 0)), int(snap.get("max", 1)))


## Returns NPC cannon count plus one (player), minimum 1; used to split per-hit frenzy bar increments.
func _get_player_count() -> int:
	var scene := get_tree().current_scene
	var n_npcs := 0
	if scene != null:
		var npcs: Node = scene.get_node_or_null(NPC_NODE_NAME)
		if npcs != null and npcs.get("npc_count") != null:
			n_npcs = int(npcs.get("npc_count"))
	return maxi(1, n_npcs + 1)


## Progress 0–1 from match start toward full time-based bar contribution at [constant FRENZY_FULL_TIME_REMAINING_SEC] seconds left.
func _frenzy_time_fill_ratio() -> float:
	var span := START_TIME_SEC - FRENZY_FULL_TIME_REMAINING_SEC
	if span <= 0.001:
		return 1.0
	return clampf((START_TIME_SEC - _time_left) / span, 0.0, 1.0)


## Pushes the clock-driven portion of the frenzy gauge (0–100 points) into [member _frenzy_gauge].
func _refresh_frenzy_bar() -> void:
	if _frenzy_gauge == null:
		return
	var t_fill := _frenzy_time_fill_ratio() * 100.0
	_frenzy_gauge.set_time_fill_points(t_fill)


## Sets [member _frenzy_title] to idle copy from the scene or a frenzy-active variant while [member _frenzy_gameplay_active] is true.
func _refresh_frenzy_label_text() -> void:
	if _frenzy_title == null:
		return
	var baseline := _frenzy_title_idle_text
	if baseline.is_empty():
		baseline = _frenzy_title.text.strip_edges()
		_frenzy_title_idle_text = baseline
	if _frenzy_gameplay_active:
		_frenzy_title.text = _frenzy_title_text_for_active(baseline)
	else:
		_frenzy_title.text = baseline


## If [param idle] contains "bar" (any case), replace that substring with "MODE"; otherwise append " — MAX".
func _frenzy_title_text_for_active(idle: String) -> String:
	var lower := idle.to_lower()
	var i := lower.find("bar")
	if i >= 0:
		return idle.substr(0, i) + "MODE" + idle.substr(i + 3)
	return idle + " — MAX"


## Fired when the bar reaches full; enables frenzy gameplay once per match until the timer ends.
func _on_frenzy_gauge_filled() -> void:
	if _frenzy_gameplay_active:
		return
	_frenzy_gameplay_active = true
	_apply_frenzy_mode(true)
	_refresh_frenzy_label_text()


## Adds a share of [member frenzy_hit_bar_increment] to the gauge for each alkansya strike (split across player count).
func _on_alkansya_strike_frenzy() -> void:
	if _frenzy_gauge == null:
		return
	var pc := float(_get_player_count())
	_frenzy_gauge.add_frenzy(frenzy_hit_bar_increment / pc)


## Toggles frenzy behavior on the player weapon, [constant NPC_NODE_NAME], and the alkanshot spawner when present.
func _apply_frenzy_mode(active: bool) -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	var w: Node = scene.get_node_or_null(WEAPON_NODE)
	if w != null and w.has_method("set_frenzy_mode"):
		w.set_frenzy_mode(active)
	var npcs: Node = scene.get_node_or_null(NPC_NODE_NAME)
	if npcs != null and npcs.has_method("set_frenzy_mode"):
		npcs.set_frenzy_mode(active)
	var sp := get_tree().get_first_node_in_group("alkanshot_spawner")
	if sp != null and sp.has_method("set_frenzy_mode"):
		sp.set_frenzy_mode(active)


## Formats [member _time_left] as [code]MM:SS[/code] on [member _time_label].
func _refresh_time_label() -> void:
	var total := int(floorf(_time_left))
	total = maxi(0, total)
	var m := total / 60
	var s := total % 60
	_time_label.text = "%02d:%02d" % [m, s]


## [ScoreManager] autoload: updates the prize pool label with grouped PHP formatting.
func _on_prize_pool_changed(amount: int) -> void:
	_prize_value.text = ScoreFormatting.format_php(amount)


## [ScoreManager] autoload: earned label, ensures leaderboard rows are bound, then refreshes the grid.
func _on_earned_changed(amount: int) -> void:
	var t := ScoreFormatting.format_php(amount)
	_earned_value.text = t
	_bind_leaderboard_rows_if_needed()
	update_ui()


## Weapon [code]ammo_changed[/code]: shows current rounds and updates reload button affordance vs starting/max clip.
func _on_ammo_changed(current: int, _maximum: int) -> void:
	_ammo_count.text = str(current)
	if _reload_button != null:
		_reload_button.update_reload_availability(current, _weapon_starting_ammo_for_reload())


## Clip size used to decide when the reload offer applies ([code]starting_ammo[/code], else [code]max_ammo[/code], else default).
func _weapon_starting_ammo_for_reload() -> int:
	if _weapon != null and _weapon.get("starting_ammo") != null:
		return maxi(0, int(_weapon.get("starting_ammo")))
	if _weapon != null and _weapon.get("max_ammo") != null:
		return maxi(0, int(_weapon.get("max_ammo")))
	return ReloadButton.RELOAD_OFFER_MIN_COUNT


## Grants extra ammo through the bound weapon’s [code]add_ammo[/code] if implemented.
func _on_reload_pressed() -> void:
	if _reload_button == null:
		return
	if _weapon != null and _weapon.has_method("add_ammo"):
		_weapon.call("add_ammo", 50)
