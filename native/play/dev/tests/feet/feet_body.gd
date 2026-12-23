extends Node3D
## Two tiny bodies that prove the foot slide check: with `planted` true each foot stays where it was put down
## and steps forward in turn; with it false the feet are bolted to the body, so they skate at any speed.
@export var planted := true
var feet: Array[Node3D] = []
var plant: Array[Vector3] = []
var phase := 0.0

func _ready() -> void:
	for nm in ["sole_l", "sole_r"]:
		var n := Node3D.new(); n.name = nm; n.top_level = true
		add_child(n); feet.append(n); plant.append(Vector3.ZERO)

func present(state: Dictionary, _events: Array, delta: float) -> void:
	position = state["pos"]; rotation.y = state["facing"]
	var speed: float = (state["vel"] as Vector3).length()
	phase = fposmod(phase + delta * maxf(speed, 0.5) / 1.2, 1.0)
	for i in 2:
		var side := 0.2 if i == 0 else -0.2
		var home := global_transform * Vector3(side, 0.0, 0.0)
		if not planted:
			feet[i].global_position = home
			continue
		var ph := fposmod(phase + 0.5 * float(i), 1.0)
		if ph < 0.5:
			feet[i].global_position = plant[i]              # on the ground: world-fixed
		else:
			var k := (ph - 0.5) * 2.0                        # in the air: swing to ahead of the body
			var ahead := home + global_transform.basis.z * (speed * 0.3)
			feet[i].global_position = plant[i].lerp(ahead, k) + Vector3(0, 0.12 * sin(k * PI) + 0.04, 0)
			if k > 0.97:
				plant[i] = Vector3(ahead.x, 0.0, ahead.z)
