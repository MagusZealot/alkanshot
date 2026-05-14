extends Node2D

## Spawns orbiting obstacles around the Alkansya: a two-phase loop fills a FIFO [member _queue] toward RTP-derived target density [code]D[/code],
## then releases jobs on a staggered timer (deep-space bulk bursts vs single edge / inner / deep entries). [AlkanshotRtp] holds [code]R_current[/code]
## from player shots and Alkansya hits; this node maps [code]R_current[/code] to [code]D[/code], applies NPC count multipliers, and wires weapon signals.
## Registers in group [code]alkanshot_spawner[/code] for bullets and HUD.

## How a queued obstacle should enter the playfield (bulk deep-space, edge spiral, or inner expulsion).
enum EntryKind {
	DEEP_SPACE,
	EDGE_PARABOLA,
	INNER_CIRCLE,
}

@export_category("Scenes & nodes")
## [Node2D] used as the orbit center (typically [code]TargetAlkansya[/code]).
@export var alkansya_path: NodePath = ^"../../TargetAlkansya"
## Parent for spawned instances. If the node is missing, children are added under this spawner.
@export var obstacle_layer_path: NodePath = ^"ObstacleLayer"

@export_category("Obstacle scenes")
## Circle obstacle scene (weight index X in [member type_weights_*]).
@export var scene_circle: PackedScene
## Square obstacle scene (weight index Y).
@export var scene_square: PackedScene
## Triangle obstacle scene (weight index Z).
@export var scene_triangle: PackedScene

@export_subgroup("Legacy scene slots")
## If [member scene_circle] is empty, this legacy slot is used as the circle scene.
@export var scene_outer: PackedScene
## If [member scene_square] is empty, this legacy slot is used as the square scene.
@export var scene_middle: PackedScene
## If [member scene_triangle] is empty, this legacy slot is used as the triangle scene.
@export var scene_inner: PackedScene

@export_category("Orbit geometry")
## Mean orbit radius for the outer ring (pixels from the Alkansya).
@export_range(40.0, 520.0, 1.0, "suffix:px") var radius_outer: float = 272.0
## Mean orbit radius for the middle ring.
@export_range(40.0, 420.0, 1.0, "suffix:px") var radius_middle: float = 186.0
## Mean orbit radius for the inner ring.
@export_range(32.0, 280.0, 1.0, "suffix:px") var radius_inner: float = 104.0
## Outer ring: radius multiplier is [code]U(1−v, 1+v)[/code] around the mean.
@export_range(0.0, 0.45, 0.005) var radius_variance_outer: float = 0.14
## Middle ring: same relative jitter as [member radius_variance_outer].
@export_range(0.0, 0.45, 0.005) var radius_variance_middle: float = 0.16
## Inner ring: same relative jitter as [member radius_variance_outer].
@export_range(0.0, 0.45, 0.005) var radius_variance_inner: float = 0.18
## Inner ring radius is never sampled below this floor (pixels).
@export_range(20.0, 120.0, 1.0, "suffix:px") var radius_inner_floor_px: float = 52.0

@export_category("Orbit motion")
## Outer ring mean angular speed (rad/s).
@export_range(0.05, 1.4, 0.01, "suffix:rad/s") var orbit_speed_outer: float = 0.2
## Middle ring mean angular speed (rad/s).
@export_range(0.08, 1.8, 0.01, "suffix:rad/s") var orbit_speed_middle: float = 0.36
## Inner ring mean angular speed (rad/s).
@export_range(0.12, 2.4, 0.01, "suffix:rad/s") var orbit_speed_inner: float = 0.62
## Outer ring: [code]omega * U(1−v, 1+v)[/code].
@export_range(0.0, 0.55, 0.005) var orbit_speed_variance_outer: float = 0.2
## Middle ring: orbit speed jitter.
@export_range(0.0, 0.55, 0.005) var orbit_speed_variance_middle: float = 0.22
## Inner ring: orbit speed jitter.
@export_range(0.0, 0.55, 0.005) var orbit_speed_variance_inner: float = 0.24

@export_subgroup("Self-spin (degrees/s)")
## Outer ring base self-spin. Sign sets direction; magnitude is jittered by [member spin_variance_*].
@export_range(-480.0, 480.0, 1.0, "suffix:°/s") var spin_deg_outer: float = 55.0
## Middle ring base self-spin.
@export_range(-480.0, 480.0, 1.0, "suffix:°/s") var spin_deg_middle: float = 118.0
## Inner ring base self-spin.
@export_range(-480.0, 480.0, 1.0, "suffix:°/s") var spin_deg_inner: float = 165.0
## Outer ring: [code]spin * U(1−v, 1+v)[/code] keeping the base sign.
@export_range(0.0, 0.5, 0.005) var spin_variance_outer: float = 0.14
## Middle ring: spin jitter.
@export_range(0.0, 0.5, 0.005) var spin_variance_middle: float = 0.16
## Inner ring: spin jitter.
@export_range(0.0, 0.5, 0.005) var spin_variance_inner: float = 0.18

@export_category("Shape mix & size")
## Outer ring: relative weights for circle (X), square (Y), triangle (Z). Any scale; normalized per spawn.
@export var type_weights_outer: Vector3 = Vector3(1.0, 0.42, 0.2)
## Middle ring: same layout as [member type_weights_outer].
@export var type_weights_middle: Vector3 = Vector3(0.4, 1.0, 0.45)
## Inner ring: same layout as [member type_weights_outer].
@export var type_weights_inner: Vector3 = Vector3(0.22, 0.5, 1.0)

