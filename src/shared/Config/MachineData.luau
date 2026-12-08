--[[
	Placeable machines. Size = footprint in grid cells (X wide, Z deep) at
	rotation 0. Items go in by dropping or throwing them into the hopper on
	top, or by running a belt into any side except the output front (crates
	and Sell Chutes take every side). Results leave the front (the side
	facing the road at rotation 0), from the right front cell on 2-wide
	machines, straight into a machine standing there if it takes them.
	Grid maths (footprints, output cells, sides) lives in Machines/Grid.

	Design v2 (step 3, docs/plans/STEP3_PLAN.md): machines and their upgrades
	are bought in the Tech shop (EconomyConfig.TechShop). Upgrades are bought
	once per machine type and work on every placed machine of that type
	(saved in data.MachineUpgrades[machineId] = { Speed = level, Quality = level }):
	  Speed    every level takes SpeedPerLevel off the job time (speedMult)
	  Quality  Ore Cleaner only: the grade odds of QualityLevels[level + 1]
	  Tier     the Furnace only (owner 2026-10-24: one furnace for everything,
	           it changes as it is upgraded): level 1..3 turns every furnace
	           of the player into the next of Tiers (Brick, Blast, Plasma:
	           its time, power, batch and look); MachineData.info(id, tier)
	           is the machine as it works at a tier
	The Auto Cleaner is shown as "Ore Cleaner" (the Cleaning Plant until 2026-11-30; its Id stays "AutoCleaner").
	The Iron Box and the pen's sorting billboard sort clean ore by
	data.KeepMode and data.KeepList (MachineData.Keep, MachineData.keeps).
]]

local GameConfig = require(script.Parent.GameConfig)
local OreData = require(script.Parent.OreData)
local SecretOreConfig = require(script.Parent.SecretOreConfig)
local DropperConfig = require(script.Parent.DropperConfig)
local WorkerConfig = require(script.Parent.WorkerConfig)
local Format = require(script.Parent.Parent.Util.Format)
local Rarity = require(script.Parent.Rarity)

-- Machine upgrade prices, level 1 first (index = the level you buy).
export type UpgradePrices = { Speed: { number }?, Quality: { number }?, Tier: { number }?, Capacity: { number }? }

