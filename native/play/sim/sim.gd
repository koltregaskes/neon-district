class_name PlaySim
extends RefCounted
## The simulation: a fixed 60 Hz step that is the single source of truth for a fight.
## Nothing here touches the scene tree, the clock, the renderer or the engine's random numbers,
## so the same inputs always produce the same fight. Nothing in step() allocates.

const MAX_MACHINES := 64
const MAX_PARTS := 16
const MAX_ACTIONS := 6
const MAX_PROJ := 192
const MAX_EVENTS := 160
const PROJ_HITS := 6
const GRID_CELL := 4.0
const GRID_CAP := 64      # equal to MAX_MACHINES, so a cell can never overflow however tight the crowd
const FLOW_BUDGET := 160
const BIG := 1 << 28

class Actor:
	var id: int = 0
	var used: bool = false          # slot holds a machine (alive or a corpse)
	var alive: bool = false
	var is_player: bool = false
	var def: SimData.MachineDef
	var kind: StringName
	var pos: Vector3
	var vel: Vector3
	var yaw: float = 0.0
	var cy: float = 1.0
	var sy: float = 0.0
	var state: int = PD.ST_IDLE
	var state_t: int = 0
	var state_len: int = 0
	var action: int = -1
	var part_hp: PackedFloat32Array = PackedFloat32Array()
	var part_on: PackedByteArray = PackedByteArray()
	var part_shock: PackedFloat32Array = PackedFloat32Array()
	var legs_lost: int = 0
	var blind: bool = false
	var blind_t: int = 0
	var slow_t: int = 0
	var poise: float = 0.0
	var poise_delay: int = 0
	var seed: int = 0
	var aim: Vector3
	var target: Vector3
	var target_refresh: int = 0
	var act_origin: Vector3
	var act_yaw: float = 0.0
	var act_cy: float = 1.0
	var act_sy: float = 0.0
	var act_cd: PackedInt32Array = PackedInt32Array()
	var any_cd: int = 0
	var has_token: bool = false
	var hit_done: bool = false
	var fuse: int = -1
	var steer: Vector3
	var sep: Vector3
	var sees: bool = false
	var dist: float = 0.0
	var stamp: int = 0
	var stuck_ref: Vector3
	var stuck_t: int = 0
	var stuck_flag: bool = false
	var born: int = 0
	var died: int = 0
	func _init() -> void:
		part_hp.resize(MAX_PARTS); part_on.resize(MAX_PARTS); part_shock.resize(MAX_PARTS); act_cd.resize(MAX_ACTIONS)

class InputFrame:
	var mx: int = 0       # move, world x, -127..127
	var mz: int = 0
	var ax: int = 0       # aim point, world millimetres
	var ay: int = 1250
	var az: int = 8000
	var buttons: int = 0
	func clear() -> void:
		mx = 0; mz = 0; buttons = 0

# ---------------------------------------------------------------- data
var data: SimData
var arena: SimArena
var rng := SimRng.new()
var seed_value: int = 1

# ---------------------------------------------------------------- world state
var tick: int = 0            # steps taken (also the index into an input stream)
var sim_tick: int = 0        # steps that advanced the world (hitstop steps do not)
var hitstop: int = 0
var hs_gap: int = 0          # ticks left before another freeze may start, so freezes cannot chain under rapid fire
var c_hs_gap: int = 8
var outcome: int = PD.OUT_RUNNING
var outcome_tick: int = -1
var player: Actor
var machines: Array[Actor] = []
var n_alive: int = 0
var tokens_used: int = 0
var token_cd: int = 0

# player-only state
var p_hp: float = 0.0
var p_invuln: int = 0
var p_dodge_cd: int = 0
var p_dodge_dir: Vector3 = Vector3(0, 0, 1)
var p_last_move: Vector3 = Vector3.ZERO
var p_aim_dir: Vector3 = Vector3(0, 0, 1)   # unit, 3D, from the muzzle
var p_muzzle: Vector3
var p_weapon: int = 0
var p_wstate: int = PD.W_READY
var p_wt: int = 0
var p_wlen: int = 0
var p_heat: PackedFloat32Array = PackedFloat32Array([0, 0, 0])
var p_cool_wait: PackedInt32Array = PackedInt32Array([0, 0, 0])
var p_bloom: float = 0.0
var p_switch_to: int = -1
var p_prev_buttons: int = 0
var buf_dodge: int = 0
var buf_fire: int = 0
var buf_alt: int = 0
var buf_vent: int = 0
var buf_switch: int = -1
var buf_switch_t: int = 0
var p_move_mult: float = 1.0
var p_grazed: bool = false

# projectiles (struct of arrays, pooled)
var pr_on: PackedByteArray = PackedByteArray()
var pr_owner: PackedInt32Array = PackedInt32Array()    # -1 player, else machine id
var pr_weapon: PackedInt32Array = PackedInt32Array()   # weapon index * 2 + (1 if alt)
var pr_pos: PackedVector3Array = PackedVector3Array()
var pr_dir: PackedVector3Array = PackedVector3Array()
var pr_speed: PackedFloat32Array = PackedFloat32Array()
var pr_life: PackedInt32Array = PackedInt32Array()
var pr_pierce: PackedInt32Array = PackedInt32Array()
var pr_scale: PackedFloat32Array = PackedFloat32Array()
var pr_born: PackedInt32Array = PackedInt32Array()
var pr_hit_a: PackedInt32Array = PackedInt32Array()
var pr_hit_p: PackedInt32Array = PackedInt32Array()
var pr_hit_n: PackedInt32Array = PackedInt32Array()
var pr_high: int = 0     # one past the highest slot ever used this run

# events of the latest step
var ev_n: int = 0
var ev_type: PackedInt32Array = PackedInt32Array()
var ev_actor: PackedInt32Array = PackedInt32Array()
var ev_part: PackedInt32Array = PackedInt32Array()
var ev_pos: PackedVector3Array = PackedVector3Array()
var ev_dir: PackedVector3Array = PackedVector3Array()
var ev_f: PackedFloat32Array = PackedFloat32Array()
var ev_i: PackedInt32Array = PackedInt32Array()

# machine grid (rebuilt each step)
var g_cols: int = 0
var g_rows: int = 0
var g_count: PackedInt32Array = PackedInt32Array()
var g_items: PackedInt32Array = PackedInt32Array()
var stamp: int = 0

# flow field towards the player (breadth first, spread over several steps)
var f_w: int = 0
var f_h: int = 0
var f_block: PackedByteArray = PackedByteArray()
var f_dist: PackedInt32Array = PackedInt32Array()     # the finished field
var f_work: PackedInt32Array = PackedInt32Array()     # the field being built
var f_queue: PackedInt32Array = PackedInt32Array()
var f_head: int = 0
var f_tail: int = 0
var f_running: bool = false
var f_goal: int = -1
var f_ready: bool = false

# encounter
var enc_id: String = ""
var enc_n_waves: int = 0
var enc_after_start: PackedByteArray = PackedByteArray()
var enc_delay: PackedInt32Array = PackedInt32Array()
var enc_first: PackedInt32Array = PackedInt32Array()     # index of the wave's first spawn; one extra entry at the end
var enc_kind: Array[StringName] = []
var enc_at: PackedVector3Array = PackedVector3Array()
var enc_wave: int = 0
var enc_timer: int = 0
var enc_armed: bool = false
var enc_time_limit: int = 0
var enc_done_spawning: bool = false

# trace result
var tr_actor: int = -1
var tr_part: int = -1
var tr_t: float = 2.0

# counters: bugs and telemetry
var illegal_transitions: int = 0
var liveness_violations: int = 0
var ev_overflow: int = 0
var grid_overflow: int = 0
var proj_overflow: int = 0
var st_shots: int = 0
var st_hits: int = 0
var st_glances: int = 0
var st_breaks: int = 0
var st_kills: int = 0
var st_hurt: int = 0
var st_dodges: int = 0
var st_grazes: int = 0
var st_overheats: int = 0
var st_damage_taken: float = 0.0
var st_stuck: int = 0

# cached tuning
var c_speed: float; var c_accel: float; var c_decel: float; var c_fire_mult: float; var c_charge_mult: float
var c_turn: float; var c_muzzle_h: float; var c_muzzle_f: float; var c_aim_min: float; var c_pitch_lim: float
var c_hurt_invuln: int; var c_hurt_knock: float; var c_buffer: int
var c_d_startup: int; var c_d_active: int; var c_d_recover: int; var c_d_inv0: int; var c_d_inv1: int; var c_d_cd: int
var c_d_speed: PackedFloat32Array = PackedFloat32Array()
var c_glance: float; var c_weak: float; var c_break_core: float; var c_break_vent: float; var c_break_stagger: int
var c_poise_regen: float; var c_poise_delay: int; var c_stagger: int
var c_leg_speed: PackedFloat32Array = PackedFloat32Array(); var c_leg_turn: PackedFloat32Array = PackedFloat32Array()
var c_blind_refresh: int; var c_blind_err: float; var c_blind_lock: int; var c_lock: int; var c_shutdown: int
var c_fuse: int; var c_cell_r: float; var c_cell_dp: float; var c_cell_dc: float; var c_cell_dparts: float
var c_shock_decay: float; var c_shock_blind: int; var c_shock_slow: int; var c_shock_slow_mult: float
var c_tokens: int; var c_token_cd: int; var c_sep_mult: float; var c_sep_str: float; var c_spawn: int; var c_corpse: int
var c_hs_break: int; var c_hs_kill: int; var c_hs_hurt: int; var c_hs_explode: int; var c_hs_max: int

