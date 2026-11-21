--[[
	Local helpers of the Vault package (the Blaster Vault shop, its giant
	statues and jungle trees): the vault palette, part makers with the lobby's
	collision presets, and the small set pieces it repeats (glass crystals,
	crests, banners, the game's round blasters, cases).

	The look follows the owner-approved preview (tools/lune/lib/blaster_shop.luau,
	"Forge Vault") but is built for the game's budget: fewer, bigger stones,
	hand-built cases instead of the Kenney part rebuilds; the blasters on and in
	it are the game's own round ones (owner 2026-11-21, no more long rifles).

	Frames: "base" CFrames are bottom centers; a blaster's frame has its
	barrel along -Z and +Y up. Pure builders: Instance creation only.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")

local BlasterData = require(Shared.Config.BlasterData)
local BlasterBuilder = require(Shared.Builders.BlasterBuilder)
local CaseBuilder = require(Shared.Builders.CaseBuilder)
local Geo = require(Shared.Builders.Geo)
local KenneyBlaster = require(Shared.Builders.KenneyBlaster)
local MinigunBlaster = require(Shared.Builders.MinigunBlaster)
local LobbyLayout = require(Shared.Config.LobbyLayout)
local StudStyleConfig = require(Shared.Config.StudStyleConfig)
local Rng = require(Shared.Util.Rng)
local Style = require(script.Parent.Parent.Style)

local Kit = {}

type Opts = { [string]: any }

local rgb = Color3.fromRGB

Kit.SMOOTH = Enum.Material.SmoothPlastic
Kit.SLATE = Enum.Material.Slate
Kit.MARBLE = Enum.Material.Marble
Kit.NEON = Enum.Material.Neon
Kit.METAL = Enum.Material.Metal
Kit.GLASS = Enum.Material.Glass
Kit.FABRIC = Enum.Material.Fabric
Kit.CONCRETE = Enum.Material.Concrete

Kit.C = {
	-- stone (darker than the preview: Roblox renders Slate much lighter)
	Core = rgb(40, 36, 48),
	Tiles = { rgb(94, 88, 106), rgb(82, 76, 94), rgb(104, 98, 116), rgb(74, 70, 86) },
	StoneLight = rgb(120, 114, 134),
	StoneDark = rgb(62, 58, 74),
	Moss = rgb(78, 108, 70),
	Slate = rgb(52, 48, 60),
	-- roof, wood, cloth, metal
	Roof = { rgb(84, 54, 50), rgb(96, 62, 56), rgb(72, 46, 44) },
	RoofEdge = rgb(46, 42, 56),
	Wood = rgb(108, 64, 42),
	WoodDark = rgb(70, 44, 30),
	Purple = rgb(88, 46, 132),
	PurpleDark = rgb(58, 30, 88),
	Red = rgb(128, 30, 40),
	Gold = rgb(222, 172, 72),
	Iron = rgb(40, 38, 44),
	Steel = rgb(70, 74, 90),
	SteelDark = rgb(48, 50, 60),
	Brass = rgb(196, 152, 66),
	Paper = rgb(226, 200, 146),
	Ink = rgb(96, 66, 42),
	InkRed = rgb(168, 44, 34),
	GlassTint = rgb(150, 205, 235),
	Candle = rgb(236, 224, 200),
	-- glows (Neon)
	Fire = rgb(255, 140, 50),
	FireCore = rgb(255, 200, 110),
	Lava = rgb(255, 96, 30),
	LavaCore = rgb(255, 200, 90),
	Flame = rgb(255, 176, 80),
	Holo = rgb(255, 120, 160),
	OrangeCrystal = rgb(240, 110, 50),
	OrangeCore = rgb(200, 70, 20),
	PinkCrystal = rgb(255, 50, 112),
	BlueCrystal = rgb(122, 104, 255),
	Gem = rgb(190, 90, 255),
	-- stone statues
	StatueStone = { rgb(112, 108, 116), rgb(98, 94, 102), rgb(126, 122, 130), rgb(86, 82, 92) },
	StatueDark = rgb(64, 60, 70),
	-- jungle trees
	Bark = rgb(104, 76, 50),
	BarkDark = rgb(74, 52, 36),
	Leaf = rgb(48, 124, 42),
	LeafLight = rgb(78, 158, 56),
	Vine = rgb(38, 102, 34),
	Fern = { rgb(56, 138, 50), rgb(70, 158, 58), rgb(46, 116, 42) },
	Cocoa = rgb(176, 104, 50),
}

local C = Kit.C

export type LevelLook = { Body: Color3, Glow: Color3 }

--[[
	The looks of the ten blaster levels for the display crates and rims: the
	crates the shop sells (BlasterData.Vault.Ores) glow in the colour of the
	blaster inside, so the crates behind the counter match the shop window and the opening.
]]
Kit.Levels = {} :: { LevelLook }
for level = 1, BlasterData.MaxLevel do
	local ore = BlasterData.vaultOre(level)
	local color = BlasterData.skin(ore)
	table.insert(Kit.Levels, { Body = color, Glow = BlasterBuilder.colors(level, ore).Color })
end

---------------------------------------------------------------- frames

-- The frame of a lobby piece (bottom center, LookVector = Facing), or `fallback` before the piece exists.
function Kit.frame(id: string, fallback: CFrame): CFrame
	local piece = LobbyLayout.ById[id]
	if piece then
		return LobbyLayout.frame(piece)
	end
	return fallback
end

-- A deterministic generator for one sub-part of the package.
function Kit.rng(name: string): Rng.Rng
	return Rng.new("Lobby/Vault/" .. name)
end

---------------------------------------------------------------- parts

Kit.solid = Style.solid
Kit.decor = Style.decor
Kit.ghost = Style.ghost
Kit.tiny = Style.tiny

-- A block (collides, not raycast unless `props` says so).
function Kit.block(parent: Instance, cf: CFrame, size: Vector3, color: Color3, material: Enum.Material?, props: Opts?): Part
	return Geo.block(parent, cf, size, color, material or Kit.SMOOTH, props or Style.decor())
end

-- A small detail block (no collision, no shadow).
function Kit.bit(parent: Instance, cf: CFrame, size: Vector3, color: Color3, material: Enum.Material?): Part
	return Geo.block(parent, cf, size, color, material or Kit.SMOOTH, Style.tiny())
end

-- A neon glow block (no collision, no shadow).
function Kit.glow(parent: Instance, cf: CFrame, size: Vector3, color: Color3): Part
	return Geo.block(parent, cf, size, color, Kit.NEON, Style.tiny())
end

-- A cylinder whose axis is cf's local X.
function Kit.cyl(
	parent: Instance,
	cf: CFrame,
	length: number,
	diameter: number,
	color: Color3,
	material: Enum.Material?,
	props: Opts?
): Part
	local o = props or Style.tiny()
	o.Shape = Enum.PartType.Cylinder
	return Geo.block(parent, cf, Vector3.new(length, diameter, diameter), color, material or Kit.SMOOTH, o)
end

-- A cylinder standing upright (its axis along cf's local Y).
function Kit.drum(
	parent: Instance,
	cf: CFrame,
	height: number,
	diameter: number,
	color: Color3,
	material: Enum.Material?,
	props: Opts?
): Part
	return Kit.cyl(parent, cf * CFrame.Angles(0, 0, math.pi / 2), height, diameter, color, material, props)
end

function Kit.ball(parent: Instance, position: Vector3, diameter: number, color: Color3, material: Enum.Material?, props: Opts?): Part
	local o = props or Style.tiny()
	o.Shape = Enum.PartType.Ball
	return Geo.block(parent, CFrame.new(position), Vector3.new(diameter, diameter, diameter), color, material or Kit.SMOOTH, o)
end

function Kit.wedge(parent: Instance, cf: CFrame, size: Vector3, color: Color3, material: Enum.Material?, props: Opts?): WedgePart
	return Geo.wedge(parent, cf, size, color, material or Kit.SMOOTH, props or Style.tiny())
end

-- A filled triangle (two wedges) `thickness` thick behind the face whose normal is `normal`.
function Kit.tri(
	parent: Instance,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	thickness: number,
	color: Color3,
	material: Enum.Material?,
	normal: Vector3?,
	props: Opts?
): { WedgePart }
	return Geo.triangle(parent, a, b, c, thickness, color, material or Kit.SMOOTH, normal, props or Style.ghost())
end

-- A bar from world point a to world point b, w wide and d deep (its depth along `up`).
function Kit.beam(
	parent: Instance,
	a: Vector3,
	b: Vector3,
	w: number,
	d: number,
	color: Color3,
	material: Enum.Material?,
	props: Opts?,
	up: Vector3?
): Part
	local cf = CFrame.lookAt((a + b) / 2, b, up or Vector3.new(0, 1, 0))
	return Geo.block(parent, cf, Vector3.new(w, d, (b - a).Magnitude), color, material or Kit.SMOOTH, props or Style.tiny())
end

-- An invisible part with a PointLight (count every light against the package budget).
function Kit.light(parent: Instance, position: Vector3, color: Color3, range: number, brightness: number): PointLight
	local holder = Geo.block(parent, CFrame.new(position), Vector3.new(0.2, 0.2, 0.2), color, Kit.SMOOTH, Style.tiny({ Transparency = 1 }))
	holder.Name = "LightHolder"
	return Style.light(holder, color, range, brightness)
end

--[[
	A text plate: a block with the text on its +Z face (SurfaceGui Back).
	font defaults to the lobby label font; the text has a dark stroke.
]]
function Kit.label(parent: Instance, cf: CFrame, size: Vector3, text: string, plate: Color3, ink: Color3, font: Enum.Font?): Part
	local p = Kit.bit(parent, cf, size, plate)
	p.Name = "Label"
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Back
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = 0
	gui.MaxDistance = 250
	gui.Parent = p
	local t = Instance.new("TextLabel")
	t.Name = "Text"
	t.Size = UDim2.fromScale(0.94, 0.86)
	t.Position = UDim2.fromScale(0.03, 0.07)
	t.BackgroundTransparency = 1
	t.Text = text
	t.TextScaled = true
	t.TextColor3 = ink
	t.TextStrokeColor3 = rgb(20, 8, 6)
	t.TextStrokeTransparency = 0.35
	t.FontFace = Font.fromEnum(font or Style.LabelFont)
	t.Parent = gui
	return p
end

---------------------------------------------------------------- crystals

--[[
	A crystal shard: an opaque glass column turned 45 degrees with a glowing
	chisel tip (phones: no see-through glass to overdraw, no hidden core
	part; a whole neon cluster would bloom into a white blob, so only the
	tip glows). base = its foot, up = its direction. 3 parts.
]]
function Kit.glassShard(parent: Instance, base: Vector3, up: Vector3, s: number, length: number, color: Color3, core: Color3): { BasePart }
	local hint = if math.abs(up.X) > 0.9 then Vector3.new(0, 0, 1) else Vector3.new(1, 0, 0)
	local right = (hint - up * hint:Dot(up)).Unit
	local cf = CFrame.fromMatrix(base, right, up) * CFrame.Angles(0, math.pi / 4, 0)
	local colL = length * 0.66
	local tipL = length - colL
	-- the column takes a little of the core's glow, so it still reads as a lit crystal
	local column = Geo.block(
		parent,
		cf * CFrame.new(0, colL / 2, 0),
		Vector3.new(s, colL, s),
		color:Lerp(core, 0.25),
		Kit.GLASS,
		Style.tiny({ Reflectance = 0.15 })
	)
	local parts: { BasePart } = { column }
	for _, turn in { 0, math.pi } do
		table.insert(
			parts,
			Geo.wedge(
				parent,
				cf * CFrame.new(0, colL + tipL / 2, if turn == 0 then -s / 4 else s / 4) * CFrame.Angles(0, turn, 0),
				Vector3.new(s, tipL, s / 2),
				core,
				Kit.NEON,
				Style.tiny()
			)
		)
	end
	return parts
end

-- A cluster of `count` (2-4) glass shards leaning out along `side`.
function Kit.gemCluster(
	parent: Instance,
	base: Vector3,
	up: Vector3,
	side: Vector3,
	size: number,
	color: Color3,
	core: Color3,
	count: number?
)
	local n = count or 3
	Kit.glassShard(parent, base - up * 0.04, up, size * 0.3, size, color, core)
	Kit.glassShard(parent, base + side * size * 0.2 - up * 0.04, (up + side * 0.75).Unit, size * 0.24, size * 0.66, color, core)
	if n >= 3 then
		Kit.glassShard(parent, base - side * size * 0.18 - up * 0.04, (up - side * 0.6).Unit, size * 0.2, size * 0.5, color, core)
	end
	if n >= 4 then
		local back = up:Cross(side).Unit
		Kit.glassShard(parent, base + back * size * 0.16, (up + back * 0.55).Unit, size * 0.18, size * 0.45, color, core)
	end
end

---------------------------------------------------------------- crest and banner

-- The vault's gold crest on a surface facing +Z (cf = its center, s = its size). `full`: 11 parts, else 5.
function Kit.crest(parent: Instance, cf: CFrame, s: number, full: boolean?)
	local function g(x: number, y: number, w: number, h: number, rot: number)
		Kit.bit(parent, cf * CFrame.new(x * s, y * s, 0.06) * CFrame.Angles(0, 0, rot), Vector3.new(w * s, h * s, 0.1), C.Gold, Kit.METAL)
	end
	g(0, 0, 0.36, 0.36, math.pi / 4)
	g(0, 0.62, 0.16, 0.5, 0)
	g(0, -0.6, 0.14, 0.4, 0)
	for _, sx in { -1, 1 } do
		g(sx * 0.62, 0.22, 0.6, 0.14, sx * 0.6)
	end
	if full then
		for i = 0, 3 do
			local a = math.pi / 4 + i * math.pi / 2
			g(math.cos(a + math.pi / 4) * 0.32, math.sin(a + math.pi / 4) * 0.32, 0.9, 0.14, a)
		end
		for _, sx in { -1, 1 } do
			g(sx * 0.92, 0.52, 0.34, 0.12, sx * 1.2)
		end
	end
end

--[[
	A hanging purple banner with a gold trim and the gold crest: an iron rod
	with gold finials, the cloth ending in a point. cf = the rod's center,
	facing +Z. About 14 parts.
]]
function Kit.banner(parent: Instance, cf: CFrame, w: number, h: number, cloth: Color3?)
	local color = cloth or C.Purple
	local pointH = w * 0.45
	local body = h - pointH
	Kit.cyl(parent, cf, w + 0.9, 0.35, C.Iron, Kit.METAL)
	for _, sx in { -1, 1 } do
		Kit.ball(parent, (cf * CFrame.new(sx * (w / 2 + 0.5), 0, 0)).Position, 0.55, C.Gold, Kit.METAL)
	end
	local clothPart = Kit.bit(parent, cf * CFrame.new(0, -body / 2 - 0.15, 0), Vector3.new(w, body, 0.14), color, Kit.FABRIC)
	clothPart.Name = "BannerCloth"
	Kit.tri(
		parent,
		(cf * CFrame.new(-w / 2, -body - 0.15, 0.07)).Position,
		(cf * CFrame.new(w / 2, -body - 0.15, 0.07)).Position,
		(cf * CFrame.new(0, -h - 0.15, 0.07)).Position,
		0.14,
		color,
		Kit.FABRIC,
		cf.LookVector * -1,
		Style.tiny()
	)
	for _, sx in { -1, 1 } do
		Kit.bit(parent, cf * CFrame.new(sx * (w / 2 - 0.12), -body / 2 - 0.15, 0.09), Vector3.new(0.16, body, 0.04), C.Gold, Kit.METAL)
	end
	Kit.bit(parent, cf * CFrame.new(0, -0.6, 0.09), Vector3.new(w, 0.16, 0.04), C.Gold, Kit.METAL)
	Kit.crest(parent, cf * CFrame.new(0, -body * 0.52, 0.07), w * 0.42, false)
end

---------------------------------------------------------------- blasters and cases

-- Where a decoration blaster's cf sits: on top of its grip (the hand), or on the box of its round body
-- (Kit.MinigunLoose left out): its middle, the middle of its underside (lying on something) or the
-- middle of its back (standing on it; two back to back).
export type Anchor = "Hand" | "Middle" | "Bottom" | "Back"
export type Box = { Lo: Vector3, Hi: Vector3 }

-- A decoration blaster leaves out the details too small to see there (the flange's rim dots and the
-- drum's lights, ~0.1 of a gun's 5.6 studs): 10 parts fewer each (phones' streaming budget) ...
Kit.MinigunSkip = { Dot = true, Light = true } :: { [string]: boolean }
-- ... and its anchors leave out what sticks out of its round body (the crystals, the grip)
Kit.MinigunLoose = { Crystal = true, CrystalTip = true, Grip = true } :: { [string]: boolean }

-- The half size, along the axes `cf` is given in, of a box at `cf` of `size` (its rotated extent).
function Kit.extent(cf: CFrame, size: Vector3): Vector3
	local h = size / 2
	local x, y, z = cf.RightVector, cf.UpVector, cf.LookVector
	return Vector3.new(
		math.abs(x.X) * h.X + math.abs(y.X) * h.Y + math.abs(z.X) * h.Z,
		math.abs(x.Y) * h.X + math.abs(y.Y) * h.Y + math.abs(z.Y) * h.Z,
		math.abs(x.Z) * h.X + math.abs(y.Z) * h.Y + math.abs(z.Z) * h.Z
	)
end

-- The box round the parts `keep` picks, in the frame their CFrames are given in.
local function boxOf(parts: { BasePart }, keep: (BasePart) -> boolean): Box
	local lo = Vector3.new(math.huge, math.huge, math.huge)
	local hi = -lo
	for _, p in parts do
		if keep(p) then
			local c, e = p.CFrame.Position, Kit.extent(p.CFrame, p.Size)
			lo = Vector3.new(math.min(lo.X, c.X - e.X), math.min(lo.Y, c.Y - e.Y), math.min(lo.Z, c.Z - e.Z))
			hi = Vector3.new(math.max(hi.X, c.X + e.X), math.max(hi.Y, c.Y + e.Y), math.max(hi.Z, c.Z + e.Z))
		end
	end
	return { Lo = lo, Hi = hi }
end

--[[
	One of the game's own round blasters (Builders/MinigunBlaster: the gun every player
	holds) as decoration, in place of the Kenney long rifles the Vault had (owner
	2026-11-21: "ať drží blastery a ne pistole", the statues and the hologram over the
	Vault): level `level` in its Vault ore's colours, `length` studs long as the gun is
	(MinigunBlaster.Length; its crystals and back reach ~7 % further). cf = its anchor
	(Hand by default), the barrel along -Z, +Y up. Small parts: no collision, no shadow,
	no studs (the model is tagged NoStuds, like the gun a player holds); 46-81 of them
	by level (Kit.MinigunSkip left out). Returns its model and the boxes of its round
	body and of all of it, in cf's frame.
]]
function Kit.minigun(parent: Instance, cf: CFrame, length: number, level: number, anchor: Anchor?): (Model, { Body: Box, Full: Box })
	local oreId = BlasterData.vaultOre(level)
	local look = BlasterBuilder.look(level, oreId)
	local ore = if look.Rusty then "" else oreId
	local parts: { BasePart } = {}
	BlasterBuilder.parts(
		level,
		ore,
		KenneyBlaster.skin(level, ore, look),
		function(name: string, at: CFrame, size: Vector3, color: Color3, material: Enum.Material?, className: string?): BasePart
			local p = Geo.make(
				className or "Part",
				Style.tiny({ Name = name, CFrame = at, Size = size, Color = color, Material = material or Kit.SMOOTH })
			)
			if not Kit.MinigunSkip[name] then -- (a skipped one is never parented)
				table.insert(parts, p)
			end
			return p
		end
	)
	-- the anchor in the gun's own frame
	local body = boxOf(parts, function(p: BasePart): boolean
		return not Kit.MinigunLoose[p.Name]
	end)
	local full = boxOf(parts, function(): boolean
		return true
	end)
	local mid = (body.Lo + body.Hi) / 2
	local offset = if anchor == "Middle"
		then mid
		elseif anchor == "Bottom" then Vector3.new(mid.X, body.Lo.Y, mid.Z)
		elseif anchor == "Back" then Vector3.new(mid.X, mid.Y, body.Hi.Z)
		else Vector3.zero
	local gun = Instance.new("Model")
	gun.Name = "DecorBlaster"
	gun:AddTag(StudStyleConfig.SkipTag)
	local s = length / MinigunBlaster.Length
	for _, p in parts do
		local at = p.CFrame
		p.Size *= s
		p.CFrame = cf * CFrame.new((at.Position - offset) * s) * at.Rotation
		p.Parent = gun
	end
	gun.Parent = parent
	local function scaled(b: Box): Box
		return { Lo = (b.Lo - offset) * s, Hi = (b.Hi - offset) * s }
	end
	return gun, { Body = scaled(body), Full = scaled(full) }
end

--[[
	A void crate in a level's look (Builders/CaseBuilder, simplified for the map):
	a black body, a metal lid, corner posts, a glowing seam and strips, the glowing
	diamond core on the front, the lid's corners glow from level 4, a diamond on
	top from level 7. cf = its bottom center, its length along local X, its front
	+Z. 14-21 parts.
]]
function Kit.case(parent: Instance, cf: CFrame, length: number, level: number)
	local look = Kit.Levels[math.clamp(level, 1, #Kit.Levels)]
	local L = length
	local w, hb, hl = L * 0.7, L * 0.38, L * 0.12
	local black, plate, steel = CaseBuilder.shades(look.Glow)
	Kit.bit(parent, cf * CFrame.new(0, L * 0.02, 0), Vector3.new(L + 0.08, L * 0.04, w + 0.08), plate, Kit.METAL)
	Kit.bit(parent, cf * CFrame.new(0, hb / 2, 0), Vector3.new(L - 0.1, hb, w - 0.1), black)
	Kit.bit(parent, cf * CFrame.new(0, hb + hl / 2 + 0.02, 0), Vector3.new(L + 0.08, hl, w + 0.08), plate, Kit.METAL)
	Kit.glow(parent, cf * CFrame.new(0, hb + 0.01, 0), Vector3.new(L, 0.05, w), look.Glow)
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			local corner = cf * CFrame.new(sx * (L / 2 - 0.1), 0, sz * (w / 2 - 0.1))
			Kit.bit(parent, corner * CFrame.new(0, (hb + hl) / 2, 0), Vector3.new(L * 0.1, hb + hl + 0.1, L * 0.1), steel, Kit.METAL)
			if level >= 4 then
				Kit.glow(parent, corner * CFrame.new(0, hb + hl + 0.08, 0), Vector3.new(L * 0.11, 0.04, L * 0.11), look.Glow)
			end
		end
		-- the strips on the front, either side of the core
		Kit.glow(parent, cf * CFrame.new(sx * L * 0.31, hb * 0.5, w / 2 - 0.03), Vector3.new(L * 0.13, 0.08, 0.08), look.Glow)
	end
	local face = cf * CFrame.new(0, hb * 0.5, w / 2 - 0.02) * CFrame.Angles(0, 0, math.pi / 4)
	Kit.bit(parent, face, Vector3.new(L * 0.2, L * 0.2, 0.08), steel, Kit.METAL)
	Kit.glow(parent, face * CFrame.new(0, 0, 0.05), Vector3.new(L * 0.14, L * 0.14, 0.05), look.Glow)
	if level >= 7 then
		Kit.glow(
			parent,
			cf * CFrame.new(0, hb + hl + 0.04, 0) * CFrame.Angles(0, math.pi / 4, 0),
			Vector3.new(L * 0.13, 0.05, L * 0.13),
			look.Glow
		)
	end
end

---------------------------------------------------------------- finishing

-- Scales every part of `root` about `origin` (positions in origin's frame), light ranges too.
function Kit.scale(root: Instance, origin: CFrame, s: number)
	if s == 1 then
		return
	end
	for _, d in root:GetDescendants() do
		if d:IsA("BasePart") then
			local rel = origin:ToObjectSpace(d.CFrame)
			d.Size = d.Size * s
			d.CFrame = origin * CFrame.new(rel.Position * s) * rel.Rotation
		elseif d:IsA("PointLight") then
			d.Range = d.Range * s
		elseif d:IsA("Attachment") then
			-- (its parent part scales about `origin`: the offset inside it scales too)
			d.CFrame = CFrame.new(d.CFrame.Position * s) * d.CFrame.Rotation
		end
	end
end

-- Mobile finish: no shadows from neon or anything smaller than 4 studs; everything anchored.
function Kit.finish(root: Instance)
	for _, d in root:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			local size = d.Size
			if d.Material == Kit.NEON or math.max(size.X, size.Y, size.Z) < 4 then
				d.CastShadow = false
			end
		end
	end
end

return Kit
