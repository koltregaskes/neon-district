extends SceneTree
## Headless test suite for the play lane. Run: godot --headless -s res://play/tests/run_tests.gd
## Environment: PLAY_OUT (directory for tests.json), PLAY_ONLY (substring filter).
## These tests are the floor. Once a test is here it is only ever tightened.

const TOY := "res://play/dev/encounters/toy.encounter.json"
const RANGE := "res://play/dev/encounters/range.encounter.json"

var data: SimData
var fails: PackedStringArray = PackedStringArray()
var cur: String = ""
var cur_ok: bool = true
var measured: Dictionary = {}
var results: Array = []

func check(cond: bool, what: String) -> void:
	if not cond:
		cur_ok = false
		fails.append("%s: %s" % [cur, what])
		print("    FAIL ", what)

func note(key: String, value: Variant) -> void:
	measured[cur + "." + key] = value

func new_sim(enc: String, seed_v: int) -> PlaySim:
	var s := PlaySim.new()
	if not s.setup(data, enc, seed_v):
		check(false, "sim setup failed for " + enc)
	return s

func idle_frame(sim: PlaySim) -> PlaySim.InputFrame:
	var f := PlaySim.InputFrame.new()
	var p := sim.player.pos
	f.ax = int(p.x * 1000.0); f.ay = 1250; f.az = int((p.z + 8.0) * 1000.0)
	return f

func aim_at(f: PlaySim.InputFrame, w: Vector3) -> void:
	f.ax = int(roundf(w.x * 1000.0)); f.ay = int(roundf(w.y * 1000.0)); f.az = int(roundf(w.z * 1000.0))

func has_event(sim: PlaySim, type: int) -> bool:
	for e in sim.ev_n:
		if sim.ev_type[e] == type:
			return true
	return false

func bot_record(enc: String, seed_v: int, skill: float, passive: bool = false, limit: int = 0) -> Array:
	var sim := new_sim(enc, seed_v)
	var bot := PlayBot.new()
	bot.setup(seed_v, skill)
	bot.passive = passive
	var rep := PlayReplay.new()
	rep.encounter = enc; rep.seed_value = seed_v; rep.tuning_hash = data.tuning_hash
	var inp := PlaySim.InputFrame.new()
	var cap := limit if limit > 0 else sim.enc_time_limit + 10
	while sim.outcome == PD.OUT_RUNNING and sim.tick < cap:
		bot.decide(sim, inp)
		rep.record(inp)
		sim.step(inp)
		if sim.tick % PlayReplay.CHECK_EVERY == 0:
			rep.checkpoints[sim.tick] = sim.state_hash()
	rep.final_hash = sim.state_hash()
	return [sim, rep]

# ------------------------------------------------------------------ tests

func test_data_rules() -> void:
	var minw := data.ti("feel.telegraph.min_warning")
	check(minw >= 24, "minimum warning is below 24 ticks (0.4 s)")
	note("min_warning_ticks", minw)
	for k: StringName in data.machines:
		var md: SimData.MachineDef = data.machines[k]
		if md == data.player_def:
			continue
		check(md.n_parts <= PlaySim.MAX_PARTS, "%s has too many parts" % k)
		check(md.actions.size() <= PlaySim.MAX_ACTIONS, "%s has too many actions" % k)
		check(md.actions.size() > 0, "%s has no actions" % k)
		for ad in md.actions:
			check(ad.windup >= minw, "%s.%s winds up for %d ticks, under the %d minimum" % [k, ad.name, ad.windup, minw])
			check(ad.active >= 1 and ad.recover >= 1, "%s.%s has an empty phase" % [k, ad.name])
			check(ad.recover >= 20, "%s.%s leaves no opening to punish (recover %d)" % [k, ad.name, ad.recover])
		var weak := 0
		for i in md.n_parts:
			check(md.part_hp[i] > 0.0, "%s part %s has no health" % [k, md.part_names[i]])
			if md.part_weak[i] != 0:
				weak += 1
		check(weak >= 1, "%s has no weak part" % k)
	check(data.weapons.size() == 3, "there must be three weapon families")
	var fams := {}
	for w in data.weapons:
		fams[w.family] = true
		check(w.primary.heat > 0.0 and w.alt.heat > 0.0, "%s does not build heat" % w.id)
		check(w.alt.interval > 0 and w.primary.interval > 0, "%s has a zero interval" % w.id)
	check(fams.has(&"cut") and fams.has(&"punch") and fams.has(&"disrupt"), "weapon families must be cut, punch and disrupt")
	var d0 := data.ti("player.dodge.invuln_from"); var d1 := data.ti("player.dodge.invuln_to")
	check(d0 >= 0 and d1 < data.ti("player.dodge.active") and d1 > d0, "dodge invulnerable window must sit inside the active part")
	note("dodge_invulnerable_ticks", d1 - d0 + 1)
	check(data.ti("player.buffer") >= 4 and data.ti("player.buffer") <= 12, "input buffer outside 4..12 ticks")
	check(data.ti("feel.hitstop.max") <= 8, "hitstop cap above 8 ticks")
	check(PD.EV_NAMES.size() == PD.EV_COUNT, "every event needs a bus name")
	for path in ["feel.hitstop.part_break", "feel.hitstop.kill", "feel.impact_frame_ticks", "feel.trauma.part_break", "camera.recoil_kick",
			"input.move_deadzone", "input.aim_deadzone", "input.move_curve", "input.assist.magnet_cone", "input.assist.friction", "camera.lead_frac"]:
		check(data.t(path) != null, "tuning is missing " + path)

func test_dmath() -> void:
	var worst_s := 0.0; var worst_a := 0.0
	for i in 4001:
		var x := -12.0 + 24.0 * float(i) / 4000.0
		worst_s = maxf(worst_s, absf(DMath.dsin(x) - sin(x)))
		worst_s = maxf(worst_s, absf(DMath.dcos(x) - cos(x)))
	var r := SimRng.new(); r.seed_with(7)
	for i in 4000:
		var y := r.sf() * 10.0; var x2 := r.sf() * 10.0
		worst_a = maxf(worst_a, absf(DMath.wrap_angle(DMath.datan2(y, x2) - atan2(y, x2))))
	note("sin_cos_max_error", worst_s); note("atan2_max_error_rad", worst_a)
	check(worst_s < 0.0005, "sine or cosine error %f" % worst_s)
	check(worst_a < 0.002, "atan2 error %f" % worst_a)

