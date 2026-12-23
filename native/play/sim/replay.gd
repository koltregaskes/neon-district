class_name PlayReplay
extends RefCounted
## A recorded input stream with everything needed to play it back to the same fight.

const VERSION := 1
var encounter: String = ""
var seed_value: int = 0
var tuning_hash: String = ""
var inputs: PackedInt32Array = PackedInt32Array()
var ticks: int = 0
var final_hash: String = ""
var checkpoints: Dictionary = {}    # tick -> state hash, every CHECK_EVERY ticks
const CHECK_EVERY := 120

func record(inp: PlaySim.InputFrame) -> void:
	inputs.append(inp.mx); inputs.append(inp.mz); inputs.append(inp.ax); inputs.append(inp.ay); inputs.append(inp.az); inputs.append(inp.buttons)
	ticks += 1

func fetch(i: int, out: PlaySim.InputFrame) -> bool:
	if i < 0 or i >= ticks:
		out.clear()
		return false
	var b := i * PD.INPUT_STRIDE
	out.mx = inputs[b]; out.mz = inputs[b + 1]; out.ax = inputs[b + 2]; out.ay = inputs[b + 3]; out.az = inputs[b + 4]; out.buttons = inputs[b + 5]
	return true

func save(path: String) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_var({"version": VERSION, "encounter": encounter, "seed": seed_value, "tuning": tuning_hash, "ticks": ticks,
		"inputs": inputs, "final_hash": final_hash, "checkpoints": checkpoints})
	return true

func load_file(path: String) -> bool:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var d: Variant = f.get_var()
	if typeof(d) != TYPE_DICTIONARY or int(d.get("version", 0)) != VERSION:
		return false
	encounter = d["encounter"]; seed_value = d["seed"]; tuning_hash = d["tuning"]; ticks = d["ticks"]
	inputs = d["inputs"]; final_hash = d["final_hash"]; checkpoints = d["checkpoints"]
	return true

## Play the whole stream on a fresh simulation and return the final state hash. With verify, also compares the
## stored checkpoints and returns "DIVERGED@<tick>" at the first difference.
func run(data: SimData, verify: bool = false) -> String:
	var sim := PlaySim.new()
	if not sim.setup(data, encounter, seed_value):
		return "SETUP_FAILED"
	var inp := PlaySim.InputFrame.new()
	for i in ticks:
		fetch(i, inp)
		sim.step(inp)
		if verify and checkpoints.has(sim.tick) and checkpoints[sim.tick] != sim.state_hash():
			return "DIVERGED@%d" % sim.tick
	return sim.state_hash()