# ---------------------------------------------------------------- setup

func setup(d: SimData, encounter_path: String, seed_v: int) -> bool:
	data = d
	seed_value = seed_v
	var enc := SimData.read_json(encounter_path)
	if enc.is_empty():
		return false
	enc_id = enc["id"]
	enc_time_limit = int(enc["time_limit"])
	arena = SimArena.new()
	if not arena.load_file(enc["arena"]):
		return false
	# waves are unpacked into flat typed arrays so stepping the encounter allocates nothing
	for w: Dictionary in enc["waves"]:
		enc_after_start.append(1 if String(w["after"]) == "start" else 0)
		enc_delay.append(int(w["delay"]))
		enc_first.append(enc_kind.size())
		for sp: Dictionary in w["spawns"]:
			if not d.machines.has(StringName(sp["kind"])) or not arena.spawns.has(sp["at"]):
				push_error("encounter: unknown kind or spawn point in " + encounter_path)
				return false
			for n in int(sp.get("count", 1)):
				enc_kind.append(StringName(sp["kind"]))
				var ring := Vector3(0, 0, 0)
				if n > 0:
					# extra machines from one point fan out on rings so they do not spawn inside each other
					var k := float(n)
					ring = Vector3(DMath.dsin(k * 2.4) * (2.0 + k * 0.45), 0, DMath.dcos(k * 2.4) * (2.0 + k * 0.45))
				enc_at.append((arena.spawns[sp["at"]] as Vector3) + ring)
	enc_first.append(enc_kind.size())
	enc_n_waves = enc_delay.size()
	_cache_tuning()
	player = Actor.new()
	player.is_player = true
	player.id = -1
	for i in MAX_MACHINES:
		var a := Actor.new()
		a.id = i
		machines.append(a)
	pr_on.resize(MAX_PROJ); pr_owner.resize(MAX_PROJ); pr_weapon.resize(MAX_PROJ); pr_pos.resize(MAX_PROJ); pr_dir.resize(MAX_PROJ)
	pr_speed.resize(MAX_PROJ); pr_life.resize(MAX_PROJ); pr_pierce.resize(MAX_PROJ); pr_scale.resize(MAX_PROJ); pr_born.resize(MAX_PROJ)
	pr_hit_a.resize(MAX_PROJ * PROJ_HITS); pr_hit_p.resize(MAX_PROJ * PROJ_HITS); pr_hit_n.resize(MAX_PROJ)
	ev_type.resize(MAX_EVENTS); ev_actor.resize(MAX_EVENTS); ev_part.resize(MAX_EVENTS); ev_pos.resize(MAX_EVENTS)
	ev_dir.resize(MAX_EVENTS); ev_f.resize(MAX_EVENTS); ev_i.resize(MAX_EVENTS)
	g_cols = int(ceilf((arena.max_x - arena.min_x) / GRID_CELL)) + 1
	g_rows = int(ceilf((arena.max_z - arena.min_z) / GRID_CELL)) + 1
	g_count.resize(g_cols * g_rows)
	g_items.resize(g_cols * g_rows * GRID_CAP)
	_flow_setup()
	reset()
	return true

func _cache_tuning() -> void:
	var d := data
	c_speed = d.tf("player.speed"); c_accel = d.tf("player.accel"); c_decel = d.tf("player.decel")
	c_fire_mult = d.tf("player.fire_move_mult"); c_charge_mult = d.tf("player.charge_move_mult")
	c_turn = d.tf("player.turn_rate_rad"); c_muzzle_h = d.tf("player.muzzle_height"); c_muzzle_f = d.tf("player.muzzle_forward")
	c_aim_min = d.tf("player.aim_min_dist"); c_pitch_lim = d.tf("player.aim_pitch_limit")
	c_hurt_invuln = d.ti("player.hurt_invuln"); c_hurt_knock = d.tf("player.hurt_knockback"); c_buffer = d.ti("player.buffer")
	c_d_startup = d.ti("player.dodge.startup"); c_d_active = d.ti("player.dodge.active"); c_d_recover = d.ti("player.dodge.recover")
	c_d_inv0 = d.ti("player.dodge.invuln_from"); c_d_inv1 = d.ti("player.dodge.invuln_to"); c_d_cd = d.ti("player.dodge.cooldown")
	# dodge speed per active tick: eases out, and the sum covers exactly the dodge distance
	var ease := d.tf("player.dodge.ease")
	var total := 0.0
	c_d_speed.resize(c_d_active)
	for i in c_d_active:
		var w := 1.0 - ease * float(i) / float(c_d_active)
		c_d_speed[i] = w
		total += w
	var v0 := d.tf("player.dodge.distance") / (total * PD.DT)
	for i in c_d_active:
		c_d_speed[i] = c_d_speed[i] * v0
	c_glance = d.tf("combat.armour_glance"); c_weak = d.tf("combat.weak_mult"); c_break_core = d.tf("combat.break_core_frac")
	c_break_vent = d.tf("combat.break_vent"); c_break_stagger = d.ti("combat.break_stagger")
	c_poise_regen = d.tf("combat.poise_regen_per_tick"); c_poise_delay = d.ti("combat.poise_regen_delay"); c_stagger = d.ti("combat.stagger_ticks")
	c_leg_speed = PackedFloat32Array(d.t("combat.leg_speed")); c_leg_turn = PackedFloat32Array(d.t("combat.leg_turn"))
	c_blind_refresh = d.ti("combat.blind_refresh"); c_blind_err = d.tf("combat.blind_error"); c_blind_lock = d.ti("combat.blind_lock_early")
	c_lock = d.ti("combat.track_lock_ticks"); c_shutdown = d.ti("combat.shutdown_ticks")
	c_fuse = d.ti("combat.cell_fuse"); c_cell_r = d.tf("combat.cell_radius"); c_cell_dp = d.tf("combat.cell_damage_player")
	c_cell_dc = d.tf("combat.cell_damage_core"); c_cell_dparts = d.tf("combat.cell_damage_parts")
	c_shock_decay = d.tf("combat.shock_decay_per_tick"); c_shock_blind = d.ti("combat.shock_blind_ticks")
	c_shock_slow = d.ti("combat.shock_slow_ticks"); c_shock_slow_mult = d.tf("combat.shock_slow_mult")
	c_tokens = d.ti("combat.attack_tokens"); c_token_cd = d.ti("combat.token_cooldown")
	c_sep_mult = d.tf("combat.separation_radius_mult"); c_sep_str = d.tf("combat.separation_strength")
	c_spawn = d.ti("combat.spawn_ticks"); c_corpse = d.ti("combat.corpse_ticks")
	c_hs_break = d.ti("feel.hitstop.part_break"); c_hs_kill = d.ti("feel.hitstop.kill"); c_hs_hurt = d.ti("feel.hitstop.player_hurt")
	c_hs_explode = d.ti("feel.hitstop.explosion"); c_hs_max = d.ti("feel.hitstop.max"); c_hs_gap = d.ti("feel.hitstop.gap")

func reset() -> void:
	rng.seed_with(seed_value)
	tick = 0; sim_tick = 0; hitstop = 0; hs_gap = 0; outcome = PD.OUT_RUNNING; outcome_tick = -1
	n_alive = 0; tokens_used = 0; token_cd = 0
	for a in machines:
		a.used = false; a.alive = false
	var p := player
	p.def = data.player_def; p.kind = &"fitter"; p.used = true; p.alive = true
	p.pos = arena.player_start; p.vel = Vector3.ZERO
	p.yaw = 0.0; p.cy = 1.0; p.sy = 0.0
	p.state = PD.ST_MOVE; p.state_t = 0; p.state_len = 0; p.action = -1
	p.part_hp[0] = 1.0; p.part_on[0] = 1
	p.seed = seed_value & 0xFFFF
	p_hp = data.tf("player.hp")
	p_invuln = 0; p_dodge_cd = 0; p_dodge_dir = Vector3(0, 0, 1); p_last_move = Vector3.ZERO
	p_aim_dir = Vector3(0, 0, 1); p.aim = p.pos + Vector3(0, c_muzzle_h, 8)
	p_muzzle = p.pos + Vector3(0, c_muzzle_h, c_muzzle_f)
	p_weapon = 0; p_wstate = PD.W_READY; p_wt = 0; p_wlen = 0
	for i in 3:
		p_heat[i] = 0.0; p_cool_wait[i] = 0
	p_bloom = 0.0; p_switch_to = -1; p_prev_buttons = 0
	buf_dodge = 0; buf_fire = 0; buf_alt = 0; buf_vent = 0; buf_switch = -1; buf_switch_t = 0
	p_move_mult = 1.0; p_grazed = false
	pr_on.fill(0); pr_high = 0
	ev_n = 0
	enc_wave = 0; enc_timer = 0; enc_armed = false; enc_done_spawning = false
	f_running = false; f_goal = -1; f_ready = false
	illegal_transitions = 0; liveness_violations = 0; ev_overflow = 0; grid_overflow = 0; proj_overflow = 0
	st_shots = 0; st_hits = 0; st_glances = 0; st_breaks = 0; st_kills = 0; st_hurt = 0; st_dodges = 0; st_grazes = 0
	st_overheats = 0; st_damage_taken = 0.0; st_stuck = 0

