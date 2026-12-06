--[[
	Golem Workers (owner 2026-11-29, docs/plans/GOLEM_WORKERS_PLAN.md): big
	mossy stone golems a player buys, places on their plot on a Golem Pad
	and sends into one of their mines. They walk there, drill their own
	deposits, fill their sack and come home to wait until the player
	collects the ore. NOT the pet golems (GolemConfig, data.Golems): a
	separate worker type with its own save (data.Workers) and remote.

	- Owning: a golem is bought in the Tech shop as the machine `MachineId`
	  ("GolemPad"), one per buy, for Prices[owned + 1] (it climbs with the
	  golems you own; owner 2026-11-30: the first one 250K). The pad goes
	  into the build inventory. The pad ledger (placed + inventory) IS the
	  number of golems owned (WorkerLogic.owned); every owned golem has one
	  record in data.Workers.List (WorkerLogic.reconcile keeps the two equal
	  and never deletes a record).
	- Slots: BaseSlots golems, + PassSlots with the "+2 Golem Slots" game
	  pass (perk PassPerk, 50 R$). A buy past your slots is refused
	  ("NoGolemSlots"), so is placing a pad past them ("WorkerLimit"); a pad
	  already placed past them (a refunded pass) stays, but its golem can't
	  be sent to work.
	- The sack (the worker's own backpack; "Backpack" is the player's pack
	  system): Sacks[level] = capacity + the price of that level (level 1 is
	  free with the golem). Upgraded per golem.

	Saved as data.Workers = { List = { Record } } (WorkerLogic):
	  Record = { Id = 1..MaxWorkers (unique; the pad's entry C names it),
	             Sack = level 1..#Sacks, Floor = MineFloors Id or "" (none),
	             Load = { [ItemData.storageKey] = count }, State = States,
	             Since = os.time() the state began, Seed, Luck }
	A golem is "placed" when a placed GolemPad entry's C is its Id (derived,
	never stored), so the two can't drift.
]]

local WorkerConfig = {}

-- the machine id of the Golem Pad (MachineData), bought = one golem
WorkerConfig.MachineId = "GolemPad"
-- the MachineData Behaviour of the pad (Placement's slot cap, WorkerService)
WorkerConfig.Behaviour = "Worker"
-- golems without the pass / added by the pass
WorkerConfig.BaseSlots = 4
WorkerConfig.PassSlots = 2
-- the game pass's perk (Perks.has(player, PassPerk); MonetizationConfig adds the pass)
WorkerConfig.PassPerk = "WorkerSlots"
-- the price of golem n (index = the golem you buy: 1 = your first). Owner 2026-11-30:
-- the first one 250K, then up. Its length is the most golems a player can own.
WorkerConfig.Prices = { 250e3, 4e6, 60e6, 900e6, 12e9, 150e9 } :: { number }
WorkerConfig.MaxWorkers = #WorkerConfig.Prices
-- the highest golem Id a save may hold (WorkerLogic.clean / reconcile). Fixed and well
-- above MaxWorkers on purpose: a shorter price list must never delete golems players own.
WorkerConfig.MaxRecordId = 32

-- the sack per level: capacity (ores) and the price of buying that level (level 1
-- comes with the golem). Owner 2026-11-30: keep these.
export type Sack = { Capacity: number, Price: number }
WorkerConfig.Sacks = {
	{ Capacity = 25, Price = 0 },
	{ Capacity = 50, Price = 100e3 },
	{ Capacity = 100, Price = 5e6 },
	{ Capacity = 200, Price = 250e6 },
} :: { Sack }

-- the golem's walk (studs / second) and the seconds one ore takes to drill (Phase 4)
WorkerConfig.WalkSpeed = 12
WorkerConfig.DrillSeconds = 5

export type State = "Idle" | "ToMine" | "Mining" | "Returning" | "Waiting"
WorkerConfig.States = {
	Idle = "Idle", -- on its pad, free (it may still hold ore to collect)
	ToMine = "ToMine", -- walking to its mine
	Mining = "Mining", -- drilling its deposit
	Returning = "Returning", -- sack full (or called back): walking home
	Waiting = "Waiting", -- home with a full sack, waiting for you
} :: { [string]: State }

-- shown names and texts
WorkerConfig.Name = "Golem Worker"
WorkerConfig.PadName = "Golem Pad"
WorkerConfig.SackName = "Sack"

-- reason codes (WorkerAction answers, the shop, build mode) -> text for the player
WorkerConfig.Reasons = {
	NoGolemSlots = "All your golem slots are used",
	WorkerLimit = "All your golem slots are used",
	MaxGolems = "You have every golem there is", -- the shop: past the last price
} :: { [string]: string }

-- How many golems a player may own and place.
function WorkerConfig.slots(hasPass: boolean): number
	return WorkerConfig.BaseSlots + (if hasPass then WorkerConfig.PassSlots else 0)
end

-- The price of the next golem for someone who owns `owned`, or nil at the top.
function WorkerConfig.priceOf(owned: number): number?
	local n = if type(owned) == "number" and owned == owned then math.max(0, math.floor(owned)) else 0
	return WorkerConfig.Prices[n + 1]
end

-- A sack level made whole (1..#Sacks; junk is 1).
function WorkerConfig.sackLevel(level: any): number
	local n = if type(level) == "number" and level == level then math.floor(level) else 1
	return math.clamp(n, 1, #WorkerConfig.Sacks)
end

-- The ores a sack of `level` holds.
function WorkerConfig.capacity(level: any): number
	return WorkerConfig.Sacks[WorkerConfig.sackLevel(level)].Capacity
end

-- "Golem Slots: 3 / 4"
function WorkerConfig.slotsText(owned: number, slots: number): string
	return `Golem Slots: {owned} / {slots}`
end

return WorkerConfig
