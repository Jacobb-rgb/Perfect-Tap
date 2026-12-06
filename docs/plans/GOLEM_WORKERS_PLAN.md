# Golem Workers + Automated Miner (plan, 2026-11-29)

The owner's brief (pasted prompt, 2026-11-29) plus the concept image in this chat: a big low-poly stone-block golem
with moss, green glowing eyes and green crack lines; the Automated Miner as a mossy stone arch with a drill over a rock
(drill → stone breaks → ore drops). **Status (2026-12-06): phases 1-5 on main (44fb09b9, a67972d2, 3518ac63); phases 6-9 on `feat/golem-miner` for the owner's test; phase 10 (polish) next. The smelting machines became NotSold (not Retired: nobody has one before release, their code stays for the tests).**

## Owner decisions (2026-11-29)
- The Automated Miner + Ore Cleaner **replace** the droppers (all 7), the Money Laser, the Furnace (all tiers), the
  Alloy Furnace, the Crusher and the Crystal Extractor. They leave the game (also to make it lighter). Belts, Cleaning
  Plant, Iron Box, Sell Box, Splitter, Sorter, Polisher, Robot Arm, power and platforms stay.
- The game is not released: **no refunds**, the save migration only keeps Studio test saves from breaking.
- Golems mine their **own deposits** in the mines (never the shared player rocks: 24-28 per floor for 8 players).
- Golems and miners **work offline until full** (a golem until its sack is full, a miner up to a cap like the podiums).

