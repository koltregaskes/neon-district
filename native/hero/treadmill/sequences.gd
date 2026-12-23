extends RefCounted
## Scripted state sequences for the treadmill. A tiny kinematic stand-in for the simulation turns a list of
## commands into contract states at 60 ticks a second, so the body can be shown and measured on its own.
## Everything is deterministic: no randomness, one clock.

const TICK := 1.0 / 60.0
const ACCEL := 16.0
const DECEL := 22.0
const TURN := deg_to_rad(540.0)

## A command: {dur, move: Vector2 (world x, z velocity), aim: float yaw in degrees | Vector3 world point,
##             aim_to: float (sweep the aim yaw to this by the end), fire: shots per second, aw: aim weight}
static func run(cmds: Array, start := Vector3.ZERO, facing0 := 0.0) -> Array:
	var out := []
	var pos := start
	var vel := Vector3.ZERO
	var facing := facing0
	var t := 0.0
	var fire_acc := 0.0
	for c in cmds:
		var n := int(round(float(c["dur"]) / TICK))
		var mv: Vector2 = c.get("move", Vector2.ZERO)
		var tv := Vector3(mv.x, 0, mv.y)
		for k in n:
			var dv := tv - vel
			var rate := ACCEL if tv.length() >= vel.length() else DECEL
			var step := rate * TICK
			vel = tv if (dv.length() <= step or c.get("snap", false)) else vel + dv.normalized() * step
			pos += vel * TICK
			var aim: Vector3
			var a = c.get("aim", 0.0)
			if a is Vector3:
				aim = a
			else:
				var yaw := deg_to_rad(float(a))
				if c.has("aim_to"):
					var f := float(k + 1) / n
					yaw = lerpf(yaw, deg_to_rad(float(c["aim_to"])), f * f * (3.0 - 2.0 * f))
				aim = pos + Vector3(sin(yaw), 0, cos(yaw)) * float(c.get("aim_dist", 9.0)) + Vector3(0, float(c.get("aim_h", 1.05)), 0)
			var ay := atan2(aim.x - pos.x, aim.z - pos.z)
			var df := wrapf(ay - facing, -PI, PI)
			facing += clampf(df, -TURN * TICK, TURN * TICK)
			var ev := []
			var fr := float(c.get("fire", 0.0))
			if fr > 0.0:
				fire_acc += fr * TICK
				if fire_acc >= 1.0:
					fire_acc -= 1.0
					ev.append({"type": "fire", "socket": "muzzle"})
			else:
				fire_acc = 0.999
			t += TICK
			out.append({"state": {
				"pos": pos, "vel": vel, "facing": facing, "aim": aim, "aim_weight": float(c.get("aw", 1.0)),
				"action": StringName(c.get("action", "idle")), "action_phase": StringName(c.get("action_phase", "active")), "action_t": (float(k) / maxf(n - 1, 1) if c.has("action") else 0.0),
				"parts": {}, "alive": true, "seed": 7, "time": t, "weapon": StringName(c.get("weapon", "driver"))}, "events": ev})
	return out

static func names() -> Array:
	return ["gate2", "dirs_creep", "dirs_walk", "dirs_jog", "dirs_sprint", "starts_stops", "pivots", "turn_in_place", "actions", "review"]

static func dirs(speed: float) -> Array:
	# every movement direction relative to a fixed aim (yaw 0), 45 degrees apart, with a stop between each
	var c := [{"dur": 0.5, "aim": 0.0}]
	for d in 8:
		var a := deg_to_rad(d * 45.0)
		c.append({"dur": 2.2, "move": Vector2(sin(a), cos(a)) * speed, "aim": 0.0, "fire": 4.0 if d % 2 == 1 else 0.0})
		c.append({"dur": 0.7, "aim": 0.0})
	return c

