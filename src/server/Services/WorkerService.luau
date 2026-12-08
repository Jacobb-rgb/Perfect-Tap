--[[
	WorkerService: the Golem Workers (WorkerConfig, WorkerLogic, WorkerTrip,
	docs/plans/GOLEM_WORKERS_PLAN.md). Not the pet golems (GolemService).

	Owning and placing (phase 2):
	- A golem is bought in the Tech shop as a Golem Pad (ShopService: the
	  price climbs with the golems owned, no more than the golem slots, the
	  record is made in the same step). Build mode places the pad like any
	  machine (Placement: "WorkerLimit" past the golem slots, no decks).
	- The pad's behaviour links each placed pad to its golem (WorkerLogic.
	  linkPad: the entry's C = the golem's Id) and paints the pad model's
	  attributes, which every client reads to build and move the golem
	  (WorkerController; the server makes no golem parts): WorkerId, State,
	  Since, Until, Floor, Fill (0..1 of its sack), Sack (capacity), Spot
	  (its deposit spot), OwnerUserId. The model is tagged `Tag`.
	- Packing a pad up ends its golem's trip where it is (WorkerTrip.pocket:
	  its ore stays in the sack); placing a pad again gives it the first
	  golem without one.

	Working (phases 3-5): WorkerAction (Net, rate limited) (op, { Id, ... }),
	every request read gets ActionResult { Action = "Worker", Op, Ok,
	Reason? (WorkerConfig.Reasons), Id?, Count? }:
	  "SetFloor"    { Id, Floor }   home only; a mine the player can reach
	                                (ElevatorService.ridable: blaster level,
	                                floors 4-6 bought)
	  "Send"        { Id }          home, on a placed pad, in the golem slots,
	                                a mine chosen and reachable, room in the
	                                sack: WorkerTrip.send (the luck now)
	  "Recall"      { Id }          out working: WorkerTrip.recall
	  "Collect"     { Id }          home: the sack into the Ore Pen while it
	                                has room (PenService.store), the rest
	                                stays in the sack; Count = ores moved
	  "UpgradeSack" { Id, Level }   Level = the next level (else "Stale"):
	                                its price spent, the sack one level up
	  "Sell"        { Id }          home with an empty sack ("CollectFirst"):
	                                its pad and record go, SellShare of its
	                                kind's price back (owner 2026-12-06)
	The server owns every number: what a trip gives is WorkerTrip's
	timeline from the saved State + Since, never anything a client sends.

	One clock for every golem: a 1 s check over the players with golems out
	(their next events); each event advances the record (WorkerTrip.advance),
	repaints its pad and calls DataService.changed. On load every record is
	advanced to now (offline work: the full sack is the cap). A rebirth or a
	lost floor turns a trip home (refresh after every save change).

	State: snapshot.Workers = { Owned, Slots, Mines = { { Id, Name, Index,
	Open, MinBlaster, NeedsTicket } }, List = { { Id, Sack, Capacity, Floor,
	State, Since, Until, Load, Placed, Rests } } }.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local MineFloors = require(Shared.Config.MineFloors)
local WorkerConfig = require(Shared.Config.WorkerConfig)
local WorkerLogic = require(Shared.Workers.WorkerLogic)
local WorkerTrip = require(Shared.Workers.WorkerTrip)
local ItemData = require(Shared.Config.ItemData)
local Net = require(Shared.Net)
local Format = require(Shared.Util.Format)
local Bonuses = require(script.Parent.Parent.Bonuses)
local Guard = require(script.Parent.Parent.Guard)
local Perks = require(script.Parent.Parent.Perks)
local DataService = require(script.Parent.DataService)
local EconomyService = require(script.Parent.EconomyService)
local ElevatorService = require(script.Parent.ElevatorService)
local MachineService = require(script.Parent.MachineService)
local PenService = require(script.Parent.PenService)
local StateService = require(script.Parent.StateService)

local WorkerService = {}

WorkerService.Tag = "GolemPad" -- CollectionService tag of a pad model (WorkerController)
WorkerService.Tick = 1 -- seconds between two checks of the golems out working

