class_name PD
## Shared constants: states, buttons, event types, part functions.

const TICK_HZ := 60
const DT := 1.0 / 60.0

# ---- actor states (player and machines share the numbering)
const ST_SPAWN := 0
const ST_IDLE := 1
const ST_MOVE := 2
const ST_WINDUP := 3
const ST_ACTIVE := 4
const ST_RECOVER := 5
const ST_STAGGER := 6
const ST_DODGE := 7
const ST_DISABLED := 8
const ST_DEAD := 9
const ST_COUNT := 10
const ST_NAMES: Array[StringName] = [&"spawn", &"idle", &"move", &"windup", &"active", &"recover", &"stagger", &"dodge", &"disabled", &"dead"]

static func _mask(a: Array) -> int:
	var m := 0
	for s: int in a:
		m |= 1 << s
	return m

## Legal transitions, as a bit mask of target states per source state. Anything else is a bug.
static var MACHINE_NEXT: PackedInt32Array = PackedInt32Array([
	_mask([ST_IDLE, ST_DEAD]),                                                  # spawn
	_mask([ST_MOVE, ST_WINDUP, ST_STAGGER, ST_DISABLED, ST_DEAD]),              # idle
	_mask([ST_IDLE, ST_WINDUP, ST_STAGGER, ST_DISABLED, ST_DEAD]),              # move
	_mask([ST_ACTIVE, ST_STAGGER, ST_DISABLED, ST_DEAD]),                       # windup
	_mask([ST_RECOVER, ST_DISABLED, ST_DEAD]),                                  # active
	_mask([ST_IDLE, ST_STAGGER, ST_DISABLED, ST_DEAD]),                         # recover
	_mask([ST_IDLE, ST_STAGGER, ST_DISABLED, ST_DEAD]),                         # stagger
	0,                                                                          # dodge (machines never dodge)
	_mask([ST_DEAD]),                                                           # disabled
	0,                                                                          # dead is final
])
static var PLAYER_NEXT: PackedInt32Array = PackedInt32Array([
	_mask([ST_MOVE]),                       # spawn
	0,                                      # idle (unused by the player)
	_mask([ST_DODGE, ST_DEAD]),             # move
	0, 0, 0, 0,
	_mask([ST_MOVE, ST_DEAD]),              # dodge
	0,
	0,
])
## States that must end by themselves within a bounded number of ticks (liveness).
const BOUNDED_STATES: Array[int] = [ST_SPAWN, ST_WINDUP, ST_ACTIVE, ST_RECOVER, ST_STAGGER, ST_DODGE, ST_DISABLED]

# ---- action phases, as the body contract names them
const PH_NONE: StringName = &"idle"
const PH_WINDUP: StringName = &"windup"
const PH_ACTIVE: StringName = &"active"
const PH_RECOVER: StringName = &"recover"

# ---- weapon states
const W_READY := 0
const W_COOLDOWN := 1
const W_CHARGE := 2
const W_OVERHEAT := 3
const W_VENT := 4
const W_SWITCH := 5
const W_COUNT := 6
const W_NAMES: Array[StringName] = [&"ready", &"cooldown", &"charge", &"overheat", &"vent", &"switch"]
static var WEAPON_NEXT: PackedInt32Array = PackedInt32Array([
	_mask([W_COOLDOWN, W_CHARGE, W_OVERHEAT, W_VENT, W_SWITCH]),   # ready
	_mask([W_READY, W_OVERHEAT, W_SWITCH, W_VENT]),                 # cooldown
	_mask([W_COOLDOWN, W_READY, W_OVERHEAT, W_SWITCH]),             # charge
	_mask([W_READY]),                                               # overheat
	_mask([W_READY]),                                               # vent
	_mask([W_READY]),                                               # switch
])

# ---- input buttons (held state; the simulation finds the edges)
const B_FIRE := 1
const B_ALT := 2
const B_DODGE := 4
const B_VENT := 8
const B_W1 := 16
const B_W2 := 32
const B_W3 := 64
const B_NEXT := 128
const INPUT_STRIDE := 6   # mx, mz, ax, ay, az (millimetres), buttons

# ---- part functions: what a part does for the machine while it is attached
const FN_CORE := 0     # the chassis: when it fails the machine dies
const FN_LEG := 1      # mobility
const FN_SENSOR := 2   # aim and tracking
const FN_TOOL := 3     # enables one or more attacks
const FN_CELL := 4     # power: ruptures, cooks off and explodes
const FN_PLATE := 5    # armour that shields what is behind it
const FN_NAMES := {"core": FN_CORE, "leg": FN_LEG, "sensor": FN_SENSOR, "tool": FN_TOOL, "cell": FN_CELL, "plate": FN_PLATE}

const SH_BOX := 0
const SH_SPHERE := 1
const SH_CAPSULE := 2

# ---- simulation events (one-shot facts for the view, the bodies and the event bus)
const EV_HIT := 0          # a shot landed on a part. i = 1 if it glanced off armour
const EV_BREAK := 1        # a part broke off
const EV_DIE := 2
const EV_FIRE := 3         # actor fired. i = weapon index (player) or action index
const EV_TELEGRAPH := 4    # a machine started winding up. i = action index, f = warning seconds
const EV_STRIKE := 5       # a machine attack became active
const EV_HURT := 6         # the player took damage. f = damage
const EV_DODGE := 7
const EV_OVERHEAT := 8
const EV_VENT := 9
const EV_EXPLODE := 10     # f = radius
const EV_SPAWN := 11
const EV_WORLD_HIT := 12   # a shot hit the arena
const EV_FUSE := 13        # a ruptured cell started to cook off. f = seconds
const EV_STAGGER := 14
const EV_SWITCH := 15
const EV_OUTCOME := 16     # i = 1 win, 2 lose
const EV_WAVE := 17        # i = wave number
const EV_GRAZE := 18       # an attack passed through the player during a dodge
const EV_SHUTDOWN := 19    # a machine with nothing left to fight with powers down
const EV_COOL := 20        # breaking a part vented weapon heat. f = heat removed
const EV_COUNT := 21
const EV_NAMES: Array[StringName] = [&"hit", &"part_break", &"die", &"fire", &"telegraph", &"strike", &"player_hurt", &"dodge",
	&"overheat", &"vent", &"explode", &"spawn", &"world_hit", &"fuse", &"stagger", &"weapon_switch", &"outcome", &"wave", &"graze", &"shutdown", &"break_cool"]

const OUT_RUNNING := 0
const OUT_WON := 1
const OUT_LOST := 2

# ---- attack shapes (also the telegraph shape language)
const AS_ARC := 0      # sector in front: sweeps and slams
const AS_LINE := 1     # lane in front: thrusts, charges, shots
const AS_CIRCLE := 2   # all round: explosions, stomps
const AS_NAMES := {"arc": AS_ARC, "line": AS_LINE, "circle": AS_CIRCLE}
