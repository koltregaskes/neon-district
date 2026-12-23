# Combat feel reference board

Frozen on 2026-12-23. Five exemplars studied for craft only. Nothing here is copied: no names, worlds,
characters, layouts, interface or story are taken from any of them. Each entry gives what was found, the
lesson, and the check in this repository that the lesson became. Numbers are ticks at 60 a second.

Evidence labels: **Developer** (stated by the makers), **Script** (read from shipped game script in a public
mirror), **Measured** (a named tester published the method), **Estimate** (community figure, no method given),
**Press** (review or preview). None of these games was played or watched in this lane: everything below comes
from written sources, and that is a limit on how far the board can be trusted.

## 1. Hades (Supergiant, 2020): hit pause that never gets in the way

- Found: hits the player deals hold the world for about 1 to 3 ticks; hits the player takes hold it for
  about 4 to 10. A kill adds about 2.4 ticks. Fast ranged weapons get no pause at all. Pauses have a per
  weapon cooldown so multi hits do not stack. (Script.) The dash is safe for exactly as long as it travels
  and not at all in its recovery. (Developer.) Enemy hit flash lasts about 2 ticks; an armoured hit gets its
  own colour and a longer flash. (Script.)
- Lesson: pause only on hits that matter, keep it short, give being hurt more time than hurting, and tell
  "armour ate that" apart from "that went in".
- Check: `tests/run_tests.gd` `data_rules` (pause cap of 8 ticks), `state_machines_fuzz` (no freeze ever runs
  longer than the cap), tuning `feel.hitstop` (part break 3, kill 5, player hurt 5; the rapid primary has 0).
  Glancing hits have their own cold spark and a separate event (`hit` with the glance flag).

## 2. Enter the Gungeon (Dodge Roll, 2016): a dodge with a price

- Found: the roll lasts about 42 ticks; the first half is safe and the second half is a slide where the
  player can be hit and cannot act. (Developer for the split, Estimate for the time.) Direction is locked
  at the press and comes from movement, not aim.
- Lesson: the dodge must be generous at the start, committed, and must cost something at the end.
- Check: `dodge_iframes` (safe within 2 ticks of the press, safe ticks match tuning, damage refused inside
  the window and landing after it), `input_buffer` (cooldown respected, early taps kept for a few ticks).
  Our dodge is 17 ticks with 12 safe, then 22 ticks before the next: shorter and quicker than the exemplar
  because the camera sits further out and fights are faster.

## 3. Nex Machina (Housemarque, 2017): read the room in under a second

- Found: every enemy has one clear role; spawns arrive in clear waves with a spawn effect; the makers say
  each effect is balanced "between spectacle and readability"; the same threat is drawn in two colours when
  it follows two rules. (Developer.)
- Lesson: one warning language, one meaning per colour, arrivals announced, roles never overlapping.
- Check: `telegraphs` (every strike is announced, the shortest warning seen is at or above the minimum, and
  nothing hurts the player that was not announced), `data_rules` (every action winds up for at least 24
  ticks and leaves at least 20 ticks to punish). Warning language: amber outline of the exact zone filling
  outward, red at aim lock, white on the strike. The damage zone is the drawn zone.

## 4. Halo and controller aim (Bungie and 343, published analyses): help that does not take over

- Found: aim help on a pad is two separate things, a slowdown of turn rate while the reticle passes over a
  target and a small pull of the shot itself towards a target inside a narrow cone. The makers' own patch notes give cones of
  about 4 to 7 degrees, narrower for precise weapons, and describe the slowdown as lowering top turn speed
  while over a target. (Developer.) Typical stick dead zones are about 0.24 to 0.27. (Developer, from
  platform documentation.)
- Lesson: slow the turn, bend the shot, never move the player's view for them, and give the mouse nothing.
- Check: `aim_assist` (pull inside the cone lands on a real, reachable part; nothing outside it; a sweep
  across a target takes longer than a sweep across empty floor; the assist is reachable only on the
  controller branch; dead zone is radial; the curve is gentle near the centre).

## 5. The Ascent (Neon Giant, 2021): the one to beat, and where it was found wanting

- Found: critics praised movement and the raise-to-fire cover trick, and faulted the shooting for "a
  surprising lack of weight" and weapons that feel alike (Press). Players reported shots missing with the
  reticle on target because the cursor did not show the height the bullet travels at, and stick aim that
  was too twitchy (forum reports). The dodge gives no safety and waits about 240 ticks at base. (Measured.)
- Lesson: this is the gap. Weight on every hit that matters, a shot that goes where the reticle says, a dodge
  that is safe and nearly always ready, and weapons that do different jobs.
- Check: `shots_land_on_parts` (a shot aimed at a part lands on that part; armour turns weak shots; the punch
  weapon goes through), `parts_change_the_machine` (every break changes what the machine can do),
  `weapons_heat` (three families, each overheats and recovers), plus the dodge checks above.

## Principles drawn on

Steve Swink, *Game Feel* (2009): response inside about 100 ms feels instant, so the simulation adds no tick
between an input and its effect (`input_latency`). Squirrel Eiserloh, "Math for Game Programmers: Juicing
Your Cameras With Math" (GDC 2016): shake comes from a decaying trauma value, squared, driving smooth noise
(`camera_keeps_player_in_view`, trauma decay). Jan Willem Nijman, "The art of screenshake" (2013): the list of
small additions that make a gun feel like a gun, which is the feel list in `data/tuning.json`.

## The measurable floor (what the checks hold today)

| Item | Floor | Where it is checked |
|---|---|---|
| Input to response inside the simulation | same tick | `input_latency` |
| Input buffer | 4 to 12 ticks (8 now) | `data_rules`, `input_buffer` |
| Dodge safety | safe within 2 ticks of the press | `dodge_iframes` |
| Minimum warning before any strike | 24 ticks (0.4 s) | `data_rules`, `telegraphs` |
| Opening after any strike | 20 ticks or more | `data_rules` |
| Longest freeze | 8 ticks | `state_machines_fuzz` |
| Replay | same hash twice in one process and across two fresh launches | `replay_same_process`, `tools/determinism.sh` |
| State machines | no illegal transition, every bounded state ends | `state_machines_fuzz` (24 seeds of random input) |
| Bot | clears the arena on three seeds, faster than real time, no stuck actor | `bot_three_seeds` |
| Hot path | no growth in objects or memory over 3000 busy ticks; no allocating call in a step function | `no_allocation_growth`, `sim_lint` |
| Camera | player never hidden behind any occluder | `camera_keeps_player_in_view` |

Sources: hades.wiki.gg combat pages and the developer note on dash safety (Steam discussion 2841165820071541497);
enterthegungeon.wiki.gg "Dodge Roll (Move)" and the PlayStation Blog post of 2016-04-05; Game Developer "Game
Design Deep Dive: maintaining tension in Nex Machina"; steamah.com "The Ascent all stats data"; reviews in
GamesRadar, RPGFan, GameSpot, PC Gamer and Windows Central for The Ascent; Halo Infinite tech preview outcomes
(343 Industries, November 2021) and Game Informer's 2011 interview with Jaime Griesemer for aim help.
