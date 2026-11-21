--[[
	The Vault lobby package (src/server/World/Lobby/Vault): the Blaster Vault,
	its giant statues and jungle trees. Budget (agreed with the lobby layout:
	<= 3500 parts, <= 6 lights, <= 12 particle emitters), mobile finish (no
	shadows from small or neon parts), hooks (VaultCounter, LightingZone, the
	Spin hologram), determinism, and that everything stays inside the
	reserved footprints.
]]
return function(T, Loader)
	local roblox = require("@lune/roblox") :: any
	local Vector3 = roblox.Vector3
	local Vault = Loader.requirePath("ServerScriptService.Server.World.Lobby.Vault")
	local Rng = Loader.requirePath("ReplicatedStorage.Shared.Util.Rng")
	local LightingConfig = Loader.requirePath("ReplicatedStorage.Shared.Config.LightingConfig")

	local function build()
		local m = roblox.Instance.new("Model")
		m.Name = "Vault"
		Vault.build(m, Rng.new("Lobby/Vault"))
		return m
	end

	local built = build()

	local function parts(root): { any }
		local out = {}
		for _, d in root:GetDescendants() do
			if d:IsA("BasePart") then
				table.insert(out, d)
			end
		end
		return out
	end

	T.test("the vault package builds its four models", function()
		for _, name in { "BlasterVault", "VaultStatueWest", "VaultStatueEast", "VaultTrees" } do
			T.truthy(built:FindFirstChild(name), name .. " exists")
		end
		T.truthy(type(Vault.build) == "function", "exports build()")
		T.truthy(type(Vault.Replaces) == "table", "exports Replaces")
	end)

	T.test("the vault package stays inside its budget", function()
		local count, lights, emitters = 0, 0, 0
		for _, d in built:GetDescendants() do
			if d:IsA("BasePart") then
				count += 1
			elseif d:IsA("PointLight") or d:IsA("SpotLight") or d:IsA("SurfaceLight") then
				lights += 1
			elseif d:IsA("ParticleEmitter") then
				emitters += 1
			end
		end
		T.lt(count, 3501, "parts (" .. count .. ")")
		T.lt(lights, 7, "lights (" .. lights .. ")")
		T.lt(emitters, 13, "particle emitters (" .. emitters .. ")")
	end)

	T.test("few see-through parts (phones: overdraw)", function()
		local seeThrough = 0
		for _, p in parts(built) do
			if p.Transparency > 0.01 and p.Transparency < 0.99 then
				seeThrough += 1
			end
		end
		-- the glass front's panes and two light shafts; the crystals are opaque glass with glowing tips
		T.le(seeThrough, 24, "semi-transparent parts (" .. seeThrough .. ")")
	end)

	T.test("small and neon parts cast no shadow, everything is anchored", function()
		for _, p in parts(built) do
			T.truthy(p.Anchored, p.Name .. " anchored")
			local big = math.max(p.Size.X, p.Size.Y, p.Size.Z) >= 4
			if not big or p.Material == roblox.Enum.Material.Neon then
				T.falsy(p.CastShadow, p:GetFullName() .. " casts no shadow")
			end
		end
	end)

	T.test("hooks: the counter, the interior lighting zone, the spinning hologram", function()
		local counters, zones = 0, 0
		for _, p in parts(built) do
			if p:HasTag("VaultCounter") then
				counters += 1
			end
			if p:HasTag("LightingZone") then
				zones += 1
				local preset = p:GetAttribute("Preset")
				T.truthy(LightingConfig.Presets[preset], "zone preset " .. tostring(preset) .. " exists")
				T.falsy(p.CanCollide, "zone does not collide")
				T.falsy(p.CanQuery, "zone is not raycast")
				T.falsy(p.CanTouch, "zone is not touched")
				T.eq(p.Transparency, 1, "zone is invisible")
			end
		end
		T.eq(counters, 1, "one VaultCounter")
		T.eq(zones, 1, "one LightingZone")
		for _, name in { "VaultHologram", "VaultGems" } do
			local m = built:FindFirstChild(name, true)
			T.truthy(m and m:HasTag("Spin"), name .. " spins")
			T.truthy(m and m.PrimaryPart, name .. " has a pivot part")
		end
	end)

	-- The box round parts' 8 corners each, in `frame`'s axes (the world's when nil).
	local function cornerBox(list: { any }, frame: any?): (any, any)
		local lo = Vector3.new(math.huge, math.huge, math.huge)
		local hi = -lo
		for _, p in list do
			local h = p.Size / 2
			for _, sx in { -1, 1 } do
				for _, sy in { -1, 1 } do
					for _, sz in { -1, 1 } do
						local w = p.CFrame * roblox.CFrame.new(sx * h.X, sy * h.Y, sz * h.Z)
						local c = (if frame then frame:ToObjectSpace(w) else w).Position
						lo = Vector3.new(math.min(lo.X, c.X), math.min(lo.Y, c.Y), math.min(lo.Z, c.Z))
						hi = Vector3.new(math.max(hi.X, c.X), math.max(hi.Y, c.Y), math.max(hi.Z, c.Z))
					end
				end
			end
		end
		return lo, hi
	end

	T.test("its blasters are the game's round ones, no long rifles (owner 2026-11-21)", function()
		local MinigunBlaster = Loader.requirePath("ReplicatedStorage.Shared.Builders.MinigunBlaster")
		local Kit = Loader.requirePath("ServerScriptService.Server.World.Lobby.Vault.Kit")
		local guns, spots = 0, {}
		for _, d in built:GetDescendants() do
			if d:IsA("Model") and d.Name == "DecorBlaster" then
				guns += 1
				local list = parts(d)
				T.truthy(#list >= 40 and #list <= MinigunBlaster.MaxParts, `a round blaster's parts ({#list})`)
				for _, p in list do
					T.falsy(Kit.MinigunSkip[p.Name], "no details too small to see: " .. p.Name)
				end
				T.truthy(d:HasTag("NoStuds"), "a round blaster keeps its smooth look (no studs)")
				local spot = d:GetAttribute("Spot")
				spots[spot] = (spots[spot] or 0) + 1
			end
		end
		T.eq(guns, 8, "the statues' two, the gable's two, the hologram's, the counter's and the rack's two")
		for spot, n in { Statue = 2, Gable = 2, Hologram = 1, Counter = 1, Rack = 2 } do
			T.eq(spots[spot], n, spot .. " blasters")
		end
		for _, name in { "VaultStatueWest", "VaultStatueEast", "VaultHologram" } do
			local holder = built:FindFirstChild(name, true)
			T.truthy(holder and holder:FindFirstChild("DecorBlaster"), name .. " holds a round blaster")
		end
	end)

	T.test("its round blasters sit right: on the spin axis, back to back, on their pegs, on the counter", function()
		local Kit = Loader.requirePath("ServerScriptService.Server.World.Lobby.Vault.Kit")
		local bySpot: { [string]: { any } } = {}
		for _, d in built:GetDescendants() do
			if d:IsA("Model") and d.Name == "DecorBlaster" then
				local spot = d:GetAttribute("Spot")
				bySpot[spot] = bySpot[spot] or {}
				table.insert(bySpot[spot], d)
			end
		end
		local function body(gun: any): { any }
			local out = {}
			for _, p in parts(gun) do
				if not Kit.MinigunLoose[p.Name] then
					table.insert(out, p)
				end
			end
			return out
		end
		-- the hologram turns about its pivot's Y axis: its round body's middle sits on that axis
		local holo = built:FindFirstChild("VaultHologram", true)
		local lo, hi = cornerBox(body(bySpot.Hologram[1]))
		local mid, pivot = (lo + hi) / 2, holo.PrimaryPart.CFrame.Position
		local off = Vector3.new(mid.X - pivot.X, 0, mid.Z - pivot.Z).Magnitude
		T.truthy(off < 0.15, `the hologram's blaster turns on the spot ({off} studs off the axis)`)
		-- the gable's two: their round backs together
		local gap = math.huge
		local a, b = body(bySpot.Gable[1]), body(bySpot.Gable[2])
		for _, p in a do
			local alo, ahi = cornerBox({ p })
			for _, q in b do
				local blo, bhi = cornerBox({ q })
				local dx = math.max(0, blo.X - ahi.X, alo.X - bhi.X)
				local dy = math.max(0, blo.Y - ahi.Y, alo.Y - bhi.Y)
				local dz = math.max(0, blo.Z - ahi.Z, alo.Z - bhi.Z)
				gap = math.min(gap, math.sqrt(dx * dx + dy * dy + dz * dz))
			end
		end
		T.truthy(gap <= 0.3, `the gable's blasters back to back ({gap} apart)`)
		-- the rack: every peg holds a body from below, no gun in the board, the rows apart
		local pegs, rackGuns = 0, bySpot.Rack
		for _, peg in parts(built) do
			if peg.Name == "RackPeg" then
				pegs += 1
				local below = math.huge
				for _, gun in rackGuns do
					for _, p in body(gun) do
						local plo, phi = cornerBox({ p }, peg.CFrame)
						local h = peg.Size / 2
						if plo.X <= h.X and phi.X >= -h.X and plo.Z <= h.Z and phi.Z >= -h.Z and plo.Y >= -0.05 then
							below = math.min(below, plo.Y - h.Y)
						end
					end
				end
				T.truthy(below >= -0.03 and below <= 0.1, `a rack blaster's body lies on its peg ({below} above it)`)
			end
		end
		T.eq(pegs, 4, "two pegs a rack blaster")
		local board = built:FindFirstChild("RackBoard", true)
		local rows = {}
		for _, gun in rackGuns do
			local glo, ghi = cornerBox(parts(gun), board.CFrame)
			T.truthy(glo.Z >= board.Size.Z / 2 - 0.01, `a rack blaster stays out of the board ({glo.Z})`)
			table.insert(rows, { glo.Y, ghi.Y })
		end
		table.sort(rows, function(x, y)
			return x[1] > y[1]
		end)
		T.truthy(rows[1][1] - rows[2][2] >= 0.1, `the rack's rows apart ({rows[1][1] - rows[2][2]})`)
		-- the counter's: standing on its back, nothing in the wood, nothing hanging over it
		local counter = built:FindFirstChild("Counter", true)
		local top = counter.CFrame.Position.Y + counter.Size.Y / 2
		local clo = cornerBox(parts(bySpot.Counter[1]))
		T.truthy(math.abs(clo.Y - top) <= 0.05, `the counter's blaster stands on the counter ({clo.Y - top})`)
	end)

	T.test("the vault package is deterministic", function()
		local a, b = parts(built), parts(build())
		T.eq(#a, #b, "same part count")
		for i = 1, #a, 37 do
			T.truthy((a[i].CFrame.Position - b[i].CFrame.Position).Magnitude < 1e-4, "part " .. i .. " at the same place")
		end
	end)

	T.test("everything stays inside the reserved footprints", function()
		-- the agreed footprints (plus a small margin), in lobby coordinates
		local origin = Vault.origin()
		local boxes = {
			{ center = Vector3.new(0, 0, 112.4), half = Vector3.new(34.5, 0, 33.5) }, -- the vault
			{ center = Vector3.new(-43, 0, 92), half = Vector3.new(13.5, 0, 12.5) },
			{ center = Vector3.new(43, 0, 92), half = Vector3.new(13.5, 0, 12.5) },
		}
		for _, t in Vault.Trees do
			table.insert(
				boxes,
				{ center = (origin * roblox.CFrame.new(t[1], 0, t[2])).Position, half = Vector3.new(t[4] + 5, 0, t[4] + 5) }
			)
		end
		local outside = 0
		for _, p in parts(built) do
			local pos = p.CFrame.Position
			if pos.Y < 30 then -- the ground level (canopies, beams and the hologram are high up)
				local inside = false
				for _, b in boxes do
					if math.abs(pos.X - b.center.X) <= b.half.X and math.abs(pos.Z - b.center.Z) <= b.half.Z then
						inside = true
						break
					end
				end
				if not inside then
					outside += 1
				end
			end
		end
		T.eq(outside, 0, "parts outside the footprints")
	end)
end
