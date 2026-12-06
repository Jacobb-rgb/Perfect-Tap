--[[
	WorkerTrip: a Golem Worker's trip as a timeline (pure; WorkerService on
	the server, the Lune tests). docs/plans/GOLEM_WORKERS_PLAN.md, phases 4-5.

	A record's State + Since (+ Until while walking) say everything:
	  Idle / Waiting  home on its pad (Waiting: with ore to collect)
	  ToMine          walking, Since .. Until (WorkerConfig.walkSeconds: the
	                  mine's walk / the golem kind's Walk)
	  Mining          from Since one ore every drillSeconds(Kind) until the sack
	                  is full; ore number k of the trip is rolled from the
	                  trip's Seed and k (and the Luck kept when it left),
	                  so the same moment always gives the same ores
	  Returning       walking home, Since .. Until
	advance(record, now, reachable) brings the record up to `now` (any jump:
	a second or a week offline) and is idempotent: calling it twice, or once
	per ore, adds exactly the same ores. Nothing here yields.
	A mine that is not reachable any more (a rebirth emptied the floors)
	turns a trip home at once with what it has.
]]

local BoostConfig = require(script.Parent.Parent.Config.BoostConfig)
local ItemData = require(script.Parent.Parent.Config.ItemData)
local MineFloors = require(script.Parent.Parent.Config.MineFloors)
local NightShiftConfig = require(script.Parent.Parent.Config.NightShiftConfig)
local WorkerConfig = require(script.Parent.Parent.Config.WorkerConfig)
local Rng = require(script.Parent.Parent.Util.Rng)
local WorkerLogic = require(script.Parent.WorkerLogic)

local WorkerTrip = {}

type Record = WorkerLogic.Record

local S = WorkerConfig.States
local TWO32 = 4294967296
-- (a jump never needs more than: ToMine -> Mining -> Returning -> home)
local MAX_STEPS = 6

-- Is the golem home on its pad (Idle / Waiting)?
function WorkerTrip.isHome(record: Record): boolean
	return record.State == S.Idle or record.State == S.Waiting
end

-- The floor a record works in (nil when none or one no golem works in).
function WorkerTrip.floorOf(record: Record): MineFloors.Floor?
	local id = record.Floor
	if type(id) ~= "string" or not WorkerConfig.MineById[id] then
		return nil
	end
	return MineFloors.ById[id]
end

