extends SceneTree
## Headless bot run. Environment: PLAY_ENCOUNTER (path), PLAY_SEEDS ("1,2,3"), PLAY_SKILL, PLAY_OUT (directory for replays and the report), PLAY_VERBOSE.

func _init() -> void:
	var env := OS.get_environment
	var enc: String = env.call("PLAY_ENCOUNTER") if OS.has_environment("PLAY_ENCOUNTER") else "res://play/dev/encounters/toy.encounter.json"
	var seeds: PackedStringArray = (env.call("PLAY_SEEDS") if OS.has_environment("PLAY_SEEDS") else "1,2,3").split(",")
	var skill: float = float(env.call("PLAY_SKILL")) if OS.has_environment("PLAY_SKILL") else 0.8
	var out_dir: String = env.call("PLAY_OUT") if OS.has_environment("PLAY_OUT") else ""
	var verbose := OS.has_environment("PLAY_VERBOSE")
	var data := SimData.new()
	if not data.load_all():
		print("BOT FAIL: data did not load"); quit(2); return
	var failures := 0
	var report: Array = []
	for s in seeds:
		var seed_v := int(s)
		var sim := PlaySim.new()
		if not sim.setup(data, enc, seed_v):
			print("BOT FAIL: setup"); quit(2); return
		var bot := PlayBot.new()
		bot.setup(seed_v, skill)
		var rep := PlayReplay.new()
		rep.encounter = enc; rep.seed_value = seed_v; rep.tuning_hash = data.tuning_hash
		var inp := PlaySim.InputFrame.new()
		var t0 := Time.get_ticks_usec()
		var worst := 0
		var ev_count := PackedInt32Array(); ev_count.resize(PD.EV_COUNT)
		while sim.outcome == PD.OUT_RUNNING and sim.tick < sim.enc_time_limit + 10:
			bot.decide(sim, inp)
			rep.record(inp)
			var a := Time.get_ticks_usec()
			sim.step(inp)
			worst = maxi(worst, Time.get_ticks_usec() - a)
			for e in sim.ev_n:
				ev_count[sim.ev_type[e]] += 1
				if verbose and sim.ev_type[e] in [PD.EV_BREAK, PD.EV_DIE, PD.EV_HURT, PD.EV_EXPLODE, PD.EV_TELEGRAPH, PD.EV_SHUTDOWN, PD.EV_WAVE, PD.EV_GRAZE]:
					var pn := ""
					if sim.ev_actor[e] >= 0 and sim.ev_part[e] >= 0:
						pn = sim.machines[sim.ev_actor[e]].def.part_names[sim.ev_part[e]]
					print("  t=%5d %-12s actor=%d %s f=%.2f" % [sim.tick, PD.EV_NAMES[sim.ev_type[e]], sim.ev_actor[e], pn, sim.ev_f[e]])
			if sim.tick % PlayReplay.CHECK_EVERY == 0:
				rep.checkpoints[sim.tick] = sim.state_hash()
		var wall := float(Time.get_ticks_usec() - t0) / 1000000.0
		rep.final_hash = sim.state_hash()
		var game_s := float(sim.tick) / 60.0
		var res := {"seed": seed_v, "outcome": ["running", "won", "lost"][sim.outcome], "ticks": sim.tick, "game_seconds": snappedf(game_s, 0.01),
			"wall_seconds": snappedf(wall, 0.001), "speed_x_realtime": snappedf(game_s / maxf(wall, 0.000001), 0.1), "worst_step_us": worst,
			"hp_left": sim.p_hp, "kills": sim.st_kills, "parts_broken": sim.st_breaks, "shots": sim.st_shots, "hits": sim.st_hits, "glances": sim.st_glances,
			"times_hurt": sim.st_hurt, "dodges": sim.st_dodges, "grazes": sim.st_grazes, "overheats": sim.st_overheats, "stuck_actors": sim.st_stuck,
			"illegal_transitions": sim.illegal_transitions, "liveness_violations": sim.liveness_violations, "event_overflow": sim.ev_overflow,
			"telegraphs": ev_count[PD.EV_TELEGRAPH], "strikes": ev_count[PD.EV_STRIKE], "grid_overflow": sim.grid_overflow, "projectile_overflow": sim.proj_overflow, "hash": rep.final_hash}
		report.append(res)
		var bad: bool = sim.outcome == PD.OUT_RUNNING or sim.st_stuck > 0 or sim.illegal_transitions > 0 or sim.liveness_violations > 0 or sim.ev_overflow > 0 or sim.tick >= sim.enc_time_limit
		if bad:
			failures += 1
		print("BOT seed=%d %s ticks=%d (%.1fs game, %.2fs wall, x%.0f) hp=%.0f kills=%d breaks=%d shots=%d hits=%d glance=%d hurt=%d dodge=%d graze=%d overheat=%d stuck=%d illegal=%d tele=%d %s" % [
			seed_v, res["outcome"], sim.tick, game_s, wall, res["speed_x_realtime"], sim.p_hp, sim.st_kills, sim.st_breaks, sim.st_shots, sim.st_hits, sim.st_glances,
			sim.st_hurt, sim.st_dodges, sim.st_grazes, sim.st_overheats, sim.st_stuck, sim.illegal_transitions, ev_count[PD.EV_TELEGRAPH], "SOFTLOCK/FAULT" if bad else "ok"])
		if out_dir != "":
			DirAccess.make_dir_recursive_absolute(out_dir)
			rep.save(out_dir.path_join("bot_seed_%d.replay" % seed_v))
	if out_dir != "":
		var f := FileAccess.open(out_dir.path_join("bot_report.json"), FileAccess.WRITE)
		f.store_string(JSON.stringify(report, "  "))
	print("BOT DONE runs=%d failures=%d" % [seeds.size(), failures])
	quit(1 if failures > 0 else 0)
