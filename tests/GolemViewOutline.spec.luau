-- GolemViewOutline (owner 2026-11-30): the cartoon golems' outline in a ViewportFrame is layers
-- of copies of the golem pushed back from the camera: every copy lines up with the golem from
-- the camera, lies behind it (each layer behind the one before), grows by its layer's width, is
-- flat Neon in its layer's colour, skips see-through parts, follows a turning golem, is replaced
-- (never doubled) and is what Pop.show adds to a cartoon golem's picture (measured without it).
return function(T, Loader)
	local roblox = require("@lune/roblox") :: any
	local Vector3 = roblox.Vector3
	local CFrame = Loader.CFrame
	local GolemBuilder = Loader.requirePath("ReplicatedStorage.Shared.Builders.GolemBuilder")
	local GolemViewOutline = Loader.requirePath("ReplicatedStorage.Shared.Builders.GolemViewOutline")

	local function parts(root: any): { any }
		local out = {}
		for _, d in root:GetDescendants() do
			if d:IsA("BasePart") then
				table.insert(out, d)
			end
		end
		return out
	end

	-- the golem's own parts (not the outline's)
	local function own(model: any): { any }
		local out = {}
		for _, d in model:GetDescendants() do
			if d:IsA("BasePart") and not d:FindFirstAncestor(GolemViewOutline.Name) then
				table.insert(out, d)
			end
		end
		return out
	end

	-- the nearest and farthest point of a part's box along the camera's view
	local function depths(camera: any, part: any): (number, number)
		local look = camera.LookVector
		local h = part.Size / 2
		local cf = part.CFrame
		local reach = math.abs(cf.RightVector:Dot(look)) * h.X
			+ math.abs(cf.UpVector:Dot(look)) * h.Y
			+ math.abs(cf.LookVector:Dot(look)) * h.Z
		local mid = (cf.Position - camera.Position):Dot(look)
		return mid - reach, mid + reach
	end

	-- a picture's camera as Pop.show frames a golem
	local function framed(model: any): any
		local lo, hi = Vector3.new(math.huge, math.huge, math.huge), Vector3.new(-math.huge, -math.huge, -math.huge)
		for _, p in parts(model) do
			lo = Vector3.new(math.min(lo.X, p.CFrame.Position.X), math.min(lo.Y, p.CFrame.Position.Y), math.min(lo.Z, p.CFrame.Position.Z))
			hi = Vector3.new(math.max(hi.X, p.CFrame.Position.X), math.max(hi.Y, p.CFrame.Position.Y), math.max(hi.Z, p.CFrame.Position.Z))
		end
		local center = (lo + hi) / 2
		local at = center + Vector3.new(-0.3, 0.22, -1).Unit * ((hi - lo).Magnitude / 2 + 1.5) / math.sin(math.rad(15)) * 0.95
		return CFrame.lookAt(at, center)
	end

	-- every copy on its original's line of sight, every layer behind what is in front of it
	local function checkLinedUp(model: any, outline: any, camera: any, label: string)
		local golemFar = 0
		for _, p in own(model) do
			local _, far = depths(camera, p)
			golemFar = math.max(golemFar, far)
		end
		local front = golemFar
		for i, layer in GolemViewOutline.Layers do
			local copy = outline:FindFirstChild("Layer" .. i)
			T.truthy(copy, `{label}: layer {i}`)
			local near, far = math.huge, 0
			for _, p in parts(copy) do
				local a, b = depths(camera, p)
				near, far = math.min(near, a), math.max(far, b)
				T.eq(p.Material, roblox.Enum.Material.Neon, "flat")
				T.eq(p.Color, layer.Color, "the layer's colour")
				T.truthy(p.Anchored and not p.CanCollide and not p.CanQuery and not p.CanTouch, "decor")
			end
			T.truthy(near > front, `{label}: layer {i} behind what is in front of it ({near} > {front})`)
			front = far
		end
		-- the same line of sight: a copy's centre on the ray through its original's centre
		local originals = {}
		for _, p in own(model) do
			if p.Transparency <= GolemViewOutline.SeeThrough then
				table.insert(originals, p)
			end
		end
		for i = 1, #GolemViewOutline.Layers do
			local copies = parts(outline:FindFirstChild("Layer" .. i))
			T.eq(#copies, #originals, `{label}: layer {i} copies every part but the see-through ones`)
			for k, copy in copies do
				local original = originals[k]
				local a = (original.CFrame.Position - camera.Position).Unit
				local b = (copy.CFrame.Position - camera.Position).Unit
				T.truthy((a - b).Magnitude < 1e-4, `{label}: {copy.Name} lines up from the camera`)
				local grow = (copy.CFrame.Position - camera.Position).Magnitude / (original.CFrame.Position - camera.Position).Magnitude
				T.truthy(copy.Size.X > original.Size.X * grow, `{label}: {copy.Name} a little bigger than its original there`)
			end
		end
	end

	T.test("GolemViewOutline: layered copies behind the golem, lined up from the camera", function()
		for _, kind in { "PebbleGolem", "SilverSquire", "DragonKing", "CloudColossus" } do
			local model = GolemBuilder.build(kind)
			local camera = framed(model)
			local outline = GolemViewOutline.add(model, camera)
			T.truthy(outline, kind .. " outlined")
			T.eq(outline.Parent, model, "carried by the golem (a static picture)")
			T.eq(outline.Name, GolemViewOutline.Name)
			checkLinedUp(model, outline, camera, kind)
			-- the aura disc (see-through) makes no outline
			if model:FindFirstChild("Aura") then
				T.falsy(outline:FindFirstChild("Layer1"):FindFirstChild("Aura"), kind .. ": no outline round the aura")
			end
			-- again: replaced, never doubled
			GolemViewOutline.add(model, camera)
			local n = 0
			for _, child in model:GetChildren() do
				if child.Name == GolemViewOutline.Name then
					n += 1
				end
			end
			T.eq(n, 1, "one outline")
			GolemViewOutline.remove(model)
			T.falsy(model:FindFirstChild(GolemViewOutline.Name), "removed")
		end
	end)

	T.test("GolemViewOutline: a turning golem's outline (the inventory's detail view) follows it", function()
		local folder = roblox.Instance.new("Folder")
		local model = GolemBuilder.build("RoseKnight")
		model.Parent = folder
		local camera = framed(model)
		local outline = GolemViewOutline.add(model, camera, folder)
		T.eq(outline.Parent, folder, "a sibling")
		local rootHeight = model:GetAttribute("RootHeight")
		for _, turn in { 0.3, -0.25, 0.1 } do
			model:PivotTo(CFrame.new(0, rootHeight, 0) * CFrame.Angles(0, turn, 0))
			GolemViewOutline.follow(outline, model:GetPivot())
			checkLinedUp(model, outline, camera, `turned {turn}`)
		end
	end)

	T.test("GolemViewOutline: none with the camera inside the golem", function()
		local model = GolemBuilder.build("PebbleGolem")
		T.eq(GolemViewOutline.add(model, CFrame.new(0, 1.5, 0)), nil, "no outline from inside")
		T.falsy(model:FindFirstChild(GolemViewOutline.Name))
	end)

	T.test("GolemViewOutline: Pop.show outlines a cartoon golem's picture, nothing else", function()
		local Pop = Loader.requirePath("StarterPlayer.StarterPlayerScripts.Client.UI.Pop")
		local view = roblox.Instance.new("ViewportFrame")
		local golem = GolemBuilder.build("SilverSquire")
		T.eq(golem:GetAttribute("Toon"), true, "the cartoon look says so")
		Pop.show(view, golem)
		local outline = golem:FindFirstChild(GolemViewOutline.Name)
		T.truthy(outline, "outlined")
		local camera = view:FindFirstChildOfClass("Camera")
		checkLinedUp(golem, outline, camera.CFrame, "Pop.show")
		local classic = GolemBuilder.build("SilverSquire", nil, { Toon = false })
		Pop.show(roblox.Instance.new("ViewportFrame"), classic)
		T.falsy(classic:FindFirstChild(GolemViewOutline.Name), "the classic look: no outline")
	end)
end
