--[[
	WorkerController: the Golem Workers on the client (WorkerConfig,
	WorkerService, docs/plans/GOLEM_WORKERS_PLAN.md).

	Golems. The server makes no golem parts: each Golem Pad model (tagged
	"GolemPad") carries its golem's attributes (WorkerId, State, Since,
	Until, Floor, Fill, Spot) and every client builds the golem itself
	(clones of one WorkerBuilder build) where the golem is now:
	  home (Idle / Waiting)  on its pad, breathing (Waiting: relaxed)
	  ToMine / Returning     on its route (WorkerRoutes), paced to the trip's
	                         Since .. Until; hidden while it rides the elevator
	  Mining                 at its own deposit (a rock only clients build)
	                         slamming it, chips flying, the cracks glowing
	The sack shows Fill. A golem is built while it is within ShowDistance of
	the camera (at most BuildPerCheck new ones a check, nearest first) and
	dropped past HideDistance; within AnimateDistance its limbs move (one
	BulkMoveTo a frame for all), farther it only follows its route. The
	check runs every CheckEvery seconds in a pcall.

	The window. Your own pads get a "Golem" prompt (PromptConfig: E / Y) on
	their console; it opens WorkerView for that golem (State.Workers plus
	the server clock). Its buttons only send WorkerAction requests (the
	server decides everything); the answer (ActionResult Action "Worker")
	shows on the note line. It closes on X, B, Backspace, walking away
	(WorkerView.CloseRange), respawning or another panel opening (MenuPanels).
]]

local CollectionService = game:GetService("CollectionService")
local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local PromptConfig = require(Shared.Config.PromptConfig)
local WorkerConfig = require(Shared.Config.WorkerConfig)
local WorkerBuilder = require(Shared.Builders.WorkerBuilder)
local WorkerPose = require(Shared.Workers.WorkerPose)
local WorkerRoutes = require(Shared.Workers.WorkerRoutes)
local Net = require(Shared.Net)
local Format = require(Shared.Util.Format)
local MonetizationConfig = require(Shared.Config.MonetizationConfig)
local WorkerView = require(script.Parent.Parent.UI.WorkerView)
local Sfx = require(script.Parent.Parent.Effects.Sfx)
local Vfx = require(script.Parent.Parent.Effects.Vfx)
local MenuPanels = require(script.Parent.Parent.Util.MenuPanels)
local TouchControls = require(script.Parent.Parent.Util.TouchControls)
local HudController = require(script.Parent.HudController)
local PromptController = require(script.Parent.PromptController)
local StateController = require(script.Parent.StateController)

local WorkerController = {}

WorkerController.Name = "WorkerController"
WorkerController.Tag = "GolemPad" -- WorkerService.Tag
WorkerController.ShowDistance = 120 -- studs from the camera: golems are built within
WorkerController.HideDistance = 140 -- and dropped past this (no flicker at the edge)
WorkerController.AnimateDistance = 60 -- limbs move within this
WorkerController.CheckEvery = 0.5
WorkerController.BuildPerCheck = 3 -- new golems a check, nearest first
WorkerController.WarnEvery = 30 -- seconds between two warnings of a failing check
WorkerController.PromptName = "WorkerPrompt"
WorkerController.ResultTimeout = 5
WorkerController.MessageTime = 3
WorkerController.SellConfirmTime = 3 -- a SELL "SURE?" waits this long for the second press
WorkerController.GroundEvery = 0.25 -- seconds between two ground checks of a walking golem

local S = WorkerConfig.States
local CLOSE_ACTION = "TerraForgeWorkerClose"
local CLOSE_PRIORITY = Enum.ContextActionPriority.High.Value + 10
local GOOD = Color3.fromRGB(130, 240, 120)
local BAD = Color3.fromRGB(255, 120, 110)
local CHIPS = Color3.fromRGB(150, 150, 158)

