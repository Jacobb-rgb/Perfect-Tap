--[[
	HatchStage: one egg opening posed frame by frame on CapsuleView's
	opening (the owner's clicker-sim video, 2026-10-29; the flow and the
	numbers are UI/HatchFx's). CapsuleController plays it (input, sounds,
	the camera nudge, the HUD and the blur are its); the previews call the
	very same pose(), so a picture shows exactly what the game draws.

	  run = HatchStage.new(args)       the eggs placed, the colours chosen
	  events = HatchStage.pose(run, t) everything at `t` seconds; returns
	                                   what happened since the last call:
	                                   "Charge" (the energy starts),
	                                   "Step1".."Step3" (a crack step),
	                                   "Burst", "Reveal", "Banner" (a
	                                   Legendary / Mythic's), "Fly", "End"
	  HatchStage.clear(refs)           every piece hidden, the golems freed,
	                                   the pooled eggs out of the stage

	Deterministic: no tweens, no clock of its own (the shell pieces and the
	confetti are posed too: Confetti.pose). The stage's camera sits at the
	origin looking along -Z (HatchFx.at / project); the eggs and golems
	face it and get their size by their distance (HatchFx.depthFor), so
	everything moves rigidly (one PivotTo a model a frame).

	V2 (owner 2026-10-30) adds layers, each posed by its own function from
	HatchFx's pure poses (the owner's names in brackets):
	  poseEggs       the entrance, the float, the charge's pulse and shake
	                 (playEggEntrance, playFloatingAnimation)
	  posePlatforms  the glowing platform under each egg
	  poseOrbits     two energy rings round each egg, opposite ways
	                 (playEnergyCharging, with poseMotes and poseAuras)
	  poseMotes      motes rising round the eggs, then streaming into them
	  poseAuras      the glow behind each charging egg, then each golem's aura
	  poseRings, poseBits, the flash   the burst (playEggExplosion)
	  reveal, poseGolems, poseBadges   the golems, their names, "1 in N",
	                 their rarity and bonus (playPetReveal)
	  poseRarity     the best rarity's show: the rays' colour, its pulses, the
	                 banner, Mythic's light (playRarityEffect)
	  "End"          the controller gives the HUD back (playOpeningComplete)
	Everything is pooled (CapsuleView.buildOpening) and hidden again by
	clear(); a cancelled opening is just a clear().
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local BrightTheme = require(Shared.Config.BrightTheme)
local CapsuleConfig = require(Shared.Config.CapsuleConfig)
local GolemConfig = require(Shared.Config.GolemConfig)
local HatchFx = require(script.Parent.HatchFx)
local HatchRig = require(script.Parent.HatchRig)
local HatchWorld = require(script.Parent.HatchWorld)
local Confetti = require(script.Parent.Confetti)
local CapsuleView = require(script.Parent.CapsuleView)
local RevealKit = require(script.Parent.Parent.Effects.RevealKit)

local HatchStage = {}

-- A HUGE golem stands this much bigger than its slot's other golems would (never off the screen).
HatchStage.HugeShare = 1.25

-- The chance under a golem's name: "1 in N", from even odds up the panel's own "70%"
-- (1 / 0.7 rounds to "1 in 1", which would say guaranteed).
function HatchStage.chanceWords(chance: number): string
	return if chance >= 0.5 then BrightTheme.chanceText(chance) else BrightTheme.oneInText(chance)
end

-- The words over a golem's head: its bonus, a HUGE golem's two on one line.
function HatchStage.bonusLine(info: GolemConfig.Golem): string?
	local words = {}
	for _, bonus in GolemConfig.bonuses(info) do
		table.insert(words, HatchFx.bonusText(bonus.Type, bonus.Value, GolemConfig.BonusTypes))
	end
	return if #words > 0 then table.concat(words, ", ") else nil
end

-- How far a golem stands: it fills its slot's height, a HUGE one HugeShare of it, its head and feet on the screen.
function HatchStage.golemDepth(kind: string, height: number, s: HatchFx.Slot): number
	local info = GolemConfig.ById[kind]
	local share = s.GolemH
	if info and info.Huge then
		local room = 2 * math.min(s.Golem.Y - 0.02, 0.9 - s.Golem.Y)
		share = math.max(s.GolemH, math.min(s.GolemH * HatchStage.HugeShare, room))
	end
	return HatchFx.depthFor(height, share)
end

HatchStage.SunSpin = 9 -- degrees a second (Reduce motion: still)
-- A golem's pop at its biggest (HatchFx.golemPose: GolemFrom grown with Back Out, about 1.09): where its
-- pill and the banner make room for it.
HatchStage.PopPeak = 1.1

--[[
	(owner 2026-11-15, his Studio test of the 3D stage: "too bright and overexposed ... reduce the
	bright flashes and particle effects; the eggs and pets clearly visible with all their details")
	How strongly the opening's flat light pieces draw, a share of what they were made with for the
	flat viewport: on the 3D stage the eggs and golems light and glow for real, and the white rings
	crossing them (the orbits, the shockwaves, the puff) and the discs, rays and flash behind them
	only washed them out. Each keeps its moves and its colour, softer; the orbits' sparks and the
	platforms' cores lean less to white. Sparks: the share of the burst's 3D sparks.
]]
HatchStage.Glow = {
	Orbits = 0.55,
	OrbitWhite = 0.3, -- (was 0.6)
	Rings = 0.65,
	Puffs = 0.5,
	Platforms = 0.6,
	PlatformWhite = 0.2, -- (was 0.35)
	Auras = 0.6,
	Blobs = 0.55,
	Sunburst = 0.55,
	Flash = 0.5,
	Sparks = 0.65,
}

export type Args = {
	Refs: CapsuleView.OpenRefs,
	Capsule: string,
	Lucky: boolean, -- the odds the result was rolled at (its "1 in N")
	Kinds: { string }, -- the result's golems, in the server's order
	Eggs: { HatchFx.Record }, -- one pooled egg per golem (the capsule's, with their cracks)
	Fast: boolean, -- Auto
	Reduced: boolean, -- Reduce motion
	Phone: boolean, -- fewer rings
	Target: Vector2, -- where the golems fly (the player on the screen, shares)
	Golem: (kind: string) -> (Model, number, number), -- a golem's model, its height, its pivot over its feet
	Claim: () -> boolean, -- may the flash go off now (RevealKit.takeFlash: the game's one flash gap; false with Reduce motion)
	Wait: (() -> number)?, -- seconds until the next flash may (RevealKit.nextFlashAt): a refused flash waits, at most FlashGap
	Deleted: { [number]: boolean }?, -- the result's golems the player auto-deletes (by index): greyed, they stay
	Waiting: { [number]: boolean }?, -- won past the inventory's hard cap (a Robux pack's, by index): a note under the name
	World: HatchWorld.World?, -- (2026-11-15) the 3D stage in front of the camera (nil: the viewport, the specs and previews)
}

-- The camera of a frame on the 3D stage (HatchStage.pose): its CFrame and FieldOfView, its near clipping
-- plane's distance and how far its focus (the player) is (nil: not known).
export type View = { Space: CFrame, Fov: number, Near: number?, Reach: number? }

type Standing = { Model: Model, Height: number, Root: number, Depth: number, Spot: Vector2, Turn: number, Rig: HatchRig.Rig }

-- A rarity pill's plan for a run: its form ("Full" with the bonus, "Short" the rarity alone, nil none), its x.
type PillPlan = { Form: string?, X: number, Text: number, Set: boolean }

export type Run = {
	Args: Args,
	Refs: CapsuleView.OpenRefs,
	Timeline: HatchFx.Timeline,
	Count: number,
	Special: number?, -- the slot of a Legendary / Mythic (centred, bigger)
	Order: { number }, -- slot -> the result's index
	Kinds: { string }, -- per slot
	Rarities: { string }, -- per slot
	Colors: { Color3 }, -- per slot: its crack colour
	Deleted: { [number]: boolean }, -- per slot: auto-deleted (greyed, DELETED, no flight)
	Waiting: { [number]: boolean }, -- per slot: won but waiting for room ("Waiting: inventory full")
	Marked: boolean, -- two rows, a golem's tag carries a mark (DELETED, a waiting note): HatchStage.marks
	SafeBottom: number, -- the opening's SafeBottom the layout was made for (it settles: laid out again)
	BestRarity: string,
	BestOrder: number,
	Size: Vector2, -- the screen (design units) the layout is for
	Layout: HatchFx.Layout,
	EggDepth: { number },
	Standing: { [number]: Standing },
	Ready: { { Model: Model, Height: number, Root: number, Rig: HatchRig.Rig } }, -- the golems made ahead, by slot
	Tier: HatchFx.Tier, -- the best KEPT golem's rarity cinematic (its Timeline's): an auto-deleted one is never celebrated
	ShowOrder: number, -- that golem's Rarity order (1: none kept)
	ShowRarity: string,
	ShowColor: Color3,
	BestSlot: number, -- the slot of the best kept golem (its pulses, the banner's bonus; 0: none kept)
	BestColor: Color3,
	BannerFit: number?, -- the banner word's size share for this run (measured once at its first frame: no jumps)
	BadgePlan: { [number]: PillPlan }, -- per slot: its pill's form and x, decided once (pillPlan)
	Pieces: { Frame }, -- the confetti this run throws (its Tier's count)
	Bonuses: { [number]: string }, -- per slot: its golem's bonus ("+10% Income"; none: no entry)
	Badged: boolean, -- up to CapsuleView.BadgeSlots golems: a rarity pill over each head
	MotesPer: number, -- motes per egg (fewer for many eggs: the pool is shared)
	OrbitsPer: number, -- energy rings per egg (owner 2026-10-30: the full show on phones too)
	EggPoses: { [number]: HatchFx.EggPose }, -- each egg's pose this frame (its orbits and motes follow it)
	Fired: { [string]: boolean },
	FlashFrom: number?, -- t when the burst's flash went off (nil: not yet / none)
	FlashRetry: number?, -- t when a refused flash asks again (it waited for the shared gap)
	Spin: number, -- the sunburst's turn
	Last: number, -- the last pose's t
	World: HatchWorld.World?, -- the 3D stage (nil: the viewport)
	Holder: Instance, -- where the eggs and golems stand (the 3D stage's holder, or the viewport)
	Farthest: number, -- the farthest model this frame (stage depth: the backdrop stays behind it)
}

-- The chance a golem had in this result: the odds it was rolled at (Triple Lucky's if it ran).
function HatchStage.chance(capsuleId: string, lucky: boolean, kind: string): number
	for _, line in CapsuleConfig.odds(capsuleId, lucky) do
		if line.Golem == kind then
			return line.Chance
		end
	end
	return 0
end

--[[
	How much room the marks need when tags of two rows carry some
	(HatchFx.Marks; nil: none): the tallest tag under a golem's feet in each
	row (its name, its "1 in N" and its mark, as CapsuleView.setTag builds
	them; a tag beside the Auto button may need two lines for its name and
	its note) and the safe bottom (above a phone's home indicator: the
	opening's SafeBottom), as shares of the screen's height.
]]
function HatchStage.marks(run: Run): HatchFx.Marks?
	if not run.Marked then
		return nil
	end
	local o = run.Refs
	local height = math.max(1, o.Size.Y)
	local aspect = o.Size.X / height
	-- (a tag beside the Auto button may need two lines, its name's and its note's: the second row's
	-- first golem of a PC Open 10, its column reaching over the button at the bottom left; on touch
	-- the button sits top left)
	local function beside(slot: number): boolean
		if o.Touch or not o.AutoHolder.Visible or slot <= 5 then
			return false
		end
		local x, dx = HatchFx.rowX(slot, run.Count, aspect)
		local left = (x - dx * 0.48) * o.Size.X
		for _, keep in o.AutoKeep do
			if left < keep.Max.X then
				return true
			end
		end
		return false
	end
	local function tagOf(slot: number, fit: number): number
		local two = beside(slot)
		local lines = if two then 2 else 1
		local small = math.max(CapsuleView.TagMin, math.floor(fit * HatchFx.ChanceShare + 0.5))
		local note = (if two then 2 else 1) * (CapsuleView.TagMin + 2) + 10
		local mark = if run.Deleted[slot] then 30 elseif run.Waiting[slot] then note else 0
		return (4 + lines * (fit + 2) + small + 6 + mark) / height
	end
	local top, low = 0, 0
	for slot = 1, run.Count do
		local fit = if run.Special == slot then 26 else 22
		if slot <= 5 then
			top = math.max(top, tagOf(slot, fit))
		else
			low = math.max(low, tagOf(slot, fit))
		end
	end
	return { Top = top, Low = low, Floor = 1 - (o.SafeBottom + 6) / height }
end

local function relayout(run: Run)
	local size = run.Refs.Size
	run.Size = size
	run.SafeBottom = run.Refs.SafeBottom
	local aspect = size.X / math.max(1, size.Y)
	run.BannerFit = nil -- (measured again for the new screen)
	table.clear(run.BadgePlan) -- (and the pills)
	run.Layout = HatchFx.layout(run.Count, aspect, run.Special, HatchStage.marks(run))
	-- (a screen too short for the second row's marks even with the smallest golems: said, as setTag's
	-- UnderAuto; the specs hold it never is)
	run.Refs.Gui:SetAttribute("MarksOverrun", run.Layout.Overrun)
	for slot, rec in run.Args.Eggs do
		local s = run.Layout.Slots[slot]
		if s then
			run.EggDepth[slot] = HatchFx.depthFor(rec.Height, s.EggH)
		end
	end
end

function HatchStage.new(args: Args): Run
	local o = args.Refs
	local n = math.clamp(#args.Kinds, 1, CapsuleView.StageTags)
	local best = CapsuleView.best(args.Kinds) or args.Kinds[1]
	local bestOrder = GolemConfig.order(best)
	local golem = GolemConfig.ById[best]
	local bestRarity = if golem then golem.Rarity else "Common"
	local bestIndex = table.find(args.Kinds, best) or 1
	local order, special = HatchFx.arrange(n, bestIndex, bestOrder)
	-- (the show: the best golem the player KEEPS; auto-deleted ones are never celebrated)
	local kept: { string } = {}
	for i, kind in args.Kinds do
		if not (args.Deleted and args.Deleted[i]) then
			table.insert(kept, kind)
		end
	end
	local show = CapsuleView.best(kept)
	local showOrder = if show then GolemConfig.order(show) else 1
	local showInfo = if show then GolemConfig.ById[show] else nil
	local showRarity = if showInfo then showInfo.Rarity else "Common"
	local showIndex = if show then table.find(args.Kinds, show) else nil
	local timeline = HatchFx.timeline(showOrder, n, args.Fast, args.Reduced)
	local motes = if n <= 3 then 8 elseif n <= 5 then 5 else 3
	local run: Run = {
		Args = args,
		Refs = o,
		Timeline = timeline,
		Count = n,
		Special = special,
		Order = order,
		Kinds = {},
		Rarities = {},
		Colors = {},
		Deleted = {},
		Waiting = {},
		Marked = false,
		SafeBottom = o.SafeBottom,
		BestRarity = bestRarity,
		BestOrder = bestOrder,
		Size = o.Size,
		Layout = HatchFx.layout(n, 16 / 9, special),
		EggDepth = {},
		Standing = {},
		Ready = {},
		Tier = timeline.Tier,
		ShowOrder = showOrder,
		ShowRarity = showRarity,
		ShowColor = BrightTheme.crackColour(showRarity),
		BestSlot = if showIndex then table.find(order, showIndex) or 0 else 0,
		BestColor = BrightTheme.crackColour(bestRarity),
		BannerFit = nil,
		BadgePlan = {},
		Pieces = table.move(o.Confetti, 1, math.clamp(timeline.Tier.Confetti, 0, #o.Confetti), 1, {}),
		Bonuses = {},
		Badged = n <= CapsuleView.BadgeSlots,
		-- (the 3D stage streams real motes into the eggs: HatchWorld.energy)
		MotesPer = if args.World then 0 else math.min(motes, math.floor(#o.Motes / n)),
		OrbitsPer = HatchFx.OrbitCount,
		EggPoses = {},
		Fired = {},
		FlashFrom = nil,
		FlashRetry = nil,
		Spin = 0,
		Last = 0,
		World = args.World,
		Holder = if args.World then args.World.Holder else o.Stage,
		Farthest = 0,
	}
	for slot = 1, n do
		local kind = args.Kinds[order[slot]]
		local info = GolemConfig.ById[kind]
		run.Kinds[slot] = kind
		run.Rarities[slot] = if info then info.Rarity else "Common"
		run.Colors[slot] = BrightTheme.crackColour(run.Rarities[slot])
		run.Deleted[slot] = args.Deleted ~= nil and args.Deleted[order[slot]] == true
		run.Waiting[slot] = args.Waiting ~= nil and args.Waiting[order[slot]] == true
		local bonus = if info then HatchStage.bonusLine(info) else nil
		if bonus then
			run.Bonuses[slot] = bonus
		end
		-- (two rows: a top-row mark hangs toward the second row's golems, a second-row one toward the
		-- screen's safe bottom)
		if n > 5 and (run.Deleted[slot] or run.Waiting[slot]) then
			run.Marked = true
		end
	end
	relayout(run)
	-- the blobs in the best colour, the shell pieces in each egg's (and white)
	local bestColor = BrightTheme.crackColour(bestRarity)
	for _, blob in o.Blobs do
		for _, disc in blob:GetChildren() do
			if disc:IsA("Frame") then
				disc.BackgroundColor3 = bestColor
			end
		end
	end
	-- (each egg's pieces in its own colour: poseBits hands every egg a block of `per` shards)
	local per = math.max(1, math.floor(#o.Shards / n))
	for i, piece in o.Shards do
		local c = run.Colors[math.min(n, (i - 1) // per + 1)]
		piece.BackgroundColor3 = if i % 3 == 0 then Color3.new(1, 1, 1) else c
	end
	for _, rec in args.Eggs do
		rec.Model.Parent = nil
	end
	HatchStage.dress(run)
	return run
end

-- The confetti's own colours (Confetti.build's), put back between openings.
local function confettiColor(i: number): Color3
	return Confetti.Colors[(i - 1) % #Confetti.Colors + 1]
end

--[[
	(V2) The best rarity's colours on the pooled pieces of a new run: the
	sunburst (soft white; a Common's to an Epic's core lightly tinted;
	Legendary golden rays, Mythic rainbow rays), the confetti (Legendary
	gold, Mythic a rainbow, else its own), the banner's word and its sub
	line (the best golem's bonus).
]]
function HatchStage.dress(run: Run)
	local o = run.Refs
	local tier = run.Tier
	local rarity = run.ShowRarity
	local white = Color3.new(1, 1, 1)
	local tint = if rarity == "Common" then white else run.ShowColor:Lerp(white, if tier.Rays then 0.15 else 0.6)
	for i, piece in o.Sunburst:GetChildren() do
		if piece:IsA("Frame") then
			if piece.Name == "Glow" or piece.Name == "Core" then
				piece.BackgroundColor3 = tint
			elseif tier.Rays and rarity == "Mythic" then
				piece.BackgroundColor3 = Color3.fromHSV((i / 16) % 1, 0.55, 1)
			else
				piece.BackgroundColor3 = if tier.Rays then tint else white
			end
		end
	end
	local gold = { Color3.fromRGB(255, 214, 64), Color3.fromRGB(255, 240, 170), Color3.fromRGB(255, 170, 30), white }
	for i, piece in o.Confetti do
		if rarity == "Legendary" then
			piece.BackgroundColor3 = gold[(i - 1) % #gold + 1]
		elseif rarity == "Mythic" then
			piece.BackgroundColor3 = Color3.fromHSV((i * 0.13) % 1, 0.65, 1)
		else
			piece.BackgroundColor3 = confettiColor(i)
		end
	end
	local word = tier.Banner
	if word then
		CapsuleView.setBanner(o, word, run.Bonuses[run.BestSlot], rarity)
	end
end

-- Every piece hidden, the golems freed, the pooled eggs out of the stage (between two openings;
-- `world`: the 3D stage's too, its particles stopped).
function HatchStage.clear(o: CapsuleView.OpenRefs, golems: { Model }?, world: HatchWorld.World?)
	local holders: { Instance } = { o.Stage }
	if world then
		table.insert(holders, world.Holder)
		HatchWorld.clear(world)
	end
	for _, holder in holders do
		for _, child in holder:GetChildren() do
			if child:GetAttribute("Pooled") == true then
				child.Parent = nil
			elseif child:IsA("Model") then
				child:Destroy()
			end
		end
	end
	if golems then
		for _, model in golems do
			model:Destroy()
		end
	end
	for _, tag in o.Tags do
		tag.Frame.Visible = false
	end
	for i, list in o.Rings do
		for _, ring in list do
			ring.Visible = false
		end
		o.Puffs[i].Visible = false
	end
	for _, blob in o.Blobs do
		blob.Visible = false
	end
	for _, piece in o.Shards do
		piece.Visible = false
	end
	for _, piece in o.Confetti do
		piece.Visible = false
	end
	o.Sunburst.Visible = false
	o.Flash.BackgroundTransparency = 1
	o.Stage.ImageTransparency = 0
	-- (V2) the platforms, orbits, motes, auras, pills and the banner; the stage's own light back
	for i, platform in o.Platforms do
		platform.Visible = false
		for _, ring in o.Orbits[i] do
			ring.Visible = false
		end
		o.Auras[i].Visible = false
	end
	for _, mote in o.Motes do
		mote.Visible = false
	end
	for _, badge in o.Badges do
		badge.Frame.Visible = false
	end
	o.Banner.Frame.Visible = false
	o.Stage.Ambient = CapsuleView.StageAmbient
	o.Stage.LightColor = CapsuleView.StageLight
	for i, piece in o.Confetti do
		piece.BackgroundColor3 = confettiColor(i)
	end
end

-- An auto-deleted golem: every part a stone grey (its shape stays; never see-through).
function HatchStage.grey(model: Model)
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			local c = d.Color
			local v = 0.3 * c.R + 0.59 * c.G + 0.11 * c.B
			local g = 0.28 + 0.42 * v
			d.Color = Color3.new(g, g, math.min(1, g * 1.04))
			if d.Material == Enum.Material.Neon then
				d.Material = Enum.Material.SmoothPlastic
			end
		end
	end
end

-- The golems of a run (the controller frees them when it ends).
function HatchStage.golems(run: Run): { Model }
	local out: { Model } = {}
	for _, g in run.Standing do
		table.insert(out, g.Model)
	end
	return out
end

--[[
	A model's pose (stage space, HatchFx's camera at the origin): on the 3D
	stage through the camera (HatchWorld.place), in the viewport as it is;
	`top` / `bottom`: an egg's halves at the burst. On the 3D stage a pose
	outside this frame's band (HatchWorld.begin: its middle past Most studs
	from the camera, or its nearest part, by its rig's Reach, nearer than
	Least; an egg coming in small, a golem growing out of its egg: their
	size comes from their distance; the stage at a wide view) is drawn that
	much smaller (or bigger) at the band's edge instead: on the same ray, so
	the same on the screen, never cut by the camera's near plane, never
	behind the backdrop or the player (the near side wins). `free`: a golem
	flying to the player goes as far as its flight takes it.
]]
local function place(run: Run, rig: HatchRig.Rig, cf: CFrame, top: CFrame?, bottom: CFrame?, free: boolean?)
	local world = run.World
	local depth = -cf.Position.Z
	if world then
		-- (in the world's studs: its middle `live` away, its nearest part `live - reach`, both times `size`)
		local live = depth * world.DepthK
		local size = 1
		if not free and live > world.Most then
			size = world.Most / live
		end
		local room = live - rig.Reach
		if room > 1e-3 and room * size < world.Least then
			size = world.Least / room
		end
		local at, up, down = cf, top, bottom
		if size ~= 1 then
			at = cf - cf.Position + cf.Position * size
			up = if top then top - top.Position + top.Position * size else nil
			down = if bottom then bottom - bottom.Position + bottom.Position * size else nil
			depth *= size
		end
		HatchWorld.place(world, rig, at, up, down, size)
	else
		HatchRig.place(rig, cf, top, bottom)
	end
	run.Farthest = math.max(run.Farthest, depth)
end

-- An egg's middle at its place now (stage space): its slot, its rise and bob, its depth.
local function eggMiddle(run: Run, slot: number, aspect: number): (Vector3, number)
	local s = run.Layout.Slots[slot]
	local pose = run.EggPoses[slot]
	local drop = if pose and pose.Shown then pose.Drop else 0
	local scale = if pose and pose.Shown then pose.Scale else 1
	local depth = run.EggDepth[slot] / scale
	return HatchFx.at(s.Egg.X, s.Egg.Y + drop, depth, aspect), depth
end

local function poseEggs(run: Run, t: number, aspect: number)
	local tl = run.Timeline
	for slot, rec in run.Args.Eggs do
		local s = run.Layout.Slots[slot]
		if not s then
			continue
		end
		local pose = HatchFx.eggPose(t, tl, slot, slot == run.Special)
		run.EggPoses[slot] = pose
		if pose.Shown then
			if rec.Model.Parent ~= run.Holder then
				rec.Model.Parent = run.Holder
			end
			-- (painted first: a crack running out or a chip flying moves its part in the egg's frame, which
			-- the pose below puts in place)
			HatchFx.paintEgg(rec, pose, run.Rarities[slot], t, tl)
			-- (bigger by coming closer; it rises and bobs (Drop); it rocks about its foot; it faces the
			-- camera, turned a little to the middle, and turns (Yaw))
			local middle = eggMiddle(run, slot, aspect)
			local foot = middle + Vector3.new(0, rec.Foot - rec.Mid, 0)
			local cf = CFrame.new(foot)
				* CFrame.Angles(0, 0, pose.Roll)
				* CFrame.new(0, -rec.Foot, 0)
				* CFrame.Angles(0, math.pi + (0.5 - s.Egg.X) * 0.5 + pose.Yaw, 0)
			-- (2026-11-15: the burst: its halves fly apart in the egg's own frame, glowing, fading)
			local top, bottom
			if pose.Break >= 0 then
				top, bottom = HatchFx.halves(pose.Break, rec.Height, if slot % 2 == 0 then -1 else 1)
			end
			place(run, rec.Rig, cf, top, bottom)
		elseif rec.Model.Parent then
			rec.Model.Parent = nil
		end
	end
end

local function poseRings(run: Run, t: number)
	local tl = run.Timeline
	local o = run.Refs
	local size = run.Size
	local rings = if run.Count > 3 and run.Args.Phone then 1 else HatchFx.RingCount
	for slot = 1, run.Count do
		local s = run.Layout.Slots[slot]
		local center = Vector2.new(s.Egg.X * size.X, s.Egg.Y * size.Y)
		local eggPx = s.EggH * size.Y
		-- (RevealKit's shockwave rings, thin and white round each egg; the best golem's slot: its
		-- rarity's energy pulses at the reveal, in its colour, round the golem: HatchFx.pulseU)
		for j, ring in o.Rings[slot] do
			local u = if j <= rings then HatchFx.ringU(t, tl, j) else -1
			local pu = if slot == run.BestSlot and not (u >= 0 and u < 1) then HatchFx.pulseU(t, tl, j) else -1
			if pu >= 0 and pu < 1 and s then
				local golemPx = s.GolemH * size.Y
				ring.Position = UDim2.fromOffset(s.Golem.X * size.X, s.Golem.Y * size.Y)
				ring.Size = UDim2.fromOffset(golemPx, golemPx)
				RevealKit.poseRing(ring, pu, HatchFx.crackColor(run.ShowRarity, t, j / 3, 0), {
					From = 0.55,
					Grow = 1.5,
					Thickness = math.max(3, golemPx * 0.022),
					Alpha = HatchStage.Glow.Rings, -- (they cross the golem too)
				})
				continue
			end
			ring.Position = UDim2.fromOffset(center.X, center.Y)
			ring.Size = UDim2.fromOffset(eggPx, eggPx)
			RevealKit.poseRing(ring, u, Color3.new(1, 1, 1), {
				From = HatchFx.RingFrom,
				Grow = HatchFx.RingGrow,
				Thickness = math.max(3, eggPx * 0.016),
				Alpha = HatchStage.Glow.Rings,
			})
		end
		-- the puff: with the rings, and again (bigger) at the burst
		local puffK, puffAlpha = HatchFx.puffAt(t - tl.Rings)
		if not tl.Reduced then
			local burstK, burstAlpha = HatchFx.puffAt(t - tl.Burst)
			if burstAlpha < 1 then
				-- (bigger at the burst; a batch of many: smaller, they would wash the screen white)
				puffK, puffAlpha = burstK * (if run.Count > 3 then 0.9 else 1.3), burstAlpha
			end
		end
		local puff = o.Puffs[slot]
		puff.Visible = puffAlpha < 1
		if puff.Visible then
			puff.Position = UDim2.fromOffset(center.X, center.Y)
			puff.Size = UDim2.fromOffset(eggPx * puffK, eggPx * puffK)
			for _, disc in puff:GetChildren() do
				if disc:IsA("Frame") then
					disc.BackgroundTransparency = 1 - (1 - puffAlpha) * HatchStage.Glow.Puffs
				end
			end
		end
	end
end

-- (V2) The soft white-blue the platforms and motes glow in before the charge colours them.
HatchStage.Neutral = Color3.fromRGB(205, 232, 255)

-- An egg's energy colour at `t` (its golem's rarity: the cracks'; Mythic a moving rainbow) from the
-- soft neutral as the charge grows (so nothing tells the rarity before the cracks do).
local function energyOf(run: Run, slot: number, t: number, along: number): Color3
	local charge = HatchFx.chargeAt(t, run.Timeline)
	local c = HatchFx.crackColor(run.Rarities[slot], t, along, 0)
	return if charge >= 1 or t >= run.Timeline.Burst then c else HatchStage.Neutral:Lerp(c, charge)
end

-- An egg's middle on the screen now (design units) and its height there: its place, its rise and bob.
local function eggOnScreen(run: Run, slot: number): (Vector2, number)
	local s = run.Layout.Slots[slot]
	local pose = run.EggPoses[slot]
	local drop = if pose and pose.Shown then pose.Drop else 0
	local scale = if pose and pose.Shown then pose.Scale else 1
	return Vector2.new(s.Egg.X * run.Size.X, (s.Egg.Y + drop) * run.Size.Y), s.EggH * run.Size.Y * scale
end

-- (V2) The glowing platform under each egg: it grows in with its egg, glows with the charge, flares at the burst.
local function posePlatforms(run: Run, t: number, aspect: number)
	local o = run.Refs
	local size = run.Size
	for slot, platform in o.Platforms do
		local s = run.Layout.Slots[slot]
		local strength, k = 0, 1
		if s and slot <= run.Count then
			strength, k = HatchFx.platformAt(t, run.Timeline, slot)
		end
		platform.Visible = strength > 0.01
		if not platform.Visible then
			continue
		end
		local width = s.EggH * size.Y * 0.78 * k -- (an Open 3's overlapping eggs: their platforms only touch)
		-- (at its egg's feet where it rests: the egg rises into it and floats over it)
		local rec = run.Args.Eggs[slot]
		local y = (s.Egg.Y + s.EggH * 0.4) * size.Y
		if rec and run.EggDepth[slot] then
			local middle = HatchFx.at(s.Egg.X, s.Egg.Y, run.EggDepth[slot], aspect)
			y = HatchFx.project(middle + Vector3.new(0, rec.Foot - rec.Mid, 0), aspect).Y * size.Y
		end
		platform.Position = UDim2.fromOffset(s.Egg.X * size.X, y)
		platform.Size = UDim2.fromOffset(width, width * 0.26)
		local color = energyOf(run, slot, t, 0.5)
		local outer = platform:FindFirstChild("Outer")
		local core = platform:FindFirstChild("Core")
		local glow = strength * HatchStage.Glow.Platforms
		if outer and outer:IsA("Frame") then
			outer.BackgroundColor3 = color
			outer.BackgroundTransparency = 1 - 0.9 * glow
			local rim = outer:FindFirstChild("Rim")
			if rim and rim:IsA("UIStroke") then
				rim.Color = color
				rim.Thickness = math.max(2, width * 0.012)
				rim.Transparency = 1 - 0.75 * glow
			end
		end
		if core and core:IsA("Frame") then
			core.BackgroundColor3 = color:Lerp(Color3.new(1, 1, 1), HatchStage.Glow.PlatformWhite)
			core.BackgroundTransparency = 1 - 0.85 * glow
		end
	end
end

-- (V2) Two energy rings orbiting each charging egg (opposite ways, faster and faster); they fly apart at the burst.
local function poseOrbits(run: Run, t: number)
	local o = run.Refs
	local tl = run.Timeline
	for slot, list in o.Orbits do
		for j, ring in list do
			local strength, turn, k = 0, 0, 1
			if slot <= run.Count and j <= run.OrbitsPer then
				strength, turn, k = HatchFx.orbitAt(t, tl, slot, j)
			end
			ring.Visible = strength > 0.01
			if not ring.Visible then
				continue
			end
			local center, eggPx = eggOnScreen(run, slot)
			local d = eggPx * k
			local charge = HatchFx.chargeAt(t, tl)
			local color = energyOf(run, slot, t, j / 2)
			ring.Position = UDim2.fromOffset(center.X, center.Y)
			ring.Size = UDim2.fromOffset(d, d)
			ring.Rotation = turn
			local glow = strength * HatchStage.Glow.Orbits
			local line = ring:FindFirstChild("Line")
			if line and line:IsA("UIStroke") then
				line.Color = color
				line.Thickness = math.max(2, eggPx * (0.008 + 0.01 * charge))
				line.Transparency = 1 - glow
			end
			local spark = ring:FindFirstChild("Spark")
			if spark and spark:IsA("Frame") then
				spark.BackgroundColor3 = color:Lerp(Color3.new(1, 1, 1), HatchStage.Glow.OrbitWhite)
				spark.BackgroundTransparency = 1 - glow
			end
		end
	end
end

-- (V2) The motes: a few rising round each floating egg, then streaming into it while it charges.
local function poseMotes(run: Run, t: number)
	local o = run.Refs
	local tl = run.Timeline
	local per = run.MotesPer
	for i, mote in o.Motes do
		local slot = (i - 1) // math.max(1, per) + 1
		local k = (i - 1) % math.max(1, per) + 1
		local shown, x, y, share, strength = false, 0, 0, 0, 0
		if per > 0 and slot <= run.Count then
			shown, x, y, share, strength = HatchFx.moteAt(t, tl, slot, k, per)
		end
		mote.Visible = shown and strength > 0.02
		if not mote.Visible then
			continue
		end
		local center, eggPx = eggOnScreen(run, slot)
		local d = math.max(4, eggPx * share)
		mote.Position = UDim2.fromOffset(center.X + x * eggPx, center.Y + y * eggPx)
		mote.Size = UDim2.fromOffset(d, d)
		mote.BackgroundColor3 = energyOf(run, slot, t, k / per):Lerp(Color3.new(1, 1, 1), 0.3)
		mote.BackgroundTransparency = 1 - strength
	end
end

-- (V2) The glow behind each charging egg, then the soft aura behind each golem (its rarity's colour).
local function poseAuras(run: Run, t: number)
	local o = run.Refs
	local tl = run.Timeline
	local size = run.Size
	for slot, aura in o.Auras do
		local strength = if slot <= run.Count then HatchFx.auraAt(t, tl, slot) else 0
		if run.Deleted[slot] and t >= tl.Reveal then
			strength = 0 -- (an auto-deleted golem: greyed, no glow)
		end
		aura.Visible = strength > 0.01
		if not aura.Visible then
			continue
		end
		local s = run.Layout.Slots[slot]
		local center: Vector2, px: number, color: Color3
		if t < tl.Reveal then
			local eggPx
			center, eggPx = eggOnScreen(run, slot)
			px = eggPx * 1.35
			color = energyOf(run, slot, t, 0.3)
		else
			center = Vector2.new(s.Golem.X * size.X, s.Golem.Y * size.Y)
			px = s.GolemH * size.Y * 1.3
			color = HatchFx.crackColor(run.Rarities[slot], t, 0.3, 0)
		end
		aura.Position = UDim2.fromOffset(center.X, center.Y)
		aura.Size = UDim2.fromOffset(px, px)
		for _, disc in aura:GetChildren() do
			if disc:IsA("Frame") then
				local j = tonumber(string.sub(disc.Name, 5)) or 1
				disc.BackgroundColor3 = color
				disc.BackgroundTransparency = 1 - (0.1 + 0.08 * j) * strength * HatchStage.Glow.Auras
			end
		end
	end
end

local function poseBlobs(run: Run, t: number)
	local tl = run.Timeline
	local o = run.Refs
	local size = run.Size
	local strength = HatchFx.blobsAt(t, tl)
	for i, blob in o.Blobs do
		blob.Visible = strength > 0
		if strength > 0 then
			local a = i * 1.7 + (if tl.Reduced then 0 else t * 0.5)
			local x = 0.5 + 0.28 * math.cos(a) * (if i % 2 == 0 then 1 else 0.8)
			local y = 0.5 + 0.2 * math.sin(a * 1.3)
			blob.Position = UDim2.fromOffset(x * size.X, y * size.Y)
			for _, disc in blob:GetChildren() do
				if disc:IsA("Frame") then
					local j = tonumber(string.sub(disc.Name, 5)) or 1
					disc.BackgroundTransparency = 1 - (0.14 + 0.07 * j) * strength * HatchStage.Glow.Blobs
					if run.BestRarity == "Mythic" then
						disc.BackgroundColor3 = HatchFx.crackColor("Mythic", t, i / #o.Blobs, 0)
					end
				end
			end
		end
	end
end

-- A golem's 3/4 look: turned a little toward the middle, the middle one a little to its left.
local function turnOf(spot: Vector2): number
	return (spot.X - 0.5) * 0.45 + (if math.abs(spot.X - 0.5) < 0.01 then HatchFx.Turn else 0)
end

--[[
	Every standing golem's name under its feet, "1 in N" in the rarity's
	colour (nothing else; DELETED when auto-deleted, "Waiting: inventory
	full" for a won golem past the inventory's hard cap): at the reveal and
	again when the screen changes mid-opening (the golems moved).
]]
local function placeTags(run: Run, aspect: number)
	local o = run.Refs
	local size = run.Size
	local args = run.Args
	for slot, standing in run.Standing do
		local kind = run.Kinds[slot]
		local s = run.Layout.Slots[slot]
		local info = GolemConfig.ById[kind]
		local feet = HatchFx.at(standing.Spot.X, standing.Spot.Y, standing.Depth, aspect) - Vector3.new(0, standing.Height / 2, 0)
		local under = HatchFx.project(feet, aspect)
		CapsuleView.setTag(
			o,
			slot,
			if info then info.Name else kind,
			HatchStage.chanceWords(HatchStage.chance(args.Capsule, args.Lucky, kind)),
			run.Colors[slot],
			Vector2.new(under.X * size.X, under.Y * size.Y + 4),
			s.Text,
			-- (the name fits between its neighbours. The big middle one of two rows stands well under
			-- the top row's names: the room of one and a half. Of one row it stands only a little
			-- lower than its neighbours: its own column, a long name on two lines; its neighbours'
			-- too where one line won't fit at the text floor)
			run.Layout.Spacing
				* size.X
				* (if slot == run.Special and run.Count > 5 then 1.5 else 0.96),
			run.Deleted[slot],
			run.Waiting[slot],
			run.Layout.Spacing * size.X * 0.96, -- (a note never wider than the golems' pitch)
			if run.Count > 5 then nil elseif slot == run.Special then s.Text else CapsuleView.TagMin
		)
	end
end

-- The names placed again (the Auto button showed or hid: they step aside for it only while it shows).
function HatchStage.retag(run: Run)
	table.clear(run.BadgePlan) -- (the pills decide again: the Auto button showed or hid)
	if next(run.Standing) ~= nil then
		placeTags(run, run.Size.X / math.max(1, run.Size.Y))
	end
end

-- The golems are made ahead, one a frame while the eggs charge: ten at the reveal would all fall on one frame.
-- (2026-11-15) On the 3D stage each is made a stage model (anchored, out of the way) and small: at most
-- HatchWorld.GolemScale of its size, smaller where it would rest further than GolemDepth.
local function makeAhead(run: Run)
	local slot = #run.Ready + 1
	if slot <= run.Count then
		local kind = run.Kinds[slot]
		local model, height, root = run.Args.Golem(kind)
		if run.World then
			HatchRig.prepare(model)
			local s = run.Layout.Slots[slot]
			local depth = if s then HatchStage.golemDepth(kind, height, s) else 1
			local k = math.min(HatchWorld.GolemScale, HatchWorld.GolemDepth / math.max(0.01, depth))
			HatchRig.scale(model, k)
			model:SetAttribute("StageScale", k)
			height *= k
			root *= k
		end
		run.Ready[slot] = { Model = model, Height = height, Root = root, Rig = HatchRig.new(model) }
	end
end

local function reveal(run: Run, aspect: number)
	while #run.Ready < run.Count do -- (a skip came before they were all ready)
		makeAhead(run)
	end
	for slot = 1, run.Count do
		local kind = run.Kinds[slot]
		local s = run.Layout.Slots[slot]
		local ready = run.Ready[slot]
		local model, height, root = ready.Model, ready.Height, ready.Root
		run.Standing[slot] = {
			Model = model,
			Height = height,
			Root = root,
			Depth = HatchStage.golemDepth(kind, height, s),
			Spot = s.Golem,
			Turn = turnOf(s.Golem),
			Rig = ready.Rig,
		}
		if run.Deleted[slot] then
			HatchStage.grey(model)
		end
	end
	placeTags(run, aspect)
end

-- The golems' fade at the end of their flight (the stage's ImageTransparency, 0 seen .. 1 gone):
-- from FlightFade of the way on, eased in and out, gone as they reach the player.
HatchStage.FlightFade = 0.55
function HatchStage.flightFade(t: number, tl: HatchFx.Timeline): number
	if t < tl.Fly then
		return 0
	end
	local k = math.clamp((t - tl.Fly) / math.max(0.01, tl.Times.Fly), 0, 1)
	local x = math.clamp((k - HatchStage.FlightFade) / (1 - HatchStage.FlightFade), 0, 1)
	return x * x * (3 - 2 * x)
end

local function poseGolems(run: Run, t: number, aspect: number)
	local tl = run.Timeline
	local o = run.Refs
	for slot, g in run.Standing do
		local pose = HatchFx.golemPose(t, tl, slot)
		local tag = o.Tags[slot]
		if not pose.Shown then
			g.Model.Parent = nil
			tag.Frame.Visible = false
			continue
		end
		local spot, depth = HatchFx.flyTo(g.Spot, g.Depth / pose.Scale, run.Args.Target, pose.Fly)
		local spin = pose.Spin
		if run.Deleted[slot] then
			-- auto-deleted: it never flies to the player; it shrinks away where it stood
			spot, depth, spin = g.Spot, g.Depth / pose.Scale * (1 + 5 * pose.Fly * pose.Fly), 0
		end
		local middle = HatchFx.at(spot.X, spot.Y, depth, aspect) + Vector3.new(0, g.Height * pose.Lift, 0)
		-- (scaled by its pop round its pivot: the rig keeps its parts' places, so the size comes from the
		-- distance, as before: bigger by coming closer)
		place(
			run,
			g.Rig,
			CFrame.new(middle + Vector3.new(0, g.Root - g.Height / 2, 0)) * CFrame.Angles(0, math.pi + g.Turn + spin, 0),
			nil,
			nil,
			pose.Fly > 0
		)
		if g.Model.Parent ~= run.Holder then
			g.Model.Parent = run.Holder
		end
		tag.Frame.Visible = pose.Name < 1
		if tag.Frame.Visible then
			for _, label in { tag.Name, tag.Chance } do
				label.TextTransparency = pose.Name
				local edge = label:FindFirstChild("Edge")
				if edge and edge:IsA("UIStroke") then
					edge.Transparency = pose.Name
				end
			end
			CapsuleView.fadeMarks(tag, pose.Name) -- (DELETED and the waiting note fade with the name)
		end
	end
	-- (Reduce motion: the golems fade in and out; else, 2026-11-15, owner: "no sudden transitions": the
	-- golems no longer vanish at a quarter of their size when the flight ends; they melt into the
	-- player over its last part)
	local fade = if tl.Reduced then (if t < tl.Burst then 0 else HatchFx.golemPose(t, tl, 1).Fade) else HatchStage.flightFade(t, tl)
	if run.World then
		-- (the 3D stage: each golem's parts fade, locally: their own see-through untouched; the
		-- cartoon look's outline, a Highlight, with them)
		for _, g in run.Standing do
			HatchRig.fade(g.Rig, fade)
			local outline = g.Model:FindFirstChildOfClass("Highlight")
			if outline then
				outline.OutlineTransparency = fade
			end
		end
	else
		-- (the viewport: the golems fade with the whole stage; the eggs fade part by part)
		o.Stage.ImageTransparency = fade
	end
end

local function poseSunburst(run: Run, t: number, dt: number)
	local o = run.Refs
	local sun = HatchFx.sunburstAt(t, run.Timeline)
	o.Sunburst.Visible = sun > 0
	if sun <= 0 then
		return
	end
	if not run.Timeline.Reduced then
		run.Spin += dt * HatchStage.SunSpin
	end
	o.Sunburst.Rotation = run.Spin
	local rays = run.Tier.Rays -- (V2: a Legendary's golden rays, a Mythic's rainbow ones: stronger)
	local mythic = rays and run.ShowRarity == "Mythic"
	for i, piece in o.Sunburst:GetChildren() do
		if piece:IsA("Frame") then
			local base = if piece.Name == "Glow" then 0.55 elseif rays and piece.Name ~= "Core" then 0.2 else 0.35
			piece.BackgroundTransparency = 1 - (1 - base) * sun * HatchStage.Glow.Sunburst
			if mythic and piece.Name ~= "Glow" and piece.Name ~= "Core" then
				piece.BackgroundColor3 = Color3.fromHSV((i / 16 + t * 0.2) % 1, 0.55, 1)
			end
		end
	end
end

--[[
	(V2) Each standing golem's rarity pill over its head (openings of up to
	BadgeSlots): its rarity and its bonus, fading with its name; none for
	an auto-deleted golem, nor for the best one when the banner says its
	rarity (its bonus is the banner's sub line). While the Auto button
	shows, a pill steps aside for it like the names (CapsuleView.stepAside,
	within its column); where it still would not clear it, the rarity
	alone; where not even that, none.
]]
--[[
	A pill's plan for the run, decided ONCE (review 2026-11-06: never frame by frame from the bob: it
	swapped forms and jumped): the form and x that clear the Auto button over the whole range its
	bottom moves through (from the moment it shows in its pop, its overshoot, its bob), as one tall
	row. Made again when the screen or the Auto button changes (relayout, retag).
]]
local function pillPlan(run: Run, slot: number, aspect: number): PillPlan
	local o = run.Refs
	local size = run.Size
	local g = run.Standing[slot]
	local s = run.Layout.Slots[slot]
	local text = math.max(CapsuleView.TagMin, math.floor(s.Text * 0.62 + 0.5))
	local rarity = run.Rarities[slot]
	local pitch = run.Layout.Spacing * size.X * 0.96
	local x, low, high = size.X / 2, math.huge, -math.huge
	for _, scale in { 0.6, 1, HatchStage.PopPeak } do
		for _, lift in { -0.025, 0.025 } do
			local middle = HatchFx.at(g.Spot.X, g.Spot.Y, g.Depth / scale, aspect) + Vector3.new(0, g.Height * lift, 0)
			local head = HatchFx.project(middle + Vector3.new(0, g.Height / 2, 0), aspect)
			x = head.X * size.X
			low = math.min(low, head.Y * size.Y - 6)
			high = math.max(high, head.Y * size.Y - 6)
		end
	end
	for _, form in { "Full", "Short" } do
		local bonus = if form == "Full" then run.Bonuses[slot] else nil
		if form == "Short" and run.Bonuses[slot] == nil then
			break -- (no bonus: the short pill is the full one)
		end
		local w, h = CapsuleView.badgeSize(rarity, bonus, text)
		local top = Vector2.new(x, low - h)
		local rows = { { w, 0, high - low + h } }
		if CapsuleView.clears(o, top, rows, pitch) then
			return { Form = form, X = CapsuleView.stepAside(o, top, rows, pitch), Text = text, Set = false }
		end
	end
	return { Form = nil, X = x, Text = text, Set = false }
end

local function poseBadges(run: Run, t: number, aspect: number)
	local o = run.Refs
	local tl = run.Timeline
	local size = run.Size
	for slot = 1, #o.Badges do
		local badge = o.Badges[slot]
		local g = run.Standing[slot]
		local pose = if g and run.Badged then HatchFx.golemPose(t, tl, slot) else nil
		local banner = run.Tier.Banner ~= nil and slot == run.BestSlot
		if not g or not pose or not pose.Shown or pose.Name >= 1 or run.Deleted[slot] or banner then
			badge.Frame.Visible = false
			continue
		end
		local plan = run.BadgePlan[slot]
		if not plan then
			plan = pillPlan(run, slot, aspect)
			run.BadgePlan[slot] = plan
		end
		if not plan.Form then
			badge.Frame.Visible = false
			continue
		end
		-- (over its head as it stands now: its pop, its bob; its form and x are the plan's)
		local depth = g.Depth / pose.Scale
		local middle = HatchFx.at(g.Spot.X, g.Spot.Y, depth, aspect) + Vector3.new(0, g.Height * pose.Lift, 0)
		local head = HatchFx.project(middle + Vector3.new(0, g.Height / 2, 0), aspect)
		local y = head.Y * size.Y - 6
		if not plan.Set then
			plan.Set = true
			local bonus = if plan.Form == "Full" then run.Bonuses[slot] else nil
			CapsuleView.setBadge(o, slot, run.Rarities[slot], bonus, Vector2.new(plan.X, y), plan.Text)
		end
		badge.Frame.Position = UDim2.fromOffset(math.floor(plan.X), math.floor(y))
		badge.Frame.Visible = true
		CapsuleView.fadeBadge(badge, pose.Name)
	end
end

-- (V2) Where the banner's top is: under the top bar's row, and under the chain's "2 / 5" on PC.
local function bannerTop(o: CapsuleView.OpenRefs): number
	local chain = o.Chain.Visible and not o.Touch -- (touch: the chain sits top right)
	return o.Inset + 8 + (if chain then o.Chain.Size.Y.Offset + 6 else 0)
end

--[[
	(V2) The banner word's size share for a run, measured ONCE at its first
	frame (review 2026-10-30: never from the bobbing pills frame by frame):
	under the chain's "2 / 5" 0.75; on a wide phone, where the pills over
	the neighbours' heads reach the band at rest or anywhere in their bob,
	small enough that the word clears them (never under 0.6). Only the
	word shrinks (CapsuleView.fitBanner): the sub line stays at TagMin or
	more.
]]
function HatchStage.bannerFit(run: Run): number
	local o = run.Refs
	local b = o.Banner
	local size = run.Size
	local aspect = size.X / math.max(1, size.Y)
	local fit = if o.Chain.Visible and not o.Touch then 0.75 else 1
	local top = bannerTop(o)
	local height = b.WordSize + b.SubSize + 14
	local word = CapsuleView.textWidth(b.Word.Text, b.WordSize) * 1.06
	local sub = if b.Sub.Visible then CapsuleView.textWidth(b.Sub.Text, b.SubSize) * 1.04 else 0
	local middle = size.X / 2
	for slot, g in run.Standing do
		local s = run.Layout.Slots[slot]
		if slot > #o.Badges or not run.Badged or run.Deleted[slot] or slot == run.BestSlot or not s then
			continue
		end
		local text = math.max(CapsuleView.TagMin, math.floor(s.Text * 0.62 + 0.5))
		local w, h = CapsuleView.badgeSize(run.Rarities[slot], run.Bonuses[slot], text)
		-- (at rest and through its pop's overshoot and its bob)
		for _, scale in { 1, HatchStage.PopPeak } do
			for _, lift in { -0.025, 0.025 } do
				local middleAt = HatchFx.at(g.Spot.X, g.Spot.Y, g.Depth / scale, aspect) + Vector3.new(0, g.Height * lift, 0)
				local head = HatchFx.project(middleAt + Vector3.new(0, g.Height / 2, 0), aspect)
				local pillBottom = head.Y * size.Y - 6
				if pillBottom - h < top + height and pillBottom > top then
					local room = math.abs(head.X * size.X - middle) - w / 2 - 12
					-- (the word at `fit` and the sub line, the wider, must fit in 2 x room)
					if sub / 2 <= room then
						fit = math.min(fit, math.max(0.6, 2 * room / math.max(1, word)))
					else
						fit = math.min(fit, 0.6)
					end
				end
			end
		end
	end
	return fit
end

--[[
	(V2) The best rarity's show (Tier): LEGENDARY! / MYTHIC! slamming in
	over the golems (in the band they leave free, under the top bar and
	the chain's "2 / 5"; Mythic's letters the full rainbow, set once in
	setBanner), and Mythic's stronger, rainbow-tinted stage light.
]]
local function poseRarity(run: Run, t: number)
	local o = run.Refs
	local tl = run.Timeline
	local b = o.Banner
	local scale, alpha = HatchFx.bannerAt(t, tl)
	b.Frame.Visible = run.Tier.Banner ~= nil and alpha < 1
	if b.Frame.Visible then
		local fit = run.BannerFit
		if not fit then
			fit = HatchStage.bannerFit(run)
			run.BannerFit = fit
		end
		-- (a new run, or layoutOpening reset the word: the run's fit again)
		if b.Word.TextSize ~= CapsuleView.fittedWord(o, fit :: number) then
			CapsuleView.fitBanner(o, fit :: number)
		end
		local height = b.Frame.Size.Y.Offset
		b.Frame.Position = UDim2.fromOffset(run.Size.X / 2, bannerTop(o) + height / 2)
		b.Scale.Scale = scale -- (the slam alone: the fit is the word's size)
		b.Word.TextTransparency = alpha
		b.Edge.Transparency = alpha
		b.Sub.TextTransparency = alpha
		local subEdge = b.Sub:FindFirstChild("Edge")
		if subEdge and subEdge:IsA("UIStroke") then
			subEdge.Transparency = alpha
		end
	end
	local light = HatchFx.lightAt(t, tl)
	local world = run.World
	if world then
		-- (the 3D stage: its key and rim lights lift and drift through the rainbow)
		HatchWorld.setLight(world, light, (t * 0.15) % 1)
	elseif light > 0 then
		local hue = (t * 0.15) % 1
		o.Stage.Ambient = CapsuleView.StageAmbient:Lerp(Color3.fromHSV(hue, 0.22, 1), light)
		o.Stage.LightColor = CapsuleView.StageLight:Lerp(Color3.fromHSV((hue + 0.5) % 1, 0.3, 1), light * 0.8)
	elseif o.Stage.Ambient ~= CapsuleView.StageAmbient then
		o.Stage.Ambient = CapsuleView.StageAmbient
		o.Stage.LightColor = CapsuleView.StageLight
	end
end

-- The shell pieces (from each egg at the burst) and a little confetti (at the reveal), posed (no tweens).
local function poseBits(run: Run, t: number)
	local tl = run.Timeline
	local o = run.Refs
	if tl.Reduced then
		return
	end
	local per = math.max(1, math.floor(#o.Shards / run.Count))
	local u = t - tl.Burst
	for slot = 1, run.Count do
		local s = run.Layout.Slots[slot]
		local from = (slot - 1) * per + 1
		local pieces: { Frame } = {}
		for i = from, math.min(#o.Shards, from + per - 1) do
			table.insert(pieces, o.Shards[i])
		end
		if u >= 0 and u < Confetti.Seconds then
			Confetti.pose(pieces, s.Egg, slot * 7, u * 1.2)
		else
			for _, piece in pieces do
				piece.Visible = false
			end
		end
	end
	-- (V2: as many pieces as the best rarity's Tier, gold for a Legendary, a rainbow for a Mythic: dress)
	local c = t - tl.Reveal
	local pieces = run.Pieces
	for i = #pieces + 1, #o.Confetti do
		o.Confetti[i].Visible = false
	end
	if c >= 0 and c < Confetti.Seconds then
		Confetti.pose(pieces, Vector2.new(0.5, 0.42), 11, c)
	else
		for _, piece in pieces do
			piece.Visible = false
		end
	end
end

-- (2026-11-15) The 3D stage's motes: each charging egg draws real motes in, more and brighter with the
-- charge (fewer each for many eggs), in its energy colour; none once it bursts.
HatchStage.MoteShare = { 1, 1, 1, 0.7, 0.6, 0.4, 0.4, 0.35, 0.35, 0.3 } -- by the eggs' count
local function poseMotes3D(run: Run, t: number, aspect: number)
	local world = run.World
	if not world then
		return
	end
	local tl = run.Timeline
	local strength = HatchFx.energyAt(t, tl)
	local share = HatchStage.MoteShare[run.Count] or 0.3
	for slot, rec in run.Args.Eggs do
		local pose = run.EggPoses[slot]
		local rate = if pose and pose.Shown and pose.Break < 0 then HatchWorld.MoteRate * strength * share else 0
		if rate > 0 then
			local middle = eggMiddle(run, slot, aspect)
			HatchWorld.energy(world, slot, CFrame.new(middle), rec.Height * 0.62 * pose.Scale, rate, energyOf(run, slot, t, 0.5))
		else
			HatchWorld.energy(world, slot, CFrame.new(), 0, 0, Color3.new(1, 1, 1))
		end
	end
end

-- (2026-11-15) The 3D stage's sparks at the burst: out of each egg in its golem's colour (more for the rarer).
local function burstSparks(run: Run, aspect: number)
	local world = run.World
	if not world or run.Timeline.Reduced then
		return
	end
	local many = run.Count > 5
	for slot, rec in run.Args.Eggs do
		local order = math.clamp(GolemConfig.order(run.Kinds[slot]), 1, 6)
		local count = (if many then 8 + 2 * order else 18 + 6 * order) * HatchStage.Glow.Sparks
		local middle = eggMiddle(run, slot, aspect)
		HatchWorld.burst(world, slot, CFrame.new(middle), rec.Height * 0.3, run.Colors[slot], count)
	end
end

--[[
	Poses everything at `t` seconds (see the header) and returns the events
	since the last call, in order. `view` (the 3D stage): the camera this
	frame, so the stage stands in front of it (HatchWorld).
]]
function HatchStage.pose(run: Run, t: number, view: View?): { string }
	local tl = run.Timeline
	local o = run.Refs
	local events: { string } = {}
	local dt = math.max(0, t - run.Last)
	run.Last = t
	local world = run.World
	if world then
		HatchWorld.begin(
			world,
			if view then view.Space else world.Space,
			if view then view.Fov else world.Fov,
			if view then view.Near else nil,
			if view then view.Reach else nil
		)
		HatchWorld.canvas(world, run.Size)
	end
	run.Farthest = 0
	local function once(name: string): boolean
		if run.Fired[name] then
			return false
		end
		run.Fired[name] = true
		table.insert(events, name)
		return true
	end
	if o.Size ~= run.Size or o.SafeBottom ~= run.SafeBottom then
		relayout(run) -- (the screen turned or changed size mid-opening, or its safe frame settled)
		if next(run.Standing) ~= nil then
			-- (the golems out already: where they stand and their names follow the new layout)
			for slot, standing in run.Standing do
				local s = run.Layout.Slots[slot]
				standing.Depth = HatchStage.golemDepth(run.Kinds[slot], standing.Height, s)
				standing.Spot = s.Golem
				standing.Turn = turnOf(s.Golem)
			end
			placeTags(run, run.Size.X / math.max(1, run.Size.Y))
		end
	end
	local aspect = run.Size.X / math.max(1, run.Size.Y)
	if t >= tl.Charge then
		once("Charge") -- (V2: the energy starts)
		if t < tl.Reveal then
			makeAhead(run)
		end
	end
	local level = HatchFx.levelAt(t, tl)
	for step = 1, level do
		once("Step" .. step)
	end
	poseEggs(run, t, aspect)
	poseMotes3D(run, t, aspect)
	posePlatforms(run, t, aspect)
	poseOrbits(run, t)
	poseMotes(run, t)
	poseAuras(run, t)
	poseRings(run, t)
	poseBlobs(run, t)
	-- ONE flash in the best colour (RevealKit's, its one gap: refused, it waits for the next slot
	-- (nextFlashAt, at most FlashGap); the reveal's timing never waits for it)
	if t >= tl.Burst and once("Burst") and not tl.Reduced then
		burstSparks(run, aspect)
		o.Flash.BackgroundColor3 = HatchFx.crackColor(run.BestRarity, t, 0.3, 0)
		if run.Args.Claim() then
			run.FlashFrom = tl.Burst
		else
			local wait = if run.Args.Wait then run.Args.Wait() else RevealKit.FlashGap
			run.FlashRetry = tl.Burst + math.clamp(wait, 0, RevealKit.FlashGap)
		end
	end
	local retry = run.FlashRetry
	if retry and t >= retry then
		run.FlashRetry = nil
		if run.Args.Claim() then
			run.FlashFrom = t
		end
	end
	local from = run.FlashFrom
	-- (V2: stronger for the rarer: the Tier's; a soft one behind the stage, Glow.Flash)
	RevealKit.poseFlash(o.Flash, if from then HatchFx.flashU(t - from) else -1, HatchFx.flashPeakOf(tl) * HatchStage.Glow.Flash)
	if t >= tl.Reveal and once("Reveal") then
		reveal(run, aspect)
	end
	if t >= tl.Banner then
		once("Banner") -- (V2: LEGENDARY! / MYTHIC!)
	end
	poseGolems(run, t, aspect)
	poseBadges(run, t, aspect)
	poseSunburst(run, t, dt)
	poseRarity(run, t)
	poseBits(run, t)
	if t >= tl.Fly then
		once("Fly")
	end
	if t >= tl.Total then
		once("End")
	end
	if world then
		-- (everything posed this frame moves in one go; the backdrop stays behind the farthest model)
		HatchWorld.flush(world, aspect, run.Farthest)
	end
	return events
end

return HatchStage