# ---------------------------------------------------------------- helpers

func _ev(type: int, actor: int, part: int, pos: Vector3, dir: Vector3, f: float, i: int) -> void:
	if ev_n >= MAX_EVENTS:
		ev_overflow += 1
		return
	var n := ev_n
	ev_type[n] = type; ev_actor[n] = actor; ev_part[n] = part; ev_pos[n] = pos; ev_dir[n] = dir; ev_f[n] = f; ev_i[n] = i
	ev_n = n + 1

func _add_hitstop(n: int, strong: bool = false) -> void:
	# a freeze may be lengthened while it is being set up in this tick, but once one has played out the next
	# must wait: otherwise a stream of hits holds the picture still for many frames in a row
	if hs_gap > 0 and hitstop == 0 and not strong:
		return       # kills, blasts and being hurt always land their freeze
	hitstop = mini(maxi(hitstop, n), c_hs_max)

func _set_state(a: Actor, s: int, length: int) -> void:
	var table := PD.PLAYER_NEXT if a.is_player else PD.MACHINE_NEXT
	if (table[a.state] & (1 << s)) == 0:
		illegal_transitions += 1
		push_error("illegal transition %s -> %s (%s)" % [PD.ST_NAMES[a.state], PD.ST_NAMES[s], a.kind])
	a.state = s
	a.state_t = 0
	a.state_len = length

func _set_wstate(s: int, length: int) -> void:
	if (PD.WEAPON_NEXT[p_wstate] & (1 << s)) == 0:
		illegal_transitions += 1
		push_error("illegal weapon transition %s -> %s" % [PD.W_NAMES[p_wstate], PD.W_NAMES[s]])
	p_wstate = s
	p_wt = 0
	p_wlen = length

func _set_yaw(a: Actor, y: float) -> void:
	a.yaw = y
	a.cy = DMath.dcos(y)
	a.sy = DMath.dsin(y)

func legs_left(a: Actor) -> int:
	return a.def.n_legs - a.legs_lost

func action_usable(a: Actor, ad: SimData.ActionDef) -> bool:
	if ad.needs >= 0 and a.part_on[ad.needs] == 0:
		return false
	for k in ad.needs_none.size():
		if a.part_on[ad.needs_none[k]] != 0:
			return false
	if ad.needs < 0 and ad.needs_none.is_empty() and ad.damage <= 0.0:
		return false
	return legs_left(a) >= ad.min_legs

func can_ever_attack(a: Actor) -> bool:
	var acts := a.def.actions
	for k in acts.size():
		if action_usable(a, acts[k]):
			return true
	return false

func is_blind(a: Actor) -> bool:
	return a.blind or a.blind_t > 0

## World position of a part's centre.
func part_world(a: Actor, pi: int) -> Vector3:
	var o := a.def.part_off[pi]
	return Vector3(a.pos.x + o.x * a.cy + o.z * a.sy, o.y, a.pos.z - o.x * a.sy + o.z * a.cy)

# ---------------------------------------------------------------- step

func step(inp: InputFrame) -> void:
	tick += 1
	ev_n = 0
	var pressed := inp.buttons & ~p_prev_buttons
	p_prev_buttons = inp.buttons
	# presses are remembered for a few ticks so none is lost to a cooldown, a dodge or a hitstop
	if pressed & PD.B_DODGE: buf_dodge = c_buffer
	if pressed & PD.B_FIRE: buf_fire = c_buffer
	if pressed & PD.B_ALT: buf_alt = c_buffer
	if pressed & PD.B_VENT: buf_vent = c_buffer
	if pressed & PD.B_W1: buf_switch = 0; buf_switch_t = c_buffer
	if pressed & PD.B_W2: buf_switch = 1; buf_switch_t = c_buffer
	if pressed & PD.B_W3: buf_switch = 2; buf_switch_t = c_buffer
	if pressed & PD.B_NEXT: buf_switch = (p_weapon + 1) % data.weapons.size(); buf_switch_t = c_buffer
	if hitstop > 0:
		hitstop -= 1
		if hitstop == 0:
			hs_gap = c_hs_gap
		return
	if hs_gap > 0:
		hs_gap -= 1
	sim_tick += 1
	_encounter()
	_flow_step()
	_grid_build()
	_player(inp)
	_machines()
	_projectiles()
	_outcome()

# ---------------------------------------------------------------- encounter

func _encounter() -> void:
	if outcome != PD.OUT_RUNNING or enc_done_spawning:
		return
	if not enc_armed:
		if enc_after_start[enc_wave] != 0 or n_alive == 0:
			enc_armed = true
			enc_timer = enc_delay[enc_wave]
		return
	enc_timer -= 1
	if enc_timer > 0:
		return
	for k in range(enc_first[enc_wave], enc_first[enc_wave + 1]):
		spawn_machine(enc_kind[k], enc_at[k])
	_ev(PD.EV_WAVE, -1, -1, player.pos, Vector3.ZERO, 0.0, enc_wave + 1)
	enc_wave += 1
	enc_armed = false
	if enc_wave >= enc_n_waves:
		enc_done_spawning = true

func spawn_machine(kind: StringName, at: Vector3) -> int:
	var slot := -1
	for i in MAX_MACHINES:
		if not machines[i].used:
			slot = i
			break
	if slot < 0:
		push_error("no free machine slot")
		return -1
	var a := machines[slot]
	var d: SimData.MachineDef = data.machines[kind]
	a.used = true; a.alive = true; a.def = d; a.kind = kind
	a.pos = arena.resolve_circle(at, d.radius); a.vel = Vector3.ZERO
	var to := player.pos - a.pos
	_set_yaw(a, DMath.datan2(to.x, to.z))
	a.state = PD.ST_SPAWN; a.state_t = 0; a.state_len = c_spawn; a.action = -1
	for i in d.n_parts:
		a.part_hp[i] = d.part_hp[i]; a.part_on[i] = 1; a.part_shock[i] = 0.0
	for i in MAX_ACTIONS:
		a.act_cd[i] = 0
	a.any_cd = 20 + rng.range_i(30)
	a.legs_lost = 0; a.blind = false; a.blind_t = 0; a.slow_t = 0
	a.poise = d.poise; a.poise_delay = 0
	a.seed = rng.u32() & 0xFFFF
	a.target = player.pos; a.target_refresh = 0; a.aim = player.pos + Vector3(0, 1.0, 0)
	a.has_token = false; a.hit_done = false; a.fuse = -1
	a.steer = Vector3.ZERO; a.sep = Vector3.ZERO; a.sees = false; a.dist = 0.0
	a.stuck_ref = a.pos; a.stuck_t = 0; a.stuck_flag = false
	a.born = tick; a.died = 0
	n_alive += 1
	_ev(PD.EV_SPAWN, slot, -1, a.pos, Vector3.ZERO, 0.0, 0)
	return slot

func _outcome() -> void:
	# corpses leave after a while so slots are reused
	for i in MAX_MACHINES:
		var a := machines[i]
		if a.used and not a.alive and tick - a.died > c_corpse:
			a.used = false
	if outcome != PD.OUT_RUNNING:
		return
	if not player.alive:
		outcome = PD.OUT_LOST
	elif enc_done_spawning and n_alive == 0:
		outcome = PD.OUT_WON
	elif tick >= enc_time_limit:
		outcome = PD.OUT_LOST
	if outcome != PD.OUT_RUNNING:
		outcome_tick = tick
		_ev(PD.EV_OUTCOME, -1, -1, player.pos, Vector3.ZERO, 0.0, outcome)

# ---------------------------------------------------------------- player

