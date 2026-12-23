class_name PlayBot
extends RefCounted
## A headless player. It reads the simulation (never writes it) and fills an input frame, so a bot run is
## an ordinary input stream that can be recorded and replayed. It has its own seeded random numbers.

var rng := SimRng.new()
var skill: float = 0.8          # 0 clumsy .. 1 sharp
var strafe_sign: float = 1.0
var strafe_t: int = 0
var target_id: int = -1
var target_part: int = -1
var retarget_t: int = 0
var aim_err: Vector3 = Vector3.ZERO
var aim_err_t: int = 0
var venting_hold: bool = false
var dodge_hold: int = 0
var scripted_weapon: int = -1    # set to force a weapon, -1 lets the bot choose
var passive: bool = false        # move and dodge but never shoot (for tests)
var seen_windup: PackedByteArray = PackedByteArray()    # per machine: 0 not winding up, 1 noticed, 2 missed it

func setup(seed_v: int, skill_v: float = 0.8) -> void:
	seen_windup.resize(PlaySim.MAX_MACHINES); seen_windup.fill(0)
	rng.seed_with(seed_v ^ 0x5EED)
	skill = skill_v

func decide(sim: PlaySim, out: PlaySim.InputFrame) -> void:
	out.clear()
	var p := sim.player
	if not p.alive or sim.outcome != PD.OUT_RUNNING:
		return
	# ---- nearest machine
	var near: PlaySim.Actor = null
	var near_d := 1000000.0
	for i in PlaySim.MAX_MACHINES:
		var m := sim.machines[i]
		if not m.alive:
			continue
		var d := (m.pos - p.pos).length()
		if d < near_d:
			near_d = d
			near = m
	var move := Vector3.ZERO
	var centre := Vector3((sim.arena.min_x + sim.arena.max_x) * 0.5, 0, (sim.arena.min_z + sim.arena.max_z) * 0.5)
	if near == null:
		# nothing to fight: drift back towards the middle
		var c := centre - p.pos
		if c.length() > 3.0:
			move = c.normalized()
		_emit_move(out, move)
		return
	# ---- threat check: am I inside a zone that is about to strike?
	var threatened := false
	var threat_dir := Vector3.ZERO
	for i in PlaySim.MAX_MACHINES:
		var m := sim.machines[i]
		if not m.alive:
			continue
		if m.fuse >= 0 and m.fuse < 30 and (m.pos - p.pos).length() < sim.c_cell_r + 1.5:
			threatened = true
			threat_dir = (p.pos - m.pos).normalized()
		if m.state != PD.ST_WINDUP and m.state != PD.ST_ACTIVE:
			seen_windup[i] = 0
		else:
			if seen_windup[i] == 0:
				# a clumsy player misreads some attacks altogether
				seen_windup[i] = 2 if rng.f() < (1.0 - skill) * 0.6 else 1
			if seen_windup[i] == 2:
				continue
			var ad: SimData.ActionDef = m.def.actions[m.action]
			var left := m.state_len - m.state_t
			var react := 4 + int((1.0 - skill) * 6.0)
			if (m.state == PD.ST_ACTIVE or left <= react) and _in_zone(sim, m, ad, 0.6):
				threatened = true
				var side := Vector3(m.cy, 0, -m.sy)
				var rel := p.pos - m.pos
				threat_dir = side if rel.dot(side) >= 0.0 else -side
				if ad.shape == PD.AS_ARC:
					threat_dir = (rel.normalized() + threat_dir * 0.4).normalized()
	# ---- movement: keep a working distance and circle
	strafe_t -= 1
	if strafe_t <= 0:
		strafe_t = 90 + rng.range_i(120)
		if rng.f() < 0.5:
			strafe_sign = -strafe_sign
	var away := p.pos - near.pos
	var al := away.length()
	away = away / al if al > 0.01 else Vector3(0, 0, 1)
	var tangent := Vector3(away.z, 0, -away.x) * strafe_sign
	var want_d := 7.5
	if al < want_d - 1.5:
		move = away + tangent * 0.5
	elif al > want_d + 2.5:
		move = -away + tangent * 0.4
	else:
		move = tangent + away * ((want_d - al) * 0.2)
	# stay off the walls
	var margin := 3.0
	if p.pos.x < sim.arena.min_x + margin: move.x += 1.2
	if p.pos.x > sim.arena.max_x - margin: move.x -= 1.2
	if p.pos.z < sim.arena.min_z + margin: move.z += 1.2
	if p.pos.z > sim.arena.max_z - margin: move.z -= 1.2
	if threatened:
		move = threat_dir
		if sim.p_dodge_cd == 0 and p.state == PD.ST_MOVE:
			dodge_hold = 2
	if dodge_hold > 0:
		dodge_hold -= 1
		out.buttons |= PD.B_DODGE
	_emit_move(out, move)
	if passive:
		return
	# ---- pick what to take apart
	retarget_t -= 1
	var tgt: PlaySim.Actor = sim.machines[target_id] if target_id >= 0 else null
	if tgt == null or not tgt.alive or retarget_t <= 0 or target_part < 0 or tgt.part_on[target_part] == 0:
		tgt = near
		target_id = near.id
		target_part = _pick_part(sim, near)
		retarget_t = 30
	# a machine winding up with a tool: shoot the tool to cancel it
	if tgt.state == PD.ST_WINDUP:
		var need: int = tgt.def.actions[tgt.action].needs
		if need >= 0 and tgt.part_on[need] != 0 and _visible(sim, tgt, need):
			target_part = need
	var aim_at := sim.part_world(tgt, maxi(target_part, 0))
	aim_err_t -= 1
	if aim_err_t <= 0:
		aim_err_t = 8 + rng.range_i(10)
		var e := (1.0 - skill) * 0.6 + 0.05
		aim_err = Vector3(rng.sf() * e, rng.sf() * e * 0.4, rng.sf() * e)
	aim_at += aim_err
	out.ax = int(roundf(aim_at.x * 1000.0)); out.ay = int(roundf(aim_at.y * 1000.0)); out.az = int(roundf(aim_at.z * 1000.0))
	# ---- weapon handling
	var w := sim.p_weapon
	var heat := sim.p_heat[w]
	var dist := (aim_at - p.pos).length()
	var mode := sim.data.weapons[w].primary
	var in_range := dist < mode.speed * float(mode.life) / 60.0 - 1.0
	if scripted_weapon >= 0 and scripted_weapon != w:
		out.buttons |= PD.B_W1 << scripted_weapon
	if venting_hold:
		if heat < 0.1:
			venting_hold = false
	elif heat > 0.8 and not threatened and near_d > 6.0:
		out.buttons |= PD.B_VENT
		venting_hold = true
	elif in_range and heat < 0.93 and _visible(sim, tgt, maxi(target_part, 0)):
		var fn: int = tgt.def.part_fn[maxi(target_part, 0)]
		if (fn == PD.FN_LEG or fn == PD.FN_TOOL) and dist < 10.0 and heat < 0.55 and rng.f() < 0.02 + 0.03 * skill:
			out.buttons |= PD.B_ALT
		else:
			out.buttons |= PD.B_FIRE

