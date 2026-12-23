class_name PlayGame
extends Node3D
## Runs one encounter: steps the simulation at a fixed 60 Hz, shows it through the bodies, the camera,
## the effects and the HUD, and passes every event through the bus.
##
## Harness control is by environment variable (never command-line user arguments):
##   PLAY_ENCOUNTER=res://...   PLAY_SEED=n   PLAY_INPUT=live | bot:<seed> | replay:<file>
##   PLAY_FRAMES=n (quit after n rendered frames)   PLAY_OUT=<dir> (event log, replay)   PLAY_NOHUD=1

@export var encounter_path: String = "res://play/dev/encounters/toy.encounter.json"
@export var seed_value: int = 1
var hit_actor: int = -2           # the machine last hit: it alone trembles while the world is held
var hit_dir: Vector3 = Vector3.ZERO
var was_frozen: bool = false
var hs_vibrate: float = 0.0
var hs_kick: float = 0.0
var real_dt := 0.0

var data: SimData
var sim: PlaySim
var bus: PlayBus
var rig: PlayCameraRig
var fx: PlayFx
var hud: PlayHud
var reader: PlayInput
var arena_view: Node3D
var bot: PlayBot
var replay: PlayReplay
var recording: PlayReplay
var input_mode: String = "live"
var frame := PlaySim.InputFrame.new()

var player_body: Node3D
var player_state: Dictionary
var player_events: Array = []
var bodies: Array[Node3D] = []
var body_state: Array[Dictionary] = []
var body_events: Array[Array] = []
var body_kind: Array[StringName] = []
var body_pool: Dictionary = {}       # kind -> Array of spare bodies
var prev_pos: PackedVector3Array = PackedVector3Array()
var prev_yaw: PackedFloat32Array = PackedFloat32Array()
var p_prev_pos: Vector3
var p_prev_yaw: float
var ev_pool: Array[Dictionary] = []
var ev_next: int = 0

var frames_limit: int = -1
var frames_done: int = 0
var out_dir: String = ""
var event_log: Array = []
var paused: bool = false
var end_timer: float = 0.0
var latency_probe_tick: int = -1
# input to picture probe: for each fresh fire or dodge press, the physics frame that read it and the
# rendered frame on which the body was first told about the result
var probe_prev_buttons: int = 0
var probe_press_pf: int = -1
var probe_kind: String = ""
var probe_samples: Array = []
var time_scale_view: float = 1.0

func _ready() -> void:
	if OS.has_environment("PLAY_ENCOUNTER"): encounter_path = OS.get_environment("PLAY_ENCOUNTER")
	if OS.has_environment("PLAY_SEED"): seed_value = int(OS.get_environment("PLAY_SEED"))
	if OS.has_environment("PLAY_INPUT"): input_mode = OS.get_environment("PLAY_INPUT")
	if OS.has_environment("PLAY_FRAMES"): frames_limit = int(OS.get_environment("PLAY_FRAMES"))
	if OS.has_environment("PLAY_OUT"): out_dir = OS.get_environment("PLAY_OUT")
	data = SimData.new()
	if not data.load_all():
		push_error("PLAY: data failed to load"); get_tree().quit(2); return
	bus = PlayBus.new(); bus.name = "Bus"; add_child(bus)
	reader = PlayInput.new(); reader.name = "Input"; add_child(reader)
	reader.setup(data)
	start_encounter()