func _player(inp: InputFrame) -> void:
	var p := player
	if buf_dodge > 0: buf_dodge -= 1
	if buf_fire > 0: buf_fire -= 1
	if buf_alt > 0: buf_alt -= 1
	if buf_vent > 0: buf_vent -= 1
	if buf_switch_t > 0:
		buf_switch_t -= 1
		if buf_switch_t == 0:
			buf_switch = -1
	if p_invuln > 0: p_invuln -= 1
	if p_dodge_cd > 0: p_dodge_cd -= 1
	_weapon_cooling()
	if not p.alive:
		p.vel = Vector3.ZERO
		return
	# ---- aim
	var aim := Vector3(float(inp.ax) * 0.001, float(inp.ay) * 0.001, float(inp.az) * 0.001)
	var adx := aim.x - p.pos.x
	var adz := aim.z - p.pos.z
	if adx * adx + adz * adz >= c_aim_min * c_aim_min:
		p.aim = aim
		if p.state != PD.ST_DODGE:
			_set_yaw(p, DMath.turn_towards(p.yaw, DMath.datan2(adx, adz), c_turn * PD.DT))
	p_muzzle = Vector3(p.pos.x + p.sy * c_muzzle_f, c_muzzle_h, p.pos.z + p.cy * c_muzzle_f)
	var ad := p.aim - p_muzzle
	var hl := sqrt(ad.x * ad.x + ad.z * ad.z)
	if hl > 0.3:
		ad.y = clampf(ad.y, -hl * c_pitch_lim, hl * c_pitch_lim)
		p_aim_dir = ad / ad.length()
	# ---- move input
	var mv := Vector3(float(inp.mx) / 127.0, 0.0, float(inp.mz) / 127.0)
	var ml := mv.length()
	if ml > 1.0:
		mv = mv / ml
		ml = 1.0
	if ml > 0.2:
		p_last_move = mv / ml
	# ---- state
	if p.state == PD.ST_MOVE:
		if buf_dodge > 0 and p_dodge_cd == 0:
			buf_dodge = 0
			if p_last_move.length_squared() > 0.5:
				p_dodge_dir = p_last_move
			else:
				p_dodge_dir = Vector3(-p.sy, 0.0, -p.cy)   # no direction held yet: step back from the aim
			_set_state(p, PD.ST_DODGE, c_d_startup + c_d_active + c_d_recover)
			p.action = 0
			p_grazed = false
			if p_wstate == PD.W_CHARGE:
				_set_wstate(PD.W_READY, 0)
			st_dodges += 1
			_ev(PD.EV_DODGE, -1, -1, p.pos, p_dodge_dir, 1.0, 0)
		else:
			var target := mv * (c_speed * p_move_mult)
			var dv := target - p.vel
			var rate := (c_accel if ml > 0.05 else c_decel) * PD.DT
			var dl := dv.length()
			if dl > rate:
				dv = dv * (rate / dl)
			p.vel += dv
	if p.state == PD.ST_DODGE:
		p.state_t += 1
		var t := p.state_t - c_d_startup
		if t <= 0:
			p.vel = p_dodge_dir * (c_speed * 0.5)
		elif t <= c_d_active:
			p.vel = p_dodge_dir * c_d_speed[t - 1]
		else:
			p.vel = p_dodge_dir * (c_speed * 0.6)
		if p.state_t >= p.state_len:
			_set_state(p, PD.ST_MOVE, 0)
			p.action = -1
			p_dodge_cd = c_d_cd
	# ---- integrate and collide
	var np := p.pos + p.vel * PD.DT
	if not dodge_invulnerable():
		for i in MAX_MACHINES:
			var m := machines[i]
			if not m.alive:
				continue
			var ox := np.x - m.pos.x
			var oz := np.z - m.pos.z
			var rr := m.def.radius * 0.8 + p.def.radius
			var d2 := ox * ox + oz * oz
			if d2 < rr * rr and d2 > 0.0001:
				var dd := sqrt(d2)
				np.x = m.pos.x + ox / dd * rr
				np.z = m.pos.z + oz / dd * rr
	p.pos = arena.resolve_circle(np, p.def.radius)
	_weapon(inp)

func dodge_invulnerable() -> bool:
	if player.state != PD.ST_DODGE:
		return false
	var t := player.state_t - c_d_startup - 1
	return t >= c_d_inv0 and t <= c_d_inv1

func player_invulnerable() -> bool:
	return p_invuln > 0 or dodge_invulnerable()

func _weapon_cooling() -> void:
	for i in data.weapons.size():
		if p_cool_wait[i] > 0:
			p_cool_wait[i] -= 1
		elif p_heat[i] > 0.0 and not (i == p_weapon and (p_wstate == PD.W_OVERHEAT or p_wstate == PD.W_VENT)):
			p_heat[i] = maxf(0.0, p_heat[i] - data.weapons[i].cool_rate)
	if p_bloom > 0.0:
		p_bloom = maxf(0.0, p_bloom - 0.0035)

func _weapon(inp: InputFrame) -> void:
	var w := data.weapons[p_weapon]
	p_move_mult = 1.0
	if p_wstate != PD.W_READY:
		p_wt += 1
		match p_wstate:
			PD.W_COOLDOWN:
				if inp.buttons & PD.B_FIRE:
					p_move_mult = c_fire_mult
				if p_wt >= p_wlen:
					_set_wstate(PD.W_READY, 0)
			PD.W_CHARGE:
				p_move_mult = c_charge_mult
				if p_wt >= p_wlen:
					_fire(w, w.alt, true)
			PD.W_OVERHEAT:
				p_heat[p_weapon] = maxf(0.0, 1.0 - float(p_wt) / float(p_wlen))
				if p_wt >= p_wlen:
					p_heat[p_weapon] = 0.0
					_set_wstate(PD.W_READY, 0)
			PD.W_VENT:
				p_heat[p_weapon] = maxf(0.0, p_heat[p_weapon] - 1.0 / float(w.vent_ticks))
				if p_wt >= p_wlen:
					p_heat[p_weapon] = 0.0
					_set_wstate(PD.W_READY, 0)
			PD.W_SWITCH:
				if p_wt >= p_wlen:
					_set_wstate(PD.W_READY, 0)
	if p_wstate != PD.W_READY or player.state == PD.ST_DODGE:
		return
	if buf_switch >= 0 and buf_switch != p_weapon:
		p_weapon = buf_switch
		buf_switch = -1
		p_bloom = 0.0
		_set_wstate(PD.W_SWITCH, data.weapons[p_weapon].switch_ticks)
		_ev(PD.EV_SWITCH, -1, -1, player.pos, Vector3.ZERO, 0.0, p_weapon)
		return
	buf_switch = -1
	if buf_vent > 0 and p_heat[p_weapon] > 0.05:
		buf_vent = 0
		_set_wstate(PD.W_VENT, w.vent_ticks)
		_ev(PD.EV_VENT, -1, -1, p_muzzle, p_aim_dir, p_heat[p_weapon], p_weapon)
		return
	if buf_alt > 0 or (inp.buttons & PD.B_ALT) != 0:
		buf_alt = 0
		_set_wstate(PD.W_CHARGE, w.alt.charge)
		p_move_mult = c_charge_mult
		return
	if buf_fire > 0 or (inp.buttons & PD.B_FIRE) != 0:
		buf_fire = 0
		p_move_mult = c_fire_mult
		_fire(w, w.primary, false)

func _fire(w: SimData.WeaponDef, m: SimData.WeaponMode, is_alt: bool) -> void:
	var fwd := p_aim_dir
	var right := Vector3(fwd.z, 0.0, -fwd.x)
	var rl := right.length()
	if rl > 0.0001:
		right = right / rl
	for k in m.pellets:
		var dev := (m.spread + p_bloom) * rng.sf()
		if m.pellets > 1:
			dev += m.fan * (float(k) / float(m.pellets - 1) - 0.5)
		var d := fwd + right * dev
		d = d / d.length()
		_spawn_proj(-1, p_weapon * 2 + (1 if is_alt else 0), p_muzzle, d, m.speed, m.life, m.pierce, 1.0)
	st_shots += 1
	p_bloom = minf(m.bloom_max, p_bloom + m.bloom)
	p_heat[p_weapon] = p_heat[p_weapon] + m.heat
	p_cool_wait[p_weapon] = w.cool_delay
	if m.push > 0.0:
		player.vel -= Vector3(fwd.x, 0.0, fwd.z) * m.push
	_ev(PD.EV_FIRE, -1, -1, p_muzzle, fwd, m.flash, p_weapon * 2 + (1 if is_alt else 0))
	if p_heat[p_weapon] >= 1.0:
		p_heat[p_weapon] = 1.0
		st_overheats += 1
		_set_wstate(PD.W_OVERHEAT, w.overheat_lock)
		_ev(PD.EV_OVERHEAT, -1, -1, p_muzzle, fwd, 1.0, p_weapon)
	else:
		_set_wstate(PD.W_COOLDOWN, m.interval)

func _spawn_proj(owner: int, weapon: int, pos: Vector3, dir: Vector3, speed: float, life: int, pierce: int, scale: float) -> void:
	var slot := -1
	for i in MAX_PROJ:
		if pr_on[i] == 0:
			slot = i
			break
	if slot < 0:
		proj_overflow += 1
		return
	pr_on[slot] = 1; pr_owner[slot] = owner; pr_weapon[slot] = weapon; pr_pos[slot] = pos; pr_dir[slot] = dir
	pr_speed[slot] = speed; pr_life[slot] = life; pr_pierce[slot] = pierce; pr_scale[slot] = scale; pr_hit_n[slot] = 0
	pr_born[slot] = tick
	if slot >= pr_high:
		pr_high = slot + 1

