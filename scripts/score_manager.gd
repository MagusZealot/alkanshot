class_name ScoreFormatting
extends Node

signal earned_changed(new_earned: int)
signal prize_pool_changed(new_prize: int)
## Emitted once per Alkansya strike (player or NPC bullet) for HUD / frenzy pacing.
signal alkansya_strike_frenzy()
## Emitted when [method assign_npc_competitors_for_count] finishes (including count 0).
signal npc_competitors_registered()
## Emitted when a registered NPC's hit count changes (leaderboard refresh).
signal npc_leaderboard_changed()

const NPC_NAMES_JSON_PATH := "res://data/npc_names.json"
const INITIAL_PRIZE_POOL_PHP := 2_000_000

## Lifetime total earned in PHP (increments by 1 per player target hit).
var earned_php: int = 0
## Remaining prize pool in PHP; starts at [constant INITIAL_PRIZE_POOL_PHP] and decreases by 1 per hit (floors at 0).
var prize_pool_php: int = INITIAL_PRIZE_POOL_PHP

var _npc_name_pool: Array = []
var _npc_names_ordered: PackedStringArray = PackedStringArray()
var _npc_hits: Dictionary = {} ## String -> int


func _ready() -> void:
	_load_npc_name_pool()
	_emit_initial_state()


func _load_npc_name_pool() -> void:
	_npc_name_pool.clear()
	if not FileAccess.file_exists(NPC_NAMES_JSON_PATH):
		push_warning("npc_names.json not found at %s" % NPC_NAMES_JSON_PATH)
		return
	var file := FileAccess.open(NPC_NAMES_JSON_PATH, FileAccess.READ)
	if file == null:
		return
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK:
		file.close()
		push_error("npc_names.json parse error")
		return
	file.close()
	var data: Variant = json.data
	if data is Dictionary and data.has("names") and data["names"] is Array:
		_npc_name_pool = data["names"]


func _emit_initial_state() -> void:
	prize_pool_changed.emit(prize_pool_php)
	earned_changed.emit(earned_php)


## Resets earned and prize pool for a new run (e.g. after "play again"). Autoload state survives [method SceneTree.change_scene_to_file].
func reset_match_economy() -> void:
	earned_php = 0
	prize_pool_php = INITIAL_PRIZE_POOL_PHP
	_emit_initial_state()


## Assigns unique display names to [code]count[/code] NPC cannon slots and resets their hit tallies. Call from [NpcCannons] when cannon count is known.
func assign_npc_competitors_for_count(count: int) -> PackedStringArray:
	_npc_names_ordered.clear()
	_npc_hits.clear()
	var out := PackedStringArray()
	var n := maxi(0, count)
	if n <= 0:
		npc_competitors_registered.emit()
		return out
	if _npc_name_pool.is_empty():
		_load_npc_name_pool()
	if _npc_name_pool.is_empty():
		npc_competitors_registered.emit()
		return out
	var pool: Array = _npc_name_pool.duplicate()
	pool.shuffle()
	var psz: int = pool.size()
	for i in n:
		var raw: String = str(pool[i % psz])
		var nm := raw
		var dupe_guard := 0
		while _npc_hits.has(nm):
			dupe_guard += 1
			nm = "%s_%d" % [raw, dupe_guard]
		_npc_names_ordered.append(nm)
		_npc_hits[nm] = 0
		out.append(nm)
	npc_competitors_registered.emit()
	return out


func get_registered_npc_names() -> PackedStringArray:
	return _npc_names_ordered


func get_npc_hit_count(npc_name: String) -> int:
	return int(_npc_hits.get(npc_name, 0))


## Player bullet: drain shared prize pool by 1 and credit earned PHP.
func register_player_target_hit() -> void:
	_drain_prize_pool_one()
	earned_php += 1
	earned_changed.emit(earned_php)


## Non-player bullet: drain prize pool; if [param shooter_display_name] matches a registered NPC, increment their leaderboard hits.
func register_external_prize_hit(shooter_display_name: String = "") -> void:
	_drain_prize_pool_one()
	if shooter_display_name != "" and _npc_hits.has(shooter_display_name):
		_npc_hits[shooter_display_name] = int(_npc_hits[shooter_display_name]) + 1
		npc_leaderboard_changed.emit()


func _drain_prize_pool_one() -> void:
	prize_pool_php = maxi(0, prize_pool_php - 1)
	prize_pool_changed.emit(prize_pool_php)


func notify_alkansya_strike_for_frenzy() -> void:
	alkansya_strike_frenzy.emit()


static func format_php(amount: int) -> String:
	var neg := amount < 0
	var n: int = absi(amount)
	var chunks: PackedStringArray = PackedStringArray()
	while n >= 1000:
		chunks.insert(0, "%03d" % (n % 1000))
		n /= 1000
	chunks.insert(0, str(n))
	var num := ",".join(chunks)
	return ("-" if neg else "") + "PHP " + num


## Same thousands grouping as [method format_php] without the [code]PHP[/code] prefix (for leaderboard score columns).
static func format_commas_no_currency(amount: int) -> String:
	var s := format_php(amount)
	if s.begins_with("-PHP "):
		return "-%s" % s.substr(5).strip_edges()
	if s.begins_with("PHP "):
		return s.substr(4).strip_edges()
	return s