@export_subgroup("Obstacle visual scale")
## Minimum uniform root scale for a spawned obstacle (sprite and collision).
@export_range(0.03, 1.0, 0.005) var obstacle_visual_scale_min: float = 0.26325
## Maximum uniform root scale (sampled uniformly between min and max, then fuzzed).
@export_range(0.03, 1.2, 0.005) var obstacle_visual_scale_max: float = 0.43875
## Extra relative fuzz: final scale [code]*= rand(1−v, 1+v)[/code].
@export_range(0.0, 0.45, 0.005) var obstacle_visual_scale_fuzz: float = 0.1

@export_category("Spawn cadence")
## Global catch-up multiplier: higher values shorten queue evaluation intervals and per-spawn release delays.
@export_range(0.25, 8.0, 0.05) var spawn_cadence_multiplier: float = 1.0
## How often the spawner recomputes how many obstacles are missing (seconds). Effective interval is divided by [member spawn_cadence_multiplier].
@export_range(0.1, 2.0, 0.05, "suffix:s") var queue_eval_interval_sec: float = 0.5
## Minimum delay between single releases from the queue (seconds). Effective delay is divided by cadence and NPC spawn-speed scaling.
@export_range(0.05, 1.0, 0.01, "suffix:s") var release_interval_min_sec: float = 0.2
## Maximum delay between single releases (random upper bound paired with [member release_interval_min_sec]).
@export_range(0.05, 1.2, 0.01, "suffix:s") var release_interval_max_sec: float = 0.4

@export_category("Target density & RTP band")
## Lower bound of the RTP oscillation band ([code]R_current[/code] is compared against the midpoint of this band for density).
@export_range(0.5, 1.0, 0.005) var rtp_oscillation_min: float = 0.88
## Upper bound of the RTP oscillation band.
@export_range(0.5, 1.0, 0.005) var rtp_oscillation_max: float = 0.98
## Baseline target obstacle count at the RTP midpoint (before NPC density scaling).
@export_range(4, 80, 1) var d_base: int = 30
## How many obstacles above/below baseline can be requested at RTP extremes.
@export_range(0, 40, 1) var d_variance: int = 12
## Hard minimum clamp for computed target density [code]D[/code].
@export_range(4, 120, 1) var d_hard_min: int = 8
## Hard maximum clamp for computed target density [code]D[/code].
@export_range(4, 120, 1) var d_hard_max: int = 52

@export_subgroup("Per-ring quotas (neutral density)")
## Desired outer-tier share at neutral density (used with middle/inner quotas to scale tier slots).
@export_range(0, 24, 1) var quota_outer: int = 12
## Desired middle-tier share.
@export_range(0, 24, 1) var quota_middle: int = 10
## Desired inner-tier share.
@export_range(0, 24, 1) var quota_inner: int = 8

@export_category("NPC scaling")
@export_subgroup("Obstacle density vs NPC count")
## [NpcCannons] (or any node with [code]npc_count[/code]) used to scale target density. Empty path disables scaling.
@export var npc_density_source_path: NodePath = ^"NpcCannons"
## [code]npc_count[/code] treated as neutral (multiplier 1 before clamps).
@export_range(0, 64, 1) var npc_density_baseline_count: int = 6
## Per extra NPC above baseline: [code]density *= 1 + k * (npc_count − baseline)[/code].
@export_range(0.0, 1.0, 0.01) var npc_density_per_extra: float = 0.06
## Lower clamp for the NPC density multiplier.
@export_range(0.1, 3.0, 0.05) var npc_density_multiplier_min: float = 0.5
## Upper clamp for the NPC density multiplier.
@export_range(0.1, 6.0, 0.05) var npc_density_multiplier_max: float = 2.5

@export_subgroup("Release speed vs NPC count")
## Node with [code]npc_count[/code] used to scale how fast queued obstacles are released.
@export var npc_spawn_speed_source_path: NodePath = ^"NpcCannons"
## [code]npc_count[/code] treated as neutral for spawn-speed scaling.
@export_range(0, 64, 1) var npc_spawn_speed_baseline_count: int = 6
## Per extra NPC: [code]spawn_speed *= 1 + k * (npc_count − baseline)[/code] (shorter delays when higher).
@export_range(0.0, 1.0, 0.01) var npc_spawn_speed_per_extra: float = 0.06
## Lower clamp for the NPC spawn-speed multiplier.
@export_range(0.1, 3.0, 0.05) var npc_spawn_speed_multiplier_min: float = 0.5
## Upper clamp for the NPC spawn-speed multiplier.
@export_range(0.1, 6.0, 0.05) var npc_spawn_speed_multiplier_max: float = 2.5

@export_category("Entry styles")
## Relative weight for deep-space bulk rise (normalized with edge and inner weights).
@export_range(0.0, 1.0, 0.01) var weight_deep_space: float = 0.7
## Relative weight for edge whirlpool entry (one at a time).
@export_range(0.0, 1.0, 0.01) var weight_edge_spawn: float = 0.2
## Relative weight for inner-circle expulsion (inner tier only). Set to 0 to disable.
@export_range(0.0, 1.0, 0.01) var weight_inner_circle: float = 0.1
## When living obstacles fall below this count, inner-tier jobs bias harder toward inner-circle entry.
@export_range(0, 80, 1) var inner_circle_aggressive_when_living_below: int = 18
## Multiplier applied to [member weight_inner_circle] during that aggressive empty-field bias.
@export_range(1.0, 24.0, 0.25) var inner_circle_aggressive_weight_mul: float = 10.0