func start_encounter() -> void:
	for c in get_children():
		if c != bus and c != reader:
			c.queue_free()
	bodies.clear(); body_state.clear(); body_events.clear(); body_kind.clear(); body_pool.clear(); event_log.clear()
	sim = PlaySim.new()
	if not sim.setup(data, encounter_path, seed_value):
		push_error("PLAY: encounter failed to load"); get_tree().quit(2); return
	bot = null; replay = null
	if input_mode.begins_with("bot"):
		bot = PlayBot.new()
		var parts := input_mode.split(":")
		bot.setup(int(parts[1]) if parts.size() > 1 else seed_value, float(parts[2]) if parts.size() > 2 else 0.8)
	elif input_mode.begins_with("replay:"):
		replay = PlayReplay.new()
		if not replay.load_file(input_mode.substr(7)):
			push_error("PLAY: cannot load replay"); get_tree().quit(2); return
	recording = PlayReplay.new()
	recording.encounter = encounter_path; recording.seed_value = seed_value; recording.tuning_hash = data.tuning_hash
	if sim.arena.scene != "":
		arena_view = (load(sim.arena.scene) as PackedScene).instantiate()
		add_child(arena_view)
		if arena_view.has_method("build"):
			arena_view.call("build", sim.arena)
	rig = PlayCameraRig.new(); rig.name = "CameraRig"; add_child(rig)
	rig.setup(data, sim.arena)
	rig.snap(sim.player.pos)
	fx = PlayFx.new(); fx.name = "Fx"; add_child(fx)
	fx.setup(sim)
	var layer := CanvasLayer.new(); layer.name = "HudLayer"; add_child(layer)
	hud = PlayHud.new(); layer.add_child(hud)
	hud.sim = sim; hud.rig = rig
	hud.visible = not OS.has_environment("PLAY_NOHUD")
	# the control reminder is for the test rig only: a scene under dev/ shows it, a shipped scene never does
	if scene_file_path.begins_with("res://play/dev/"):
		hud.hint = "Move  WASD or left stick     Aim  mouse or right stick     Fire  left button or right trigger\nDodge  Space or A     Shear  right button or left trigger     Vent heat  R or X     Weapons  1 2 3 or Y"
	player_body = _make_body(&"fitter")
	player_state = _new_state(sim.player)
	player_events = []
	prev_pos.resize(PlaySim.MAX_MACHINES); prev_yaw.resize(PlaySim.MAX_MACHINES)
	for i in PlaySim.MAX_MACHINES:
		bodies.append(null); body_state.append({}); body_events.append([]); body_kind.append(&"")
	if ev_pool.is_empty():
		for i in 96:
			ev_pool.append({"type": "", "part": "", "pos": Vector3.ZERO, "dir": Vector3.ZERO, "force": 0.0, "socket": ""})
	p_prev_pos = sim.player.pos; p_prev_yaw = sim.player.yaw
	end_timer = 0.0
	paused = false

func _make_body(kind: StringName) -> Node3D:
	var spare: Array = body_pool.get(kind, [])
	if not spare.is_empty():
		var b: Node3D = spare.pop_back()
		b.visible = true
		if b.has_method("reset_body"): b.call("reset_body")
		return b
	var entry: Dictionary = data.roster[String(kind)]
	var body: Node3D = (load(entry["scene"]) as PackedScene).instantiate()
	add_child(body)
	if not body.has_method("present"):
		push_error("PLAY: body for %s has no present()" % kind)
		get_tree().quit(3)
	# cosmetic signals from bodies go out on the bus for a later sound and effects lane
	if body.has_signal("footfall"): body.connect("footfall", func(p: Vector3, w: float) -> void: bus.send(&"footfall", p, w))
	if body.has_signal("servo"): body.connect("servo", func(_n: StringName, e: float) -> void: bus.send(&"servo", body.global_position, e))
	if body.has_signal("spark"): body.connect("spark", func(p: Vector3, _d: Vector3) -> void: bus.send(&"spark", p, 0.3))
	return body

func _new_state(a: PlaySim.Actor) -> Dictionary:
	var parts := {}
	for i in a.def.n_parts:
		parts[String(a.def.part_names[i])] = {"hp": 1.0, "attached": true}
	return {"pos": a.pos, "vel": Vector3.ZERO, "facing": 0.0, "aim": a.aim, "aim_weight": 1.0, "action": PD.PH_NONE, "action_phase": PD.PH_ACTIVE,
		"action_t": 0.0, "parts": parts, "alive": true, "seed": a.seed, "time": 0.0}

# ---------------------------------------------------------------- the fixed step

func _physics_process(_delta: float) -> void:
	if sim == null or paused:
		return
	p_prev_pos = sim.player.pos; p_prev_yaw = sim.player.yaw
	for i in PlaySim.MAX_MACHINES:
		var a := sim.machines[i]
		if a.used:
			prev_pos[i] = a.pos; prev_yaw[i] = a.yaw
	if bot != null:
		bot.decide(sim, frame)
	elif replay != null:
		replay.fetch(sim.tick, frame)
	else:
		reader.sample(sim, rig, frame)
	recording.record(frame)
	var fresh := frame.buttons & ~probe_prev_buttons
	probe_prev_buttons = frame.buttons
	sim.step(frame)
	if hs_vibrate == 0.0:
		hs_vibrate = data.tf("feel.hitstop.vibrate_m"); hs_kick = data.tf("feel.hitstop.release_kick")
	var frozen := sim.hitstop > 0
	if was_frozen and not frozen:
		rig.add_kick(-hit_dir, hs_kick)      # the camera is thrown the way the shot went as the world lets go
	was_frozen = frozen
	if probe_press_pf < 0 and sim.hitstop == 0:
		if (fresh & PD.B_DODGE) != 0 and sim.player.state == PD.ST_DODGE and sim.player.state_t <= 1:
			probe_press_pf = Engine.get_physics_frames(); probe_kind = "dodge"
		elif (fresh & PD.B_FIRE) != 0 and sim.p_wstate == PD.W_COOLDOWN and sim.p_wt <= 1:
			probe_press_pf = Engine.get_physics_frames(); probe_kind = "fire"
	_dispatch()