func hurt_player(dmg: float, from: Vector3, src: int) -> bool:
	var p := player
	if not p.alive:
		return false
	if player_invulnerable():
		if dodge_invulnerable() and not p_grazed:
			p_grazed = true
			st_grazes += 1
			_ev(PD.EV_GRAZE, src, -1, p.pos, Vector3.ZERO, dmg, 0)
		return false
	p_hp -= dmg
	st_hurt += 1
	st_damage_taken += dmg
	p_invuln = c_hurt_invuln
	var away := Vector3(p.pos.x - from.x, 0.0, p.pos.z - from.z)
	var al := away.length()
	away = away / al if al > 0.001 else Vector3(0, 0, 1)
	p.vel = away * c_hurt_knock
	_ev(PD.EV_HURT, src, -1, p.pos + Vector3(0, 1.0, 0), away, dmg, 0)
	_add_hitstop(c_hs_hurt, true)
	if p_hp <= 0.0:
		p_hp = 0.0
		p.alive = false
		if p.state == PD.ST_DODGE:
			pass
		_set_state(p, PD.ST_DEAD, 0)
		p.action = -1
		_ev(PD.EV_DIE, -1, -1, p.pos, away, 1.0, 0)
	return true

# ---------------------------------------------------------------- machines

func _release_token(a: Actor) -> void:
	if a.has_token:
		a.has_token = false
		tokens_used -= 1
		token_cd = c_token_cd

func _machines() -> void:
	if token_cd > 0:
		token_cd -= 1
	var p := player
	for i in MAX_MACHINES:
		var a := machines[i]
		if not a.alive:
			continue
		var d := a.def
		if a.any_cd > 0: a.any_cd -= 1
		if a.blind_t > 0: a.blind_t -= 1
		if a.slow_t > 0: a.slow_t -= 1
		if a.poise_delay > 0:
			a.poise_delay -= 1
		elif a.poise < d.poise:
			a.poise = minf(d.poise, a.poise + c_poise_regen)
		if a.fuse >= 0:
			a.fuse -= 1
			if a.fuse <= 0:
				_explode(a)
				continue
		var think := ((sim_tick + i) & 3) == 0
		if think:
			_think(a)
		var speed_mult := c_leg_speed[mini(a.legs_lost, c_leg_speed.size() - 1)]
		var turn_mult := c_leg_turn[mini(a.legs_lost, c_leg_turn.size() - 1)]
		if a.slow_t > 0:
			speed_mult *= c_shock_slow_mult
			turn_mult *= c_shock_slow_mult
		var want := Vector3.ZERO
		var st := a.state
		if st == PD.ST_IDLE or st == PD.ST_MOVE:
			if think and not can_ever_attack(a):
				_release_token(a)
				_set_state(a, PD.ST_DISABLED, c_shutdown)
				a.action = -1
				_ev(PD.EV_SHUTDOWN, i, -1, a.pos, Vector3.ZERO, float(c_shutdown) * PD.DT, 0)
			elif think and p.alive and a.any_cd == 0 and a.sees and _choose_attack(a):
				pass
			else:
				var far := a.dist > d.preferred_range + (0.0 if st == PD.ST_MOVE else 0.5)
				if (far or not a.sees) and p.alive:
					want = a.steer * (d.max_speed * speed_mult)
				want += a.sep
				var face := a.target - a.pos
				if not a.sees and want.length_squared() > 0.04:
					face = want
				if face.length_squared() > 0.01:
					_set_yaw(a, DMath.turn_towards(a.yaw, DMath.datan2(face.x, face.z), d.turn_rate * turn_mult * PD.DT))
				var moving := want.length_squared() > 0.09
				if moving and st == PD.ST_IDLE:
					_set_state(a, PD.ST_MOVE, 0)
				elif not moving and st == PD.ST_MOVE:
					_set_state(a, PD.ST_IDLE, 0)
		elif st == PD.ST_WINDUP:
			a.state_t += 1
			var ad: SimData.ActionDef = d.actions[a.action]
			var lock := c_lock + (c_blind_lock if is_blind(a) else 0)
			if a.state_t < a.state_len - lock:
				var f2 := a.target - a.pos
				if f2.length_squared() > 0.01:
					_set_yaw(a, DMath.turn_towards(a.yaw, DMath.datan2(f2.x, f2.z), d.turn_rate * turn_mult * PD.DT))
			if a.state_t >= a.state_len:
				_set_state(a, PD.ST_ACTIVE, ad.active)
				a.act_origin = a.pos; a.act_yaw = a.yaw; a.act_cy = a.cy; a.act_sy = a.sy
				a.hit_done = false
				_ev(PD.EV_STRIKE, i, ad.needs, a.pos, Vector3(a.sy, 0.0, a.cy), ad.reach, a.action)
		elif st == PD.ST_ACTIVE:
			a.state_t += 1
			var ad2: SimData.ActionDef = d.actions[a.action]
			if ad2.lunge_speed > 0.0:
				want = Vector3(a.act_sy, 0.0, a.act_cy) * (ad2.lunge_speed * maxf(speed_mult, 0.3))
				a.vel = want
			if not a.hit_done and _attack_hits(a, ad2):
				# one swing, one chance: it either lands or it was dodged, and a dodged swing is spent
				var dodged := dodge_invulnerable()
				if hurt_player(ad2.damage, a.pos, i) or dodged:
					a.hit_done = true
			if a.state_t >= a.state_len:
				_set_state(a, PD.ST_RECOVER, ad2.recover)
				a.act_cd[a.action] = ad2.cooldown
				a.any_cd = 24 + rng.range_i(24)
		elif st == PD.ST_RECOVER or st == PD.ST_STAGGER:
			a.state_t += 1
			if a.state_t >= a.state_len:
				_release_token(a)
				if st == PD.ST_STAGGER:
					a.poise = d.poise
				_set_state(a, PD.ST_IDLE, 0)
				a.action = -1
		elif st == PD.ST_SPAWN:
			a.state_t += 1
			if a.state_t >= a.state_len:
				_set_state(a, PD.ST_IDLE, 0)
		elif st == PD.ST_DISABLED:
			a.state_t += 1
			if a.state_t >= a.state_len:
				_kill(a, Vector3(0, -1, 0), 0.3)
				continue
		if a.state_len > 0 and a.state_t > a.state_len:
			liveness_violations += 1
		# velocity eases towards what the machine wants; a heavy machine does not stop dead
		var dv := want - a.vel
		var rate := 16.0 * PD.DT
		var dl := dv.length()
		if dl > rate:
			dv = dv * (rate / dl)
		a.vel += dv
		if a.vel.length_squared() > 0.0001:
			a.pos = arena.resolve_circle(a.pos + a.vel * PD.DT, d.radius)
		# stuck watch: wanting to move for two seconds without getting anywhere
		if a.state == PD.ST_MOVE and speed_mult > 0.0 and a.dist > d.preferred_range + 1.5:
			a.stuck_t += 1
			if a.stuck_t >= 120:
				if (a.pos - a.stuck_ref).length_squared() < 0.25:
					if not a.stuck_flag:
						a.stuck_flag = true
						st_stuck += 1
				else:
					a.stuck_flag = false
				a.stuck_ref = a.pos
				a.stuck_t = 0
		else:
			a.stuck_t = 0
			a.stuck_ref = a.pos

func _think(a: Actor) -> void:
	var p := player
	var d := a.def
	for k in d.n_parts:
		if a.part_shock[k] > 0.0:
			a.part_shock[k] = maxf(0.0, a.part_shock[k] - c_shock_decay * 4.0)
	for k in d.actions.size():
		if a.act_cd[k] > 0:
			a.act_cd[k] = maxi(0, a.act_cd[k] - 4)
	var to := p.pos - a.pos
	a.dist = to.length()
	a.sees = p.alive and arena.line_clear(a.pos, p.pos)
	if is_blind(a):
		a.target_refresh -= 4
		if a.target_refresh <= 0:
			a.target = p.pos + Vector3(rng.sf() * c_blind_err, 0.0, rng.sf() * c_blind_err)
			a.target_refresh = c_blind_refresh
	else:
		a.target = p.pos
		a.target_refresh = 0
	a.aim = a.target + Vector3(0, 1.0, 0)
	# steering: straight at the target when it is in sight, otherwise down the flow field
	var dir := a.target - a.pos
	if not a.sees and f_ready:
		var fd := _flow_dir(a.pos)
		if fd.length_squared() > 0.0:
			dir = fd
	var l := dir.length()
	a.steer = dir / l if l > 0.001 else Vector3.ZERO
	# separation from neighbours
	var sep := Vector3.ZERO
	var gx := clampi(int((a.pos.x - arena.min_x) / GRID_CELL), 0, g_cols - 1)
	var gz := clampi(int((a.pos.z - arena.min_z) / GRID_CELL), 0, g_rows - 1)
	stamp += 1
	a.stamp = stamp
	var z := maxi(gz - 1, 0)
	var z1 := mini(gz + 1, g_rows - 1)
	var x1 := mini(gx + 1, g_cols - 1)
	while z <= z1:
		var x := maxi(gx - 1, 0)
		while x <= x1:
			var cell := z * g_cols + x
			var n := g_count[cell]
			for k in n:
				var o := machines[g_items[cell * GRID_CAP + k]]
				if o.stamp == stamp or not o.alive:
					continue
				o.stamp = stamp
				var ox := a.pos.x - o.pos.x
				var oz := a.pos.z - o.pos.z
				var rr := (d.radius + o.def.radius) * c_sep_mult
				var d2 := ox * ox + oz * oz
				if d2 < rr * rr and d2 > 0.0001:
					var dd := sqrt(d2)
					var push := (rr - dd) / rr * c_sep_str
					sep.x += ox / dd * push
					sep.z += oz / dd * push
			x += 1
		z += 1
	a.sep = sep