@export_subgroup("Edge whirlpool tuning")
## Duration of the edge spiral approach (seconds).
@export_range(0.2, 12.0, 0.05, "suffix:s") var edge_entry_duration_sec: float = 6.0
## Extra margin applied when testing visibility for off-screen starts (pixels).
@export_range(0.0, 520.0, 1.0, "suffix:px") var edge_entry_offscreen_margin_px: float = 90.0
## Start position is placed “behind” the slot along orbit tangent by roughly this lead distance (pixels).
@export_range(0.0, 900.0, 5.0, "suffix:px") var edge_entry_tangent_lead_px: float = 260.0
## Extra full 360° turns in the orbit direction during the spiral (fractional part is floored so the end angle matches the slot).
@export_range(0.0, 3.0, 0.05) var edge_whirlpool_turns: float = 1.25

@export_subgroup("Deep space bulk")
## When the queue head is deep-space, up to this many obstacles may be released in one tick.
@export_range(1, 24, 1) var deep_space_bulk_count: int = 6
## Minimum delay between bulk deep-space pulses (seconds), after cadence scaling.
@export_range(0.05, 1.2, 0.01, "suffix:s") var deep_space_bulk_min_delay_sec: float = 0.12
## Duration of the scale/alpha rise for deep-space entry (seconds).
@export_range(0.3, 3.0, 0.05, "suffix:s") var deep_space_rise_duration_sec: float = 1.7
## Starting scale multiplier relative to the final visual scale during deep-space rise.
@export_range(0.0, 0.35, 0.01) var deep_space_rise_start_scale_mul: float = 0.06
## Starting alpha during deep-space rise.
@export_range(0.0, 1.0, 0.01) var deep_space_rise_start_alpha: float = 0.15

@export_subgroup("Catch-up shower")
## Chance each shower obstacle uses [method ObstacleRuntime.play_entry_deep_space] (same rise params as bulk); otherwise fast [method ObstacleRuntime.play_entry_edge_parabola] from a random screen side.
@export_range(0.0, 1.0, 0.01) var shower_mix_deep_space_probability: float = 0.5
## Edge-entry duration for shower obstacles that roll the edge drift path ([member shower_mix_deep_space_probability] miss).
@export_range(0.15, 12.0, 0.05, "suffix:s") var shower_edge_entry_duration_sec: float = 6.0
## If missing obstacles are at least this many (and the field is not empty), spawn a shower burst from one screen side.
@export_range(4, 24, 1) var shower_deficit_threshold: int = 10
## Minimum obstacles spawned in a shower.
@export_range(4, 20, 1) var shower_count_min: int = 8
## Maximum obstacles spawned in a shower (also capped by the current shortfall).
@export_range(4, 24, 1) var shower_count_max: int = 12

@export_category("RTP driver & debug")
## When enabled, [code]R_current[/code] is advanced from local player shots (see [AlkanshotRtp]).
@export var use_shot_based_rtp: bool = true
## Projectiles per full luck sine cycle (local player counter) when shot-based RTP is on.
@export_range(1, 200, 1) var rtp_cycle_projectiles_c: int = 40
## When shot-based RTP is off, optionally advance [code]R_current[/code] with a slow time sine (debug/ambient).
@export var simulate_rtp_sine: bool = false
## Period of the time-based RTP sine (seconds) when [member simulate_rtp_sine] is on.
@export_range(2.0, 120.0, 0.5, "suffix:s") var rtp_sine_period_sec: float = 28.0
## Prints an RTP line to the console on every counted projectile when shot-based RTP is on.
@export var debug_print_rtp_each_shot: bool = true

## Orbit center node (Alkansya); resolved from [member alkansya_path].
var _alkansya: Node2D
## Parent for spawned obstacles; falls back to this spawner if the path is missing.
var _obstacle_layer: Node2D
var _rng := RandomNumberGenerator.new()

## Pending spawn jobs: each entry has [code]tier[/code] ([ObstacleRuntime.RingTier]) and [code]entry[/code] ([enum EntryKind]).
var _queue: Array[Dictionary] = []
## Cached mirror of [member AlkanshotRtp.r_current] for debugging and legacy call sites.
var _r_current: float = 0.93
var _rtp: AlkanshotRtp

## Countdown to next queue fill evaluation ([method _phase1_fill_queue]).
var _eval_timer: float = 0.0
## Countdown to processing the next release from [member _queue].
var _release_timer: float = 0.0
## Randomized delay from [method _schedule_next_release_delay] for the upcoming release tick.
var _next_release_delay: float = 0.28
## Prevents overlapping [method _release_one_obstacle] when an awaited entry style is in flight.
var _busy_release: bool = false

var _frenzy_mode: bool = false
## Values of [member spawn_cadence_multiplier] and density exports captured in [method _ready] for frenzy restore.
var _spawn_cadence_baseline: float = 1.0
var _d_hard_min_baseline: int = 8
var _d_hard_max_baseline: int = 52
var _d_base_baseline: int = 30
## Frenzy scales spawn cadence and density caps to this fraction of baseline (1.5 = 150%).
const FRENZY_SPAWN_DENSITY_MUL := 1.5
## Fallback weighted roulette when tier slot targets sum to zero ([method _pick_tier_to_spawn]).
const _TIER_FALLBACK_ROULETTE_TOTAL := 30.0
const _TIER_FALLBACK_ROULETTE_OUTER_BELOW := 12.0
const _TIER_FALLBACK_ROULETTE_MIDDLE_BELOW := 22.0