-- A tier of a machine (the Furnace's Brick / Blast / Plasma): what changes from the machine as listed.
export type Tier = {
	Id: string, -- "Brick" | "Blast" | "Plasma"
	Name: string, -- shown name at this tier
	Look: string, -- the KitMachines model it looks like (its own retired machine)
	Time: number,
	Power: number?,
	Batch: number?,
}

export type Machine = {
	Id: string,
	Name: string,
	Description: string,
	Size: { number }, -- { cellsX, cellsZ }
	Price: number,
	Category: string, -- "Processing" | "Storage" | "Logistics" | "Selling" | "Power" | "Droppers" | "Workers"
	Order: number,
	Accepts: { [string]: boolean }?, -- item kinds the intake accepts
	Time: number?, -- seconds per item (before speed upgrades)
	Output: string?, -- item kind produced
	OutputCount: number?,
	MaxGrade: string?, -- grade cap of GradeChances rolls (nil = Flawless)
	IsConveyor: boolean?,
	SlotFree: boolean?, -- doesn't use a machine slot (conveyors use conveyor slots)
	LoadText: string?, -- ActionText of the "Put In" prompt (shown while you carry something)
	LoadMax: number?, -- items one "Put In" press loads (nil: IntakeService's 64)
	WrongHint: string?, -- toast when the machine refuses an item
	ConveyorFaces: ("All" | "NoFront")?, -- sides a belt can feed (nil = belts never feed it)
	AcceptsForeign: boolean?, -- takes items owned by other players
	GradeChances: { [string]: number }?, -- output grade odds without upgrades (Cleaning Plant: QualityLevels[1])
	QualityLevels: { { [string]: number } }?, -- grade odds per Quality level (index = level + 1, Cleaning Plant)
	Upgrades: UpgradePrices?, -- Tech shop upgrades of this machine type (nil = none)
	Retired: boolean?, -- design v2 removed it: not sold, migrations take it off plots
	NotSold: boolean?, -- no longer sold, but the ones players have still work and can be placed
	-- the machine roster (docs/plans/MACHINES_PLAN.md, MACHINES_GAME_PLAN.md):
	Behaviour: string?, -- server behaviour of machines that are not plain processors:
	-- "Alloy" | "Splitter" | "Sorter" | "RobotArm" | "SellBox" | "Generator" | "Pole" | "Platform"
	-- | "Dropper" | "Laser" (Drops on the belts, DropperConfig / DropperService)
	-- | "Feeder" (the Ore Feeder: holds the ore you put in, feeds it out of its front: FeederService)
	-- | "Worker" (the Golem Pad: a Golem Worker's home, WorkerConfig / WorkerService)
	NoIntake: boolean?, -- no hopper / intake (generators, poles, the robot arm)
	SideOutputs: boolean?, -- results leave the left / right side (OutputL / OutputR), not the front
	Inputs: number?, -- items one job takes (Alloy Furnace: 2 ingots of different ores)
	Batch: number?, -- queued items one job works at once, each giving its own output (Plasma Furnace: 2)
	GradeUpChance: number?, -- Polisher: chance the output is one grade better
	ShardChance: number?, -- Crystal Extractor: chance a job also gives a crystal shard
	SpeedMult: number?, -- belts: speed multiplier (Express Conveyor)
	Power: number?, -- power used on a powered network (nil / 0 = needs none)
	PowerOut: number?, -- generators: power made at Speed level 0
	IsPole: boolean?, -- power pole: links poles, generators and machines in reach; uses a belt slot
	-- platforms (docs/plans/PLATFORMS_PLAN.md): a sloped belt (IsConveyor) between the
	-- ground and a deck: "Up" (Belt Lift: its front end is up at the deck) or "Down"
	-- (Slide: its back end is up at the deck)
	Slope: ("Up" | "Down")?,
	Tiers: { Tier }?, -- the Tier upgrade's steps (level 1 = Tiers[1]), the Furnace only
	Tier: number?, -- set on MachineData.info's tier copies: the tier they are (1..#Tiers)
	Look: string?, -- set on tier copies: the KitMachines model they look like
	-- explicit job seconds per Speed level (index = level + 1; the owner's tables for the
	-- Auto Miner and the Ore Cleaner, 2026-11-29): processTime reads these, no Bellows
	SpeedTimes: { number }?,
	-- the Ore Cleaner: a finished item with nothing (no belt, no machine) in front goes
	-- straight into the owner's Ore Pen (MachineService.setPenSink), else it waits
	PenSink: boolean?,
}

local MachineData = {}

local FURNACE_HINT = "Furnaces melt CLEAN or CRUSHED ore. Clean dirty ore at your Cleaning Station first!"
-- The Furnace takes crushed ore only (owner 2026-10-24: the Crusher comes first).
local CRUSH_HINT = "The Furnace melts CRUSHED ore. Put clean ore through your Crusher first!"

-- Base upgrade price curves (exponential: players must not get everything at
-- once). Each machine scales them (cheap machines cheaper, big ones dearer).
-- Balance option 3 (owner's YES, 2026-10-20; docs/BALANCE_SIM.md): the Tech
-- upgrades are goals across the whole journey, not pocket change. A typical
-- player (sim, with the floors' real tables): Auto Cleaner Speed I ~25 min,
-- Quality I ~45 min, II ~1h20, III ~2h35, IV ~3h20-5h; Quality V and the top
-- Speed levels of the big machines are goals past blaster 10. Each machine
-- keeps its factor on these base curves (scaled).
-- (owner 2026-11-07: machines and their upgrades cost twice as much: MachineData.PriceMult
-- below, on the machines you can buy; the curves stay, so refunds of retired machines don't change)
local SPEED_CURVE = { 20000, 400000, 8e6, 150e6, 2.5e9 }
local QUALITY_CURVE = { 50000, 2e6, 50e6, 600e6, 6e9 }

local function scaled(curve: { number }, factor: number): { number }
	local list = {}
	for i, price in curve do
		list[i] = math.floor(price * factor + 0.5)
	end
	return list
end

-- Cleaning Plant grade odds per Quality level 0..5 (each adds up to 1).
local QUALITY_LEVELS: { { [string]: number } } = {
	{ Rough = 0.6, Clean = 0.4 },
	{ Rough = 0.5, Clean = 0.45, Pristine = 0.05 },
	{ Rough = 0.3, Clean = 0.5, Pristine = 0.2 },
	{ Rough = 0.15, Clean = 0.45, Pristine = 0.35, Flawless = 0.05 },
	{ Rough = 0.05, Clean = 0.35, Pristine = 0.45, Flawless = 0.15 },
	{ Clean = 0.2, Pristine = 0.5, Flawless = 0.3 },
}

MachineData.List = {
	{
		Id = "CleaningStation",
		Name = "Cleaning Station",
		Description = "Spray the dirt off raw ore by hand. The better you clean, the more it's worth.",
		Size = { 3, 2 },
		Price = 250,
		Category = "Processing",
		Order = 2,
		Accepts = { Raw = true },
	},
	{
		Id = "StorageCrate",
		Retired = true, -- design v2 (see MachineData.Retired)
		Name = "Storage Crate",
		Description = "Adds 60 item spaces to your storage (all crates share one store). Drop items in, take them out any time.",
		Size = { 2, 2 },
		Price = 150,
		Category = "Storage",
		Order = 90,
		Accepts = { Raw = true, Clean = true, Crushed = true, Ingot = true, Gear = true },
		LoadText = "Store Items",
		ConveyorFaces = "All",
	},
	{
		-- the one furnace for everything (its Id stays "ClayFurnace": every save has one)
		Id = "ClayFurnace",
		-- the Auto Miner + Ore Cleaner replaced it (owner 2026-11-29): no longer sold; the game
		-- isn't out, so nobody has one (its code stays for old Studio saves and the tests)
		NotSold = true,
		Name = "Furnace",
		Description = "Smelts crushed ore into ingots. Upgrade it: Brick, Blast, then Plasma (two at once).",
		Size = { 2, 2 },
		Price = 500,
		Category = "Processing",
		Order = 3,
		Accepts = { Crushed = true },
		Time = 6,
		Output = "Ingot",
		OutputCount = 1,
		LoadText = "Smelt Ore",
		WrongHint = CRUSH_HINT,
		ConveyorFaces = "NoFront",
		-- Tier prices: what the Brick / Blast / Plasma Furnaces cost (every furnace of the player turns)
		Upgrades = { Speed = scaled(SPEED_CURVE, 0.5), Tier = { 6000, 30000, 5000000 } },
		Tiers = {
			-- no power at Brick (review 10-24: unpowered it would be slower than clay); power from Blast up
			{ Id = "Brick", Name = "Brick Furnace", Look = "BrickFurnace", Time = 4 },
			{ Id = "Blast", Name = "Blast Furnace", Look = "BlastFurnace", Time = 2.5, Power = 20 },
			{ Id = "Plasma", Name = "Plasma Furnace", Look = "PlasmaFurnace", Time = 2.5, Power = 60, Batch = 2 },
		},
	},
	{
		Id = "Crusher",
		-- the Auto Miner + Ore Cleaner replaced it (owner 2026-11-29): no longer sold; the game
		-- isn't out, so nobody has one (its code stays for old Studio saves and the tests)
		NotSold = true,
		Name = "Crusher",
		Description = "Crushes 1 clean ore into 2 piles: twice the ingots.",
		Size = { 2, 2 },
		Price = 1500,
		Category = "Processing",
		Order = 4,
		Accepts = { Clean = true },
		Time = 3,
		Output = "Crushed",
		OutputCount = 2,
		LoadText = "Crush Ore",
		WrongHint = "The Crusher only takes CLEAN ore.",
		ConveyorFaces = "NoFront",
		Upgrades = { Speed = scaled(SPEED_CURVE, 1) },
	},
	{
		Id = "Anvil",
		Retired = true, -- design v2 (see MachineData.Retired)
		Name = "Anvil",
		Description = "Hammer ingots of one ore into gear, the most valuable items in Terra.",
		Size = { 2, 2 },
		Price = 600,
		Category = "Processing",
		Order = 91,
		Accepts = { Ingot = true },
		WrongHint = "The Anvil only takes INGOTS of one ore. Smelt ore in a Furnace first!",
		ConveyorFaces = "NoFront",
	},
	{
		Id = "AutoCleaner",
		-- the Ore Cleaner (owner 2026-11-29: the Automated Miner's cleaner; the Cleaning
		-- Plant before, its Id stays): 3 s a dirty ore, upgraded down to 1 s (SpeedTimes),
		-- its Quality as before; with nothing in front it puts the clean ore straight into
		-- the Ore Pen (PenSink). Owner 2026-11-30: 100K (PriceKept).
		Name = "Ore Cleaner",
		Description = "Cleans dirty ore by itself, from an Auto Miner or a belt. Nothing in front: the clean ore goes into your Ore Pen. Upgrades: faster, better.",
		Size = { 2, 2 },
		Price = 100e3,
		Category = "Processing",
		Order = 6,
		Accepts = { Raw = true },
		Time = 3,
		SpeedTimes = { 3, 2.5, 2, 1.5, 1 },
		PenSink = true,
		Output = "Clean",
		OutputCount = 1,
		LoadText = "Auto-Clean",
		WrongHint = "The Ore Cleaner only takes DIRTY ore.",
		ConveyorFaces = "NoFront",
		GradeChances = QUALITY_LEVELS[1],
		QualityLevels = QUALITY_LEVELS,
		Upgrades = { Speed = { 100e3, 2e6, 40e6, 600e6 }, Quality = scaled(QUALITY_CURVE, 2) },
	},
	{
		Id = "IronBox",
		Name = "Iron Box",
		Description = "Shows what comes out of your Ore Cleaner. Clean ore you keep goes to your Ore Pen, everything else rolls out the front onto your belts.",
		Size = { 2, 2 },
		Price = 12000,
		Category = "Processing",
		Order = 5,
		-- only clean ore is kept or sent on by the player's setting; dirty ore,
		-- crushed ore and ingots always pass on (MachineData.keeps)
		Accepts = { Raw = true, Clean = true, Crushed = true, Ingot = true },
		-- seconds to show and sort one item before upgrades: long enough that every
		-- Speed level still counts with full Bellows (0.2 x 4 s = 0.8 s > MinProcessTime)
		Time = 4,
		LoadText = "Sort",
		WrongHint = "The Iron Box sorts ore, crushed ore and ingots.",
		ConveyorFaces = "NoFront",
		Upgrades = { Speed = scaled(SPEED_CURVE, 1) },
	},
	{
		Id = "SellChute",
		Retired = true, -- design v2 (see MachineData.Retired)
		Name = "Sell Chute",
		Description = "Sells anything that drops in and pays the item's owner, the same as Tobin.",
		Size = { 1, 1 },
		Price = 1200,
		Category = "Selling",
		Order = 92,
		Accepts = { Raw = true, Clean = true, Crushed = true, Ingot = true, Gear = true },
		LoadText = "Sell Items",
		ConveyorFaces = "All",
		AcceptsForeign = true,
	},
	{
		Id = "BlastFurnace",
		Name = "Blast Furnace",
		Description = "A roaring furnace: smelts much faster than clay.",
		Size = { 3, 3 },
		Price = 30000,
		Category = "Processing",
		Order = 92, -- retired: after everything sold
		Accepts = { Clean = true, Crushed = true },
		Time = 2.5,
		Output = "Ingot",
		OutputCount = 1,
		LoadText = "Smelt Ore",
		WrongHint = FURNACE_HINT,
		ConveyorFaces = "NoFront",
		Retired = true, -- the Furnace's tiers now (owner 2026-10-24); its look stays in KitMachines
		Upgrades = { Speed = scaled(SPEED_CURVE, 4) },
		Power = 20,
	},
	{
		Id = "Conveyor",
		Name = "Conveyor",
		Description = "Moves items in the direction of its arrows. You can walk through belts.",
		Size = { 1, 1 },
		Price = 25,
		Category = "Logistics",
		Order = 1,
		IsConveyor = true,
		SlotFree = true,
		-- the one belt (owner 2026-11-07): its levels speed up every belt of the
		-- player (MachineData.beltMult), bought at a belt; never x2 (PriceKept)
		Upgrades = { Speed = { 100000, 2000000 } },
	},
	{
		-- the Ore Feeder (owner 2026-11-07: "podavač", the same shape as the picture, steel +
		-- blue, automation): holds the ore you put in and feeds it to the belt in front, one
		-- every FeederSeconds; its Capacity levels hold more (MachineData.FeederCapacity)
		Id = "OreFeeder",
		Name = "Ore Feeder",
		Description = "Holds the ore you put in and feeds it to the belt in front of it, one by one, so your line runs on its own.",
		Size = { 2, 2 },
		Price = 50000000,
		Category = "Logistics",
		Order = 7, -- (a free whole number: the build tray's LayoutOrder)
		Accepts = { Raw = true, Clean = true, Crushed = true },
		Behaviour = "Feeder",
		LoadText = "Put In Ore",
		LoadMax = 1000,
		WrongHint = "The Ore Feeder takes ore: dirty, clean or crushed. A SECRET ore you clean yourself.",
		Upgrades = { Capacity = { 500000000, 5000000000, 50000000000 } },
	},
	-- the machine roster (owner 2026-10-17; prices, times and power are
	-- Claude's proposals, docs/plans/MACHINES_GAME_PLAN.md)
	{
		Id = "ExpressConveyor",
		Name = "Express Conveyor",
		Description = "A belt twice as fast as the normal one.",
		Size = { 1, 1 },
		Price = 150,
		Category = "Logistics",
		Order = 8,
		IsConveyor = true,
		SlotFree = true,
		SpeedMult = 2,
		-- owner 2026-11-07: one belt with levels instead; the Express belts players
		-- have keep their speed and can still be placed
		NotSold = true,
	},
	{
		Id = "Splitter",
		Name = "Splitter",
		Description = "Sends items to the left and to the right, one after the other.",
		Size = { 1, 1 },
		Price = 3000,
		Category = "Logistics",
		Order = 12,
		Accepts = { Raw = true, Clean = true, Crushed = true, Ingot = true, Alloy = true, Drop = true },
		Behaviour = "Splitter",
		SideOutputs = true,
		LoadText = "Split",
		WrongHint = "The Splitter can't take that.",
		ConveyorFaces = "NoFront",
		Upgrades = { Speed = scaled(SPEED_CURVE, 0.5) },
	},
	{
		Id = "Sorter",
		Name = "Sorter",
		Description = "Sends ore of the chosen rarity and better to the right, everything else to the left.",
		Size = { 1, 1 },
		Price = 8000,
		Category = "Logistics",
		Order = 13,
		Accepts = { Clean = true, Crushed = true, Ingot = true, Alloy = true },
		Behaviour = "Sorter",
		SideOutputs = true,
		LoadText = "Sort",
		WrongHint = "The Sorter can only read cleaned ore: dirty ore hides its rarity.",
		ConveyorFaces = "NoFront",
		Power = 2,
		Upgrades = { Speed = scaled(SPEED_CURVE, 0.8) },
	},
	{
		Id = "BrickFurnace",
		Name = "Brick Furnace",
		Description = "The normal furnace: faster than clay, cheaper than a Blast Furnace.",
		Size = { 2, 2 },
		Price = 6000,
		Category = "Processing",
		Order = 91, -- retired: after everything sold
		Accepts = { Clean = true, Crushed = true },
		Time = 4,
		Output = "Ingot",
		OutputCount = 1,
		LoadText = "Smelt Ore",
		WrongHint = FURNACE_HINT,
		ConveyorFaces = "NoFront",
		Power = 10,
		Retired = true, -- the Furnace's tiers now (owner 2026-10-24); its look stays in KitMachines
		Upgrades = { Speed = scaled(SPEED_CURVE, 1.5) },
	},
	{
		Id = "Polisher",
		Name = "Polisher",
		Description = "Polishes clean ore: half the time it comes out one grade better, up to Pristine (worth more on a podium). Flawless only comes from cleaning by hand.",
		Size = { 2, 2 },
		Price = 25000,
		Category = "Processing",
		Order = 15,
		Accepts = { Clean = true },
		Time = 4,
		Output = "Clean",
		OutputCount = 1,
		GradeUpChance = 0.5,
		MaxGrade = "Pristine", -- Flawless only by hand (owner, 2026-10-20: a belt loop must not polish everything Flawless)
		LoadText = "Polish Ore",
		WrongHint = "The Polisher only takes CLEAN ore.",
		ConveyorFaces = "NoFront",
		Power = 12,
		Upgrades = { Speed = scaled(SPEED_CURVE, 2) },
	},
	{
		Id = "RobotArm",
		Name = "Robot Arm",
		Description = "Takes finished items out of the machine behind it and puts them into the machine in front of it.",
		Size = { 1, 1 },
		Price = 20000,
		Category = "Logistics",
		Order = 16,
		Behaviour = "RobotArm",
		NoIntake = true,
		Power = 4,
		Upgrades = { Speed = scaled(SPEED_CURVE, 1.5) },
	},
	{
		Id = "SellBox",
		Name = "Sell Box",
		Description = "Sells whatever goes in to Tobin, straight from your factory.",
		Size = { 2, 2 },
		Price = 40000,
		Category = "Selling",
		Order = 17,
		Accepts = { Raw = true, Clean = true, Crushed = true, Ingot = true, Alloy = true, Drop = true },
		Behaviour = "SellBox",
		LoadText = "Sell",
		WrongHint = "The Sell Box can't sell that.",
		ConveyorFaces = "All",
	},
	{
		Id = "CrystalExtractor",
		-- the Auto Miner + Ore Cleaner replaced it (owner 2026-11-29): no longer sold; the game
		-- isn't out, so nobody has one (its code stays for old Studio saves and the tests)
		NotSold = true,
		Name = "Crystal Extractor",
		Description = "Shakes each crushed pile once: sometimes a crystal shard pops out (shards buy enchants).",
		Size = { 2, 2 },
		Price = 80000,
		Category = "Processing",
		Order = 18,
		Accepts = { Crushed = true },
		Time = 5,
		Output = "Crushed",
		OutputCount = 1,
		ShardChance = 0.15,
		LoadText = "Extract",
		WrongHint = "The Crystal Extractor only takes CRUSHED ore.",
		ConveyorFaces = "NoFront",
		Power = 15,
		Upgrades = { Speed = scaled(SPEED_CURVE, 3) },
	},
	{
		Id = "AlloyFurnace",
		-- the Auto Miner + Ore Cleaner replaced it (owner 2026-11-29): no longer sold; the game
		-- isn't out, so nobody has one (its code stays for old Studio saves and the tests)
		NotSold = true,
		Name = "Alloy Furnace",
		Description = "Melts two ingots of different ores into one alloy, worth more than both.",
		Size = { 3, 2 },
		Price = 150000,
		Category = "Processing",
		Order = 19,
		Accepts = { Ingot = true },
		Time = 5,
		Output = "Alloy",
		OutputCount = 1,
		Inputs = 2,
		Behaviour = "Alloy",
		LoadText = "Add Ingot",
		WrongHint = "The Alloy Furnace takes INGOTS: two of different ores make an alloy.",
		ConveyorFaces = "NoFront",
		Power = 30,
		Upgrades = { Speed = scaled(SPEED_CURVE, 5) },
	},
	{
		Id = "PlasmaFurnace",
		Name = "Plasma Furnace",
		Description = "The fastest furnace there is: smelts two at once.",
		Size = { 2, 2 },
		Price = 5000000,
		Category = "Processing",
		Order = 93, -- retired: after everything sold
		Accepts = { Clean = true, Crushed = true },
		Time = 2.5,
		Batch = 2,
		Output = "Ingot",
		OutputCount = 1,
		LoadText = "Smelt Ore",
		WrongHint = FURNACE_HINT,
		ConveyorFaces = "NoFront",
		Power = 60,
		Retired = true, -- the Furnace's tiers now (owner 2026-10-24); its look stays in KitMachines
		Upgrades = { Speed = scaled(SPEED_CURVE, 30) },
	},
	{
		Id = "PowerPole",
		Name = "Power Pole",
		Description = "Carries power: links to the poles near it and powers machines in its reach.",
		Size = { 1, 1 },
		Price = 500,
		Category = "Power",
		Order = 21,
		Behaviour = "Pole",
		NoIntake = true,
		IsPole = true,
		SlotFree = true,
	},
	{
		Id = "SolarPanel",
		Name = "Solar Panel",
		Description = "Free power from the sun. A little.",
		Size = { 2, 2 },
		Price = 4000,
		Category = "Power",
		Order = 22,
		Behaviour = "Generator",
		NoIntake = true,
		PowerOut = 15,
		Upgrades = { Speed = scaled(SPEED_CURVE, 0.8) },
	},
	{
		Id = "WindTurbine",
		Name = "Wind Turbine",
		Description = "More power, as long as the wind blows (it always does here).",
		Size = { 2, 2 },
		Price = 50000,
		Category = "Power",
		Order = 23,
		Behaviour = "Generator",
		NoIntake = true,
		PowerOut = 40,
		Upgrades = { Speed = scaled(SPEED_CURVE, 3) },
	},
	{
		Id = "FusionReactor",
		Name = "Fusion Reactor",
		Description = "A star in a jar: power for a whole factory.",
		Size = { 3, 3 },
		Price = 10000000,
		Category = "Power",
		Order = 24,
		Behaviour = "Generator",
		NoIntake = true,
		PowerOut = 200,
		Upgrades = { Speed = scaled(SPEED_CURVE, 40) },
	},
	{
		-- a sorter (Time, no Output): when its job ends ArtifactService's
		-- restorer takes the relic and the artifact goes into the collection
		Id = "RestorationTable",
		Name = "Restoration Table",
		Description = "Cleans dusty relics on its own: the artifact goes into your collection and your museum.",
		Size = { 2, 2 },
		Price = 75000,
		Category = "Processing",
		Order = 25,
		Accepts = { Relic = true },
		Time = 20,
		LoadText = "Clean Relic",
		WrongHint = "The Restoration Table only takes DUSTY RELICS.",
		ConveyorFaces = "NoFront",
		Power = 10,
		Upgrades = { Speed = scaled(SPEED_CURVE, 2) },
	},
	-- the second building level (owner's YES 2026-10-20, docs/plans/PLATFORMS_PLAN.md):
	-- a 2x2 deck on legs (DeckHeight up) that belts and machines stand on, flat
	-- belts run under it; the Belt Lift carries items up onto a deck, the Slide
	-- brings them down (both are belts: belt slots, a tilted Belt part)
	{
		Id = "Platform",
		Name = "Platform",
		Description = "A deck on legs one level up: belts and machines stand on it, belts can run under it.",
		Size = { 2, 2 },
		Price = 2500,
		Category = "Logistics",
		Order = 9,
		Behaviour = "Platform",
		NoIntake = true,
	},
	{
		Id = "BeltLift",
		Name = "Belt Lift",
		Description = "Carries items up onto a platform. Its top end goes against a platform's edge.",
		Size = { 1, 3 },
		Price = 150,
		Category = "Logistics",
		Order = 10,
		IsConveyor = true,
		SlotFree = true,
		Slope = "Up",
	},
	{
		Id = "Slide",
		Name = "Slide",
		Description = "Brings items down from a platform. Its top end goes against a platform's edge.",
		Size = { 1, 3 },
		Price = 150,
		Category = "Logistics",
		Order = 11,
		IsConveyor = true,
		SlotFree = true,
		Slope = "Down",
	},
	-- the Automated Miner (owner 2026-11-29, docs/plans/GOLEM_WORKERS_PLAN.md): a mossy
	-- stone arch with a drill (the owner's picture). Every SpeedTimes seconds it drills
	-- one dirty ore of the deepest floor its owner can reach and hands it to the Ore
	-- Cleaner standing right in front of it (MinerService); with no cleaner there it
	-- waits. Owner 2026-11-30: 300K (PriceKept), at most MaxMiners on a plot.
	{
		Id = "AutoMiner",
		Name = "Auto Miner",
		Description = "Drills an ore of your deepest mine every few seconds. Put an Ore Cleaner right in front of it: the clean ore goes into your Ore Pen.",
		Size = { 2, 2 },
		Price = 300e3,
		Category = "Mining",
		Order = 30, -- (after the four golems)
		Behaviour = "Miner",
		NoIntake = true,
		Time = 8,
		SpeedTimes = { 8, 7, 6, 5, 4, 3 },
		Upgrades = { Speed = { 200e3, 3e6, 50e6, 800e6, 12e9 } },
	},
} :: { Machine }

-- Golem Workers (owner 2026-11-29, WorkerConfig, docs/plans/GOLEM_WORKERS_PLAN.md): a golem is
-- bought as its kind's Golem Pad (owner 2026-12-06: four kinds, Stone .. Royal, each its own
-- price, money only). No machine slot: the golem slots cap them (Placement "WorkerLimit").
for i, kind in WorkerConfig.Kinds do
	table.insert(MachineData.List, {
		Id = kind.Machine,
		Name = kind.Name,
		Description = `{kind.Name}: drills an ore every {kind.DrillSeconds} s, walks {kind.Walk}x as fast{if kind.Luck > 0
			then `, +{math.floor(kind.Luck * 100 + 0.5)}% ore luck`
			else ""}. Send it into one of your mines; it brings the ore home in its sack.`,
		Size = { 2, 2 },
		Price = kind.Price,
		Category = "Workers",
		Order = 25 + i,
		Behaviour = WorkerConfig.Behaviour,
		NoIntake = true,
		SlotFree = true,
	})
end

-- The droppers and the Money Laser (Config/DropperConfig, owner 2026-10-21;
-- real ore on the belts 2026-10-24): a dropper is a 2 x 2 machine with no
-- intake that pushes a Drop out of its front every DropperConfig.DropEvery
-- seconds (DropperService); the Money Laser a 1 x 1 gate fed by belts that
-- doubles every Drop passing through and sends it on out of its front; a
-- Sell Box sells the Drops.
for i, dropper in DropperConfig.List do
	table.insert(MachineData.List, {
		Id = dropper.Id,
		Name = dropper.Name,
		Description = `{dropper.Tagline}: one worth {Format.money(DropperConfig.dropValue(dropper.Id))} every {DropperConfig.DropEvery} s onto the belt in front. Belt it into a Sell Box ({Format.perSecond(
			dropper.Income
		)}).`,
		Size = { 2, 2 },
		Price = dropper.Price,
		Category = "Droppers",
		Order = 100 + i,
		Behaviour = "Dropper",
		NoIntake = true,
		Retired = true, -- the Auto Miner + Ore Cleaner replaced the droppers (owner 2026-11-29)
	})
end
table.insert(MachineData.List, {
	Id = DropperConfig.Laser.Id,
	Name = DropperConfig.Laser.Name,
	Description = "A tiny gate for your belt: every dropper ore that rides through it is worth double (once).",
	Size = { 1, 1 },
	Price = DropperConfig.Laser.Price,
	Category = "Droppers",
	Order = 100 + #DropperConfig.List + 1,
	Behaviour = "Laser",
	Retired = true, -- with the droppers (owner 2026-11-29)
	Accepts = { Drop = true },
	ConveyorFaces = "NoFront",
	WrongHint = "The Money Laser only doubles ore from a dropper.",
})

--[[
	Owner 2026-11-07: machines and their upgrades (Speed, Quality, the Furnace's
	tiers) cost twice as much. Not the line's pieces (the belts, which become one
	belt with levels, the lift, the slide, the deck, the power pole), not the
	droppers (their own shop, their own prices) and not retired machines (old
	saves are refunded what those cost).
]]
MachineData.PriceMult = 2
MachineData.PriceKept = {
	OreFeeder = true, -- (his own prices, owner 2026-11-07 21:10Z: 50M, then 500M / 5B / 50B)
	Conveyor = true,
	ExpressConveyor = true,
	BeltLift = true,
	Slide = true,
	Platform = true,
	PowerPole = true,
	GolemPad = true, -- the golems' pads: the owner's prices (WorkerConfig.Kinds, 2026-12-06)
	GolemPadLava = true,
	GolemPadCrystal = true,
	GolemPadRoyal = true,
	AutoMiner = true, -- (the owner's prices 2026-11-30: 300K, speed 200K .. 12B)
	AutoCleaner = true, -- (the owner's 100K, 2026-11-30; its Quality curve x2 in place)
} :: { [string]: boolean }
local function doubled(list: { number }?)
	if list then
		for k, price in list do
			list[k] = price * MachineData.PriceMult
		end
	end
end
for _, machine in MachineData.List do
	if machine.Category ~= "Droppers" and not machine.Retired and not MachineData.PriceKept[machine.Id] then
		if machine.Price then
			machine.Price *= MachineData.PriceMult
		end
		local upgrades = machine.Upgrades
		if upgrades then
			doubled(upgrades.Speed)
			doubled(upgrades.Quality)
			doubled(upgrades.Tier)
		end
	end
end

MachineData.ById = {} :: { [string]: Machine }
-- Machines design v2 removed (the Ore Pen replaced the Storage Crate, Tobin's
-- Sell stall the Sell Chute, the Foundry the Anvil). Kept here so old saves
-- and the builders still know them; Migrations refunds and removes them.
MachineData.Retired = {} :: { [string]: boolean }
-- Machines a player can buy and place, in Tech shop / build tray order (Order).
MachineData.Buildable = {} :: { Machine }
for _, machine in MachineData.List do
	MachineData.ById[machine.Id] = machine
	if machine.Retired then
		MachineData.Retired[machine.Id] = true
	else
		table.insert(MachineData.Buildable, machine)
	end
end
table.sort(MachineData.Buildable, function(a: Machine, b: Machine): boolean
	return a.Order < b.Order
end)

-- New players get these placed for free (grid X, Z, rotation 0-3). The Cleaning Station
-- left the kit 2026-10-24 (every plot's yard has its own: BaseLayout.CleaningStation);
-- (owner 2026-11-29: the Furnace and the Crusher left the game with the smelting line; new
-- players start with their yard's Cleaning Station and buy an Auto Miner + Ore Cleaner)
MachineData.StarterKit = {} :: { { Id: string, X: number, Z: number, R: number } }

MachineData.BaseMachineSlots = 10
MachineData.SlotUpgrade = { Amount = 3, Prices = { 1000, 5000 } }
MachineData.WorkshopPassSlots = 6
MachineData.BaseConveyorSlots = 40
MachineData.WorkshopPassConveyors = 20

-- Auto Miners on one plot at most (owner's plan 2026-11-30; Placement "MinerLimit").
MachineData.MaxMiners = 5

-- Finished items a machine holds while its front is blocked.
MachineData.MaxOutBuffer = 4

-- Platforms: the deck top is this many studs over the plot pad (the Belt
-- Lift rises this much; the approved preview's Platforms.Level). An entry's
-- level L (nil / 0 = the ground, 1 = a deck) raises it by L * DeckHeight.
MachineData.DeckHeight = 5
MachineData.MaxLevel = 1

-- Most machines of one type data.MachineInventory holds (DataStore safety).
-- The Tech shop refuses a buy past it ("MaxOwned"), Placement refunds a
-- machine packed up past it (Placement.addInventory) and Migrations caps
-- a bigger saved count to it: a machine is never lost to the cap.
MachineData.MaxInventory = 999

-- Machine slots: 10 base, +3 per slot upgrade bought (2 exist), +6 with the
-- Workshop pass. Gives 10 / 13 / 16, or 22 with everything.
function MachineData.machineSlots(extraBought: number, workshop: boolean): number
	local bought = math.clamp(math.floor(tonumber(extraBought) or 0), 0, #MachineData.SlotUpgrade.Prices)
	return MachineData.BaseMachineSlots + MachineData.SlotUpgrade.Amount * bought + (if workshop then MachineData.WorkshopPassSlots else 0)
end

-- Conveyor slots: 40, or 60 with the Workshop pass.
function MachineData.conveyorSlots(workshop: boolean): number
	return MachineData.BaseConveyorSlots + (if workshop then MachineData.WorkshopPassConveyors else 0)
end

-- Bellows upgrade: each level makes machines 10% faster.
MachineData.Bellows = { Prices = { 1000, 3000, 8000, 20000, 50000 }, SpeedPerLevel = 0.1 }

-- Footprint in cells after rotation.
function MachineData.footprint(machine: Machine, rotation: number): (number, number)
	if rotation % 2 == 1 then
		return machine.Size[2], machine.Size[1]
	end
	return machine.Size[1], machine.Size[2]
end

---------------------------------------------------------------- upgrades

MachineData.UpgradeKinds = { "Speed", "Quality", "Tier", "Capacity" }
-- The base curves the machines scale (level 1 first).
MachineData.UpgradeCurves = { Speed = SPEED_CURVE, Quality = QUALITY_CURVE }
-- Each Speed level takes this share of the base job time off (level 5: 60%).
MachineData.SpeedPerLevel = 0.12

local function wholeLevel(level: any, max: number): number
	local n = if type(level) == "number" and level == level then math.floor(level) else 0
	return math.clamp(n, 0, max)
end

-- Price list of an upgrade ("Speed" | "Quality") of a machine type, or nil
-- when that machine has no such upgrade.
function MachineData.upgradePrices(machineId: string, kind: string): { number }?
	local machine = MachineData.ById[machineId]
	local upgrades = machine and machine.Upgrades
	if not upgrades then
		return nil
	end
	if kind == "Speed" then
		return upgrades.Speed
	elseif kind == "Quality" then
		return upgrades.Quality
	elseif kind == "Tier" then
		return upgrades.Tier
	elseif kind == "Capacity" then
		return upgrades.Capacity
	end
	return nil
end

--[[
	The one belt's levels (owner 2026-11-07: 1.5x for 100K, 2x for 2M, bought at
	a belt). Every belt of the player (IsConveyor: the Conveyor, the Belt Lift,
	the Slide, an old Express Conveyor) runs at the faster of its own SpeedMult
	and this, so an Express belt keeps its 2x and the top level never passes it
	(the movement check's fastest belt stays the Express's).
]]
MachineData.BeltLevels = { 1.5, 2 }

-- A belt's speed multiplier at belt level `level` (0 or broken: 1).
function MachineData.beltMult(level: any): number
	local n = wholeLevel(level, #MachineData.BeltLevels)
	return if n == 0 then 1 else MachineData.BeltLevels[n]
end

-- The machine type whose upgrades a placed machine shows and is near for (a
-- belt: the Conveyor's, the one belt; else its own).
function MachineData.upgradeHolder(machineId: string): string
	local machine = MachineData.ById[machineId]
	return if machine and machine.IsConveyor then "Conveyor" else machineId
end

-- The Ore Feeder (owner 2026-11-07): ores it holds per Capacity level (0..3), and one ore out every
-- FeederSeconds while the belt in front takes it.
MachineData.FeederCapacity = { 200, 500, 700, 1000 }
MachineData.FeederSeconds = 1

-- Ores an Ore Feeder holds at Capacity level `level` (broken: level 0).
function MachineData.feederCapacity(level: any): number
	local list = MachineData.FeederCapacity
	return list[wholeLevel(level, #list - 1) + 1]
end

-- Highest level of an upgrade for a machine type (0 = it has none).
function MachineData.upgradeMax(machineId: string, kind: string): number
	local prices = MachineData.upgradePrices(machineId, kind)
	return if prices then #prices else 0
end

-- Job time multiplier of a Speed level (clamped to 0..5): 1, 0.88, 0.76 ... 0.4.
function MachineData.speedMult(level: any): number
	return 1 - MachineData.SpeedPerLevel * wholeLevel(level, #SPEED_CURVE)
end

-- Cleaning Plant grade odds at a Quality level (clamped to 0..5). The
-- returned table is shared config: read it, never change it.
function MachineData.gradeOdds(level: any): { [string]: number }
	return QUALITY_LEVELS[wholeLevel(level, #QUALITY_LEVELS - 1) + 1]
end

---------------------------------------------------------------- tiers

-- The tier a save's machine type works at (0 = as listed, up to #Tiers; broken values count as 0).
function MachineData.tierOf(machineUpgrades: any, machineId: string): number
	local machine = MachineData.ById[machineId]
	local tiers = machine and machine.Tiers
	if not tiers then
		return 0
	end
	local record = if type(machineUpgrades) == "table" then machineUpgrades[machineId] else nil
	return wholeLevel(if type(record) == "table" then record.Tier else 0, #tiers)
end

local tierCopies: { [string]: { [number]: Machine } } = {}

--[[
	The machine as it works at `tier` (0 / nil / no tiers: the listed entry
	itself). A tier copy is the listed entry with the tier's Name, Time,
	Power and Batch, plus Tier and Look; made once and shared (read it,
	never change it).
]]
function MachineData.info(machineId: string, tier: any?): Machine
	local machine = MachineData.ById[machineId]
	local tiers = machine and machine.Tiers
	local level = if tiers then wholeLevel(tier, #tiers) else 0
	if not tiers or level == 0 then
		return machine
	end
	local copies = tierCopies[machineId]
	if not copies then
		copies = {}
		tierCopies[machineId] = copies
	end
	local found = copies[level]
	if found then
		return found
	end
	local step = tiers[level]
	local copy: Machine = table.clone(machine)
	copy.Name = step.Name
	copy.Time = step.Time
	copy.Power = step.Power
	copy.Batch = step.Batch
	copy.Tier = level
	copy.Look = step.Look
	copies[level] = copy
	return copy
end

---------------------------------------------------------------- keeping

--[[
	What the Iron Box keeps (into the Ore Pen) and what it sends on (out of
	its front), and what the pen's sorting billboard marks as kept (PenAction
	"Send" Filter "Unkept" sends the rest). Only CLEAN ore is ever sorted,
	because only clean ore can go on a podium (EconomyConfig.Podiums.Kinds):
	  Raw      dirty ore is never kept: it always passes on (the box can't see
	           through the dirt, so nobody peeks at rare dirty ore)
	  Crushed  never kept: always passes on (on to a furnace)
	  Ingot    never kept: always passes on (to the Alloy Furnace or a Sell Box)
	  Clean    kept or sent on by the player's setting (below)
	  other    (old Gear) always counts as kept (it stays in the pen)
	One setting per player:
	  data.KeepMode  "RarePlus"  keep ores of rarity Keep.RareFrom and better (the default)
	                 "List"      the player's own choices: data.KeepList[oreId] = true
	                             (keep) or false (send on); an ore the player never
	                             set follows the RarePlus rule, so a first-ever
	                             Mythic is kept, never smelted by surprise. An
	                             empty list keeps the same as "RarePlus".
	                 "All"       keep every clean ore
	  data.KeepList  { [oreId] = boolean }, only read in "List" mode
]]
export type KeepMode = "RarePlus" | "List" | "All"

MachineData.Keep = {
	Modes = { "RarePlus", "List", "All" } :: { KeepMode }, -- in UI order
	Default = "RarePlus" :: KeepMode, -- a new player's mode (DataTemplate.KeepMode)
	RareFrom = "Rare", -- the lowest rarity "RarePlus" keeps (and "List" for ores not on the list)
}

-- No machine takes a SECRET ore, dirty or clean (owner 2026-10-29: never into a machine by
-- mistake): it is cleaned by hand at the Cleaning Station and lives in the pen, the backpack
-- or on a podium. MachineService.canAccept refuses it ("Wrong": pushed back out, never consumed).
function MachineData.refuses(desc: any): boolean
	return type(desc) == "table" and SecretOreConfig.isSecret(desc.O)
end

-- Item kinds that always pass on (never kept), see above.
local PASSING_KINDS = { Raw = true, Crushed = true, Ingot = true }

-- Is `mode` one of Keep.Modes?
function MachineData.isKeepMode(mode: any): boolean
	return type(mode) == "string" and table.find(MachineData.Keep.Modes, mode :: KeepMode) ~= nil
end

-- Does the player keep CLEAN ore of this ore id (the Iron Box view's toggles
-- show this)? An unknown mode counts as Keep.Default, an unknown ore is never kept.
function MachineData.keepsOre(mode: any, keepList: any, oreId: any): boolean
	local ore = if type(oreId) == "string" then OreData.ById[oreId] else nil
	if not ore then
		return false
	end
	if SecretOreConfig.isSecret(ore.Id) then
		return true -- a SECRET ore is always kept, whatever the mode or the list says
	end
	local m: KeepMode = if MachineData.isKeepMode(mode) then mode else MachineData.Keep.Default
	if m == "All" then
		return true
	elseif m == "List" and type(keepList) == "table" then
		local choice = keepList[ore.Id]
		if type(choice) == "boolean" then
			return choice
		end
	end
	local rarity = Rarity.ById[ore.Rarity]
	return rarity ~= nil and rarity.Order >= Rarity.get(MachineData.Keep.RareFrom).Order
end

-- Does the player keep this item (Iron Box: to the pen; pen: stays)?
-- `mode` and `keepList` are data.KeepMode and data.KeepList.
function MachineData.keeps(mode: any, keepList: any, desc: any): boolean
	if type(desc) ~= "table" or type(desc.K) ~= "string" then
		return false
	end
	-- a SECRET ore, dirty or clean, never passes on (no machine takes it: MachineData.refuses)
	if SecretOreConfig.isSecret(desc.O) then
		return true
	end
	if PASSING_KINDS[desc.K] then
		return false
	end
	if desc.K ~= "Clean" then
		return true
	end
	return MachineData.keepsOre(mode, keepList, desc.O)
end

---------------------------------------------------------------- power

--[[
	Power (owner 2026-10-17: cables and poles; too little power slows
	machines down, it never stops them). A network is the poles linked to
	each other (pole to pole within PoleLink cells) plus the generators and
	machines with a footprint cell within PoleReach cells of one of its
	poles. Every machine with Power > 0 runs at
	  UnpoweredSpeed                      when it is on no network with power,
	  UnpoweredSpeed + (1 - Unpowered) * min(1, supply / demand)  otherwise.
	A generator makes PowerOut, PowerPerLevel more per Speed level.
	The starter tier (the Furnace, Crusher, Auto Cleaner, Iron Box,
	Splitter) needs no power, so a new player is never slowed; power
	matters from the Furnace's Brick tier up (Claude's proposal, 2026-10-17).
]]
MachineData.PowerRules = {
	UnpoweredSpeed = 0.6,
	PoleLink = 6, -- cells between two linked poles (Chebyshev distance)
	PoleReach = 3, -- cells from a pole to a footprint cell it powers
	PowerPerLevel = 0.25,
}

-- Power a generator makes at a Speed level (0 for other machines).
function MachineData.powerOut(machine: Machine, speedLevel: any): number
	return (machine.PowerOut or 0) * (1 + MachineData.PowerRules.PowerPerLevel * wholeLevel(speedLevel, #SPEED_CURVE))
end

-- Speed of a machine on a network with `supply` power for `demand` (0..1, 1 = full speed).
function MachineData.powerSpeed(supply: number, demand: number): number
	local rules = MachineData.PowerRules
	if not (demand > 0) then
		return 1
	end
	local share = math.clamp((tonumber(supply) or 0) / demand, 0, 1)
	return rules.UnpoweredSpeed + (1 - rules.UnpoweredSpeed) * share
end

-- The upgrade look of a machine type (KitMachines levels 0..4) for its Speed level 0..5.
function MachineData.lookLevel(speedLevel: any): number
	return math.min(4, wholeLevel(speedLevel, #SPEED_CURVE))
end

---------------------------------------------------------------- job time

-- Seconds one job takes with the owner's Bellows level and the machine
-- type's Speed level, never below GameConfig.MinProcessTime (0 for
-- machines without a Time). Broken levels count as 0.
function MachineData.processTime(machine: Machine, bellowsLevel: any, speedLevel: any?): number
	local base = machine.Time or 0
	if not (base > 0) then
		return 0
	end
	local times = machine.SpeedTimes
	if times then
		-- the owner's own table (no Bellows): level 0 = times[1]
		return times[wholeLevel(speedLevel, #times - 1) + 1]
	end
	local bellows = 1 - MachineData.Bellows.SpeedPerLevel * wholeLevel(bellowsLevel, #MachineData.Bellows.Prices)
	return math.max(GameConfig.MinProcessTime, base * bellows * MachineData.speedMult(speedLevel))
end

return MachineData
