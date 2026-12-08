--[[
	Golem Workers (owner 2026-11-29, docs/plans/GOLEM_WORKERS_PLAN.md): big
	mossy stone golems a player buys, places on their plot on a Golem Pad
	and sends into one of their mines. They walk there, drill their own
	deposits, fill their sack and come home to wait until the player
	collects the ore. NOT the pet golems (GolemConfig, data.Golems): a
	separate worker type with its own save (data.Workers) and remote.

	- Rarities (owner 2026-12-06, his yes to the proposal): Kinds, from the
	  plain Stone golem up to the Royal one. Each kind is its own Golem Pad
	  machine in the Tech shop (Machine), one per buy, for its own Price
	  (money only); a better kind drills faster (DrillSeconds), walks faster
	  (Walk: the trip's WalkSeconds divided by it) and finds rarer ore (Luck:
	  the owner's ore luck times 1 + Luck). Only the sack is upgraded.
	- Owning: the pad ledger (every Golem Pad of a kind, placed + in the
	  build inventory) IS the number of golems of that kind owned
	  (WorkerLogic.owned / ownedOf); every owned golem has one record in
	  data.Workers.List of its Kind (WorkerLogic.reconcile keeps the two
	  equal, kind by kind, and never deletes a record). Selling a golem
	  (WorkerAction "Sell") pays back SellShare of its kind's price and takes
	  its pad and record away.
	- Slots: BaseSlots golems, + PassSlots with the "+2 Golem Slots" game
	  pass (perk PassPerk, 50 R$). A buy past your slots is refused
	  ("NoGolemSlots"), so is placing a pad past them ("WorkerLimit"); a pad
	  already placed past them (a refunded pass) stays, but its golem can't
	  be sent to work.
	- The sack (the worker's own backpack; "Backpack" is the player's pack
	  system): Sacks[level] = capacity + the price of that level (level 1 is
	  free with the golem). Upgraded per golem.

	Saved as data.Workers = { List = { Record } } (WorkerLogic):
	  Record = { Id = 1..MaxRecordId (unique; the pad's entry C names it),
	             Kind = Kinds Id (its pad's kind),
	             Sack = level 1..#Sacks, Floor = MineFloors Id or "" (none),
	             Load = { [ItemData.storageKey] = count }, State = States,
	             Since = os.time() the state began, Seed, Luck }
	A golem is "placed" when a placed GolemPad entry's C is its Id (derived,
	never stored), so the two can't drift.
]]

local WorkerConfig = {}

-- the machine id of the Stone golem's pad (MachineData; the first kind's Machine)
WorkerConfig.MachineId = "GolemPad"
-- the MachineData Behaviour of every golem's pad (Placement's slot cap, WorkerService)
WorkerConfig.Behaviour = "Worker"
-- golems without the pass / added by the pass
WorkerConfig.BaseSlots = 4
WorkerConfig.PassSlots = 2
-- the game pass's perk (Perks.has(player, PassPerk); MonetizationConfig adds the pass)
WorkerConfig.PassPerk = "WorkerSlots"
-- the most golems a player can work with (every slot)
WorkerConfig.MaxWorkers = WorkerConfig.BaseSlots + WorkerConfig.PassSlots
-- the highest golem Id a save may hold (WorkerLogic.clean / reconcile). Fixed and well
-- above MaxWorkers on purpose: a change of the slots must never delete golems players own.
WorkerConfig.MaxRecordId = 32
-- a sold golem pays back this share of its kind's price (owner 2026-12-06: "Prodat za 50 %")
WorkerConfig.SellShare = 0.5

--[[
	The golem kinds (owner 2026-12-06, his yes to the proposal: names, looks, prices,
	"money only", "rarer ore too"). Look = WorkerBuilder.Looks (nil: the mossy stone).
]]
export type Kind = {
	Id: string,
	Machine: string, -- its Golem Pad's machine id
	Name: string,
	Price: number,
	DrillSeconds: number, -- one ore
	Walk: number, -- walk speed: the trip's WalkSeconds / Walk
	Luck: number, -- extra ore luck: the owner's luck x (1 + Luck)
	Look: string?,
}
WorkerConfig.Kinds = {
	{ Id = "Stone", Machine = "GolemPad", Name = "Stone Golem", Price = 250e3, DrillSeconds = 5, Walk = 1, Luck = 0 },
	{ Id = "Lava", Machine = "GolemPadLava", Name = "Lava Golem", Price = 5e6, DrillSeconds = 4, Walk = 1.25, Luck = 0.1, Look = "Lava" },
	{ Id = "Crystal", Machine = "GolemPadCrystal", Name = "Crystal Golem", Price = 100e6, DrillSeconds = 3, Walk = 1.5, Luck = 0.25, Look = "Crystal" },
	{ Id = "Royal", Machine = "GolemPadRoyal", Name = "Royal Golem", Price = 2.5e9, DrillSeconds = 2, Walk = 2, Luck = 0.5, Look = "Royal" },
} :: { Kind }
WorkerConfig.KindById = {} :: { [string]: Kind }
WorkerConfig.KindByMachine = {} :: { [string]: Kind }
for _, kind in WorkerConfig.Kinds do
	WorkerConfig.KindById[kind.Id] = kind
	WorkerConfig.KindByMachine[kind.Machine] = kind
end
WorkerConfig.DefaultKind = "Stone"

-- A kind by its Id (an unknown one: the Stone golem).
function WorkerConfig.kind(id: any): Kind
	return (if type(id) == "string" then WorkerConfig.KindById[id] else nil) or WorkerConfig.Kinds[1]
end

-- Is `machineId` a golem's pad (any kind)?
function WorkerConfig.isPadMachine(machineId: any): boolean
	return type(machineId) == "string" and WorkerConfig.KindByMachine[machineId] ~= nil
end

-- What selling a golem of `kindId` pays back.
function WorkerConfig.sellPrice(kindId: any): number
	return math.floor(WorkerConfig.kind(kindId).Price * WorkerConfig.SellShare)
end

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
WorkerConfig.DrillSeconds = 5 -- (the Stone golem's: each kind has its own, Kinds)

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
	MaxGolems = "You have every golem there is", -- the shop: past MaxRecordId golems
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
	CollectFirst = "Collect its ore before you sell it",
} :: { [string]: string }

-- the WorkerAction ops (WorkerService)
WorkerConfig.Ops = { "SetFloor", "Send", "Recall", "Collect", "UpgradeSack", "Sell" }

-- How many golems a player may own and place.
function WorkerConfig.slots(hasPass: boolean): number
	return WorkerConfig.BaseSlots + (if hasPass then WorkerConfig.PassSlots else 0)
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

-- The one way walk of a trip to `floorId` for a golem of `kindId` (0 for a floor no golem works
-- in): the mine's WalkSeconds / the kind's Walk, whole seconds (the trip's times are os.time()).
function WorkerConfig.walkSeconds(floorId: any, kindId: any?): number
	local mine = if type(floorId) == "string" then WorkerConfig.MineById[floorId] else nil
	if not mine then
		return 0
	end
	return math.max(1, math.floor(mine.WalkSeconds / WorkerConfig.kind(kindId).Walk + 0.5))
end

-- Seconds one ore takes a golem of `kindId`.
function WorkerConfig.drillSeconds(kindId: any): number
	return WorkerConfig.kind(kindId).DrillSeconds
end

return WorkerConfig
