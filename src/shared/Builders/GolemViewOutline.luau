--[[
	The cartoon golems' navy outline in a ViewportFrame (owner 2026-11-30
	"Ano, přidej": the inventory's 3D pictures outlined like the followers).
	A Highlight draws nothing in a ViewportFrame, so the outline is parts:
	for each of Layers, a copy of the golem in the layer's colour, every
	part a little bigger (the layer's Width of the golem's radius on every
	side), pushed back from the camera and grown by the same factor (every
	point P goes to Eye + (P - Eye) * Depth). Seen from the camera it covers
	exactly the golem's picture grown by the outline, and all of it lies
	behind the golem (each layer behind the one before), so only the rims
	show round the silhouette (and in gaps narrower than the outline, like a
	drawn one): the stickers' navy line, then a light die-cut edge that
	keeps it seen on the inventory's dark wells.
	Neon: flat colours, whatever the frame's light. See-through parts (the
	aura discs, a visor's glass) make no outline, like the shop stickers.
	It is only right from that one camera: a picture whose camera moves
	builds it again; a golem turning in place takes it along with follow.
	As many parts per layer as the golem has (a static ViewportFrame is
	drawn once and kept as a picture; the turning detail view is the one
	live one).

	  add(model, camera, parent?, turning?) -> Model?   the outline of `model` seen from
	      `camera` (a CFrame: only its Position counts), a Model named Name
	      (a Model "Layer<i>" per layer) in
	      `parent` (default: in `model`, which then carries it from view to
	      view while the camera stays the same); nil when the camera is inside
	      the golem's bounds. An outline `model` already holds is replaced.
	      `turning`: the golem will turn in place (follow): only parts covered
	      from every side are left out, not those hidden from this camera.
	  follow(outline, pivot)   `model` was turned or moved to `pivot` (its
	      GetPivot after a PivotTo): the outline (a sibling) goes with it.
	  remove(model)            drops the outline `model` holds (before bounds
	      are measured again).
	Pure: only creates Instances (the Lune specs and previews run it).
]]

local GolemBuilder = require(script.Parent.GolemBuilder)

local GolemViewOutline = {}

