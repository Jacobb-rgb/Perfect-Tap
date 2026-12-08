-- The Automated Miner + Ore Cleaner (owner 2026-11-29 / 11-30, docs/plans/GOLEM_WORKERS_PLAN.md
-- phases 6-8): the owner's prices and times, no Bellows on them, at most 5 miners, the model's
-- chute and drill, the miner that works only with a cleaner in front (one ore at a time, the
-- deepest reachable floor), the cleaner's ore straight into the Ore Pen, the batched toast,
-- and offline work.
return function(T, Loader)
	local roblox = require("@lune/roblox") :: any
	local Instance = roblox.Instance
	local MachineData = Loader.requirePath("ReplicatedStorage.Shared.Config.MachineData")
	local EconomyConfig = Loader.requirePath("ReplicatedStorage.Shared.Config.EconomyConfig")
	local MineFloors = Loader.requirePath("ReplicatedStorage.Shared.Config.MineFloors")
	local Placement = Loader.requirePath("ReplicatedStorage.Shared.Machines.Placement")
	local Grid = Loader.requirePath("ReplicatedStorage.Shared.Machines.Grid")
	local MachineBuilder = Loader.requirePath("ReplicatedStorage.Shared.Builders.MachineBuilder")
	local WorkerBuilder = Loader.requirePath("ReplicatedStorage.Shared.Builders.WorkerBuilder")
	local Net = Loader.requirePath("ReplicatedStorage.Shared.Net")
	local DataTemplate = Loader.requirePath("ServerScriptService.Server.Data.DataTemplate")
	local DataService = Loader.requirePath("ServerScriptService.Server.Services.DataService")
	local MachineService = Loader.requirePath("ServerScriptService.Server.Services.MachineService")
	local PenService = Loader.requirePath("ServerScriptService.Server.Services.PenService")
	local Bonuses = Loader.requirePath("ServerScriptService.Server.Bonuses")
	local MinerService = Loader.requirePath("ServerScriptService.Server.Services.MinerService")

	local MINER, CLEANER = "AutoMiner", "AutoCleaner"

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

	-- a miner at (4, 8) facing -Z and an Ore Cleaner covering its front cell
	local function pairLayout(): ({ any }, any, any)
		local miner = { Id = MINER, X = 4, Z = 8, R = 0 }
		local ox, oz = Grid.outputCell(MINER, 4, 8, 0)
		local cleaner = { Id = CLEANER, X = ox - 1, Z = oz - 1, R = 0 }
		return { miner, cleaner }, miner, cleaner
	end

	T.test("AutoMiner: the owner's prices and times; no Bellows on them; the cleaner is the Ore Cleaner", function()
		local miner, cleaner = MachineData.ById[MINER], MachineData.ById[CLEANER]
		T.eq(miner.Price, 300e3, "the miner: 300K")
		T.eq(cleaner.Price, 100e3, "the cleaner: 100K")
		T.eq(cleaner.Name, "Ore Cleaner")
		T.eq(cleaner.PenSink, true)
		local times = {}
		for level = 0, MachineData.upgradeMax(MINER, "Speed") do
			table.insert(times, tostring(MachineData.processTime(miner, 0, level)))
		end
		T.eq(table.concat(times, "/"), "8/7/6/5/4/3", "miner: 8 s down to 3 s")
		times = {}
		for level = 0, MachineData.upgradeMax(CLEANER, "Speed") do
			table.insert(times, tostring(MachineData.processTime(cleaner, 0, level)))
		end
		T.eq(table.concat(times, "/"), "3/2.5/2/1.5/1", "cleaner: 3 s down to 1 s")
		T.eq(MachineData.processTime(miner, 5, 0), 8, "Bellows doesn't change the owner's times")
		T.truthy(EconomyConfig.TechShop.ById[MINER], "sold in the Tech shop")
		T.truthy(EconomyConfig.TechShop.ById["Upgrade:AutoMiner:Speed"], "its speed upgrade too")
		T.eq(miner.NoIntake, true, "nothing goes into the miner")
	end)

	T.test("AutoMiner: five on a plot at most; the model: drill, rock cracks, chute to the Output", function()
		local entries = {}
		for i = 0, 4 do
			table.insert(entries, { Id = MINER, X = i * 3, Z = 0, R = 0 })
		end
		local ok, reason = Placement.validate(entries, MINER, 0, 10, 0, nil)
		T.eq(ok, false)
		T.eq(reason, "MinerLimit")
		T.truthy(Placement.Reasons.MinerLimit)
		local model = MachineBuilder.build(MINER)
		local base = model.PrimaryPart
		local out = base:FindFirstChild("Output")
		T.truthy(out and (out.CFrame.Position - Grid.outputLocal(MINER)).Magnitude < 1e-3, "Output at Grid.outputLocal")
		T.truthy(base:FindFirstChild("ChuteTop"), "the chute's top")
		T.truthy(base:FindFirstChild("Prompt"), "its Upgrades prompt point")
		local count, spin, cracks = 0, 0, 0
		for _, d in model:GetDescendants() do
			if d:IsA("BasePart") then
				count += 1
				if d:GetAttribute("Spin") == true then
					spin += 1
				elseif d.Name == "OreCrack" then
					cracks += 1
				end
			end
		end
		T.le(count, WorkerBuilder.MinerMaxParts, "part budget")
		T.truthy(spin >= 4, "a drill that turns")
		T.truthy(cracks >= 2, "glowing cracks")
	end)

	T.test("AutoMiner: the shop refuses a miner past the plot's cap (placed + in the Build menu)", function()
		local entry = EconomyConfig.TechShop.ById[MINER]
		local data = { MachineInventory = { [MINER] = 2 }, PlacedMachines = {} } :: any
		for i = 1, 2 do
			table.insert(data.PlacedMachines, { Id = MINER, X = i * 3, Z = 0, R = 0 })
		end
		table.insert(data.PlacedMachines, { Id = CLEANER, X = 20, Z = 0, R = 0 })
		local price, reason = EconomyConfig.techPrice(entry, data, 1)
		T.eq(price, MachineData.ById[MINER].Price, "the 5th: 2 placed + 2 waiting + 1")
		T.eq(reason, nil)
		price, reason = EconomyConfig.techPrice(entry, data, 2)
		T.eq(price, nil, "a 6th would never fit on the plot: its coins aren't taken")
		T.eq(reason, "MinerLimit")
		T.truthy(EconomyConfig.TechShop.Reasons.MinerLimit, "the shop says why")
		data.MachineInventory[MINER] = 3
		T.eq(select(2, EconomyConfig.techPrice(entry, data, 1)), "MinerLimit")
		-- a client State has Placed, not PlacedMachines: the card agrees with the server
		local state = { MachineInventory = { [MINER] = 0 }, Placed = data.PlacedMachines } :: any
		T.eq(EconomyConfig.placedCount(state, MINER), 2)
		T.eq(EconomyConfig.placedCount(state, CLEANER), 1)
		-- other machines have no such cap
		local cleaner = EconomyConfig.TechShop.ById[CLEANER]
		T.eq(select(2, EconomyConfig.techPrice(cleaner, { MachineInventory = { [CLEANER] = 40 } }, 1)), nil)
	end)

	T.test("AutoMiner: pairs in a saved layout; offline work at the slower machine's pace into the pen", function()
		local data = deepCopy(DataTemplate)
		local entries, miner, cleaner = pairLayout()
		data.PlacedMachines = entries
		local pairsList = MinerService.pairs(data)
		T.eq(#pairsList, 1)
		T.truthy(pairsList[1].Miner == miner and pairsList[1].Cleaner == cleaner)
		data.PlacedMachines = { miner }
		T.eq(#MinerService.pairs(data), 0, "no cleaner, no pair")
		data.PlacedMachines = { miner, { Id = CLEANER, X = 10, Z = 0, R = 0 } }
		T.eq(#MinerService.pairs(data), 0, "a cleaner elsewhere doesn't count")
		data.PlacedMachines = entries
		local stored = {}
		local i = 0
		local function random(): number
			i += 1
			return (i * 0.6180339887) % 1
		end
		local made, kinds = MinerService.offline(data, 60, 1, random, function(desc): boolean
			table.insert(stored, desc)
			return true
		end)
		T.eq(made, 7, "60 s at 8 s an ore (the miner is the slower)")
		T.eq(#stored, 7)
		local quarry = MineFloors.ById.Quarry
		for _, desc in stored do
			T.eq(desc.K, "Clean", "cleaned")
			T.truthy(quarry.Ores[desc.O] ~= nil, "a floor-1 ore for a blaster 1 player")
			T.truthy(desc.G ~= nil, "with a grade")
		end
		local labels = 0
		for _ in kinds do
			labels += 1
		end
		T.truthy(labels >= 1)
		local room = 3
		made = MinerService.offline(data, 3600, 1, random, function(): boolean
			room -= 1
			return room >= 0
		end)
		T.eq(made, 3, "stops when the pen is full")
		T.eq(MinerService.offline(data, 0, 1, random, function(): boolean
			return true
		end), 0)
	end)

	T.test("AutoMiner: works only with a cleaner in front, one ore at a time; the cleaner's ore goes into the pen", function()
		local data = deepCopy(DataTemplate)
		local player: any = { UserId = 404, Name = "Driller", Parent = true, attrs = {} }
		player.GetAttribute = function(_, k)
			return player.attrs[k]
		end
		local saved = {}
		local function patch(t: any, key: string, value: any)
			table.insert(saved, { t, key, rawget(t, key) })
			rawset(t, key, value)
		end
		local front: any = nil
		local pushed = {}
		local toasts = {}
		patch(DataService, "get", function(p)
			return if p == player then data else nil
		end)
		patch(DataService, "changed", function() end)
		patch(Bonuses, "stats", function()
			return {}
		end)
		patch(Bonuses, "oreLuck", function()
			return 1
		end)
		patch(MachineService, "atCell", function()
			return front
		end)
		patch(MachineService, "pushOut", function(machine, desc)
			table.insert(pushed, desc)
			machine.Entry.Out = machine.Entry.Out or {}
			table.insert(machine.Entry.Out, desc)
		end)
		patch(Net, "fire", function(name, _p, payload)
			if name == "Notify" then
				table.insert(toasts, payload.Text)
			end
		end)
		MinerService._test.setRoll(function(): number
			return 0.42
		end)
		local ok, err = pcall(function()
			local model = Instance.new("Model")
			local entry = { Id = MINER, X = 4, Z = 8, R = 0 }
			local machine: any = { Model = model, Id = MINER, Owner = player, Entry = entry, PlotId = 1, X = 4, Z = 8, R = 0, L = 0, State = {}, Removed = false }
			MinerService._test.spawned(machine)
			MinerService._test.tick(machine, 100)
			T.eq(model:GetAttribute("Status"), "NeedsCleaner", "no cleaner: it waits and says so")
			T.eq(#pushed, 0)
			local _, _, cleanerEntry = pairLayout()
			front = { Id = CLEANER, Removed = false, Entry = cleanerEntry }
			MinerService._test.tick(machine, 100)
			T.eq(model:GetAttribute("Status"), nil, "a cleaner in front: working")
			T.eq(#pushed, 0, "the timer just started")
			MinerService._test.tick(machine, 107.9)
			T.eq(#pushed, 0)
			MinerService._test.tick(machine, 108)
			T.eq(#pushed, 1, "one ore after 8 s")
			T.eq(pushed[1].K, "Raw")
			T.truthy(MineFloors.ById.Quarry.Ores[pushed[1].O] ~= nil)
			T.eq(model:GetAttribute("Made"), 1)
			T.eq(model:GetAttribute("MadeOre"), pushed[1].O)
			MinerService._test.tick(machine, 200)
			T.eq(#pushed, 1, "the last ore still waits for the cleaner: no new one")
			entry.Out = nil
			MinerService._test.tick(machine, 200)
			T.eq(#pushed, 2, "it was taken: the next one")
			T.truthy(data.AutoMine.At > 0, "the last work time is kept (offline)")
			-- the cleaner's clean ore into the pen, one toast for several
			local cleanerMachine: any = { Owner = player, Id = CLEANER }
			T.truthy(MinerService._test.sink(cleanerMachine, { K = "Clean", O = "Coal", G = "Clean" }))
			T.truthy(MinerService._test.sink(cleanerMachine, { K = "Clean", O = "Coal", G = "Clean" }))
			T.truthy(MinerService._test.sink(cleanerMachine, { K = "Clean", O = "Copper", G = "Pristine" }))
			T.eq(#data.Storage, 3)
			MinerService._test.results[player].At = 0
			MinerService._test.flush()
			T.eq(#toasts, 1, "one toast for three ores")
			T.truthy(string.find(toasts[1], "+3 ore", 1, true) ~= nil, toasts[1])
			-- a full pen: the cleaner waits
			local capacity = PenService.capacityOf(data)
			for _ = #data.Storage + 1, capacity do
				table.insert(data.Storage, { K = "Raw", O = "Coal" })
			end
			T.eq(MinerService._test.sink(cleanerMachine, { K = "Clean", O = "Coal", G = "Clean" }), false)
		end)
		MinerService._test.setRoll(nil)
		for k = #saved, 1, -1 do
			rawset(saved[k][1], saved[k][2], saved[k][3])
		end
		for p in MinerService._test.results do
			MinerService._test.results[p] = nil
		end
		if not ok then
			error(err, 0)
		end
	end)

	T.test("AutoMiner: grades follow the cleaner's odds; the toast text names the most first", function()
		local odds = { Rough = 0.6, Clean = 0.4 }
		T.eq(MinerService.rollGrade(odds, 0), "Rough")
		T.eq(MinerService.rollGrade(odds, 0.59), "Rough")
		T.eq(MinerService.rollGrade(odds, 0.61), "Clean")
		T.eq(MinerService.rollGrade(odds, 0.999), "Clean")
		local text = MinerService.toastText(6, { ["Copper (Clean)"] = 1, ["Coal (Clean)"] = 3, ["Iron (Rough)"] = 1, ["Tin (Clean)"] = 1 })
		T.truthy(string.find(text, "Ore Cleaner: +6 ore into your Ore Pen: 3 Coal (Clean)", 1, true) == 1, text)
		T.truthy(string.find(text, "more", 1, true) ~= nil, "past three kinds: and more")
		T.truthy(string.find(MinerService.toastText(2, { A = 2 }, true), "While you were away", 1, true) == 1)
	end)
end
