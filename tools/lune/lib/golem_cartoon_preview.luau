--[[
	The golems' CARTOON 3D look (owner 2026-11-29: the shop stickers' drawn
	style in the game, GolemBuilder.toon) next to the classic textured look:
	golems in a row on a plaza slate floor, in the town's daylight, with the
	client's outline (GolemBuilder.outline: a Highlight over their folder; the
	viewer draws it) when cartoon.

	  lune run tools/lune/export_scene.luau golem_cartoon [kinds... | all]
	  lune run tools/lune/export_scene.luau golem_classic [kinds... | all]
	  SHOTS_EXTRA=tools/preview/golem_cartoon_shots.json node tools/preview/render.mjs golem_cartoon cartoon_trio
	The golems stand in rows of Columns, Gap apart (golem i: column (i - 1) % Columns, row
	(i - 1) // Columns, x = (column - (Columns - 1) / 2) * Gap, z = row * Gap * 1.4; fewer than a
	row are centred), facing -Z (the camera's side), feet on y = 0. "all": every GolemConfig golem
	(tools/preview/golem_cartoon_all_shots.json: one close-up each).
]]

local Preview = {}

Preview.Gap = 7
Preview.Columns = 8
Preview.Default = { "PebbleGolem", "SilverSquire", "DragonKing" }

function Preview.build(Loader: any, workspace: any, toon: boolean, kinds: { string }?)
	local roblox = require("@lune/roblox") :: any
	local CFrame, Vector3, Color3 = roblox.CFrame, roblox.Vector3, roblox.Color3
	local GolemBuilder = Loader.requirePath("ReplicatedStorage.Shared.Builders.GolemBuilder")
	local list = if kinds and #kinds > 0 then kinds else Preview.Default
	if list[1] == "all" then
		list = {}
		for _, golem in Loader.requirePath("ReplicatedStorage.Shared.Config.GolemConfig").List do
			table.insert(list, golem.Id)
		end
	end
	-- the plaza's slate floor (tiles with seams), a low wall behind
	local floor = roblox.Instance.new("Part")
	floor.Name = "Floor"
	floor.Anchored = true
	floor.Size = Vector3.new(160, 1, 160)
	floor.CFrame = CFrame.new(0, -0.5, 0)
	floor.Color = Color3.fromRGB(88, 96, 116)
	floor.Material = roblox.Enum.Material.Slate
	floor.Parent = workspace
	for i = -6, 6 do
		for _, along in { true, false } do
			local seam = roblox.Instance.new("Part")
			seam.Name = "Seam"
			seam.Anchored = true
			seam.Size = if along then Vector3.new(0.12, 0.02, 60) else Vector3.new(60, 0.02, 0.12)
			seam.CFrame = if along then CFrame.new(i * 4 + 2, 0.005, 0) else CFrame.new(0, 0.005, i * 4 + 2)
			seam.Color = Color3.fromRGB(64, 70, 88)
			seam.Parent = workspace
		end
	end
	local folder = roblox.Instance.new("Folder")
	folder.Name = "GolemFollowers"
	folder.Parent = workspace
	local columns = math.min(Preview.Columns, #list)
	for i, kind in list do
		local column, row = (i - 1) % columns, (i - 1) // columns
		local x = (column - (columns - 1) / 2) * Preview.Gap
		-- (front = the CFrame's LookVector: face -Z, toward the camera)
		local feet = CFrame.new(x, 0, row * Preview.Gap * 1.4)
		local model = GolemBuilder.build(kind, feet, { Toon = toon })
		model.Name = kind
		model.Parent = folder
	end
	if toon then
		GolemBuilder.outline(folder)
	end
end

return Preview