func _body_event(actor: int, type: String, part: String, pos: Vector3, dir: Vector3, force: float, socket: String) -> void:
	var e := ev_pool[ev_next]
	ev_next = (ev_next + 1) % ev_pool.size()
	e["type"] = type; e["part"] = part; e["pos"] = pos; e["dir"] = dir; e["force"] = force; e["socket"] = socket
	if actor < 0:
		player_events.append(e)
	else:
		body_events[actor].append(e)

func _dispatch() -> void:
	for n in sim.ev_n:
		var type := sim.ev_type[n]
		var actor := sim.ev_actor[n]
		var part := sim.ev_part[n]
		var pos := sim.ev_pos[n]
		var dir := sim.ev_dir[n]
		var f := sim.ev_f[n]
		var iv := sim.ev_i[n]
		var pname := &""
		if actor >= 0 and part >= 0:
			pname = sim.machines[actor].def.part_names[part]
		fx.on_event(type, actor, part, pos, dir, f, iv)
		var intensity := f
		match type:
			PD.EV_SPAWN:
				bodies[actor] = _make_body(sim.machines[actor].kind)
				body_kind[actor] = sim.machines[actor].kind
				body_state[actor] = _new_state(sim.machines[actor])
				body_events[actor].clear()
				prev_pos[actor] = sim.machines[actor].pos; prev_yaw[actor] = sim.machines[actor].yaw
				intensity = 1.0
			PD.EV_HIT:
				_body_event(actor, "hit", pname, pos, dir, f * 0.02, "")
				hit_actor = actor; hit_dir = dir
				bus.send(&"light", pos, clampf(f / 40.0, 0.2, 1.0), actor, &"spark", 50)
				if iv == 1: rig.add_trauma(data.tf("feel.trauma.glance"))
				intensity = clampf(f / 60.0, 0.1, 1.0)
			PD.EV_BREAK:
				_body_event(actor, "detach", pname, pos, dir, f, "")
				hit_actor = actor; hit_dir = dir
				bus.send(&"light", pos, 2.0, actor, &"spark", 80)
				rig.add_trauma(data.tf("feel.trauma.part_break"))
				hud.impact_flash = 1.0
				intensity = 1.0
			PD.EV_DIE:
				if actor >= 0:
					_body_event(actor, "die", "", pos, dir, f, "")
					rig.add_trauma(data.tf("feel.trauma.kill"))
					hit_actor = actor; hit_dir = dir
					bus.send(&"light", pos, 3.0, actor, &"blast", 160)
					hud.impact_flash = 1.0
				else:
					_body_event(-1, "die", "", pos, dir, f, "")
				intensity = 1.0
			PD.EV_FIRE:
				var wd := data.weapons[iv >> 1]
				var mode := wd.alt if (iv & 1) != 0 else wd.primary
				_body_event(-1, "fire", "", pos, dir, mode.recoil, "muzzle")
				rig.add_trauma(mode.trauma)
				rig.add_kick(dir, mode.recoil)
				bus.send(&"light", pos, mode.flash, -1, &"muzzle", 34)
				intensity = mode.flash / 3.0
			PD.EV_STRIKE:
				var ad: SimData.ActionDef = sim.machines[actor].def.actions[iv]
				if ad.socket != &"": _body_event(actor, "fire", "", pos, dir, 1.0, ad.socket)
				if (pos - sim.player.pos).length() < f + 4.0: rig.add_trauma(data.tf("feel.trauma.strike_near"))
				intensity = 1.0
			PD.EV_HURT:
				_body_event(-1, "hit", "torso", pos, dir, f * 0.05, "")
				rig.add_trauma(data.tf("feel.trauma.player_hurt"))
				hud.hurt_flash = 1.0
				intensity = clampf(f / 40.0, 0.2, 1.0)
			PD.EV_EXPLODE:
				rig.add_trauma(data.tf("feel.trauma.explosion") * clampf(1.4 - (pos - sim.player.pos).length() / 20.0, 0.2, 1.0))
				hud.impact_flash = 1.0
				intensity = 1.0
				bus.send(&"light", pos, 4.0, actor, &"blast", 220)
			PD.EV_DODGE:
				rig.add_trauma(data.tf("feel.trauma.dodge"))
			PD.EV_OUTCOME:
				hud.banner = "ARENA CLEAR" if iv == PD.OUT_WON else "YOU WENT DOWN"
				hud.sub_banner = "Press Enter or Back to go again"
		bus.send(PD.EV_NAMES[type], pos, intensity, actor, pname, iv)
		if out_dir != "" and type in [PD.EV_BREAK, PD.EV_DIE, PD.EV_HURT, PD.EV_EXPLODE, PD.EV_STRIKE, PD.EV_TELEGRAPH, PD.EV_DODGE, PD.EV_GRAZE, PD.EV_OVERHEAT, PD.EV_OUTCOME]:
			event_log.append({"frame": frames_done, "tick": sim.tick, "event": String(PD.EV_NAMES[type]), "actor": actor, "part": String(pname)})

