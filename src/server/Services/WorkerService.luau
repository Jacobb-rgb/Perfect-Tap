--[[
	WorkerService: the Golem Workers (WorkerConfig, WorkerLogic,
	docs/plans/GOLEM_WORKERS_PLAN.md). Not the pet golems (GolemService).

	Phase 2 (owning and placing):
	- A golem is bought in the Tech shop as a Golem Pad (ShopService: the
	  price climbs with the golems owned, no more than the golem slots, the
	  record is made in the same step). Build mode places the pad like any
	  machine (Placement: "WorkerLimit" past the golem slots).
	- The pad's behaviour here links each placed pad to its golem
	  (WorkerLogic.linkPad: the entry's C = the golem's Id) and paints the
	  pad model's attributes, which every client reads to build and pose the
	  golem standing on it (WorkerController; the server makes no golem
	  parts): WorkerId, State, Since, Floor, Fill (0..1 of its sack), Sack
	  (capacity), OwnerUserId. The model is tagged `Tag`.
	- Packing a pad up leaves its golem in the save without a pad (placed is
	  derived from the pads, never stored); placing a pad again gives it the
	  first golem without one.
	- The golem slots follow the "+2 Golem Slots" pass's perk at once: a
	  change of the perk attribute pushes the State (Build.WorkerSlots).
	- State: snapshot.Workers = { Owned, Slots, List = { { Id, Sack,
	  Capacity, Floor, State, Since, Load, Placed } } }.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local WorkerConfig = require(Shared.Config.WorkerConfig)
local WorkerLogic = require(Shared.Workers.WorkerLogic)
local Perks = require(script.Parent.Parent.Perks)
local DataService = require(script.Parent.DataService)
local MachineService = require(script.Parent.MachineService)
local StateService = require(script.Parent.StateService)

local WorkerService = {}

WorkerService.Tag = "GolemPad" -- CollectionService tag of a pad model (WorkerController)

type PlacedMachine = MachineService.PlacedMachine

-- each player's placed pads (at most a few)
local padsOf: { [Player]: { [PlacedMachine]: boolean } } = {}
local watched: { [Player]: RBXScriptConnection } = {}

-- The golem slots the player has now (4, 6 with the pass).
function WorkerService.slotsFor(player: Player): number
	return WorkerConfig.slots(Perks.has(player, WorkerConfig.PassPerk))
end

-- Writes the pad model's attributes from its golem's record (only what changed).
function WorkerService.paint(machine: PlacedMachine, record: WorkerLogic.Record?)
	if machine.Removed then
		return
	end
	if record then
		local capacity = WorkerConfig.capacity(record.Sack)
		MachineService.setAttrs(machine, {
			WorkerId = record.Id,
			State = record.State,
			Since = record.Since,
			Floor = record.Floor,
			Sack = capacity,
			Fill = math.clamp(WorkerLogic.loadCount(record) / capacity, 0, 1),
			OwnerUserId = machine.Owner.UserId,
		})
	else
		-- a pad with no golem (more pads than golems: a broken save)
		MachineService.setAttrs(machine, { WorkerId = 0, State = WorkerConfig.States.Idle, Fill = 0 })
	end
end

-- Repaints every pad of the player (after any save change: cheap, a few pads).
function WorkerService.refresh(player: Player)
	local pads = padsOf[player]
	local data = DataService.get(player)
	if not pads or not data then
		return
	end
	for machine in pads do
		local id = machine.Entry.C
		WorkerService.paint(machine, if id ~= nil then WorkerLogic.find(data, id) else nil)
	end
end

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
	local id = WorkerLogic.linkPad(data, machine.Entry)
	WorkerService.paint(machine, if id then WorkerLogic.find(data, id) else nil)
	if machine.Entry.C ~= before then
		DataService.changed(player)
	end
end

local function removed(machine: PlacedMachine, reason: MachineService.RemoveReason)
	local pads = padsOf[machine.Owner]
	if pads then
		pads[machine] = nil
		if next(pads) == nil then
			padsOf[machine.Owner] = nil
		end
	end
	if reason == "Pickup" then
		-- its golem waits in the save without a pad (Phase 4: a trip is called off here)
		DataService.changed(machine.Owner)
	end
end

-- snapshot.Workers (see the header)
local function provide(player: Player, data: { [string]: any }, snapshot: { [string]: any })
	local placed = WorkerLogic.placedIds(data)
	local list = {}
	local workers = data.Workers
	if type(workers) == "table" and type(workers.List) == "table" then
		for _, record in workers.List do
			if type(record) == "table" and type(record.Id) == "number" then
				table.insert(list, {
					Id = record.Id,
					Sack = record.Sack,
					Capacity = WorkerConfig.capacity(record.Sack),
					Floor = record.Floor,
					State = record.State,
					Since = record.Since,
					Load = if type(record.Load) == "table" then WorkerLogic.loadCount(record :: any) else 0,
					Placed = placed[record.Id] == true,
				})
			end
		end
	end
	snapshot.Workers = {
		Owned = WorkerLogic.owned(data),
		Slots = WorkerService.slotsFor(player),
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

-- Internals for the Lune tests only.
WorkerService._test = {
	spawned = spawned,
	removed = removed,
	provide = provide,
	padsOf = padsOf,
}

function WorkerService.init()
	MachineService.register(WorkerConfig.MachineId, {
		spawned = spawned,
		removed = removed,
	})
	StateService.addProvider(provide)
	DataService.onLoaded(function(player: Player)
		watch(player)
	end)
	DataService.onChanged(WorkerService.refresh)
	Players.PlayerRemoving:Connect(function(player: Player)
		local connection = watched[player]
		if connection then
			connection:Disconnect()
			watched[player] = nil
		end
		padsOf[player] = nil
	end)
end

function WorkerService.start() end

return WorkerService