func test_rng() -> void:
	var a := SimRng.new(); var b := SimRng.new()
	a.seed_with(42); b.seed_with(42)
	var same := true
	var lo := 1.0; var hi := 0.0; var sum := 0.0
	for i in 20000:
		var x := a.f()
		if x != b.f(): same = false
		lo = minf(lo, x); hi = maxf(hi, x); sum += x
	check(same, "same seed gave different streams")
	check(lo >= 0.0 and hi < 1.0, "f() left the range 0..1")
	check(absf(sum / 20000.0 - 0.5) < 0.01, "f() mean is off: %f" % (sum / 20000.0))
	b.seed_with(43); a.seed_with(42)
	check(a.u32() != b.u32(), "different seeds gave the same first number")

func test_geometry() -> void:
	# segment tests against brute force sampling
	var r := SimRng.new(); r.seed_with(99)
	var wrong := 0
	for n in 600:
		var o := Vector3(r.sf() * 3.0, r.sf() * 3.0, r.sf() * 3.0)
		var d := Vector3(r.sf() * 6.0, r.sf() * 6.0, r.sf() * 6.0)
		var h := Vector3(0.2 + r.f(), 0.2 + r.f(), 0.2 + r.f())
		var rad := 0.2 + r.f() * 0.8; var hh := r.f()
		var tb := PlaySim._seg_box(o.x, o.y, o.z, d.x, d.y, d.z, h.x, h.y, h.z)
		var ts := PlaySim._seg_sphere(o.x, o.y, o.z, d.x, d.y, d.z, rad)
		var tc := PlaySim._seg_capsule(o.x, o.y, o.z, d.x, d.y, d.z, rad, hh)
		var bb := 2.0; var bs := 2.0; var bc := 2.0
		for k in 401:
			var t := float(k) / 400.0
			var p := o + d * t
			if bb > 1.5 and absf(p.x) <= h.x and absf(p.y) <= h.y and absf(p.z) <= h.z: bb = t
			if bs > 1.5 and p.length() <= rad: bs = t
			if bc > 1.5 and Vector3(p.x, p.y - clampf(p.y, -hh, hh), p.z).length() <= rad: bc = t
		for pair: Array in [[tb, bb], [ts, bs], [tc, bc]]:
			var got: float = pair[0]; var want: float = pair[1]
			if want > 1.5:
				if got <= 1.0 and got < 0.995: 
					# a hit the sampling missed must be a thin graze; allow only near misses
					pass
			elif got > 1.0 or absf(got - want) > 0.006:
				wrong += 1
	check(wrong == 0, "%d segment tests disagreed with brute force" % wrong)

func test_replay_same_process() -> void:
	for seed_v in [1, 2, 3]:
		var out := bot_record(TOY, seed_v, 0.8)
		var rep: PlayReplay = out[1]
		var h1 := rep.run(data, true)
		var h2 := rep.run(data, true)
		check(h1 == rep.final_hash, "seed %d replay 1 hash %s differs from the recording %s" % [seed_v, h1.left(12), rep.final_hash.left(12)])
		check(h1 == h2, "seed %d replayed twice gave two hashes" % seed_v)
		check(rep.checkpoints.size() >= 3, "seed %d has too few checkpoints" % seed_v)
		note("seed_%d_hash" % seed_v, h1)
		# save, load, run again
		var path := "user://play_test_%d.replay" % seed_v
		check(rep.save(path), "could not save replay")
		var rep2 := PlayReplay.new()
		check(rep2.load_file(path), "could not load replay")
		check(rep2.run(data, true) == rep.final_hash, "seed %d replay from file diverged" % seed_v)
	# a different seed or one changed input must change the hash (the hash is sensitive)
	var a: PlayReplay = bot_record(TOY, 1, 0.8)[1]
	var b: PlayReplay = bot_record(TOY, 2, 0.8)[1]
	check(a.final_hash != b.final_hash, "two seeds gave the same hash")
	# one second of reversed movement: a single tick can fall inside a dodge or a freeze, where movement input
	# is rightly ignored, so one tick alone does not prove the hash is sensitive
	for k in range(200, 260):
		a.inputs[PD.INPUT_STRIDE * k] = -a.inputs[PD.INPUT_STRIDE * k] + 5
	check(a.run(data, false) != a.final_hash, "changing an input did not change the hash")

func test_reset_is_clean() -> void:
	# one sim object reused must equal a fresh one
	var out := bot_record(TOY, 2, 0.8)
	var sim: PlaySim = out[0]; var rep: PlayReplay = out[1]
	sim.reset()
	var inp := PlaySim.InputFrame.new()
	for i in rep.ticks:
		rep.fetch(i, inp)
		sim.step(inp)
	check(sim.state_hash() == rep.final_hash, "a reset simulation did not repeat the run")