# ---------------------------------------------------------------- the rendered frame

func _fill_state(st: Dictionary, a: PlaySim.Actor, pos: Vector3, yaw: float, alpha: float) -> void:
	st["pos"] = pos
	st["vel"] = a.vel
	st["facing"] = yaw
	st["aim"] = a.aim
	st["alive"] = a.alive
	st["time"] = (float(sim.sim_tick) + alpha) * PD.DT
	st["frame_dt"] = real_dt      # proposed addition to the body contract: unscaled frame time, for cosmetic motion in a freeze
	var action: StringName = PD.PH_NONE
	var phase: StringName = PD.PH_ACTIVE
	var t := 0.0
	var prog := clampf((float(a.state_t) + (alpha if sim.hitstop == 0 else 0.0)) / float(maxi(a.state_len, 1)), 0.0, 1.0)
	var aim_w := 1.0
	match a.state:
		PD.ST_SPAWN: action = &"spawn"; t = prog
		PD.ST_STAGGER: action = &"stagger"; t = prog; aim_w = 0.0
		PD.ST_DISABLED: action = &"shutdown"; t = prog; aim_w = 0.0
		PD.ST_WINDUP: action = a.def.actions[a.action].name; phase = PD.PH_WINDUP; t = prog
		PD.ST_ACTIVE: action = a.def.actions[a.action].name; phase = PD.PH_ACTIVE; t = prog
		PD.ST_RECOVER: action = a.def.actions[a.action].name; phase = PD.PH_RECOVER; t = prog
		PD.ST_DODGE:
			action = &"dodge"
			aim_w = 0.0
			var k := float(a.state_t) + alpha
			if k < float(sim.c_d_startup): phase = PD.PH_WINDUP; t = k / float(maxi(sim.c_d_startup, 1))
			elif k < float(sim.c_d_startup + sim.c_d_active): phase = PD.PH_ACTIVE; t = (k - float(sim.c_d_startup)) / float(sim.c_d_active)
			else: phase = PD.PH_RECOVER; t = clampf((k - float(sim.c_d_startup + sim.c_d_active)) / float(maxi(sim.c_d_recover, 1)), 0.0, 1.0)
	st["action"] = action
	st["action_phase"] = phase
	st["action_t"] = t
	st["aim_weight"] = aim_w
	var parts: Dictionary = st["parts"]
	for i in a.def.n_parts:
		var pd: Dictionary = parts[String(a.def.part_names[i])]
		if a.is_player:
			pd["hp"] = clampf(sim.p_hp / sim.data.tf("player.hp"), 0.0, 1.0)
			pd["attached"] = true
		else:
			pd["hp"] = clampf(a.part_hp[i] / a.def.part_hp[i], 0.0, 1.0)
			pd["attached"] = a.part_on[i] != 0

