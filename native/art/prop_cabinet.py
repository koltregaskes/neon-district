"""Power junction cabinet: pipeline proof and a real street prop."""
import sys, os
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "lib"))
import hs
hs.reset()
W, D, H = 0.9, 0.45, 1.5
body = hs.box((W, D, H), (0, 0, H / 2 + 0.1), material="paint_teal")
# door recess and panel lines
hs.groove(body, (W - 0.12, 0.02, H - 0.16), (0, -D / 2, H / 2 + 0.1), material="paint_teal")
door = hs.box((W - 0.15, 0.025, H - 0.19), (0, -D / 2 + 0.008, H / 2 + 0.1), material="paint_teal")
hs.groove(door, (0.006, 0.05, H - 0.19), (0, -D / 2, H / 2 + 0.1), material="steel_dark")
for z in (0.45, 1.25):
    hs.groove(door, (W - 0.3, 0.05, 0.012), (0, -D / 2 - 0.01, z), material="steel_dark")
# louvre vents
vents = [hs.box((0.26, 0.03, 0.018), (sx * 0.2, -D / 2 - 0.004, 1.32 + i * 0.035), rot=(35, 0, 0), material="steel_dark") for sx in (-1, 1) for i in range(5)]
plinth = hs.box((W + 0.06, D + 0.06, 0.1), (0, 0, 0.05), material="concrete")
roof = hs.prism([(-W / 2 - 0.04, 0), (W / 2 + 0.04, 0), (W / 2 + 0.04, 0.03), (0, 0.07), (-W / 2 - 0.04, 0.03)], D + 0.1, (0, 0, H + 0.1), material="steel_dark")
handles = [hs.box((0.03, 0.03, 0.16), (sx * 0.05, -D / 2 - 0.02, 0.85), material="steel_bare") for sx in (-1, 1)]
hinges = [hs.cyl(0.014, 0.1, (sx * (W / 2 - 0.085), -D / 2 - 0.006, z), segs=10, material="steel_bare") for sx in (-1, 1) for z in (0.35, 0.85, 1.35)]
bl = hs.bolts(hs.grid(2, 2, W - 0.06, H - 0.06, (0, -D / 2, H / 2 + 0.1), (1, 0, 0), (0, 0, 1)), normal=(0, -1, 0))
conduit = [hs.tube([(sx * 0.25, D / 2 - 0.1, H + 0.12), (sx * 0.25, D / 2 - 0.1, H + 0.5), (sx * 0.3, D / 2 + 0.2, H + 0.75)], 0.03, material="steel_bare") for sx in (-1, 1)]
lamp = hs.box((0.06, 0.02, 0.03), (0.3, -D / 2 - 0.012, 1.48), material="emit_amber")
lamp2 = hs.box((0.06, 0.02, 0.03), (0.2, -D / 2 - 0.012, 1.48), material="emit_green")
hs.part("cabinet", [body, door, plinth, roof, bl] + vents + handles + hinges + conduit)
hs.part("cabinet_lamps", [lamp, lamp2], bevel=0.002)
hs.export("prop_cabinet", ground=0.0)
