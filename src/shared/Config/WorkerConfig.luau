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

-- the golem's walk (studs / second: the client's pace where a route allows it) and the
-- seconds one ore takes to drill
WorkerConfig.WalkSpeed = 12
WorkerConfig.DrillSeconds = 5

--[[
	The mines a golem works in: MineFloors' floors by Id. WalkSeconds is the
	one way trip from home to its deposit (the same for every plot, so the
	server needs no positions and offline time is exact; each client paces
	its golem along the real route to fit it). Floors 4-6 are reached by the
	elevator from the quarry's stop (Ride = true: the golem rides down).
	Anchors are the floor-local Entrance / Gate / Elevator points of the
	owner's dioramas (World/Mine/DioramaData, tests/Workers.spec checks they
	match), the golems' own deposits sit DepositDepth studs past the Gate
	(toward the floor's back), DepositRadius round it.
]]
export type Mine = {
	Id: string,
	WalkSeconds: number,
	Ride: boolean,
	Entrance: Vector3,
	Gate: Vector3,
	Elevator: Vector3,
}
WorkerConfig.Mines = {
	{ Id = "Quarry", WalkSeconds = 30, Ride = false, Entrance = Vector3.new(0, -0.14, 46), Gate = Vector3.new(-20, -0.15, 10), Elevator = Vector3.new(-15, 0.17, 52) },
	{ Id = "EmberCaves", WalkSeconds = 40, Ride = false, Entrance = Vector3.new(0, 0.11, 50), Gate = Vector3.new(0, 0.2, 44), Elevator = Vector3.new(-20.79, 0.14, 47.67) },
	{ Id = "DeepHollow", WalkSeconds = 52, Ride = false, Entrance = Vector3.new(0, 2.3, 46), Gate = Vector3.new(0, 2.22, 49), Elevator = Vector3.new(-30.25, 2.46, 46.99) },
	{ Id = "SunkenPalace", WalkSeconds = 36, Ride = true, Entrance = Vector3.new(0, 0.94, 46), Gate = Vector3.new(0, 0.11, 38), Elevator = Vector3.new(-27.75, 0.75, 32.07) },
	{ Id = "StormglassRift", WalkSeconds = 38, Ride = true, Entrance = Vector3.new(0, 0.75, 52), Gate = Vector3.new(0, 0.74, 42), Elevator = Vector3.new(-31.75, 0.31, 31) },
	{ Id = "HeartstoneCore", WalkSeconds = 40, Ride = true, Entrance = Vector3.new(0, 0.08, 61), Gate = Vector3.new(0, -0.06, 47), Elevator = Vector3.new(-3.23, 0.24, 56) },
} :: { Mine }
WorkerConfig.MineById = {} :: { [string]: Mine }
for _, mine in WorkerConfig.Mines do
	WorkerConfig.MineById[mine.Id] = mine
end
WorkerConfig.DepositDepth = 12
WorkerConfig.DepositRadius = 7
WorkerConfig.DepositSpots = 12 -- spots round a floor's deposit centre (golems spread out)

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
	-- WorkerAction answers (WorkerService)
	BadGolem = "That golem isn't yours",
	NoPad = "Place its Golem Pad on your plot first",
	NoMine = "Pick a mine for it first",
	MineLocked = "You haven't unlocked that mine yet",
	Busy = "It is out working",
	NotHome = "Wait until it is home",
	SackFull = "Its sack is full: collect the ore first",
	Empty = "Its sack is empty",
	PenFull = "Your Ore Pen is full",
	NoCoins = "Not enough coins",
	MaxSack = "Its sack is already the biggest",
	Stale = "Try again",
	NoSlot = "Only your golem slots can work: this one rests",
} :: { [string]: string }

-- the WorkerAction ops (WorkerService)
WorkerConfig.Ops = { "SetFloor", "Send", "Recall", "Collect", "UpgradeSack" }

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

-- The price of the next sack level after `level`, or nil at the top.
function WorkerConfig.sackPrice(level: any): number?
	local next = WorkerConfig.Sacks[WorkerConfig.sackLevel(level) + 1]
	return if next then next.Price else nil
end

-- The one way walk of a trip to `floorId` (0 for a floor no golem works in).
function WorkerConfig.walkSeconds(floorId: any): number
	local mine = if type(floorId) == "string" then WorkerConfig.MineById[floorId] else nil
	return if mine then mine.WalkSeconds else 0
end

return WorkerConfig
