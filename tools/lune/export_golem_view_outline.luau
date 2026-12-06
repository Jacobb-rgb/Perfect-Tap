--[[
	The cartoon golems' 3D pictures with their navy outline (GolemViewOutline:
	a Highlight draws nothing in a ViewportFrame), framed as Pop.show frames a
	golem's picture (the inventory's cards), for the toon page's "lit" mode
	(the ViewportFrame light) with the picture's own camera. One file:
	build/preview/golem_view_outline.json, the form of golem_stickers.json
	(models[name] = { from, parts, names, camera = { eye, target, fov } }):
	  view_<Kind>    the cartoon golem and its outline
	  plain_<Kind>   the cartoon golem alone (no outline), for a comparison

	  lune run tools/lune/export_golem_view_outline.luau [kinds... | all]
	  node <driver> ... golem_toon/toon.html?data=golem_view_outline.json, TOON.render(name, { mode: "lit" })
]]

local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")
local roblox = require("@lune/roblox") :: any

local Loader = require("./lib/loader")
local Export = require("./lib/export")

local root = process.cwd
Loader.init(root)

local GolemBuilder = Loader.requirePath("ReplicatedStorage.Shared.Builders.GolemBuilder")
local GolemViewOutline = Loader.requirePath("ReplicatedStorage.Shared.Builders.GolemViewOutline")
local GolemConfig = Loader.requirePath("ReplicatedStorage.Shared.Config.GolemConfig")
local Vector3, CFrame = roblox.Vector3, roblox.CFrame

-- Pop.show's framing: the parts' box centre, half its diagonal (at least 0.5)
local function bounds(model: any): (any, number)
	local lo = Vector3.new(math.huge, math.huge, math.huge)
	local hi = -lo
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			local h = d.Size / 2
			for _, sx in { -1, 1 } do
				for _, sy in { -1, 1 } do
					for _, sz in { -1, 1 } do
						local at = d.CFrame * Vector3.new(sx * h.X, sy * h.Y, sz * h.Z)
						lo = Vector3.new(math.min(lo.X, at.X), math.min(lo.Y, at.Y), math.min(lo.Z, at.Z))
						hi = Vector3.new(math.max(hi.X, at.X), math.max(hi.Y, at.Y), math.max(hi.Z, at.Z))
					end
				end
			end
		end
	end
	return (lo + hi) * 0.5, math.max(0.5, (hi - lo).Magnitude * 0.5)
end

local function names(model: any): { string }
	local out = {}
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and d.Transparency < 0.99 then
			table.insert(out, d.Name)
		end
	end
	return out
end

local kinds = {}
for i = 1, #process.args do
	table.insert(kinds, process.args[i])
end
if #kinds == 0 or kinds[1] == "all" then
	kinds = {}
	for _, golem in GolemConfig.List do
		table.insert(kinds, golem.Id)
	end
end

local FROM = Vector3.new(-0.3, 0.22, -1) -- PictureModels' golem_ camera direction
local out = { models = {}, order = {}, cell = 256 }
for _, kind in kinds do
	for _, outlined in { true, false } do
		local model = GolemBuilder.build(kind)
		local center, radius = bounds(model)
		local eye = center + FROM.Unit * (radius / math.sin(math.rad(15)) * 0.95)
		local camera = CFrame.lookAt(eye, center)
		if outlined then
			GolemViewOutline.add(model, camera)
		end
		local name = (if outlined then "view_" else "plain_") .. kind
		local scene = Export.collect(model)
		out.models[name] = {
			from = { FROM.X, FROM.Y, FROM.Z },
			parts = scene.parts,
			names = names(model),
			camera = { eye = { eye.X, eye.Y, eye.Z }, target = { center.X, center.Y, center.Z }, fov = 30 },
		}
		table.insert(out.order, name)
	end
end
fs.writeDir(root .. "/build/preview")
fs.writeFile(root .. "/build/preview/golem_view_outline.json", serde.encode("json", out))
print(string.format("-> build/preview/golem_view_outline.json (%d pictures)", #out.order))
