--[[
	WorkerLogic: the pure rules of the Golem Workers' save (WorkerConfig,
	docs/plans/GOLEM_WORKERS_PLAN.md). The server (WorkerService, ShopService,
	Migrations) and the Lune tests use the same code. Nothing here yields.

	Ownership: the Golem Pad ledger is the truth. Every pad a player has
	(placed in data.PlacedMachines + waiting in data.MachineInventory) is one
	golem, and each golem has one record in data.Workers.List. reconcile
	makes the two match: a missing record is created, a record without a pad
	gets a pad back into the inventory (a golem is never lost), and a placed
	pad's C (the machine's own setting) names the record living on it.
]]

local ItemData = require(script.Parent.Parent.Config.ItemData)
local WorkerConfig = require(script.Parent.Parent.Config.WorkerConfig)

local WorkerLogic = {}

export type Record = {
	Id: number,
	Sack: number,
	Floor: string,
	Load: { [string]: number },
	State: WorkerConfig.State,
	Since: number,
	Seed: number,
	Luck: number,
}

local PAD = WorkerConfig.MachineId
local MAX_KEY_LENGTH = 64
local MAX_FLOOR_LENGTH = 32
local MAX_COUNT = 1e6
local TWO32 = 4294967296

local function finite(v: any): boolean
	return type(v) == "number" and v == v and v > -math.huge and v < math.huge
end

local function whole(v: any): boolean
	return finite(v) and v == math.floor(v)
end

-- Is this saved entry a Golem Pad?
function WorkerLogic.isPad(entry: any): boolean
	return type(entry) == "table" and entry.Id == PAD
end

-- The placed Golem Pads, in saved order. A client's State snapshot has no
-- PlacedMachines, only Placed ({ Id, X, Z, R, L? }: BuildService): read that
-- there, so the shop's price and slot count match the server's.
function WorkerLogic.pads(data: { [string]: any }): { { [string]: any } }
	local out = {}
	local placed = data.PlacedMachines
	if placed == nil then
		placed = data.Placed
	end
	if type(placed) == "table" then
		for _, entry in placed do
			if WorkerLogic.isPad(entry) then
				table.insert(out, entry)
			end
		end
	end
	return out
end

-- Golem Pads waiting in the build inventory.
function WorkerLogic.inventory(data: { [string]: any }): number
	local inventory = data.MachineInventory
	local n = if type(inventory) == "table" then inventory[PAD] else nil
	return if finite(n) and n > 0 then math.floor(math.min(n, 1e9)) else 0
end

local function setInventory(data: { [string]: any }, n: number)
	local inventory = data.MachineInventory
	if type(inventory) ~= "table" then
		inventory = {}
		data.MachineInventory = inventory
	end
	-- (MachineInventory keeps no zero keys)
	inventory[PAD] = if n > 0 then n else nil
end

-- How many golems the player owns: every Golem Pad, placed or not.
function WorkerLogic.owned(data: { [string]: any }): number
	return #WorkerLogic.pads(data) + WorkerLogic.inventory(data)
end

-- A fresh golem record.
function WorkerLogic.newRecord(id: number): Record
	return {
		Id = id,
		Sack = 1,
		Floor = "",
		Load = {},
		State = WorkerConfig.States.Idle,
		Since = 0,
		Seed = 0,
		Luck = 0,
	}
end

-- A saved record made whole, or nil when it can't be one (no valid Id).
function WorkerLogic.clean(raw: any): Record?
	if type(raw) ~= "table" then
		return nil
	end
	local id = raw.Id
	if not (whole(id) and id >= 1 and id <= WorkerConfig.MaxWorkers) then
		return nil
	end
	local record = WorkerLogic.newRecord(id)
	record.Sack = WorkerConfig.sackLevel(raw.Sack)
	local floor = raw.Floor
	record.Floor = if type(floor) == "string" and #floor <= MAX_FLOOR_LENGTH then floor else ""
	local load = raw.Load
	if type(load) == "table" then
		for key, count in load do
			if
				type(key) == "string"
				and #key <= MAX_KEY_LENGTH
				and ItemData.parseKey(key) ~= nil
				and whole(count)
				and count >= 1
			then
				record.Load[key] = math.min(count, MAX_COUNT)
			end
		end
	end
	local state = raw.State
	record.State = if type(state) == "string" and WorkerConfig.States[state] then WorkerConfig.States[state] else WorkerConfig.States.Idle
	record.Since = if finite(raw.Since) and raw.Since >= 0 then math.floor(raw.Since) else 0
	record.Seed = if whole(raw.Seed) and raw.Seed >= 0 and raw.Seed < TWO32 then raw.Seed else 0
	record.Luck = if finite(raw.Luck) and raw.Luck >= 0 then raw.Luck else 0
	return record