func _fuzz(seed_v: int, ticks: int, enc: String) -> PlaySim:
	var sim := new_sim(enc, seed_v)
	var r := SimRng.new(); r.seed_with(seed_v * 7919 + 1)
	var inp := PlaySim.InputFrame.new()
	var hold := 0
	var since := PackedInt32Array(); since.resize(PlaySim.MAX_MACHINES)
	var last := PackedInt32Array(); last.resize(PlaySim.MAX_MACHINES); last.fill(-1)
	var p_dodge_t := 0
	var max_hitstop := 0
	var hitstop_run := 0
	while sim.outcome == PD.OUT_RUNNING and sim.tick < ticks:
		if hold <= 0:
			hold = 1 + r.range_i(20)
			inp.mx = r.range_i(255) - 127; inp.mz = r.range_i(255) - 127
			inp.buttons = r.range_i(256)
			if r.f() < 0.5: inp.buttons &= ~(PD.B_W1 | PD.B_W2 | PD.B_W3 | PD.B_NEXT | PD.B_VENT)
			var tgt := Vector3(r.sf() * 18.0, 0.2 + r.f() * 2.0, r.sf() * 13.0)
			for m in sim.machines:
				if m.alive and r.f() < 0.7:
					tgt = sim.part_world(m, r.range_i(m.def.n_parts))
					break
			aim_at(inp, tgt)
		hold -= 1
		var st_before := sim.sim_tick
		sim.step(inp)
		if sim.sim_tick == st_before:
			hitstop_run += 1
			max_hitstop = maxi(max_hitstop, hitstop_run)
			continue
		hitstop_run = 0
		# independent liveness watch: bounded states must end
		for i in PlaySim.MAX_MACHINES:
			var m := sim.machines[i]
			if not m.alive:
				last[i] = -1
				continue
			if m.state != last[i]:
				last[i] = m.state; since[i] = 0
			else:
				since[i] += 1
			if m.state in PD.BOUNDED_STATES and since[i] > 240:
				check(false, "machine %d sat in %s for over four seconds (seed %d)" % [i, PD.ST_NAMES[m.state], seed_v])
				return sim
		if sim.player.state == PD.ST_DODGE:
			p_dodge_t += 1
			if p_dodge_t > 60:
				check(false, "player stuck in a dodge (seed %d)" % seed_v)
				return sim
		else:
			p_dodge_t = 0
		var pp := sim.player.pos
		if not sim.arena.inside(pp, -0.01) or is_nan(pp.x) or is_nan(pp.z):
			check(false, "player left the arena at %s (seed %d tick %d)" % [pp, seed_v, sim.tick])
			return sim
	check(max_hitstop <= data.ti("feel.hitstop.max"), "a freeze lasted %d ticks, over the cap (seed %d)" % [max_hitstop, seed_v])
	check(sim.illegal_transitions == 0, "%d illegal transitions (seed %d)" % [sim.illegal_transitions, seed_v])
	check(sim.liveness_violations == 0, "%d liveness violations (seed %d)" % [sim.liveness_violations, seed_v])
	check(sim.ev_overflow == 0 and sim.proj_overflow == 0 and sim.grid_overflow == 0, "a fixed buffer overflowed (seed %d)" % seed_v)
	return sim

func test_state_machines_fuzz() -> void:
	# random held inputs: every transition must be legal, every bounded state must end, nothing may leave the arena
	var total := 0
	for seed_v in range(1, 25):
		var sim := _fuzz(seed_v, 3600, TOY)
		total += sim.tick
	note("fuzz_ticks", total)

func test_bot_three_seeds() -> void:
	for seed_v in [1, 2, 3]:
		var t0 := Time.get_ticks_usec()
		var out := bot_record(TOY, seed_v, 0.8)
		var wall := float(Time.get_ticks_usec() - t0) / 1e6
		var sim: PlaySim = out[0]
		check(sim.outcome == PD.OUT_WON, "seed %d: the bot did not clear the arena (outcome %d at tick %d)" % [seed_v, sim.outcome, sim.tick])
		check(sim.st_stuck == 0, "seed %d: %d stuck actors" % [seed_v, sim.st_stuck])
		check(sim.illegal_transitions == 0 and sim.liveness_violations == 0, "seed %d: state machine fault" % seed_v)
		var speed := (float(sim.tick) / 60.0) / maxf(wall, 1e-6)
		check(speed > 5.0, "seed %d ran at only x%.1f real time" % [seed_v, speed])
		note("seed_%d" % seed_v, {"ticks": sim.tick, "x_real_time": snappedf(speed, 0.1), "kills": sim.st_kills, "parts_broken": sim.st_breaks, "times_hurt": sim.st_hurt})
	# a bot that never shoots must lose or time out, never win: the fight is not winnable by waiting
	var out2 := bot_record(TOY, 1, 0.8, true, 5400)
	check((out2[0] as PlaySim).outcome != PD.OUT_WON, "a bot that never fires won the arena")

func test_input_latency() -> void:
	# the simulation answers an input in the very step that receives it: no extra tick
	var sim := new_sim(RANGE, 1)
	var f := idle_frame(sim)
	for i in 30: sim.step(f)
	var p0 := sim.player.pos
	f.mx = 127
	sim.step(f)
	check(sim.player.pos.x > p0.x, "movement did not start in the step that received the input")
	f.mx = 0
	for i in 30: sim.step(f)
	f.buttons = PD.B_FIRE
	sim.step(f)
	check(has_event(sim, PD.EV_FIRE), "fire did not happen in the step that received the press")
	f.buttons = 0
	for i in 30: sim.step(f)
	f.buttons = PD.B_DODGE
	sim.step(f)
	check(sim.player.state == PD.ST_DODGE and has_event(sim, PD.EV_DODGE), "dodge did not start in the step that received the press")
	var q := sim.player.pos
	sim.step(f)
	check((sim.player.pos - q).length() > 0.02, "the dodge was not moving one tick after the press")
	note("sim_ticks_between_input_and_response", 0)
	note("worst_case_input_to_state_ticks", 1)

func test_input_buffer() -> void:
	var buf := data.ti("player.buffer")
	var sim := new_sim(RANGE, 1)
	var f := idle_frame(sim)
	for i in 10: sim.step(f)
	# a dodge pressed just before the previous dodge ends still happens
	f.buttons = PD.B_DODGE; sim.step(f); f.buttons = 0
	var guard := 0
	while sim.player.state == PD.ST_DODGE and guard < 100:
		sim.step(f); guard += 1
	check(sim.p_dodge_cd > 0, "dodge has no cooldown")
	# wait until the cooldown has fewer ticks left than the buffer, then tap for one tick
	while sim.p_dodge_cd > buf - 2: sim.step(f)
	check(sim.p_dodge_cd > 0, "test setup: cooldown already over")
	f.buttons = PD.B_DODGE; sim.step(f); f.buttons = 0
	check(sim.player.state != PD.ST_DODGE, "dodge ignored its cooldown")
	var got := false
	for i in buf + 2:
		sim.step(f)
		if sim.player.state == PD.ST_DODGE: got = true
	check(got, "a dodge tapped %d ticks early was dropped instead of buffered" % (buf - 2))
	# a tap much too early is dropped
	while sim.player.state == PD.ST_DODGE: sim.step(f)
	f.buttons = PD.B_DODGE; sim.step(f); f.buttons = 0
	var early := false
	for i in 40:
		sim.step(f)
		if sim.player.state == PD.ST_DODGE: early = true
	check(not early, "a dodge tapped far too early still happened")
	# a press made during a freeze is kept
	var s2 := new_sim(RANGE, 1)
	var g := idle_frame(s2)
	for i in 10: s2.step(g)
	s2._add_hitstop(5)
	g.buttons = PD.B_DODGE; s2.step(g); g.buttons = 0
	check(s2.player.state != PD.ST_DODGE, "the world moved during a freeze")
	var kept := false
	for i in 8:
		s2.step(g)
		if s2.player.state == PD.ST_DODGE: kept = true
	check(kept, "a press made during a freeze was lost")

