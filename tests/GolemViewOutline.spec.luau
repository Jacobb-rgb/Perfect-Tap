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

	-- does the ray from `eye` toward `at` pass through the box `cf` x `half`?
	local function rayHits(cf: any, half: any, eye: any, at: any): boolean
		local o = cf:PointToObjectSpace(eye)
		local d = cf:VectorToObjectSpace(at - eye)
		local tmin, tmax = 0, math.huge
		for _, axis in { "X", "Y", "Z" } do
			local oa, da, ha = o[axis], d[axis], half[axis]
			if math.abs(da) < 1e-9 then
				if math.abs(oa) > ha then
					return false
				end
			else
				local t1, t2 = (-ha - oa) / da, (ha - oa) / da
				if t1 > t2 then
					t1, t2 = t2, t1
				end
				tmin, tmax = math.max(tmin, t1), math.min(tmax, t2)
				if tmin > tmax then
					return false
				end
			end
		end
		return true
	end

	-- every layer behind what is in front of it, every copy on an original's line of sight and
	-- bigger than it there; seen from the camera (static pictures) the layer still covers every
	-- opaque part grown by the layer's width (its Slack aside): what it left out is hidden
	local function checkLinedUp(model: any, outline: any, camera: any, label: string, turning: boolean?)
		local golemFar = 0
		for _, p in own(model) do
			local _, far = depths(camera, p)
			golemFar = math.max(golemFar, far)
		end
		local front = golemFar
		local originals = {}
		for _, p in own(model) do
			if p.Transparency <= GolemViewOutline.SeeThrough then
				table.insert(originals, p)
			end
		end
		local radius = 0
		do
			local lo, hi = Vector3.new(math.huge, math.huge, math.huge), Vector3.new(-math.huge, -math.huge, -math.huge)
			for _, p in own(model) do
				for _, sx in { -1, 1 } do
					for _, sy in { -1, 1 } do
						for _, sz in { -1, 1 } do
							local at = p.CFrame * Vector3.new(sx * p.Size.X / 2, sy * p.Size.Y / 2, sz * p.Size.Z / 2)
							lo = Vector3.new(math.min(lo.X, at.X), math.min(lo.Y, at.Y), math.min(lo.Z, at.Z))
							hi = Vector3.new(math.max(hi.X, at.X), math.max(hi.Y, at.Y), math.max(hi.Z, at.Z))
						end
					end
				end
			end
			radius = (hi - lo).Magnitude / 2
		end
		local layers = 0
		for i, layer in GolemViewOutline.Layers do
			local copy = outline:FindFirstChild("Layer" .. i)
			if not copy then
				continue
			end
			layers += 1
			local copies = parts(copy)
			T.truthy(#copies > 0 and #copies <= #originals, `{label}: layer {i} copies some of the golem's parts`)
			local near, far = math.huge, 0
			for _, p in copies do
				local a, b = depths(camera, p)
				near, far = math.min(near, a), math.max(far, b)
				T.eq(p.Material, roblox.Enum.Material.Neon, "flat")
				T.eq(p.Color, layer.Color, "the layer's colour")
				T.truthy(p.Anchored and not p.CanCollide and not p.CanQuery and not p.CanTouch, "decor")
				T.falsy(string.find(p.Name, "Toon"), "the cartoon's own slabs are never copied")
				-- an original of that name on the same line of sight, the copy bigger there
				local match = false
				for _, original in originals do
					if original.Name == p.Name then
						local a2 = (original.CFrame.Position - camera.Position).Unit
						local b2 = (p.CFrame.Position - camera.Position).Unit
						if (a2 - b2).Magnitude < 1e-4 then
							local grow = (p.CFrame.Position - camera.Position).Magnitude
								/ (original.CFrame.Position - camera.Position).Magnitude
							match = p.Size.X > original.Size.X * grow and p.Size.Y > original.Size.Y * grow
							break
						end
					end
				end
				T.truthy(match, `{label}: {p.Name} lines up with its original from the camera, bigger`)
			end
			T.truthy(near > front, `{label}: layer {i} behind what is in front of it ({near} > {front})`)
			front = far
			if not turning then
				-- every opaque part, grown by the width less the slack, lies within the layer from the eye
				local width = radius * layer.Width
				local inner = width * (1 - layer.Slack) - 1e-3
				for _, original in originals do
					if string.find(original.Name, "Toon") then
						continue
					end
					local h = original.Size / 2 + Vector3.one * math.max(0, inner)
					for _, sx in { -1, 1 } do
						for _, sy in { -1, 1 } do
							for _, sz in { -1, 1 } do
								local at = original.CFrame * Vector3.new(sx * h.X, sy * h.Y, sz * h.Z)
								local hit = false
								for _, c in copies do
									if rayHits(c.CFrame, c.Size / 2, camera.Position, at) then
										hit = true
										break
									end
								end
								T.truthy(hit, `{label}: layer {i} covers {original.Name} from the camera`)
							end
						end
					end
				end
			end
		end
		T.truthy(layers >= 1, `{label}: at least one layer`)
		T.le(#parts(outline), GolemViewOutline.MaxParts, `{label}: within the outline's part cap`)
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
				for _, layer in outline:GetChildren() do
					T.falsy(layer:FindFirstChild("Aura"), kind .. ": no outline round the aura")
				end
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
			checkLinedUp(model, outline, camera, `turned {turn}`, true)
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

	T.test("GolemViewOutline: every golem's picture outline within its part cap (integrator review 2026-12-06)", function()
		local GolemConfig = Loader.requirePath("ReplicatedStorage.Shared.Config.GolemConfig")
		local Pop = Loader.requirePath("StarterPlayer.StarterPlayerScripts.Client.UI.Pop")
		local golemParts, outlineParts = 0, 0
		for _, golem in GolemConfig.List do
			local model = GolemBuilder.build(golem.Id)
			local n = GolemBuilder.partCount(model)
			Pop.show(roblox.Instance.new("ViewportFrame"), model, Vector3.new(-0.3, 0.22, -1))
			local outline = model:FindFirstChild(GolemViewOutline.Name)
			T.truthy(outline, golem.Id .. " outlined")
			local m = #parts(outline)
			T.le(m, GolemViewOutline.MaxParts, golem.Id .. ": within MaxParts")
			T.le(m, n * 1.5, `{golem.Id}: at most 1.5 x its own parts ({m} for {n})`)
			golemParts += n
			outlineParts += m
		end
		-- (all the copies once were 2 x the golem's parts: only what can show is copied now)
		T.le(outlineParts, golemParts * 1.2, `on average about the golem's own parts ({outlineParts} for {golemParts})`)
	end)

	T.test("GolemViewOutline: the inventory's pictures wait for their outline, get it a few a frame, drop it on close", function()
		local Pop = Loader.requirePath("StarterPlayer.StarterPlayerScripts.Client.UI.Pop")
		local GolemView = Loader.requirePath("StarterPlayer.StarterPlayerScripts.Client.UI.GolemView")
		local holder = roblox.Instance.new("Frame")
		local picture = GolemView.picture(holder, "RoseKnight", 120)
		local view = picture:FindFirstChildOfClass("ViewportFrame")
		T.truthy(view, "a 3D picture")
		local model = GolemViewOutline.waiting(view)
		T.truthy(model, "it waits for its outline (Pop.show left it out)")
		T.eq(model:GetAttribute(GolemViewOutline.Later), true)
		T.truthy(GolemViewOutline.fill(view), "built from the picture's own camera")
		T.falsy(GolemViewOutline.waiting(view), "no longer waiting")
		checkLinedUp(model, model:FindFirstChild(GolemViewOutline.Name), view:FindFirstChildOfClass("Camera").CFrame, "filled")
		GolemViewOutline.clear({ view })
		T.falsy(model:FindFirstChild(GolemViewOutline.Name), "dropped when the window closes")
		T.truthy(GolemViewOutline.waiting(view), "waiting again")
		-- a picture shown without the mark gets it at once
		local other = GolemBuilder.build("RoseKnight")
		Pop.show(roblox.Instance.new("ViewportFrame"), other)
		T.truthy(other:FindFirstChild(GolemViewOutline.Name), "Pop.show's own pictures: at once")
	end)
end