static func build(name: String) -> Array:
	match name:
		"actions":
			# spawn, a dash in each of eight directions at the play data's timing (1, 13, 3 ticks over 5.4 m),
			# a stagger, each weapon held and fired, then shutdown
			var c := [{"dur": 0.8, "aim": 0.0, "action": "spawn"}, {"dur": 0.5, "aim": 0.0}]
			for d in 8:
				var a := deg_to_rad(d * 45.0)
				var v := Vector2(sin(a), cos(a)) * (5.4 / (13.0 * TICK))
				c.append({"dur": 1.0 * TICK, "aim": 0.0, "action": "dodge", "action_phase": "windup"})
				c.append({"dur": 13.0 * TICK, "aim": 0.0, "move": v, "snap": true, "action": "dodge", "action_phase": "active"})
				c.append({"dur": 3.0 * TICK, "aim": 0.0, "snap": true, "action": "dodge", "action_phase": "recover"})
				c.append({"dur": 0.6, "aim": 0.0})
			c.append({"dur": 0.5, "aim": 0.0, "action": "stagger"})
			for w in ["cutter", "driver", "arc"]:
				c.append({"dur": 1.0, "aim": 0.0, "weapon": w, "fire": 5.0, "action": "fire_" + w})
			c.append({"dur": 1.5, "aim": 0.0, "action": "shutdown"})
			c.append({"dur": 0.3, "aim": 0.0, "action": "shutdown", "action_phase": "done"})
			return run(c)
		"review":
			# ten seconds: run, stop, turn 180 degrees, fire each weapon, dodge, stagger
			var v := Vector2(0.0, 1.0) * (5.4 / (13.0 * TICK))
			return run([
				{"dur": 0.4, "aim": 0.0},
				{"dur": 2.0, "move": Vector2(0.0, 5.0), "aim": 0.0},
				{"dur": 0.8, "aim": 0.0},
				{"dur": 0.5, "aim": 0.0, "aim_to": 180.0},
				{"dur": 0.5, "aim": 180.0},
				{"dur": 0.5, "aim": 180.0, "aim_to": 0.0},
				{"dur": 0.9, "aim": 0.0, "weapon": "cutter", "fire": 10.0, "action": "fire_cutter"},
				{"dur": 0.9, "aim": 0.0, "weapon": "driver", "fire": 4.0, "action": "fire_driver"},
				{"dur": 0.9, "aim": 0.0, "weapon": "arc", "fire": 2.0, "action": "fire_arc"},
				{"dur": 0.3, "aim": 0.0},
				{"dur": 1.0 * TICK, "aim": 0.0, "action": "dodge", "action_phase": "windup"},
				{"dur": 13.0 * TICK, "aim": 0.0, "move": v, "snap": true, "action": "dodge", "action_phase": "active"},
				{"dur": 3.0 * TICK, "aim": 0.0, "snap": true, "action": "dodge", "action_phase": "recover"},
				{"dur": 0.7, "aim": 0.0},
				{"dur": 20.0 * TICK, "aim": 0.0, "action": "stagger"},
				{"dur": 0.75, "aim": 0.0}])
		"gate2":
			return run([
				{"dur": 0.6, "aim": 0.0},
				{"dur": 1.5, "move": Vector2(0, 4.6), "aim": 0.0},
				{"dur": 1.3, "move": Vector2(3.6, 0), "aim": 0.0},
				{"dur": 1.2, "move": Vector2(0, -3.0), "aim": 0.0, "fire": 5.0},
				{"dur": 0.8, "aim": 0.0, "fire": 5.0},
				{"dur": 1.0, "aim": 0.0, "aim_to": 170.0},
				{"dur": 1.5, "move": Vector2(-4.0, 1.0), "aim": Vector3(2.0, 1.0, 4.0), "fire": 5.0},
				{"dur": 1.2, "move": Vector2(1.0, -1.0), "aim": Vector3(2.0, 1.0, 4.0)},
				{"dur": 0.9, "aim": Vector3(2.0, 1.0, 4.0)},
			])
		"routes":
			# straight run and walk at the speeds of the captured cycles, so every route can be judged on the same ground
			return run([
				{"dur": 0.3, "aim": 0.0},
				{"dur": 3.2, "move": Vector2(0, 3.62), "aim": 0.0},
				{"dur": 0.5, "aim": 0.0},
				{"dur": 3.5, "move": Vector2(0, 1.25), "aim": 0.0},
				{"dur": 0.5, "aim": 0.0},
			])
		"dirs_creep": return run(dirs(0.6))
		"dirs_walk": return run(dirs(1.5))
		"dirs_jog": return run(dirs(3.2))
		"dirs_sprint": return run(dirs(5.2))
		"dirs_max": return run(dirs(6.6))       # the play data's top speed
		"dirs_over": return run(dirs(9.9))      # one and a half times that: the contract's upper bound for feet
		"starts_stops":
			var c := [{"dur": 0.4, "aim": 0.0}]
			for s in [0.6, 1.5, 3.2, 5.2]:
				for d in [0.0, 90.0, 180.0]:
					var a := deg_to_rad(d)
					c.append({"dur": 1.1, "move": Vector2(sin(a), cos(a)) * s, "aim": 0.0})
					c.append({"dur": 0.9, "aim": 0.0})
			return run(c)
		"pivots":
			var c2 := [{"dur": 0.4, "aim": 0.0}]
			for s in [1.5, 3.2, 5.2]:
				for turn in [90.0, 180.0, -135.0]:
					c2.append({"dur": 1.2, "move": Vector2(0, s), "aim": 0.0})
					var a := deg_to_rad(turn)
					c2.append({"dur": 1.2, "move": Vector2(sin(a), cos(a)) * s, "aim": 0.0})
					c2.append({"dur": 0.6, "aim": 0.0})
			return run(c2)
		"turn_in_place":
			return run([
				{"dur": 0.5, "aim": 0.0},
				{"dur": 2.0, "aim": 0.0, "aim_to": 360.0},
				{"dur": 0.6, "aim": 0.0},
				{"dur": 0.5, "aim": 0.0, "aim_to": -180.0},
				{"dur": 1.0, "aim": -180.0},
				{"dur": 1.5, "aim": -180.0, "aim_to": -90.0, "aim_h": 3.5, "aim_dist": 5.0},
				{"dur": 1.5, "aim": -90.0, "aim_h": 0.1, "aim_dist": 4.0},
			])
	return []