func _process(delta: float) -> void:
	if sim == null:
		return
	if Input.is_action_just_pressed("pause") and frames_limit < 0:
		paused = not paused
	if Input.is_action_just_pressed("restart") and frames_limit < 0 and sim.outcome != PD.OUT_RUNNING:
		seed_value += 1
		start_encounter()
		return
	var alpha := Engine.get_physics_interpolation_fraction() if not paused else 1.0
	var frozen := sim.hitstop > 0
	if frozen:
		alpha = 1.0
	var vis_delta := delta * (0.08 if frozen else 1.0)
	if paused:
		vis_delta = 0.0
	real_dt = delta if not paused else 0.0
	var p := sim.player
	var ppos := p_prev_pos.lerp(p.pos, alpha)
	var pyaw := lerp_angle(p_prev_yaw, p.yaw, alpha)
	_fill_state(player_state, p, ppos, pyaw, alpha)
	if probe_press_pf >= 0:
		var shown := false
		if probe_kind == "dodge":
			shown = player_state["action"] == &"dodge"
		else:
			for pe: Dictionary in player_events:
				if pe["type"] == "fire": shown = true
		if shown:
			if probe_samples.size() < 64:
				probe_samples.append({"kind": probe_kind, "ticks_from_read_to_picture": Engine.get_physics_frames() - probe_press_pf})
			probe_press_pf = -1
		elif Engine.get_physics_frames() - probe_press_pf > 30:
			probe_samples.append({"kind": probe_kind, "ticks_from_read_to_picture": -1})
			probe_press_pf = -1
	player_body.call("present", player_state, player_events, vis_delta)
	player_events.clear()
	for i in PlaySim.MAX_MACHINES:
		var a := sim.machines[i]
		var b := bodies[i]
		if not a.used:
			if b != null:
				b.visible = false
				if not body_pool.has(body_kind[i]): body_pool[body_kind[i]] = []
				(body_pool[body_kind[i]] as Array).append(b)
				bodies[i] = null
			continue
		if b == null:
			continue
		_fill_state(body_state[i], a, prev_pos[i].lerp(a.pos, alpha), lerp_angle(prev_yaw[i], a.yaw, alpha), alpha)
		b.call("present", body_state[i], body_events[i], vis_delta)
		body_events[i].clear()
		if i == hit_actor and sim.hitstop > 0:
			# only the picture trembles, side to side, dying away as the hold runs out; the hit shapes never move
			var env := float(sim.hitstop) / float(maxi(1, sim.c_hs_max))
			var side := Vector3(hit_dir.z, 0, -hit_dir.x)
			(b as Node3D).position += side * (hs_vibrate * env * (1.0 if (frames_done & 1) == 0 else -1.0))
	var aim := p.aim
	if replay == null and bot == null:
		aim = reader.aim_world
		hud.target_actor = reader.assist_actor; hud.target_part = reader.assist_part
	else:
		# for bot and replay runs, show what the shot would hit
		hud.target_actor = -1; hud.target_part = -1
		if sim.raycast(sim.p_muzzle, sim.p_aim_dir, 30.0):
			hud.target_actor = sim.tr_actor; hud.target_part = sim.tr_part
	hud.aim_world = aim
	hud.using_pad = reader.using_pad
	# machines close to the fight must stay in view too: nearest first
	rig.foci_n = 1
	for i in PlaySim.MAX_MACHINES:
		var m := sim.machines[i]
		if m.used and (m.alive or sim.sim_tick - m.died < 75) and rig.foci_n < PlayCameraRig.MAX_FOCI and (m.pos - p.pos).length() < 18.0:
			rig.foci[rig.foci_n] = prev_pos[i].lerp(m.pos, alpha)
			rig.foci_n += 1
	rig.update(delta if not paused else 0.0, ppos, aim, sim.arena, frozen)
	if arena_view != null and arena_view.has_method("set_cutout"):
		var vp := get_viewport().get_visible_rect().size
		arena_view.call("set_cutout", rig.holes, rig.foci_n, rig.cut_radius, vp.x / vp.y, rig.cut)
	fx.update(vis_delta, alpha, real_dt)
	hud.tick_visuals(delta)
	frames_done += 1
	if frames_limit >= 0 and frames_done >= frames_limit:
		_finish()

func _finish() -> void:
	if out_dir != "":
		DirAccess.make_dir_recursive_absolute(out_dir)
		var f := FileAccess.open(out_dir.path_join("events.json"), FileAccess.WRITE)
		f.store_string(JSON.stringify({"frames": frames_done, "ticks": sim.tick, "outcome": sim.outcome, "hash": sim.state_hash(), "events": event_log, "bus_counts": bus.counts, "input_to_picture": probe_samples}, " "))
		recording.final_hash = sim.state_hash()
		recording.save(out_dir.path_join("run.replay"))
	print("PLAY finished frames=%d ticks=%d outcome=%d hash=%s" % [frames_done, sim.tick, sim.outcome, sim.state_hash()])
	get_tree().quit(0)
