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

return Preview
