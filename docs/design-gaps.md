# Neon District: design-bible gap audit

[Design bible](../DESIGN-BIBLE.md) against [main 9237f46](https://github.com/koltregaskes/neon-district/tree/9237f46fe8a1a2afbfafcc02c1f87970b79cb011/src), 25 December 2026, rooms-os-hub #1228. Static review, not playtest or listening evidence. The simulation and contract reads were truncated: alternate-fire execution, later phase transitions, hazard effects and optional capture were not independently traced end to end.

## Every design pillar

| Pillar | Verdict | Implemented evidence | Gap to the stated target |
|---|---|---|---|
| Dense cyberpunk pressure | Partial | [Scene](../src/game/scenes/GameScene.ts) draws isometric prisms using obstacle height, fog and rain. | [Simulation](../src/game/simulation.ts) uses shared x/y footprints, not stacked routes. Density across zones needs play evidence. |
| Readable combat | Partial | Six enemy profiles and distinct silhouettes, sight checks, cover indicator, shield and heat cues. | Hold and extraction disable hazard beacons and inner rings. Instant legibility remains untested; no separate cover heights in sight checks. |
| Build identity | Partial | Volley, scatter and rail have different alternate profiles. Right click/F sends alt input; Q/E requests swaps. Four [augments and three weapon upgrades](../src/game/content.ts) modify kit or rewards. | One starting weapon and one augment selection, not independently equipped primary, secondary, power, mobility and defence. `activateSweep()` starts combat at reach-terminal; it is not an energy power. Dash is movement. |
| Mission variety | Partial | Six contracts include named captains, authored waves, Redline blackout and Choir's optional ghost archive. Ghostline secures an uplink, not a person. | Shared recon, terminal, hack, hold and extraction structure. No dedicated convoy or assassination rules established. |

## Core loop and supporting systems

| Design-bible requirement | Verdict | Evidence and limits |
|---|---|---|
| Take a contract in a hub district | Partial | [Board](../src/main.ts), not a walkable hub. |
| One main objective plus an optional opportunity | Partial | Choir defines a 4.8-second archive capture during approach; Morrow has no optional opportunity. |
| Guns, gadgets, cover and movement | Partial | Weapons, dash input, shields and sight checks. Sweep starts the encounter, not a gadget. Configurable gadgets and height-based cover are not established. |
| Extract with cash, tech and faction consequences | Partial | `resolveCampaignRun` in [progression](../src/game/progression.ts) banks credits and updates reputation and heat. Choir's bonus 180 credits and 4 reputation require completion and victory. Victory-based cyberware unlocks are not extracted tech; no recovered-tech inventory is banked. |
| Upgrade weapons, cyberware and reputation | Partial | Permanent tuning and faction standings; augment unlocks rather than an upgrade tree. |
| Seven enemy roles | Partial | Runner, gunner, brute, sniper, shield and captain. Named captains do not supply drones or netrunners. |
| Stagger, suppression, shield break, overheat, light destruction | Partial | Shield-break and overheat cues; no evidence of persistent suppression, stagger or destructible props in reviewed state. |
| Five elemental families | Partial | Shock, blackout and corrosive hazard cues do not establish five weapon damage families. |
| Street rank, proficiency, reputation, control, rare cyberware | Partial | Credits, reputation, heat, victory-gated contracts and cyberware, and purchasable weapon upgrades, not weapon unlocks. No rank, proficiency, territory or rarity tracking in persisted campaign state. |
| Sound signatures and layered city ambience | Partial | [Audio](../src/game/audio.ts) distinguishes weapons, pickups and shield breaks. Full city ambience and mix quality unverified. |
| Adaptive exploration/alert/combat/boss music stems | Partial | Briefing and combat loops switch rather than layer. Elite and extraction cues are separate. Procedural scheduling is a fallback when Audio is unavailable. |
| Five staged tutorial beats | Partial | Six-step tracker and recon guidance, not proof of the five specified teaching environments. |
| Front end and in-game terminals | Partial | Board, loadout, armoury, cyberware, options and summary. Faction ledger is not a territorial map; no full codex evident. |
| Desktop UE5 vertical slice, hub plus two combat zones | Missing | Main uses Phaser/TypeScript/Vite. External projects excluded. |

## Top five gaps by player impact

1. Different objective rules. Break repetition across six contracts: a convoy or assassination must change player decisions and success conditions, not just the marker.
2. Configurable kit and build trade-offs. Add a second equipped weapon and power, mobility and defence choices. Two builds should change tactics and resource use, not just damage.
3. Playable vertical routes and a hub. Connect two elevations that alter traversal and sight lines, with a navigable hub-to-contract transition.
4. Enemy interaction and combat states. Give drones, netrunners and suppression or stagger recognisable counters; make cover height and destruction predictable.
5. Persistent progression beyond unlock counts. Add rank, proficiency and district control alongside credits, reputation and heat. Later opportunities or territory should visibly change and survive reload.

Ranked by expected player impact, not measured outcomes or effort.