## Tightens cadence and raises density export clamps while frenzy is active; restores baselines when off.
func set_frenzy_mode(active: bool) -> void:
	if _frenzy_mode == active:
		return
	_frenzy_mode = active
	if active:
		_apply_frenzy_export_overrides()
	else:
		_restore_density_export_baselines()


func _apply_frenzy_export_overrides() -> void:
	spawn_cadence_multiplier = _spawn_cadence_baseline * FRENZY_SPAWN_DENSITY_MUL
	d_hard_min = clampi(int(round(float(_d_hard_min_baseline) * FRENZY_SPAWN_DENSITY_MUL)), 4, 398)
	d_base = clampi(int(round(float(_d_base_baseline) * FRENZY_SPAWN_DENSITY_MUL)), 4, 240)
	var scaled_max := int(round(float(_d_hard_max_baseline) * FRENZY_SPAWN_DENSITY_MUL))
	d_hard_max = maxi(d_hard_min + 1, clampi(scaled_max, d_hard_min + 1, 400))


func _restore_density_export_baselines() -> void:
	spawn_cadence_multiplier = _spawn_cadence_baseline
	d_hard_min = _d_hard_min_baseline
	d_hard_max = _d_hard_max_baseline
	d_base = _d_base_baseline


## Caches baseline exports, joins [code]alkanshot_spawner[/code], creates [member _rtp], resolves scenes, and defers weapon RTP hooks.
func _ready() -> void:
	_spawn_cadence_baseline = spawn_cadence_multiplier
	_d_hard_min_baseline = d_hard_min
	_d_hard_max_baseline = d_hard_max
	_d_base_baseline = d_base
	add_to_group("alkanshot_spawner")
	_rng.randomize()
	_rtp = AlkanshotRtp.new()
	_rtp.configure_from_spawner(self)
	_rtp.initialize_runtime_state()
	_r_current = _rtp.get_r_current()
	_alkansya = get_node_or_null(alkansya_path) as Node2D
	_obstacle_layer = get_node_or_null(obstacle_layer_path) as Node2D
	if _obstacle_layer == null:
		_obstacle_layer = self
	_resolve_scene_refs()
	if scene_circle == null or scene_square == null or scene_triangle == null:
		push_warning("ObstacleSpawner: assign scene_circle, scene_square, scene_triangle (or legacy scene_outer/middle/inner).")
		return
	_eval_timer = 0.001
	_schedule_next_release_delay()
	call_deferred("_connect_rtp_to_weapons")


## Fills [member scene_circle] / [member scene_square] / [member scene_triangle] from legacy outer/middle/inner exports when unset.
func _resolve_scene_refs() -> void:
	if scene_circle == null and scene_outer != null:
		scene_circle = scene_outer
	if scene_square == null and scene_middle != null:
		scene_square = scene_middle
	if scene_triangle == null and scene_inner != null:
		scene_triangle = scene_inner


## Time-sine RTP step when enabled; on a timer fills the spawn queue toward [code]D[/code]; releases one logical job per delay tick (may await).
func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	if scene_circle == null:
		return
	_configure_rtp()
	if _rtp != null:
		if not use_shot_based_rtp and simulate_rtp_sine:
			_rtp.step_sine(delta)
			_r_current = _rtp.get_r_current()

	_eval_timer -= delta
	if _eval_timer <= 0.0:
		_eval_timer = queue_eval_interval_sec / _spawn_cadence_mul()
		_phase1_fill_queue()

	if not _busy_release:
		_release_timer -= delta
		if _release_timer <= 0.0 and not _queue.is_empty():
			_busy_release = true
			_release_timer = _next_release_delay
			_schedule_next_release_delay()
			await _release_one_obstacle()
			_busy_release = false


## Pushes latest RTP export fields into [member _rtp] when present.
func _configure_rtp() -> void:
	if _rtp != null:
		_rtp.configure_from_spawner(self)


## Server or lobby override: freezes local shot/time RTP drivers and sets [code]R_current[/code] authoritatively.
func set_r_current(value: float) -> void:
	use_shot_based_rtp = false
	simulate_rtp_sine = false
	if _rtp != null:
		_configure_rtp()
		_rtp.set_authoritative_r(value)
		_r_current = _rtp.get_r_current()


## Called when a projectile hits the Target Alkansya: RTP decreases (see [AlkanshotRtp]).
func on_alkansya_hit() -> void:
	if _rtp == null:
		return
	_configure_rtp()
	_rtp.on_alkansya_hit(0.01)
	_r_current = _rtp.get_r_current()


## Subscribes all [code]alkanshot_weapon[/code] nodes to [method _on_player_projectile_fired] once each.
func _connect_rtp_to_weapons() -> void:
	for n in get_tree().get_nodes_in_group("alkanshot_weapon"):
		if n.has_signal("projectile_fired") and not n.projectile_fired.is_connected(_on_player_projectile_fired):
			n.projectile_fired.connect(_on_player_projectile_fired)


## Shot-based RTP: counts projectile, refreshes [member _r_current], optional console line when [member debug_print_rtp_each_shot] is on.
func _on_player_projectile_fired() -> void:
	if not use_shot_based_rtp:
		return
	if _rtp == null:
		return
	_configure_rtp()
	_rtp.on_player_shot(0.01)
	_r_current = _rtp.get_r_current()
	if debug_print_rtp_each_shot:
		_print_rtp_debug_line()


