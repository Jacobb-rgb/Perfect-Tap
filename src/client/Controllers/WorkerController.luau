--[[
	WorkerController: the Golem Workers on the client (WorkerConfig,
	WorkerService, docs/plans/GOLEM_WORKERS_PLAN.md).

	The server makes no golem parts: each Golem Pad model (tagged
	WorkerService.Tag "GolemPad") carries its golem's attributes (WorkerId,
	State, Since, Floor, Fill, Sack) and every client builds the golem
	itself (WorkerBuilder.golem) on the pad's Home attachment while the pad
	is near the camera.

	Phase 2: the golem stands on its pad while it is home (Idle / Waiting)
	with its sack showing Fill; away on a trip (Phase 4) it isn't drawn
	here. One check every CheckEvery seconds for all pads (build near,
	drop far, follow a moved pad); no per-frame work.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local WorkerConfig = require(Shared.Config.WorkerConfig)
local WorkerBuilder = require(Shared.Builders.WorkerBuilder)

local WorkerController = {}

WorkerController.Tag = "GolemPad" -- WorkerService.Tag
WorkerController.ShowDistance = 140 -- studs from the camera: golems are built within
WorkerController.HideDistance = 160 -- and dropped past this (no flicker at the edge)
WorkerController.CheckEvery = 0.5

type Entry = {
	Pad: Model,
	Golem: Model?,
	Home: CFrame?,
	Connections: { RBXScriptConnection },
}

local entries: { [Model]: Entry } = {}
local folder: Folder? = nil

local function getFolder(): Folder
	local f = folder
	if f and f.Parent then
		return f
	end
	local made = Instance.new("Folder")
	made.Name = "GolemWorkers"
	made.Parent = Workspace
	folder = made
	return made
end

local function homeOf(pad: Model): CFrame?
	local base = pad.PrimaryPart
	local home = if base then base:FindFirstChild("Home") else nil
	if home and home:IsA("Attachment") then
		return home.WorldCFrame
	end
	return nil
end

-- Is the pad's golem at home (drawn on its pad)?
function WorkerController.atHome(pad: Model): boolean
	local worker = pad:GetAttribute("WorkerId")
	if type(worker) ~= "number" or worker <= 0 then
		return false
	end
	local state = pad:GetAttribute("State")
	return state == nil or state == WorkerConfig.States.Idle or state == WorkerConfig.States.Waiting
end

local function dropGolem(entry: Entry)
	local golem = entry.Golem
	if golem then
		golem:Destroy()
		entry.Golem = nil
		entry.Home = nil
	end
end

local function paintFill(entry: Entry)
	local golem = entry.Golem
	if golem then
		local fill = entry.Pad:GetAttribute("Fill")
		WorkerBuilder.setFill(golem, if type(fill) == "number" then fill else 0)
	end
end

-- Builds, drops or moves one pad's golem for a camera at `eye`.
local function update(entry: Entry, eye: Vector3)
	local pad = entry.Pad
	local home = homeOf(pad)
	if not home or not WorkerController.atHome(pad) then
		dropGolem(entry)
		return
	end
	local distance = (home.Position - eye).Magnitude
	if entry.Golem == nil then
		if distance > WorkerController.ShowDistance then
			return
		end
		local golem = WorkerBuilder.golem(0)
		entry.Golem = golem
		paintFill(entry)
		golem.Parent = getFolder()
	elseif distance > WorkerController.HideDistance then
		dropGolem(entry)
		return
	end
	local golem = entry.Golem :: Model
	if entry.Home ~= home then
		entry.Home = home
		golem:PivotTo(home)
	end
end

local function forget(pad: Model)
	local entry = entries[pad]
	if not entry then
		return
	end
	entries[pad] = nil
	for _, connection in entry.Connections do
		connection:Disconnect()
	end
	dropGolem(entry)
end

local function track(instance: Instance)
	if not instance:IsA("Model") or entries[instance] then
		return
	end
	local pad = instance :: Model
	local entry: Entry = { Pad = pad, Golem = nil, Home = nil, Connections = {} }
	entries[pad] = entry
	table.insert(
		entry.Connections,
		pad:GetAttributeChangedSignal("Fill"):Connect(function()
			paintFill(entry)
		end)
	)
	local camera = Workspace.CurrentCamera
	if camera then
		update(entry, camera.CFrame.Position)
	end
end

local function checkAll()
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local eye = camera.CFrame.Position
	for pad, entry in entries do
		if pad.Parent == nil then
			forget(pad)
		else
			update(entry, eye)
		end
	end
end

-- Internals for the Lune tests only.
WorkerController._test = {
	entries = entries,
	track = track,
	forget = forget,
	checkAll = checkAll,
}

function WorkerController.init() end

function WorkerController.start()
	CollectionService:GetInstanceAddedSignal(WorkerController.Tag):Connect(track)
	CollectionService:GetInstanceRemovedSignal(WorkerController.Tag):Connect(function(instance: Instance)
		if instance:IsA("Model") then
			forget(instance)
		end
	end)
	for _, instance in CollectionService:GetTagged(WorkerController.Tag) do
		track(instance)
	end
	task.spawn(function()
		while true do
			task.wait(WorkerController.CheckEvery)
			checkAll()
		end
	end)
end

return WorkerController