func _choose_attack(a: Actor) -> bool:
	if tokens_used >= c_tokens or token_cd > 0:
		return false
	if not a.sees:
		return false       # cover works: nothing swings through a wall
	var d := a.def
	var to := a.target - a.pos
	var dist := to.length()
	var reach_dist := dist - player.def.radius
	var facing := 1.0
	if dist > 0.01:
		facing = (to.x * a.sy + to.z * a.cy) / dist
	var best := -1
	var best_score := 0.0
	for k in d.actions.size():
		var ad := d.actions[k]
		if a.act_cd[k] > 0 or ad.damage <= 0.0 or not action_usable(a, ad):
			continue
		if reach_dist < ad.min_range or reach_dist > ad.max_range:
			continue
		if facing < (0.5 if ad.shape == PD.AS_ARC else 0.86):
			continue
		var score := ad.weight + rng.f() * 0.3
		if score > best_score:
			best_score = score
			best = k
	if best < 0:
		return false
	var ad2 := d.actions[best]
	a.has_token = true
	tokens_used += 1
	a.action = best
	a.vel = a.vel * 0.3
	_set_state(a, PD.ST_WINDUP, ad2.windup)
	_ev(PD.EV_TELEGRAPH, a.id, ad2.needs, a.pos, Vector3(a.sy, 0.0, a.cy), float(ad2.windup) * PD.DT, best)
	return true

## Is the player inside the zone the attack telegraphed? The zone is fixed where the wind-up locked.
func _attack_hits(a: Actor, ad: SimData.ActionDef) -> bool:
	var p := player
	if not p.alive:
		return false
	var rx := p.pos.x - a.act_origin.x
	var rz := p.pos.z - a.act_origin.z
	var f := rx * a.act_sy + rz * a.act_cy
	var l := rx * a.act_cy - rz * a.act_sy
	var pr := p.def.radius
	if ad.shape == PD.AS_LINE:
		return f >= -pr and f <= ad.reach + pr and absf(l) <= ad.width * 0.5 + pr
	var dist := sqrt(f * f + l * l)
	if dist - pr > ad.reach:
		return false
	if ad.shape == PD.AS_CIRCLE or dist < 0.05:
		return true
	return f / dist >= ad.arc_cos

# ---------------------------------------------------------------- damage

func _damage_part(a: Actor, pi: int, m: SimData.WeaponMode, scale: float, hit_pos: Vector3, dir: Vector3) -> void:
	var d := a.def
	var fn := d.part_fn[pi]
	var dmg := m.damage * scale
	var glance := m.pen < d.part_armour[pi]
	if glance:
		dmg *= c_glance
		st_glances += 1
	if d.part_weak[pi] != 0:
		dmg *= c_weak
	if fn == PD.FN_LEG or fn == PD.FN_TOOL:
		dmg *= m.limb_mult
	elif fn == PD.FN_CORE:
		dmg *= m.core_mult
	st_hits += 1
	a.part_hp[pi] -= dmg
	a.poise -= m.knock * (0.3 if glance else 1.0)
	a.poise_delay = c_poise_delay
	if m.push > 0.0:
		a.vel += Vector3(dir.x, 0.0, dir.z) * (m.push * 100.0 / d.mass)
	_ev(PD.EV_HIT, a.id, pi, hit_pos, dir, dmg, 1 if glance else 0)
	if m.hitstop > 0 and not glance:
		_add_hitstop(m.hitstop)
	if m.shock > 0.0:
		a.part_shock[pi] += m.shock * scale
		if a.part_shock[pi] >= 100.0:
			a.part_shock[pi] = 0.0
			_shock(a, pi, fn)
			if not a.alive:
				return
	if a.part_hp[pi] <= 0.0 and a.part_on[pi] != 0:
		if fn == PD.FN_CORE:
			_kill(a, dir, m.knock * 0.02 + 0.5)
		else:
			_break_part(a, pi, dir, m.knock * 0.02 + 0.5)
	elif a.poise <= 0.0:
		_stagger(a, c_stagger)

func _shock(a: Actor, pi: int, fn: int) -> void:
	match fn:
		PD.FN_SENSOR:
			a.blind_t = c_shock_blind
			a.target_refresh = 0
		PD.FN_LEG:
			a.slow_t = c_shock_slow
		PD.FN_TOOL:
			if a.state == PD.ST_WINDUP and a.def.actions[a.action].needs == pi:
				_stagger(a, c_stagger, true)
			for k in a.def.actions.size():
				if a.def.actions[k].needs == pi:
					a.act_cd[k] = maxi(a.act_cd[k], c_shock_slow)
		PD.FN_CELL:
			a.part_hp[pi] -= a.def.part_hp[pi] * 0.5
		_:
			a.poise -= 60.0
			_stagger(a, c_stagger, a.state != PD.ST_WINDUP)

func _break_part(a: Actor, pi: int, dir: Vector3, force: float) -> void:
	var d := a.def
	var fn := d.part_fn[pi]
	a.part_on[pi] = 0
	a.part_hp[pi] = 0.0
	st_breaks += 1
	_ev(PD.EV_BREAK, a.id, pi, part_world(a, pi), dir, force, fn)
	_add_hitstop(c_hs_break)
	# the fitter's reward: a clean break dumps heat from the weapon in hand
	if p_heat[p_weapon] > 0.0 and p_wstate != PD.W_OVERHEAT:
		var cooled := minf(p_heat[p_weapon], c_break_vent)
		p_heat[p_weapon] -= cooled
		_ev(PD.EV_COOL, -1, -1, p_muzzle, Vector3.ZERO, cooled, p_weapon)
	if fn == PD.FN_LEG:
		a.legs_lost += 1
	elif fn == PD.FN_SENSOR:
		a.blind = true
		a.target_refresh = 0
	elif fn == PD.FN_CELL:
		a.fuse = c_fuse
		_ev(PD.EV_FUSE, a.id, pi, part_world(a, pi), Vector3.ZERO, float(c_fuse) * PD.DT, 0)
	if fn != PD.FN_CELL:
		var core := d.core_part
		a.part_hp[core] -= d.part_hp[core] * c_break_core
		if a.part_hp[core] <= 0.0:
			_kill(a, dir, force)
			return
	if a.state == PD.ST_ACTIVE:
		if d.actions[a.action].needs == pi:
			_set_state(a, PD.ST_RECOVER, d.actions[a.action].recover)
	elif fn == PD.FN_CELL:
		_stagger(a, c_fuse + 8, true)
	elif a.state == PD.ST_WINDUP:
		# an attack that is winding up is only stopped by taking away what it needs: the tool doing it, or the
		# legs under it. Breaking anything else hurts the machine but the blow still comes.
		if not action_usable(a, d.actions[a.action]):
			_stagger(a, c_break_stagger, true)
	else:
		_stagger(a, c_break_stagger, true)

func _stagger(a: Actor, ticks: int, force: bool = false) -> void:
	var st := a.state
	if st == PD.ST_WINDUP and not force:
		# committed to the blow: shrugging off knockback is what makes the wind-up a real threat
		a.poise = maxf(a.poise, 1.0)
		return
	if st == PD.ST_IDLE or st == PD.ST_MOVE or st == PD.ST_WINDUP or st == PD.ST_RECOVER or st == PD.ST_STAGGER:
		if st == PD.ST_STAGGER and a.state_len - a.state_t >= ticks:
			a.poise = a.def.poise
			return
		_release_token(a)
		_set_state(a, PD.ST_STAGGER, ticks)
		a.action = -1
		a.poise = a.def.poise
		_ev(PD.EV_STAGGER, a.id, -1, a.pos, Vector3.ZERO, float(ticks) * PD.DT, 0)
	else:
		a.poise = maxf(a.poise, 1.0)

func _kill(a: Actor, dir: Vector3, force: float) -> void:
	if not a.alive:
		return
	a.alive = false
	a.died = tick
	a.fuse = -1
	n_alive -= 1
	st_kills += 1
	_release_token(a)
	_set_state(a, PD.ST_DEAD, 0)
	a.action = -1
	a.vel = Vector3.ZERO
	_ev(PD.EV_DIE, a.id, -1, a.pos, dir, force, 0)
	_add_hitstop(c_hs_kill, true)

