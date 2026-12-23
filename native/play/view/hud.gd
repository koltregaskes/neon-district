class_name PlayHud
extends Control
## Heads-up display, drawn directly: health, weapon heat, dodge, the reticle and the part under it.

var sim: PlaySim
var rig: PlayCameraRig
var font: Font
var aim_world: Vector3
var target_actor: int = -1
var target_part: int = -1
var banner: String = ""
var sub_banner: String = ""
var hint: String = ""
var hurt_flash: float = 0.0
var impact_flash: float = 0.0
var show_hint: bool = true
var using_pad: bool = false

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	font = ThemeDB.fallback_font

func tick_visuals(delta: float) -> void:
	hurt_flash = maxf(0.0, hurt_flash - delta * 3.0)
	impact_flash = maxf(0.0, impact_flash - delta * 30.0)
	queue_redraw()

func _text(pos: Vector2, s: String, px: int, col: Color, align: int = HORIZONTAL_ALIGNMENT_LEFT, width: float = -1.0) -> void:
	var fs := maxi(int(float(px) * 1.3), 8)
	draw_string_outline(font, pos, s, align, width, fs, 6, Color(0, 0, 0, 0.7))
	draw_string(font, pos, s, align, width, fs, col)

func _draw() -> void:
	if sim == null:
		return
	var sz := size
	if sz.y < 16.0:
		return
	var u := sz.y / 1440.0
	# full-screen feedback: red edge when hurt, a white frame on a break or a kill
	if hurt_flash > 0.0:
		draw_rect(Rect2(Vector2.ZERO, sz), Color(1, 0.1, 0.05, hurt_flash * 0.22))
	if impact_flash > 0.0:
		draw_rect(Rect2(Vector2.ZERO, sz), Color(1, 1, 1, impact_flash * 0.13))
	# ---- health
	var x := 70.0 * u
	var y := sz.y - 120.0 * u
	var hp_max := sim.data.tf("player.hp")
	var w := 520.0 * u
	draw_rect(Rect2(x, y, w, 26.0 * u), Color(0, 0, 0, 0.55))
	var frac := clampf(sim.p_hp / hp_max, 0.0, 1.0)
	draw_rect(Rect2(x, y, w * frac, 26.0 * u), Color(0.9, 0.92, 0.95) if frac > 0.3 else Color(1.0, 0.3, 0.2))
	_text(Vector2(x, y - 14.0 * u), "HEALTH", int(26 * u), Color(0.8, 0.82, 0.85))
	# ---- weapon and heat
	var wd := sim.data.weapons[sim.p_weapon]
	var heat := sim.p_heat[sim.p_weapon]
	y += 60.0 * u
	draw_rect(Rect2(x, y, w, 18.0 * u), Color(0, 0, 0, 0.55))
	var hot := sim.p_wstate == PD.W_OVERHEAT
	var hcol := Color(1.0, 0.25, 0.1) if hot else Color(1.0, 0.75, 0.25).lerp(Color(1.0, 0.35, 0.1), heat)
	if sim.p_wstate == PD.W_VENT:
		hcol = Color(0.5, 0.85, 1.0)
	draw_rect(Rect2(x, y, w * clampf(heat, 0.0, 1.0), 18.0 * u), hcol)
	var label := wd.name.to_upper()
	if hot: label += "  OVERHEATED"
	elif sim.p_wstate == PD.W_VENT: label += "  VENTING"
	_text(Vector2(x, y - 10.0 * u), label, int(26 * u), Color(1, 1, 1) if not hot else Color(1.0, 0.4, 0.2))
	for i in sim.data.weapons.size():
		var bx := x + w + 30.0 * u + float(i) * 44.0 * u
		draw_rect(Rect2(bx, y - 6.0 * u, 34.0 * u, 30.0 * u), Color(1, 1, 1, 0.9) if i == sim.p_weapon else Color(1, 1, 1, 0.2))
		draw_rect(Rect2(bx, y + 24.0 * u - 30.0 * u * sim.p_heat[i], 34.0 * u, 30.0 * u * sim.p_heat[i]), Color(1.0, 0.45, 0.1, 0.8))
	# dodge pip
	var ready := sim.p_dodge_cd == 0 and sim.player.state == PD.ST_MOVE
	draw_circle(Vector2(x + w + 190.0 * u, y + 9.0 * u), 13.0 * u, Color(0.5, 0.9, 1.0) if ready else Color(1, 1, 1, 0.18))
	# ---- reticle
	if sim.player.alive and rig != null and not rig.cam.is_position_behind(aim_world):
		var c := rig.cam.unproject_position(aim_world)
		var bloom := 10.0 * u + sim.p_bloom * 900.0 * u
		var rc := Color(1, 1, 1, 0.9)
		if hot: rc = Color(1.0, 0.3, 0.15, 0.9)
		draw_arc(c, bloom + 8.0 * u, 0, TAU, 40, Color(0, 0, 0, 0.5), 5.0 * u, true)
		draw_arc(c, bloom + 8.0 * u, 0, TAU, 40, rc, 2.5 * u, true)
		draw_circle(c, 3.0 * u, rc)
		if heat > 0.01:
			draw_arc(c, bloom + 20.0 * u, -PI * 0.5, -PI * 0.5 + TAU * clampf(heat, 0.0, 1.0), 40, hcol, 5.0 * u, true)
		if sim.p_wstate == PD.W_CHARGE:
			var k := float(sim.p_wt) / float(maxi(sim.p_wlen, 1))
			draw_arc(c, bloom + 32.0 * u, -PI * 0.5, -PI * 0.5 + TAU * k, 40, Color(1, 1, 1), 6.0 * u, true)
		# the part in the sights: what it is and how much of it is left
		if target_actor >= 0 and target_part >= 0:
			var m := sim.machines[target_actor]
			if m.alive and m.part_on[target_part] != 0:
				var pc := rig.cam.unproject_position(sim.part_world(m, target_part))
				var r := maxf(26.0 * u, m.def.part_bound[target_part] * 62.0 * u)
				var fnc := Color(1.0, 0.6, 0.1) if m.def.part_weak[target_part] != 0 else Color(1, 1, 1)
				for q in 4:
					draw_arc(pc, r, float(q) * PI * 0.5 + 0.25, float(q) * PI * 0.5 + PI * 0.5 - 0.25, 8, fnc, 3.0 * u, true)
				var php := clampf(m.part_hp[target_part] / m.def.part_hp[target_part], 0.0, 1.0)
				draw_rect(Rect2(pc.x - 50.0 * u, pc.y - r - 22.0 * u, 100.0 * u, 8.0 * u), Color(0, 0, 0, 0.6))
				draw_rect(Rect2(pc.x - 50.0 * u, pc.y - r - 22.0 * u, 100.0 * u * php, 8.0 * u), fnc)
				_text(Vector2(pc.x - 200.0 * u, pc.y - r - 32.0 * u), m.def.part_labels[target_part], int(24 * u), fnc, HORIZONTAL_ALIGNMENT_CENTER, 400.0 * u)
	# ---- banners
	if banner != "":
		_text(Vector2(0, sz.y * 0.36), banner, int(110 * u), Color(1, 1, 1), HORIZONTAL_ALIGNMENT_CENTER, sz.x)
		_text(Vector2(0, sz.y * 0.36 + 80.0 * u), sub_banner, int(40 * u), Color(0.85, 0.87, 0.9), HORIZONTAL_ALIGNMENT_CENTER, sz.x)
	if show_hint and hint != "":
		var lines := hint.split("\n")
		for li in lines.size():
			_text(Vector2(0, (64.0 + 42.0 * float(li)) * u), lines[li], int(30 * u), Color(0.8, 0.82, 0.86, 0.9), HORIZONTAL_ALIGNMENT_CENTER, sz.x)
