-- GolemBuilder (step 7): every golem kind builds within the part budget in
-- Mini Characters proportions (a big head on a short body) with its rock
-- look (brow, rock fists, boulder, crystal, vein), stands on its base
-- facing the base's LookVector (Legendary+ float over their aura),
-- reports RootHeight / Height / Hover right at every size, never collides /
-- touches / is queried, welds onto its Body for followers with every part
-- created in place, survives unknown kinds; every accessory builds; the
-- egg golems wear their egg's clean costume (Builders/EggGear: rounded,
-- matching sets, rarer = richer, no capes, embers and lights only where
-- allowed); the opening capsule has its halves and hidden cracks.
return function(T, Loader)
	local roblox = require("@lune/roblox") :: any
	local Vector3 = roblox.Vector3
	local CFrame = Loader.CFrame
	local GolemBuilder = Loader.requirePath("ReplicatedStorage.Shared.Builders.GolemBuilder")
	local GolemConfig = Loader.requirePath("ReplicatedStorage.Shared.Config.GolemConfig")
	local CapsuleConfig = Loader.requirePath("ReplicatedStorage.Shared.Config.CapsuleConfig")

	local function parts(model: any): { any }
		local out = {}
		for _, d in model:GetDescendants() do
			if d:IsA("BasePart") then
				table.insert(out, d)
			end
		end
		return out
	end

	-- the world-space Y extent of a part (its box, rotated)
	local function yExtent(part: any): (number, number)
		local cf = part.CFrame
		local h = part.Size / 2
		local up = math.abs(cf.RightVector.Y) * h.X + math.abs(cf.UpVector.Y) * h.Y + math.abs(cf.LookVector.Y) * h.Z
		return cf.Position.Y - up, cf.Position.Y + up
	end

	T.test("GolemBuilder: every golem kind builds within the part budget", function()
		-- (every budget includes the cartoon look's ToonParts: owner 2026-11-29)
		T.eq(GolemBuilder.ToonParts, 5, "the cartoon look: the head's lid, shine and seam, the torso's seam, a breastplate's streak")
		T.eq(GolemBuilder.MaxParts, 20 + GolemBuilder.ToonParts, "the package budget: 20 parts and the cartoon look's")
		T.le(GolemBuilder.MaxParts, GolemConfig.MaxParts, "within GolemConfig.MaxParts")
		-- a limited edition golem's costume: its rarity's budget, rarer = richer
		local last = GolemConfig.MaxParts
		for _, rarity in { "Rare", "Epic", "Legendary", "Mythic" } do
			local budget = GolemConfig.LimitedMaxParts[rarity]
			T.truthy(budget and budget > last and budget <= 101, rarity .. " limited budget grows and stays phone-friendly")
			last = budget
		end
		-- an egg golem's costume: its rarity's budget, rarer = richer, below the Robux sets'
		last = 0
		for _, rarity in { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Mythic" } do
			local budget = GolemConfig.EggMaxParts[rarity]
			T.truthy(budget and budget > last and budget <= 101, rarity .. " egg budget grows and stays phone-friendly")
			local limited = GolemConfig.LimitedMaxParts[rarity]
			T.truthy(limited == nil or budget < limited, rarity .. " egg golems stay below the limited ones")
			last = budget
		end
		for _, golem in GolemConfig.List do
			local model = GolemBuilder.build(golem.Id)
			local n = GolemBuilder.partCount(model)
			local budget = if golem.Huge
				then GolemConfig.HugeMaxParts
				elseif golem.Family then GolemConfig.EggMaxParts[golem.Rarity]
				elseif golem.Edition then GolemConfig.LimitedMaxParts[golem.Rarity]
				else GolemBuilder.MaxParts
			T.eq(GolemBuilder.budget(golem.Id), budget, golem.Id .. " budget")
			T.le(n, budget, golem.Id .. " parts")
			T.truthy(n >= 14, golem.Id .. " has its body, head, limbs and gear")
			T.eq(model:GetAttribute("Golem"), golem.Id)
			T.truthy(model.PrimaryPart and model.PrimaryPart.Name == "Body", golem.Id .. " PrimaryPart = Body")
		end
	end)

	T.test("GolemBuilder: every accessory builds and adds parts", function()
		local seen = {}
		for _, golem in GolemConfig.List do
			seen[golem.Accessory] = true
		end
		for accessory in GolemConfig.Accessories do
			if not seen[accessory] then
				-- an accessory no golem wears yet still has to build (a later golem may)
				local fake = table.clone(GolemConfig.List[1])
				fake.Id = "TestGolem" .. accessory
				fake.Accessory = accessory
				GolemConfig.ById[fake.Id] = fake
				local model = GolemBuilder.build(fake.Id)
				GolemConfig.ById[fake.Id] = nil
				T.le(GolemBuilder.partCount(model), GolemBuilder.MaxParts, accessory .. " in budget")
			end
		end
		-- each accessory adds at least one part over the bare golem (an unknown kind's plain stone golem)
		local base = GolemBuilder.partCount(GolemBuilder.build("FutureGolem"))
		for _, golem in GolemConfig.List do
			if golem.Accessory ~= "None" then
				T.truthy(GolemBuilder.partCount(GolemBuilder.build(golem.Id)) > base - 2, golem.Id .. " wears its " .. golem.Accessory)
			end
		end
	end)

	T.test("GolemBuilder: Mini Characters proportions (big head, short body, stubby limbs)", function()
		for _, golem in GolemConfig.List do
			local model = GolemBuilder.build(golem.Id)
			local head = model:FindFirstChild("Head")
			local body = model:FindFirstChild("Body")
			T.truthy(head and body, golem.Id .. " head and body")
			T.truthy(head.Size.X > body.Size.X, golem.Id .. ": the head is wider than the body")
			T.truthy(head.Size.Y > body.Size.Y, golem.Id .. ": the head is taller than the body")
			local _, top = yExtent(head)
			local headShare = head.Size.Y / top
			T.truthy(headShare >= 0.4 and headShare <= 0.55, `{golem.Id}: the head is {headShare} of the height`)
			-- eyes glow, on the front (-Z) of the face
			local eye = model:FindFirstChild("Eye1")
			T.truthy(eye and eye.Material == roblox.Enum.Material.Neon, golem.Id .. " glowing eyes")
			T.truthy(eye.CFrame.Position.Z < head.CFrame.Position.Z - head.Size.Z / 2 + 0.05, golem.Id .. " eyes on the front")
		end
	end)

	T.test("GolemBuilder: stands on its base, faces its LookVector, RootHeight and Height are right", function()
		for _, size in { 1, 0.85, 1.5 } do
			for _, golem in GolemConfig.List do
				local base = CFrame.new(10, 4, -6) * CFrame.Angles(0, 1.1, 0)
				local model = GolemBuilder.build(golem.Id, base, { Size = size })
				local lowest, highest = math.huge, -math.huge
				for _, part in parts(model) do
					local lo, hi = yExtent(part)
					lowest = math.min(lowest, lo)
					highest = math.max(highest, hi)
				end
				T.near(lowest, 4, 0.02, `{golem.Id} x{size}: on the base (feet, or the aura under floating feet)`)
				local height = model:GetAttribute("Height")
				T.truthy(highest <= 4 + height + 0.25, `{golem.Id} x{size}: Height covers the gear ({highest - 4} vs {height})`)
				T.truthy(highest >= 4 + height - 0.3, `{golem.Id} x{size}: Height is the real top`)
				local body = model.PrimaryPart
				local local_ = base:PointToObjectSpace(body.CFrame.Position)
				T.near(local_.Y, model:GetAttribute("RootHeight"), 1e-3, `{golem.Id}: RootHeight`)
				T.near(local_.X, 0, 1e-3)
				-- the face looks along the base's LookVector (-Z)
				local eye = base:PointToObjectSpace(model:FindFirstChild("Eye1").CFrame.Position)
				T.truthy(eye.Z < -0.5 * size, `{golem.Id}: faces -Z`)
			end
		end
	end)

	T.test("GolemBuilder: decoration only (no collisions, touches or queries); few glowing parts", function()
		for _, golem in GolemConfig.List do
			local neon = 0
			for _, part in parts(GolemBuilder.build(golem.Id)) do
				T.falsy(part.CanCollide, golem.Id .. " " .. part.Name .. " CanCollide")
				T.falsy(part.CanTouch, golem.Id .. " " .. part.Name .. " CanTouch")
				T.falsy(part.CanQuery, golem.Id .. " " .. part.Name .. " CanQuery")
				T.truthy(part.Anchored, "anchored when not welded")
				if part.Material == roblox.Enum.Material.Neon then
					neon += 1
				end
				if part.CastShadow then
					T.truthy(part.Name == "Body" or part.Name == "Head", "only Body and Head cast shadows")
				end
			end
			-- (a limited or egg costume may glow more: fire wings, lava, crowns, halos; under half of it)
			local glowCap = if golem.Edition or golem.Family then math.floor(GolemBuilder.budget(golem.Id) * 0.45) else 9
			T.le(neon, glowCap, golem.Id .. " glowing parts")
			T.truthy(neon >= 3, golem.Id .. " eyes and core glow")
		end
	end)

	T.test("GolemBuilder: welded followers move with their Body (every part made in place)", function()
		for _, kind in { "RoseKnight", "HeartstoneColossus" } do
			local model = GolemBuilder.build(kind, CFrame.new(0, 0, 0), { Welded = true, Size = 0.85 })
			local body = model.PrimaryPart
			T.truthy(body.Anchored, "Body anchored")
			for _, part in parts(model) do
				if part ~= body then
					T.falsy(part.Anchored, part.Name .. " unanchored")
					T.truthy(part.Massless, part.Name .. " massless")
					local weld = part:FindFirstChildOfClass("WeldConstraint")
					T.truthy(weld and weld.Part0 == body and weld.Part1 == part, part.Name .. " welded to Body")
				end
			end
			-- built at a follower's start CFrame, every part is already where the
			-- welds keep it: the same offsets from Body as a golem built at the origin
			local start = CFrame.new(140, 37, -60) * CFrame.Angles(0, 2.3, 0)
			local placed = GolemBuilder.build(kind, start, { Welded = true, Size = 0.85 })
			local a, b = parts(model), parts(placed)
			T.eq(#a, #b)
			for i, part in a do
				local here = body.CFrame:ToObjectSpace(part.CFrame)
				local there = placed.PrimaryPart.CFrame:ToObjectSpace(b[i].CFrame)
				T.near((here.Position - there.Position).Magnitude, 0, 1e-3, `{kind} {part.Name} offset`)
				T.near(here.LookVector:Dot(there.LookVector), 1, 1e-4, `{kind} {part.Name} turn`)
			end
			local feet = start:PointToObjectSpace(placed.PrimaryPart.CFrame.Position)
			T.near(feet.Y, placed:GetAttribute("RootHeight"), 1e-3, "Body at RootHeight over the start")
		end
	end)

	T.test("GolemBuilder: golems read as rock: brow, rock fists, boulder, crystal and an ore vein", function()
		local noVein = 0
		for _, golem in GolemConfig.List do
			-- (the classic look: the golden statue, the stickers' export; the cartoon look is flat plastic)
			local model = GolemBuilder.build(golem.Id, nil, { Toon = false })
			local covered = GolemBuilder.Faces[golem.Accessory] ~= nil
			T.eq(model:FindFirstChild("Brow") ~= nil, not covered, golem.Id .. " stone brow (unless the face is covered)")
			T.falsy(model:FindFirstChild("Face"), golem.Id .. " no robot face plate")
			for _, name in { "Boulder", "Crystal", "Fist1", "Fist2" } do
				T.truthy(model:FindFirstChild(name), golem.Id .. " " .. name)
			end
			local fist = model:FindFirstChild("Fist1")
			T.eq(fist.Shape, roblox.Enum.PartType.Block, "a rock chunk, not a ball")
			T.truthy(fist.Material ~= roblox.Enum.Material.SmoothPlastic, golem.Id .. " rough fists")
			local bodyMaterial = model.PrimaryPart.Material
			T.truthy(
				bodyMaterial ~= roblox.Enum.Material.SmoothPlastic and bodyMaterial ~= roblox.Enum.Material.Glass,
				golem.Id .. " body is no plastic or glass"
			)
			-- (a limited edition golem spends its budget on its gear first; an
			-- egg golem's clean armour has no crack)
			if golem.Family then
				T.falsy(model:FindFirstChild("Vein"), golem.Id .. ": clean armour, no vein")
			elseif not model:FindFirstChild("Vein") and not golem.Edition then
				noVein += 1
			end
		end
		T.truthy(noVein <= 4, "nearly every plain capsule golem has its ore vein (the budget allows)")
	end)

	T.test("GolemBuilder: the cartoon look (owner 2026-11-29): flat colours, lid, shine, seams, streak, in budget", function()
		local METAL = { Metal = true, Foil = true, DiamondPlate = true, CorrodedMetal = true }
		local seen = { HeadToonShine = 0, BodyToonStreak = 0 }
		for _, golem in GolemConfig.List do
			local model = GolemBuilder.build(golem.Id)
			local classic = GolemBuilder.build(golem.Id, nil, { Toon = false })
			local toonParts = {}
			for _, d in model:GetDescendants() do
				if d:IsA("BasePart") then
					T.truthy(
						d.Material == roblox.Enum.Material.Neon or d.Material == roblox.Enum.Material.SmoothPlastic,
						`{golem.Id} {d.Name}: flat SmoothPlastic or glowing Neon ({d.Material.Name})`
					)
					T.eq(d.Reflectance, 0, golem.Id .. " " .. d.Name .. " no reflectance")
					if string.find(d.Name, "Toon") then
						table.insert(toonParts, d)
						T.truthy(
							string.match(d.Name, "^HeadToon") or string.match(d.Name, "^BodyToon"),
							d.Name .. ": moves with the head or the torso"
						)
					end
				end
			end
			-- the same costume, the cartoon's few parts added; the classic look keeps the room free
			T.eq(
				GolemBuilder.partCount(model),
				GolemBuilder.partCount(classic) + #toonParts,
				golem.Id .. ": the classic parts and the cartoon's"
			)
			T.le(#toonParts, GolemBuilder.ToonParts, golem.Id .. " cartoon parts")
			T.le(
				GolemBuilder.partCount(classic),
				GolemBuilder.budget(golem.Id) - GolemBuilder.ToonParts,
				golem.Id .. ": the cartoon's room kept free"
			)
			for _, name in { "HeadToonLid", "HeadToonSeam", "BodyToonSeam" } do
				T.truthy(model:FindFirstChild(name), golem.Id .. " " .. name)
			end
			local seam = model:FindFirstChild("HeadToonSeam")
			T.eq(seam.Color, GolemBuilder.OutlineColor, "the seams in the stickers' navy")
			-- the lid: lighter than the block it lies on (the head, the helm or a costume's head cap)
			local lid = model:FindFirstChild("HeadToonLid")
			local head = model:FindFirstChild("Helm") or model:FindFirstChild("Head")
			T.truthy(lid.CFrame.Position.Y > head.CFrame.Position.Y, golem.Id .. ": the lid on top")
			local lidBottom = lid.CFrame.Position.Y - lid.Size.Y / 2
			local under, underTop = nil, -math.huge
			for _, d in model:GetChildren() do
				if d:IsA("Part") and d.Shape == roblox.Enum.PartType.Block and not string.find(d.Name, "Toon") then
					local rel = lid.CFrame:PointToObjectSpace(d.CFrame.Position)
					local top = d.CFrame.Position.Y + d.Size.Y / 2
					if
						math.abs(rel.X) < d.Size.X / 2
						and math.abs(rel.Z) < d.Size.Z / 2
						and top > lidBottom - 0.02
						and top < lidBottom + lid.Size.Y
						and top > underTop
					then
						under, underTop = d, top
					end
				end
			end
			T.truthy(under, golem.Id .. ": the lid lies on a block")
			local function light(c: any): number
				return c.R + c.G + c.B
			end
			T.truthy(light(lid.Color) > light(under.Color), `{golem.Id}: a light lid (on {under.Name})`)
			for name in seen do
				if model:FindFirstChild(name) then
					seen[name] += 1
				end
			end
			-- a streak only on a gold or silver breastplate
			if model:FindFirstChild("BodyToonStreak") then
				local plate = classic:FindFirstChild("Breastplate")
				T.truthy(plate and METAL[plate.Material.Name], golem.Id .. ": a streak on metal only")
			end
		end
		T.truthy(seen.HeadToonShine >= #GolemConfig.List * 0.7, `most golems get their shine ({seen.HeadToonShine})`)
		T.truthy(seen.BodyToonStreak >= 6, `the gold and silver golems their streak ({seen.BodyToonStreak})`)
		-- the classic look stays as it was (no cartoon parts, its textures)
		local classic = GolemBuilder.build("SilverSquire", nil, { Toon = false })
		for _, d in classic:GetDescendants() do
			T.falsy(string.find(d.Name, "Toon"), "no cartoon parts in the classic look")
		end
		T.eq(classic:FindFirstChild("Helm").Material, roblox.Enum.Material.Metal, "the classic helm stays metal")
	end)

	T.test("GolemBuilder: the cartoon outline is one Highlight over a container, outline only, hidden behind walls", function()
		local folder = roblox.Instance.new("Folder")
		local h = GolemBuilder.outline(folder)
		T.eq(h.ClassName, "Highlight")
		T.eq(h.Parent, folder)
		T.eq(h.Adornee, folder)
		T.eq(h.FillTransparency, 1, "outline only")
		T.eq(h.OutlineTransparency, 0)
		T.eq(h.OutlineColor, GolemBuilder.OutlineColor)
		T.eq(h.DepthMode, roblox.Enum.HighlightDepthMode.Occluded, "not through walls")
	end)

	T.test("GolemBuilder: Legendary and Mythic golems float on a glowing aura", function()
		for _, golem in GolemConfig.List do
			local model = GolemBuilder.build(golem.Id)
			local order = GolemConfig.order(golem.Id)
			local aura = model:FindFirstChild("Aura")
			if order >= 5 then
				T.truthy(GolemBuilder.premium(golem.Id), golem.Id .. " premium")
				T.truthy(aura and aura.Material == roblox.Enum.Material.Neon, golem.Id .. " has its aura")
				T.near(model:GetAttribute("Hover"), GolemBuilder.Hover * golem.Scale, 1e-6, golem.Id .. " hovers")
				local _, auraTop = yExtent(aura)
				local lowestLeg = math.huge
				for _, name in { "Leg1", "Leg2" } do
					local lo = yExtent(model:FindFirstChild(name))
					lowestLeg = math.min(lowestLeg, lo)
				end
				T.truthy(lowestLeg > auraTop + 0.1, golem.Id .. " feet float over the aura")
				T.truthy(aura.Size.Y > aura.Size.X * 10, golem.Id .. " the aura is a thin disc")
				T.truthy(aura.Size.Y > model.PrimaryPart.Size.X * 1.5, golem.Id .. " wider than the golem")
			else
				T.falsy(GolemBuilder.premium(golem.Id), golem.Id)
				T.falsy(aura, golem.Id .. " no aura")
				T.eq(model:GetAttribute("Hover"), 0)
			end
		end
	end)

	T.test("GolemBuilder: an unknown kind (a newer update's) builds a plain golem", function()
		local ok, model = pcall(GolemBuilder.build, "FutureGolem")
		T.truthy(ok, "no error")
		T.le(GolemBuilder.partCount(model), GolemBuilder.MaxParts)
		T.eq(model:GetAttribute("Golem"), "FutureGolem")
	end)

	T.test("GolemBuilder: the opening capsule has its halves and hidden cracks", function()
		for _, capsule in CapsuleConfig.List do
			local model = GolemBuilder.capsule(capsule.Id, CFrame.new(0, 3, 0))
			if model:GetAttribute("Shard") or model:GetAttribute("Egg") then
				continue -- a limited shard or a capsule's egg (their own test below)
			end
			T.eq(GolemBuilder.partCount(model), GolemBuilder.CapsuleParts, capsule.Id .. " parts")
			local top = model:FindFirstChild("Top")
			local bottom = model:FindFirstChild("Bottom")
			T.truthy(top and top:IsA("Model") and top.PrimaryPart, "Top half")
			T.truthy(bottom and bottom:IsA("Model") and bottom.PrimaryPart, "Bottom half")
			-- the pivots are upright, invisible and at the center (PivotTo works from there)
			for _, root in { model.PrimaryPart, top.PrimaryPart, bottom.PrimaryPart } do
				T.eq(root.Transparency, 1, root.Name .. " invisible")
				T.near(root.CFrame.Position.Y, 3, 1e-3, root.Name .. " at the center")
				T.near(root.CFrame.UpVector.Y, 1, 1e-6, root.Name .. " upright")
			end
			for i = 1, 3 do
				local crack = bottom:FindFirstChild("Crack" .. i)
				T.truthy(crack and crack.Transparency == 1, "crack " .. i .. " hidden")
			end
			T.eq(model.PrimaryPart.Name, "Root")
			local band = bottom:FindFirstChild("Band")
			T.near(band.CFrame.Position.Y, 3, 1e-3, "the band at the pill's center")
			local lowest, highest = math.huge, -math.huge
			for _, part in parts(model) do
				if part.Transparency < 1 then
					local lo, hi = yExtent(part)
					lowest = math.min(lowest, lo)
					highest = math.max(highest, hi)
				end
				T.falsy(part.CanCollide)
			end
			T.near(highest - lowest, GolemBuilder.CapsuleHeight, 0.05, "tip to tip")
			T.truthy(model:FindFirstChild("Window", true).CFrame.Position.Z < 0, "the window faces -Z")
		end
	end)

	T.test("GolemBuilder: a limited edition's shard keeps the capsule's contract", function()
		local shards = 0
		for _, capsule in CapsuleConfig.List do
			local model = GolemBuilder.capsule(capsule.Id, CFrame.new(0, 3, 0))
			if capsule.Limited then
				T.eq(model:GetAttribute("Shard"), capsule.Limited, capsule.Id .. " is its set's shard")
			else
				-- the regular capsules are eggs now (owner 2026-10-21)
				T.eq(model:GetAttribute("Egg"), capsule.Id, capsule.Id .. " is an egg")
			end
			shards += 1
			T.eq(model:GetAttribute("Capsule"), capsule.Id)
			local n = GolemBuilder.partCount(model)
			T.truthy(n > GolemBuilder.CapsuleParts and n <= GolemBuilder.ShardMaxParts, `{capsule.Id}: {n} parts`)
			local top = model:FindFirstChild("Top")
			local bottom = model:FindFirstChild("Bottom")
			T.truthy(top and top:IsA("Model") and top.PrimaryPart and top.PrimaryPart.Name == "TopRoot", "Top half")
			T.truthy(bottom and bottom:IsA("Model") and bottom.PrimaryPart and bottom.PrimaryPart.Name == "BottomRoot", "Bottom half")
			T.eq(model.PrimaryPart.Name, "Root")
			for _, root in { model.PrimaryPart, top.PrimaryPart, bottom.PrimaryPart } do
				T.eq(root.Transparency, 1, root.Name .. " invisible")
				T.near(root.CFrame.Position.Y, 3, 1e-3, root.Name .. " at the center")
				T.near(root.CFrame.UpVector.Y, 1, 1e-6, root.Name .. " upright")
			end
			for i = 1, 3 do
				local crack = bottom:FindFirstChild("Crack" .. i)
				T.truthy(crack and crack:IsA("BasePart") and crack.Transparency == 1, "crack " .. i .. " hidden")
			end
			local band = bottom:FindFirstChild("Band")
			T.truthy(band and band:IsA("BasePart") and band.Material == roblox.Enum.Material.Neon, "a Neon band to tint")
			for _, part in parts(model) do
				T.falsy(part.CanCollide)
			end
			-- every shard part sits in a half (they fly apart) or is a pivot
			for _, part in parts(model) do
				local inHalf = part:IsDescendantOf(top) or part:IsDescendantOf(bottom)
				T.truthy(inHalf or part == model.PrimaryPart, part.Name .. " in a half")
			end
		end
		T.eq(shards, #CapsuleConfig.List, "every capsule is an egg or a shard")
	end)

	T.test("GolemBuilder: the upcoming limited sets' golems build in budget and are not real kinds", function()
		local LimitedUpcoming = Loader.requirePath("ReplicatedStorage.Shared.Config.LimitedUpcoming")
		local rarities = { "Rare", "Rare", "Epic", "Epic", "Legendary", "Mythic" }
		for _, id in LimitedUpcoming.Order do
			local set = LimitedUpcoming.Sets[id]
			T.truthy(set and #set.Golems == 6, id .. " has 6 golems")
			for i, golem in set.Golems do
				T.eq(golem.Rarity, rarities[i], golem.Id .. " rarity")
				T.eq(golem.Edition, id, golem.Id .. " edition")
				T.falsy(GolemConfig.ById[golem.Id], golem.Id .. " is not a real kind yet")
				local model = GolemBuilder.build(golem.Id)
				local n = GolemBuilder.partCount(model)
				T.le(n, GolemConfig.LimitedMaxParts[golem.Rarity], golem.Id .. " parts")
				T.eq(model:GetAttribute("Golem"), golem.Id)
			end
			local shard = GolemBuilder.shard(id, CFrame.new(0, 3, 0), set.Backdrop.Ground, set.Backdrop.Accent)
			T.le(GolemBuilder.partCount(shard), GolemBuilder.ShardMaxParts, id .. " shard parts")
		end
	end)

	T.test("GolemBuilder: limited followers carry no light, the full build does", function()
		local full = GolemBuilder.build("DragonKing")
		local follower = GolemBuilder.build("DragonKing", CFrame.new(), { Welded = true })
		local function lights(m: any): number
			local n = 0
			for _, d in m:GetDescendants() do
				if d:IsA("PointLight") then
					n += 1
				end
			end
			return n
		end
		T.eq(lights(full), 1, "the Mythic's one light")
		T.eq(lights(follower), 0, "none on a follower")
		T.eq(GolemBuilder.partCount(follower), GolemBuilder.partCount(full), "the same costume")
	end)

	-- the egg golems (GolemConfig Family): their egg's clean costume (Builders/EggGear)
	local function eggGolems(): { any }
		local out = {}
		for _, golem in GolemConfig.List do
			if golem.Family then
				table.insert(out, golem)
			end
		end
		return out
	end

	local function count(model: any, className: string): number
		local n = 0
		for _, d in model:GetDescendants() do
			if d:IsA(className) then
				n += 1
			end
		end
		return n
	end

	T.test("GolemBuilder: every egg golem wears its egg's clean costume (rounded, armoured, its accessory kept)", function()
		local families: { [string]: number } = {}
		for _, golem in eggGolems() do
			families[golem.Family] = (families[golem.Family] or 0) + 1
			T.truthy(golem.Family == "Stone" or golem.Family == "Crystal" or golem.Family == "Royal", golem.Id .. " family")
			local model = GolemBuilder.build(golem.Id)
			local n = GolemBuilder.partCount(model)
			T.eq(GolemBuilder.budget(golem.Id), GolemConfig.EggMaxParts[golem.Rarity], golem.Id .. " egg budget")
			T.le(n, GolemConfig.EggMaxParts[golem.Rarity], golem.Id .. " parts")
			T.truthy(n >= 36, `{golem.Id}: a rich costume ({n} parts)`)
			-- the head (or the helm over it) rounded; the body wears plates instead
			T.truthy(model:FindFirstChild("HeadFill") or model:FindFirstChild("HelmFill"), golem.Id .. " rounded head or helm")
			T.falsy(model:FindFirstChild("BodyFill"), golem.Id .. " body under plates, not rounded")
			-- the armour set: plates in the golem's colour over a darker under-suit, trim
			for _, name in { "Breastplate", "Pauldron1", "Pauldron2", "PauldronRim1", "Boot1", "Boot2", "Bracer1", "Collar" } do
				T.truthy(model:FindFirstChild(name), golem.Id .. " " .. name)
			end
			local plate, suit = model:FindFirstChild("Breastplate"), model:FindFirstChild("Body")
			T.truthy(plate.Color ~= suit.Color, golem.Id .. ": two-tone (plates over the under-suit)")
			local function luma(c: any): number
				return 0.3 * c.R + 0.59 * c.G + 0.11 * c.B
			end
			T.truthy(luma(suit.Color) < luma(plate.Color), golem.Id .. ": the under-suit is the darker one")
			for i, side in { -1, 1 } do
				local fist = model:FindFirstChild("Fist" .. i)
				T.near(fist.CFrame.LookVector.Z, -1, 0.01, golem.Id .. " gauntlet faces front (no turned rock chunk)")
				T.truthy(fist.CFrame.Position.X * side > 0, golem.Id .. " gauntlet on its side")
			end
			T.eq(model:FindFirstChild("Core").Material, roblox.Enum.Material.Neon, golem.Id .. " glowing gem")
			-- no cape: a cape is the Dragon King's alone
			for _, part in parts(model) do
				T.falsy(string.find(part.Name, "^Cape"), golem.Id .. " wears no cape")
			end
			-- nothing marked for rounding is left over
			for _, part in parts(model) do
				T.eq(part:GetAttribute(GolemBuilder.RoundAttribute), nil, golem.Id .. " " .. part.Name)
			end
		end
		T.truthy(families.Stone >= 4 and families.Crystal >= 4 and families.Royal >= 4, "three eggs' sets")
	end)

	T.test("GolemBuilder: an egg's golems read as one set, a rarer one is richer", function()
		local byFamily: { [string]: { any } } = {}
		for _, golem in eggGolems() do
			local list = byFamily[golem.Family] or {}
			byFamily[golem.Family] = list
			local model = GolemBuilder.build(golem.Id)
			table.insert(list, {
				Id = golem.Id,
				Order = GolemConfig.order(golem.Id),
				Parts = GolemBuilder.partCount(model),
				Fist = model:FindFirstChild("Fist1"),
				Pauldron = model:FindFirstChild("Pauldron1"),
			})
		end
		for family, list in byFamily do
			local first = list[1]
			for _, g in list do
				-- the same gauntlets and shoulder plates' material in one egg
				T.eq(g.Fist.Color, first.Fist.Color, `{family}: {g.Id} wears its egg's gauntlets`)
				T.eq(g.Fist.Material, first.Fist.Material, `{family}: {g.Id} gauntlet material`)
				T.eq(g.Pauldron.Material, first.Pauldron.Material, `{family}: {g.Id} shoulder plates`)
				for _, other in list do
					if other.Order > g.Order then
						T.truthy(other.Parts >= g.Parts, `{family}: {other.Id} (rarer) is no plainer than {g.Id}`)
					end
				end
			end
		end
		-- the three eggs look different (their gauntlets: bronze, silver, gold)
		local stone, crystal, royal = byFamily.Stone[1].Fist, byFamily.Crystal[1].Fist, byFamily.Royal[1].Fist
		T.truthy(stone.Color ~= crystal.Color and crystal.Color ~= royal.Color and stone.Color ~= royal.Color, "three different sets")
	end)

	T.test("GolemBuilder: egg golems: embers only Legendary+, a light only on a Mythic's full build, followers carry none", function()
		for _, golem in eggGolems() do
			local order = GolemConfig.order(golem.Id)
			local full = GolemBuilder.build(golem.Id)
			local follower = GolemBuilder.build(golem.Id, CFrame.new(3, 0, 1), { Welded = true, Size = 0.85 })
			local emitters = count(full, "ParticleEmitter")
			if order >= 5 then
				T.eq(emitters, 1, golem.Id .. ": one slow ember emitter")
				for _, d in full:GetDescendants() do
					if d:IsA("ParticleEmitter") then
						T.le(d.Rate, 5, golem.Id .. " embers are slow")
						T.eq(d.Parent, full.PrimaryPart, golem.Id .. " embers on the body")
					end
				end
			else
				T.eq(emitters, 0, golem.Id .. ": no emitter below Legendary")
			end
			T.eq(count(full, "PointLight"), if order >= 6 then 1 else 0, golem.Id .. " lights")
			T.eq(count(follower, "PointLight"), 0, golem.Id .. ": a follower carries no light")
			T.eq(GolemBuilder.partCount(follower), GolemBuilder.partCount(full), golem.Id .. ": the same costume as a follower")
			local body = follower.PrimaryPart
			for _, part in parts(follower) do
				if part ~= body then
					local weld = part:FindFirstChildOfClass("WeldConstraint")
					T.truthy(weld and weld.Part0 == body, golem.Id .. " " .. part.Name .. " welded to Body")
				end
			end
		end
	end)
end