--[[
	Ore number `k` (1, 2, ...) of a trip on `floor`: the floor's table, then
	the luck as the player's own mining has it (BoostConfig.upgradeOre).
	Never a secret ore (they come from players' rocks only).
]]
function WorkerTrip.rollOre(floor: MineFloors.Floor, seed: number, k: number, luck: number): string
	local rng = Rng.new((seed + k * 2654435761) % TWO32)
	local rolled = NightShiftConfig.pickOre(floor, rng:next())
	if luck > 1 then
		rolled = BoostConfig.upgradeOre(floor.Ores, luck, rolled, function(): number
			return rng:next()
		end)
	end
	return rolled
end

-- The ItemData storage key of a dirty ore (what a sack holds).
function WorkerTrip.keyOf(oreId: string): string
	return ItemData.storageKey({ K = "Raw", O = oreId })
end

-- Starts a trip from home (the caller checked WorkerTrip.canSend).
function WorkerTrip.send(record: Record, now: number, seed: number, luck: number)
	record.State = S.ToMine
	record.Since = now
	record.Until = now + WorkerConfig.walkSeconds(record.Floor, record.Kind)
	record.Seed = math.floor(math.abs(seed)) % TWO32
	-- the owner's luck, times its kind's (a better golem finds rarer ore: owner 2026-12-06)
	local own = if luck == luck and luck > 0 then luck else 1
	record.Luck = own * (1 + WorkerConfig.kind(record.Kind).Luck)
	record.Mined = 0
end

--[[
	Turns a trip home at `now` (CALL BACK, a locked mine): walking out it
	walks back as far as it came; mining it walks the whole way. Call
	advance(now) first so its ore up to now is in the sack.
]]
function WorkerTrip.recall(record: Record, now: number)
	if record.State == S.ToMine then
		local walked = math.clamp(now - record.Since, 0, math.max(0, record.Until - record.Since))
		record.State = S.Returning
		record.Since = now
		record.Until = now + walked
	elseif record.State == S.Mining then
		record.State = S.Returning
		record.Since = now
		record.Until = now + WorkerConfig.walkSeconds(record.Floor, record.Kind)
	end
end

-- Home at once (its pad packed up): the trip ends where it is, its ore stays in the sack.
function WorkerTrip.pocket(record: Record, now: number)
	if not WorkerTrip.isHome(record) then
		record.State = if WorkerLogic.loadCount(record) > 0 then S.Waiting else S.Idle
		record.Since = now
		record.Until = 0
	end
end

--[[
	Brings the record up to `now` (see the header). `reachable` = can the
	owner still get to the record's mine. Returns the ores added.
]]
function WorkerTrip.advance(record: Record, now: number, reachable: boolean): number
	local added = 0
	local drill = WorkerConfig.drillSeconds(record.Kind)
	for _ = 1, MAX_STEPS do
		local state = record.State
		if state == S.ToMine then
			if not reachable or WorkerTrip.floorOf(record) == nil then
				WorkerTrip.recall(record, now)
			elseif now >= record.Until then
				record.State = S.Mining
				record.Since = record.Until
				record.Until = 0
			else
				break
			end
		elseif state == S.Mining then
			local floor = WorkerTrip.floorOf(record)
			local capacity = WorkerConfig.capacity(record.Sack)
			if floor then
				local due = math.floor(math.max(0, now - record.Since) / drill)
				local held = WorkerLogic.loadCount(record)
				while record.Mined < due and held < capacity do
					record.Mined += 1
					local key = WorkerTrip.keyOf(WorkerTrip.rollOre(floor, record.Seed, record.Mined, record.Luck))
					record.Load[key] = (record.Load[key] or 0) + 1
					held += 1
					added += 1
				end
				if held >= capacity then
					-- full: home from the moment the last ore was drilled
					local done = record.Since + record.Mined * drill
					record.State = S.Returning
					record.Since = done
					record.Until = done + WorkerConfig.walkSeconds(record.Floor, record.Kind)
					continue
				end
			end
			if not reachable or floor == nil then
				WorkerTrip.recall(record, now)
			else
				break
			end
		elseif state == S.Returning then
			if now >= record.Until then
				record.State = if WorkerLogic.loadCount(record) > 0 then S.Waiting else S.Idle
				record.Since = record.Until
				record.Until = 0
			else
				break
			end
		else
			break
		end
	end
	return added
end

-- When advance next has something to do (nil while home).
function WorkerTrip.nextEvent(record: Record): number?
	local state = record.State
	if state == S.ToMine or state == S.Returning then
		return record.Until
	elseif state == S.Mining then
		return record.Since + (record.Mined + 1) * WorkerConfig.drillSeconds(record.Kind)
	end
	return nil
end

--[[
	Moves the sack's ore out through `take(key, count) -> taken` (the Ore
	Pen: it takes what fits), in a fixed key order. Returns the ores taken.
	An emptied sack leaves Waiting for Idle.
]]
function WorkerTrip.collect(record: Record, take: (string, number) -> number): number
	local keys = {}
	for key in record.Load do
		table.insert(keys, key)
	end
	table.sort(keys)
	local total = 0
	for _, key in keys do
		local count = record.Load[key]
		local taken = math.clamp(math.floor(take(key, count)), 0, count)
		if taken > 0 then
			total += taken
			local left = count - taken
			if left > 0 then
				record.Load[key] = left
			else
				record.Load[key] = nil
			end
		end
	end
	if record.State == S.Waiting and WorkerLogic.loadCount(record) == 0 then
		record.State = S.Idle
	end
	return total
end

-- 0..1 of the sack.
function WorkerTrip.fill(record: Record): number
	return math.clamp(WorkerLogic.loadCount(record) / WorkerConfig.capacity(record.Sack), 0, 1)
end

return WorkerTrip