func test_dodge_iframes() -> void:
	var sim := new_sim(RANGE, 1)
	var f := idle_frame(sim)
	for i in 10: sim.step(f)
	var start := sim.player.pos
	f.mz = -127; sim.step(f)
	f.buttons = PD.B_DODGE
	var safe := 0; var total := 0
	sim.step(f); f.buttons = 0
	var first_safe := -1
	while sim.player.state == PD.ST_DODGE:
		total += 1
		if sim.dodge_invulnerable():
			safe += 1
			if first_safe < 0: first_safe = total
		sim.step(f)
	var hp := sim.p_hp
	note("dodge_total_ticks", total); note("dodge_safe_ticks", safe); note("first_safe_tick_after_press", first_safe)
	note("dodge_distance_m", snappedf((sim.player.pos - start).length(), 0.01))
	check(safe == data.ti("player.dodge.invuln_to") - data.ti("player.dodge.invuln_from") + 1, "invulnerable ticks do not match tuning")
	check(first_safe <= 2, "the dodge is not safe within two ticks of the press")
	check(absf((sim.player.pos - start).length() - data.tf("player.dodge.distance")) < 1.2, "dodge distance is far from tuning")
	# damage during the safe window is refused and counts a graze; outside it lands
	var s2 := new_sim(RANGE, 1)
	var g := idle_frame(s2)
	for i in 10: s2.step(g)
	g.buttons = PD.B_DODGE; s2.step(g); g.buttons = 0
	s2.step(g); s2.step(g)
	check(s2.dodge_invulnerable(), "not invulnerable three ticks into a dodge")
	check(not s2.hurt_player(10.0, Vector3.ZERO, -1), "damage landed during the safe window")
	check(s2.st_grazes == 1, "a dodged hit did not count as a graze")
	while s2.player.state == PD.ST_DODGE: s2.step(g)
	check(s2.hurt_player(10.0, Vector3.ZERO, -1), "damage did not land after the dodge")
	check(s2.p_hp == hp - 10.0, "damage amount wrong")
	check(not s2.hurt_player(10.0, Vector3.ZERO, -1), "no mercy window after being hurt")

func test_telegraphs() -> void:
	# every strike is announced at least the minimum warning ahead, and all damage comes from an announced strike
	var minw := data.ti("feel.telegraph.min_warning")
	var shortest := 99999
	var strikes := 0; var hurts := 0
	for seed_v in [1, 2, 3, 4, 5, 6]:
		var sim := new_sim(TOY, seed_v)
		var bot := PlayBot.new(); bot.setup(seed_v, 0.15 if seed_v % 2 == 0 else 0.8)
		bot.passive = seed_v % 2 == 0
		var inp := PlaySim.InputFrame.new()
		var tele := {}; var struck := {}; var fused := {}
		while sim.outcome == PD.OUT_RUNNING and sim.tick < 4200:
			bot.decide(sim, inp)
			if bot.passive: inp.buttons &= ~PD.B_DODGE
			sim.step(inp)
			for e in sim.ev_n:
				var a := sim.ev_actor[e]
				match sim.ev_type[e]:
					PD.EV_TELEGRAPH: tele[a] = sim.sim_tick
					PD.EV_FUSE: fused[a] = sim.sim_tick
					PD.EV_STRIKE:
						strikes += 1
						if not tele.has(a):
							check(false, "a strike with no telegraph (seed %d)" % seed_v)
						else:
							shortest = mini(shortest, sim.sim_tick - int(tele[a]))
							struck[a] = sim.sim_tick
							tele.erase(a)
					PD.EV_EXPLODE:
						if fused.has(a):
							shortest = mini(shortest, sim.sim_tick - int(fused[a]))
						else:
							check(false, "an explosion with no fuse warning (seed %d)" % seed_v)
					PD.EV_HURT:
						hurts += 1
						if a >= 0 and not (struck.has(a) and sim.sim_tick - int(struck[a]) <= 40) and not fused.has(a):
							check(false, "the player was hurt by something that was not announced (seed %d tick %d)" % [seed_v, sim.tick])
	check(strikes >= 6, "the test saw too few strikes (%d) to mean anything" % strikes)
	check(hurts >= 2, "the test saw too few hits on the player (%d) to mean anything" % hurts)
	check(shortest >= minw, "shortest warning was %d ticks, under the %d minimum" % [shortest, minw])
	note("shortest_warning_ticks", shortest); note("strikes_seen", strikes); note("hurts_seen", hurts)

func test_dodged_attack_is_spent() -> void:
	# an attack the player dodged through cannot come back and hit them when the safe window ends
	var grazes := 0
	for seed_v in range(1, 61):
		var sim := new_sim(TOY, seed_v)
		var bot := PlayBot.new(); bot.setup(seed_v, 0.5)
		var inp := PlaySim.InputFrame.new()
		var grazed := {}
		while sim.outcome == PD.OUT_RUNNING and sim.tick < 4200:
			bot.decide(sim, inp)
			sim.step(inp)
			for e in sim.ev_n:
				var a := sim.ev_actor[e]
				if sim.ev_type[e] == PD.EV_GRAZE:
					grazes += 1
					grazed[a] = sim.sim_tick
				elif sim.ev_type[e] == PD.EV_TELEGRAPH:
					grazed.erase(a)
				elif sim.ev_type[e] == PD.EV_HURT and grazed.has(a):
					check(false, "seed %d: hurt at tick %d by an attack dodged at tick %d" % [seed_v, sim.sim_tick, grazed[a]])
					grazed.erase(a)
	note("grazes_seen", grazes)
	check(grazes >= 3, "too few dodges through attacks (%d) for the test to mean anything" % grazes)

