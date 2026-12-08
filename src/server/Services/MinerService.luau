--[[
	MinerService: the Automated Miner and its Ore Cleaner (owner 2026-11-29,
	docs/plans/GOLEM_WORKERS_PLAN.md phases 6-8).

	  AUTO MINER --(ore slides down its chute)--> ORE CLEANER --> ORE PEN

	- The Auto Miner (MachineData "AutoMiner", Behaviour "Miner") drills one
	  dirty ore every MachineData.processTime seconds (the owner's table:
	  8 s .. 3 s by its Speed level) from the deepest floor its owner can
	  reach (NightShiftConfig.floorFor), with the owner's ore luck (never a
	  secret ore). It works only while an Ore Cleaner stands right in front
	  of it and that side takes items: else its timer waits and its sign says
	  "Needs an Ore Cleaner in front" (Status NeedsCleaner). A drilled ore
	  goes into its Out (saved), and MachineService hands it to the cleaner
	  (direct hand-over, no physics part); it drills the next one only when
	  that one is gone, so nothing piles up or is lost.
	- Attributes for the clients (MinerController): Job (ProcessingService's
	  "cycles|start|seconds|ore" for the sign's countdown bar), Made (a
	  counter: +1 per ore, the chute animation) and MadeOre.
	- The Ore Cleaner is the Cleaning Plant retuned (MachineData AutoCleaner:
	  3 s .. 1 s, its Quality as before, ProcessingService cleans). With
	  nothing in front it puts the clean ore straight into the Ore Pen
	  (MachineService.setPenSink here: PenService.store); a full pen makes it
	  wait (Status PenFull) and so the miner behind it.
	- Results: no popups. What went into the pen is told in one toast every
	  ToastEvery seconds per player ("Ore Cleaner: +3 ore into your Ore Pen:
	  2 Copper (Clean), 1 Coal (Pristine)").
	- Offline: data.AutoMine.At is when the miners last worked or the player
	  left. On load, every miner with a cleaner in front makes what it would
	  have in min(away, the podiums' offline hours) at the slower of the two
	  machines' times, cleaned at the cleaner's Quality, into the pen while
	  it has room; one toast says how much.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local BoostConfig = require(Shared.Config.BoostConfig)
local EconomyConfig = require(Shared.Config.EconomyConfig)
local ItemData = require(Shared.Config.ItemData)
local MachineData = require(Shared.Config.MachineData)
local NightShiftConfig = require(Shared.Config.NightShiftConfig)
local Grid = require(Shared.Machines.Grid)
local Placement = require(Shared.Machines.Placement)
local ConveyorLogic = require(Shared.Machines.ConveyorLogic)
local Net = require(Shared.Net)
local Bonuses = require(script.Parent.Parent.Bonuses)
local Perks = require(script.Parent.Parent.Perks)
local DataService = require(script.Parent.DataService)
local ElevatorService = require(script.Parent.ElevatorService)
local MachineService = require(script.Parent.MachineService)
local PenService = require(script.Parent.PenService)

local MinerService = {}

MinerService.MinerId = "AutoMiner"
MinerService.CleanerId = "AutoCleaner"
MinerService.ToastEvery = 6 -- seconds between two result toasts of a player
MinerService.ToastKinds = 3 -- ore kinds a toast names (then "and more")

type PlacedMachine = MachineService.PlacedMachine
type Desc = ItemData.Desc

-- per player: what went into the pen since the last toast ({ [label] = count }, total)
local results: { [Player]: { Count: number, Kinds: { [string]: number }, At: number } } = {}
-- os.time / math.random, swapped by the tests
local clock: () -> number = os.time
local roll: () -> number = math.random

local function serverNow(): number
	-- (the Lune tests have no server clock)
	local ok, now = pcall(function(): number
		return Workspace:GetServerTimeNow()
	end)
	return if ok then now else os.clock()
end

-- The Ore Cleaner standing right in front of a miner (its side taking items), or nil.
function MinerService.cleanerOf(machine: PlacedMachine): PlacedMachine?
	local ox, oz = Grid.outputCell(machine.Id, machine.X, machine.Z, machine.R)
	if not ox or not oz then
		return nil
	end
	local target = MachineService.atCell(machine.PlotId, ox, oz, machine.L)
	if not target or target.Removed or target.Id ~= MinerService.CleanerId then
		return nil
	end
	local dx, dz = Grid.dir(machine.R)
	return if ConveyorLogic.faceAllowed(target.Entry, ox - dx, oz - dz) then target else nil
end

-- Seconds one ore takes at the owner's Speed level of this machine type.
function MinerService.secondsOf(data: { [string]: any }?, machineId: string): number
	local info = MachineData.ById[machineId]
	local level = if data then EconomyConfig.upgradeLevel(data, machineId, "Speed") else 0
	return MachineData.processTime(info, 0, level)
end

-- The ore a miner of this save drills (the deepest floor it can reach, the luck given).
function MinerService.rollOre(data: { [string]: any }, luck: number, random: () -> number): string
	local upgrades = data.Upgrades
	local floor = NightShiftConfig.floorFor(ElevatorService.blasterLevel(data), if type(upgrades) == "table" then upgrades.Floors else nil)
	local ore = NightShiftConfig.pickOre(floor, random())
	if luck > 1 then
		ore = BoostConfig.upgradeOre(floor.Ores, luck, ore, random)
	end
	return ore
end

-- A grade from a cleaner's odds (MachineData.gradeOdds), in ItemData.Grades order.
function MinerService.rollGrade(odds: { [string]: number }, r: number): string
	local total = 0
	for _, grade in ItemData.Grades do
		total += odds[grade.Id] or 0
	end
	local pick = r * total
	local last = "Clean"
	for _, grade in ItemData.Grades do
		local chance = odds[grade.Id] or 0
		if chance > 0 then
			last = grade.Id
			if pick < chance then
				return grade.Id
			end
			pick -= chance
		end
	end
	return last
end

local function luckOf(player: Player): number
	local ok, luck = pcall(function(): number
		return Bonuses.oreLuck(Bonuses.stats(player))
	end)
	return if ok and type(luck) == "number" and luck == luck then luck else 1
end

local function touch(data: { [string]: any }, now: number)
	local record = data.AutoMine
	if type(record) ~= "table" then
		record = {}
		data.AutoMine = record
	end
	record.At = now
end

---------------------------------------------------------------- the miner

local function setStatus(machine: PlacedMachine, status: string?)
	MachineService.setAttr(machine, "Status", status)
end

local function showJob(machine: PlacedMachine, seconds: number?)
	local state = machine.State
	local cycles = state.Cycles or 0
	local text = if seconds then `{cycles}|{state.Start}|{seconds}|` else `{cycles}|||`
	MachineService.setAttr(machine, "Job", text)
end

local function minerTick(machine: PlacedMachine, now: number)
	local state = machine.State
	local cleaner = MinerService.cleanerOf(machine)
	if not cleaner then
		if state.NextAt ~= nil or machine.Model:GetAttribute("Status") ~= "NeedsCleaner" then
			state.NextAt = nil
			setStatus(machine, "NeedsCleaner")
			showJob(machine, nil)
		end
		return
	end
	if machine.Model:GetAttribute("Status") == "NeedsCleaner" then
		setStatus(machine, nil)
	end
	-- the last ore still waits to go into the cleaner (its queue full): no new one yet
	local out = machine.Entry.Out
	if out and #out > 0 then
		return
	end
	local data = DataService.get(machine.Owner)
	local seconds = MinerService.secondsOf(data, machine.Id)
	if state.NextAt == nil then
		state.NextAt = now + seconds
		state.Start = serverNow()
		showJob(machine, seconds)
		return
	end
	if now < state.NextAt or not data then
		return
	end
	local ore = MinerService.rollOre(data, luckOf(machine.Owner), roll)
	MachineService.pushOut(machine, { K = "Raw", O = ore })
	state.Cycles = (state.Cycles or 0) + 1
	state.NextAt = now + seconds
	state.Start = serverNow()
	showJob(machine, seconds)
	MachineService.setAttrs(machine, { Made = (tonumber(machine.Model:GetAttribute("Made")) or 0) + 1, MadeOre = ore })
	touch(data, clock())
end

local function minerSpawned(machine: PlacedMachine)
	machine.State.Cycles = 0
	machine.State.NextAt = nil
	showJob(machine, nil)
end

---------------------------------------------------------------- the cleaner's pen

local function labelOf(desc: Desc): string
	return ItemData.displayName(desc.K, desc.O, desc.G, desc.R)
end

local function note(player: Player, desc: Desc, n: number)
	local entry = results[player]
	if not entry then
		entry = { Count = 0, Kinds = {}, At = os.clock() + MinerService.ToastEvery }
		results[player] = entry
	end
	entry.Count += n
	local label = labelOf(desc)
	entry.Kinds[label] = (entry.Kinds[label] or 0) + n
end

-- One toast of what went into the pen (most first, at most ToastKinds named).
function MinerService.toastText(count: number, kinds: { [string]: number }, away: boolean?): string
	local list = {}
	for label, n in kinds do
		table.insert(list, { Label = label, N = n })
	end
	table.sort(list, function(a, b): boolean
		if a.N ~= b.N then
			return a.N > b.N
		end
		return a.Label < b.Label
	end)
	local parts = {}
	for i = 1, math.min(#list, MinerService.ToastKinds) do
		table.insert(parts, `{list[i].N} {list[i].Label}`)
	end
	if #list > MinerService.ToastKinds then
		table.insert(parts, "more")
	end
	local head = if away then `While you were away your Auto Miners made {count} ore` else `Ore Cleaner: +{count} ore`
	return `{head} into your Ore Pen: {table.concat(parts, ", ")}`
end

local function sink(machine: PlacedMachine, desc: Desc): boolean
	local ok = PenService.store(machine.Owner, desc)
	if ok then
		DataService.changed(machine.Owner)
		note(machine.Owner, desc, 1)
	end
	return ok
end

local function flush()
	local now = os.clock()
	for player, entry in results do
		if now >= entry.At then
			results[player] = nil
			if player.Parent and entry.Count > 0 then
				Net.fire("Notify", player, { Text = MinerService.toastText(entry.Count, entry.Kinds), Kind = "Reward" })
			end
		end
	end
end

---------------------------------------------------------------- offline

--[[
	The miner + cleaner pairs of a saved layout: { { Miner, Cleaner } } (a
	cleaner right in front of each miner, its side taking items).
]]
function MinerService.pairs(data: { [string]: any }): { { Miner: any, Cleaner: any } }
	local out = {}
	local placed = data.PlacedMachines
	if type(placed) ~= "table" then
		return out
	end
	local occupied = Placement.occupancy(placed)
	for _, entry in placed do
		if type(entry) == "table" and entry.Id == MinerService.MinerId then
			local ox, oz = Grid.outputCell(entry.Id, entry.X, entry.Z, entry.R)
			if ox and oz then
				local target = occupied[Placement.key(ox, oz, Placement.levelOf(entry))]
				local dx, dz = Grid.dir(entry.R)
				if target and target.Id == MinerService.CleanerId and ConveyorLogic.faceAllowed(target, ox - dx, oz - dz) then
					table.insert(out, { Miner = entry, Cleaner = target })
				end
			end
		end
	end
	return out
end

--[[
	What the save's miners made while away (`away` seconds, already capped):
	clean ores into the pen through `store(desc) -> boolean` (stops at the
	first refusal). Returns the count and the kinds.
]]
function MinerService.offline(data: { [string]: any }, away: number, luck: number, random: () -> number, store: (Desc) -> boolean): (number, { [string]: number })
	local kinds: { [string]: number } = {}
	local made = 0
	local pairsList = MinerService.pairs(data)
	if #pairsList == 0 or not (away > 0) then
		return 0, kinds
	end
	local cycle = math.max(MinerService.secondsOf(data, MinerService.MinerId), MinerService.secondsOf(data, MinerService.CleanerId))
	local each = math.floor(away / math.max(0.5, cycle))
	local odds = MachineData.gradeOdds(EconomyConfig.upgradeLevel(data, MinerService.CleanerId, "Quality"))
	for _ = 1, #pairsList do
		for _ = 1, each do
			local desc: Desc = { K = "Clean", O = MinerService.rollOre(data, luck, random), G = MinerService.rollGrade(odds, random()) }
			if not store(desc) then
				return made, kinds
			end
			made += 1
			local label = labelOf(desc)
			kinds[label] = (kinds[label] or 0) + 1
		end
	end
	return made, kinds
end

local function loaded(player: Player, data: { [string]: any })
	local record = data.AutoMine
	local at = if type(record) == "table" then tonumber(record.At) else nil
	local now = clock()
	if at and at > 0 and now > at then
		local hours = EconomyConfig.offlineHours(Perks.has(player, "OfflineExtension"))
		local away = math.min(now - at, hours * 3600)
		local made, kinds = MinerService.offline(data, away, luckOf(player), roll, function(desc: Desc): boolean
			return (PenService.store(player, desc))
		end)
		if made > 0 then
			DataService.changed(player)
			local text = MinerService.toastText(made, kinds, true)
			task.delay(4, function()
				if player.Parent then
					Net.fire("Notify", player, { Text = text, Kind = "Reward" })
				end
			end)
		end
	end
	touch(data, now)
end

-- Internals for the Lune tests only.
MinerService._test = {
	tick = minerTick,
	spawned = minerSpawned,
	sink = sink,
	flush = flush,
	loaded = loaded,
	results = results,
	setClock = function(fn: (() -> number)?)
		clock = fn or os.time
	end,
	setRoll = function(fn: (() -> number)?)
		roll = fn or math.random
	end,
}

function MinerService.init()
	MachineService.register(MinerService.MinerId, {
		spawned = minerSpawned,
		tick = minerTick,
		busy = function(): boolean
			return true -- (its timer: like a dropper, it always ticks)
		end,
	})
	MachineService.setPenSink(sink)
	DataService.onLoaded(loaded)
	DataService.beforeRelease(function(_player: Player, data: { [string]: any })
		-- offline work counts from the moment the player left
		if #MinerService.pairs(data) > 0 then
			touch(data, clock())
		end
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		results[player] = nil
	end)
end

function MinerService.start()
	task.spawn(function()
		while true do
			task.wait(1)
			local ok, err = pcall(flush :: any)
			if not ok then
				warn(`[MinerService] toast flush failed: {err}`)
			end
		end
	end)
end

return MinerService
