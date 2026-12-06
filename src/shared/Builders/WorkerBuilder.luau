--[[
	WorkerBuilder: the Golem Worker and its Golem Pad (WorkerConfig, owner's
	concept image 2026-11-29): a big, friendly, low-poly golem of grey stone
	blocks with moss on its shoulders, head and legs, green glowing eyes and
	green crack lines, a sack on its back that fills with ore; the pad a
	mossy stone slab with a glowing rune ring and a small stone console.
	Built from plain parts (no meshes), anchored, no lights.

	golem() builds at the local origin: feet on y = 0, facing -Z (the pad's
	front). Every part has the attribute Group ("Body" | "Head" | "ArmL" |
	"ArmR" | "LegL" | "LegR" | "Sack") so the client can pose it later, and
	the sack's ore pieces carry FillAt (0..1): setFill(model, fill) shows the
	pieces whose FillAt <= fill (empty / some ore / heaped full).
	pad() builds the 2 x 2 cell pad at the local origin (MachineBuilder adds
	it to the plot like any machine): PrimaryPart "Base", a "Home"
	attachment where the golem stands, a "Prompt" attachment at the console.
]]

local GameConfig = require(script.Parent.Parent.Config.GameConfig)

local WorkerBuilder = {}

WorkerBuilder.MaxParts = 70 -- golem() budget (phones: up to 8 players x 6 golems, hidden far away)
WorkerBuilder.PadMaxParts = 24
WorkerBuilder.Height = 7.6 -- studs, feet to the moss on its head
WorkerBuilder.SkipTag = "NoStuds" -- StudStyleConfig.SkipTag: no Roblox studs on the stone

local rgb = Color3.fromRGB
WorkerBuilder.Colors = {
	Stone = rgb(132, 134, 140),
	StoneDark = rgb(108, 110, 118),
	StoneLight = rgb(156, 158, 164),
	Moss = rgb(104, 170, 52),
	MossLight = rgb(140, 200, 70),
	Glow = rgb(150, 255, 90),
	Sack = rgb(118, 86, 56),
	SackDark = rgb(88, 62, 40),
	Rune = rgb(120, 240, 90),
}
local C = WorkerBuilder.Colors

-- ore pieces in the sack: { offset from the sack top, size, colour, FillAt }
local ORES: { { any } } = {
	{ Vector3.new(-0.5, 0.05, 0.1), 0.6, rgb(222, 150, 60), 0.01 },
	{ Vector3.new(0.45, 0.0, -0.15), 0.55, rgb(96, 196, 214), 0.01 },
	{ Vector3.new(0.0, 0.2, 0.25), 0.62, rgb(196, 96, 70), 0.5 },
	{ Vector3.new(-0.15, 0.25, -0.3), 0.5, rgb(236, 206, 90), 0.5 },
	{ Vector3.new(0.55, 0.45, 0.2), 0.58, rgb(170, 110, 230), 0.99 },
	{ Vector3.new(-0.55, 0.5, -0.05), 0.6, rgb(90, 214, 130), 0.99 },
	{ Vector3.new(0.05, 0.75, 0.0), 0.66, rgb(240, 180, 70), 0.99 },
}