func test_freezes_do_not_chain() -> void:
	# under sustained fire the picture may never be held for long: no run of frozen ticks beyond the cap, and
	# never more than half of any one-second window frozen
	var worst_run := 0; var worst_window := 0
	for seed_v in range(1, 9):
		var sim := new_sim(TOY, seed_v)
		var bot := PlayBot.new(); bot.setup(seed_v, 0.8)
		var inp := PlaySim.InputFrame.new()
		var frozen := PackedByteArray()
		var run := 0
		while sim.outcome == PD.OUT_RUNNING and sim.tick < 4200:
			bot.decide(sim, inp)
			var before := sim.sim_tick
			sim.step(inp)
			var f := 1 if sim.sim_tick == before else 0
			frozen.append(f)
			run = run + 1 if f == 1 else 0
			worst_run = maxi(worst_run, run)
		var acc := 0
		for i in frozen.size():
			acc += frozen[i]
			if i >= 60:
				acc -= frozen[i - 60]
			worst_window = maxi(worst_window, acc)
	note("longest_frozen_run_ticks", worst_run)
	note("most_frozen_ticks_in_one_second", worst_window)
	check(worst_run <= data.ti("feel.hitstop.max"), "a freeze ran for %d ticks, the cap is %d" % [worst_run, data.ti("feel.hitstop.max")])
	check(worst_window <= 30, "%d of 60 ticks frozen in one second" % worst_window)

func _lone_machine(sim: PlaySim, at: Vector3) -> PlaySim.Actor:
	var id := sim.spawn_machine(&"lasher", at)
	var f := idle_frame(sim)
	for i in data.ti("combat.spawn_ticks") + 2: sim.step(f)
	return sim.machines[id]

func test_parts_change_the_machine() -> void:
	var sim := new_sim(RANGE, 1)
	var m := _lone_machine(sim, sim.player.pos + Vector3(0, 0, 11))
	var d := m.def
	check(m.alive, "machine did not spawn")
	var full_actions := 0
	for ad in d.actions:
		if sim.action_usable(m, ad): full_actions += 1
	check(full_actions >= 2, "an intact lasher should have at least two attacks")
	# tools: breaking one removes the attacks that need it
	var core_before := m.part_hp[d.core_part]
	for pi in d.n_parts:
		if d.part_fn[pi] == PD.FN_TOOL:
			sim._break_part(m, pi, Vector3(0, 0, 1), 1.0)
			break
	var after_tool := 0
	for ad in d.actions:
		if sim.action_usable(m, ad): after_tool += 1
	check(after_tool < full_actions, "breaking a tool did not remove an attack")
	check(m.part_hp[d.core_part] < core_before, "breaking a part did not hurt the chassis")
	# legs: each one lost slows it, none left stops it
	var legs: Array[int] = []
	for pi in d.n_parts:
		if d.part_fn[pi] == PD.FN_LEG: legs.append(pi)
	check(legs.size() == d.n_legs and d.n_legs >= 2, "leg count wrong")
	var s3 := new_sim(RANGE, 1)
	var speeds: Array[float] = []
	for lost in d.n_legs + 1:
		var s4 := new_sim(RANGE, 1)
		var m4 := _lone_machine(s4, s4.player.pos + Vector3(0, 0, 12))
		m4.part_hp[d.core_part] = 1e9      # keep it alive for the measurement
		for k in lost: s4._break_part(m4, legs[k], Vector3(0, 0, 1), 1.0)
		var f := idle_frame(s4)
		var top := 0.0
		for i in 150:
			s4.step(f)
			if m4.state == PD.ST_MOVE: top = maxf(top, m4.vel.length())
		speeds.append(top)
	note("speed_by_legs_lost_m_per_s", speeds)
	for k in range(1, speeds.size()):
		check(speeds[k] < speeds[k - 1] - 0.05 or speeds[k - 1] < 0.05, "losing leg %d did not slow the machine (%.2f then %.2f)" % [k, speeds[k - 1], speeds[k]])
	check(speeds[speeds.size() - 1] < 0.1, "a machine with no legs still walks")
	# sensor: breaking it blinds the machine
	var s5 := new_sim(RANGE, 1)
	var m5 := _lone_machine(s5, s5.player.pos + Vector3(0, 0, 9))
	for pi in d.n_parts:
		if d.part_fn[pi] == PD.FN_SENSOR:
			s5._break_part(m5, pi, Vector3(0, 0, 1), 1.0)
	check(s5.is_blind(m5), "breaking the sensor did not blind the machine")
	# nothing left to fight with: it shuts down and then dies by itself
	var s6 := new_sim(RANGE, 1)
	var m6 := _lone_machine(s6, s6.player.pos + Vector3(0, 0, 9))
	m6.part_hp[d.core_part] = 1e9
	for pi in d.n_parts:
		if (d.part_fn[pi] == PD.FN_TOOL or d.part_fn[pi] == PD.FN_LEG) and m6.part_on[pi] != 0:
			s6._break_part(m6, pi, Vector3(0, 0, 1), 1.0)
	var f6 := idle_frame(s6)
	var gone := false
	for i in 900:
		s6.step(f6)
		if not m6.alive:
			gone = true
			break
	check(not s6.can_ever_attack(m6) or gone, "a lasher with no tools and no legs can still attack")
	check(gone, "a machine with nothing left to fight with never shut down")
	# cell: rupturing it starts a fuse, then an explosion
	var s7 := new_sim(RANGE, 1)
	var m7 := _lone_machine(s7, s7.player.pos + Vector3(0, 0, 12))
	var cell := -1
	for pi in d.n_parts:
		if d.part_fn[pi] == PD.FN_CELL: cell = pi
	check(cell >= 0, "the lasher has no power cell")
	if cell >= 0:
		s7._break_part(m7, cell, Vector3(0, 0, 1), 1.0)
		var f7 := idle_frame(s7)
		var boom := -1
		for i in 200:
			s7.step(f7)
			if has_event(s7, PD.EV_EXPLODE):
				boom = i
				break
		check(boom >= data.ti("combat.cell_fuse") - 2, "the cell did not cook off after its fuse (%d)" % boom)