## Console line for [member debug_print_rtp_each_shot]: projectile index, RTP breakdown, and unscaled [method _compute_target_density].
func _print_rtp_debug_line() -> void:
	var c := maxi(1, rtp_cycle_projectiles_c)
	var phase := fposmod(float(_rtp.get_local_projectiles_fired()), float(c)) / float(c)
	print(
		"[AlkanSHOT RTP] projectile x=%d | base=%.5f | line_shift=%.5f | R_current=%.5f (%.2f%%) | cycle C=%d phase=%.3f | target density D=%d"
		% [
			_rtp.get_local_projectiles_fired(),
			_rtp.get_last_base(),
			_rtp.get_line_shift(),
			_r_current,
			_r_current * 100.0,
			c,
			phase,
			_compute_target_density(_r_current),
		]
	)


## Effective return-to-player used for density (delegates to [member _rtp] when present).
func get_r_current() -> float:
	if _rtp != null:
		return _rtp.get_r_current()
	return _r_current


## Target obstacle count from RTP plus NPC density multiplier, clamped to [member d_hard_min] / [member d_hard_max].
func get_target_density() -> int:
	var d := _compute_target_density(get_r_current())
	return _apply_npc_density_scaling(d)


## Maps [code]R_current[/code] to an integer target count using the RTP band and [member d_base] / [member d_variance] / clamps.
func _compute_target_density(r_curr: float) -> int:
	var lo := minf(rtp_oscillation_min, rtp_oscillation_max)
	var hi := maxf(rtp_oscillation_min, rtp_oscillation_max)
	var r_mid := (lo + hi) * 0.5
	var half_amp := maxf(0.0001, (hi - lo) * 0.5)
	var delta_rtp := r_mid - r_curr
	var d := float(d_base) + (float(d_variance) / half_amp) * delta_rtp
	return clampi(int(round(d)), d_hard_min, d_hard_max)


func _apply_npc_density_scaling(base_density: int) -> int:
	var mul := _npc_count_multiplier(
		npc_density_source_path,
		npc_density_baseline_count,
		npc_density_per_extra,
		npc_density_multiplier_min,
		npc_density_multiplier_max
	)
	return clampi(int(round(float(base_density) * mul)), d_hard_min, d_hard_max)


## Shortens per-obstacle release delays when NPC count is high (separate path from density scaling).
func _get_npc_spawn_speed_multiplier() -> float:
	return _npc_count_multiplier(
		npc_spawn_speed_source_path,
		npc_spawn_speed_baseline_count,
		npc_spawn_speed_per_extra,
		npc_spawn_speed_multiplier_min,
		npc_spawn_speed_multiplier_max
	)


## Generic [code]1 + k * (npc_count − baseline)[/code] multiplier from a scene node (typically [NpcCannons]); returns [code]1[/code] if missing.
func _npc_count_multiplier(
	source_path: NodePath,
	baseline_count: int,
	per_extra_npc: float,
	mul_min: float,
	mul_max: float
) -> float:
	var world := get_tree().current_scene
	if world == null:
		return 1.0
	var src := world.get_node_or_null(source_path)
	if src == null:
		return 1.0
	var n := int(src.get("npc_count")) if src.get("npc_count") != null else baseline_count
	var baseline := maxi(0, baseline_count)
	var extra := n - baseline
	var mul := 1.0 + float(extra) * per_extra_npc
	return clampf(mul, mul_min, mul_max)


## Count of living obstacles in [constant ObstacleRuntime.GROUP_ALKANSHOT_OBSTACLE].
func _living_count() -> int:
	return get_tree().get_nodes_in_group(ObstacleRuntime.GROUP_ALKANSHOT_OBSTACLE).size()


## Living counts per ring tier ([code]x[/code]=outer, [code]y[/code]=middle, [code]z[/code]=inner).
func _tier_counts() -> Vector3i:
	var o := 0
	var m := 0
	var i := 0
	for n in get_tree().get_nodes_in_group(ObstacleRuntime.GROUP_ALKANSHOT_OBSTACLE):
		var a := n as ObstacleRuntime
		if a == null or not is_instance_valid(a):
			continue
		match a.get_tier():
			ObstacleRuntime.RingTier.OUTER:
				o += 1
			ObstacleRuntime.RingTier.MIDDLE:
				m += 1
			ObstacleRuntime.RingTier.INNER:
				i += 1
	return Vector3i(o, m, i)


## When below RTP target density, either fires a deficit shower or enqueues [param need] tiered spawn jobs with random entry styles.
func _phase1_fill_queue() -> void:
	var d := _compute_target_density(get_r_current())
	var active := _living_count()
	if active >= d:
		return
	var need := d - active
	if active > 0 and need >= shower_deficit_threshold:
		_trigger_shower(need)
		return
	var tc := _tier_counts()
	var slots := _desired_tier_slots_for_density(d)
	for _i in range(need):
		var tier := _pick_tier_to_spawn(tc, slots)
		tc = _tier_counts_after_spawn(tc, tier)
		_queue.push_back({"tier": tier, "entry": _pick_entry_kind(tier)})


## Scales per-ring quota integers so their sum tracks target density [param d] relative to total quota weight.
func _desired_tier_slots_for_density(d: int) -> Vector3i:
	var quota_sum := maxi(1, quota_outer + quota_middle + quota_inner)
	var s := float(d) / float(quota_sum)
	return Vector3i(
		maxi(0, int(round(float(quota_outer) * s))),
		maxi(0, int(round(float(quota_middle) * s))),
		maxi(0, int(round(float(quota_inner) * s)))
	)


