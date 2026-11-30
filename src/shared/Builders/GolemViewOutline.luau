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

	  add(model, camera, parent?) -> Model?   the outline of `model` seen from
	      `camera` (a CFrame: only its Position counts), a Model named Name
	      (a Model "Layer<i>" per layer) in
	      `parent` (default: in `model`, which then carries it from view to
	      view while the camera stays the same); nil when the camera is inside
	      the golem's bounds. An outline `model` already holds is replaced.
	  follow(outline, pivot)   `model` was turned or moved to `pivot` (its
	      GetPivot after a PivotTo): the outline (a sibling) goes with it.
	  remove(model)            drops the outline `model` holds (before bounds
	      are measured again).
	Pure: only creates Instances (the Lune specs and previews run it).
]]

local GolemBuilder = require(script.Parent.GolemBuilder)

local GolemViewOutline = {}

GolemViewOutline.Name = "ViewOutline"
-- the layers from the golem out (Width: how far each reaches past the golem's parts, per stud of
-- its radius): the stickers' navy line, then a light rim round it (a die-cut sticker's edge), so
-- the outline shows on the inventory's dark wells as on the bright cards
GolemViewOutline.Layers = {
	{ Color = GolemBuilder.OutlineColor, Width = 0.04 },
	{ Color = Color3.fromRGB(244, 240, 255), Width = 0.07 },
} :: { { Color: Color3, Width: number } }
GolemViewOutline.SeeThrough = 0.2 -- parts more see-through than this make no outline
GolemViewOutline.MinDepth = 2 -- the copy at least this far back (times the golem's distance)
GolemViewOutline.Margin = 1.2 -- and this much further than the nearest of it needs

-- The centre and radius of a model's parts (their boxes' corners).
local function bounds(model: Instance): (Vector3, number)
	local lo = Vector3.new(math.huge, math.huge, math.huge)
	local hi = -lo
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			local cf, h = d.CFrame, d.Size / 2
			for _, sx in { -1, 1 } do
				for _, sy in { -1, 1 } do
					for _, sz in { -1, 1 } do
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

function GolemViewOutline.remove(model: Instance)
	for _, child in model:GetChildren() do
		if child.Name == GolemViewOutline.Name and child:IsA("Model") then
			child:Destroy()
		end
	end
end

function GolemViewOutline.add(model: Model, camera: CFrame, parent: Instance?): Model?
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
	for i, layer in GolemViewOutline.Layers do
		local width = radius * layer.Width
		local depth = math.max(GolemViewOutline.MinDepth, GolemViewOutline.Margin * far / (distance - radius - width))
		far = depth * (distance + radius + width)
		local copy = Instance.new("Model")
		copy.Name = "Layer" .. i
		for _, d in model:GetDescendants() do
			if d:IsA("BasePart") and d.Transparency <= GolemViewOutline.SeeThrough and not d:IsDescendantOf(outline) then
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
				part.Size = (d.Size + Vector3.one * (2 * width)) * depth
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