GolemViewOutline.Name = "ViewOutline"
-- a picture's golem with this attribute gets no outline from Pop.show: whoever shows it builds it
-- later (fill: the inventory, a few a frame, the cards on screen first) and drops it (clear)
GolemViewOutline.Later = "OutlineLater"
-- the layers from the golem out (Width: how far each reaches past the golem's parts, per stud of
-- its radius): the stickers' navy line, then a light rim round it (a die-cut sticker's edge), so
-- the outline shows on the inventory's dark wells as on the bright cards
-- Slack and Boxes: see silhouette below (the light rim's outer edge may be a touch coarser: the
-- navy line in front of it keeps the golem's exact shape). An outer layer's Slack stays within
-- (its Width - the inner one's) / its Width (here 0.43): what it leaves out never lets the inner
-- layer's copy reach past its own, so the navy line never notches through the light edge.
GolemViewOutline.Layers = {
	{ Color = GolemBuilder.OutlineColor, Width = 0.04, Slack = 0.5, Boxes = false },
	{ Color = Color3.fromRGB(244, 240, 255), Width = 0.07, Slack = 0.4, Boxes = true },
} :: { { Color: Color3, Width: number, Slack: number, Boxes: boolean } }
GolemViewOutline.SeeThrough = 0.2 -- parts more see-through than this make no outline
-- an outline's parts at most (a HUGE golem's both layers would pass it: it keeps only the last,
-- the light rim, which shows on every background; the outer layers are worked out first and an
-- inner one is skipped unseen when it can't fit: it never keeps fewer parts than the one outside it)
GolemViewOutline.MaxParts = 240
-- Only parts that can reach past the silhouette are copied (integrator review 2026-12-06: copying
-- them all tripled a picture's parts): a part whose grown box lies inside a bigger block's grown box
-- (with the layer's Slack of its width: face decor standing a hair proud of its face) is covered by
-- that block's copy; the cartoon look's own slabs (HeadToon*, BodyToon*) always are. A layer with
-- Boxes copies a rounded block (GolemBuilder.round: the block, its Fill and four Edges) as one box.
GolemViewOutline.MinDepth = 2 -- the copy at least this far back (times the golem's distance)
GolemViewOutline.Margin = 1.2 -- and this much further than the nearest of it needs

-- The centre and radius of a model's parts (their boxes' corners).
local SIGNS = { -1, 1 }

local function bounds(model: Instance): (Vector3, number)
	local lo = Vector3.new(math.huge, math.huge, math.huge)
	local hi = -lo
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			local cf, h = d.CFrame, d.Size / 2
			for _, sx in SIGNS do
				for _, sy in SIGNS do
					for _, sz in SIGNS do
						local at = cf * Vector3.new(sx * h.X, sy * h.Y, sz * h.Z)
						lo = Vector3.new(math.min(lo.X, at.X), math.min(lo.Y, at.Y), math.min(lo.Z, at.Z))
						hi = Vector3.new(math.max(hi.X, at.X), math.max(hi.Y, at.Y), math.max(hi.Z, at.Z))
					end
				end
			end
		end
	end
	if lo.X > hi.X then
		return Vector3.zero, 0
	end
	return (lo + hi) / 2, (hi - lo).Magnitude / 2
end

-- Where the copy of a pivot goes (pushed back from the eye by `depth`, the same turn).
local function pushed(pivot: CFrame, eye: Vector3, depth: number): CFrame
	return CFrame.new(eye + (pivot.Position - eye) * depth) * pivot.Rotation
end

-- Can a part's box stand for its shape (it may cover others)? A plain block, no mesh.
local function solidBox(p: BasePart): boolean
	return p:IsA("Part") and p.Shape == Enum.PartType.Block and not p:FindFirstChildWhichIsA("DataModelMesh")
end

type Source = { Part: BasePart, Size: Vector3, Solid: boolean }
-- a kept block that may cover others: its grown box, bounding radius, and (seen from an eye) the
-- direction and cosine of its cone
type Block = { CFrame: CFrame, Half: Vector3, Radius: number, Name: string, Dir: Vector3, Cos: number }

-- Does the ray from the eye (`o`: in the box's frame) along `d` (the box's frame) pass through
-- the box of half size `half`, in front of the eye (the slab test, unrolled)?
local function rayHits(o: Vector3, d: Vector3, half: Vector3): boolean
	local tmin, tmax = 0, math.huge
	if math.abs(d.X) < 1e-9 then
		if math.abs(o.X) > half.X then
			return false
		end
	else
		local t1, t2 = (-half.X - o.X) / d.X, (half.X - o.X) / d.X
		if t1 > t2 then
			t1, t2 = t2, t1
		end
		tmin, tmax = math.max(tmin, t1), math.min(tmax, t2)
		if tmin > tmax then
			return false
		end
	end
	if math.abs(d.Y) < 1e-9 then
		if math.abs(o.Y) > half.Y then
			return false
		end
	else
		local t1, t2 = (-half.Y - o.Y) / d.Y, (half.Y - o.Y) / d.Y
		if t1 > t2 then
			t1, t2 = t2, t1
		end
		tmin, tmax = math.max(tmin, t1), math.min(tmax, t2)
		if tmin > tmax then
			return false
		end
	end
	if math.abs(d.Z) < 1e-9 then
		return math.abs(o.Z) <= half.Z
	end
	local t1, t2 = (-half.Z - o.Z) / d.Z, (half.Z - o.Z) / d.Z
	if t1 > t2 then
		t1, t2 = t2, t1
	end
	return math.max(tmin, t1) <= math.min(tmax, t2)
end

-- A box's 8 corners (`cf`, half size `h`), in the world.
local function cornersOf(cf: CFrame, h: Vector3): { Vector3 }
	local out = table.create(8)
	for _, sx in SIGNS do
		for _, sy in SIGNS do
			for _, sz in SIGNS do
				table.insert(out, cf * Vector3.new(sx * h.X, sy * h.Y, sz * h.Z))
			end
		end
	end
	return out
end

-- What a layer copies of `model` (copies grown by `width` that can show past the others, see
-- above): the biggest first, each kept unless a kept block's grown box holds its grown box, or,
-- seen from `eye` (a picture that never turns), hides it: every corner of its grown box behind
-- or in front of that box (the copies all lie along the same rays, so it adds nothing there).
local function silhouette(model: Instance, width: number, slack: number, boxes: boolean, eye: Vector3?): { Source }
	local parts: { BasePart } = {}
	local byName: { [string]: BasePart } = {}
	for _, d in model:GetDescendants() do
		if
			d:IsA("BasePart")
			and d.Transparency <= GolemViewOutline.SeeThrough
			and not string.find(d.Name, "Toon")
			and not d:FindFirstAncestor(GolemViewOutline.Name)
		then
			table.insert(parts, d)
			byName[d.Name] = byName[d.Name] or d
		end
	end
	-- a rounded block's outer box (Boxes: the block stands for its twins at that size; either way
	-- it covers what lies inside it, less its vertical edges' cut: 0.42 of their radius)
	local twinOf: { [string]: string } = {} -- a twin's block
	local outer: { [string]: Vector3 } = {}
	local cut: { [string]: number } = {}
	for name, p in byName do
		local base = string.match(name, "^(.+)Fill$")
		local block = if base then byName[base] else nil
		local edge = if base then byName[base .. "Edge1"] else nil
		if base and block and edge and solidBox(block) then
			outer[base] = Vector3.new(block.Size.X, block.Size.Y, math.max(block.Size.Z, p.Size.Z))
			cut[base] = 0.42 * math.min(edge.Size.Y, edge.Size.Z) / 2
			twinOf[name] = base
			for i = 1, 4 do
				twinOf[base .. "Edge" .. i] = base
			end
		end
	end
	local candidates: { Source } = {}
	local covers: { [Source]: Vector3 } = {} -- (a rounded block covers with its outer box)
	local own: { [Source]: string } = {} -- (a twin is never left out for its own block's box)
	for _, p in parts do
		if not (boxes and twinOf[p.Name]) then
			local box = if byName[p.Name] == p then outer[p.Name] else nil
			local family = box ~= nil
			local source = { Part = p, Size = if box and boxes then box else p.Size, Solid = solidBox(p) }
			if family then
				-- (the rounding is on the vertical edges only)
				covers[source] = outer[p.Name] - Vector3.new(2 * cut[p.Name], 0, 2 * cut[p.Name])
			end
			own[source] = twinOf[p.Name]
			table.insert(candidates, source)
		end
	end
	local function volume(c: Source): number
		local size = if covers[c] then outer[c.Part.Name] else c.Size
		return size.X * size.Y * size.Z
	end
	table.sort(candidates, function(a, b)
		return volume(a) > volume(b)
	end)
	local reach = width * (1 + slack)
	local kept: { Source } = {}
	local blocks: { Block } = {}
	for _, c in candidates do
		local cf = c.Part.CFrame
		local grown = c.Size / 2 + Vector3.one * width
		local pr = grown.Magnitude
		local toward = if eye then (cf.Position - eye).Unit else Vector3.zero
		local points: { Vector3 }? = nil
		local covered = false
		for _, b in blocks do
			if b.Name == own[c] then
				continue
			end
			-- (a quick no: seen from the eye, its centre outside the block's cone; else its centre too
			-- far from the block's for its box to fit)
			if eye then
				if toward:Dot(b.Dir) < b.Cos then
					continue
				end
			elseif (cf.Position - b.CFrame.Position).Magnitude + pr > b.Radius * 1.75 then
				continue
			end
			local corners: { Vector3 } = points or cornersOf(cf, grown)
			points = corners
			local inside = true
			local o = if eye then b.CFrame:PointToObjectSpace(eye) else Vector3.zero
			for _, at in corners do
				if eye then
					inside = rayHits(o, b.CFrame:VectorToObjectSpace(at - eye), b.Half)
				else
					local q = b.CFrame:PointToObjectSpace(at)
					inside = math.abs(q.X) <= b.Half.X and math.abs(q.Y) <= b.Half.Y and math.abs(q.Z) <= b.Half.Z
				end
				if not inside then
					break
				end
			end
			if inside then
				covered = true
				break
			end
		end
		if not covered then
			table.insert(kept, c)
			if c.Solid then
				local half = (covers[c] or c.Size) / 2 + Vector3.one * reach
				local radiusB = half.Magnitude
				local dir, cos = Vector3.zero, -1
				if eye then
					local rel = cf.Position - eye
					local dist = rel.Magnitude
					dir = rel / math.max(dist, 1e-6)
					cos = if radiusB < dist then math.cos(math.asin(radiusB / dist)) else -1
				end
				table.insert(blocks, { CFrame = cf, Half = half, Radius = radiusB, Name = c.Part.Name, Dir = dir, Cos = cos })
			end
		end
	end
	return kept
end

function GolemViewOutline.remove(model: Instance)
	for _, child in model:GetChildren() do
		if child.Name == GolemViewOutline.Name and child:IsA("Model") then
			child:Destroy()
		end
	end
end

function GolemViewOutline.add(model: Model, camera: CFrame, parent: Instance?, turning: boolean?): Model?
	GolemViewOutline.remove(model)
	local center, radius = bounds(model)
	if radius <= 0 or #GolemViewOutline.Layers == 0 then
		return nil
	end
	local eye = camera.Position
	local distance = (center - eye).Magnitude
	local widest = GolemViewOutline.Layers[#GolemViewOutline.Layers].Width * radius
	if distance - radius - widest <= 0.05 then
		return nil
	end
	local pivot = model:GetPivot()
	local outline = Instance.new("Model")
	outline.Name = GolemViewOutline.Name
	-- each layer behind the one before (the first behind the golem): its nearest point, pushed
	-- back, further than the farthest of what is in front of it
	local far = distance + radius -- (the farthest point in front so far, from the eye)
	-- (a picture that turns its golem can't trust what hides what from one eye)
	local from = if turning then nil else eye
	-- (the outer layers first: an inner one is worked out only when it can still fit the cap)
	local layers = GolemViewOutline.Layers
	local sources: { { Source } } = {}
	local last = layers[#layers]
	sources[#layers] = silhouette(model, radius * last.Width, last.Slack, last.Boxes, from)
	local total = #sources[#layers]
	local first = #layers
	for i = #layers - 1, 1, -1 do
		if total + #sources[i + 1] > GolemViewOutline.MaxParts then
			break
		end
		local layer = layers[i]
		local kept = silhouette(model, radius * layer.Width, layer.Slack, layer.Boxes, from)
		if total + #kept > GolemViewOutline.MaxParts then
			break
		end
		sources[i] = kept
		total += #kept
		first = i
	end
	for i, layer in GolemViewOutline.Layers do
		if i < first then
			continue
		end
		local width = radius * layer.Width
		local depth = math.max(GolemViewOutline.MinDepth, GolemViewOutline.Margin * far / (distance - radius - width))
		far = depth * (distance + radius + width)
		local copy = Instance.new("Model")
		copy.Name = "Layer" .. i
		for _, source in sources[i] do
			local d = source.Part
			do
				local part = d:Clone()
				for _, child in part:GetChildren() do
					if not child:IsA("DataModelMesh") then
						child:Destroy()
					end
				end
				local rel = pivot:ToObjectSpace(d.CFrame)
				part.Anchored = true
				part.CanCollide = false
				part.CanTouch = false
				part.CanQuery = false
				part.CastShadow = false
				part.Massless = true
				part.Transparency = 0
				part.Reflectance = 0
				part.Material = Enum.Material.Neon
				part.Color = layer.Color
				-- (every shape grows by the width each way; a wedge's slope tilts a little with it, so its
				-- sharpest tip may stand a hair past its copy: grown as an offset triangle instead, a thin
				-- wing panel's tips shot out in long spikes the approved look never had)
				part.Size = (source.Size + Vector3.one * (2 * width)) * depth
				part.CFrame = pushed(pivot, eye, depth) * CFrame.new(rel.Position * depth) * rel.Rotation
				part.Parent = copy
			end
		end
		copy.WorldPivot = pushed(pivot, eye, depth)
		copy:SetAttribute("Eye", eye)
		copy:SetAttribute("Depth", depth)
		copy.Parent = outline
	end
	outline.Parent = parent or model
	return outline
end

-- The next picture of a waiting queue to outline (taken out of it): the first one in sight, else
-- the first (GolemController: the cards in the grid's window first).
function GolemViewOutline.next(queue: { ViewportFrame }, inSight: (ViewportFrame) -> boolean): ViewportFrame?
	for i, view in queue do
		if inSight(view) then
			return table.remove(queue, i)
		end
	end
	return table.remove(queue, 1)
end

-- The cartoon golem in a picture (a ViewportFrame) that still waits for its outline, or nil.
function GolemViewOutline.waiting(view: Instance): Model?
	if not view:IsA("ViewportFrame") then
		return nil
	end
	for _, child in view:GetChildren() do
		if child:IsA("Model") and child:GetAttribute("Toon") == true and not child:FindFirstChild(GolemViewOutline.Name) then
			return child
		end
	end
	return nil
end

-- Builds a waiting picture's outline from its own camera; true when one was built.
function GolemViewOutline.fill(view: ViewportFrame): boolean
	local model = GolemViewOutline.waiting(view)
	local camera = view:FindFirstChildOfClass("Camera")
	if model and camera then
		return GolemViewOutline.add(model, camera.CFrame) ~= nil
	end
	return false
end

-- Drops the outlines of pictures (a closed window: their parts go, they wait again).
function GolemViewOutline.clear(views: { ViewportFrame })
	for _, view in views do
		for _, child in view:GetChildren() do
			if child:IsA("Model") then
				GolemViewOutline.remove(child)
			end
		end
	end
end

function GolemViewOutline.follow(outline: Model, pivot: CFrame)
	for _, layer in outline:GetChildren() do
		local eye = layer:GetAttribute("Eye")
		local depth = layer:GetAttribute("Depth")
		if layer:IsA("Model") and typeof(eye) == "Vector3" and type(depth) == "number" then
			layer:PivotTo(pushed(pivot, eye, depth))
		end
	end
end

return GolemViewOutline
