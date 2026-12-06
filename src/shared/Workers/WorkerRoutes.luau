--[[
	WorkerRoutes: where a Golem Worker walks (pure; WorkerController draws it,
	the tests check it). The server never needs positions: a trip's times are
	WorkerConfig's (WalkSeconds); each client paces its golem along the real
	route below to fit them.

	A route is a list of world points from the golem's pad to its deposit:
	out of the plot onto its plot road, north to the quarry rim road, down
	the quarry ramp, then
	  Quarry           past the Gate to the deposit
	  Ember Caves      through the quarry and the DEPTHS portal
	  Deep Hollow      on through the Ember Caves' back tunnel
	  floors 4-6       to the quarry's elevator stop, a ride (the golem is
	                   hidden for RideLength studs' worth of time), then from
	                   the floor's own elevator stop to the deposit
	The deposit: WorkerConfig.DepositDepth studs past the floor's Gate
	(toward its back, -Z), spot `spot` of DepositSpots round it.
	Heights are the points' own (roads 0, floors at their ground); the client
	snaps the golem onto the ground under it.
]]

local MineFloors = require(script.Parent.Parent.Config.MineFloors)
local WorkerConfig = require(script.Parent.Parent.Config.WorkerConfig)
local WorldLayout = require(script.Parent.Parent.Config.WorldLayout)

local WorkerRoutes = {}

WorkerRoutes.RideLength = 60 -- studs of route time spent in the elevator (hidden)
WorkerRoutes.StandOff = 3.6 -- studs between the golem and its deposit rock

export type Route = {
	Points: { Vector3 },
	Ride: { [number]: boolean }, -- segment i (Points[i] -> Points[i + 1]) is the elevator ride
	Lengths: { number }, -- segment lengths (a ride: RideLength)
	Total: number,
}

local QUARRY_ROAD_Z = -112 -- the quarry rim road (WorldLayout.Roads)
local PLOT_ROAD_X = 70 -- the plot roads, |x|
local PLOT_FRONT_X = WorldLayout.PlotGrid.FrontX -- the pads' road-side edge, |x|
local QUARRY_LANE_X = 4 -- through the quarry, between its rock spots

local function floorAt(floorId: string, offset: Vector3): Vector3
	local floor = MineFloors.ById[floorId]
	local origin = if floor then MineFloors.Placement[floor.Index].Position else Vector3.new(0, 0, 0)
	return origin + offset
end

-- The centre of the golems' deposits on a floor.
function WorkerRoutes.depositCentre(floorId: string): Vector3
	local mine = WorkerConfig.MineById[floorId]
	if not mine then
		return Vector3.new(0, 0, 0)
	end
	return floorAt(floorId, mine.Gate + Vector3.new(0, 0, -WorkerConfig.DepositDepth))
end

-- Deposit spot `spot` (1..DepositSpots): where its rock sits, and where the golem stands (facing it).
function WorkerRoutes.deposit(floorId: string, spot: number): (Vector3, CFrame)
	local centre = WorkerRoutes.depositCentre(floorId)
	local n = WorkerConfig.DepositSpots
	local k = (math.floor(spot) - 1) % n
	local angle = k / n * math.pi * 2
	-- two rings so neighbours don't touch
	local radius = WorkerConfig.DepositRadius + (if k % 2 == 0 then 0 else 4)
	local rock = centre + Vector3.new(math.cos(angle) * radius, 0, math.sin(angle) * radius)
	local out = Vector3.new(math.cos(angle), 0, math.sin(angle))
	local stand = rock + out * WorkerRoutes.StandOff
	return rock, CFrame.lookAt(stand, Vector3.new(rock.X, stand.Y, rock.Z))
end

-- The route from a pad's Home (world) to deposit `spot` of `floorId`.
function WorkerRoutes.route(home: Vector3, floorId: string, spot: number): Route
	local side = if home.X < 0 then -1 else 1
	local points: { Vector3 } = { home }
	local ride: { [number]: boolean } = {}
	local function add(p: Vector3)
		table.insert(points, p)
	end
	-- out of the plot onto its road, north to the rim road, down the ramp
	add(Vector3.new(side * (PLOT_FRONT_X + 0.5), 0.3, home.Z))
	add(Vector3.new(side * PLOT_ROAD_X, 0, home.Z))
	add(Vector3.new(side * PLOT_ROAD_X, 0, QUARRY_ROAD_Z))
	add(Vector3.new(0, 0, QUARRY_ROAD_Z))
	add(WorldLayout.Quarry.RampTo)
	local mine = WorkerConfig.MineById[floorId]
	if mine and mine.Ride then
		local quarry = WorkerConfig.MineById.Quarry
		add(floorAt("Quarry", quarry.Elevator))
		ride[#points] = true -- the next segment is the ride
		add(floorAt(floorId, mine.Elevator))
		add(floorAt(floorId, mine.Gate))
	elseif floorId == "Quarry" then
		add(floorAt("Quarry", WorkerConfig.MineById.Quarry.Gate))
	elseif mine then
		-- through the quarry to the DEPTHS portal and into the Ember Caves
		add(Vector3.new(QUARRY_LANE_X, -12, -200))
		add(Vector3.new(0, -12, -222))
		add(Vector3.new(0, -12, -246))
		local ember = WorkerConfig.MineById.EmberCaves
		add(floorAt("EmberCaves", ember.Entrance))
		add(floorAt("EmberCaves", ember.Gate))
		if floorId == "DeepHollow" then
			-- on through the caves' back tunnel
			add(Vector3.new(0, -12, -360))
			add(Vector3.new(0, -40, -394))
			add(floorAt("DeepHollow", mine.Gate))
		end
	end
	local _, stand = WorkerRoutes.deposit(floorId, spot)
	add(stand.Position)
	local lengths: { number } = {}
	local total = 0
	for i = 1, #points - 1 do
		local length = if ride[i] then WorkerRoutes.RideLength else (points[i + 1] - points[i]).Magnitude
		lengths[i] = length
		total += length
	end
	return { Points = points, Ride = ride, Lengths = lengths, Total = total }
end

--[[
	Where on `route` the golem is at `fraction` (0 = home .. 1 = at its
	deposit): its position, the way it faces (flat), and whether it is in
	the elevator (hidden).
]]
function WorkerRoutes.at(route: Route, fraction: number): (Vector3, Vector3, boolean)
	local points = route.Points
	if #points < 2 or route.Total <= 0 then
		return points[1] or Vector3.new(0, 0, 0), Vector3.new(0, 0, -1), false
	end
	local d = math.clamp(fraction, 0, 1) * route.Total
	for i = 1, #points - 1 do
		local length = route.Lengths[i]
		if d <= length or i == #points - 1 then
			local a, b = points[i], points[i + 1]
			local t = if length > 0 then math.clamp(d / length, 0, 1) else 1
			local flat = Vector3.new(b.X - a.X, 0, b.Z - a.Z)
			local facing = if flat.Magnitude > 1e-3 then flat.Unit else Vector3.new(0, 0, -1)
			if route.Ride[i] then
				return (if t < 0.5 then a else b), facing, true
			end
			return a:Lerp(b, t), facing, false
		end
		d -= length
	end
	return points[#points], Vector3.new(0, 0, -1), false
end

return WorkerRoutes