local function part(
	parent: Instance,
	name: string,
	size: Vector3,
	cf: CFrame,
	color: Color3,
	material: Enum.Material,
	group: string?
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.CastShadow = size.X * size.Y * size.Z > 1
	if group then
		p:SetAttribute("Group", group)
	end
	p.Parent = parent
	return p
end

local function stone(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, group: string): Part
	return part(parent, name, size, cf, color, Enum.Material.Slate, group)
end

local function moss(parent: Instance, name: string, size: Vector3, cf: CFrame, group: string, light: boolean?): Part
	local p = part(parent, name, size, cf, if light then C.MossLight else C.Moss, Enum.Material.Grass, group)
	p.CastShadow = false
	return p
end

local function glow(parent: Instance, name: string, size: Vector3, cf: CFrame, group: string): Part
	local p = part(parent, name, size, cf, C.Glow, Enum.Material.Neon, group)
	p.CastShadow = false
	return p
end

--[[
	The Golem Worker. `fill` (0..1, default 0) shows that much ore in its sack.
]]
function WorkerBuilder.golem(fill: number?): Model
	local model = Instance.new("Model")
	model.Name = "GolemWorker"
	model:SetAttribute("GolemWorker", true)
	model:SetAttribute("Height", WorkerBuilder.Height)
	-- the pivot: an invisible root between its feet on the ground, facing -Z
	-- (PivotTo puts the golem on a pad's Home attachment)
	local root = part(model, "Root", Vector3.new(0.2, 0.2, 0.2), CFrame.new(), C.Stone, Enum.Material.SmoothPlastic, "Body")
	root.Transparency = 1
	root.CastShadow = false
	model.PrimaryPart = root

	-- legs: big feet, shins and thighs with moss at the feet and knees
	for _, side in { -1, 1 } do
		local g = if side < 0 then "LegL" else "LegR"
		local x = side * 1.0
		stone(model, "Foot", Vector3.new(1.5, 0.8, 1.8), CFrame.new(x, 0.4, -0.1), C.StoneDark, g)
		stone(model, "Shin", Vector3.new(1.3, 1.3, 1.3), CFrame.new(x, 1.45, 0), C.Stone, g)
		stone(model, "Thigh", Vector3.new(1.45, 1.0, 1.45), CFrame.new(x, 2.55, 0), C.StoneLight, g)
		moss(model, "FootMoss", Vector3.new(1.0, 0.25, 0.9), CFrame.new(x - side * 0.15, 0.9, 0.3), g)
		moss(model, "KneeMoss", Vector3.new(0.9, 0.22, 0.8), CFrame.new(x + side * 0.1, 2.15, -0.45), g, true)
	end

	-- body: pelvis, a wide torso, a chest plate with the green "Y" crack (its arms go up and out)
	stone(model, "Pelvis", Vector3.new(3.2, 0.9, 1.6), CFrame.new(0, 3.3, 0), C.StoneDark, "Body")
	local torso = stone(model, "Torso", Vector3.new(3.6, 2.2, 2.2), CFrame.new(0, 4.85, 0), C.Stone, "Body")
	torso:SetAttribute("Core", true)
	stone(model, "Chest", Vector3.new(2.4, 1.4, 0.3), CFrame.new(0, 5.0, -1.22), C.StoneLight, "Body")
	glow(model, "CrackStem", Vector3.new(0.14, 0.75, 0.06), CFrame.new(0, 4.72, -1.39), "Body")
	glow(model, "CrackL", Vector3.new(0.14, 0.7, 0.06), CFrame.new(-0.24, 5.32, -1.39) * CFrame.Angles(0, 0, math.rad(40)), "Body")
	glow(model, "CrackR", Vector3.new(0.14, 0.7, 0.06), CFrame.new(0.24, 5.32, -1.39) * CFrame.Angles(0, 0, math.rad(-40)), "Body")
	moss(model, "ChestMossL", Vector3.new(0.6, 0.7, 0.16), CFrame.new(-1.45, 5.3, -1.15), "Body")
	moss(model, "ChestMossR", Vector3.new(0.5, 0.55, 0.16), CFrame.new(1.5, 4.6, -1.15), "Body", true)

	-- head: a block with a brow, two green eyes and a moss cap
	stone(model, "Head", Vector3.new(1.7, 1.4, 1.6), CFrame.new(0, 6.65, -0.15), C.StoneLight, "Head")
	stone(model, "Brow", Vector3.new(1.85, 0.32, 0.4), CFrame.new(0, 7.05, -0.85), C.StoneDark, "Head")
	for _, side in { -1, 1 } do
		glow(model, "Eye", Vector3.new(0.42, 0.28, 0.1), CFrame.new(side * 0.4, 6.72, -0.98), "Head")
	end
	moss(model, "HeadMoss", Vector3.new(1.5, 0.25, 1.4), CFrame.new(0, 7.47, -0.1), "Head")
	moss(model, "HeadTuft", Vector3.new(0.7, 0.25, 0.6), CFrame.new(0.3, 7.7, 0.05), "Head", true)

	-- arms: boulder shoulders with moss, long arms down to the knees, block fists
	for _, side in { -1, 1 } do
		local g = if side < 0 then "ArmL" else "ArmR"
		local x = side * 2.6
		stone(model, "Shoulder", Vector3.new(1.7, 1.5, 1.8), CFrame.new(x - side * 0.05, 5.55, 0), C.StoneDark, g)
		moss(model, "ShoulderMoss", Vector3.new(1.5, 0.3, 1.6), CFrame.new(x - side * 0.05, 6.42, 0.05), g)
		moss(model, "ShoulderDrip", Vector3.new(0.18, 0.6, 0.6), CFrame.new(x + side * 0.82, 6.0, -0.3), g, true)
		stone(model, "UpperArm", Vector3.new(1.2, 1.6, 1.2), CFrame.new(x + side * 0.05, 4.25, 0), C.Stone, g)
		stone(model, "Forearm", Vector3.new(1.35, 1.5, 1.35), CFrame.new(x + side * 0.1, 2.8, -0.1), C.StoneLight, g)
		glow(model, "ArmCrack", Vector3.new(0.1, 0.8, 0.05), CFrame.new(x + side * 0.1, 2.85, -0.8) * CFrame.Angles(0, 0, math.rad(side * 15)), g)
		stone(model, "Fist", Vector3.new(1.5, 1.2, 1.5), CFrame.new(x + side * 0.1, 1.55, -0.15), C.StoneDark, g)
	end

	-- the sack on its back: straps over the shoulders, a bag, ore poking out of the top
	for _, side in { -1, 1 } do
		part(model, "Strap", Vector3.new(0.3, 0.2, 2.3), CFrame.new(side * 0.9, 6.0, 0.55), C.SackDark, Enum.Material.Fabric, "Sack")
	end
	local sack = part(model, "SackBag", Vector3.new(2.6, 2.5, 1.5), CFrame.new(0, 4.75, 1.85), C.Sack, Enum.Material.Fabric, "Sack")
	part(model, "SackRim", Vector3.new(2.7, 0.3, 1.6), CFrame.new(0, 6.0, 1.85), C.SackDark, Enum.Material.Fabric, "Sack")
	part(model, "SackPatch", Vector3.new(1.0, 0.8, 0.1), CFrame.new(0.4, 4.4, 2.62), C.SackDark, Enum.Material.Fabric, "Sack")
	local top = sack.CFrame * CFrame.new(0, sack.Size.Y / 2 + 0.15, 0)
	for i, ore in ORES do
		local size = ore[2] :: number
		local p = part(
			model,
			"Ore" .. i,
			Vector3.new(size, size * 0.85, size),
			top * CFrame.new(ore[1] :: Vector3) * CFrame.Angles(math.rad(i * 23), math.rad(i * 41), math.rad(i * 17)),
			ore[3] :: Color3,
			Enum.Material.Slate,
			"Sack"
		)
		p.CastShadow = false
		p:SetAttribute("FillAt", ore[4] :: number)
	end

	-- phones (up to dozens of golems in view): only the torso casts a shadow
	for _, d in model:GetChildren() do
		if d:IsA("BasePart") then
			d.CastShadow = d.Name == "Torso"
		end
	end
	model:AddTag(WorkerBuilder.SkipTag)
	WorkerBuilder.setFill(model, fill or 0)
	return model
end

--[[
	Golem looks by rarity (a proposal for the owner, 2026-12-06: "the worst is this one,
	then the lava one, then the crystal one"): restyle(model, look) repaints a golem()
	build: its stone blocks, its moss (lava crust, crystal, gold) and its glow, and adds
	the look's few extra parts (crystal shards, a crown). "Stone" is golem() as built.
]]
export type Look = {
	Stone: Color3,
	StoneDark: Color3,
	StoneLight: Color3,
	StoneMaterial: Enum.Material,
	Moss: Color3,
	MossLight: Color3,
	MossMaterial: Enum.Material,
	Glow: Color3,
	Extra: string?, -- "Shards" | "Crown"
}
WorkerBuilder.Looks = {
	Lava = {
		Stone = rgb(66, 58, 60),
		StoneDark = rgb(46, 40, 44),
		StoneLight = rgb(88, 76, 76),
		StoneMaterial = Enum.Material.Basalt,
		Moss = rgb(255, 112, 36),
		MossLight = rgb(255, 170, 60),
		MossMaterial = Enum.Material.Neon,
		Glow = rgb(255, 150, 50),
	},
	Crystal = {
		Stone = rgb(96, 116, 168),
		StoneDark = rgb(72, 88, 136),
		StoneLight = rgb(130, 150, 200),
		StoneMaterial = Enum.Material.Slate,
		Moss = rgb(120, 226, 255),
		MossLight = rgb(190, 246, 255),
		MossMaterial = Enum.Material.Glass,
		Glow = rgb(110, 240, 255),
		Extra = "Shards",
	},
	Royal = {
		Stone = rgb(236, 232, 224),
		StoneDark = rgb(206, 200, 192),
		StoneLight = rgb(250, 248, 244),
		StoneMaterial = Enum.Material.Marble,
		Moss = rgb(240, 186, 52),
		MossLight = rgb(255, 214, 90),
		MossMaterial = Enum.Material.Metal,
		Glow = rgb(196, 120, 255),
		Extra = "Crown",
	},
} :: { [string]: Look }

function WorkerBuilder.restyle(model: Model, lookName: string)
	local look = WorkerBuilder.Looks[lookName]
	if not look then
		return
	end
	for _, d in model:GetChildren() do
		if d:IsA("BasePart") and d.Name ~= "Root" and d:GetAttribute("FillAt") == nil and d:GetAttribute("Group") ~= "Sack" then
			if d.Material == Enum.Material.Slate then
				d.Color = if d.Color == C.StoneDark then look.StoneDark elseif d.Color == C.StoneLight then look.StoneLight else look.Stone
				d.Material = look.StoneMaterial
			elseif d.Material == Enum.Material.Grass then
				d.Color = if d.Color == C.MossLight then look.MossLight else look.Moss
				d.Material = look.MossMaterial
			elseif d.Material == Enum.Material.Neon then
				d.Color = look.Glow
			end
		end
	end
	if look.Extra == "Shards" then
		-- crystal shards growing out of its shoulders and back
		for i, at in {
			CFrame.new(-2.7, 7.0, 0.1) * CFrame.Angles(0, 0, math.rad(18)),
			CFrame.new(2.7, 7.1, -0.1) * CFrame.Angles(0, 0, math.rad(-22)),
			CFrame.new(-0.9, 6.9, 1.2) * CFrame.Angles(math.rad(-25), 0, math.rad(10)),
			CFrame.new(0.6, 7.6, 0.2) * CFrame.Angles(math.rad(8), 0, math.rad(-12)),
		} do
			local size = if i == 4 then Vector3.new(0.5, 1.4, 0.5) else Vector3.new(0.6, 1.6, 0.6)
			local shard = part(model, "Shard", size, at, look.MossLight, Enum.Material.Glass, if i == 1 then "ArmL" elseif i == 2 then "ArmR" elseif i == 4 then "Head" else "Body")
			shard.CastShadow = false
		end
	elseif look.Extra == "Crown" then
		-- a gold crown on its head
		part(model, "Crown", Vector3.new(1.6, 0.35, 1.5), CFrame.new(0, 7.55, -0.1), look.Moss, Enum.Material.Metal, "Head")
		for _, x in { -0.6, 0, 0.6 } do
			part(model, "CrownPoint", Vector3.new(0.3, 0.45, 0.3), CFrame.new(x, 7.9, -0.75), look.MossLight, Enum.Material.Metal, "Head")
		end
		local gem = part(model, "CrownGem", Vector3.new(0.28, 0.28, 0.1), CFrame.new(0, 7.58, -0.86), look.Glow, Enum.Material.Neon, "Head")
		gem.CastShadow = false
	end
	model:SetAttribute("Look", lookName)
end

-- Shows the sack's ore for `fill` (0 empty .. 1 full): pieces with FillAt <= fill.
function WorkerBuilder.setFill(model: Model, fill: number)
	local f = if type(fill) == "number" and fill == fill then math.clamp(fill, 0, 1) else 0
	model:SetAttribute("Fill", f)
	for _, d in model:GetChildren() do
		local at = d:GetAttribute("FillAt")
		if d:IsA("BasePart") and type(at) == "number" then
			d.Transparency = if f >= at then 0 else 1
		end
	end
end

--[[
	A golem's own deposit in a mine (the concept: a grey rock with glowing
	yellow cracks): built on each client where its golem drills, at the
	local origin on the ground. setDeposit(model, glow 0..1) brightens the
	cracks as a drill cycle goes on.
]]
WorkerBuilder.DepositMaxParts = 14
function WorkerBuilder.deposit(): Model
	local model = Instance.new("Model")
	model.Name = "GolemDeposit"
	local rock = rgb(120, 122, 130)
	local dark = rgb(96, 98, 106)
	local core = part(model, "Core", Vector3.new(3.2, 2.4, 3.0), CFrame.new(0, 1.15, 0) * CFrame.Angles(0, math.rad(20), 0), rock, Enum.Material.Slate)
	model.PrimaryPart = core
	part(model, "Chunk", Vector3.new(2.2, 1.8, 2.0), CFrame.new(1.1, 0.9, 0.7) * CFrame.Angles(math.rad(12), math.rad(-25), math.rad(8)), dark, Enum.Material.Slate)
	part(model, "Chunk", Vector3.new(2.0, 1.6, 2.2), CFrame.new(-1.1, 0.8, -0.5) * CFrame.Angles(math.rad(-10), math.rad(35), math.rad(-6)), rock, Enum.Material.Slate)
	part(model, "Cap", Vector3.new(1.8, 0.9, 1.6), CFrame.new(-0.2, 2.55, 0.1) * CFrame.Angles(0, math.rad(50), math.rad(6)), dark, Enum.Material.Slate)
	-- the glowing cracks over its face
	local cracks: { { Size: Vector3, At: CFrame } } = {
		{ Size = Vector3.new(0.14, 1.6, 0.08), At = CFrame.new(0.3, 1.3, -1.52) * CFrame.Angles(0, 0, math.rad(20)) },
		{ Size = Vector3.new(0.14, 1.1, 0.08), At = CFrame.new(-0.5, 1.6, -1.52) * CFrame.Angles(0, 0, math.rad(-35)) },
		{ Size = Vector3.new(1.2, 0.14, 0.08), At = CFrame.new(0.1, 2.1, -1.5) * CFrame.Angles(0, 0, math.rad(8)) },
		{ Size = Vector3.new(0.14, 1.2, 0.08), At = CFrame.new(1.62, 1.1, -0.3) * CFrame.Angles(0, math.rad(90), math.rad(-25)) },
		{ Size = Vector3.new(0.14, 1.0, 0.08), At = CFrame.new(-1.62, 1.0, 0.2) * CFrame.Angles(0, math.rad(90), math.rad(30)) },
	}
	for _, crack in cracks do
		local glowPart = part(model, "Crack", crack.Size, crack.At, rgb(255, 200, 70), Enum.Material.Neon)
		glowPart.CastShadow = false
	end
	moss(model, "RockMoss", Vector3.new(1.4, 0.2, 1.2), CFrame.new(-0.4, 3.05, 0.2), "Pad")
	moss(model, "RockMoss", Vector3.new(0.9, 0.2, 0.8), CFrame.new(1.3, 1.85, 0.9), "Pad", true)
	model:AddTag(WorkerBuilder.SkipTag)
	return model
end

-- The deposit's cracks from dim (0) to bright (1).
function WorkerBuilder.setDeposit(model: Model, glow: number)
	local g = math.clamp(glow, 0, 1)
	for _, d in model:GetChildren() do
		if d:IsA("BasePart") and d.Name == "Crack" then
			d.Transparency = 0.55 - 0.55 * g
			d.Color = rgb(230, 150, 50):Lerp(rgb(255, 230, 110), g)
		end
	end
end

local function attach(base: BasePart, name: string, cf: CFrame): Attachment
	local a = Instance.new("Attachment")
	a.Name = name
	a.CFrame = cf
	a.Parent = base
	return a
end

--[[
	The Auto Miner (the owner's picture): a mossy stone-block arch over a
	rock with glowing cracks, a stone housing with a green core window on
	its beam and a metal drill hanging into the rock. 2 x 2 cells, front
	(-Z) toward its Ore Cleaner: a short metal chute from the rock out of
	its front (the Output attachment, Grid.outputLocal). The drill's parts
	carry Spin = true (the client turns them while it works), the rock's
	cracks are "OreCrack".
]]
WorkerBuilder.MinerMaxParts = 40
function WorkerBuilder.miner(output: Vector3?): Model
	local model = Instance.new("Model")
	model.Name = "AutoMiner"
	local half = GameConfig.CellSize -- 2 cells: half the footprint
	local base = part(model, "Base", Vector3.new(2 * half - 0.3, 0.2, 2 * half - 0.3), CFrame.new(0, 0.1, 0), C.StoneDark, Enum.Material.Slate)
	base.Transparency = 1
	base.CanQuery = true
	model.PrimaryPart = base
	local hit = part(model, "HitBox", Vector3.new(2 * half - 0.4, 7, 2 * half - 0.4), CFrame.new(0, 3.6, 0), C.Stone, Enum.Material.SmoothPlastic)
	hit.Transparency = 1
	hit.CanQuery = true
	hit.CastShadow = false
	-- a low stone floor
	local floor = stone(model, "Floor", Vector3.new(2 * half - 0.6, 0.5, 2 * half - 0.6), CFrame.new(0, 0.25, 0), C.StoneDark, "Pad")
	floor.CanCollide = true
	-- the arch's legs: stacked blocks, moss on them
	for _, side in { -1, 1 } do
		local x = side * (half - 1.15)
		stone(model, "LegLow", Vector3.new(1.9, 2.0, 2.4), CFrame.new(x, 1.5, 0.3), C.Stone, "Pad")
		stone(model, "LegMid", Vector3.new(1.7, 1.8, 2.2), CFrame.new(x - side * 0.05, 3.4, 0.3) * CFrame.Angles(0, math.rad(side * 6), 0), C.StoneLight, "Pad")
		stone(model, "LegTop", Vector3.new(1.8, 1.6, 2.3), CFrame.new(x, 5.1, 0.3), C.StoneDark, "Pad")
		moss(model, "LegMoss", Vector3.new(1.2, 0.25, 1.4), CFrame.new(x + side * 0.1, 4.37, 0.4), "Pad", true)
		moss(model, "LegMoss", Vector3.new(1.0, 0.6, 0.18), CFrame.new(x, 1.9, -0.96), "Pad")
	end
	-- the beam and the housing with its green core window
	stone(model, "Beam", Vector3.new(2 * half - 0.4, 1.4, 2.6), CFrame.new(0, 6.5, 0.3), C.Stone, "Pad")
	moss(model, "BeamMoss", Vector3.new(2.4, 0.25, 1.6), CFrame.new(-1.6, 7.33, 0.4), "Pad")
	moss(model, "BeamMoss", Vector3.new(1.4, 0.25, 1.2), CFrame.new(2.0, 7.33, 0.2), "Pad", true)
	-- the drill's housing hangs under the beam: a metal drum with a green core window
	local housing = part(model, "Housing", Vector3.new(1.6, 2.3, 2.3), CFrame.new(0, 5.2, 0.3) * CFrame.Angles(0, 0, math.rad(90)), rgb(96, 100, 110), Enum.Material.Metal)
	housing.Shape = Enum.PartType.Cylinder
	part(model, "CoreFrame", Vector3.new(1.2, 1.3, 0.1), CFrame.new(0, 5.2, -0.86), rgb(70, 74, 84), Enum.Material.Metal)
	glow(model, "Core", Vector3.new(0.75, 0.95, 0.12), CFrame.new(0, 5.2, -0.93), "Pad")
	-- the drill: a collar and three shrinking steps to a point in the rock (they spin)
	local drillTop = 4.4
	local steps = { { 1.5, 0.6 }, { 1.2, 0.7 }, { 0.9, 0.7 }, { 0.55, 0.6 } }
	local y = drillTop
	for i, step in steps do
		local d, h = step[1], step[2]
		local p = part(model, "Drill", Vector3.new(h, d, d), CFrame.new(0, y - h / 2, 0.3) * CFrame.Angles(0, 0, math.rad(90)), if i == 1 then rgb(84, 88, 98) else rgb(176, 180, 190), Enum.Material.Metal)
		p.Shape = Enum.PartType.Cylinder
		p:SetAttribute("Spin", true)
		y -= h
	end
	-- the flutes on the drill (two thin bars so its turn shows)
	for _, a in { 0, 90 } do
		local flute = part(model, "Drill", Vector3.new(0.14, 1.6, 1.0), CFrame.new(0, drillTop - 1.4, 0.3) * CFrame.Angles(0, math.rad(a), math.rad(18)), rgb(130, 134, 146), Enum.Material.Metal)
		flute:SetAttribute("Spin", true)
	end
	-- the rock under the drill, its cracks glowing
	local rockY = 1.6
	stone(model, "Rock", Vector3.new(3.0, 2.2, 2.8), CFrame.new(0, rockY, 0.4) * CFrame.Angles(0, math.rad(18), 0), rgb(118, 120, 128), "Pad")
	stone(model, "RockChunk", Vector3.new(1.8, 1.4, 1.6), CFrame.new(0.9, 1.0, 1.2) * CFrame.Angles(math.rad(10), math.rad(-30), 0), rgb(96, 98, 106), "Pad")
	for i, crack in { { 0.3, 20 }, { -0.6, -30 }, { 0.9, 60 } } do
		local c = part(model, "OreCrack", Vector3.new(0.14, 1.4, 0.08), CFrame.new(crack[1], rockY + 0.1, -0.97 + i * 0.01) * CFrame.Angles(0, 0, math.rad(crack[2])), rgb(255, 200, 70), Enum.Material.Neon)
		c.CastShadow = false
	end
	-- the chute out of its front (toward its Ore Cleaner), level with the Output
	local out = output or Vector3.new(0, 1.8, -(half + 0.5))
	local from = Vector3.new(out.X, 1.6, -0.8)
	local to = Vector3.new(out.X, out.Y - 0.3, -(half - 0.25))
	local mid = (from + to) / 2
	local length = (to - from).Magnitude
	local chute = part(model, "Chute", Vector3.new(1.2, 0.18, length), CFrame.lookAt(mid, to), rgb(84, 88, 98), Enum.Material.Metal)
	chute.CastShadow = false
	for _, side in { -1, 1 } do
		local lip = part(model, "ChuteLip", Vector3.new(0.12, 0.35, length), CFrame.lookAt(mid, to) * CFrame.new(side * 0.6, 0.18, 0), rgb(120, 240, 90), Enum.Material.Neon)
		lip.CastShadow = false
	end
	attach(base, "Prompt", CFrame.new(half - 1.15, 3.0, -1.3))
	attach(base, "Output", CFrame.new(out))
	attach(base, "ChuteTop", CFrame.new(from + Vector3.new(0, 0.4, 0)))
	model:SetAttribute("MachineId", "AutoMiner")
	model:AddTag(WorkerBuilder.SkipTag)
	return model
end

--[[
	The Golem Pad: 2 x 2 cells, front (-Z) toward the road like every machine.
	A mossy stone slab with a low rim, a glowing rune ring the golem stands
	on and a stone console at the front right corner (the "Golem" prompt).
]]
function WorkerBuilder.pad(lookName: string?): Model
	local look = if lookName then WorkerBuilder.Looks[lookName] else nil
	local model = Instance.new("Model")
	model.Name = "GolemPad"
	local cell = GameConfig.CellSize
	local half = cell -- 2 cells wide: half the footprint
	local base = part(model, "Base", Vector3.new(2 * half - 0.3, 0.2, 2 * half - 0.3), CFrame.new(0, 0.1, 0), C.StoneDark, Enum.Material.Slate)
	base.Transparency = 1
	base.CanQuery = true
	model.PrimaryPart = base
	-- one invisible box the build mode's taps hit
	local hit = part(model, "HitBox", Vector3.new(2 * half - 0.4, 3, 2 * half - 0.4), CFrame.new(0, 1.6, 0), C.Stone, Enum.Material.SmoothPlastic)
	hit.Transparency = 1
	hit.CanQuery = true
	hit.CastShadow = false

	local slabTop = 0.8
	local slab = stone(model, "Slab", Vector3.new(2 * half - 0.6, slabTop, 2 * half - 0.6), CFrame.new(0, slabTop / 2, 0), C.Stone, "Pad")
	slab.CanCollide = true -- the owner can stand on it
	-- a low chunky rim of blocks
	local rim = 0.35
	local w = 2 * half - 0.5
	for _, z in { -1, 1 } do
		stone(model, "RimZ", Vector3.new(w, rim, 0.8), CFrame.new(0, slabTop + rim / 2, z * (half - 0.65)), C.StoneDark, "Pad")
	end
	for _, x in { -1, 1 } do
		stone(model, "RimX", Vector3.new(0.8, rim, w - 1.6), CFrame.new(x * (half - 0.65), slabTop + rim / 2, 0), C.StoneDark, "Pad")
	end
	moss(model, "PadMoss", Vector3.new(1.6, 0.14, 0.8), CFrame.new(-half + 1.3, slabTop + rim + 0.05, half - 0.65), "Pad")
	moss(model, "PadMoss", Vector3.new(0.8, 0.14, 1.4), CFrame.new(-half + 0.65, slabTop + rim + 0.05, -half + 1.6), "Pad", true)
	moss(model, "PadMoss", Vector3.new(1.2, 0.14, 0.8), CFrame.new(half - 1.6, slabTop + rim + 0.05, half - 0.65), "Pad", true)
	-- the rune ring under the golem (a neon disc with a stone disc on it)
	-- (its kind's glow: green for the Stone golem, orange lava, cyan crystal, royal violet)
	local ring = part(model, "Rune", Vector3.new(0.06, 5.0, 5.0), CFrame.new(0, slabTop + 0.03, 0.2) * CFrame.Angles(0, 0, math.rad(90)), if look then look.Glow else C.Rune, Enum.Material.Neon)
	ring.Shape = Enum.PartType.Cylinder
	ring.CastShadow = false
	local inner = part(model, "RuneInner", Vector3.new(0.08, 4.4, 4.4), CFrame.new(0, slabTop + 0.04, 0.2) * CFrame.Angles(0, 0, math.rad(90)), C.Stone, Enum.Material.Slate)
	inner.Shape = Enum.PartType.Cylinder
	inner.CastShadow = false

	-- the console: a stone pillar with a tilted top at the front right corner
	local cx, cz = half - 0.75, -half + 0.75
	stone(model, "ConsolePillar", Vector3.new(0.9, 2.2, 0.9), CFrame.new(cx, slabTop + 1.1, cz), C.StoneDark, "Pad")
	local top = stone(
		model,
		"ConsoleTop",
		Vector3.new(1.4, 0.3, 1.1),
		CFrame.new(cx, slabTop + 2.35, cz) * CFrame.Angles(math.rad(-25), 0, 0),
		C.StoneLight,
		"Pad"
	)
	glow(model, "ConsoleRune", Vector3.new(0.5, 0.06, 0.5), top.CFrame * CFrame.new(0, 0.17, 0), "Pad")
	moss(model, "ConsoleMoss", Vector3.new(0.95, 0.2, 0.5), CFrame.new(cx, slabTop + 0.3, cz + 0.35), "Pad", true)

	attach(base, "Home", CFrame.new(0, slabTop, 0.2))
	attach(base, "Prompt", CFrame.new(cx, slabTop + 2.6, cz))
	model:SetAttribute("MachineId", "GolemPad")
	model:AddTag(WorkerBuilder.SkipTag)
	return model
end

return WorkerBuilder
