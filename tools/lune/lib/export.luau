--[[
	Converts Roblox instances into a compact JSON scene for the Three.js
	preview renderer (tools/preview). Only for screenshots outside Studio.
]]

local roblox = require("@lune/roblox") :: any

local Export = {}

local SHAPES = { Block = 0, Ball = 1, Cylinder = 2, Wedge = 3 }

local function hex(c): string
	return string.format("%02x%02x%02x", math.floor(c.R * 255 + 0.5), math.floor(c.G * 255 + 0.5), math.floor(c.B * 255 + 0.5))
end

local function round(n: number): number
	return math.floor(n * 1000 + 0.5) / 1000
end

local function cframeList(cf): { number }
	local x, y, z, r00, r01, r02, r10, r11, r12, r20, r21, r22 = cf:GetComponents()
	return {
		round(x),
		round(y),
		round(z),
		round(r00),
		round(r01),
		round(r02),
		round(r10),
		round(r11),
		round(r12),
		round(r20),
		round(r21),
		round(r22),
	}
end

local FACE_INDEX = { Front = 0, Back = 1, Top = 2, Bottom = 3, Left = 4, Right = 5 }

-- SurfaceGui.LightInfluence (0 = full brightness, 1 = lit like the part; 1 when unreadable).
local function lightInfluence(gui: any): number
	local ok, value = pcall(function()
		return gui.LightInfluence
	end)
	return if ok and type(value) == "number" then round(value) else 1
end

-- The studded style (Shared/StudStyle) on a part: { 1 = Roblox's own studs (Plastic
-- surfaces) or 2 = the custom stud material, the faces with studs as bits
-- (Front 1, Back 2, Top 4, Bottom 8, Left 16, Right 32) }, or nil.
local STUD_FACE_BITS = { Front = 1, Back = 2, Top = 4, Bottom = 8, Left = 16, Right = 32 }
local function studInfo(d: any): { number }?
	local record = d:GetAttribute("StudStyle")
	if type(record) ~= "string" then
		return nil
	end
	if string.sub(record, 1, 2) == "V;" then
		return { 2, 63 }
	end
	if d.Material ~= roblox.Enum.Material.Plastic then
		return nil
	end
	local mask = 0
	-- a cylinder shows surfaces on its two flat ends only
	local cylinder = d.ClassName == "Part" and d.Shape == roblox.Enum.PartType.Cylinder
	for face, bit in STUD_FACE_BITS do
		if cylinder and face ~= "Left" and face ~= "Right" then
			continue
		end
		if d[face .. "Surface"] == roblox.Enum.SurfaceType.Studs then
			mask += bit
		end
	end
	return if mask > 0 then { 1, mask } else nil
end

