# Machines: the measured floor

Every figure here is enforced by `native/machines/tools/yard.sh metrics <machine>`, which drives the body
through scripted state sequences (`yard/yard_seq.gd`) and fails on any breach. Thresholds live in
`yard/yard.gd` (`FLOOR`). They may be tightened and added to, never loosened.

| Check | Threshold | How it is measured |
|---|---|---|
| Stance foot slide, per frame | 1.0 mm | world movement of a sole in contact between two frames |
| Stance foot slide, per stance | 3.0 mm | world movement of a sole from touch-down to lift-off |
| Sole height in stance | within 3.0 mm of the ground; never below | lowest and highest sole point |
| Stance foot flatness | 0.5 deg | angle of the sole to the ground |
| Joint limits | 0 breaches | every joint against the limits in the rig record |
| Unreachable targets | 0 | the limb solver reports any target it had to clamp |
| Ram alignment | 0.3 deg, travel inside the barrel | barrel and rod on one line through both pins |
| Head aim | 3.0 deg | lens axis to the aim point (see the rule below) |
| Pose pops, joints | 900 rad/s^2 | second difference of every joint angle |
| Pose pops, parts | 140 m/s^2 | second difference of every part pivot in the machine's own frame |
| Settle | 5 mm and 0.5 deg | pose after a sequence against the pose from that final state alone |
| Same input, same pose | identical hash | each sequence run twice |
| Any single state | all motion checks | 80 random frames started cold, then run on |
| Cost of present() | 135 microseconds mean | timed in this container; 30 machines in a quarter of a 60 fps frame |
| Damage looks | intact, damaged, detached for every part | read from the model |
| Wreck | no part sunk more than 30 mm; at rest below 0.08 m/s | measured 7 s after death |
| Budgets (lasher) | 110,000 triangles, 48 parts, 190 surfaces | counted at export; the build fails over budget |

## The head-aim rule

The head is a servo with a rate limit and a torque limit, so it cannot be on target the instant a target
appears or jumps. The aim check therefore applies once the aim has been steadily trackable for 0.75 s:
aim weight at 1, the target inside the head's travel, and the aim direction moving less than 4 deg a
tick. The check reports how many frames it judged and fails as vacuous if the tracking sequence yields
fewer than 200.

## Crippled machines

A machine that has lost a leg cannot turn as fast as a whole one. The data file carries a hint,
`degraded.leg_lost` (fractions of `max_speed` and `turn_rate`), and the leg-loss sequences drive the
machine inside it. Whole machines are tested at their full authored figures.

## Baseline

The first full run of the lasher (before the limb solver and gait were rewritten) failed with joint
limits broken in every sequence, part accelerations of 380 to 690 m/s^2 walking, a head error of 106 deg
and a cost of 240 microseconds. The current run is in `evidence/` with each checkpoint.

## Changes to test inputs, declared

- The gate sequence turns at the machine's authored turn rate (it was written as a fixed 1.5 rad/s when the
  authored rate was higher). Thresholds are unchanged.
- After a leg is crippled or lost, the leg-loss sequences walk and turn the machine at the `degraded`
  fractions in its data file (lasher: 0.35 of top speed, 0.45 of turn rate).
- Start-up and shut-down are tested as the first and last thing a machine does, not from or into a stand.
- Not yet tested: speeds above the authored figures (the shared contract asks for no foot slide up to one
  and a half times authored top speed). The part-acceleration bound is a statement about authored speeds.
- A new sequence, `show`, runs every action once back to back (walk, turn, slam, lance, charge, stagger, shut down).
- The charge is tested with a fight-style lunge: the machine is moved at the lunge speed in its data file for the
  active ticks only, with no acceleration either side.
- Turning while walking is tested inside a combined envelope: the turn rate available falls in proportion to forward
  speed (at 0.3 of top speed, 0.7 of the turn rate). Full turn rate at speed is outside what the walk can do cleanly
  and is not yet tested or declared in the data file.
