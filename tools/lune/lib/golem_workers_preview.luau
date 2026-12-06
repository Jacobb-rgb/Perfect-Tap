--[[
	Golem Workers (scene "golem_workers", shots in tools/preview/golem_workers_shots.json):
	three Golem Pads side by side on a plot, each with its golem as the clients build it
	(WorkerBuilder.golem on the pad's Home), the sacks empty / half / full.
]]

local roblox = require("@lune/roblox") :: any

local Preview = {}

local V3 = roblox.Vector3
local C3 = roblox.Color3

function Preview.build(Loader: any, parent: any)
	local CF = Loader.CFrame
	local Geo = Loader.requirePath("ReplicatedStorage.Shared.Builders.Geo")
	local MachineBuilder = Loader.requirePath("ReplicatedStorage.Shared.Builders.MachineBuilder")
	local WorkerBuilder = Loader.requirePath("ReplicatedStorage.Shared.Builders.WorkerBuilder")
	local root = roblox.Instance.new("Model")
	root.Name = "GolemWorkers"
	root.Parent = parent
	Geo.block(root, CF.new(0, -1.06, 6), V3.new(140, 2, 90), C3.fromRGB(130, 186, 82))
	Geo.block(root, CF.new(0, -0.55, 3), V3.new(44, 1.1, 22), C3.fromRGB(96, 100, 112))
	local gap = 12
	for i, fill in { 0, 0.55, 1 } do
		local x = (2 - i) * gap -- the empty one on the left of a camera looking +Z
		local pad = MachineBuilder.build("GolemPad")
		local at = CF.new(x, 0, 0)
		pad:PivotTo(at)
		pad.Parent = root
		local home = pad.PrimaryPart:FindFirstChild("Home")
		local golem = WorkerBuilder.golem(fill)
		golem:PivotTo(at * home.CFrame)
		golem.Parent = root
	end
end

-- Scene "auto_miner": two Auto Miner -> Ore Cleaner pairs on a plot pad (as build mode places
-- them: Grid cells), an ore half way down the first chute.
function Preview.buildMiners(Loader: any, parent: any)
	local CF = Loader.CFrame
	local Geo = Loader.requirePath("ReplicatedStorage.Shared.Builders.Geo")
	local Grid = Loader.requirePath("ReplicatedStorage.Shared.Machines.Grid")
	local MachineBuilder = Loader.requirePath("ReplicatedStorage.Shared.Builders.MachineBuilder")
	local root = roblox.Instance.new("Model")
	root.Name = "AutoMiners"
	root.Parent = parent
	Geo.block(root, CF.new(0, -1.06, 0), V3.new(160, 2, 160), C3.fromRGB(130, 186, 82))
	Geo.block(root, CF.new(0, -0.15, 0), V3.new(64, 0.3, 64), C3.fromRGB(150, 156, 170))
	for i, x in { 3, 8 } do
		local miner = MachineBuilder.build("AutoMiner")
		miner:PivotTo(Grid.localCFrame("AutoMiner", x, 9, 0))
		miner.Parent = root
		local ox, oz = Grid.outputCell("AutoMiner", x, 9, 0)
		local cleaner = MachineBuilder.build("AutoCleaner")
		cleaner:PivotTo(Grid.localCFrame("AutoCleaner", ox - 1, oz - 1, 0))
		cleaner.Parent = root
		if i == 1 then
			local top = miner.PrimaryPart:FindFirstChild("ChuteTop")
			local out = miner.PrimaryPart:FindFirstChild("Output")
			local a = miner:GetPivot() * top.CFrame
			local b = miner:GetPivot() * out.CFrame
			Geo.block(root, CF.new(a.Position:Lerp(b.Position, 0.5)) * CF.Angles(0.5, 0.8, 0.2), V3.new(0.75, 0.6, 0.7), C3.fromRGB(190, 98, 54))
		end
	end
end

-- Scene "golem_rarities": the four golem rarities on their pads (a proposal, 2026-12-06), each with a sign.
function Preview.buildRarities(Loader: any, parent: any)
	local CF = Loader.CFrame
	local Geo = Loader.requirePath("ReplicatedStorage.Shared.Builders.Geo")
	local MachineBuilder = Loader.requirePath("ReplicatedStorage.Shared.Builders.MachineBuilder")
	local WorkerBuilder = Loader.requirePath("ReplicatedStorage.Shared.Builders.WorkerBuilder")
	local root = roblox.Instance.new("Model")
	root.Name = "GolemRarities"
	root.Parent = parent
	Geo.block(root, CF.new(0, -1.06, 6), V3.new(160, 2, 90), C3.fromRGB(130, 186, 82))
	Geo.block(root, CF.new(0, -0.55, 3), V3.new(58, 1.1, 22), C3.fromRGB(96, 100, 112))
	local looks = { { "Stone", "1 KAMENNY" }, { "Lava", "2 LAVOVY" }, { "Crystal", "3 KRYSTALOVY" }, { "Royal", "4 KRALOVSKY" } }
	for i, look in looks do
		local x = (2.5 - i) * 12.5
		local pad = MachineBuilder.build("GolemPad")
		local at = CF.new(x, 0, 0)
		pad:PivotTo(at)
		pad.Parent = root
		local golem = WorkerBuilder.golem(0.6)
		WorkerBuilder.restyle(golem, look[1])
		golem:PivotTo(at * pad.PrimaryPart:FindFirstChild("Home").CFrame)
		golem.Parent = root
		-- the sign in front of its pad
		local board = roblox.Instance.new("Part")
		board.Anchored = true
		board.Size = V3.new(8, 1.3, 0.2)
		board.CFrame = CF.new(x, 0.9, -6.2)
		board.Color = C3.fromRGB(44, 46, 58)
		board.Material = roblox.Enum.Material.SmoothPlastic
		board.Parent = root
		local gui = roblox.Instance.new("SurfaceGui")
		gui.Face = roblox.Enum.NormalId.Front
		gui.SizingMode = roblox.Enum.SurfaceGuiSizingMode.PixelsPerStud
		gui.PixelsPerStud = 50
		gui.Parent = board
		local label = roblox.Instance.new("TextLabel")
		label.Size = roblox.UDim2.fromScale(0.94, 0.8)
		label.Position = roblox.UDim2.fromScale(0.03, 0.1)
		label.BackgroundTransparency = 1
		label.Text = look[2]
		label.TextScaled = true
		label.TextColor3 = C3.fromRGB(255, 196, 72)
		label.FontFace = roblox.Font.fromEnum(roblox.Enum.Font.LuckiestGuy)
		label.Parent = gui
	end
end

return Preview
