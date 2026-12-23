class_name PlayBus
extends Node
## The one place every game event passes through, so sound and effects can be attached without touching
## game code. Each event has a name (see PD.EV_NAMES), a world position and an intensity from 0 to 1 or more.
## actor is -1 for the player, part is a part name or &"" and detail carries the event's integer (weapon, action...).

signal event(name: StringName, pos: Vector3, intensity: float, actor: int, part: StringName, detail: int)

var counts: Dictionary = {}

func send(name: StringName, pos: Vector3, intensity: float, actor: int = -1, part: StringName = &"", detail: int = 0) -> void:
	counts[name] = int(counts.get(name, 0)) + 1
	event.emit(name, pos, intensity, actor, part, detail)