## What exists and is reused (Phase 1 findings)
| Need | Reused | Where |
|---|---|---|
| "Mine 1-6" | the 6 mine floors and their unlock rules (blaster level, floors 4-6 bought) | MineFloors, ElevatorService.ridable / isUnlocked / bought |
| Ore rolls | each floor's `Ores` table, the owner's ore luck | MineFloors.List[i].Ores, NightShiftConfig.floorFor / pickOre, Bonuses.oreLuck / rollOre |
| Player storage | the Ore Pen (`data.Storage`, capacity, PenFull) | PenService.store / hasRoom / refusal |
| Placing on the plot | build mode, the 16x16 grid, move / pick up, save | Placement, BuildService, MachineService, PlacementController |
| Miner + cleaner | the machine pipeline (one 10 Hz loop over awake machines, In/Out queues saved, direct hand-over to the machine in front) | MachineService.register / pushOut / emit, ProcessingService.jobTime |
| Ore Cleaner | **the Cleaning Plant (AutoCleaner) already cleans on its own** with Speed + Quality upgrades: retuned, not rebuilt | MachineData.AutoCleaner, ProcessingService |
| Upgrades + coins | Tech shop catalog, the machine upgrade window, ShopService.buy (quote → spend → write, no yield) | EconomyConfig.TechShop, MachineUpgradeView, EconomyService.spend |
| +2 golem slots | a game pass with a perk (granted on join / purchase / refund, checked on the server) | MonetizationConfig "Perks" grant, Perks.has, like PodiumService.slotsFor |
| Remotes | Net (rate limited, pcall'd), Guard, ActionResult answers, State providers | Net.luau, Guard.luau, StateService.addProvider |
| Panels + prompts | Pop look, PromptConfig.make (E / Y), MenuPanels, gamepad selection, 44 pt touch targets | UI/Pop, MachineUpgradeView, ElevatorWindow (floor cards), skills game-ui + all-platforms |
| Golem looks / animation | GolemBuilder style, GolemKeeper (anchored big golem, BulkMoveTo, poses), GolemGait, lobby `Kit.golem` moss cap | Builders/GolemBuilder, GolemKeeper, Effects/GolemGait, Lobby/Districts/Kit |
| Rock break FX | rock cracks, chunk bursts | Effects/RockCracks, RockFx |
| Batched feedback | the Sell Box batching (one popup + one toast per few seconds), MachineBillboard (lamp, progress, chips) | LogisticsService addSale / flushSales, UI/MachineBillboard |

**Not reused on purpose: the pet golems** (`data.Golems`, GolemService, capsules). Workers are a new type: pets have
~30 kinds up to 210 parts (too heavy to stand on plots), their save entries only keep scalars, the `Golems` State
section is sticky (80 entries) and delete / equip-best / caps would all need "at work" exceptions. Pets stay as they are.

**Names** (to avoid clashes with pets, the player backpack and the "Platform" deck machine): `WorkerConfig`,
`WorkerLogic`, `WorkerService`, `WorkerController`, `WorkerView`, `WorkerBuilder`, save `data.Workers`, remote
`WorkerAction`, perk `WorkerSlots`, machine ids `GolemPad`, `AutoMiner`. In game text: "Golem Worker", "Golem Pad",
"Sack" (the worker's backpack: "Backpack" is the player's pack system).

## Golem Workers

### Owning and placing
- Bought for coins at the golem shop (proposal: the lobby's DROPPERS house becomes **GOLEM WORKS**; the Tech shop
  lists it too). A purchase adds one worker record and one `GolemPad` to the build inventory.
- The pad is placed with build mode like a machine (2x2 cells). It does **not** use machine slots: its own limit
  `WorkerConfig.BaseSlots = 4`, `+2` with the `WorkerSlots` pass (50 R$). Shown everywhere as `Golem Slots: 3 / 4`.
- Each placed pad holds one worker (entry field `C` = the worker's Id). The pad model has the golem's home spot and a
  small stone **console** (ProximityPrompt "Golem", E / Y) that opens the worker window.
- Moving a pad moves the golem's home (a golem at home walks over). Picking a pad up recalls its golem: the trip ends,
  the ore it holds stays in its sack, the worker waits unplaced. A refunded pass never deletes workers 5-6: they stay,
  but can't be sent to work.

### Save (`data.Workers`, save Version 19)
```
Workers = { NextId = 1, List = {
  { Id, Sack = 1, Floor = "" | floorId, Load = { [storageKey] = count },
    State = "Idle" | "ToMine" | "Mining" | "Returning" | "Waiting",
    Since = os.time(), Seed = number, Luck = number, Placed = bool } } }
```
At most `BaseSlots + PassSlots` records (SaveSize spec). Rebirth: workers and sack levels stay, a trip ends (the
floor may be locked again), the load stays.

### How a trip runs (server-authoritative, no per-golem loop)
- `WorkerLogic` (shared, pure, Lune-tested) turns `State + Since` into a **timeline**: walk to the floor (route time
  from `WorkerConfig.Routes`), then one ore every `DrillSeconds`, until the sack is full, then the walk home, then
  `Waiting`. Ore number *k* of a trip is rolled from `Seed` and *k* (Util/Rng), with the luck stored at sending.
  So the same moment always gives the same ores: a crash or a double call can never duplicate or lose ore, and
  **offline work is the same maths** (on join the timeline is advanced to now; the full sack is the natural cap).
- `WorkerService` keeps one list of active workers sorted by their next event and checks it once a second (at most
  8 players x 6 = 48 entries). At an event it materialises the mined ores into `Load`, sets the pad model's
  attributes (`State`, `Since`, `Floor`, `Fill` 0-1) and calls `DataService.changed`.
- **Clients draw everything**: `WorkerController` builds the golems near the camera from the pad attributes and moves
  them along the route by `now - Since` (no server parts move, no network traffic while walking). Hidden past
  120 studs, no idle animation past 60 (the pets' rules).
- Routes: floors 1-3 on foot (plot exit → plot road → rim road → quarry ramp → DEPTHS → tunnel), floors 4-6 to the
  quarry's elevator stop, then a short "ride" (fade out, fade in at the floor). Local walking inside a floor goes to
  the worker's own **golem deposit**: fixed spots per floor (`WorkerConfig.Deposits`), away from the players' rock
  spots, one per worker so golems of the same mine don't stack. Deposits are client-built rocks; nobody can mine them.
- Ores come from the floor's `Ores` table (no crystal rocks, **no secret ores, no relics, no artifacts**). Worker ore
  counts in a new `Stats.WorkerOres`, not in `OresMined` (quests) and not in the leaderboard's activity.
- Edge cases: no floor chosen / floor locked → "Send" refused with a reason; floor locked mid-trip (rebirth) → it
  comes home with what it has; player leaves → nothing to clean up on the server (pure timeline, saved);
  plot released → the pad models go, the records stay; server shutdown → the last save holds State + Since.

### Collecting
Golem at home (`Waiting`, or `Idle` with ore) → console → **COLLECT ORE**: the server advances the timeline, moves
each ore into the Ore Pen with `PenService.store` while there is room, keeps the rest in the sack ("Ore Pen full:
12 ores left in the sack"), then the golem is free. Two collect requests: the second finds an empty sack. The player
sends the golem again (or turns on **Auto-send**: proposal, off by default).

### The window (WorkerView, Pop look)
Header `GOLEM WORKER` + `Golem Slots 3 / 4`; status chip (Idle / Walking to Mine 3 / Mining / Full / Returning /
Waiting) with a progress bar; mine cards 1-6 (locked ones grey with the reason, like the elevator window); sack bar
`24 / 50` + **UPGRADE SACK** (next capacity, price); **SEND TO WORK** / **CALL BACK**; **COLLECT ORE**.
Above each golem a small billboard: state icon, sack bar, `FULL` chip. Keyboard, touch and gamepad per the skills.

### Look and feel
`WorkerBuilder`: a ~7-stud stone-block golem after the concept (grey Slate blocks, moss caps, green Neon eyes and
crack lines, chunky arms), a stone sack on its back with 3 fill stages (empty / some ore / heaped), budget ~60 parts.
Poses: idle sway, heavy walk (stone footsteps), drill / smash (rock cracks, small chips, impact puff), ore flying into
the sack, waiting idle, sack emptying on collect. Sounds: footsteps, impacts, rock break, pickup. Pooled, near only.

## Automated Miner + Ore Cleaner
- **Auto Miner** (`AutoMiner`, the drill arch from the concept): a new machine (MachineData, `Behaviour = "Miner"`,
  no intake, 2x2). Every *T* seconds it makes one dirty ore from the **deepest floor its owner can reach**
  (`NightShiftConfig.floorFor`), with the owner's luck, no secret ores. Billboard: `Mining… 5` countdown (Job bar).
- It works only with an **Ore Cleaner directly in front of its output** (the existing direct hand-over). No cleaner →
  status "Needs an Ore Cleaner", the timer waits (nothing is made, nothing is lost). The ore is handed over on the
  server with no physics part; the client animates it sliding down a short glowing chute between the two machines.
- **Ore Cleaner** = the Cleaning Plant, retuned: 3 s, its Quality upgrades stay. Output: into a belt or machine in
  front if there is one (old setups keep working), otherwise **straight into the Ore Pen** with a short fly-to-pen
  effect. Pen full → it holds up to 4, then the miner pauses ("Ore Pen full").
- Speeds are explicit tables in config (no Bellows on these two): miner 8 / 7 / 6 / 5 / 4 / 3 s, cleaner
  3.0 / 2.5 / 2.0 / 1.5 / 1.0 s. Upgrades are per machine type in the Tech shop (how all machine upgrades work today).
- At most `MaxMiners = 5` per plot (like the droppers' limit). Offline: on join, cycles for `min(away, cap)` seconds
  (cap = the podiums' offline hours), up to the pen's room, one summary toast.
- Results: no popups. A batched toast every ~6 s ("Auto Miner: +3 → Ore Pen: Iron (Clean), Copper (Pristine), Coal")
  and a short history (last 20) in the miner's upgrade window.

## Removal (owner: replaced by the above)
Droppers x7, Money Laser, DropperService / Config / builders / shop view, the DROPPERS showroom (→ GOLEM WORKS);
Furnace + tiers, Alloy Furnace, Crusher, Crystal Extractor, their FX / icons / build groups; quests Smelt / WSmelt,
ingot XP, `Stats.IngotsSmelted`; Night Shift's offline line (Raw → Plant → Crusher → Furnace) re-based on miners; the
starter kit (Furnace + Crusher → Auto Miner + Ore Cleaner); podium "kept income" from droppers. Item kinds Ingot,
Alloy, Crushed and Drop go; migration v19 removes the machines and turns leftover ingots / crushed ore into coins at
their sell value (Studio saves only). Map change → `WorldBuilder.Version` bump.

## Start values (all in config; the owner set the prices on 2026-11-30, the rest is calibrated in Phase 9)
| Thing | Value |
|---|---|
| Golem Worker price (1st…6th) | **250K** / 4M / 60M / 900M / 12B / 150B (owner: the first one 250K, then up) |
| Sack capacity / upgrade price | L1 25 (free) · L2 50: 100K · L3 100: 5M · L4 200: 250M (owner: keep) |
| Golem walk / drill | 12 studs/s · 5 s per ore |
| Auto Miner | **300K** (owner), max 5 · speed L2-L6: 200K / 3M / 50M / 800M / 12B |
| Ore Cleaner (Cleaning Plant) | **100K** (owner) · speed L2-L5: 100K / 2M / 40M / 600M · Quality as today |
| +2 Golem Slots pass | **50 R$** (owner's yes; not part of the Forgemaster's Pass) |

## Phases (each: build → Lune tests → `bash tools/check.sh` → QA review → commit → Czech summary + pictures)
1. ✔ Inspect (this file).
2. Workers: WorkerConfig, `data.Workers` + migration v19, buying, the `GolemPad` in build mode, slot limit, save / load.
3. Pad + console + window: pick a mine, keep the choice, change it.
4. Trips: WorkerLogic timeline, routes, deposits, client golems walking / drilling, coming home full.
5. Sack upgrades, collecting into the pen, offline catch-up, edge cases.
6. Auto Miner (timer, ore roll, upgrades, needs-cleaner status).
7. Ore Cleaner retune + pen output + chute animation.
8. The chain end to end + batched results + history.
9. Removal of droppers / smelters / crusher / extractor, the lobby shop swap, balance sim, security + performance QA
   (many golems, many machines, 8 players), the +2 slots pass (MonetizationConfig is being edited by another chat
   right now: wait for it to land).
10. Polish: animations, VFX, sounds, UI feedback, error texts.

## Notes for whoever continues
- Another chat has uncommitted work in this checkout (MonetizationConfig, StoreConfig, StoreView, GolemConfig,
  StarterPackService, HoverboardService and 3 specs). Never stage those files with this work; `git add` by path only.
- docs/HANDOFF.md and CLAUDE.md say save Version 3 / 9: it is 18 today, this work makes it 19.