## Prefers the tier farthest under its slot target; falls back to 12/10/8-style roulette when slot sum is zero.
func _pick_tier_to_spawn(current: Vector3i, slots: Vector3i) -> ObstacleRuntime.RingTier:
	if slots.x + slots.y + slots.z <= 0:
		var u := _rng.randf() * _TIER_FALLBACK_ROULETTE_TOTAL
		if u < _TIER_FALLBACK_ROULETTE_OUTER_BELOW:
			return ObstacleRuntime.RingTier.OUTER
		if u < _TIER_FALLBACK_ROULETTE_MIDDLE_BELOW:
			return ObstacleRuntime.RingTier.MIDDLE
		return ObstacleRuntime.RingTier.INNER
	var best: ObstacleRuntime.RingTier = ObstacleRuntime.RingTier.OUTER
	var best_deficit := -999999
	for tier in [ObstacleRuntime.RingTier.OUTER, ObstacleRuntime.RingTier.MIDDLE, ObstacleRuntime.RingTier.INNER]:
		var have := _tier_component(current, tier)
		var want := _tier_component(slots, tier)
		var deficit := want - have
		if deficit > best_deficit:
			best_deficit = deficit
			best = tier
	if best_deficit <= 0:
		return [ObstacleRuntime.RingTier.OUTER, ObstacleRuntime.RingTier.MIDDLE, ObstacleRuntime.RingTier.INNER][_rng.randi_range(0, 2)]
	return best


## Selects [code]x[/code], [code]y[/code], or [code]z[/code] from [param v] for [param tier].
func _tier_component(v: Vector3i, tier: ObstacleRuntime.RingTier) -> int:
	match tier:
		ObstacleRuntime.RingTier.OUTER:
			return v.x
		ObstacleRuntime.RingTier.MIDDLE:
			return v.y
		ObstacleRuntime.RingTier.INNER:
			return v.z
	return 0


## [param tc] with one added to the ring corresponding to [param tier] (used while filling the queue).
func _tier_counts_after_spawn(tc: Vector3i, tier: ObstacleRuntime.RingTier) -> Vector3i:
	match tier:
		ObstacleRuntime.RingTier.OUTER:
			return Vector3i(tc.x + 1, tc.y, tc.z)
		ObstacleRuntime.RingTier.MIDDLE:
			return Vector3i(tc.x, tc.y + 1, tc.z)
		ObstacleRuntime.RingTier.INNER:
			return Vector3i(tc.x, tc.y, tc.z + 1)
	return tc


## Weighted draw among [constant EntryKind] using [member weight_deep_space], [member weight_edge_spawn], and inner weight (inner tier only).
func _pick_entry_kind(tier: ObstacleRuntime.RingTier) -> EntryKind:
	var w_d := maxf(0.0, weight_deep_space)
	var w_e := maxf(0.0, weight_edge_spawn)
	var w_i := maxf(0.0, weight_inner_circle) if tier == ObstacleRuntime.RingTier.INNER else 0.0
	var w_sum := w_d + w_e + w_i
	if w_sum <= 0.0:
		return EntryKind.DEEP_SPACE
	var r := _rng.randf() * w_sum
	if r <= w_d:
		return EntryKind.DEEP_SPACE
	r -= w_d
	if r <= w_e:
		return EntryKind.EDGE_PARABOLA
	return EntryKind.INNER_CIRCLE


## Clamped [member spawn_cadence_multiplier] used to scale timers (avoids divide-by-zero).
func _spawn_cadence_mul() -> float:
	return maxf(0.01, spawn_cadence_multiplier)


## Random delay until the next single or bulk release, shortened by NPC spawn-speed multiplier and cadence.
func _schedule_next_release_delay() -> void:
	var base := _rng.randf_range(release_interval_min_sec, release_interval_max_sec)
	var mul := _get_npc_spawn_speed_multiplier() * _spawn_cadence_mul()
	_next_release_delay = base / maxf(0.01, mul)


## Uniform between min/max export with optional multiplicative fuzz, then hard-clamped for safety.
func _sample_obstacle_visual_scale() -> float:
	var lo := minf(obstacle_visual_scale_min, obstacle_visual_scale_max)
	var hi := maxf(obstacle_visual_scale_min, obstacle_visual_scale_max)
	var t := _rng.randf_range(lo, hi)
	var fz := clampf(obstacle_visual_scale_fuzz, 0.0, 0.49)
	if fz > 0.0:
		t *= _rng.randf_range(1.0 - fz, 1.0 + fz)
	return clampf(t, 0.03, 2.5)


## Applies [method _sample_obstacle_visual_scale] to [param obs] when non-null.
func _apply_spawn_visual_scale(obs: ObstacleRuntime) -> void:
	if obs == null:
		return
	obs.set_visual_scale(_sample_obstacle_visual_scale())


## Instantiates a random shape for [param tier], parents to [member _obstacle_layer], applies scale, binds orbit center, and sets tier; returns [code]null[/code] if the packed scene is missing.
func _prepare_obstacle_runtime(tier: ObstacleRuntime.RingTier) -> ObstacleRuntime:
	var obs := _instantiate_random_shape_for_tier(tier) as ObstacleRuntime
	if obs == null:
		return null
	_apply_spawn_visual_scale(obs)
	_obstacle_layer.add_child(obs)
	_bind_obstacle_orbit_target(obs)
	obs.set_tier(tier)
	return obs


## Makes [param obs] follow [member _alkansya] as orbit center when available.
func _bind_obstacle_orbit_target(obs: ObstacleRuntime) -> void:
	if obs == null:
		return
	if _alkansya != null and is_instance_valid(_alkansya):
		obs.set_orbit_center_follow(_alkansya)


