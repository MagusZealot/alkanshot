extends CanvasLayer

## Call after adding the scene to the tree. [param player_data] uses keys [code]earned[/code] and [code]rank[/code].
## [param leaderboard_data] full room list sorted best-first; each row: [code]rank[/code], [code]name[/code], [code]earned[/code], [code]is_player[/code]. Only top [constant LB_DISPLAY_TOP_N] are listed; if the player is below that, an 11th row shows them with their real rank.
signal play_again_pressed

const LB_DISPLAY_TOP_N := 10

const _FONT_VCR := "res://assets/fonts/vcr_osd_mono/VCR_OSD_MONO_1.001.ttf"
const _FONT_PRESS_START := "res://assets/fonts/Press_Start_2P/PressStart2P-Regular.ttf"

const _COLOR_YELLOW := Color(1.0, 0.92, 0.2, 1.0)
const _COLOR_ROW_DEFAULT := Color(0.82, 0.86, 0.9, 1.0)

const _LB_RANK_MIN := 44.0
const _LB_EARNED_MIN := 88.0

var _font_ui: Font
var _font_button: Font

@onready var _raid_ended_label: Label = $CenterContainer/MainColumn/RaidEndedLabel
@onready var _big_rank_label: Label = $CenterContainer/MainColumn/BigRankLabel
@onready var _earned_caption: Label = $CenterContainer/MainColumn/SummaryPanel/SummaryHBox/EarnedColumn/EarnedCaption
@onready var _summary_earned_value: Label = $CenterContainer/MainColumn/SummaryPanel/SummaryHBox/EarnedColumn/SummaryEarnedValue
@onready var _rank_caption: Label = $CenterContainer/MainColumn/SummaryPanel/SummaryHBox/RankColumn/RankCaption
@onready var _summary_rank_value: Label = $CenterContainer/MainColumn/SummaryPanel/SummaryHBox/RankColumn/SummaryRankValue
@onready var _leaderboard_header: Label = $CenterContainer/MainColumn/LeaderboardSection/RoomLeaderboardLabel
@onready var _leaderboard_list: VBoxContainer = $CenterContainer/MainColumn/LeaderboardSection/LeaderboardList
@onready var _play_button: Button = $CenterContainer/MainColumn/BottomSection/PlayAgainButton
@onready var _footer_label: Label = $CenterContainer/MainColumn/BottomSection/FooterLabel


func _ready() -> void:
	if _play_button == null:
		push_error("GameEndScreen: PlayAgainButton not found at expected path.")
		return
	_apply_scene_fonts()
	_play_button.pressed.connect(func() -> void:
		play_again_pressed.emit()
	)


func _apply_scene_fonts() -> void:
	var ui_res: Resource = load(_FONT_VCR)
	if ui_res is Font:
		_font_ui = ui_res
		for lbl: Label in [
			_raid_ended_label,
			_big_rank_label,
			_earned_caption,
			_summary_earned_value,
			_rank_caption,
			_summary_rank_value,
			_leaderboard_header,
			_footer_label,
		]:
			if lbl != null:
				lbl.add_theme_font_override("font", _font_ui)
	else:
		push_warning("GameEndScreen: missing or invalid UI font at %s" % _FONT_VCR)
	var btn_res: Resource = load(_FONT_PRESS_START)
	if btn_res is Font:
		_font_button = btn_res
		_play_button.add_theme_font_override("font", _font_button)
	else:
		push_warning("GameEndScreen: missing or invalid button font at %s" % _FONT_PRESS_START)


func populate_end_screen(player_data: Dictionary, leaderboard_data: Array[Dictionary]) -> void:
	var earned_raw: Variant = player_data.get("earned", 0)
	var rank_raw: Variant = player_data.get("rank", 1)
	if earned_raw is int or earned_raw is float:
		_summary_earned_value.text = ScoreFormatting.format_php(int(earned_raw))
	else:
		_summary_earned_value.text = _format_currency(earned_raw)
	_summary_rank_value.text = "#%s" % [str(rank_raw).strip_edges()]
	_big_rank_label.text = "RANK #%s" % [str(rank_raw).strip_edges()]
	for c in _leaderboard_list.get_children():
		c.queue_free()
	for row in _build_leaderboard_display_rows(leaderboard_data):
		_leaderboard_list.add_child(_make_leaderboard_row(
			row.get("rank", 0),
			str(row.get("name", "")),
			row.get("earned", ""),
			bool(row.get("is_player", false))
		))


func _build_leaderboard_display_rows(full: Array[Dictionary]) -> Array[Dictionary]:
	var n := full.size()
	var count := mini(LB_DISPLAY_TOP_N, n)
	var out: Array[Dictionary] = []
	var player_in_top := false
	for i in count:
		var row: Dictionary = full[i]
		if bool(row.get("is_player", false)):
			player_in_top = true
		out.append(row.duplicate())
	if n <= LB_DISPLAY_TOP_N or player_in_top:
		return out
	for i in range(LB_DISPLAY_TOP_N, n):
		var r: Dictionary = full[i]
		if bool(r.get("is_player", false)):
			out.append(r.duplicate())
			break
	return out


func _make_leaderboard_row(rank: Variant, player_name: String, earned: Variant, is_player: bool) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var rank_l := Label.new()
	rank_l.text = "#%s" % str(rank)
	rank_l.custom_minimum_size.x = _LB_RANK_MIN
	rank_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	rank_l.add_theme_font_size_override("font_size", 15)
	var name_l := Label.new()
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_l.text = ("%s" % player_name) if is_player else player_name
	name_l.clip_text = true
	name_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	name_l.add_theme_font_size_override("font_size", 15)
	var earned_l := Label.new()
	earned_l.text = _leaderboard_score_text(earned, is_player)
	earned_l.custom_minimum_size.x = _LB_EARNED_MIN
	earned_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	earned_l.add_theme_font_size_override("font_size", 15)
	if _font_ui != null:
		rank_l.add_theme_font_override("font", _font_ui)
		name_l.add_theme_font_override("font", _font_ui)
		earned_l.add_theme_font_override("font", _font_ui)
	var c := _COLOR_YELLOW if is_player else _COLOR_ROW_DEFAULT
	rank_l.add_theme_color_override("font_color", c)
	name_l.add_theme_color_override("font_color", c)
	earned_l.add_theme_color_override("font_color", c)
	row.add_child(rank_l)
	row.add_child(name_l)
	row.add_child(earned_l)
	return row


static func _leaderboard_score_text(earned: Variant, is_player: bool) -> String:
	var n: int = int(earned) if earned is int or earned is float else int(str(earned).to_int())
	if is_player:
		return ScoreFormatting.format_commas_no_currency(n)
	return str(n)


static func _format_currency(v: Variant) -> String:
	if v is String:
		var s := (v as String).strip_edges()
		return s if s.is_empty() or s.to_upper().begins_with("PHP") else "PHP %s" % s
	if v is int or v is float:
		return "PHP %d" % int(v)
	return "PHP 0"
