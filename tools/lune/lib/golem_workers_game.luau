--[[
	Golem Workers in the game (scene "golem_workers_game", shots in
	tools/preview/golem_workers_shots.json): the world, three Golem Pads on
	plot 4 with their golems (home, waiting with a full sack), golems on
	their way (WorkerRoutes, the Walk pose), one drilling its deposit in the
	quarry (the Mine pose, WorkerBuilder.deposit), and the window over the
	game (WorkerView, from a State snapshot): ui_golem_window (PC) and
	ui_golem_window_phone (667 x 375 pt).
]]

local roblox = require("@lune/roblox") :: any
local UiExport = require("./uiexport")

local Preview = {}

local function posed(Loader: any, parent: any, root: any, pose: string, t: number, fill: number, look: string?)
	local WorkerBuilder = Loader.requirePath("ReplicatedStorage.Shared.Builders.WorkerBuilder")
	local WorkerPose = Loader.requirePath("ReplicatedStorage.Shared.Workers.WorkerPose")
	local golem = WorkerBuilder.golem(fill)
	if look then
		WorkerBuilder.restyle(golem, look)
	end
	local rig = WorkerPose.rig(golem)
	local frames = WorkerPose.frames(rig, root, pose, t)
	for i, part in rig.Parts do
		part.CFrame = frames[i]
	end
	golem.Parent = parent
	return golem
end

function Preview.buildWorld(Loader: any, parent: any)
	local CF = Loader.CFrame
	local WorldLayout = Loader.requirePath("ReplicatedStorage.Shared.Config.WorldLayout")
	local Grid = Loader.requirePath("ReplicatedStorage.Shared.Machines.Grid")
	local MachineBuilder = Loader.requirePath("ReplicatedStorage.Shared.Builders.MachineBuilder")
	local WorkerBuilder = Loader.requirePath("ReplicatedStorage.Shared.Builders.WorkerBuilder")
	local WorkerRoutes = Loader.requirePath("ReplicatedStorage.Shared.Workers.WorkerRoutes")
	local root = roblox.Instance.new("Model")
	root.Name = "GolemWorkersGame"
	root.Parent = parent
	local plot = WorldLayout.Plots[4]
	local plotCF = WorldLayout.plotCFrame(plot)
	local homes = {}
	-- four pads, one of each kind (owner 2026-12-06): Stone, Lava, Crystal, Royal
	local kinds = { { "GolemPad", nil }, { "GolemPadLava", "Lava" }, { "GolemPadCrystal", "Crystal" }, { "GolemPadRoyal", "Royal" } }
	for i, cell in { { 2, 2 }, { 5, 2 }, { 8, 2 }, { 11, 2 } } do
		local kind = kinds[i]
		local pad = MachineBuilder.build(kind[1])
		local at = plotCF * Grid.localCFrame(kind[1], cell[1], cell[2], 0)
		pad:PivotTo(at)
		pad.Parent = root
		local home = at * pad.PrimaryPart:FindFirstChild("Home").CFrame
		homes[i] = home
		if i == 1 then
			posed(Loader, root, home, "Idle", 0.3, 0, kind[2])
		elseif i == 2 then
			posed(Loader, root, home, "Wait", 1.1, 1, kind[2])
		end
	end
	-- the third pad's golem is out: two on the way (one going, one coming home full), one drilling
	local route = WorkerRoutes.route(homes[3].Position, "Quarry", 3)
	local p, facing = WorkerRoutes.at(route, 0.18)
	posed(Loader, root, CF.lookAt(p, p + facing), "Walk", 0.2, 0.1, "Crystal")
	local q, back = WorkerRoutes.at(route, 0.62)
	posed(Loader, root, CF.lookAt(q, q - back), "Walk", 0.55, 1, "Royal")
	local rockAt, stand = WorkerRoutes.deposit("Quarry", 3)
	local rock = WorkerBuilder.deposit()
	rock:PivotTo(CF.new(rockAt))
	WorkerBuilder.setDeposit(rock, 0.8)
	rock.Parent = root
	posed(Loader, root, stand, "Mine", 0.6, 0.5, "Crystal")
	-- a second golem at the next spot, mid-slam
	local rock2At, stand2 = WorkerRoutes.deposit("Quarry", 4)
	local rock2 = WorkerBuilder.deposit()
	rock2:PivotTo(CF.new(rock2At) * CF.Angles(0, 1.2, 0))
	rock2.Parent = root
	posed(Loader, root, stand2, "Mine", 0.84, 0.2, "Royal")
end

function Preview.build(Loader: any): { [string]: any }
	local C3 = roblox.Color3
	local Format = Loader.requirePath("ReplicatedStorage.Shared.Util.Format")
	local HudView = Loader.requirePath("StarterPlayer.StarterPlayerScripts.Client.UI.HudView")
	local WorkerView = Loader.requirePath("StarterPlayer.StarterPlayerScripts.Client.UI.WorkerView")
	local mines = {
		{ Id = "Quarry", Name = "Greystone Quarry", Index = 1, Open = true, MinBlaster = 1 },
		{ Id = "EmberCaves", Name = "Ember Caves", Index = 2, Open = true, MinBlaster = 3 },
		{ Id = "DeepHollow", Name = "Deep Hollow", Index = 3, Open = true, MinBlaster = 5 },
		{ Id = "SunkenPalace", Name = "Sunken Palace", Index = 4, Open = false, MinBlaster = 7, NeedsTicket = true },
		{ Id = "StormglassRift", Name = "Stormglass Rift", Index = 5, Open = false, MinBlaster = 8 },
		{ Id = "HeartstoneCore", Name = "Heartstone Core", Index = 6, Open = false, MinBlaster = 9 },
	}
	local golem = { Id = 2, Kind = "Lava", State = "Mining", Capacity = 50, Load = 24, Sack = 2, Floor = "EmberCaves", Placed = true, Since = 0, Until = 0 }
	local data = WorkerView.data(golem, mines, 4, 3, 2.4e6, 60)

	local function hud(uiScale: number): any
		local refs = HudView.build()
		refs.Gui.Scale.Scale = uiScale
		refs.Coins.Text = Format.money(2.4e6)
		refs.Income.Text = Format.perSecond(1800)
		refs.Income.TextColor3 = C3.fromRGB(110, 214, 92)
		HudView.setBackpack(refs, 12, 50)
		refs.Toasts:ClearAllChildren()
		return refs
	end
	local function window(uiScale: number): any
		local refs = WorkerView.build()
		refs.Gui.Scale.Scale = uiScale
		refs.Gui.Enabled = true
		WorkerView.fill(refs, data)
		return refs
	end
	local exports = {}
	local scale = 1.25
	exports.ui_golem_window = UiExport.export({ hud(scale).Gui, window(scale).Gui })
	local phone = 0.62 * 900 / 375
	exports.ui_golem_window_phone = UiExport.export({ hud(phone).Gui, window(phone).Gui })
	return exports
end

return Preview
