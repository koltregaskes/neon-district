extends SceneTree
## Simulation benchmark: the scripted worst case (36 machines, the bot firing every weapon, projectiles and
## events flowing) for PLAY_TICKS ticks. Writes average and 99th percentile tick time to PLAY_OUT/bench_sim.json.
## These are simulation numbers only. Frame times need a real graphics card and are measured elsewhere.

func _init() -> void:
	var ticks := int(OS.get_environment("PLAY_TICKS")) if OS.has_environment("PLAY_TICKS") else 3600
	var out_dir := OS.get_environment("PLAY_OUT")
	var data := SimData.new()
	if not data.load_all():
		print("BENCH FAIL: data"); quit(2); return
	var sim := PlaySim.new()
	if not sim.setup(data, "res://play/dev/encounters/crowd.encounter.json", 1):
		print("BENCH FAIL: setup"); quit(2); return
	var bot := PlayBot.new(); bot.setup(1, 0.8)
	var inp := PlaySim.InputFrame.new()
	var us := PackedInt32Array(); us.resize(ticks)
	var bot_us := PackedInt32Array(); bot_us.resize(ticks)
	var alive_sum := 0; var alive_max := 0; var proj_max := 0; var ev_max := 0
	for i in ticks:
		sim.p_hp = 100000.0        # the player never dies, so the crowd stays
		if sim.n_alive < 30 and sim.enc_done_spawning:
			# keep the floor full: put a fresh machine at a spawn point for each one lost
			var names := sim.arena.spawn_names
			sim.spawn_machine(&"lasher", sim.arena.spawns[names[i % names.size()]])
		if i % 240 == 0:
			bot.scripted_weapon = (i / 240) % 3
		var t0 := Time.get_ticks_usec()
		bot.decide(sim, inp)
		# worst case means the guns never stop: hold fire, and lean on the alternate fire half the time
		inp.buttons &= PD.B_DODGE | PD.B_W1 | PD.B_W2 | PD.B_W3
		if i % 100 < 70:
			inp.buttons |= PD.B_ALT if (i / 100) % 3 == 2 else PD.B_FIRE
		var t1 := Time.get_ticks_usec()
		sim.step(inp)
		var t2 := Time.get_ticks_usec()
		bot_us[i] = t1 - t0; us[i] = t2 - t1
		alive_sum += sim.n_alive; alive_max = maxi(alive_max, sim.n_alive)
		var np := 0
		for s in sim.pr_high:
			if sim.pr_on[s] != 0: np += 1
		proj_max = maxi(proj_max, np); ev_max = maxi(ev_max, sim.ev_n)
	var sorted := us.duplicate(); sorted.sort()
	var total := 0
	for v in us: total += v
	var res := {
		"ticks": ticks, "machines_average": snappedf(float(alive_sum) / float(ticks), 0.1), "machines_peak": alive_max,
		"projectiles_peak": proj_max, "events_peak_per_tick": ev_max,
		"sim_tick_ms_average": snappedf(float(total) / float(ticks) / 1000.0, 0.001),
		"sim_tick_ms_median": snappedf(float(sorted[ticks / 2]) / 1000.0, 0.001),
		"sim_tick_ms_p99": snappedf(float(sorted[int(float(ticks) * 0.99)]) / 1000.0, 0.001),
		"sim_tick_ms_worst": snappedf(float(sorted[ticks - 1]) / 1000.0, 0.001),
		"tick_budget_ms": snappedf(1000.0 / 60.0, 0.01),
		"overheats": sim.st_overheats, "times_hurt": sim.st_hurt, "kills": sim.st_kills, "parts_broken": sim.st_breaks, "shots": sim.st_shots,
		"illegal_transitions": sim.illegal_transitions, "liveness_violations": sim.liveness_violations,
		"event_overflow": sim.ev_overflow, "projectile_overflow": sim.proj_overflow, "grid_overflow": sim.grid_overflow, "stuck_actors": sim.st_stuck,
		"build": "debug" if OS.is_debug_build() else "release", "cpu": OS.get_processor_name(), "threads": OS.get_processor_count(),
	}
	print("BENCH ", JSON.stringify(res))
	if out_dir != "":
		DirAccess.make_dir_recursive_absolute(out_dir)
		var f := FileAccess.open(out_dir.path_join("bench_sim.json"), FileAccess.WRITE)
		f.store_string(JSON.stringify(res, "  "))
	var bad: bool = res["sim_tick_ms_p99"] > 4.0 or sim.illegal_transitions > 0 or sim.liveness_violations > 0 or sim.ev_overflow > 0 or sim.grid_overflow > 0 or sim.proj_overflow > 0
	print("BENCH ", "FAIL" if bad else "PASS", " (limit: 99th percentile tick under 4 ms, no faults)")
	quit(1 if bad else 0)
