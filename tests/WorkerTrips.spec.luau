-- Golem Workers, phases 3-5 (docs/plans/GOLEM_WORKERS_PLAN.md): a trip as a timeline
-- (WorkerTrip: send, walk, drill one ore every DrillSeconds, home when the sack is full,
-- the same ores however often it is advanced, offline weeks capped by the sack, call
-- back, a lost mine, collect into a pen with little room) and WorkerService's
-- WorkerAction (every refusal, the clock, offline work on load, a pad packed up mid-trip).
return function(T, Loader)
	local WorkerConfig = Loader.requirePath("ReplicatedStorage.Shared.Config.WorkerConfig")
	local WorkerLogic = Loader.requirePath("ReplicatedStorage.Shared.Workers.WorkerLogic")
	local WorkerTrip = Loader.requirePath("ReplicatedStorage.Shared.Workers.WorkerTrip")
	local MineFloors = Loader.requirePath("ReplicatedStorage.Shared.Config.MineFloors")
	local NightShiftConfig = Loader.requirePath("ReplicatedStorage.Shared.Config.NightShiftConfig")
	local Placement = Loader.requirePath("ReplicatedStorage.Shared.Machines.Placement")
	local Net = Loader.requirePath("ReplicatedStorage.Shared.Net")
	local DataTemplate = Loader.requirePath("ServerScriptService.Server.Data.DataTemplate")
	local DataService = Loader.requirePath("ServerScriptService.Server.Services.DataService")
	local Bonuses = Loader.requirePath("ServerScriptService.Server.Bonuses")
	local WorkerService = Loader.requirePath("ServerScriptService.Server.Services.WorkerService")

	local S = WorkerConfig.States
	local DRILL = WorkerConfig.DrillSeconds
	local WALK = WorkerConfig.walkSeconds("Quarry")
	local T0 = 1000000

	local function deepCopy(v: any): any
		if type(v) ~= "table" then
			return v
		end
		local out = {}
		for k, x in v do
			out[k] = deepCopy(x)
		end
		return out
	end

	local function quarryRecord(): any
		local record = WorkerLogic.newRecord(1)
		record.Floor = "Quarry"
		return record
	end

	local function loadString(record: any): string
		local keys = {}
		for key, count in record.Load do
			table.insert(keys, `{key}={count}`)
		end
		table.sort(keys)
		return table.concat(keys, ",")
	end

	T.test("WorkerTrip: walk out, drill one ore every DrillSeconds, home full, wait", function()
		local r = quarryRecord()
		WorkerTrip.send(r, T0, 12345, 1)
		T.eq(r.State, S.ToMine)
		T.eq(r.Until, T0 + WALK)
		T.eq(WorkerTrip.nextEvent(r), T0 + WALK)
		T.eq(WorkerTrip.advance(r, T0 + WALK - 1, true), 0)
		T.eq(r.State, S.ToMine, "still walking")
		WorkerTrip.advance(r, T0 + WALK, true)
		T.eq(r.State, S.Mining)
		T.eq(r.Since, T0 + WALK)
		T.eq(WorkerTrip.advance(r, T0 + WALK + 3 * DRILL + 1, true), 3, "three ores drilled")
		T.eq(WorkerLogic.loadCount(r), 3)
		T.eq(WorkerTrip.nextEvent(r), T0 + WALK + 4 * DRILL)
		local cap = WorkerConfig.capacity(r.Sack)
		WorkerTrip.advance(r, T0 + WALK + cap * DRILL + 2, true)
		T.eq(WorkerLogic.loadCount(r), cap, "the sack full, no more")
		T.eq(r.State, S.Returning)
		T.eq(r.Since, T0 + WALK + cap * DRILL, "home from the moment the last ore was drilled")
		T.eq(r.Until, r.Since + WALK)
		WorkerTrip.advance(r, r.Until, true)
		T.eq(r.State, S.Waiting, "home, waiting to be collected")
		T.eq(WorkerTrip.nextEvent(r), nil)
		T.eq(WorkerTrip.fill(r), 1)
	end)

	T.test("WorkerTrip: the same ores however often it is advanced; a week offline stops at a full sack", function()
		local a, b = quarryRecord(), quarryRecord()
		WorkerTrip.send(a, T0, 777, 1)
		WorkerTrip.send(b, T0, 777, 1)
		for t = T0, T0 + 2 * WALK + 30 * DRILL, 1 do
			WorkerTrip.advance(a, t, true)
		end
		WorkerTrip.advance(b, T0 + 7 * 86400, true)
		T.eq(loadString(a), loadString(b), "second by second = one jump")
		T.eq(WorkerLogic.loadCount(b), WorkerConfig.capacity(b.Sack))
		T.eq(b.State, S.Waiting)
		T.eq(a.State, S.Waiting)
		-- every ore is a real ore of the quarry's table, never a secret one
		local quarry = MineFloors.ById.Quarry
		for key in b.Load do
			local ore = string.split(key, "|")[2]
			T.truthy(quarry.Ores[ore] ~= nil, ore .. " is a quarry ore")
			T.eq(string.split(key, "|")[1], "Raw", "dirty ore")
		end
		-- another seed, another sack
		local c = quarryRecord()
		WorkerTrip.send(c, T0, 778, 1)
		WorkerTrip.advance(c, T0 + 86400, true)
		T.eq(WorkerLogic.loadCount(c), WorkerConfig.capacity(c.Sack))
	end)

	T.test("WorkerTrip: a better kind walks and drills faster and takes the owner's luck up", function()
		local royal = WorkerLogic.newRecord(1, "Royal")
		royal.Floor = "Quarry"
		WorkerTrip.send(royal, T0, 9, 2)
		T.eq(royal.Until, T0 + WorkerConfig.walkSeconds("Quarry", "Royal"), "half the Stone golem's walk")
		T.eq(royal.Luck, 2 * 1.5, "the owner's luck x 1.5")
		WorkerTrip.advance(royal, royal.Until + 10 * WorkerConfig.drillSeconds("Royal"), true)
		T.eq(WorkerLogic.loadCount(royal), 10, "an ore every 2 s")
		local stone = quarryRecord()
		WorkerTrip.send(stone, T0, 9, 2)
		T.eq(stone.Luck, 2, "a Stone golem adds nothing")
		WorkerTrip.advance(stone, stone.Until + 10 * WorkerConfig.drillSeconds("Royal"), true)
		T.eq(WorkerLogic.loadCount(stone), 4, "an ore every 5 s")
	end)

	T.test("WorkerTrip: rolls follow the floor's table; luck only ever moves an ore up", function()
		local floor = MineFloors.ById.Quarry
		local plain = 0
		for k = 1, 200 do
			local ore = WorkerTrip.rollOre(floor, 99, k, 1)
			T.truthy(floor.Ores[ore] ~= nil, ore)
			T.eq(WorkerTrip.rollOre(floor, 99, k, 1), ore, "same seed and k, same ore")
			if ore == NightShiftConfig.pickOre(floor, 0) then
				plain += 1
			end
		end
		T.truthy(plain > 0, "the commonest ore shows up")
		for k = 1, 50 do
			local lucky = WorkerTrip.rollOre(floor, 5, k, 50)
			T.truthy(floor.Ores[lucky] ~= nil, "a lucky roll stays on the floor's table")
		end
	end)

	T.test("WorkerTrip: call back, a lost mine, a packed-up pad, collect into a pen with little room", function()
		local r = quarryRecord()
		WorkerTrip.send(r, T0, 1, 1)
		WorkerTrip.advance(r, T0 + 10, true)
		WorkerTrip.recall(r, T0 + 10)
		T.eq(r.State, S.Returning)
		T.eq(r.Until, T0 + 20, "back as far as it came")
		WorkerTrip.advance(r, T0 + 20, true)
		T.eq(r.State, S.Idle, "home with nothing")

		WorkerTrip.send(r, T0 + 100, 1, 1)
		WorkerTrip.advance(r, T0 + 100 + WALK + 4 * DRILL, true)
		T.eq(WorkerLogic.loadCount(r), 4)
		WorkerTrip.recall(r, T0 + 100 + WALK + 4 * DRILL)
		T.eq(r.Until, T0 + 100 + 2 * WALK + 4 * DRILL, "from the mine the whole way")
		WorkerTrip.advance(r, r.Until, true)
		T.eq(r.State, S.Waiting, "home with 4 ores")

		local lost = quarryRecord()
		WorkerTrip.send(lost, T0, 2, 1)
		WorkerTrip.advance(lost, T0 + WALK + 2 * DRILL, true)
		WorkerTrip.advance(lost, T0 + WALK + 2 * DRILL + 1, false)
		T.eq(lost.State, S.Returning, "a mine out of reach turns it home")
		T.eq(WorkerLogic.loadCount(lost), 2, "with what it had")

		local pocketed = quarryRecord()
		WorkerTrip.send(pocketed, T0, 3, 1)
		WorkerTrip.advance(pocketed, T0 + WALK + 3 * DRILL, true)
		WorkerTrip.pocket(pocketed, T0 + WALK + 3 * DRILL)
		T.eq(pocketed.State, S.Waiting)
		T.eq(WorkerLogic.loadCount(pocketed), 3)

		-- the pen takes 2 of the 4: two stay in the sack, it stays Waiting
		local room = 2
		local moved = WorkerTrip.collect(r, function(_key: string, count: number): number
			local take = math.min(room, count)
			room -= take
			return take
		end)
		T.eq(moved, 2)
		T.eq(WorkerLogic.loadCount(r), 2)
		T.eq(r.State, S.Waiting)
		room = 99
		T.eq(WorkerTrip.collect(r, function(_key: string, count: number): number
			return count
		end), 2)
		T.eq(r.State, S.Idle, "an empty sack: free again")
		T.eq(next(r.Load), nil)
	end)

	---------------------------------------------------------------- WorkerService

	local function setup(): any
		local w: any = { notes = {}, changed = 0, now = T0 }
		local player: any = { UserId = 901, Name = "Golemist", attrs = {} }
		player.GetAttribute = function(_, key)
			return player.attrs[key]
		end
		player.SetAttribute = function(_, key, value)
			player.attrs[key] = value
		end
		player.GetAttributeChangedSignal = function()
			return { Connect = function() return { Disconnect = function() end } end }
		end
		w.player = player
		w.data = deepCopy(DataTemplate)
		w.data.Coins = 1e12
		w.data.MachineInventory[WorkerConfig.MachineId] = 2
		WorkerLogic.reconcile(w.data)
		w.pad = Placement.commitPlace(w.data, WorkerConfig.MachineId, 0, 0, 0, Placement.limits(0, false, 4))
		WorkerLogic.linkPad(w.data, w.pad)
		local saved = {}
		local function patch(t: any, key: string, value: any)
			table.insert(saved, { t, key, rawget(t, key) })
			rawset(t, key, value)
		end
		patch(DataService, "get", function(p)
			return if p == player then w.data else nil
		end)
		patch(DataService, "changed", function()
			w.changed += 1
		end)
		patch(Net, "fire", function(name, p, payload)
			table.insert(w.notes, { Name = name, Payload = payload })
		end)
		patch(Bonuses, "stats", function()
			return {}
		end)
		patch(Bonuses, "oreLuck", function()
			return 1
		end)
		WorkerService._test.setClock(function()
			return w.now
		end)
		w.act = function(op: string, arg: any): any
			WorkerService._test.action(player, op, arg)
			local last
			for i = #w.notes, 1, -1 do
				if w.notes[i].Name == "ActionResult" then
					last = w.notes[i].Payload
					break
				end
			end
			return last
		end
		w.restore = function()
			WorkerService._test.setClock(nil)
			for i = #saved, 1, -1 do
				rawset(saved[i][1], saved[i][2], saved[i][3])
			end
			for p in WorkerService._test.active do
				WorkerService._test.active[p] = nil
			end
		end
		return w
	end

	local function run(fn: (any) -> ())
		local w = setup()
		local ok, err = pcall(fn, w)
		w.restore()
		if not ok then
			error(err, 0)
		end
	end

	T.test("WorkerService: pick a mine (only unlocked ones), send, every refusal answered", function()
		run(function(w)
			local id = w.pad.C
			T.eq(id, 1)
			local r = w.act("Send", { Id = id })
			T.eq(r.Ok, false)
			T.eq(r.Reason, "NoMine", "no mine chosen")
			r = w.act("SetFloor", { Id = id, Floor = "EmberCaves" })
			T.eq(r.Reason, "MineLocked", "blaster 1 can't reach the Ember Caves")
			r = w.act("SetFloor", { Id = id, Floor = "Narnia" })
			T.eq(r.Reason, "NoMine")
			r = w.act("SetFloor", { Id = id, Floor = "Quarry" })
			T.eq(r.Ok, true)
			T.eq(WorkerLogic.find(w.data, id).Floor, "Quarry", "saved")
			r = w.act("Send", { Id = 2 })
			T.eq(r.Reason, "NoPad", "golem 2 has no pad on the plot")
			r = w.act("Send", { Id = 7 })
			T.eq(r.Reason, "BadGolem")
			r = w.act("Send", { Id = "1" })
			T.eq(r.Reason, "BadGolem", "junk ids")
			r = w.act("Send", { Id = id })
			T.eq(r.Ok, true)
			local record = WorkerLogic.find(w.data, id)
			T.eq(record.State, S.ToMine)
			T.truthy(WorkerService._test.active[w.player], "the clock watches it")
			r = w.act("SetFloor", { Id = id, Floor = "Quarry" })
			T.eq(r.Reason, "Busy", "no mine change while out")
			r = w.act("Send", { Id = id })
			T.eq(r.Reason, "Busy")
			r = w.act("Collect", { Id = id })
			T.eq(r.Reason, "NotHome")
			-- the clock: ores come in as time passes, the pad's Fill follows on refresh
			w.now = T0 + WALK + 5 * DRILL
			WorkerService._test.step()
			T.eq(WorkerLogic.loadCount(record), 5)
			r = w.act("Recall", { Id = id })
			T.eq(r.Ok, true)
			T.eq(record.State, S.Returning)
			w.now = record.Until
			WorkerService._test.step()
			T.eq(record.State, S.Waiting)
			r = w.act("Recall", { Id = id })
			T.eq(r.Reason, "NotHome")
		end)
	end)

	T.test("WorkerService: collect into the Ore Pen (the rest stays when it fills), Stats.WorkerOres", function()
		run(function(w)
			local id = w.pad.C
			w.act("SetFloor", { Id = id, Floor = "Quarry" })
			w.act("Send", { Id = id })
			w.now = T0 + 7 * 86400 -- a week away
			WorkerService._test.loaded(w.player, w.data)
			local record = WorkerLogic.find(w.data, id)
			T.eq(record.State, S.Waiting, "offline: home with a full sack")
			T.eq(WorkerLogic.loadCount(record), 25)
			-- an almost full pen: room for 3
			local capacity = Loader.requirePath("ServerScriptService.Server.Services.PenService").capacityOf(w.data)
			for _ = 1, capacity - 3 do
				table.insert(w.data.Storage, { K = "Raw", O = "Coal" })
			end
			local r = w.act("Collect", { Id = id })
			T.eq(r.Ok, true)
			T.eq(r.Count, 3)
			T.eq(WorkerLogic.loadCount(record), 22, "the rest waits in the sack")
			T.eq(record.State, S.Waiting)
			T.eq(w.data.Stats.WorkerOres, 3)
			r = w.act("Collect", { Id = id })
			T.eq(r.Ok, false)
			T.eq(r.Reason, "PenFull")
			-- room again: the rest comes in, the golem is free
			w.data.Storage = {}
			r = w.act("Collect", { Id = id })
			T.eq(r.Count, 22)
			T.eq(record.State, S.Idle)
			T.eq(w.act("Collect", { Id = id }).Reason, "Empty", "a second press finds nothing")
			T.eq(#w.data.Storage, 22)
			for _, item in w.data.Storage do
				T.eq(item.K, "Raw")
			end
		end)
	end)

	T.test("WorkerService: the sack upgrade (Level = the next one), coins, the top", function()
		run(function(w)
			local id = w.pad.C
			local record = WorkerLogic.find(w.data, id)
			local coins = w.data.Coins
			T.eq(w.act("UpgradeSack", { Id = id, Level = 3 }).Reason, "Stale")
			T.eq(w.act("UpgradeSack", { Id = id, Level = 2 }).Ok, true)
			T.eq(record.Sack, 2)
			T.eq(coins - w.data.Coins, WorkerConfig.Sacks[2].Price)
			T.eq(w.act("UpgradeSack", { Id = id, Level = 2 }).Reason, "Stale", "a double tap buys once")
			w.data.Coins = 10
			T.eq(w.act("UpgradeSack", { Id = id, Level = 3 }).Reason, "NoCoins")
			T.eq(record.Sack, 2)
			w.data.Coins = 1e12
			T.truthy(w.act("UpgradeSack", { Id = id, Level = 3 }).Ok)
			T.truthy(w.act("UpgradeSack", { Id = id, Level = 4 }).Ok)
			T.eq(w.act("UpgradeSack", { Id = id, Level = 5 }).Reason, "MaxSack")
			T.eq(WorkerConfig.capacity(record.Sack), 200)
		end)
	end)

	T.test("WorkerService: selling a golem: home with an empty sack, half its price back, pad and record gone", function()
		run(function(w)
			local two = WorkerLogic.find(w.data, 2)
			two.Load["Raw|Coal||"] = 2
			T.eq(w.act("Sell", { Id = 2 }).Reason, "CollectFirst", "never sell its ore away")
			two.Load = {}
			local coins, earned = w.data.Coins, w.data.TotalEarned
			local r = w.act("Sell", { Id = 2 })
			T.eq(r.Ok, true)
			T.eq(r.Count, 125e3, "half the Stone golem's 250K")
			T.eq(w.data.Coins - coins, 125e3)
			T.eq(w.data.TotalEarned, earned, "a refund, not income")
			T.eq(WorkerLogic.find(w.data, 2), nil, "its record gone")
			T.eq(w.data.MachineInventory[WorkerConfig.MachineId], nil, "its pad gone from the build menu")
			T.eq(WorkerLogic.owned(w.data), 1)
			T.eq(w.act("Sell", { Id = 2 }).Reason, "BadGolem", "sold once")
			-- out working: not now
			local id = w.pad.C
			w.act("SetFloor", { Id = id, Floor = "Quarry" })
			w.act("Send", { Id = id })
			T.eq(w.act("Sell", { Id = id }).Reason, "NotHome")
		end)
	end)

	T.test("WorkerService: floors 4-6: open for a golem once the floor is bought (it rides the elevator)", function()
		run(function(w)
			local id = w.pad.C
			w.data.BlasterLevel = 10
			T.eq(WorkerService.reachable(w.data, "SunkenPalace"), false, "not bought yet")
			T.eq(w.act("SetFloor", { Id = id, Floor = "SunkenPalace" }).Reason, "MineLocked")
			w.data.Upgrades.Floors = { SunkenPalace = true }
			T.eq(WorkerService.reachable(w.data, "SunkenPalace"), true, "bought: open")
			T.eq(w.act("SetFloor", { Id = id, Floor = "SunkenPalace" }).Ok, true)
			T.eq(w.act("Send", { Id = id }).Ok, true, "off it goes, by the elevator")
			local snapshot = {}
			WorkerService._test.provide(w.player, w.data, snapshot)
			T.eq(snapshot.Workers.Mines[4].Open, true, "the window shows it open")
			-- the floor bought is all it needs (owner 2026-12-08): even a lower blaster level now
			w.data.BlasterLevel = 1
			T.eq(WorkerService.reachable(w.data, "SunkenPalace"), true, "bought: the golem rides there")
			T.eq(WorkerService.reachable(w.data, "EmberCaves"), false, "floors 1-3 still follow the blaster")
		end)
	end)

	T.test("WorkerService: a golem past the slots rests; a packed-up pad ends the trip with its ore", function()
		run(function(w)
			-- six golems owned, the pass refunded: golems 5 and 6 rest
			w.data.MachineInventory[WorkerConfig.MachineId] = 5
			WorkerLogic.reconcile(w.data)
			T.eq(WorkerService.rests(w.player, w.data, 4), false)
			T.eq(WorkerService.rests(w.player, w.data, 5), true)
			w.player.attrs["Perk_" .. WorkerConfig.PassPerk] = true
			T.eq(WorkerService.rests(w.player, w.data, 6), false, "with the pass all six work")
			w.player.attrs["Perk_" .. WorkerConfig.PassPerk] = nil
			-- out working, then its pad is packed up
			local id = w.pad.C
			w.act("SetFloor", { Id = id, Floor = "Quarry" })
			w.act("Send", { Id = id })
			w.now = T0 + WALK + 6 * DRILL
			local machine: any = { Owner = w.player, Entry = w.pad, Model = nil, Removed = true, PlotId = 1 }
			Placement.commitPickup(w.data, w.pad)
			WorkerService._test.removed(machine, "Pickup")
			local record = WorkerLogic.find(w.data, id)
			T.eq(record.State, S.Waiting, "home at once")
			T.eq(WorkerLogic.loadCount(record), 6, "with its ore")
			T.eq(w.act("Send", { Id = id }).Reason, "NoPad", "no pad: it can't go")
			-- the State snapshot lists the mines and which are open
			local snapshot = {}
			WorkerService._test.provide(w.player, w.data, snapshot)
			T.eq(#snapshot.Workers.Mines, #WorkerConfig.Mines)
			T.eq(snapshot.Workers.Mines[1].Open, true)
			T.eq(snapshot.Workers.Mines[2].Open, false)
			T.eq(snapshot.Workers.List[1].Placed, false)
		end)
	end)
end