type PlacedMachine = MachineService.PlacedMachine
type Record = WorkerLogic.Record
export type Answer = { Action: string, Op: string, Ok: boolean, Reason: string?, Id: number?, Count: number? }

local S = WorkerConfig.States
local MAX_PAYLOAD = 4
local MAX_FLOOR_LENGTH = 32

-- each player's placed pads (at most a few)
local padsOf: { [Player]: { [PlacedMachine]: boolean } } = {}
local watched: { [Player]: RBXScriptConnection } = {}
-- players with a golem out working (the clock looks at these only)
local active: { [Player]: boolean } = {}
-- os.time, swapped by the tests
local clock: () -> number = os.time

-- The golem slots the player has now (4, 6 with the pass).
function WorkerService.slotsFor(player: Player): number
	return WorkerConfig.slots(Perks.has(player, WorkerConfig.PassPerk))
end

-- Can the save get to the mine `floorId` now (blaster level, floors 4-6 bought)?
-- Floors 1-3 open with the blaster level, as for the player; floors 4-6 (the elevator's) need only
-- to be bought: the golem rides the elevator there itself (owner 2026-12-08: "jedine ... to patro
-- musis mit koupene ... at ten golem klidne jede")
function WorkerService.reachable(data: { [string]: any }, floorId: any): boolean
	local mine = if type(floorId) == "string" then WorkerConfig.MineById[floorId] else nil
	local floor = if mine then MineFloors.ById[floorId] else nil
	if floor == nil then
		return false
	end
	if MineFloors.priceOf(floor.Index) > 0 then
		return ElevatorService.bought(data, floor.Index)
	end
	return ElevatorService.isUnlocked(ElevatorService.blasterLevel(data), floor.Index)
end

-- Does golem `id` rest (past the golem slots: a refunded pass)? The lowest Ids work.
function WorkerService.rests(player: Player, data: { [string]: any }, id: number): boolean
	local rank = 0
	for _, record in WorkerLogic.list(data) do
		rank += 1
		if record.Id == id then
			return rank > WorkerService.slotsFor(player)
		end
	end
	return true
end

-- Writes the pad model's attributes from its golem's record (only what changed).
function WorkerService.paint(machine: PlacedMachine, record: Record?)
	if machine.Removed then
		return
	end
	if record then
		MachineService.setAttrs(machine, {
			WorkerId = record.Id,
			Kind = record.Kind,
			State = record.State,
			Since = record.Since,
			Until = record.Until,
			Floor = record.Floor,
			Sack = WorkerConfig.capacity(record.Sack),
			Fill = WorkerTrip.fill(record),
			-- its deposit spot: spread over the plots and golems (WorkerConfig.DepositSpots)
			Spot = (((if type(machine.PlotId) == "number" then machine.PlotId else 1) - 1) * WorkerConfig.MaxWorkers + record.Id - 1)
					% WorkerConfig.DepositSpots
				+ 1,
			OwnerUserId = machine.Owner.UserId,
		})
	else
		-- a pad with no golem (more pads than golems: a broken save)
		MachineService.setAttrs(machine, { WorkerId = 0, State = S.Idle, Fill = 0 })
	end
end

local function track(player: Player, data: { [string]: any })
	local out = false
	for _, record in WorkerLogic.list(data) do
		if not WorkerTrip.isHome(record) then
			out = true
			break
		end
	end
	if out then
		active[player] = true
	else
		active[player] = nil
	end
end

-- Advances every golem of the player to now; returns true when anything changed.
local function advanceAll(player: Player, data: { [string]: any }, now: number): boolean
	local changed = false
	for _, record in WorkerLogic.list(data) do
		if not WorkerTrip.isHome(record) then
			local before = `{record.State}|{record.Since}|{record.Until}|{record.Mined}`
			WorkerTrip.advance(record, now, WorkerService.reachable(data, record.Floor))
			if `{record.State}|{record.Since}|{record.Until}|{record.Mined}` ~= before then
				changed = true
			end
		end
	end
	return changed
end

-- Repaints every pad of the player (after any save change: cheap, a few pads), and turns
-- home any trip whose mine is out of reach now (a rebirth).
function WorkerService.refresh(player: Player)
	local data = DataService.get(player)
	if not data then
		return
	end
	if active[player] then
		local now = clock()
		for _, record in WorkerLogic.list(data) do
			if not WorkerTrip.isHome(record) and not WorkerService.reachable(data, record.Floor) then
				WorkerTrip.advance(record, now, false)
				DataService.changed(player)
			end
		end
	end
	track(player, data)
	local pads = padsOf[player]
	if not pads then
		return
	end
	for machine in pads do
		local id = machine.Entry.C
		WorkerService.paint(machine, if id ~= nil then WorkerLogic.find(data, id) else nil)
	end
end

-- One pass of the clock: every golem out whose next event is due.
local function step()
	local now = clock()
	for player in active do
		local data = DataService.get(player)
		if not data then
			active[player] = nil
			continue
		end
		local due = false
		for _, record in WorkerLogic.list(data) do
			local at = WorkerTrip.nextEvent(record)
			if at and at <= now then
				due = true
				break
			end
		end
		if due and advanceAll(player, data, now) then
			DataService.changed(player)
		end
	end
end

---------------------------------------------------------------- the pads

local function spawned(machine: PlacedMachine)
	local player = machine.Owner
	local data = DataService.get(player)
	local pads = padsOf[player]
	if not pads then
		pads = {}
		padsOf[player] = pads
	end
	pads[machine] = true
	machine.Model:AddTag(WorkerService.Tag)
	if not data then
		return
	end
	local before = machine.Entry.C
	-- a pad that came without its golem's record (a dev kit, a support grant): make it now
	if #WorkerLogic.list(data) < WorkerLogic.owned(data) then
		WorkerLogic.reconcile(data)
	end
	local id = WorkerLogic.linkPad(data, machine.Entry)
	WorkerService.paint(machine, if id then WorkerLogic.find(data, id) else nil)
	if machine.Entry.C ~= before then
		DataService.changed(player)
	end
end

local function removed(machine: PlacedMachine, reason: MachineService.RemoveReason)
	local player = machine.Owner
	local pads = padsOf[player]
	if pads then
		pads[machine] = nil
		if next(pads) == nil then
			padsOf[player] = nil
		end
	end
	if reason == "Pickup" then
		-- its golem's trip ends where it is (its ore stays in the sack); it waits without a pad
		local data = DataService.get(player)
		local id = machine.Entry.C
		local record = if data and id ~= nil then WorkerLogic.find(data, id) else nil
		if data and record then
			local now = clock()
			WorkerTrip.advance(record, now, WorkerService.reachable(data, record.Floor))
			WorkerTrip.pocket(record, now)
		end
		DataService.changed(player)
	end
end

---------------------------------------------------------------- actions

local function answer(player: Player, op: string, ok: boolean, reason: string?, id: number?, count: number?)
	local payload: Answer = { Action = "Worker", Op = op, Ok = ok, Reason = reason, Id = id, Count = count }
	Net.fire("ActionResult", player, payload)
end

-- Moves the sack into the Ore Pen while it has room; returns the ores moved.
local function collect(player: Player, data: { [string]: any }, record: Record): number
	local moved = WorkerTrip.collect(record, function(key: string, count: number): number
		local desc = ItemData.parseKey(key)
		if not desc then
			return 0
		end
		local stored = 0
		for _ = 1, count do
			if not PenService.store(player, { K = desc.K, O = desc.O, G = desc.G, R = desc.R }) then
				break
			end
			stored += 1
		end
		return stored
	end)
	if moved > 0 then
		local stats = data.Stats
		if type(stats) == "table" then
			stats.WorkerOres = (tonumber(stats.WorkerOres) or 0) + moved
		end
	end
	return moved
end

--[[
	Runs one WorkerAction for the player. Returns (ok, reason?, id?, count?)
	without answering (the request handler answers). Changes the save only
	on success.
]]
function WorkerService.act(player: Player, op: string, arg: any): (boolean, string?, number?, number?)
	local data = DataService.get(player)
	local args = Guard.table(arg, MAX_PAYLOAD)
	local id = if args then Guard.integer(args.Id, 1, WorkerConfig.MaxRecordId) else nil
	local record = if data and id then WorkerLogic.find(data, id) else nil
	if not data or not record or not id then
		return false, "BadGolem", id, nil
	end
	local now = clock()
	WorkerTrip.advance(record, now, WorkerService.reachable(data, record.Floor))
	local home = WorkerTrip.isHome(record)
	if op == "SetFloor" then
		local floorId = if args then Guard.string(args.Floor, MAX_FLOOR_LENGTH) else nil
		if not floorId or not WorkerConfig.MineById[floorId] then
			return false, "NoMine", id, nil
		elseif not home then
			return false, "Busy", id, nil
		elseif not WorkerService.reachable(data, floorId) then
			return false, "MineLocked", id, nil
		end
		record.Floor = floorId
		return true, nil, id, nil
	elseif op == "Send" then
		if not home then
			return false, "Busy", id, nil
		elseif not WorkerLogic.placedIds(data)[id] then
			return false, "NoPad", id, nil
		elseif WorkerService.rests(player, data, id) then
			return false, "NoSlot", id, nil
		elseif record.Floor == "" or not WorkerConfig.MineById[record.Floor] then
			return false, "NoMine", id, nil
		elseif not WorkerService.reachable(data, record.Floor) then
			return false, "MineLocked", id, nil
		elseif WorkerLogic.loadCount(record) >= WorkerConfig.capacity(record.Sack) then
			return false, "SackFull", id, nil
		end
		local luck = Bonuses.oreLuck(Bonuses.stats(player))
		WorkerTrip.send(record, now, math.random(1, 2 ^ 31 - 1), luck)
		return true, nil, id, nil
	elseif op == "Recall" then
		if home then
			return false, "NotHome", id, nil
		end
		WorkerTrip.recall(record, now)
		return true, nil, id, nil
	elseif op == "Collect" then
		if not home then
			return false, "NotHome", id, nil
		elseif WorkerLogic.loadCount(record) == 0 then
			return false, "Empty", id, nil
		end
		local moved = collect(player, data, record)
		if moved == 0 then
			return false, "PenFull", id, 0
		end
		return true, nil, id, moved
	elseif op == "UpgradeSack" then
		local level = if args then Guard.integer(args.Level, 1, 99) else nil
		local price = WorkerConfig.sackPrice(record.Sack)
		if price == nil then
			return false, "MaxSack", id, nil
		elseif level ~= record.Sack + 1 then
			return false, "Stale", id, nil
		elseif not EconomyService.spend(player, price, "WorkerSack") then
			return false, "NoCoins", id, nil
		end
		record.Sack += 1
		return true, nil, id, nil
	elseif op == "Sell" then
		if not home then
			return false, "NotHome", id, nil
		elseif WorkerLogic.loadCount(record) > 0 then
			return false, "CollectFirst", id, nil
		end
		local kind = WorkerConfig.kind(record.Kind)
		-- its pad: packed up off the plot first (MachineService's own pickup), then out of
		-- the build menu with its record, in one step
		local pads = padsOf[player]
		if pads then
			for machine in pads do
				if machine.Entry.C == id then
					local packed = MachineService.pickup(machine)
					if not packed then
						return false, "Stale", id, nil
					end
					break
				end
			end
		end
		local inventory = data.MachineInventory
		local stock = if type(inventory) == "table" then tonumber(inventory[kind.Machine]) or 0 else 0
		if stock < 1 then
			return false, "Stale", id, nil
		end
		inventory[kind.Machine] = if stock > 1 then stock - 1 else nil
		WorkerLogic.removeRecord(data, id)
		local refund = WorkerConfig.sellPrice(kind.Id)
		local coins = tonumber(data.Coins) or 0
		-- (a refund, not income: TotalEarned stays)
		data.Coins = (if coins == coins then coins else 0) + refund
		return true, nil, id, refund
	end
	return false, "BadGolem", id, nil
end

-- WorkerAction (op, arg): see the header.
local function onWorkerAction(player: Player, action: any, arg: any)
	local op = Guard.string(action, 16) or ""
	local ok, reason, id, count = WorkerService.act(player, op, arg)
	-- (a failed request may still have advanced a trip: the save follows either way)
	local data = DataService.get(player)
	if data then
		track(player, data)
	end
	DataService.changed(player)
	answer(player, op, ok, reason, id, count)
	if ok and op == "Sell" and count then
		Net.fire("Notify", player, { Text = `Golem sold: +{Format.money(count)}`, Kind = "Reward" })
	end
	if ok and op == "Collect" and count and count > 0 then
		local record = if data and id then WorkerLogic.find(data, id) else nil
		local left = if record then WorkerLogic.loadCount(record) else 0
		local text = if left > 0
			then `+{count} ore into your Ore Pen ({left} left in the sack: your pen is full)`
			else `+{count} ore into your Ore Pen`
		Net.fire("Notify", player, { Text = text, Kind = "Reward" })
	end
end

---------------------------------------------------------------- state

-- snapshot.Workers (see the header)
local function provide(player: Player, data: { [string]: any }, snapshot: { [string]: any })
	local placed = WorkerLogic.placedIds(data)
	local list = {}
	local workers = data.Workers
	if type(workers) == "table" and type(workers.List) == "table" then
		for _, record in workers.List do
			if type(record) == "table" and type(record.Id) == "number" and type(record.Load) == "table" then
				table.insert(list, {
					Id = record.Id,
					Kind = record.Kind,
					SellPrice = WorkerConfig.sellPrice(record.Kind),
					Sack = record.Sack,
					Capacity = WorkerConfig.capacity(record.Sack),
					Floor = record.Floor,
					State = record.State,
					Since = record.Since,
					Until = record.Until,
					Load = WorkerLogic.loadCount(record :: any),
					Placed = placed[record.Id] == true,
					Rests = WorkerService.rests(player, data, record.Id),
				})
			end
		end
	end
	local mines = {}
	local level = ElevatorService.blasterLevel(data)
	for _, mine in WorkerConfig.Mines do
		local floor = MineFloors.ById[mine.Id]
		if floor then
			table.insert(mines, {
				Id = mine.Id,
				Name = floor.Name,
				Index = floor.Index,
				Open = WorkerService.reachable(data, mine.Id),
				MinBlaster = floor.MinBlaster,
				-- a floor of the elevator not bought yet (the blaster opens it for buying: the
				-- golem needs only the floor bought, owner 2026-12-08)
				NeedsTicket = level >= floor.MinBlaster and MineFloors.priceOf(floor.Index) > 0 and not ElevatorService.bought(data, floor.Index),
			})
		end
	end
	snapshot.Workers = {
		Owned = WorkerLogic.owned(data),
		Slots = WorkerService.slotsFor(player),
		Mines = mines,
		List = list,
	}
end

local function watch(player: Player)
	if watched[player] then
		return
	end
	-- the pass bought or refunded mid-session: the slots change at once
	watched[player] = player:GetAttributeChangedSignal("Perk_" .. WorkerConfig.PassPerk):Connect(function()
		DataService.changed(player)
	end)
end

local function loaded(player: Player, data: { [string]: any })
	watch(player)
	-- offline work: every golem's trip up to now
	if advanceAll(player, data, clock()) then
		DataService.changed(player)
	end
	track(player, data)
end

-- Internals for the Lune tests only.
WorkerService._test = {
	spawned = spawned,
	removed = removed,
	provide = provide,
	action = onWorkerAction,
	loaded = loaded,
	step = step,
	padsOf = padsOf,
	active = active,
	setClock = function(fn: (() -> number)?)
		clock = fn or os.time
	end,
}

function WorkerService.init()
	for _, kind in WorkerConfig.Kinds do
		MachineService.register(kind.Machine, {
			spawned = spawned,
			removed = removed,
		})
	end
	StateService.addProvider(provide)
	Net.on("WorkerAction", onWorkerAction)
	DataService.onLoaded(loaded)
	DataService.onChanged(WorkerService.refresh)
	Players.PlayerRemoving:Connect(function(player: Player)
		local connection = watched[player]
		if connection then
			connection:Disconnect()
			watched[player] = nil
		end
		padsOf[player] = nil
		active[player] = nil
	end)
end

function WorkerService.start()
	task.spawn(function()
		while true do
			task.wait(WorkerService.Tick)
			local ok, err = pcall(step :: any)
			if not ok then
				warn(`[WorkerService] clock step failed: {err}`)
			end
		end
	end)
end

return WorkerService