func _emit_move(out: PlaySim.InputFrame, move: Vector3) -> void:
	var l := move.length()
	if l > 0.01:
		move = move / maxf(l, 1.0) if l > 1.0 else move
		out.mx = clampi(int(roundf(move.x * 127.0)), -127, 127)
		out.mz = clampi(int(roundf(move.z * 127.0)), -127, 127)

func _in_zone(sim: PlaySim, m: PlaySim.Actor, ad: SimData.ActionDef, margin: float) -> bool:
	var p := sim.player
	var rx := p.pos.x - m.pos.x
	var rz := p.pos.z - m.pos.z
	var f := rx * m.sy + rz * m.cy
	var l := rx * m.cy - rz * m.sy
	var pr := p.def.radius + margin
	if ad.shape == PD.AS_LINE:
		return f >= -pr and f <= ad.reach + pr and absf(l) <= ad.width * 0.5 + pr
	var dist := sqrt(f * f + l * l)
	if dist - pr > ad.reach:
		return false
	if ad.shape == PD.AS_CIRCLE or dist < 0.05:
		return true
	return f / dist >= ad.arc_cos - 0.2

func _visible(sim: PlaySim, m: PlaySim.Actor, pi: int) -> bool:
	var from := sim.p_muzzle
	var to := sim.part_world(m, pi) - from
	var l := to.length()
	if l < 0.01:
		return true
	if sim.arena.segment_hit(from, to) <= 1.0:
		return false
	sim.raycast(from, to / l, l + 0.5)
	return sim.tr_actor == m.id and sim.tr_part == pi

## Prefer the exposed cell, then tools, legs, the sensor, and the chassis last.
func _pick_part(sim: PlaySim, m: PlaySim.Actor) -> int:
	var best := m.def.core_part
	var best_score := -1.0
	for pi in m.def.n_parts:
		if m.part_on[pi] == 0:
			continue
		var fn := m.def.part_fn[pi]
		var score := 0.0
		match fn:
			PD.FN_CELL: score = 5.0
			PD.FN_TOOL: score = 3.0
			PD.FN_LEG: score = 3.2
			PD.FN_SENSOR: score = 2.0
			PD.FN_CORE: score = 0.2
			_: score = 0.1
		score += (1.0 - m.part_hp[pi] / m.def.part_hp[pi]) * 1.5   # finish what is started
		score += rng.f() * 0.4
		if fn != PD.FN_CORE and not _visible(sim, m, pi):
			continue
		if score > best_score:
			best_score = score
			best = pi
	return best
