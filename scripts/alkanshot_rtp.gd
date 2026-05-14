class_name AlkanshotRtp
extends RefCounted

## Holds return-to-player ([code]R_current[/code]) state for [ObstacleSpawner]: oscillation band, shot-based sine over projectile index, optional time sine, and a persistent line shift from player shots vs Alkansya hits.

## Lower bound of the RTP oscillation band (read from spawner).
var oscillation_min: float = 0.88
## Upper bound of the RTP oscillation band (read from spawner).
var oscillation_max: float = 0.98

## When [code]true[/code], [code]R_current[/code] follows projectile count and [member player_line_shift]; otherwise time sine or midpoint fallback applies.
var use_shot_based: bool = true
## Projectiles per full sine cycle for shot-based phase (symbol [code]C[/code] in spawner docs).
var cycle_projectiles_c: int = 40
## When shot-based is off, drive a slow sine over elapsed time if this is [code]true[/code].
var simulate_sine: bool = false
## Period of the time-based sine (seconds).
var sine_period_sec: float = 28.0

## Accumulated time for [member simulate_sine] mode.
var sim_t: float = 0.0
## Current RTP in [code][band_lo, band_hi][/code] after line shift.
var r_current: float = 0.93
## Persistent offset in band units from player shots (+) and Alkansya hits (−), clamped relative to band width.
var player_line_shift: float = 0.0
## RTP from the oscillating component alone (without line shift), for debug or UI.
var last_base: float = 0.93
## Local player projectile count since reset (shot-based phase numerator).
var local_projectiles_fired: int = 0


## Returns the lower edge of the oscillation band, regardless of export order.
func band_lo() -> float:
	return minf(oscillation_min, oscillation_max)


## Returns the upper edge of the oscillation band, regardless of export order.
func band_hi() -> float:
	return maxf(oscillation_min, oscillation_max)


## Current effective RTP after line shift (what gameplay uses for density / bullet logic).
func get_r_current() -> float:
	return r_current


## Last sine-only phase mapped into the band ([code]lerp(lo, hi, t0)[/code]); useful for debug logs.
func get_last_base() -> float:
	return last_base


## Accumulated line shift in RTP units (shots push up, Alkansya hits pull down).
func get_line_shift() -> float:
	return player_line_shift


## How many player projectiles have been counted since the last reset (shot-based driver).
func get_local_projectiles_fired() -> int:
	return local_projectiles_fired


## Copies RTP driver settings from [ObstacleSpawner] export fields (by property name).
func configure_from_spawner(spawner: Node) -> void:
	oscillation_min = float(spawner.get("rtp_oscillation_min"))
	oscillation_max = float(spawner.get("rtp_oscillation_max"))
	use_shot_based = bool(spawner.get("use_shot_based_rtp"))
	cycle_projectiles_c = int(spawner.get("rtp_cycle_projectiles_c"))
	simulate_sine = bool(spawner.get("simulate_rtp_sine"))
	sine_period_sec = float(spawner.get("rtp_sine_period_sec"))


## Resets counters and recomputes [member r_current] from the active driver (shot, sine, or band midpoint).
func initialize_runtime_state() -> void:
	sim_t = 0.0
	player_line_shift = 0.0
	local_projectiles_fired = 0
	if use_shot_based:
		recompute_shot_based()
	elif simulate_sine:
		recompute_sine_immediate()
	else:
		var lo := band_lo()
		var hi := band_hi()
		last_base = (lo + hi) * 0.5
		r_current = last_base


## Sets RTP from an external authority, clamps to the band, and clears local shot/hit line bias.
func set_authoritative_r(value: float) -> void:
	player_line_shift = 0.0
	var lo := band_lo()
	var hi := band_hi()
	r_current = clampf(value, lo, hi)


## Counts one player shot, applies a positive line shift, then recomputes shot-based RTP.
func on_player_shot(fire_rtp_step: float = 0.01) -> void:
	local_projectiles_fired += 1
	_apply_line_shift_delta(fire_rtp_step)
	recompute_shot_based()


## Applies a negative line shift from an Alkansya hit and recomputes using the active driver.
func on_alkansya_hit(hit_rtp_step: float = 0.01) -> void:
	_apply_line_shift_delta(-hit_rtp_step)
	if use_shot_based:
		recompute_shot_based()
	elif simulate_sine:
		recompute_sine_immediate()


## Advances [member sim_t] and refreshes RTP when time-based sine simulation is enabled.
func step_sine(delta: float) -> void:
	if not simulate_sine:
		return
	sim_t += delta
	var t0 := _phase_t0_time_sine()
	var t := clampf(t0 + _line_shift_t_offset(), 0.0, 1.0)
	_set_rtp_from_phases(t0, t)


## Recomputes [member r_current] from [member local_projectiles_fired] and [member player_line_shift] (shot-based DVC).
func recompute_shot_based() -> void:
	var c := maxi(1, cycle_projectiles_c)
	var t0 := _phase_t0_shot(c)
	var t := clampf(t0 + _line_shift_t_offset(), 0.0, 1.0)
	_set_rtp_from_phases(t0, t)


## Recomputes RTP from [member sim_t] and line shift (e.g. after a hit when only sine mode is on).
func recompute_sine_immediate() -> void:
	var t0 := _phase_t0_time_sine()
	var t := clampf(t0 + _line_shift_t_offset(), 0.0, 1.0)
	_set_rtp_from_phases(t0, t)


## Band width [code]hi − lo[/code] with a small floor to avoid division by zero.
func _band_width() -> float:
	return maxf(0.0001, band_hi() - band_lo())


## Maps [member player_line_shift] into a [code][−0.9, 0.9][/code] offset in normalized phase space.
func _line_shift_t_offset() -> float:
	return clampf(player_line_shift / _band_width(), -0.9, 0.9)


## Shot-based phase [code]t0[/code] in [code][0, 1][/code] from projectile index and [member cycle_projectiles_c].
func _phase_t0_shot(cycle_len: int) -> float:
	return 0.5 + 0.5 * sin(TAU * float(local_projectiles_fired) / float(cycle_len))


## Time-sine phase [code]t0[/code] in [code][0, 1][/code] from [member sim_t] and [member sine_period_sec].
func _phase_t0_time_sine() -> float:
	var w := TAU / maxf(0.01, sine_period_sec)
	return 0.5 + 0.5 * sin(sim_t * w)


## Writes [member last_base] from [param t0] and [member r_current] from [param t_shifted], both lerped across the band.
func _set_rtp_from_phases(t0: float, t_shifted: float) -> void:
	var lo := band_lo()
	var hi := band_hi()
	last_base = lerpf(lo, hi, t0)
	r_current = lerpf(lo, hi, t_shifted)


## Adds [param delta_units] to [member player_line_shift] and clamps to ±90% of one band width.
func _apply_line_shift_delta(delta_units: float) -> void:
	var band := _band_width()
	player_line_shift = clampf(player_line_shift + delta_units, -band * 0.9, band * 0.9)
