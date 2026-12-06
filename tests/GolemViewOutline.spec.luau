-- GolemViewOutline (owner 2026-11-30): the cartoon golems' outline in a ViewportFrame is layers
-- of copies of the golem pushed back from the camera: every copy lines up with the golem from
-- the camera, lies behind it (each layer behind the one before), grows by its layer's width, is
-- flat Neon in its layer's colour, skips see-through parts, follows a turning golem, is replaced
-- (never doubled) and is what Pop.show adds to a cartoon golem's picture (measured without it);
-- copies only what can show (true shapes checked from the camera, a wedge kept whole), never lets
-- the navy line past the light rim, stays within its part cap, and the inventory and the egg
-- panel build and drop it as the integrator's review asked (2026-12-06).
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

	-- a part's true shape (balls and Sphere meshes as ellipsoids, cylinders along X, wedges with
	-- their slope facing -Z and up, else a box)
	local function shapeOf(p: any): string
		local mesh = p:FindFirstChildOfClass("SpecialMesh")
		if mesh and mesh.MeshType == roblox.Enum.MeshType.Sphere then
			return "Ellipsoid"
		elseif p.ClassName == "WedgePart" then
			return "Wedge"
		elseif p.ClassName == "Part" and p.Shape == roblox.Enum.PartType.Ball then
			return "Ball"
		elseif p.ClassName == "Part" and p.Shape == roblox.Enum.PartType.Cylinder then
			return "Cylinder"
		end
		return "Box"
	end

	-- points on a part's true shape grown by `g` (a box: its corners, edge middles and face centres)
	local function samples(p: any, g: number): { any }
		local out = {}
		local cf, h = p.CFrame, p.Size / 2
		local shape = shapeOf(p)
		if shape == "Ball" or shape == "Ellipsoid" then
			local e = if shape == "Ball" then Vector3.one * math.min(h.X, h.Y, h.Z) else h
			e += Vector3.one * g
			for _, sx in { -1, 0, 1 } do
				for _, sy in { -1, 0, 1 } do
					for _, sz in { -1, 0, 1 } do
						local v = Vector3.new(sx, sy, sz)
						if v.Magnitude > 0 then
							v = v.Unit
							table.insert(out, cf * Vector3.new(v.X * e.X, v.Y * e.Y, v.Z * e.Z))
						end
					end
				end
			end
		elseif shape == "Cylinder" then
			local r = math.min(h.Y, h.Z) + g
			for _, x in { -(h.X + g), 0, h.X + g } do
				for k = 0, 7 do
					local a = k * math.pi / 4
					table.insert(out, cf * Vector3.new(x, r * math.cos(a), r * math.sin(a)))
				end
			end
		elseif shape == "Wedge" then
			-- (its right-angle corner and its legs' middles: a wedge's copy grows by the width each way,
			-- its slope tilting a little, so its sharpest tips may stand a hair past it: GolemViewOutline)
			local e = h + Vector3.one * g
			for _, sx in { -1, 1 } do
				local x = sx * e.X
				table.insert(out, cf * Vector3.new(x, -e.Y, e.Z))
				table.insert(out, cf * Vector3.new(x, -e.Y, 0))
				table.insert(out, cf * Vector3.new(x, 0, e.Z))
			end
		else
			local e = h + Vector3.one * g
			for _, sx in { -1, 0, 1 } do
				for _, sy in { -1, 0, 1 } do
					for _, sz in { -1, 0, 1 } do
						if sx ~= 0 or sy ~= 0 or sz ~= 0 then
							table.insert(out, cf * Vector3.new(sx * e.X, sy * e.Y, sz * e.Z))
						end
					end
				end
			end
		end
		return out
	end

	-- does the ray from `eye` toward `at` pass through part `c`'s true shape?
	local function hitsShape(c: any, eye: any, at: any): boolean
		local o = c.CFrame:PointToObjectSpace(eye)
		local d = c.CFrame:VectorToObjectSpace(at - eye)
		local h = c.Size / 2
		local shape = shapeOf(c)
		if shape == "Ball" or shape == "Ellipsoid" then
			local e = if shape == "Ball" then Vector3.one * math.min(h.X, h.Y, h.Z) else h
			local oo = Vector3.new(o.X / e.X, o.Y / e.Y, o.Z / e.Z)
			local dd = Vector3.new(d.X / e.X, d.Y / e.Y, d.Z / e.Z)
			local a, b, k = dd:Dot(dd), 2 * oo:Dot(dd), oo:Dot(oo) - 1
			local disc = b * b - 4 * a * k
			return disc >= 0 and (-b + math.sqrt(disc)) / (2 * a) >= 0
		elseif shape == "Cylinder" then
			local r = math.min(h.Y, h.Z)
			local tmin, tmax = 0, math.huge
			if math.abs(d.X) < 1e-9 then
				if math.abs(o.X) > h.X then
					return false
				end
			else
				local t1, t2 = (-h.X - o.X) / d.X, (h.X - o.X) / d.X
				tmin, tmax = math.max(tmin, math.min(t1, t2)), math.min(tmax, math.max(t1, t2))
			end
			local a = d.Y * d.Y + d.Z * d.Z
			local b = 2 * (o.Y * d.Y + o.Z * d.Z)
			local k = o.Y * o.Y + o.Z * o.Z - r * r
			if a < 1e-12 then
				return k <= 0 and tmin <= tmax
			end
			local disc = b * b - 4 * a * k
			if disc < 0 then
				return false
			end
			local q = math.sqrt(disc)
			return math.max(tmin, (-b - q) / (2 * a)) <= math.min(tmax, (-b + q) / (2 * a))
		end
		local tmin, tmax = 0, math.huge
		for _, axis in { "X", "Y", "Z" } do
			local oa, da, ha = o[axis], d[axis], h[axis]
			if math.abs(da) < 1e-9 then
				if math.abs(oa) > ha then
					return false
				end
			else
				local t1, t2 = (-ha - oa) / da, (ha - oa) / da
				tmin, tmax = math.max(tmin, math.min(t1, t2)), math.min(tmax, math.max(t1, t2))
				if tmin > tmax then
					return false
				end
			end
		end
		if shape == "Wedge" then
			-- (the solid side of the slope: z * hy >= y * hz, at either end of the ray's run in the box)
			local function solid(t: number): boolean
				local p = o + d * t
				return p.Z * h.Y - p.Y * h.Z >= -1e-6
			end
			return solid(tmin) or solid(tmax)
		end
		return true
	end

	-- is the ray toward `at` through any of `copies`?
	local function covered(copies: { any }, eye: any, at: any): boolean
		for _, c in copies do
			if hitsShape(c, eye, at) then
				return true
			end
		end
		return false
	end

	-- every layer behind what is in front of it, every copy on an original's line of sight and
	-- bigger than it there; seen from the camera (static pictures) the layer still covers every
	-- opaque part grown by the layer's width (its Slack aside): what it left out is hidden
	local function checkLinedUp(model: any, outline: any, camera: any, label: string)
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
		local previous: { Copies: { any }, Width: number, Depth: number }? = nil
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
						local mid = original.CFrame.Position
						local a2 = (mid - camera.Position).Unit
						local b2 = (p.CFrame.Position - camera.Position).Unit
						if (a2 - b2).Magnitude < 1e-4 then
							local grow = (p.CFrame.Position - camera.Position).Magnitude / (mid - camera.Position).Magnitude
							match = p.Size.X > original.Size.X * grow and p.Size.Y > original.Size.Y * grow
							break
						end
					end
				end
				T.truthy(match, `{label}: {p.Name} lines up with its original from the camera, bigger`)
			end
			T.truthy(near > front, `{label}: layer {i} behind what is in front of it ({near} > {front})`)
			front = far
			-- every opaque part's true shape, grown by the width less the slack, lies within the layer
			-- from the eye (what it left out is covered), the inner layer's copies within the outer one's
			local width = radius * layer.Width
			local inner = math.max(0, width * (1 - layer.Slack) - 1e-3)
			for _, original in originals do
				if not string.find(original.Name, "Toon") then
					for _, at in samples(original, inner) do
						T.truthy(covered(copies, camera.Position, at), `{label}: layer {i} covers {original.Name} from the camera`)
					end
				end
			end
			if previous then
				-- (a hair inside the inner copies' edges: a tenth of that layer's width, where it lies)
				local shrink = -0.1 * previous.Width * previous.Depth
				for _, c in previous.Copies do
					for _, at in samples(c, shrink) do
						T.truthy(covered(copies, camera.Position, at), `{label}: layer {i - 1}'s {c.Name} never past layer {i}`)
					end
				end
			end
			previous = { Copies = copies, Width = width, Depth = copy:GetAttribute("Depth") }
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
		local outline = GolemViewOutline.add(model, camera, folder, true)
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

	T.test("GolemViewOutline: an outer layer's slack never lets the inner line past it", function()
		local layers = GolemViewOutline.Layers
		for i = 2, #layers do
			local outer, inner = layers[i], layers[i - 1]
			T.truthy(outer.Width > inner.Width, "each layer reaches further than the one inside it")
			T.le(outer.Slack, (outer.Width - inner.Width) / outer.Width, `layer {i}: its slack within the gap`)
		end
	end)

	T.test("GolemViewOutline: the inventory's queue (the cards in sight first) and the controller's use of it", function()
		local a, b, c = roblox.Instance.new("ViewportFrame"), roblox.Instance.new("ViewportFrame"), roblox.Instance.new("ViewportFrame")
		a.Name, b.Name, c.Name = "A", "B", "C"
		local queue = { a, b, c }
		local seen = { C = true }
		local function inSight(v: any): boolean
			return seen[v.Name] == true
		end
		T.eq(GolemViewOutline.next(queue, inSight).Name, "C", "the one in sight first")
		T.eq(GolemViewOutline.next(queue, inSight).Name, "A", "then the queue's order")
		T.eq(GolemViewOutline.next(queue, inSight).Name, "B")
		T.eq(GolemViewOutline.next(queue, inSight), nil, "empty")
		-- GolemController: queued after every refresh, a few a frame on its Heartbeat, dropped on close
		local fs = require("@lune/fs")
		local code = fs.readFile(Loader.root .. "/src/client/Controllers/GolemController.luau")
		local refresh = string.match(code, "local function refresh%(%).-\nend\n")
		T.truthy(refresh and string.find(refresh, "queueOutlines(view)", 1, true), "refresh queues the waiting pictures")
		local watch = string.match(code, "local function watch%(.-\nend\n")
		T.truthy(watch and string.find(watch, "fillOutlines(view)", 1, true), "the open window's Heartbeat fills them")
		local fill = string.match(code, "local function fillOutlines%(.-\nend\n")
		T.truthy(
			fill and string.find(fill, "OutlinesPerFrame", 1, true) and string.find(fill, "GolemViewOutline.next", 1, true),
			"a few a frame, in sight first"
		)
		local close = string.match(code, "function GolemController%.close%(%).-\nend\n")
		T.truthy(close and string.find(close, "GolemViewOutline.clear(pictures(view))", 1, true), "close drops them")
		T.truthy(close and string.find(close, "table.clear(outlineQueue)", 1, true), "and the queue")
		local perFrame = tonumber(string.match(code, "GolemController%.OutlinesPerFrame = (%d+)"))
		T.truthy(perFrame and perFrame >= 1 and perFrame <= 3, "a few a frame")
	end)

	T.test("GolemViewOutline: the egg panel's cards get theirs from setLines, lose them only after a closed while", function()
		local EggPanel = Loader.requirePath("StarterPlayer.StarterPlayerScripts.Client.UI.EggPanel")
		local refs = EggPanel.build()
		local lines = EggPanel.lines("Stone", false, { PebbleGolem = true, CopperTinker = true, CobaltDiver = true, CoalChomper = true })
		EggPanel.apply(refs, "Stone", EggPanel.layout(#lines, false), 1)
		local cache: { [string]: any } = {}
		local function modelFor(kind: string): (any, any, number)
			local cached = cache[kind]
			if not cached then
				local model = GolemBuilder.build(kind)
				local center, radius = EggPanel.bounds(model)
				cached = { Model = model, Center = center, Radius = radius }
				cache[kind] = cached
			end
			return cached.Model, cached.Center, cached.Radius
		end
		EggPanel.setLines(refs, lines, modelFor)
		local function outlined(): number
			local n = 0
			for _, card in refs.Cards do
				for _, child in card.View:GetChildren() do
					if child:IsA("Model") and child:FindFirstChild(GolemViewOutline.Name) then
						n += 1
					end
				end
			end
			return n
		end
		T.eq(outlined(), #lines, "every shown card outlined")
		local models = {}
		for _, cached in cache do
			table.insert(models, cached.Model)
		end
		EggPanel.dropOutlines(models)
		T.eq(outlined(), 0, "dropped")
		EggPanel.setLines(refs, lines, modelFor)
		T.eq(outlined(), #lines, "back when the panel shows again (the same cards)")
		-- the controller drops them only after OutlineKeep closed, and a new show cancels it
		local fs = require("@lune/fs")
		local code = fs.readFile(Loader.root .. "/src/client/Controllers/EggPanelController.luau")
		T.truthy(string.find(code, "task.delay(EggPanelController.OutlineKeep", 1, true), "dropped after a closed while")
		T.truthy(string.find(code, "closedAt == stamp and current == nil", 1, true), "only if it stayed closed")
		local show = string.match(code, "local function show%(.-\nend\n")
		T.truthy(show and string.find(show, "closedAt = nil", 1, true), "showing again keeps them")
		local keep = tonumber(string.match(code, "EggPanelController%.OutlineKeep = (%d+)"))
		T.truthy(keep and keep >= 10, "a while")
	end)
end