## Spawns a batch mixing deep-space rise and fast edge drifts ([member shower_mix_deep_space_probability]), then enqueues the remainder as normal jobs.
func _trigger_shower(need: int) -> void:
	var n := clampi(mini(need, _rng.randi_range(shower_count_min, shower_count_max)), shower_count_min, need)
	var center := _orbit_center()
	var side_choices := [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]
	var tc := _tier_counts()
	var slots := _desired_tier_slots_for_density(_compute_target_density(get_r_current()))
	for j in n:
		var tier := _pick_tier_to_spawn(tc, slots)
		tc = _tier_counts_after_spawn(tc, tier)
		var obs := _prepare_obstacle_runtime(tier)
		if obs == null:
			continue
		var ang := _rng.randf() * TAU
		var rad := _sample_orbit_radius(tier)
		var om := _sample_orbit_omega(tier)
		var sp := _sample_spin_deg(tier)
		if _rng.randf() < clampf(shower_mix_deep_space_probability, 0.0, 1.0):
			obs.play_entry_deep_space(
				center,
				rad,
				ang,
				om,
				sp,
				deep_space_rise_duration_sec,
				deep_space_rise_start_scale_mul,
				deep_space_rise_start_alpha
			)
		else:
			var shower_side_dir: Vector2 = side_choices[_rng.randi_range(0, side_choices.size() - 1)]
			obs.play_entry_edge_parabola(
				center,
				rad,
				ang,
				om,
				sp,
				shower_edge_entry_duration_sec,
				edge_entry_offscreen_margin_px,
				edge_entry_tangent_lead_px,
				shower_side_dir,
				edge_whirlpool_turns
			)
	var leftover := need - n
	tc = _tier_counts()
	for _j in range(leftover):
		var tier2 := _pick_tier_to_spawn(tc, slots)
		tc = _tier_counts_after_spawn(tc, tier2)
		_queue.push_back({"tier": tier2, "entry": _pick_entry_kind(tier2)})


## If queue head is deep-space, bulk-releases; otherwise awaits a single job.
func _release_one_obstacle() -> void:
	if _queue.is_empty():
		return
	var first: Dictionary = _queue[0]
	var head_kind: EntryKind = first["entry"] as EntryKind
	if head_kind == EntryKind.DEEP_SPACE:
		_release_bulk_deep_space_from_queue()
		return
	await _release_next_single_job()


## Pops up to [member deep_space_bulk_count] consecutive deep-space jobs and spawns them with bulk timing; stops at first non-deep job.
func _release_bulk_deep_space_from_queue() -> void:
	var center0 := _orbit_center()
	var bulk_n := clampi(mini(_queue.size(), maxi(1, deep_space_bulk_count)), 1, 64)
	for _k in range(bulk_n):
		if _queue.is_empty():
			break
		var job0: Dictionary = _queue.pop_front()
		var entry0: EntryKind = job0["entry"] as EntryKind
		if entry0 != EntryKind.DEEP_SPACE:
			_queue.push_front(job0)
			break
		var tier0: ObstacleRuntime.RingTier = job0["tier"]
		var obs0 := _prepare_obstacle_runtime(tier0)
		if obs0 == null:
			continue
		var ang0 := _rng.randf() * TAU
		var rad0 := _sample_orbit_radius(tier0)
		var om0 := _sample_orbit_omega(tier0)
		var sp0 := _sample_spin_deg(tier0)
		obs0.play_entry_deep_space(
			center0,
			rad0,
			ang0,
			om0,
			sp0,
			deep_space_rise_duration_sec,
			deep_space_rise_start_scale_mul,
			deep_space_rise_start_alpha
		)
	_release_timer = maxf(_release_timer, deep_space_bulk_min_delay_sec / _spawn_cadence_mul())


## Pops one job and plays inner-circle, edge parabola, or deep-space entry depending on [param entry] and tier.
func _release_next_single_job() -> void:
	var job: Dictionary = _queue.pop_front()
	var tier: ObstacleRuntime.RingTier = job["tier"]
	var entry: EntryKind = job["entry"] as EntryKind
	var center := _orbit_center()
	var ang := _rng.randf() * TAU
	var rad := _sample_orbit_radius(tier)
	var om := _sample_orbit_omega(tier)
	var sp := _sample_spin_deg(tier)

	if tier == ObstacleRuntime.RingTier.INNER and _living_count() < inner_circle_aggressive_when_living_below:
		entry = _reroll_entry_for_aggressive_inner(entry)

	var obs := _prepare_obstacle_runtime(tier)
	if obs == null:
		return

	var use_inner := entry == EntryKind.INNER_CIRCLE and tier == ObstacleRuntime.RingTier.INNER
	if use_inner:
		await obs.play_entry_inner_circle(center, rad, ang, om, sp)
	elif entry == EntryKind.EDGE_PARABOLA:
		await obs.play_entry_edge_parabola(
			center,
			rad,
			ang,
			om,
			sp,
			edge_entry_duration_sec,
			edge_entry_offscreen_margin_px,
			edge_entry_tangent_lead_px,
			Vector2.ZERO,
			edge_whirlpool_turns
		)
	else:
		await obs.play_entry_deep_space(
			center,
			rad,
			ang,
			om,
			sp,
			deep_space_rise_duration_sec,
			deep_space_rise_start_scale_mul,
			deep_space_rise_start_alpha
		)


