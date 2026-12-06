--[[
	MinerController: the Auto Miner's life on the client (MinerService,
	docs/plans/GOLEM_WORKERS_PLAN.md phases 6-8). Only looks: the server
	drills and hands the ore over.

	- While a miner near the camera works (its Job attribute has a running
	  job), its drill turns (the parts with Spin = true, one BulkMoveTo a
	  frame for all near miners) and its rock's cracks pulse.
	- Every ore it drills (its Made counter goes up): chips at the rock, a
	  crack sound, and the ore (its MadeOre colour) slides down the chute
	  out of its front and drops into the Ore Cleaner standing there.
	Miners farther than LookDistance get nothing: no work at all.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local OreData = require(Shared.Config.OreData)
local Sfx = require(script.Parent.Parent.Effects.Sfx)
local Vfx = require(script.Parent.Parent.Effects.Vfx)

local MinerController = {}

MinerController.LookDistance = 70 -- studs from the camera
MinerController.SpinSpeed = 9 -- radians a second
MinerController.SlideTime = 0.55 -- seconds down the chute
MinerController.DropTime = 0.3 -- seconds from the chute's end into the cleaner

local AXIS = CFrame.new(0, 0, 0.3) -- the drill's turning axis in the model (WorkerBuilder.miner)

type Miner = {
	Model: Model,
	Spin: { BasePart },
	Offsets: { CFrame }, -- each spinning part relative to the drill axis
	Cracks: { BasePart },
	Angle: number,
	Made: number,
	Connection: RBXScriptConnection?,
}

local miners: { [Model]: Miner } = {}
local frames: { CFrame } = {}
local parts: { BasePart } = {}

local function running(model: Model): boolean
	local job = model:GetAttribute("Job")
	if type(job) ~= "string" then
		return false
	end
	local fields = string.split(job, "|")
	return fields[2] ~= nil and fields[2] ~= "" and fields[3] ~= nil and fields[3] ~= ""
end

local function point(model: Model, name: string): Vector3?
	local base = model.PrimaryPart
	local a = if base then base:FindFirstChild(name) else nil
	return if a and a:IsA("Attachment") then a.WorldPosition else nil
end

-- The Ore Cleaner in front of a miner: the nearest cleaner model to its Output.
local function cleanerNear(at: Vector3): Model?
	local best, bestDistance = nil, 9
	for _, other in CollectionService:GetTagged("Machine") do
		if other:IsA("Model") and other:GetAttribute("MachineId") == "AutoCleaner" then
			local d = (other:GetPivot().Position - at).Magnitude
			if d < bestDistance then
				best, bestDistance = other, d
			end
		end
	end
	return best
end

-- One drilled ore: chips, a crack, the ore down the chute into the cleaner.
local function made(miner: Miner)
	local model = miner.Model
	local camera = Workspace.CurrentCamera
	local top, out = point(model, "ChuteTop"), point(model, "Output")
	if not camera or not top or not out or (top - camera.CFrame.Position).Magnitude > MinerController.LookDistance then
		return
	end
	local oreId = model:GetAttribute("MadeOre")
	local color = if type(oreId) == "string" and OreData.exists(oreId) then OreData.get(oreId).Color else Color3.fromRGB(150, 150, 158)
	Vfx.chips(top + Vector3.new(0, 0.6, 0), 6, Color3.fromRGB(150, 150, 158), 0.9)
	Sfx.play("RockCrunch", top, 0.9)
	local chunk = Instance.new("Part")
	chunk.Name = "MinedOre"
	chunk.Size = Vector3.new(0.75, 0.6, 0.7)
	chunk.Color = color
	chunk.Material = Enum.Material.Slate
	chunk.Anchored = true
	chunk.CanCollide = false
	chunk.CanQuery = false
	chunk.CanTouch = false
	chunk.CFrame = CFrame.new(top) * CFrame.Angles(0.4, 0.8, 0.2)
	chunk.Parent = Workspace
	local slide = TweenService:Create(chunk, TweenInfo.new(MinerController.SlideTime, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
		CFrame = CFrame.new(out) * CFrame.Angles(1.2, 1.6, 0.5),
	})
	slide.Completed:Connect(function()
		local cleaner = cleanerNear(out)
		local into = if cleaner then (point(cleaner, "Intake") or cleaner:GetPivot().Position + Vector3.new(0, 2, 0)) else out
		local drop = TweenService:Create(chunk, TweenInfo.new(MinerController.DropTime, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			CFrame = CFrame.new(into) * CFrame.Angles(2, 2.4, 0.8),
			Size = Vector3.new(0.3, 0.25, 0.3),
		})
		drop.Completed:Connect(function()
			chunk:Destroy()
		end)
		drop:Play()
	end)
	slide:Play()
end

local function watch(instance: Instance)
	if not instance:IsA("Model") or miners[instance] or instance:GetAttribute("MachineId") ~= "AutoMiner" then
		return
	end
	local model = instance :: Model
	local pivot = model:GetPivot()
	local axis = pivot * AXIS
	local spin, offsets, cracks = {}, {}, {}
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			if d:GetAttribute("Spin") == true then
				table.insert(spin, d)
				table.insert(offsets, axis:ToObjectSpace(d.CFrame))
			elseif d.Name == "OreCrack" then
				table.insert(cracks, d)
			end
		end
	end
	local miner: Miner = {
		Model = model,
		Spin = spin,
		Offsets = offsets,
		Cracks = cracks,
		Angle = 0,
		Made = tonumber(model:GetAttribute("Made")) or 0,
		Connection = nil,
	}
	miner.Connection = model:GetAttributeChangedSignal("Made"):Connect(function()
		local now = tonumber(model:GetAttribute("Made")) or 0
		if now > miner.Made then
			made(miner)
		end
		miner.Made = now
	end)
	miners[model] = miner
end

local function forget(instance: Instance)
	local miner = if instance:IsA("Model") then miners[instance] else nil
	if miner then
		if miner.Connection then
			miner.Connection:Disconnect()
		end
		miners[instance :: Model] = nil
	end
end

local function step(dt: number)
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local eye = camera.CFrame.Position
	table.clear(frames)
	table.clear(parts)
	local pulse = 0.5 + 0.5 * math.sin(os.clock() * 6)
	for model, miner in miners do
		if model.Parent == nil then
			continue
		end
		local pivot = model:GetPivot()
		if (pivot.Position - eye).Magnitude > MinerController.LookDistance or not running(model) then
			continue
		end
		miner.Angle = (miner.Angle + dt * MinerController.SpinSpeed) % (math.pi * 2)
		local axis = pivot * AXIS * CFrame.Angles(0, miner.Angle, 0)
		for i, part in miner.Spin do
			table.insert(parts, part)
			table.insert(frames, axis * miner.Offsets[i])
		end
		for _, crack in miner.Cracks do
			crack.Transparency = 0.5 - 0.5 * pulse
		end
	end
	if #parts > 0 then
		Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

-- Internals for the Lune tests only.
MinerController._test = {
	miners = miners,
	watch = watch,
	running = running,
}

function MinerController.init() end

function MinerController.start()
	CollectionService:GetInstanceAddedSignal("Machine"):Connect(watch)
	CollectionService:GetInstanceRemovedSignal("Machine"):Connect(forget)
	for _, instance in CollectionService:GetTagged("Machine") do
		watch(instance)
	end
	RunService.RenderStepped:Connect(function(dt: number)
		local ok, err = pcall(step :: any, dt)
		if not ok then
			warn(`[MinerController] {err}`)
		end
	end)
end

return MinerController
