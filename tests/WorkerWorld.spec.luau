-- Golem Workers in the world (phases 3-4): the mines' anchors match the owner's dioramas,
-- a route from every plot to every mine (the ride only for floors 4-6, a pace that looks
-- like walking), deposit spots apart, the poses, the deposit rock, and the window's data
-- and frames (WorkerView).
return function(T, Loader)
	local roblox = require("@lune/roblox") :: any
	local Vector3 = roblox.Vector3
	local CFrame = Loader.CFrame
	local WorkerConfig = Loader.requirePath("ReplicatedStorage.Shared.Config.WorkerConfig")
	local WorkerRoutes = Loader.requirePath("ReplicatedStorage.Shared.Workers.WorkerRoutes")
	local WorkerPose = Loader.requirePath("ReplicatedStorage.Shared.Workers.WorkerPose")
	local WorkerBuilder = Loader.requirePath("ReplicatedStorage.Shared.Builders.WorkerBuilder")
	local MineFloors = Loader.requirePath("ReplicatedStorage.Shared.Config.MineFloors")
	local WorldLayout = Loader.requirePath("ReplicatedStorage.Shared.Config.WorldLayout")
	local DioramaData = Loader.requirePath("ServerScriptService.Server.World.Mine.DioramaData")
	local WorkerView = Loader.requirePath("StarterPlayer.StarterPlayerScripts.Client.UI.WorkerView")

	T.test("WorkerWorld: every mine is a real floor; its anchors are the diorama's; the ride for floors 4-6 only", function()
		T.eq(#WorkerConfig.Mines, #MineFloors.List, "a mine per floor")
		for _, mine in WorkerConfig.Mines do
			local floor = MineFloors.ById[mine.Id]
			T.truthy(floor, mine.Id .. " is a floor")
			T.eq(mine.Ride, floor.ViaElevator == true, mine.Id .. ": rides the elevator exactly when players must")
			local diorama = DioramaData[mine.Id]
			T.truthy(diorama, mine.Id .. " has a diorama")
			for _, name in { "Entrance", "Gate", "Elevator" } do
				local a, b = (mine :: any)[name], diorama.Anchors[name]
				T.truthy(b and (a - b).Magnitude < 0.05, `{mine.Id} {name} matches the diorama`)
			end
			T.truthy(mine.WalkSeconds >= 20 and mine.WalkSeconds <= 90, mine.Id .. " walk time")
		end
	end)

	T.test("WorkerWorld: a route from every plot to every mine, paced like walking", function()
		for _, plot in WorldLayout.Plots do
			local home = WorldLayout.plotCFrame(plot) * CFrame.new(0, 0.8, 10)
			for _, mine in WorkerConfig.Mines do
				local route = WorkerRoutes.route(home.Position, mine.Id, 3)
				T.truthy((route.Points[1] - home.Position).Magnitude < 1e-6, "starts on the pad")
				local _, stand = WorkerRoutes.deposit(mine.Id, 3)
				T.truthy((route.Points[#route.Points] - stand.Position).Magnitude < 1e-6, "ends at the deposit")
				local rides, walked = 0, 0
				for i, length in route.Lengths do
					if route.Ride[i] then
						rides += 1
					else
						walked += length
					end
				end
				T.eq(rides, if mine.Ride then 1 else 0, `{mine.Id}: rides`)
				local pace = walked / mine.WalkSeconds
				T.truthy(pace >= 3 and pace <= 22, `plot {plot.Id} -> {mine.Id}: {math.floor(pace)} studs/s`)
				local p0 = WorkerRoutes.at(route, 0)
				local p1 = WorkerRoutes.at(route, 1)
				T.truthy((p0 - home.Position).Magnitude < 1e-6)
				T.truthy((p1 - stand.Position).Magnitude < 1e-6)
				local _, _, hiddenMid = WorkerRoutes.at(route, 0.5)
				T.eq(type(hiddenMid), "boolean")
			end
		end
	end)

	T.test("WorkerWorld: deposit spots are apart, round the centre past the Gate", function()
		for _, mine in WorkerConfig.Mines do
			local centre = WorkerRoutes.depositCentre(mine.Id)
			local seen = {}
			for spot = 1, WorkerConfig.DepositSpots do
				local rock, stand = WorkerRoutes.deposit(mine.Id, spot)
				local flat = Vector3.new(rock.X - centre.X, 0, rock.Z - centre.Z).Magnitude
				T.truthy(flat >= WorkerConfig.DepositRadius - 0.01 and flat <= WorkerConfig.DepositRadius + 4.01, "on its ring")
				for _, other in seen do
					T.truthy((other - rock).Magnitude > 3, "rocks apart")
				end
				table.insert(seen, rock)
				T.truthy((stand.Position - rock).Magnitude > 3, "the golem stands back from it")
			end
			T.eq(WorkerRoutes.deposit(mine.Id, 1), WorkerRoutes.deposit(mine.Id, 1 + WorkerConfig.DepositSpots))
		end
	end)

	T.test("WorkerWorld: poses move the right limbs; the slam hits at MineImpact", function()
		local golem = WorkerBuilder.golem(0)
		local rig = WorkerPose.rig(golem)
		T.truthy(#rig.Parts > 30)
		local root = CFrame.new(10, 0, 5)
		local rest = WorkerPose.frames(rig, root, "Idle", 0)
		T.eq(#rest, #rig.Parts)
		local a = WorkerPose.frames(rig, root, "Walk", 0.1)
		local b = WorkerPose.frames(rig, root, "Walk", 0.4)
		local legMoved, armMoved = false, false
		for i, group in rig.Groups do
			local moved = (a[i].Position - b[i].Position).Magnitude > 0.05
			if group == "LegL" and moved then
				legMoved = true
			elseif group == "ArmR" and moved then
				armMoved = true
			end
		end
		T.truthy(legMoved and armMoved, "walking swings legs and arms")
		T.truthy(WorkerPose.mineArm(0.5) > 2, "fists up over the head")
		T.truthy(math.abs(WorkerPose.mineArm(WorkerPose.MineImpact) - 0.55) < 1e-6, "down on the rock at impact")
		-- the golem stays on its root (no part flies off)
		for _, pose in { "Idle", "Walk", "Mine", "Wait" } do
			for _, cf in WorkerPose.frames(rig, root, pose, 0.7) do
				T.truthy((cf.Position - root.Position).Magnitude < 12, pose .. " keeps the parts together")
			end
		end
		local rock = WorkerBuilder.deposit()
		local parts = 0
		for _, d in rock:GetDescendants() do
			if d:IsA("BasePart") then
				parts += 1
			end
		end
		T.le(parts, WorkerBuilder.DepositMaxParts, "deposit parts")
		WorkerBuilder.setDeposit(rock, 1)
	end)

	local mines = {
		{ Id = "Quarry", Name = "Greystone Quarry", Index = 1, Open = true, MinBlaster = 1 },
		{ Id = "EmberCaves", Name = "Ember Caves", Index = 2, Open = false, MinBlaster = 3 },
		{ Id = "SunkenPalace", Name = "Sunken Palace", Index = 4, Open = false, MinBlaster = 7, NeedsTicket = true },
	}

	T.test("WorkerView: what the window shows in every state", function()
		local idle = WorkerView.data({ Id = 2, State = "Idle", Capacity = 25, Load = 0, Sack = 1, Floor = "", Placed = true }, mines, 4, 3, 1e6, 0)
		T.eq(idle.Title, "STONE GOLEM #2", "its kind in the title")
		T.eq(idle.Stats, "5 s an ore · walks 1x")
		T.eq(idle.SellPrice, 125e3)
		T.eq(idle.SellEnabled, true, "home with an empty sack: it can be sold")
		local lava = WorkerView.data({ Id = 3, Kind = "Lava", State = "Idle", Capacity = 25, Load = 0, Sack = 1, Floor = "", Placed = true }, mines, 4, 3, 0, 0)
		T.eq(lava.Title, "LAVA GOLEM #3")
		T.eq(lava.Stats, "4 s an ore · walks 1.25x · +10% luck")
		T.eq(idle.Slots, "Golem Slots: 3 / 4")
		T.eq(idle.Main, "Send")
		T.eq(idle.MainEnabled, false, "no mine chosen")
		T.eq(idle.CollectEnabled, false)
		T.eq(idle.Mines[2].Sub, "Blaster 3", "a locked mine says why")
		T.eq(idle.Mines[3].Sub, "Buy its elevator ride")
		T.eq(idle.UpgradePrice, WorkerConfig.Sacks[2].Price)
		T.eq(idle.UpgradeLevel, 2)
		T.eq(idle.Affordable, true)
		T.eq(idle.PassOffer, true, "4 slots: the +2 SLOTS pass is offered")

		local ready = WorkerView.data({ Id = 2, State = "Idle", Capacity = 25, Load = 0, Sack = 1, Floor = "Quarry", Placed = true }, mines, 4, 3, 10, 0)
		T.eq(ready.MainEnabled, true)
		T.eq(ready.Mines[1].Selected, true)
		T.eq(ready.Affordable, false)

		local walking = WorkerView.data({ Id = 2, State = "ToMine", Capacity = 25, Load = 0, Sack = 1, Floor = "Quarry", Placed = true, Since = 100, Until = 130 }, mines, 4, 3, 0, 115)
		T.eq(walking.Main, "Recall")
		T.truthy(math.abs(walking.Progress - 0.5) < 1e-6, "half way there")
		T.eq(walking.ProgressText, "There in 15s")

		local full = WorkerView.data({ Id = 2, State = "Waiting", Capacity = 25, Load = 25, Sack = 4, Floor = "Quarry", Placed = true }, mines, 4, 3, 0, 0)
		T.eq(full.CollectEnabled, true)
		T.eq(full.SellEnabled, false, "collect first")
		T.eq(full.MainEnabled, false, "a full sack goes nowhere")
		T.eq(full.UpgradePrice, nil, "the biggest sack")
		T.eq(full.UpgradeNext, "MAX")

		local rests = WorkerView.data({ Id = 6, State = "Idle", Capacity = 25, Load = 0, Sack = 1, Floor = "Quarry", Placed = true, Rests = true }, mines, 4, 6, 0, 0)
		T.eq(rests.MainEnabled, false)
		T.eq(rests.Note, WorkerConfig.Reasons.NoSlot)
		T.eq(rests.PassOffer, true, "a resting golem: the pass is the way to wake it")
		local six = WorkerView.data({ Id = 6, State = "Idle", Capacity = 25, Load = 0, Sack = 1, Floor = "Quarry", Placed = true }, mines, 6, 6, 0, 0)
		T.eq(six.PassOffer, false, "6 slots: the pass is owned")

		-- the frames build and fill on any of these
		local refs = WorkerView.build()
		T.eq(#refs.Mines, #WorkerConfig.Mines)
		for _, data in { idle, ready, walking, rests, full } do
			WorkerView.fill(refs, data)
		end
		T.eq(refs.Upgrade.Visible, false, "no UPGRADE at the top")
		T.eq(refs.Mines[#mines + 1].Button.Visible, false, "only the mines the State lists")
	end)
end
