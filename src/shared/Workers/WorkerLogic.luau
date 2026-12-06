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

	clean repairs a record IN PLACE (a service may keep a reference to a
	record across a buy or a load) and drops every field it doesn't know:
	a new record field must be added to newRecord and clean. Ids go up to
	WorkerConfig.MaxRecordId (fixed), never #Prices, so a shorter price list
	can't delete golems.
]]

local ItemData = require(script.Parent.Parent.Config.ItemData)
local OreData = require(script.Parent.Parent.Config.OreData)
local WorkerConfig = require(script.Parent.Parent.Config.WorkerConfig)

local WorkerLogic = {}

export type Record = {
	Id: number,
	Kind: string, -- WorkerConfig.Kinds Id (its pad's kind)
	Sack: number,
	Floor: string,
	Load: { [string]: number },
	State: WorkerConfig.State,
	Since: number, -- os.time() the state began (WorkerTrip)
	Until: number, -- os.time() a walk ends (0 when not walking)
	Seed: number, -- the trip's ore rolls
	Luck: number, -- the owner's ore luck when the trip began
	Mined: number, -- ores drilled this trip
}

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

-- The kind (WorkerConfig.Kinds Id) of a saved entry that is a golem's pad, else nil.
function WorkerLogic.kindOfPad(entry: any): string?
	if type(entry) ~= "table" then
		return nil
	end
	local kind = WorkerConfig.KindByMachine[entry.Id]
	return if kind then kind.Id else nil
end

-- Is this saved entry a golem's pad (any kind)?
function WorkerLogic.isPad(entry: any): boolean
	return WorkerLogic.kindOfPad(entry) ~= nil
end

-- The placed golem pads (of `kindId`, or every kind), in saved order. A client's
-- State snapshot has no PlacedMachines, only Placed ({ Id, X, Z, R, L? }:
-- BuildService): read that there, so the shop's slot count matches the server's.
function WorkerLogic.pads(data: { [string]: any }, kindId: string?): { { [string]: any } }
	local out = {}
	local placed = data.PlacedMachines
	if placed == nil then
		placed = data.Placed
	end
	if type(placed) == "table" then
		for _, entry in placed do
			local kind = WorkerLogic.kindOfPad(entry)
			if kind and (kindId == nil or kind == kindId) then
				table.insert(out, entry)
			end
		end
	end
	return out
end

-- Golem pads (of `kindId`, or every kind) waiting in the build inventory.
function WorkerLogic.inventory(data: { [string]: any }, kindId: string?): number
	local inventory = data.MachineInventory
	if type(inventory) ~= "table" then
		return 0
	end
	local total = 0
	for _, kind in WorkerConfig.Kinds do
		if kindId == nil or kind.Id == kindId then
			local n = inventory[kind.Machine]
			if finite(n) and n > 0 then
				total += math.floor(math.min(n, 1e9))
			end
		end
	end
	return total
end

local function setInventory(data: { [string]: any }, kindId: string, n: number)
	local inventory = data.MachineInventory
	if type(inventory) ~= "table" then
		inventory = {}
		data.MachineInventory = inventory
	end
	-- (MachineInventory keeps no zero keys)
	inventory[WorkerConfig.kind(kindId).Machine] = if n > 0 then n else nil
end

-- How many golems the player owns: every golem pad, placed or not.
function WorkerLogic.owned(data: { [string]: any }): number
	return #WorkerLogic.pads(data) + WorkerLogic.inventory(data)
end

-- How many golems of one kind the player owns.
function WorkerLogic.ownedOf(data: { [string]: any }, kindId: string): number
	return #WorkerLogic.pads(data, kindId) + WorkerLogic.inventory(data, kindId)
end

-- A fresh golem record (a Stone golem unless `kindId` says otherwise).
function WorkerLogic.newRecord(id: number, kindId: string?): Record
	return {
		Id = id,
		Kind = WorkerConfig.kind(kindId).Id,
		Sack = 1,
		Floor = "",
		Load = {},
		State = WorkerConfig.States.Idle,
		Since = 0,
		Until = 0,
		Seed = 0,
		Luck = 0,
		Mined = 0,
	}
end

-- A sack's ore key made whole: a renamed ore (OreData.Renamed) takes its new id (the
-- save's renameOres walks values, not keys), anything that still isn't an item goes.
local function oreKey(key: any): string?
	if type(key) ~= "string" or #key > MAX_KEY_LENGTH then
		return nil
	end
	if ItemData.parseKey(key) ~= nil then
		return key
	end
	local kind, ore, rest = string.match(key, "^([^|]*)|([^|]*)(.*)$")
	local renamed = if ore then OreData.Renamed[ore] else nil
	if kind and rest and renamed then
		local moved = kind .. "|" .. renamed .. rest
		if ItemData.parseKey(moved) ~= nil then
			return moved
		end
	end
	return nil
end

-- Repairs a saved record in place (see the header); nil when it can't be one (no valid Id).
function WorkerLogic.clean(raw: any): Record?
	if type(raw) ~= "table" then
		return nil
	end
	local id = raw.Id
	if not (whole(id) and id >= 1 and id <= WorkerConfig.MaxRecordId) then
		return nil
	end
	local defaults = WorkerLogic.newRecord(id)
	-- the ore first (a table: rebuilt below), then every unknown field goes
	local oldLoad = raw.Load
	for key in raw do
		if (defaults :: any)[key] == nil then
			raw[key] = nil
		end
	end
	-- (a golem saved before the kinds, 2026-12-06, is a Stone golem)
	raw.Kind = WorkerConfig.kind(raw.Kind).Id
	raw.Sack = WorkerConfig.sackLevel(raw.Sack)
	local floor = raw.Floor
	raw.Floor = if type(floor) == "string" and #floor <= MAX_FLOOR_LENGTH then floor else ""
	local load: { [string]: number } = {}
	if type(oldLoad) == "table" then
		for key, count in oldLoad do
			local fixed = oreKey(key)
			if fixed and whole(count) and count >= 1 then
				load[fixed] = math.min((load[fixed] or 0) + count, MAX_COUNT)
			end
		end
	end
	if type(oldLoad) == "table" then
		table.clear(oldLoad)
		for key, count in load do
			oldLoad[key] = count
		end
		raw.Load = oldLoad
	else
		raw.Load = load
	end
	local state = raw.State
	raw.State = if type(state) == "string" and WorkerConfig.States[state] then WorkerConfig.States[state] else WorkerConfig.States.Idle
	raw.Since = if finite(raw.Since) and raw.Since >= 0 then math.floor(raw.Since) else 0
	raw.Until = if finite(raw.Until) and raw.Until >= 0 then math.floor(raw.Until) else 0
	raw.Seed = if whole(raw.Seed) and raw.Seed >= 0 and raw.Seed < TWO32 then raw.Seed else 0
	raw.Luck = if finite(raw.Luck) and raw.Luck >= 0 then raw.Luck else 0
	raw.Mined = if whole(raw.Mined) and raw.Mined >= 0 then math.min(raw.Mined, MAX_COUNT) else 0
	return raw :: Record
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
	Makes the records match the pads (see the header), kind by kind. Run on
	every load (Migrations) and after every golem bought (ShopService), in the
	same step as the write. Records are cleaned (junk and duplicate Ids go)
	and sorted by Id; new records take the lowest free Id. A placed pad keeps
	its golem when its C names a record of its kind no earlier pad claimed;
	any other pad gets the first unclaimed record of its kind (or none).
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

	-- (the most golems a save can hold: WorkerConfig.MaxRecordId)
	local max = WorkerConfig.MaxRecordId
	local room = max - #WorkerLogic.pads(data)
	local free = 1
	for _, kind in WorkerConfig.Kinds do
		local pads = WorkerLogic.pads(data, kind.Id)
		local stock = WorkerLogic.inventory(data, kind.Id)
		-- more pads than there can be golems (junk): the inventory holds only what can be one
		if stock > math.max(0, room) then
			stock = math.max(0, room)
			setInventory(data, kind.Id, stock)
		end
		room -= stock
		local owned = #pads + stock
		local have = 0
		for _, record in list do
			if record.Kind == kind.Id then
				have += 1
			end
		end
		-- a golem for every pad of this kind
		while have < owned and #list < max do
			while ids[free] do
				free += 1
			end
			ids[free] = true
			table.insert(list, WorkerLogic.newRecord(free, kind.Id))
			have += 1
		end
		-- a pad for every golem of this kind (never lose one)
		if have > owned then
			setInventory(data, kind.Id, stock + have - owned)
		end
	end
	table.sort(list, function(a: Record, b: Record): boolean
		return a.Id < b.Id
	end)
	workers.List = list

	-- who lives on which pad (a record of the pad's own kind)
	local kindOf: { [number]: string } = {}
	for _, record in list do
		kindOf[record.Id] = record.Kind
	end
	local claimed: { [number]: boolean } = {}
	local homeless = {}
	for _, pad in WorkerLogic.pads(data) do
		local c = pad.C
		if whole(c) and kindOf[c] == WorkerLogic.kindOfPad(pad) and not claimed[c] then
			claimed[c] = true
		else
			pad.C = nil
			table.insert(homeless, pad)
		end
	end
	for _, pad in homeless do
		local kind = WorkerLogic.kindOfPad(pad)
		for _, record in list do
			if record.Kind == kind and not claimed[record.Id] then
				claimed[record.Id] = true
				pad.C = record.Id
				break
			end
		end
	end
end

-- Takes golem `id`'s record out of the save (it was sold). Returns the record, or nil.
function WorkerLogic.removeRecord(data: { [string]: any }, id: number): Record?
	local list = WorkerLogic.list(data)
	for i, record in list do
		if record.Id == id then
			table.remove(list, i)
			return record
		end
	end
	return nil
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
	local kind = WorkerLogic.kindOfPad(entry)
	local c = entry.C
	local named = if whole(c) then WorkerLogic.find(data, c) else nil
	if named and named.Kind == kind and not claimed[c] then
		return c
	end
	for _, record in WorkerLogic.list(data) do
		if record.Kind == kind and not claimed[record.Id] then
			entry.C = record.Id
			return record.Id
		end
	end
	entry.C = nil
	return nil
end

return WorkerLogic