end

-- The player's worker records (made whole first: writers only).
function WorkerLogic.list(data: { [string]: any }): { Record }
	local workers = data.Workers
	if type(workers) ~= "table" then
		workers = { List = {} }
		data.Workers = workers
	end
	if type(workers.List) ~= "table" then
		workers.List = {}
	end
	return workers.List
end

-- The record with this Id, or nil.
function WorkerLogic.find(data: { [string]: any }, id: any): Record?
	local workers = data.Workers
	local list = if type(workers) == "table" then workers.List else nil
	if type(list) ~= "table" then
		return nil
	end
	for _, record in list do
		if type(record) == "table" and record.Id == id then
			return record
		end
	end
	return nil
end

-- Ids of the golems standing on a placed pad: { [id] = true }.
function WorkerLogic.placedIds(data: { [string]: any }): { [number]: boolean }
	local out = {}
	for _, pad in WorkerLogic.pads(data) do
		if whole(pad.C) then
			out[pad.C] = true
		end
	end
	return out
end

-- Ores in a record's sack.
function WorkerLogic.loadCount(record: Record): number
	local n = 0
	for _, count in record.Load do
		n += count
	end
	return n
end

--[[
	Makes the records match the pads (see the header). Run on every load
	(Migrations) and after every golem bought (ShopService), in the same
	step as the write. Records are cleaned (junk and duplicate Ids go) and
	sorted by Id; new records take the lowest free Id. A placed pad keeps
	its golem when its C names a record no earlier pad claimed; any other
	pad gets the first unclaimed record (or none, past the records).
]]
function WorkerLogic.reconcile(data: { [string]: any })
	local workers = data.Workers
	if type(workers) ~= "table" then
		workers = {}
		data.Workers = workers
	end
	local list: { Record } = {}
	local ids: { [number]: boolean } = {}
	if type(workers.List) == "table" then
		for _, raw in workers.List do
			local record = WorkerLogic.clean(raw)
			if record and not ids[record.Id] then
				ids[record.Id] = true
				table.insert(list, record)
			end
		end
	end
	-- (a newer build's fields on the record table itself go: the version gate refuses its saves)
	for key in workers do
		if key ~= "List" then
			workers[key] = nil
		end
	end

	local pads = WorkerLogic.pads(data)
	local max = WorkerConfig.MaxWorkers
	local stock = WorkerLogic.inventory(data)
	-- more pads than there can be golems (junk): the inventory holds only what can be one
	if #pads + stock > max then
		stock = math.max(0, max - #pads)
		setInventory(data, stock)
	end
	local owned = #pads + stock
	-- a golem for every pad
	local free = 1
	while #list < math.min(owned, max) do
		while ids[free] do
			free += 1
		end
		ids[free] = true
		table.insert(list, WorkerLogic.newRecord(free))
	end
	-- a pad for every golem (never lose one)
	if #list > owned then
		stock += #list - owned
		setInventory(data, stock)
	end
	table.sort(list, function(a: Record, b: Record): boolean
		return a.Id < b.Id
	end)
	workers.List = list

	-- who lives on which pad
	local claimed: { [number]: boolean } = {}
	local homeless = {}
	for _, pad in pads do
		local c = pad.C
		if whole(c) and ids[c] and not claimed[c] then
			claimed[c] = true
		else
			pad.C = nil
			table.insert(homeless, pad)
		end
	end
	for _, pad in homeless do
		for _, record in list do
			if not claimed[record.Id] then
				claimed[record.Id] = true
				pad.C = record.Id
				break
			end
		end
	end
end

--[[
	The golem living on a placed pad `entry` (its spawn, place or load):
	keeps entry.C when it names a record no other placed pad claims,
	otherwise gives it the first unclaimed record (lowest Id). Returns the
	Id, or nil when every golem already has a pad (entry.C is cleared).
]]
function WorkerLogic.linkPad(data: { [string]: any }, entry: { [string]: any }): number?
	if not WorkerLogic.isPad(entry) then
		return nil
	end
	local claimed: { [number]: boolean } = {}
	for _, pad in WorkerLogic.pads(data) do
		if pad ~= entry and whole(pad.C) then
			claimed[pad.C] = true
		end
	end
	local c = entry.C
	if whole(c) and not claimed[c] and WorkerLogic.find(data, c) then
		return c
	end
	for _, record in WorkerLogic.list(data) do
		if not claimed[record.Id] then
			entry.C = record.Id
			return record.Id
		end
	end
	entry.C = nil
	return nil
end

return WorkerLogic
