# Machines: resume note (paused 23 December 2026, about 17:16 UTC)

## Where it stands
One machine, the lasher, is built and animated but not finished. Its motion passes the measured floor on every
scripted sequence run from start to finish. Four checks still fail (listed below). At playing size from the game
camera its three strikes look almost the same, and its paint is too bright for a dark scene.

## Next three steps, in order
1. Make slam, lance and charge read apart at playing size: larger tools, a bigger and different wind-up shape for
   each. Judge on a greyscale contact sheet of `show@game`, not close up.
2. Feet and ground: contact shadow under every foot, a visible press into the ground on the slam, then fix the wreck
   creep (three jointed pieces drift at 0.06 to 0.11 m/s whatever the damping: look at the joints, not the damping).
3. Dark version: the machine as a near-black shape read by rim light, eye, beacon, tool tips and heat, dirt in the
   recesses. Wait for the published faction colours before repainting. Then raise the walk to about 3.2 m/s with a
   longer stride and state a combined speed and turn limit in the gaits table.

## How to rerun each tool (from `native/`)
- `machines/tools/yard.sh build lasher`: builds the model and writes `machines/lasher/lasher.body.json`.
- `machines/tools/yard.sh metrics lasher [seq,seq]`: the measured floor. `YARD_TRACE=1 YARD_LINES=20000` prints
  every pop, clamp and moving wreck piece with frame numbers.
- `machines/tools/yard.sh stills lasher "name=seq:frame:camera,..." 1280x720`: stills; cameras `game` and `close`.
- `machines/tools/yard.sh clip lasher seq@camera 640x360 <frames>`: a clip; about 8 minutes for 10 seconds here.
- Shared checker (read from the play branch, never written to):
  `PLAY_BODY=<abs path to lasher.body.json> PLAY_DATA=<play file> godot --headless --path . -s <check_body.gd>`

## What is unproven
- Random start inside a fast turn fails (5 frames clamped, 14.9 mm slide); one frame in `aim_track` random start
  at 163 m/s² against 140; gate wreck not at rest; cost about 146 microseconds a machine against 135.
- No full metrics run since the slam foot change (only `show`, `act_slam`, `gate`).
- Not tested: phases at half and double length; walking faster than authored; full turn rate while walking.
- Clips were looked at as contact sheets only. No reference has been studied on the web; the board has no URLs.
- The damaged-look builder trips the normals lint at some limb widths; widths were changed to avoid it.
- The shared checker fails on two lines: the fight moves the machine at 6.0 m/s (authored 2.4), and it picks a
  `trot` gait this body does not declare.

## Playbook so far, for a legged machine body

### Order of work next time
1. Playing-size silhouette first: grey blocks from the game camera, in the dark scene, beside the player figure.
   Fix proportions (three masses, thick limbs, big tools) before any detail.
2. Write the floor and the yard before the gait: numbers, sequences, random starts, determinism.
3. Rig data from the model generator: pins, limits, soles, rams, sockets, all exported, none typed by hand.
4. Limit-safe analytic IK, then the body riding its feet, then the gait planner, then actions, then damage.
5. Agree speeds, turn rates and action lengths with the fight design before tuning the gait.
6. Look at a contact sheet of every clip at playing size after each change.

### Craft words that mattered
Stance and swing, duty factor, cadence, stride, stroke (how far a stance foot travels under the body), foot
planning and landing prediction, two-link analytic IK with pin limits, body drop, inertialisation, settle,
pop (a spike in part acceleration), foot slide, anticipation, wind-up, recovery, gait envelope, bound.

### Tools and what each proves
- `yard.sh metrics`: stance slide, ground contact, flatness, joint limits, unreachable targets, ram alignment,
  head aim, part acceleration, settle to the same pose, same input same pose, any single state gives a sensible
  pose (random starts), every damage look exists, wreck sinks and rests, cost per machine.
- `YARD_TRACE`: which leg, which frame and why, so a failure is traced, not guessed.
- `yard.sh stills` and `clip`: what it looks like, at the game camera and close.
- `show` sequence: every action back to back, which finds faults that single-action tests hide.

### Mistakes and the rules they became
- Steps planned for the current speed left feet behind when speeding up. Rule: plan cadence and landing from where
  the body will be, using acceleration, bounded by the machine's own limits.
- Predictions blew up on spikes. Rule: every prediction is clamped to the machine's top speed and turn rate.
- Hurried steps threw the foot. Rule: swing time grows with the distance to cover and has a minimum.
- A landing spot that jumps when the plan changes mid-swing. Rule: the landing spot follows the plan through a
  spring, and a step-down after an action keeps its plan.
- History in the idle head stopped it settling. Rule: idle life is a function of time and seed, never of history.
- A 12 m/s lunge dragged the feet. Rule: speeds outside the walk get their own gait; in a bound every foot rides
  with the body before the lunge starts.
- Heavy damping made the wreck creep instead of rest. Rule: let it fall freely, then put it to sleep.
- An odd-coloured leg was a coloured test light. Rule: judge colour under neutral light before repainting.
- Close-up stills hid that the machine was a thin, busy spider at playing size. Rule: playing size first.
- Tests that chain actions were missing. Rule: every fault met twice becomes a standing sequence.

### Measured floor (unchanged since written)
Stance slide 1.0 mm a frame and 3.0 mm a stance; sole within 3.0 mm of the ground and never below; stance foot
flat within 0.5 degrees; rams aligned within 0.3 degrees; aim within 3.0 degrees once trackable for 0.75 s; part
acceleration under 140 m/s² and 900 rad/s²; settle within 5 mm and 0.5 degrees; cost 135 microseconds a machine;
wreck sinks no more than 30 mm and rests under 0.08 m/s. Details and declared test inputs: `docs/FLOOR.md`.