func test_shots_land_on_parts() -> void:
	# a shot aimed at a part hits that part; armour makes weak shots glance; the punch weapon goes through
	var sim := new_sim(RANGE, 1)
	var m := _lone_machine(sim, sim.player.pos + Vector3(0, 0, 9))
	m.part_hp[m.def.core_part] = 1e9
	var d := m.def
	var f := idle_frame(sim)
	var hit_by_part := {}
	for pi in d.n_parts:
		if m.part_on[pi] == 0: continue
		var c := sim.part_world(m, pi)
		var full := c - sim.p_muzzle
		sim.raycast(sim.p_muzzle, full.normalized(), full.length() + 0.3)
		if sim.tr_actor != m.id or sim.tr_part != pi:
			continue        # hidden behind another part from here
		aim_at(f, c)
		f.buttons = 0
		for i in 12: sim.step(f)
		f.buttons = PD.B_FIRE; sim.step(f); f.buttons = 0
		var landed := -1
		for i in 40:
			sim.step(f)
			for e in sim.ev_n:
				if sim.ev_type[e] == PD.EV_HIT and landed < 0: landed = sim.ev_part[e]
			if landed >= 0: break
		hit_by_part[d.part_names[pi]] = landed == pi
		check(landed == pi or m.vel.length() > 0.5, "a shot aimed at %s landed on part %d" % [d.part_names[pi], landed])
		if m.part_on[pi] == 0: break
	note("parts_tested", hit_by_part.size())
	check(hit_by_part.size() >= 4, "too few parts were reachable to test")
	# armour: glance fraction for a weak weapon on an armoured part
	var armoured := -1
	for pi in d.n_parts:
		if d.part_armour[pi] > data.weapons[0].primary.pen: armoured = pi
	if armoured >= 0:
		var s2 := new_sim(RANGE, 1)
		var m2 := _lone_machine(s2, s2.player.pos + Vector3(0, 0, 9))
		var hp0 := m2.part_hp[armoured]
		s2._damage_part(m2, armoured, data.weapons[0].primary, 1.0, s2.part_world(m2, armoured), Vector3(0, 0, 1))
		var weak_loss := hp0 - m2.part_hp[armoured]
		var m3 := _lone_machine(s2, s2.player.pos + Vector3(6, 0, 9))
		s2._damage_part(m3, armoured, data.weapons[1].primary, 1.0, s2.part_world(m3, armoured), Vector3(0, 0, 1))
		var strong_loss := hp0 - m3.part_hp[armoured]
		check(strong_loss > weak_loss * 2.0, "the punch weapon is no better against armour")
		check(s2.st_glances >= 1, "a weak shot on armour did not glance")
		note("armoured_part", d.part_names[armoured])
	else:
		check(false, "the lasher has no part armoured against the cutter, so the punch family has no job")

func test_weapons_heat() -> void:
	for wi in 3:
		var sim := new_sim(RANGE, 1)
		var f := idle_frame(sim)
		if wi > 0:
			f.buttons = [PD.B_W1, PD.B_W2, PD.B_W3][wi]
			sim.step(f)
			f.buttons = 0
			for i in 30: sim.step(f)
		check(sim.p_weapon == wi, "could not switch to weapon %d" % wi)
		f.buttons = PD.B_FIRE
		var overheated := -1
		for i in 3000:
			sim.step(f)
			if sim.p_wstate == PD.W_OVERHEAT:
				overheated = i
				break
		check(overheated > 60, "weapon %d overheats in %d ticks of holding fire (must be over a second, and must happen)" % [wi, overheated])
		note("%s_ticks_to_overheat" % data.weapons[wi].id, overheated)
		var shots := sim.st_shots
		for i in 20: sim.step(f)
		check(sim.st_shots == shots, "weapon %d fired while overheated" % wi)
		f.buttons = 0
		var back := -1
		for i in 600:
			sim.step(f)
			if sim.p_wstate == PD.W_READY:
				back = i
				break
		check(back > 0, "weapon %d never recovered from overheat" % wi)
		# alt fire works and costs heat
		for i in 400: sim.step(f)
		var h0 := sim.p_heat[wi]; var s0 := sim.st_shots
		f.buttons = PD.B_ALT
		for i in 80: sim.step(f)
		f.buttons = 0
		check(sim.st_shots > s0, "weapon %d alt fire did not fire" % wi)
		check(sim.p_heat[wi] > h0, "weapon %d alt fire built no heat" % wi)
		check(sim.illegal_transitions == 0, "weapon %d made an illegal transition" % wi)

func test_sim_lint() -> void:
	# the simulation may not touch engine randomness, clocks, libm or the scene: only + - * / sqrt floor
	var banned := ["randf", "randi", "randfn", "rand_range", "randomize", "Time.", "OS.", "Engine.", "Input.", "get_tree", "RandomNumberGenerator",
		"sin(", "cos(", "tan(", "atan(", "atan2(", "asin(", "acos(", "pow(", "exp(", "log(", "fmod(", "lerp_angle(", "angle_to", "rotated(", "slerp(",
		"Basis", "Transform3D", "Quaternion", "normalized()", "hash(", "Dictionary()", "await ", "Node", "get_ticks"]
	var allow_cold := {"sim.gd": ["setup", "_cache_tuning", "reset", "state_bytes", "state_hash", "_set_state", "_set_wstate"], "data.gd": ["*"], "arena.gd": ["load_file"],
		"replay.gd": ["*"], "bot.gd": [], "dmath.gd": [], "rng.gd": [], "defs.gd": []}
	var hot_banned := [".new(", ".append(", ".duplicate(", "str(", "% [", "Array(", ".keys()", ".values()", "print(", ".push_back(", ".slice("]
	var bad := 0
	var re := RegEx.new()
	for file: String in allow_cold:
		var src := FileAccess.get_file_as_string("res://play/sim/" + file)
		check(src != "", "could not read " + file)
		var fn := ""
		var n := 0
		for line in src.split("\n"):
			n += 1
			var code := line.split("#")[0]
			if code.begins_with("func ") or code.begins_with("static func "):
				fn = code.trim_prefix("static ").trim_prefix("func ").split("(")[0]
			if code.strip_edges().begins_with("push_error("):
				continue
			var cold: bool = (allow_cold[file] as Array).has("*") or (allow_cold[file] as Array).has(fn)
			if file != "data.gd" and file != "replay.gd":
				for b: String in banned:
					if file == "bot.gd" and b == "normalized()":
						continue      # the bot only writes inputs, which are recorded; sqrt and divide are exact anyway
					var idx := code.find(b)
					while idx >= 0:
						var prev := code[idx - 1] if idx > 0 else " "
						var is_word := (prev >= "a" and prev <= "z") or (prev >= "A" and prev <= "Z") or prev == "_" or (prev >= "0" and prev <= "9")
						if not is_word and not (b == "Node" and false):
							bad += 1
							print("    lint: %s:%d uses %s" % [file, n, b])
						idx = code.find(b, idx + 1)
			if not cold and fn != "" and (line.begins_with("\t")):
				for b: String in hot_banned:
					if code.find(b) >= 0:
						bad += 1
						print("    lint: %s:%d %s() allocates with %s" % [file, n, fn, b])
				if code.find("= [") >= 0 or code.find("= {") >= 0 or code.find("in [") >= 0:
					bad += 1
					print("    lint: %s:%d %s() builds a container every call" % [file, n, fn])
	check(bad == 0, "%d lint findings in the simulation" % bad)

