-- Golem Workers, phase 2 (owner 2026-11-29 / 11-30, docs/plans/GOLEM_WORKERS_PLAN.md):
-- the config and the owner's prices, the Golem Pad machine, the price that climbs with
-- the golems owned, the golem slots (4, 6 with the pass) in the shop and in build mode,
-- the records matched to the pads (never losing a golem), the pad <-> golem link, the
-- save version, the pad and golem models, and WorkerService's pad behaviour.
return function(T, Loader)
	local WorkerConfig = Loader.requirePath("ReplicatedStorage.Shared.Config.WorkerConfig")
	local WorkerLogic = Loader.requirePath("ReplicatedStorage.Shared.Workers.WorkerLogic")
	local MachineData = Loader.requirePath("ReplicatedStorage.Shared.Config.MachineData")
	local EconomyConfig = Loader.requirePath("ReplicatedStorage.Shared.Config.EconomyConfig")
	local Placement = Loader.requirePath("ReplicatedStorage.Shared.Machines.Placement")
	local Grid = Loader.requirePath("ReplicatedStorage.Shared.Machines.Grid")
	local MachineBuilder = Loader.requirePath("ReplicatedStorage.Shared.Builders.MachineBuilder")
	local WorkerBuilder = Loader.requirePath("ReplicatedStorage.Shared.Builders.WorkerBuilder")
	local Net = Loader.requirePath("ReplicatedStorage.Shared.Net")
	local DataTemplate = Loader.requirePath("ServerScriptService.Server.Data.DataTemplate")
	local Migrations = Loader.requirePath("ServerScriptService.Server.Data.Migrations")
	local DataService = Loader.requirePath("ServerScriptService.Server.Services.DataService")
	local ShopService = Loader.requirePath("ServerScriptService.Server.Services.ShopService")
	local WorkerService = Loader.requirePath("ServerScriptService.Server.Services.WorkerService")

	local PAD = WorkerConfig.MachineId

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

	local function fresh(): { [string]: any }
		local data = deepCopy(DataTemplate)
		data.Coins = 1e15
		return data
	end

	local function pad(x: number, z: number, c: any?): { [string]: any }
		return { Id = PAD, X = x, Z = z, R = 0, C = c }
	end

	local function ids(data: { [string]: any }): string
		local out = {}
		for _, record in data.Workers.List do
			table.insert(out, tostring(record.Id))
		end
		return table.concat(out, ",")
	end

	T.test("Workers: the four kinds at the owner's prices, 4 slots + 2 with the pass, the sack levels", function()
		-- (owner 2026-12-06: Stone 250K, Lava 5M, Crystal 100M, Royal 2.5B, money only; each
		-- better one drills and walks faster and finds rarer ore)
		local names, prices = {}, {}
		for i, kind in WorkerConfig.Kinds do
			table.insert(names, kind.Id)
			table.insert(prices, tostring(kind.Price))
			T.eq(WorkerConfig.KindByMachine[kind.Machine], kind, kind.Id .. " by its pad")
			if i > 1 then
				local before = WorkerConfig.Kinds[i - 1]
				T.truthy(kind.Price > before.Price, kind.Id .. " costs more")
				T.truthy(kind.DrillSeconds < before.DrillSeconds, kind.Id .. " drills faster")
				T.truthy(kind.Walk > before.Walk, kind.Id .. " walks faster")
				T.truthy(kind.Luck > before.Luck, kind.Id .. " finds rarer ore")
			end
		end
		T.eq(table.concat(names, "/"), "Stone/Lava/Crystal/Royal")
		T.eq(table.concat(prices, "/"), "250000/5000000/100000000/2500000000")
		T.eq(WorkerConfig.Kinds[1].Machine, PAD, "the Stone golem keeps the old pad id")
		T.eq(WorkerConfig.kind("Nope").Id, "Stone", "an unknown kind is a Stone golem")
		T.eq(WorkerConfig.sellPrice("Royal"), 1.25e9, "sold for half (owner)")
		T.eq(WorkerConfig.walkSeconds("Quarry", "Royal"), 15, "the Royal golem walks twice as fast")
		T.eq(WorkerConfig.walkSeconds("Quarry", "Stone"), 30)
		T.eq(WorkerConfig.drillSeconds("Lava"), 4)
		T.eq(WorkerConfig.MaxWorkers, WorkerConfig.BaseSlots + WorkerConfig.PassSlots)
		T.eq(WorkerConfig.slots(false), 4)
		T.eq(WorkerConfig.slots(true), 6)
		local caps = {}
		for _, sack in WorkerConfig.Sacks do
			table.insert(caps, sack.Capacity)
		end
		T.eq(table.concat(caps, "/"), "25/50/100/200", "the sack (owner: keep)")
		T.eq(WorkerConfig.Sacks[1].Price, 0, "level 1 comes with the golem")
		T.eq(WorkerConfig.capacity(nil), 25)
		T.eq(WorkerConfig.capacity(99), 200)
		T.eq(WorkerConfig.slotsText(3, 4), "Golem Slots: 3 / 4")
	end)

	T.test("Workers: the Golem Pad is a machine with no slot, no intake, no front output, the price not doubled", function()
		local info = MachineData.ById[PAD]
		T.truthy(info, "a machine")
		T.eq(info.Price, 250e3, "the first golem's price (PriceKept)")
		T.eq(info.SlotFree, true)
		T.eq(info.NoIntake, true)
		T.eq(info.Behaviour, WorkerConfig.Behaviour)
		T.eq(info.Category, "Workers")
		T.eq(info.Size[1], 2)
		T.eq(info.Size[2], 2)
		T.eq(Grid.outputLocal(PAD), nil, "nothing comes out of its front")
		T.truthy(EconomyConfig.TechShop.ById[PAD], "sold in the Tech shop")
		local machines = Placement.counts({ pad(0, 0), pad(4, 0) })
		T.eq(machines, 0, "pads take no machine slots")
	end)

	T.test("Workers: each kind's own price in the shop, one per buy, a card per kind", function()
		local data = fresh()
		for _, kind in WorkerConfig.Kinds do
			local entry = EconomyConfig.TechShop.ById[kind.Machine]
			T.truthy(entry, kind.Id .. " sold in the Tech shop")
			T.eq(EconomyConfig.techPrice(entry, data, 1), kind.Price, kind.Id .. " price")
			local info = MachineData.ById[kind.Machine]
			T.eq(info.Price, kind.Price, kind.Id .. ": its price not doubled")
			T.eq(info.Behaviour, WorkerConfig.Behaviour)
			T.eq(info.SlotFree, true)
		end
		local entry = EconomyConfig.TechShop.ById[PAD]
		data.MachineInventory[PAD] = 3
		T.eq(EconomyConfig.techPrice(entry, data, 1), 250e3, "the price doesn't climb any more")
		local _, reason = EconomyConfig.techPrice(entry, data, 2)
		T.eq(reason, "BadCount", "one golem per buy")
		data.MachineInventory[PAD] = WorkerConfig.MaxRecordId
		local price, top = EconomyConfig.techPrice(entry, data, 1)
		T.eq(price, nil)
		T.eq(top, "MaxGolems", "past every golem a save can hold")
		T.eq(EconomyConfig.TechShop.Reasons.NoGolemSlots, WorkerConfig.Reasons.NoGolemSlots)
	end)

	T.test("Workers: records follow the pads kind by kind; a pad only ever holds its own kind", function()
		local data = fresh()
		data.MachineInventory.GolemPadLava = 1
		data.MachineInventory[PAD] = 1
		WorkerLogic.reconcile(data)
		local kinds = {}
		for _, record in data.Workers.List do
			kinds[record.Kind] = (kinds[record.Kind] or 0) + 1
		end
		T.eq(kinds.Stone, 1)
		T.eq(kinds.Lava, 1)
		-- a Lava pad placed: the Lava golem stands on it, not the Stone one
		local lava = { Id = "GolemPadLava", X = 0, Z = 0, R = 0 }
		table.insert(data.PlacedMachines, lava)
		data.MachineInventory.GolemPadLava = nil
		local id = WorkerLogic.linkPad(data, lava)
		T.eq(WorkerLogic.find(data, id).Kind, "Lava")
		-- a save from before the kinds: its golems are Stone golems
		local old = fresh()
		old.MachineInventory[PAD] = 1
		old.Workers.List = { { Id = 1, Sack = 2 } }
		WorkerLogic.reconcile(old)
		T.eq(old.Workers.List[1].Kind, "Stone")
		T.eq(old.Workers.List[1].Sack, 2, "its sack kept")
		-- a record whose pad kind is gone gets its own pad back (never a golem lost)
		local lost = fresh()
		lost.Workers.List = { WorkerLogic.newRecord(1, "Crystal") }
		WorkerLogic.reconcile(lost)
		T.eq(lost.MachineInventory.GolemPadCrystal, 1)
		T.eq(WorkerLogic.ownedOf(lost, "Crystal"), 1)
		T.eq(WorkerLogic.removeRecord(lost, 1).Kind, "Crystal")
		T.eq(#lost.Workers.List, 0)
	end)

	T.test("Workers: reconcile makes one record per pad, never loses a golem, links every placed pad", function()
		local data = fresh()
		data.MachineInventory[PAD] = 2
		WorkerLogic.reconcile(data)
		T.eq(ids(data), "1,2", "a record for each pad bought")
		T.eq(data.Workers.List[1].Sack, 1)
		T.eq(data.Workers.List[1].State, "Idle")
		T.eq(data.Workers.List[1].Floor, "")

		-- more records than pads (a broken save): the pads come back, no golem goes
		local extra = fresh()
		extra.Workers.List = { WorkerLogic.newRecord(1), WorkerLogic.newRecord(2), WorkerLogic.newRecord(5) }
		extra.PlacedMachines = { pad(0, 0, 5) }
		WorkerLogic.reconcile(extra)
		T.eq(ids(extra), "1,2,5", "every golem kept")
		T.eq(extra.MachineInventory[PAD], 2, "two pads back in the build menu")
		T.eq(extra.PlacedMachines[1].C, 5, "the placed pad keeps its golem")
		T.eq(WorkerLogic.owned(extra), 3)

		-- two pads naming the same golem, one naming nobody: each gets its own
		local twins = fresh()
		twins.PlacedMachines = { pad(0, 0, 2), pad(4, 0, 2), pad(8, 0, 77) }
		WorkerLogic.reconcile(twins)
		T.eq(ids(twins), "1,2,3")
		T.eq(twins.PlacedMachines[1].C, 2, "the first claim wins")
		T.eq(twins.PlacedMachines[2].C, 1, "the next free golem")
		T.eq(twins.PlacedMachines[3].C, 3)
		local seen = {}
		for _, entry in twins.PlacedMachines do
			T.falsy(seen[entry.C], "one golem per pad")
			seen[entry.C] = true
		end

		-- junk records and junk fields are cleaned; duplicate Ids go
		local junk = fresh()
		junk.MachineInventory[PAD] = 2
		junk.Workers = {
			Extra = "x",
			List = {
				"junk",
				{ Id = 0 },
				{ Id = 2, Sack = 9, Floor = 5, State = "Dancing", Since = -4, Seed = 0.5, Luck = 0 / 0, Load = {
					["Raw|Coal||"] = 3,
					["Nope"] = 2,
					["Raw|Iron||"] = -1,
					[7] = 1,
				} },
				{ Id = 2, Sack = 1 },
			},
		}
		WorkerLogic.reconcile(junk)
		T.eq(ids(junk), "1,2")
		local two = WorkerLogic.find(junk, 2)
		T.eq(two.Sack, 4, "a sack level past the top is the top")
		T.eq(two.Floor, "")
		T.eq(two.State, "Idle")
		T.eq(two.Since, 0)
		T.eq(two.Seed, 0)
		T.eq(two.Luck, 0)
		T.eq(two.Load["Raw|Coal||"], 3, "real ore stays")
		T.eq(WorkerLogic.loadCount(two), 3, "junk ore keys and counts go")
		T.eq(junk.Workers.Extra, nil)

		-- far more pads than golems can exist: the build menu is trimmed, placed pads stay
		local flood = fresh()
		flood.MachineInventory[PAD] = 500
		flood.PlacedMachines = { pad(0, 0) }
		WorkerLogic.reconcile(flood)
		T.eq(WorkerLogic.owned(flood), WorkerConfig.MaxRecordId)
		T.eq(#flood.Workers.List, WorkerConfig.MaxRecordId)

		-- running it again changes nothing
		local before = deepCopy(twins)
		WorkerLogic.reconcile(twins)
		T.eq(ids(twins), ids(before))
		for i, entry in twins.PlacedMachines do
			T.eq(entry.C, before.PlacedMachines[i].C, "the links stay")
		end
	end)

	T.test("Workers: records are repaired in place, renamed ores stay, a shorter price list loses no golem", function()
		local OreData = Loader.requirePath("ReplicatedStorage.Shared.Config.OreData")
		local data = fresh()
		data.MachineInventory[PAD] = 2
		WorkerLogic.reconcile(data)
		local held = data.Workers.List[2]
		held.Load["Raw|Coal||"] = 4
		data.MachineInventory[PAD] = 3 -- a golem bought
		WorkerLogic.reconcile(data)
		T.truthy(data.Workers.List[2] == held, "a service's reference to a record stays the record")
		T.eq(held.Load["Raw|Coal||"], 4)
		-- an ore renamed after it went into a sack (OreData.Renamed) keeps its count under the new id
		local old, new
		for from, to in OreData.Renamed do
			if OreData.ById[to] and not OreData.ById[from] then
				old, new = from, to
				break
			end
		end
		if old then
			held.Load[`Raw|{old}||`] = 3
			WorkerLogic.reconcile(data)
			T.eq(held.Load[`Raw|{new}||`], 3, `{old} is {new} now`)
			T.eq(held.Load[`Raw|{old}||`], nil)
		end
		-- golem Ids past the price list (a shorter list one day) are kept
		local many = fresh()
		many.Workers.List = { WorkerLogic.newRecord(1), WorkerLogic.newRecord(9) }
		many.MachineInventory[PAD] = 2
		WorkerLogic.reconcile(many)
		T.eq(ids(many), "1,9", "golem 9 stays")
		T.truthy(WorkerConfig.MaxRecordId > WorkerConfig.MaxWorkers)
	end)

	T.test("Workers: a Golem Pad stays on the ground (no platform deck)", function()
		T.falsy(Placement.fitsOnDeck(PAD))
		local entries = { { Id = "Platform", X = 0, Z = 0, R = 0 } }
		local ok, reason = Placement.validate(entries, PAD, 0, 0, 0, nil, nil, 1)
		T.eq(ok, false)
		T.eq(reason, "BadInput")
	end)

	T.test("Workers: the shop card: slots, BUY refused past the slots, MAX past every golem a save holds", function()
		local TechShopView = Loader.requirePath("StarterPlayer.StarterPlayerScripts.Client.UI.TechShopView")
		local function card(state: any): any
			for _, c in TechShopView.cards(state, 1e15) do
				if c.Item == PAD then
					return c
				end
			end
			return nil
		end
		local function stateWith(owned: number, slots: number): any
			local s = fresh()
			s.PlacedMachines = nil
			s.Placed = {}
			s.MachineInventory[PAD] = if owned > 0 then owned else nil
			s.Build = { MachineSlots = 10, ConveyorSlots = 40, MachinesUsed = 0, ConveyorsUsed = 0, WorkerSlots = slots }
			return s
		end
		local first = card(stateWith(0, 4))
		T.truthy(first, "the golem card")
		T.truthy(string.find(first.Detail, "Golem Slots: 0 / 4", 1, true) ~= nil, first.Detail)
		T.truthy(first.Buys[1].CanBuy)
		local full = card(stateWith(4, 4))
		T.falsy(full.Buys[1].CanBuy, "no BUY past the slots")
		T.eq(full.Buys[1].Reason, "NoGolemSlots")
		T.eq(full.Buys[1].Price, 250e3, "the Stone golem's price still shows")
		local six = card(stateWith(6, 6))
		T.eq(six.Buys[1].Reason, "NoGolemSlots", "every slot used, the pass too")
		local top = card(stateWith(WorkerConfig.MaxRecordId, WorkerConfig.MaxRecordId))
		T.eq(top.Done, true, "past every golem a save can hold: MAX")
		T.eq(top.PriceText, "MAX")
		T.eq(top.Buys[1].Text, "MAX")
	end)

	T.test("Workers: a pad placed or spawned gets its golem (linkPad)", function()
		local data = fresh()
		data.MachineInventory[PAD] = 3
		WorkerLogic.reconcile(data)
		local a = pad(0, 0)
		table.insert(data.PlacedMachines, a)
		T.eq(WorkerLogic.linkPad(data, a), 1, "the first golem without a pad")
		local b = pad(4, 0, 1)
		table.insert(data.PlacedMachines, b)
		T.eq(WorkerLogic.linkPad(data, b), 2, "golem 1 is taken: the next one")
		T.eq(b.C, 2)
		T.eq(WorkerLogic.linkPad(data, a), 1, "a pad keeps its own golem")
		local c = pad(8, 0, 3)
		table.insert(data.PlacedMachines, c)
		T.eq(WorkerLogic.linkPad(data, c), 3)
		local d = pad(12, 0)
		table.insert(data.PlacedMachines, d)
		T.eq(WorkerLogic.linkPad(data, d), nil, "no golem left for a fourth pad")
		T.eq(d.C, nil)
		T.eq(WorkerLogic.linkPad(data, { Id = "Conveyor", X = 0, Z = 0, R = 0 }), nil, "not a pad")
		local placed = WorkerLogic.placedIds(data)
		T.truthy(placed[1] and placed[2] and placed[3])
	end)

	T.test("Workers: build mode refuses a pad past the golem slots; moves never check them", function()
		local entries = { pad(0, 0), pad(2, 0), pad(4, 0), pad(6, 0) }
		local four = Placement.limits(0, false, 4)
		T.eq(four.Workers, 4)
		local ok, reason = Placement.validate(entries, PAD, 8, 8, 0, four)
		T.eq(ok, false)
		T.eq(reason, "WorkerLimit")
		T.eq(Placement.Reasons.WorkerLimit, WorkerConfig.Reasons.WorkerLimit)
		T.truthy(Placement.validate(entries, PAD, 8, 8, 0, Placement.limits(0, false, 6)), "the pass's two more")
		T.truthy(Placement.validate(entries, PAD, 8, 8, 0, Placement.limits(0, false, nil)), "no golem limit given")
		T.truthy(Placement.validate(entries, PAD, 8, 8, 0, four, entries[1]), "moving a pad")
		T.truthy(Placement.validate(entries, "Crusher", 8, 8, 0, four), "other machines don't care")
	end)

	T.test("Workers: save Version 19, and a load matches the records to the pads", function()
		T.eq(DataTemplate.Version, 19)
		T.eq(Migrations.Latest, 19)
		local data = fresh()
		data.Version = 18
		data.Workers = nil
		data.MachineInventory[PAD] = 1
		data.PlacedMachines = { pad(0, 0, 40) }
		Migrations.run(data, 1000)
		T.eq(data.Version, 19)
		T.eq(ids(data), "1,2")
		T.eq(data.PlacedMachines[1].C, 1, "a pad naming no golem gets one")
	end)

	T.test("Workers: the Golem Pad model (Home, Prompt, no Output) and the golem (budget, sack fill)", function()
		local model = MachineBuilder.build(PAD)
		local base = model.PrimaryPart
		T.truthy(base, "a base")
		T.truthy(base:FindFirstChild("Home"), "where the golem stands")
		T.truthy(base:FindFirstChild("Prompt"), "the console's prompt")
		T.eq(base:FindFirstChild("Output"), nil)
		T.eq(base:FindFirstChild("Intake"), nil)
		local parts = 0
		for _, d in model:GetDescendants() do
			if d:IsA("BasePart") then
				parts += 1
				T.truthy(d.Anchored, d.Name .. " anchored")
			end
		end
		T.le(parts, WorkerBuilder.PadMaxParts, "pad parts")
		local half = 2 * 4 / 2
		for _, d in model:GetDescendants() do
			if d:IsA("BasePart") then
				local p = d.CFrame.Position
				T.truthy(math.abs(p.X) <= half and math.abs(p.Z) <= half, d.Name .. " inside its 2 x 2 cells")
			end
		end

		local golem = WorkerBuilder.golem(0)
		local count, eyes, ores, visible = 0, 0, 0, 0
		for _, d in golem:GetDescendants() do
			if d:IsA("BasePart") then
				count += 1
				T.truthy(type(d:GetAttribute("Group")) == "string", d.Name .. " has a group")
				T.falsy(d.CanCollide, d.Name .. " doesn't collide")
				if d.Name == "Eye" then
					eyes += 1
					T.eq(d.Material, (require("@lune/roblox") :: any).Enum.Material.Neon, "glowing eyes")
				end
				if d:GetAttribute("FillAt") ~= nil then
					ores += 1
					if d.Transparency == 0 then
						visible += 1
					end
				end
			end
		end
		T.le(count, WorkerBuilder.MaxParts, "golem parts")
		T.eq(eyes, 2)
		T.eq(visible, 0, "an empty sack shows no ore")
		local function shown(fill: number): number
			WorkerBuilder.setFill(golem, fill)
			local n = 0
			for _, d in golem:GetDescendants() do
				if d:IsA("BasePart") and d:GetAttribute("FillAt") ~= nil and d.Transparency == 0 then
					n += 1
				end
			end
			return n
		end
		T.truthy(shown(0.3) > 0, "some ore")
		T.truthy(shown(0.6) > shown(0.3), "more ore at half")
		T.eq(shown(1), ores, "a full sack shows it all")
		T.eq(golem:GetAttribute("Fill"), 1)
		T.eq(golem.PrimaryPart.Name, "Root")
		T.truthy(golem.PrimaryPart.CFrame.Position.Magnitude < 1e-6, "the pivot is between its feet")
	end)

	local function fakePlayer(): any
		local p: any = { UserId = 777, Name = "Builder", attrs = {} }
		p.GetAttribute = function(_, key: string)
			return p.attrs[key]
		end
		p.SetAttribute = function(_, key: string, value: any)
			p.attrs[key] = value
		end
		return p
	end

	local function withFakes(data: { [string]: any }, fn: (any, { changed: number }) -> ())
		local player = fakePlayer()
		local counter = { changed = 0 }
		local saved = {}
		local function patch(t: any, key: string, value: any)
			table.insert(saved, { t, key, rawget(t, key) })
			rawset(t, key, value)
		end
		patch(DataService, "get", function(p)
			return if p == player then data else nil
		end)
		patch(DataService, "changed", function()
			counter.changed += 1
		end)
		patch(Net, "fire", function() end)
		local ok, err = pcall(fn, player, counter)
		for i = #saved, 1, -1 do
			rawset(saved[i][1], saved[i][2], saved[i][3])
		end
		if not ok then
			error(err, 0)
		end
	end

	T.test("Workers: buying golems in the shop: the record of its kind comes with the pad, no more than the golem slots", function()
		local data = fresh()
		local stone = EconomyConfig.TechShop.ById[PAD]
		local royal = EconomyConfig.TechShop.ById.GolemPadRoyal
		withFakes(data, function(player)
			local coins = data.Coins
			for i = 1, 3 do
				local ok, reason = ShopService.buy(player, stone, 1, nil)
				T.truthy(ok, `golem {i}: {reason}`)
			end
			T.truthy(ShopService.buy(player, royal, 1, nil), "a Royal golem")
			T.eq(ids(data), "1,2,3,4", "a record per golem bought")
			T.eq(data.MachineInventory[PAD], 3)
			T.eq(data.MachineInventory.GolemPadRoyal, 1)
			T.eq(WorkerLogic.find(data, 4).Kind, "Royal")
			T.eq(coins - data.Coins, 3 * 250e3 + 2.5e9, "each kind its own price")
			local ok, reason = ShopService.buy(player, stone, 1, nil)
			T.eq(ok, false)
			T.eq(reason, "NoGolemSlots", "the fifth needs the pass")
			T.eq(data.MachineInventory[PAD], 3, "nothing bought")
			player.attrs["Perk_" .. WorkerConfig.PassPerk] = true
			T.truthy(ShopService.buy(player, stone, 1, nil), "the pass's fifth")
			T.truthy(ShopService.buy(player, EconomyConfig.TechShop.ById.GolemPadLava, 1, nil), "and sixth")
			local _, full = ShopService.buy(player, stone, 1, nil)
			T.eq(full, "NoGolemSlots", "no seventh")
			T.eq(#data.Workers.List, 6)
			local _, many = ShopService.buy(player, stone, 3, nil)
			T.eq(many, "BadCount")
		end)
	end)

	T.test("Workers: a pad given without its golem's record (a dev kit) gets one when it spawns", function()
		local Instance = (require("@lune/roblox") :: any).Instance
		local data = fresh()
		data.MachineInventory[PAD] = 1 -- no reconcile: no record yet
		local entry = Placement.commitPlace(data, PAD, 0, 0, 0, Placement.limits(0, false, 4))
		withFakes(data, function(player)
			local machine: any = { Model = Instance.new("Model"), Id = PAD, Owner = player, Entry = entry, Removed = false, PlotId = 1 }
			WorkerService._test.spawned(machine)
			T.eq(#data.Workers.List, 1, "the record made")
			T.eq(entry.C, 1, "and linked")
			T.eq(machine.Model:GetAttribute("WorkerId"), 1)
		end)
	end)

	T.test("Workers: WorkerService links a spawned pad to its golem and paints its attributes", function()
		local Instance = (require("@lune/roblox") :: any).Instance
		local data = fresh()
		data.MachineInventory[PAD] = 1
		WorkerLogic.reconcile(data)
		local entry = Placement.commitPlace(data, PAD, 0, 0, 0, Placement.limits(0, false, 4))
		withFakes(data, function(player, counter)
			local model = Instance.new("Model")
			local machine: any = { Model = model, Id = PAD, Owner = player, Entry = entry, Removed = false, PlotId = 1 }
			local record = data.Workers.List[1]
			record.Load["Raw|Coal||"] = 5
			WorkerService._test.spawned(machine)
			T.eq(entry.C, 1, "the pad names its golem")
			T.truthy(counter.changed > 0, "the link is saved")
			T.eq(model:GetAttribute("WorkerId"), 1)
			T.eq(model:GetAttribute("State"), "Idle")
			T.eq(model:GetAttribute("Sack"), 25)
			T.eq(model:GetAttribute("Fill"), 5 / 25)
			T.eq(model:GetAttribute("OwnerUserId"), 777)
			T.truthy(model:HasTag(WorkerService.Tag), "tagged for the clients")
			-- the State snapshot
			local snapshot = {}
			WorkerService._test.provide(player, data, snapshot)
			T.eq(snapshot.Workers.Owned, 1)
			T.eq(snapshot.Workers.Slots, 4)
			T.eq(snapshot.Workers.List[1].Placed, true)
			T.eq(snapshot.Workers.List[1].Load, 5)
			-- packed up: the golem stays in the save, without a pad
			Placement.commitPickup(data, entry)
			WorkerService._test.removed(machine, "Pickup")
			T.eq(WorkerService._test.padsOf[player], nil)
			local after = {}
			WorkerService._test.provide(player, data, after)
			T.eq(after.Workers.List[1].Placed, false)
			T.eq(after.Workers.List[1].Load, 5, "its ore stays with it")
			T.eq(WorkerLogic.owned(data), 1)
		end)
	end)
end