function Export.collect(root: any, scene: any?)
	scene = scene or { parts = {}, lights = {}, emitters = {}, texts = {} }
	-- Highlights (the golems' cartoon outline, GolemBuilder.outline): the viewer draws their
	-- outline round the parts under their Adornee (or parent)
	local highlights = {}
	for _, d in root:GetDescendants() do
		if d.ClassName == "Highlight" and d.Enabled ~= false then
			local adornee = d.Adornee or d.Parent
			if adornee then
				local entry = {
					outline = hex(d.OutlineColor),
					outlineTransparency = round(d.OutlineTransparency),
					fill = hex(d.FillColor),
					fillTransparency = round(d.FillTransparency),
					depthMode = d.DepthMode.Name,
					parts = {},
				}
				table.insert(highlights, { adornee = adornee, entry = entry })
			end
		end
	end
	for _, d in root:GetDescendants() do
		local asset = if d.ClassName == "MeshPart" then d:GetAttribute("Asset") else nil
		if type(asset) == "string" and asset ~= "" then
			-- an uploaded mesh (MeshKit): the viewer loads the processed .glb of that name from
			-- build/preview/meshes and fits it into the part's box
			if d.Transparency < 0.99 then
				local size = d.Size
				-- a tint (the attribute Tint: a SurfaceAppearance.Color the builder set) multiplies the look
				local tint = d:GetAttribute("Tint")
				scene.meshes = scene.meshes or {}
				table.insert(scene.meshes, {
					asset,
					round(size.X),
					round(size.Y),
					round(size.Z),
					-- the processed model's frame (MeshKit.frame: an upload's clone is turned by the
					-- importer's turn, its PivotOffset turns it back)
					cframeList(d.CFrame * d.PivotOffset),
					round(d.Transparency),
					if d.CastShadow then 1 else 0,
					if typeof(tint) == "Color3" then { round(tint.R), round(tint.G), round(tint.B) } else 0,
				})
			end
		elseif d:IsA("BasePart") then
			if d.Transparency < 0.99 then
				local shape = SHAPES.Block
				if d.ClassName == "WedgePart" then
					shape = SHAPES.Wedge
				elseif d.ClassName == "Part" then
					local s = d.Shape
					if s == roblox.Enum.PartType.Ball then
						shape = SHAPES.Ball
					elseif s == roblox.Enum.PartType.Cylinder then
						shape = SHAPES.Cylinder
					end
				end
				local size = d.Size
				-- a Sphere SpecialMesh (no upload): an ellipsoid of the part's size
				local mesh = d:FindFirstChildOfClass("SpecialMesh")
				if mesh and mesh.MeshType == roblox.Enum.MeshType.Sphere then
					shape = SHAPES.Ball
					size = size * mesh.Scale
				end
				local entry = {
					shape,
					round(size.X),
					round(size.Y),
					round(size.Z),
					cframeList(d.CFrame),
					hex(d.Color),
					d.Material.Name,
					round(d.Transparency),
					round(d.Reflectance),
					-- CastShadow (1 / 0): the viewer draws a shadow only where Roblox would
					if d.CastShadow then 1 else 0,
				}
				local studs = studInfo(d)
				if studs then
					entry[11] = studs
				end
				table.insert(scene.parts, entry)
				local partIndex = #scene.parts - 1
				for _, h in highlights do
					if d == h.adornee or d:IsDescendantOf(h.adornee) then
						table.insert(h.entry.parts, partIndex)
					end
				end
				for _, child in d:GetChildren() do
					if child:IsA("SurfaceGui") then
						local label = child:FindFirstChildWhichIsA("TextLabel")
						if label then
							table.insert(scene.texts, {
								partIndex,
								FACE_INDEX[child.Face.Name] or 0,
								label.Text,
								hex(label.TextColor3),
								label.FontFace.Family,
								lightInfluence(child),
							})
						end
					end
				end
			end
		elseif d:IsA("PointLight") and d.Parent and d.Parent:IsA("BasePart") then
			local p = d.Parent.CFrame.Position
			table.insert(scene.lights, { round(p.X), round(p.Y), round(p.Z), hex(d.Color), d.Range, d.Brightness })
		elseif d:IsA("ParticleEmitter") and d.Parent and d.Parent:IsA("BasePart") then
			local p = d.Parent.CFrame.Position
			local kind = "Sparkle"
			local tex = tostring(d.Texture)
			if d.Name:sub(1, 3) == "Gun" then
				kind = d.Name -- small blaster effects (GunFlame / GunSpark)
			elseif tex:find("smoke") then
				kind = "Smoke"
			elseif tex:find("fire") then
				kind = "Fire"
			elseif d.Name:find("Ember") then
				kind = "Embers"
			end
			local color = d.Color.Keypoints[1].Value
			local size = d.Parent.Size
			local entry = { round(p.X), round(p.Y), round(p.Z), kind, hex(color), round(math.max(size.X, size.Z)) }
			if kind:sub(1, 3) == "Gun" then
				-- the emission box: world-axis half extents of the (rotated) part
				local r = d.Parent.CFrame
				local s = size / 2
				local function ext(axis: string): number
					return round(
						math.abs(r.RightVector[axis]) * s.X + math.abs(r.UpVector[axis]) * s.Y + math.abs(r.LookVector[axis]) * s.Z
					)
				end
				entry[7] = { ext("X"), ext("Y"), ext("Z") }
			end
			table.insert(scene.emitters, entry)
		elseif d:IsA("Decal") and d.Parent and d.Parent:IsA("BasePart") and d.Face == roblox.Enum.NormalId.Front then
			-- a picture on a part's Front face (no upload in previews: its attribute PreviewImage
			-- names the local file under build/preview, e.g. "/scenes/textures/x.png"):
			-- { centre, the image's right half-edge, its up half-edge, url }; image right = -X
			local file = d:GetAttribute("PreviewImage")
			if type(file) == "string" and file ~= "" then
				local cf, size = d.Parent.CFrame, d.Parent.Size
				local c = cf * roblox.Vector3.new(0, 0, -size.Z / 2)
				local r = cf.RightVector * (-size.X / 2)
				local u = cf.UpVector * (size.Y / 2)
				scene.decals = scene.decals or {}
				table.insert(scene.decals, {
					round(c.X),
					round(c.Y),
					round(c.Z),
					round(r.X),
					round(r.Y),
					round(r.Z),
					round(u.X),
					round(u.Y),
					round(u.Z),
					file,
				})
			end
		end
	end
	if #highlights > 0 then
		scene.highlights = scene.highlights or {}
		for _, h in highlights do
			if #h.entry.parts > 0 then
				table.insert(scene.highlights, h.entry)
			end
		end
	end
	return scene
end

return Export