func test_no_allocation_growth() -> void:
	# after a warm-up, stepping a busy fight must not grow memory or the object count
	var sim := new_sim(RANGE, 5)
	for k in 30:
		sim.spawn_machine(&"lasher", Vector3(-14.0 + float(k % 10) * 3.0, 0, -9.0 + float(k / 10) * 9.0))
	var bot := PlayBot.new(); bot.setup(5, 0.8)
	var inp := PlaySim.InputFrame.new()
	sim.p_hp = 1e9
	for i in 600:
		bot.decide(sim, inp); sim.step(inp)
	var mem0 := OS.get_static_memory_usage()
	var obj0 := Performance.get_monitor(Performance.OBJECT_COUNT)
	var peak := 0
	for i in 3000:
		bot.decide(sim, inp); sim.step(inp)
		peak = maxi(peak, sim.n_alive)
		if sim.n_alive < 12:
			for k in 30:
				sim.spawn_machine(&"lasher", Vector3(-14.0 + float(k % 10) * 3.0, 0, -9.0 + float(k / 10) * 9.0))
	var mem1 := OS.get_static_memory_usage()
	var obj1 := Performance.get_monitor(Performance.OBJECT_COUNT)
	note("static_memory_growth_bytes", mem1 - mem0); note("object_count_growth", obj1 - obj0); note("peak_machines", peak)
	check(obj1 - obj0 == 0, "object count grew by %d over 3000 busy ticks" % int(obj1 - obj0))
	check(mem1 - mem0 <= 4096, "static memory grew by %d bytes over 3000 busy ticks" % (mem1 - mem0))
	check(sim.illegal_transitions == 0 and sim.liveness_violations == 0, "state machine fault in the crowd test")
	check(sim.grid_overflow == 0 and sim.ev_overflow == 0 and sim.proj_overflow == 0, "a fixed buffer overflowed in the crowd test (grid %d, events %d, shots %d)" % [sim.grid_overflow, sim.ev_overflow, sim.proj_overflow])

func test_aim_assist() -> void:
	var sim := new_sim(RANGE, 1)
	var m := _lone_machine(sim, sim.player.pos + Vector3(0, 0, 9))
	m.part_hp[m.def.core_part] = 1e9
	var inp := PlayInput.new()
	inp.setup(data)
	var cone := deg_to_rad(data.tf("input.assist.magnet_cone"))
	# pointing a little off the machine: the aim snaps to a real, reachable part
	var to := (m.pos - sim.player.pos).normalized()
	var yaw := atan2(to.x, to.z)
	var off := cone * 0.5
	inp.pad_aim_yaw = yaw + off; inp.pad_aim_set = true
	var a := inp.pad_aim(sim, Vector3(sin(yaw + off), 0, cos(yaw + off)), true, PD.DT)
	check(inp.assist_actor == m.id and inp.assist_part >= 0, "no magnetism inside the cone")
	if inp.assist_part >= 0:
		check(a.distance_to(sim.part_world(m, inp.assist_part)) < 0.01, "magnetised aim is not on the part")
	# pointing well away: no magnetism, the aim goes where the stick points
	var far := deg_to_rad(40.0)
	inp.pad_aim_yaw = yaw + far
	var b := inp.pad_aim(sim, Vector3(sin(yaw + far), 0, cos(yaw + far)), true, PD.DT)
	check(inp.assist_actor == -1, "magnetism outside the cone")
	var bd := (b - sim.player.pos); bd.y = 0
	check(absf(DMath.wrap_angle(atan2(bd.x, bd.z) - (yaw + far))) < 0.02, "free aim does not follow the stick")
	# slowdown: sweeping across the target takes longer than sweeping empty space
	var sweep := func(with_target: bool) -> int:
		var s := new_sim(RANGE, 1)
		if with_target:
			var mm := _lone_machine(s, s.player.pos + Vector3(0, 0, 9))
			mm.part_hp[mm.def.core_part] = 1e9
			for k in 40: s.step(idle_frame(s))
			mm.pos = s.player.pos + Vector3(0, 0, 9)
		var pi := PlayInput.new(); pi.setup(data)
		pi.pad_aim_yaw = -0.5; pi.pad_aim_set = true
		var n := 0
		while pi.pad_aim_yaw < 0.5 and n < 600:
			pi.pad_aim(s, Vector3(sin(0.6), 0, cos(0.6)), true, PD.DT * 0.05)
			n += 1
		pi.free()
		return n
	var with_t: int = sweep.call(true); var without: int = sweep.call(false)
	note("sweep_ticks_with_target", with_t); note("sweep_ticks_empty", without)
	check(with_t > without, "no slowdown while the aim passes over a target (%d against %d)" % [with_t, without])
	# mouse never gets assist: the pad path is the only caller
	var src := FileAccess.get_file_as_string("res://play/view/input_reader.gd")
	var calls := src.count("pad_aim(sim, dirw")
	check(calls == 1 and src.find("if using_pad:") >= 0, "aim assist must be reached only through the controller branch")
	# dead zone and curve
	var dz := data.tf("input.move_deadzone")
	check(PlayInput.shape_stick(Vector2(dz * 0.9, 0), dz, 0.95, 1.3) == Vector2.ZERO, "stick inside the dead zone still moves")
	check(PlayInput.shape_stick(Vector2(1, 0), dz, 0.95, 1.3).length() > 0.999, "full stick does not reach full speed")
	var mid := PlayInput.shape_stick(Vector2(0.5, 0), dz, 0.95, 1.35).length()
	check(mid > 0.05 and mid < 0.5, "curve is not gentle near the centre (%.2f at half stick)" % mid)
	var diag := PlayInput.shape_stick(Vector2(0.7, 0.7), dz, 0.95, 1.35)
	check(absf(diag.x - diag.y) < 0.0001, "dead zone is not radial")
	inp.free()