func _explode(a: Actor) -> void:
	var centre := a.pos
	_ev(PD.EV_EXPLODE, a.id, -1, centre + Vector3(0, 1.0, 0), Vector3.UP, c_cell_r, 0)
	_add_hitstop(c_hs_explode, true)
	_kill(a, Vector3.UP, 3.0)
	var p := player
	if (p.pos - centre).length() < c_cell_r + p.def.radius:
		hurt_player(c_cell_dp, centre, a.id)
	for i in MAX_MACHINES:
		var m := machines[i]
		if not m.alive:
			continue
		var off := m.pos - centre
		var dist := off.length()
		if dist >= c_cell_r + m.def.radius:
			continue
		var fall := 1.0 - 0.5 * minf(1.0, dist / c_cell_r)
		var dir := off / dist if dist > 0.01 else Vector3(0, 0, 1)
		var md := m.def
		for k in md.n_parts:
			if not m.alive:
				break
			if m.part_on[k] == 0 or k == md.core_part:
				continue
			m.part_hp[k] -= c_cell_dparts * fall
			if m.part_hp[k] <= 0.0:
				_break_part(m, k, dir, 2.0)
		if m.alive:
			m.part_hp[md.core_part] -= c_cell_dc * fall
			_ev(PD.EV_HIT, m.id, md.core_part, m.pos + Vector3(0, 1.0, 0), dir, c_cell_dc * fall, 0)
			if m.part_hp[md.core_part] <= 0.0:
				_kill(m, dir, 2.5)
			else:
				_stagger(m, c_stagger)

# ---------------------------------------------------------------- projectiles

func _projectiles() -> void:
	var p := player
	for s in pr_high:
		if pr_on[s] == 0:
			continue
		var a := pr_pos[s]
		var d := pr_dir[s] * (pr_speed[s] * PD.DT)
		if pr_owner[s] == -1:
			var wd := data.weapons[pr_weapon[s] >> 1]
			var m := wd.alt if (pr_weapon[s] & 1) != 0 else wd.primary
			var tw := arena.segment_hit(a, d)
			var guard := 0
			while guard <= PROJ_HITS:
				guard += 1
				_trace(a, d, m.radius, s)
				if tr_actor >= 0 and tr_t <= minf(tw, 1.0):
					var n := pr_hit_n[s]
					if n < PROJ_HITS:
						pr_hit_a[s * PROJ_HITS + n] = tr_actor
						pr_hit_p[s * PROJ_HITS + n] = tr_part
						pr_hit_n[s] = n + 1
					_damage_part(machines[tr_actor], tr_part, m, pr_scale[s], a + d * tr_t, pr_dir[s])
					if pr_pierce[s] > 0 and n + 1 < PROJ_HITS:
						pr_pierce[s] -= 1
						pr_scale[s] *= 0.75
						continue
					pr_on[s] = 0
				break
			if pr_on[s] == 0:
				continue
			if tw <= 1.0:
				_ev(PD.EV_WORLD_HIT, -1, -1, a + d * tw, pr_dir[s], m.flash, pr_weapon[s])
				pr_on[s] = 0
				continue
		else:
			var tw2 := arena.segment_hit(a, d)
			# closest approach of the segment to the player's upright body
			var rx := p.pos.x - a.x
			var rz := p.pos.z - a.z
			var dd := d.x * d.x + d.z * d.z
			var t := clampf((rx * d.x + rz * d.z) / dd, 0.0, 1.0) if dd > 0.000001 else 0.0
			var cx := a.x + d.x * t - p.pos.x
			var cz := a.z + d.z * t - p.pos.z
			var rr := p.def.radius + 0.15
			var hy := a.y + d.y * t
			if p.alive and t <= tw2 and cx * cx + cz * cz <= rr * rr and hy >= 0.0 and hy <= p.def.height:
				if hurt_player(pr_scale[s], a, pr_owner[s]):
					pr_on[s] = 0
					continue
			if tw2 <= 1.0:
				_ev(PD.EV_WORLD_HIT, pr_owner[s], -1, a + d * tw2, pr_dir[s], 0.5, -1)
				pr_on[s] = 0
				continue
		pr_pos[s] = a + d
		pr_life[s] -= 1
		if pr_life[s] <= 0:
			pr_on[s] = 0

# ---------------------------------------------------------------- spatial queries

func _grid_build() -> void:
	g_count.fill(0)
	for i in MAX_MACHINES:
		var a := machines[i]
		if not a.alive:
			continue
		var r := a.def.bound_r
		var x0 := clampi(int((a.pos.x - r - arena.min_x) / GRID_CELL), 0, g_cols - 1)
		var x1 := clampi(int((a.pos.x + r - arena.min_x) / GRID_CELL), 0, g_cols - 1)
		var z0 := clampi(int((a.pos.z - r - arena.min_z) / GRID_CELL), 0, g_rows - 1)
		var z1 := clampi(int((a.pos.z + r - arena.min_z) / GRID_CELL), 0, g_rows - 1)
		var z := z0
		while z <= z1:
			var x := x0
			while x <= x1:
				var cell := z * g_cols + x
				var n := g_count[cell]
				if n < GRID_CAP:
					g_items[cell * GRID_CAP + n] = i
					g_count[cell] = n + 1
				else:
					grid_overflow += 1
				x += 1
			z += 1

## Nearest part hit by the segment a + d * t (t in 0..1), swept with a radius. Results in tr_actor, tr_part, tr_t.
## proj >= 0 skips the parts that projectile has already hit.
func _trace(a: Vector3, d: Vector3, radius: float, proj: int) -> void:
	tr_actor = -1
	tr_part = -1
	tr_t = 2.0
	stamp += 1
	var x0 := clampi(int((minf(a.x, a.x + d.x) - radius - arena.min_x) / GRID_CELL), 0, g_cols - 1)
	var x1 := clampi(int((maxf(a.x, a.x + d.x) + radius - arena.min_x) / GRID_CELL), 0, g_cols - 1)
	var z0 := clampi(int((minf(a.z, a.z + d.z) - radius - arena.min_z) / GRID_CELL), 0, g_rows - 1)
	var z1 := clampi(int((maxf(a.z, a.z + d.z) + radius - arena.min_z) / GRID_CELL), 0, g_rows - 1)
	var z := z0
	while z <= z1:
		var x := x0
		while x <= x1:
			var cell := z * g_cols + x
			var n := g_count[cell]
			for k in n:
				var m := machines[g_items[cell * GRID_CAP + k]]
				if m.stamp != stamp and m.alive:
					m.stamp = stamp
					_trace_actor(m, a, d, radius, proj)
			x += 1
		z += 1

func _trace_actor(m: Actor, a: Vector3, d: Vector3, radius: float, proj: int) -> void:
	var def := m.def
	var rx := m.pos.x - a.x
	var rz := m.pos.z - a.z
	var dd := d.x * d.x + d.z * d.z
	var tc := clampf((rx * d.x + rz * d.z) / dd, 0.0, 1.0) if dd > 0.000001 else 0.0
	var cx := a.x + d.x * tc - m.pos.x
	var cz := a.z + d.z * tc - m.pos.z
	var br := def.bound_r + radius
	if cx * cx + cz * cz > br * br:
		return
	# into the machine's local frame (rest pose shapes)
	var lox := -rx * m.cy + rz * m.sy
	var loz := -rx * m.sy - rz * m.cy
	var ldx := d.x * m.cy - d.z * m.sy
	var ldz := d.x * m.sy + d.z * m.cy
	var nh := 0
	var hb := 0
	if proj >= 0:
		nh = pr_hit_n[proj]
		hb = proj * PROJ_HITS
	for pi in def.n_parts:
		if m.part_on[pi] == 0:
			continue
		var skip := false
		for h in nh:
			if pr_hit_a[hb + h] == m.id and pr_hit_p[hb + h] == pi:
				skip = true
				break
		if skip:
			continue
		var off := def.part_off[pi]
		var sz := def.part_size[pi]
		var ox := lox - off.x
		var oy := a.y - off.y
		var oz := loz - off.z
		var t := 2.0
		var sh := def.part_shape[pi]
		if sh == PD.SH_BOX:
			t = _seg_box(ox, oy, oz, ldx, d.y, ldz, sz.x + radius, sz.y + radius, sz.z + radius)
		elif sh == PD.SH_SPHERE:
			t = _seg_sphere(ox, oy, oz, ldx, d.y, ldz, sz.x + radius)
		else:
			t = _seg_capsule(ox, oy, oz, ldx, d.y, ldz, sz.x + radius, sz.y)
		if t < tr_t:
			tr_t = t
			tr_actor = m.id
			tr_part = pi