type Entry = {
	Pad: Model,
	Golem: Model?,
	Rig: WorkerPose.Rig?,
	Frames: { CFrame },
	Rock: Model?,
	RockAt: Vector3?,
	Route: WorkerRoutes.Route?,
	RouteKey: string?,
	Connections: { RBXScriptConnection },
	Prompt: ProximityPrompt?,
	Where: CFrame?,
	Pose: string, -- a WorkerPose.Pose
	Hidden: boolean,
	Distance: number,
	GroundY: number?,
	GroundAt: number,
	LastCycle: number,
	LastStep: number,
	Phase: number, -- a per-golem time offset (golems don't move in step)
}

local entries: { [Model]: Entry } = {}
local folder: Folder? = nil
local templates: { [string]: Model } = {} -- one cached build per golem kind
local lastWarn = -math.huge
local rayParams: RaycastParams? = nil

---------------------------------------------------------------- golems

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

-- A new golem of `kindId`: a clone of that kind's one cached build (WorkerBuilder.golem,
-- restyled to the kind's look).
local function newGolem(kindId: string): Model
	local kind = WorkerConfig.kind(kindId)
	local built = templates[kind.Id]
	if not built then
		local made = WorkerBuilder.golem(0)
		if kind.Look then
			WorkerBuilder.restyle(made, kind.Look)
		end
		templates[kind.Id] = made
		built = made
	end
	return (built :: Model):Clone()
end

local function serverNow(): number
	return Workspace:GetServerTimeNow()
end

local function num(v: any): number
	return if type(v) == "number" and v == v then v else 0
end

local function homeOf(pad: Model): CFrame?
	local base = pad.PrimaryPart
	local home = if base then base:FindFirstChild("Home") else nil
	if home and home:IsA("Attachment") then
		return home.WorldCFrame
	end
	return nil
end

local function routeOf(entry: Entry, home: CFrame, floorId: string, spot: number): WorkerRoutes.Route
	local key = `{math.floor(home.X)},{math.floor(home.Z)}|{floorId}|{spot}`
	local route = entry.Route
	if route and entry.RouteKey == key then
		return route
	end
	local made = WorkerRoutes.route(home.Position, floorId, spot)
	entry.Route = made
	entry.RouteKey = key
	return made
end

--[[
	Where the pad's golem is at server time `now`: its Root's CFrame, its
	pose and whether it is hidden (riding the elevator). nil when the pad
	has no golem.
]]
function WorkerController.where(entry: Entry, now: number): (CFrame?, string, boolean)
	local pad = entry.Pad
	local id = pad:GetAttribute("WorkerId")
	local home = homeOf(pad)
	if type(id) ~= "number" or id <= 0 or not home then
		local none: WorkerPose.Pose = "Idle"
		return nil, none, true
	end
	local state = pad:GetAttribute("State")
	local floorId = pad:GetAttribute("Floor")
	local spot = num(pad:GetAttribute("Spot"))
	local resting: WorkerPose.Pose = if state == S.Waiting then "Wait" else "Idle"
	if type(floorId) ~= "string" or not WorkerConfig.MineById[floorId] then
		return home, resting, false
	end
	if state == S.ToMine or state == S.Returning then
		local since, untilAt = num(pad:GetAttribute("Since")), num(pad:GetAttribute("Until"))
		local p = math.clamp((now - since) / math.max(1, untilAt - since), 0, 1)
		local route = routeOf(entry, home, floorId, math.max(1, spot))
		local back = state == S.Returning
		local pos, facing, ride = WorkerRoutes.at(route, if back then 1 - p else p)
		if back then
			facing = -facing
		end
		local walking: WorkerPose.Pose = "Walk"
		return CFrame.lookAt(pos, pos + facing), walking, ride
	elseif state == S.Mining then
		local _, stand = WorkerRoutes.deposit(floorId, math.max(1, spot))
		local mining: WorkerPose.Pose = "Mine"
		return stand, mining, false
	end
	return home, resting, false
end

local function rays(): RaycastParams
	local params = rayParams
	if params then
		return params
	end
	local made = RaycastParams.new()
	made.FilterType = Enum.RaycastFilterType.Exclude
	made.IgnoreWater = true
	rayParams = made
	return made
end

-- The ground height under `at` (a walking golem stands on it), or nil (none near).
local function groundUnder(at: Vector3): number?
	local params = rays()
	local skip: { Instance } = { getFolder() }
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(skip, player.Character)
		end
	end
	params.FilterDescendantsInstances = skip
	local hit = Workspace:Raycast(at + Vector3.new(0, 8, 0), Vector3.new(0, -24, 0), params)
	return if hit then hit.Position.Y else nil
end

local function dropRock(entry: Entry)
	local rock = entry.Rock
	if rock then
		rock:Destroy()
		entry.Rock = nil
		entry.RockAt = nil
	end
end

local function dropGolem(entry: Entry)
	local golem = entry.Golem
	if golem then
		golem:Destroy()
		entry.Golem = nil
		entry.Rig = nil
	end
	dropRock(entry)
end

local function paintFill(entry: Entry)
	local golem = entry.Golem
	if golem then
		local fill = entry.Pad:GetAttribute("Fill")
		WorkerBuilder.setFill(golem, if type(fill) == "number" then fill else 0)
	end
end

-- The golem's Root CFrame on the ground (walking golems follow the ground under them).
local function grounded(entry: Entry, cf: CFrame, pose: string): CFrame
	if pose ~= "Walk" and pose ~= "Mine" then
		return cf
	end
	local now = os.clock()
	if now - entry.GroundAt >= WorkerController.GroundEvery then
		entry.GroundAt = now
		local y = groundUnder(cf.Position)
		-- (only a ground near the route's own height: never a roof or a cave far below)
		entry.GroundY = if y and math.abs(y - cf.Position.Y) < 8 then y else nil
	end
	local y = entry.GroundY
	if y then
		return CFrame.new(cf.Position.X, y, cf.Position.Z) * cf.Rotation
	end
	return cf
end

local function ensureRock(entry: Entry, floorId: string, spot: number)
	if entry.Rock then
		return
	end
	local at = WorkerRoutes.deposit(floorId, math.max(1, spot))
	local y = groundUnder(at)
	local spotPos = if y and math.abs(y - at.Y) < 8 then Vector3.new(at.X, y, at.Z) else at
	local rock = WorkerBuilder.deposit()
	rock:PivotTo(CFrame.new(spotPos) * CFrame.Angles(0, (spot % 7) * 0.9, 0))
	rock.Parent = getFolder()
	entry.Rock = rock
	entry.RockAt = spotPos
end

local function build(entry: Entry)
	local golem = newGolem(tostring(entry.Pad:GetAttribute("Kind") or WorkerConfig.DefaultKind))
	entry.Golem = golem
	entry.Rig = WorkerPose.rig(golem)
	entry.Frames = {}
	paintFill(entry)
	local cf = entry.Where
	if cf then
		golem:PivotTo(cf)
	end
	golem.Parent = getFolder()
end

-- Moves (and poses, when near) one built golem for this frame.
local function pose(entry: Entry, now: number, animate: boolean)
	local golem, rig, cf = entry.Golem, entry.Rig, entry.Where
	if not golem or not rig or not cf then
		return
	end
	local root = grounded(entry, cf, entry.Pose)
	if animate then
		local t = os.clock() + entry.Phase
		WorkerPose.frames(rig, root, entry.Pose, t, entry.Frames)
		Workspace:BulkMoveTo(rig.Parts, entry.Frames, Enum.BulkMoveMode.FireCFrameChanged)
		-- the slam: chips and a thud once a cycle; heavy steps
		if entry.Pose == "Mine" then
			local cycle = math.floor(t / WorkerPose.MineCycle)
			local c = (t % WorkerPose.MineCycle) / WorkerPose.MineCycle
			local rock = entry.Rock
			if rock then
				WorkerBuilder.setDeposit(rock, c)
			end
			if cycle ~= entry.LastCycle and c >= WorkerPose.MineImpact then
				entry.LastCycle = cycle
				local at = entry.RockAt
				if at then
					Vfx.chips(at + Vector3.new(0, 1.6, 0), 5, CHIPS, 0.8)
					Sfx.play("RockTok", at, 0.7)
				end
			end
		elseif entry.Pose == "Walk" then
			local step = math.floor(t * WorkerPose.StepRate * 2)
			if step ~= entry.LastStep then
				entry.LastStep = step
				if entry.Distance < 40 then
					Sfx.play("RockCrunch", root.Position, 0.55)
				end
			end
		end
	else
		golem:PivotTo(root)
	end
	local _ = now
end

local function update(entry: Entry, now: number, eye: Vector3): number?
	local cf, p, hidden = WorkerController.where(entry, now)
	entry.Where = cf
	entry.Pose = p
	entry.Hidden = hidden
	if not cf or hidden then
		dropGolem(entry)
		return nil
	end
	local distance = (cf.Position - eye).Magnitude
	entry.Distance = distance
	-- the deposit rock while it mines (and only near: it is the golem's own)
	local floorId = entry.Pad:GetAttribute("Floor")
	if p == "Mine" and distance <= WorkerController.ShowDistance and type(floorId) == "string" then
		ensureRock(entry, floorId, num(entry.Pad:GetAttribute("Spot")))
	else
		dropRock(entry)
	end
	if entry.Golem == nil then
		return if distance <= WorkerController.ShowDistance then distance else nil
	end
	if distance > WorkerController.HideDistance then
		dropGolem(entry)
		return nil
	end
	if distance > WorkerController.AnimateDistance then
		pose(entry, now, false)
	end
	return nil
end

local function checkAll()
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local eye = camera.CFrame.Position
	local now = serverNow()
	local wanted: { { Entry: Entry, Distance: number } } = {}
	for pad, entry in entries do
		if pad.Parent == nil then
			continue
		end
		local distance = update(entry, now, eye)
		if distance then
			table.insert(wanted, { Entry = entry, Distance = distance })
		end
	end
	table.sort(wanted, function(a, b): boolean
		return a.Distance < b.Distance
	end)
	for i = 1, math.min(#wanted, WorkerController.BuildPerCheck) do
		build(wanted[i].Entry)
	end
end

-- Every frame: the near golems move (their route, their limbs).
local function stepFrame()
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local now = serverNow()
	local eye = camera.CFrame.Position
	for _, entry in entries do
		if entry.Golem and entry.Distance <= WorkerController.AnimateDistance then
			local cf, p, hidden = WorkerController.where(entry, now)
			if cf and not hidden then
				entry.Where = cf
				entry.Pose = p
				entry.Distance = (cf.Position - eye).Magnitude
				pose(entry, now, true)
			end
		end
	end
end

---------------------------------------------------------------- the window

local refs: WorkerView.Refs? = nil
local shown = false
local openPad: Model? = nil
local pending: { [string]: number } = {} -- op -> give up at (os.clock)
local message: { Text: string, Color: Color3, Until: number }? = nil
local tickConnection: RBXScriptConnection? = nil
local nextTick = 0
-- the SELL press that asked "SURE?": only for that golem, until then (os.clock)
local sellArmed: { Id: number, Until: number }? = nil
local passAsked = 0 -- the +2 SLOTS press waits for its PurchasePrompt answer until then (os.clock)

function WorkerController.isOpen(): boolean
	return shown
end

local function golemOf(state: any, id: number): any
	local workers = if type(state) == "table" then state.Workers else nil
	local list = if type(workers) == "table" then workers.List else nil
	if type(list) == "table" then
		for _, golem in list do
			if type(golem) == "table" and golem.Id == id then
				return golem
			end
		end
	end
	return nil
end

local function openId(): number?
	local pad = openPad
	local id = if pad then pad:GetAttribute("WorkerId") else nil
	return if type(id) == "number" and id > 0 then id else nil
end

local function refresh()
	local view = refs
	local id = openId()
	if not view or not shown or not id then
		return
	end
	local state = StateController.get()
	local golem = golemOf(state, id)
	local workers = if state then state.Workers else nil
	if not golem or type(workers) ~= "table" then
		return
	end
	-- the pad's attributes are newer than the last State push (the clock's events)
	local pad = openPad :: Model
	local live = table.clone(golem)
	live.State = pad:GetAttribute("State") or golem.State
	live.Since = pad:GetAttribute("Since") or golem.Since
	live.Until = pad:GetAttribute("Until") or golem.Until
	local fill = pad:GetAttribute("Fill")
	if type(fill) == "number" and type(golem.Capacity) == "number" then
		live.Load = math.floor(fill * golem.Capacity + 0.5)
	end
	local data = WorkerView.data(live, workers.Mines, num(workers.Slots), num(workers.Owned), HudController.predictedCoins(os.clock()), serverNow())
	WorkerView.fill(view, data)
	local m = message
	if m and os.clock() < m.Until then
		WorkerView.say(view, m.Text, m.Color)
	else
		message = nil
		view.Note.TextColor3 = Color3.new(1, 1, 1)
	end
end

local function tell(text: string, color: Color3)
	message = { Text = text, Color = color, Until = os.clock() + WorkerController.MessageTime }
	refresh()
end

local function request(op: string, extra: { [string]: any }?)
	local id = openId()
	if not id or not shown or pending[op] then
		return
	end
	local payload: { [string]: any } = { Id = id }
	if extra then
		for k, v in extra do
			payload[k] = v
		end
	end
	pending[op] = os.clock() + WorkerController.ResultTimeout
	Net.send("WorkerAction", op, payload)
	Sfx.play("UIClick")
end

local function onResult(payload: any)
	if type(payload) ~= "table" or payload.Action ~= "Worker" or type(payload.Op) ~= "string" then
		return
	end
	local op = payload.Op :: string
	pending[op] = nil
	if not shown then
		return
	end
	if payload.Ok == true then
		if op == "Collect" then
			Sfx.play("BagPop")
			tell(`+{num(payload.Count)} ore into your Ore Pen`, GOOD)
		elseif op == "UpgradeSack" then
			Sfx.play("CoinBurst")
			tell("A bigger sack!", GOOD)
		elseif op == "Send" then
			tell("Off to work!", GOOD)
		elseif op == "Recall" then
			tell("Coming home", GOOD)
		elseif op == "Sell" then
			Sfx.play("CoinBurst")
		else
			refresh()
		end
	else
		Sfx.play("UIDeny")
		local reason = payload.Reason
		tell(if type(reason) == "string" and WorkerConfig.Reasons[reason] then WorkerConfig.Reasons[reason] else WorkerConfig.Reasons.Stale, BAD)
	end
end

function WorkerController.close()
	if not shown then
		return
	end
	shown = false
	openPad = nil
	pending = {}
	message = nil
	sellArmed = nil
	passAsked = 0
	if tickConnection then
		tickConnection:Disconnect()
		tickConnection = nil
	end
	ContextActionService:UnbindAction(CLOSE_ACTION)
	local view = refs
	if view then
		WorkerView.setButtonText(view.Sell, "SELL")
		local selected = GuiService.SelectedObject
		if selected and selected:IsDescendantOf(view.Gui) then
			GuiService.SelectedObject = nil
		end
		view.Gui.Enabled = false
	end
	PromptController.setSuppressed("Worker", false)
end

local function closeByPlayer()
	WorkerController.close()
	Sfx.play("UIClick")
end

local function onClose(_: string, state: Enum.UserInputState): Enum.ContextActionResult
	if state ~= Enum.UserInputState.Begin or not shown then
		return Enum.ContextActionResult.Pass
	end
	closeByPlayer()
	return Enum.ContextActionResult.Sink
end

local function ensureView(): WorkerView.Refs
	if refs then
		return refs :: WorkerView.Refs
	end
	local view = WorkerView.build()
	view.Gui:SetAttribute("TerraForge", true)
	view.Gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	TouchControls.follow(view.Gui)
	view.Close.Activated:Connect(closeByPlayer)
	view.Dim.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			closeByPlayer()
		end
	end)
	for _, b in view.Mines do
		b.Button.Activated:Connect(function()
			local data = view.Data
			if not b.Id or not data then
				return
			end
			for _, mine in data.Mines do
				if mine.Id == b.Id and not mine.Open then
					Sfx.play("UIDeny")
					-- (a floor of the elevator: bought in the ELEVATOR window, then the golem rides there)
					tell(if mine.Sub == "Buy this floor"
						then `Buy {mine.Label} in the ELEVATOR: your golem rides there by itself`
						else `{mine.Label}: {mine.Sub}`, BAD)
					return
				end
			end
			request("SetFloor", { Floor = b.Id })
		end)
	end
	view.Upgrade.Activated:Connect(function()
		local data = view.Data
		if not data or not data.UpgradeLevel then
			return
		end
		if not data.Affordable then
			Sfx.play("UIDeny")
			tell(WorkerConfig.Reasons.NoCoins, BAD)
			return
		end
		request("UpgradeSack", { Level = data.UpgradeLevel })
	end)
	view.Main.Activated:Connect(function()
		local data = view.Data
		if not data then
			return
		end
		if data.Main == "Recall" then
			request("Recall")
		elseif data.MainEnabled then
			request("Send")
		else
			Sfx.play("UIDeny")
			tell(data.Note, BAD)
		end
	end)
	view.Pass.Activated:Connect(function()
		-- the +2 Golem Slots pass: the server prompts the purchase (StoreService, Receipts)
		Net.send("StoreAction", "Buy", { Key = WorkerConfig.PassPerk })
		Sfx.play("UIClick")
		passAsked = os.clock() + WorkerController.ResultTimeout
		-- neutral until the server answers (onPurchasePrompt): a prompt, or why not
		tell(`+2 Golem Slots: {WorkerConfig.MaxWorkers} golems instead of {WorkerConfig.BaseSlots}`, Color3.new(1, 1, 1))
	end)
	view.Sell.Activated:Connect(function()
		local data = view.Data
		local id = openId()
		if not data or not id or not data.SellEnabled then
			Sfx.play("UIDeny")
			-- out working: wait for it; home with ore: collect first
			tell(if data and not data.Home then WorkerConfig.Reasons.NotHome else WorkerConfig.Reasons.CollectFirst, BAD)
			return
		end
		local armed = sellArmed
		if armed and armed.Id == id and os.clock() < armed.Until then
			sellArmed = nil
			WorkerView.setButtonText(view.Sell, "SELL")
			request("Sell")
		else
			-- the first press only asks: a golem is never sold by one stray tap, and the
			-- "SURE?" holds only for this golem (close() and another pad disarm it)
			local arm = { Id = id, Until = os.clock() + WorkerController.SellConfirmTime }
			sellArmed = arm
			WorkerView.setButtonText(view.Sell, "SURE?")
			tell(`Sell it for {Format.money(data.SellPrice)}? Press SELL again`, BAD)
			task.delay(WorkerController.SellConfirmTime + 0.1, function()
				if sellArmed == arm then
					sellArmed = nil
					WorkerView.setButtonText(view.Sell, "SELL")
				end
			end)
		end
	end)
	view.Collect.Activated:Connect(function()
		local data = view.Data
		if data and data.CollectEnabled then
			request("Collect")
		else
			Sfx.play("UIDeny")
		end
	end)
	refs = view
	return view
end

local function promptPoint(pad: Model): Vector3
	local base = pad.PrimaryPart
	local spot = if base then base:FindFirstChild("Prompt") else nil
	return if spot and spot:IsA("Attachment") then spot.WorldPosition else pad:GetPivot().Position
end

local function tick()
	local now = os.clock()
	if now < nextTick then
		return
	end
	nextTick = now + 0.5
	local pad = openPad
	local character = Players.LocalPlayer.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
	if not root or not pad or not pad.Parent or not openId() then
		WorkerController.close()
		return
	end
	if (promptPoint(pad) - root.Position).Magnitude > WorkerView.CloseRange then
		WorkerController.close()
		return
	end
	for op, giveUp in pending do
		if now > giveUp then
			pending[op] = nil
			message = { Text = WorkerConfig.Reasons.Stale, Color = BAD, Until = now + WorkerController.MessageTime }
		end
	end
	refresh()
end

-- Opens the window for the golem on one of your pads (its "Golem" prompt).
function WorkerController.open(pad: Model)
	if pad:GetAttribute("Owner") ~= Players.LocalPlayer.UserId then
		return
	end
	if shown and openPad == pad then
		refresh()
		return
	end
	WorkerController.close()
	MenuPanels.closeOthers(WorkerController.Name)
	local view = ensureView()
	shown = true
	openPad = pad
	local uiScale = view.Gui:FindFirstChild("Scale") :: UIScale?
	if uiScale then
		uiScale.Scale = HudController.uiScale()
	end
	refresh()
	view.Gui.Enabled = true
	PromptController.setSuppressed("Worker", true)
	ContextActionService:BindActionAtPriority(CLOSE_ACTION, onClose, false, CLOSE_PRIORITY, Enum.KeyCode.ButtonB, Enum.KeyCode.Backspace)
	nextTick = os.clock() + 0.5
	tickConnection = RunService.Heartbeat:Connect(tick)
	GuiService.SelectedObject = if MenuPanels.usingGamepad() then view.Main else nil
	Sfx.play("UIClick")
	local scale = view.Panel:FindFirstChild("OpenPop") :: UIScale?
	if not scale then
		local made = Instance.new("UIScale")
		made.Name = "OpenPop"
		made.Parent = view.Panel
		scale = made
	end
	local s = scale :: UIScale
	s.Scale = 0.85
	TweenService:Create(s, TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
end

---------------------------------------------------------------- pads

local function tryPrompt(entry: Entry)
	local pad = entry.Pad
	if entry.Prompt or pad:GetAttribute("Owner") ~= Players.LocalPlayer.UserId then
		return
	end
	local base = pad.PrimaryPart
	local spot = if base then base:FindFirstChild("Prompt") else nil
	if not spot then
		return
	end
	local prompt = PromptConfig.make({
		Name = WorkerController.PromptName,
		ActionText = "Golem",
		ObjectText = WorkerConfig.Name,
		Distance = 10,
	})
	prompt.Triggered:Connect(function()
		WorkerController.open(pad)
	end)
	entry.Prompt = prompt
	prompt.Parent = spot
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
	if entry.Prompt then
		entry.Prompt:Destroy()
	end
	dropGolem(entry)
	if openPad == pad then
		WorkerController.close()
	end
end

local function track(instance: Instance)
	if not instance:IsA("Model") or entries[instance] then
		return
	end
	local pad = instance :: Model
	local entry: Entry = {
		Pad = pad,
		Golem = nil,
		Rig = nil,
		Frames = {},
		Rock = nil,
		RockAt = nil,
		Route = nil,
		RouteKey = nil,
		Connections = {},
		Prompt = nil,
		Where = nil,
		Pose = "Idle",
		Hidden = false,
		Distance = math.huge,
		GroundY = nil,
		GroundAt = -math.huge,
		LastCycle = -1,
		LastStep = -1,
		Phase = (num(pad:GetAttribute("WorkerId")) * 1.37 + #pad.Name) % 5,
	}
	entries[pad] = entry
	table.insert(
		entry.Connections,
		pad:GetAttributeChangedSignal("Fill"):Connect(function()
			paintFill(entry)
			if openPad == pad then
				refresh()
			end
		end)
	)
	table.insert(
		entry.Connections,
		pad:GetAttributeChangedSignal("State"):Connect(function()
			if openPad == pad then
				refresh()
			end
		end)
	)
	table.insert(
		entry.Connections,
		pad.DescendantAdded:Connect(function()
			tryPrompt(entry)
		end)
	)
	tryPrompt(entry)
	-- (the golem is built by the next check, within its budget)
end

-- Internals for the Lune tests only.
WorkerController._test = {
	entries = entries,
	track = track,
	forget = forget,
	checkAll = checkAll,
	stepFrame = stepFrame,
}

-- The server's answer to a +2 SLOTS press (StoreService: "Prompted" opens Roblox's
-- own purchase window; anything else, e.g. "ComingSoon" while the pass id is 0, is said here)
local function onPurchasePrompt(payload: any)
	if type(payload) ~= "table" or payload.Product ~= WorkerConfig.PassPerk then
		return
	end
	local asked = os.clock() < passAsked
	passAsked = 0
	if not shown or not asked or payload.Status == "Prompted" then
		return
	end
	local status = payload.Status
	local text = if type(status) == "string" then MonetizationConfig.StatusText[status] else nil
	tell(text or MonetizationConfig.StatusText.Unknown, if status == "Owned" then GOOD else BAD)
end

function WorkerController.init()
	Net.listen("ActionResult", onResult)
	Net.listen("PurchasePrompt", onPurchasePrompt)
	StateController.onChanged(function()
		if shown then
			refresh()
		end
	end)
	Players.LocalPlayer.CharacterRemoving:Connect(function()
		WorkerController.close()
	end)
end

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
			-- one failing check never ends the golems for the session
			local ok, err = pcall(checkAll :: any)
			if not ok and os.clock() - lastWarn >= WorkerController.WarnEvery then
				lastWarn = os.clock()
				warn(`[WorkerController] check failed: {err}`)
			end
		end
	end)
	RunService.RenderStepped:Connect(function()
		local ok, err = pcall(stepFrame :: any)
		if not ok and os.clock() - lastWarn >= WorkerController.WarnEvery then
			lastWarn = os.clock()
			warn(`[WorkerController] frame failed: {err}`)
		end
	end)
end

return WorkerController