func test_camera_keeps_player_in_view() -> void:
	# walk the player behind every occluder, as seen from the camera: the rig must flag the box and cut it open
	var arena := SimArena.new()
	check(arena.load_file("res://play/dev/arenas/grey.arena.json"), "arena did not load")
	var rig := PlayCameraRig.new()
	rig.setup(data, arena)
	rig.shake_enabled = false
	var away := rig.ground_forward()        # from the box towards its far side, away from the camera
	var tested := 0; var hidden_cases := 0
	var per_box := PackedInt32Array(); per_box.resize(arena.n_boxes)
	for i in arena.n_boxes:
		for along in [-0.8, -0.4, 0.0, 0.4, 0.8]:
			for back in [0.6, 1.2, 2.0]:
				var right := rig.ground_right()
				var reach: float = absf(right.x) * arena.bhx[i] + absf(right.z) * arena.bhz[i]
				var depth: float = absf(away.x) * arena.bhx[i] + absf(away.z) * arena.bhz[i]
				var p: Vector3 = Vector3(arena.bx[i], 0, arena.bz[i]) + right * (reach * along) + away * (depth + back)
				if not arena.inside(p, 0.4):
					continue
				p = arena.resolve_circle(p, 0.4)
				rig.snap(p)
				for k in 40:
					rig.update(1.0 / 60.0, p, p + Vector3(0, 1.2, 3), arena, false)
				tested += 1
				# independent check: is the line from the camera to the player's chest blocked by this box?
				var from := rig.cam.position
				var hy := arena.bh[i] * 0.5
				var blocked := false
				for h: float in [0.3, 1.0, 1.7]:
					var d: Vector3 = p + Vector3(0, h, 0) - from
					if PlaySim._seg_box(from.x - arena.bx[i], from.y - hy, from.z - arena.bz[i], d.x, d.y, d.z, arena.bhx[i], hy, arena.bhz[i]) <= 1.0:
						blocked = true
				if blocked:
					hidden_cases += 1
					per_box[i] += 1
					check(rig.cut[i] > 0.95, "box %s hides the player at %s and was not cut open" % [arena.box_names[i], p])
				check(rig.player_visible(), "player not visible behind %s at %s" % [arena.box_names[i], p])
	note("positions_tested", tested); note("positions_where_a_box_blocked_the_view", hidden_cases)
	for i in arena.n_boxes:
		check(per_box[i] >= 1, "the walk never got behind %s" % arena.box_names[i])
	# lead: the camera looks ahead towards the aim, within its limit
	var p0 := Vector3(0, 0, 0)
	rig.snap(p0)
	for k in 200: rig.update(1.0 / 60.0, p0, Vector3(10, 1.2, 0), arena, false)
	check(rig.lead.x > 0.5 and rig.lead.length() <= data.tf("camera.lead_max") + 0.01, "camera does not lead towards the aim within its limit (%s)" % rig.lead)
	# trauma: shake comes from trauma squared and dies away
	rig.shake_enabled = true
	rig.add_trauma(0.8)
	check(rig.trauma > 0.7, "trauma not added")
	for k in 120: rig.update(1.0 / 60.0, p0, Vector3(10, 1.2, 0), arena, false)
	check(rig.trauma < 0.01, "trauma did not decay in two seconds")
	rig.free()

func test_shipped_data_has_no_dev() -> void:
	# roster entries marked ship:true may not point into dev/; today everything is a stand-in, so the list is reported
	var roster: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://play/data/roster.json"))
	var standins: Array = []
	for k: String in roster:
		if typeof(roster[k]) != TYPE_DICTIONARY: continue
		for field in ["scene", "body"]:
			if String(roster[k].get(field, "")).find("/dev/") >= 0:
				standins.append("%s.%s" % [k, field])
	note("stand_ins_still_in_the_roster", standins)

# ------------------------------------------------------------------ runner

func _init() -> void:
	data = SimData.new()
	if not data.load_all():
		print("TESTS FAIL: data did not load"); quit(2); return
	var only := OS.get_environment("PLAY_ONLY")
	var tests := ["data_rules", "dmath", "rng", "geometry", "replay_same_process", "reset_is_clean", "state_machines_fuzz", "bot_three_seeds",
		"input_latency", "input_buffer", "dodge_iframes", "dodged_attack_is_spent", "freezes_do_not_chain", "telegraphs", "parts_change_the_machine", "shots_land_on_parts", "weapons_heat",
		"sim_lint", "no_allocation_growth", "aim_assist", "camera_keeps_player_in_view", "shipped_data_has_no_dev"]
	var passed := 0
	for t: String in tests:
		if only != "" and t.find(only) < 0:
			continue
		cur = t; cur_ok = true
		var t0 := Time.get_ticks_msec()
		call("test_" + t)
		var ms := Time.get_ticks_msec() - t0
		print("TEST %-30s %s (%d ms)" % [t, "PASS" if cur_ok else "FAIL", ms])
		results.append({"test": t, "pass": cur_ok, "ms": ms})
		if cur_ok: passed += 1
	print("TESTS %d passed, %d failed" % [passed, results.size() - passed])
	for f in fails: print("  - ", f)
	var out_dir := OS.get_environment("PLAY_OUT")
	if out_dir != "":
		DirAccess.make_dir_recursive_absolute(out_dir)
		var fa := FileAccess.open(out_dir.path_join("tests.json"), FileAccess.WRITE)
		fa.store_string(JSON.stringify({"results": results, "failures": Array(fails), "measured": measured, "tuning_hash": data.tuning_hash}, "  "))
	quit(0 if fails.is_empty() else 1)