## Re-weights entry draw toward inner-circle when the field is sparse and tier is inner ([member inner_circle_aggressive_weight_mul]).
func _reroll_entry_for_aggressive_inner(current: EntryKind) -> EntryKind:
	var w_d := maxf(0.0, weight_deep_space)
	var w_e := maxf(0.0, weight_edge_spawn)
	var w_i := maxf(0.0, weight_inner_circle) * maxf(1.0, inner_circle_aggressive_weight_mul)
	var sum := w_d + w_e + w_i
	if sum <= 0.0001:
		return current
	var r := _rng.randf() * sum
	if r <= w_d:
		return EntryKind.DEEP_SPACE
	r -= w_d
	if r <= w_e:
		return EntryKind.EDGE_PARABOLA
	return EntryKind.INNER_CIRCLE


## World position used as orbit origin for new obstacles (Alkansya global or spawner fallback).
func _orbit_center() -> Vector2:
	if _alkansya and is_instance_valid(_alkansya):
		return _alkansya.global_position
	return global_position


## Mean orbit radius export for [param tier].
func _radius_base_for_tier(tier: ObstacleRuntime.RingTier) -> float:
	match tier:
		ObstacleRuntime.RingTier.OUTER:
			return radius_outer
		ObstacleRuntime.RingTier.MIDDLE:
			return radius_middle
		_:
			return radius_inner


## Relative radius jitter factor for [param tier].
func _radius_variance_for_tier(tier: ObstacleRuntime.RingTier) -> float:
	match tier:
		ObstacleRuntime.RingTier.OUTER:
			return radius_variance_outer
		ObstacleRuntime.RingTier.MIDDLE:
			return radius_variance_middle
		_:
			return radius_variance_inner


## Samples [code]base * U(1−v,1+v)[/code]; inner ring is floored by [member radius_inner_floor_px].
func _sample_orbit_radius(tier: ObstacleRuntime.RingTier) -> float:
	var base := _radius_base_for_tier(tier)
	var v := clampf(_radius_variance_for_tier(tier), 0.0, 0.49)
	var r := base * _rng.randf_range(1.0 - v, 1.0 + v)
	if tier == ObstacleRuntime.RingTier.INNER:
		r = maxf(radius_inner_floor_px, r)
	return r


## Mean orbit angular speed (rad/s) for [param tier].
func _omega_base_for_tier(tier: ObstacleRuntime.RingTier) -> float:
	match tier:
		ObstacleRuntime.RingTier.OUTER:
			return orbit_speed_outer
		ObstacleRuntime.RingTier.MIDDLE:
			return orbit_speed_middle
		_:
			return orbit_speed_inner


## Orbit speed jitter factor for [param tier].
func _omega_variance_for_tier(tier: ObstacleRuntime.RingTier) -> float:
	match tier:
		ObstacleRuntime.RingTier.OUTER:
			return orbit_speed_variance_outer
		ObstacleRuntime.RingTier.MIDDLE:
			return orbit_speed_variance_middle
		_:
			return orbit_speed_variance_inner


## Samples jittered ω (rad/s) with a small floor so motion never fully stops.
func _sample_orbit_omega(tier: ObstacleRuntime.RingTier) -> float:
	var base := maxf(0.0001, _omega_base_for_tier(tier))
	var v := clampf(_omega_variance_for_tier(tier), 0.0, 0.49)
	return maxf(0.02, base * _rng.randf_range(1.0 - v, 1.0 + v))


## Base self-spin (deg/s) for [param tier].
func _spin_base_for_tier(tier: ObstacleRuntime.RingTier) -> float:
	match tier:
		ObstacleRuntime.RingTier.OUTER:
			return spin_deg_outer
		ObstacleRuntime.RingTier.MIDDLE:
			return spin_deg_middle
		_:
			return spin_deg_inner


## Self-spin jitter factor for [param tier].
func _spin_variance_for_tier(tier: ObstacleRuntime.RingTier) -> float:
	match tier:
		ObstacleRuntime.RingTier.OUTER:
			return spin_variance_outer
		ObstacleRuntime.RingTier.MIDDLE:
			return spin_variance_middle
		_:
			return spin_variance_inner


## Samples signed spin magnitude with jitter; near-zero base returns [code]0[/code].
func _sample_spin_deg(tier: ObstacleRuntime.RingTier) -> float:
	var base := _spin_base_for_tier(tier)
	var v := clampf(_spin_variance_for_tier(tier), 0.0, 0.49)
	if absf(base) < 0.001:
		return 0.0
	var sgn := signf(base)
	var mag := absf(base) * _rng.randf_range(1.0 - v, 1.0 + v)
	return sgn * mag


## [code](circle, square, triangle)[/code] weight vector for the given ring tier.
func _type_weights_for_tier(tier: ObstacleRuntime.RingTier) -> Vector3:
	match tier:
		ObstacleRuntime.RingTier.OUTER:
			return type_weights_outer
		ObstacleRuntime.RingTier.MIDDLE:
			return type_weights_middle
		_:
			return type_weights_inner


## Weighted random among circle / square / triangle scenes for [param tier].
func _pick_scene_for_tier(tier: ObstacleRuntime.RingTier) -> PackedScene:
	var w := _type_weights_for_tier(tier)
	var wx := maxf(0.0, w.x)
	var wy := maxf(0.0, w.y)
	var wz := maxf(0.0, w.z)
	var sum := wx + wy + wz
	if sum <= 0.0:
		return scene_circle
	var r := _rng.randf() * sum
	if r < wx:
		return scene_circle
	r -= wx
	if r < wy:
		return scene_square
	return scene_triangle


## [method _pick_scene_for_tier] then [method PackedScene.instantiate]; returns [code]null[/code] if scene missing.
func _instantiate_random_shape_for_tier(tier: ObstacleRuntime.RingTier) -> Node:
	var ps := _pick_scene_for_tier(tier)
	if ps == null:
		return null
	return ps.instantiate()