static func _seg_box(ox: float, oy: float, oz: float, dx: float, dy: float, dz: float, hx: float, hy: float, hz: float) -> float:
	var t0 := 0.0
	var t1 := 1.0
	if absf(dx) < 0.0000001:
		if ox < -hx or ox > hx: return 2.0
	else:
		var ta := (-hx - ox) / dx
		var tb := (hx - ox) / dx
		if ta > tb:
			var s := ta; ta = tb; tb = s
		t0 = maxf(t0, ta); t1 = minf(t1, tb)
		if t0 > t1: return 2.0
	if absf(dy) < 0.0000001:
		if oy < -hy or oy > hy: return 2.0
	else:
		var tc := (-hy - oy) / dy
		var td := (hy - oy) / dy
		if tc > td:
			var s2 := tc; tc = td; td = s2
		t0 = maxf(t0, tc); t1 = minf(t1, td)
		if t0 > t1: return 2.0
	if absf(dz) < 0.0000001:
		if oz < -hz or oz > hz: return 2.0
	else:
		var te := (-hz - oz) / dz
		var tf := (hz - oz) / dz
		if te > tf:
			var s3 := te; te = tf; tf = s3
		t0 = maxf(t0, te); t1 = minf(t1, tf)
		if t0 > t1: return 2.0
	return t0

static func _seg_sphere(ox: float, oy: float, oz: float, dx: float, dy: float, dz: float, r: float) -> float:
	var c := ox * ox + oy * oy + oz * oz - r * r
	if c <= 0.0:
		return 0.0
	var a := dx * dx + dy * dy + dz * dz
	var b := ox * dx + oy * dy + oz * dz
	if b >= 0.0 or a < 0.0000001:
		return 2.0
	var disc := b * b - a * c
	if disc < 0.0:
		return 2.0
	var t := (-b - sqrt(disc)) / a
	return t if t <= 1.0 else 2.0

## Upright capsule: radius r, the axis runs from -hh to +hh in y.
static func _seg_capsule(ox: float, oy: float, oz: float, dx: float, dy: float, dz: float, r: float, hh: float) -> float:
	var c := ox * ox + oz * oz - r * r
	var a := dx * dx + dz * dz
	var t := 2.0
	if c <= 0.0:
		t = 0.0
	elif a > 0.0000001:
		var b := ox * dx + oz * dz
		if b < 0.0:
			var disc := b * b - a * c
			if disc >= 0.0:
				t = (-b - sqrt(disc)) / a
	if t <= 1.0:
		var y := oy + dy * t
		if y >= -hh and y <= hh:
			return t
	var t_top := _seg_sphere(ox, oy - hh, oz, dx, dy, dz, r)
	var t_bot := _seg_sphere(ox, oy + hh, oz, dx, dy, dz, r)
	return minf(t_top, t_bot)

## Public ray query for the view and the bot: first part along a ray. Returns true on a hit; see tr_actor, tr_part, tr_t.
func raycast(origin: Vector3, dir: Vector3, max_dist: float) -> bool:
	# the grid only covers a short segment well, so walk it in arena-sized pieces
	var d := dir * max_dist
	tr_actor = -1; tr_part = -1; tr_t = 2.0
	stamp += 1
	for i in MAX_MACHINES:
		var m := machines[i]
		if m.alive:
			_trace_actor(m, origin, d, 0.0, -1)
	return tr_actor >= 0

# ---------------------------------------------------------------- flow field

func _flow_setup() -> void:
	f_w = int(ceilf(arena.max_x - arena.min_x))
	f_h = int(ceilf(arena.max_z - arena.min_z))
	var n := f_w * f_h
	f_block.resize(n); f_dist.resize(n); f_work.resize(n); f_queue.resize(n)
	f_dist.fill(BIG)
	var inflate := 1.0
	for z in f_h:
		for x in f_w:
			var cx := arena.min_x + float(x) + 0.5
			var cz := arena.min_z + float(z) + 0.5
			var blocked := 0
			if x == 0 or z == 0 or x == f_w - 1 or z == f_h - 1:
				blocked = 1
			for i in arena.n_boxes:
				if absf(cx - arena.bx[i]) < arena.bhx[i] + inflate and absf(cz - arena.bz[i]) < arena.bhz[i] + inflate:
					blocked = 1
			f_block[z * f_w + x] = blocked

func _flow_cell(p: Vector3) -> int:
	var x := clampi(int(p.x - arena.min_x), 0, f_w - 1)
	var z := clampi(int(p.z - arena.min_z), 0, f_h - 1)
	return z * f_w + x

func _flow_step() -> void:
	if not f_running:
		var goal := _flow_cell(player.pos)
		if goal == f_goal and f_ready:
			return
		f_work.fill(BIG)
		f_work[goal] = 0
		f_queue[0] = goal
		f_head = 0
		f_tail = 1
		f_goal = goal
		f_running = true
	var budget := FLOW_BUDGET
	while budget > 0 and f_head < f_tail:
		budget -= 1
		var c := f_queue[f_head]
		f_head += 1
		var dn := f_work[c] + 1
		var x := c % f_w
		if x > 0 and f_block[c - 1] == 0 and f_work[c - 1] == BIG:
			f_work[c - 1] = dn; f_queue[f_tail] = c - 1; f_tail += 1
		if x < f_w - 1 and f_block[c + 1] == 0 and f_work[c + 1] == BIG:
			f_work[c + 1] = dn; f_queue[f_tail] = c + 1; f_tail += 1
		if c >= f_w and f_block[c - f_w] == 0 and f_work[c - f_w] == BIG:
			f_work[c - f_w] = dn; f_queue[f_tail] = c - f_w; f_tail += 1
		if c < f_w * (f_h - 1) and f_block[c + f_w] == 0 and f_work[c + f_w] == BIG:
			f_work[c + f_w] = dn; f_queue[f_tail] = c + f_w; f_tail += 1
	if f_head >= f_tail:
		var tmp := f_dist
		f_dist = f_work
		f_work = tmp
		f_running = false
		f_ready = true

func _flow_dir(p: Vector3) -> Vector3:
	var x := clampi(int(p.x - arena.min_x), 0, f_w - 1)
	var z := clampi(int(p.z - arena.min_z), 0, f_h - 1)
	var best := f_dist[z * f_w + x]
	var bx := 0
	var bz := 0
	var dz := -1
	while dz <= 1:
		var dx := -1
		while dx <= 1:
			var nx := x + dx
			var nz := z + dz
			if (dx != 0 or dz != 0) and nx >= 0 and nz >= 0 and nx < f_w and nz < f_h:
				var v := f_dist[nz * f_w + nx]
				# a diagonal step may not cut a blocked corner
				if dx != 0 and dz != 0 and (f_block[z * f_w + nx] != 0 or f_block[nz * f_w + x] != 0):
					v = BIG
				if v < best:
					best = v; bx = dx; bz = dz
			dx += 1
		dz += 1
	if bx == 0 and bz == 0:
		return Vector3.ZERO
	return Vector3(arena.min_x + float(x + bx) + 0.5 - p.x, 0.0, arena.min_z + float(z + bz) + 0.5 - p.z)

# ---------------------------------------------------------------- hashing (tests and replays only; allocates)

func state_bytes() -> PackedByteArray:
	var b := StreamPeerBuffer.new()
	b.put_32(tick); b.put_32(sim_tick); b.put_32(hitstop); b.put_32(hs_gap); b.put_32(outcome); b.put_u32(rng.s)
	var p := player
	b.put_float(p.pos.x); b.put_float(p.pos.z); b.put_float(p.vel.x); b.put_float(p.vel.z); b.put_double(p.yaw)
	b.put_32(p.state); b.put_32(p.state_t); b.put_float(p_hp); b.put_32(p_invuln); b.put_32(p_dodge_cd)
	b.put_32(p_weapon); b.put_32(p_wstate); b.put_32(p_wt); b.put_float(p_bloom)
	for i in 3:
		b.put_float(p_heat[i]); b.put_32(p_cool_wait[i])
	b.put_float(p_aim_dir.x); b.put_float(p_aim_dir.y); b.put_float(p_aim_dir.z)
	b.put_32(tokens_used); b.put_32(n_alive); b.put_32(enc_wave)
	for i in MAX_MACHINES:
		var a := machines[i]
		if not a.used:
			continue
		b.put_32(i); b.put_32(1 if a.alive else 0)
		b.put_float(a.pos.x); b.put_float(a.pos.z); b.put_float(a.vel.x); b.put_float(a.vel.z); b.put_double(a.yaw)
		b.put_32(a.state); b.put_32(a.state_t); b.put_32(a.action); b.put_float(a.poise); b.put_32(a.fuse)
		b.put_32(a.legs_lost); b.put_32(a.blind_t); b.put_32(a.slow_t)
		for k in a.def.n_parts:
			b.put_float(a.part_hp[k]); b.put_8(a.part_on[k]); b.put_float(a.part_shock[k])
	for s in pr_high:
		if pr_on[s] != 0:
			b.put_32(s); b.put_float(pr_pos[s].x); b.put_float(pr_pos[s].y); b.put_float(pr_pos[s].z); b.put_32(pr_life[s])
	return b.data_array

func state_hash() -> String:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(state_bytes())
	return h.finish().hex_encode()
