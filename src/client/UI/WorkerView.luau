--[[
	WorkerView: the Golem Worker's window at its pad's console (WorkerController
	opens it; docs/plans/GOLEM_WORKERS_PLAN.md). The Pop look of the game's
	other windows:

	  GOLEM WORKER #2                              [X]
	  [ Mining ]                    Golem Slots: 3 / 4
	  [=========== 24 / 50 ore ===========]
	  MINE
	  [ Greystone Quarry ] [ Ember Caves ] [ Deep Hollow ]
	  [ Sunken Palace    ] [ Stormglass  ] [ Heartstone  ]
	  SACK   [====== 24 / 50 ======]   [ $100K  -> 50 ]
	  [   SEND TO WORK   ]  [   COLLECT ORE   ]
	  (a short line: what happened, or what to do next)

	WorkerView.data(...) is pure (the tests check it): what the window shows
	for one golem from the State snapshot (State.Workers) and the clock;
	build / fill make and paint the frames. Every press is only a request:
	the server decides (WorkerService).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local WorkerConfig = require(Shared.Config.WorkerConfig)
local PopTheme = require(Shared.Config.PopTheme)
local Format = require(Shared.Util.Format)
local UIKit = require(script.Parent.UIKit)
local Pop = require(script.Parent.Pop)

local WorkerView = {}

WorkerView.GuiName = "TerraForgeGolemWorker"
WorkerView.Width = 600
WorkerView.Height = 560
WorkerView.Band = 70
WorkerView.CloseHit = 64
WorkerView.CloseRange = 14 -- studs from the console: farther closes the window

local S = WorkerConfig.States

-- the state chip's text and paint
WorkerView.StateLook = {
	Idle = { Text = "Resting", Paint = "Slate" },
	ToMine = { Text = "Walking to the mine", Paint = "Blue" },
	Mining = { Text = "Mining", Paint = "Orange" },
	Returning = { Text = "Coming home", Paint = "Teal" },
	Waiting = { Text = "Waiting for you", Paint = "Lime" },
} :: { [string]: { Text: string, Paint: string } }

export type Mine = {
	Id: string,
	Label: string,
	Sub: string,
	Open: boolean,
	Selected: boolean,
}

export type Data = {
	Title: string,
	StateText: string,
	StatePaint: string,
	Progress: number,
	ProgressText: string,
	Slots: string,
	Mines: { Mine },
	SackText: string,
	SackFill: number,
	UpgradePrice: number?, -- nil at the top
	UpgradeLevel: number?, -- the level an UPGRADE press buys
	UpgradeNext: string, -- "-> 50" / "MAX"
	Affordable: boolean,
	Main: "Send" | "Recall",
	MainEnabled: boolean,
	CollectEnabled: boolean,
	Stats: string, -- its kind's speeds and luck
	SellPrice: number,
	Home: boolean, -- at its pad (not walking, mining or riding)
	SellEnabled: boolean, -- home with an empty sack
	PassOffer: boolean, -- the "+2 SLOTS" pass button (WorkerConfig.PassPerk not owned)
	Note: string,
}

local function num(v: any): number
	return if type(v) == "number" and v == v then v else 0
end

local function seconds(s: number): string
	local n = math.max(0, math.ceil(s))
	if n >= 60 then
		return `{n // 60}m {n % 60}s`
	end
	return `{n}s`
end

--[[
	What the window shows for golem `golem` (one State.Workers.List entry),
	the mines (State.Workers.Mines), the slots, the coins and the server
	clock `now` (workspace:GetServerTimeNow()).
]]
function WorkerView.data(golem: any, mines: any, slots: number, owned: number, coins: number, now: number): Data
	local state = if type(golem.State) == "string" and S[golem.State] then golem.State else S.Idle
	local kind = WorkerConfig.kind(golem.Kind)
	local look = WorkerView.StateLook[state]
	local capacity = math.max(1, num(golem.Capacity))
	local load = math.clamp(num(golem.Load), 0, capacity)
	local since, untilAt = num(golem.Since), num(golem.Until)
	local home = state == S.Idle or state == S.Waiting
	local progress, progressText = load / capacity, `{load} / {capacity} ore`
	if state == S.ToMine or state == S.Returning then
		local span = math.max(1, untilAt - since)
		progress = math.clamp((now - since) / span, 0, 1)
		progressText = `{if state == S.ToMine then "There" else "Home"} in {seconds(untilAt - now)}`
	end
	local list: { Mine } = {}
	local chosenName = ""
	if type(mines) == "table" then
		for _, mine in mines do
			if type(mine) == "table" and type(mine.Id) == "string" then
				local open = mine.Open == true
				local selected = golem.Floor == mine.Id
				local name = if type(mine.Name) == "string" then mine.Name else mine.Id
				if selected then
					chosenName = name
				end
				table.insert(list, {
					Id = mine.Id,
					Label = name,
					Sub = if open
						then `Mine {num(mine.Index)}`
						elseif mine.NeedsTicket == true then "Buy this floor"
						else `Blaster {num(mine.MinBlaster)}`,
					Open = open,
					Selected = selected,
				})
			end
		end
	end
	local price = WorkerConfig.sackPrice(golem.Sack)
	local level = WorkerConfig.sackLevel(golem.Sack)
	local nextSack = WorkerConfig.Sacks[level + 1]
	local rests = golem.Rests == true
	local placed = golem.Placed == true
	local note
	if rests then
		note = WorkerConfig.Reasons.NoSlot
	elseif not placed then
		note = WorkerConfig.Reasons.NoPad
	elseif state == S.Waiting and load >= capacity then
		note = "Its sack is full: collect the ore, then send it again"
	elseif state == S.Waiting then
		note = "Collect its ore into your Ore Pen"
	elseif state == S.Idle and chosenName == "" then
		note = "Pick a mine, then send it to work"
	elseif state == S.Idle then
		note = `Ready for {chosenName}`
	elseif state == S.Mining then
		note = `Drilling in {chosenName}: one ore every {WorkerConfig.drillSeconds(golem.Kind)}s`
	else
		note = look.Text
	end
	return {
		Title = `{string.upper(kind.Name)} #{num(golem.Id)}`,
		StateText = look.Text,
		StatePaint = look.Paint,
		Progress = progress,
		ProgressText = progressText,
		Slots = WorkerConfig.slotsText(owned, slots),
		Mines = list,
		SackText = `{load} / {capacity}`,
		SackFill = load / capacity,
		UpgradePrice = price,
		UpgradeLevel = if price then level + 1 else nil,
		UpgradeNext = if nextSack then `→ {nextSack.Capacity}` else "MAX",
		Affordable = price ~= nil and coins >= price,
		Main = if home then "Send" else "Recall",
		MainEnabled = if home then (placed and not rests and chosenName ~= "" and load < capacity) else true,
		CollectEnabled = home and load > 0,
		Stats = `{kind.DrillSeconds} s an ore · walks {kind.Walk}x{if kind.Luck > 0
			then ` · +{math.floor(kind.Luck * 100 + 0.5)}% luck`
			else ""}`,
		SellPrice = WorkerConfig.sellPrice(kind.Id),
		Home = home,
		SellEnabled = home and load == 0,
		PassOffer = slots < WorkerConfig.BaseSlots + WorkerConfig.PassSlots,
		Note = note,
	}
end

---------------------------------------------------------------- building

export type MineButton = { Button: TextButton, Label: TextLabel, Sub: TextLabel, Id: string? }

export type Refs = {
	Gui: ScreenGui,
	Dim: Frame,
	Panel: Frame,
	Title: TextLabel,
	Close: TextButton,
	State: Frame,
	Slots: TextLabel,
	Pass: TextButton,
	Progress: Frame,
	Mines: { MineButton },
	Sack: Frame,
	Upgrade: TextButton,
	UpgradeNext: TextLabel,
	Main: TextButton,
	Collect: TextButton,
	Sell: TextButton,
	Stats: TextLabel,
	Note: TextLabel,
	Data: Data?,
}

local MINE_W, MINE_H, MINE_GAP = 182, 66, 13
local BODY_W = 572 -- the inner width (WorkerView.Width less the margins)
local PASS_W, PASS_H, PASS_GAP = 124, 86, 10 -- the +2 SLOTS button: y 0 .. 86 (the state row + the bar)

function WorkerView.build(): Refs
	local gui = UIKit.screen(WorkerView.GuiName, 28)
	gui.Enabled = false
	gui.IgnoreGuiInset = true
	local dim = UIKit.new("Frame", {
		Name = "Dim",
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.6,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
	}, gui)
	local window = Pop.window(
		gui,
		"GOLEM WORKER",
		Vector2.new(WorkerView.Width, WorkerView.Height),
		WorkerView.Band,
		Pop.windowPaint(WorkerView.GuiName, "Lime")
	)
	local body = UIKit.new("Frame", {
		Name = "Inner",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(14, 12),
		Size = UDim2.new(1, -28, 1, -24),
		ZIndex = 3,
	}, window.Body)

	local state = Pop.chip(body, "Resting", "Slate", Vector2.new(210, 40), { Name = "State" })
	local slots = Pop.text(body, "", 20, {
		Name = "Slots",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 6),
		Size = UDim2.fromOffset(280, 30),
		TextXAlignment = Enum.TextXAlignment.Right,
		ZIndex = 6,
	})
	-- the +2 Golem Slots pass (50 R$), bought right here (StoreConfig.SoldElsewhere): as tall as
	-- the state row and the progress bar together, a thumb-sized target on phones (>= 72 units)
	local pass = Pop.button(body, "+2 SLOTS", "Purple", Vector2.new(PASS_W, PASS_H), {
		Name = "Pass",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 0),
	})
	local progress = Pop.bar(body, 0, "Lime", Vector2.new(BODY_W, 36), "", { Name = "Progress", Position = UDim2.fromOffset(0, 50) })

	Pop.text(body, "MINE", 22, {
		Name = "MineHeading",
		Position = UDim2.fromOffset(2, 98),
		Size = UDim2.fromOffset(200, 28),
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 6,
	})
	local mines: { MineButton } = {}
	for k = 1, #WorkerConfig.Mines do
		local col, row = (k - 1) % 3, (k - 1) // 3
		local button = Pop.button(body, "", "Slate", Vector2.new(MINE_W, MINE_H), {
			Name = `Mine{k}`,
			Position = UDim2.fromOffset(col * (MINE_W + MINE_GAP), 130 + row * (MINE_H + 10)),
		})
		local label = Pop.text(button, "", 19, {
			Name = "MineName",
			Position = UDim2.fromOffset(8, 6),
			Size = UDim2.new(1, -16, 0, 28),
			ZIndex = 8,
		})
		local sub = Pop.text(button, "", 16, {
			Name = "MineSub",
			Position = UDim2.fromOffset(8, 34),
			Size = UDim2.new(1, -16, 0, 24),
			TextColor3 = Color3.fromRGB(230, 236, 246),
			ZIndex = 8,
		})
		mines[k] = { Button = button, Label = label, Sub = sub, Id = nil }
	end

	local sackWell = Pop.well(body, { Name = "SackWell", Position = UDim2.fromOffset(0, 286), Size = UDim2.fromOffset(572, 84) })
	Pop.text(sackWell, WorkerConfig.SackName:upper(), 22, {
		Name = "SackHeading",
		Position = UDim2.fromOffset(14, 0),
		Size = UDim2.fromOffset(80, 84),
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 6,
	})
	local sack = Pop.bar(sackWell, 0, "Yellow", Vector2.new(250, 34), "", { Name = "Sack", Position = UDim2.fromOffset(96, 25) })
	local upgrade = Pop.coinButton(sackWell, "", Vector2.new(180, 60), {
		Name = "Upgrade",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -12, 0.5, 0),
	})
	local upgradeRow = upgrade:FindFirstChild("Row")
	local coin = if upgradeRow then upgradeRow:FindFirstChild("Coin") else nil
	if coin then
		coin:Destroy() -- (dollars, as the machine upgrades: "$100K")
	end
	local upgradeNext = Pop.text(sackWell, "", 18, {
		Name = "UpgradeNext",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -200, 0.5, 0),
		Size = UDim2.fromOffset(70, 30),
		TextColor3 = Color3.fromRGB(130, 240, 120),
		ZIndex = 6,
	})

	local main = Pop.button(body, "SEND TO WORK", "Green", Vector2.new(228, 70), {
		Name = "Main",
		Position = UDim2.fromOffset(0, 384),
	})
	local collect = Pop.button(body, "COLLECT ORE", "Yellow", Vector2.new(228, 70), {
		Name = "Collect",
		Position = UDim2.fromOffset(238, 384),
	})
	-- sell it for half its kind's price (owner 2026-12-06): a second press confirms
	local sell = Pop.button(body, "SELL", "Red", Vector2.new(96, 70), {
		Name = "Sell",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 384),
	})
	-- its kind's speeds, under the mines
	local stats = Pop.text(body, "", 17, {
		Name = "Stats",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 100),
		Size = UDim2.fromOffset(360, 26),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = Color3.fromRGB(230, 236, 246),
		ZIndex = 6,
	})
	local note = Pop.text(body, "", 19, {
		Name = "Note",
		Position = UDim2.fromOffset(0, 462),
		Size = UDim2.new(1, 0, 0, 28),
		ZIndex = 6,
	})

	local x = window.Close :: GuiObject
	x.Selectable = false
	local closeHit = UIKit.new("TextButton", {
		Name = "CloseHit",
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundTransparency = 1,
		Position = UDim2.fromScale(0.5, 0.5),
		Selectable = false,
		Size = UDim2.fromOffset(WorkerView.CloseHit, WorkerView.CloseHit),
		Text = "",
		ZIndex = x.ZIndex + 2,
	}, x)
	local root = window.Root
	root.SelectionGroup = true
	root.SelectionBehaviorUp = Enum.SelectionBehavior.Stop
	root.SelectionBehaviorDown = Enum.SelectionBehavior.Stop
	root.SelectionBehaviorLeft = Enum.SelectionBehavior.Stop
	root.SelectionBehaviorRight = Enum.SelectionBehavior.Stop
	return {
		Gui = gui,
		Dim = dim,
		Panel = root,
		Title = window.Title,
		Close = closeHit,
		State = state,
		Slots = slots,
		Pass = pass,
		Progress = progress,
		Mines = mines,
		Sack = sack,
		Upgrade = upgrade,
		UpgradeNext = upgradeNext,
		Main = main,
		Collect = collect,
		Sell = sell,
		Stats = stats,
		Note = note,
		Data = nil,
	}
end

-- The text of a Pop button / chip (its "Label" child).
local function labelText(holder: GuiObject, text: string)
	local label = holder:FindFirstChild("Label")
	if label and label:IsA("TextLabel") then
		label.Text = text
	end
end

-- Paints the window from `data` (WorkerView.data).
function WorkerView.fill(refs: Refs, data: Data)
	refs.Data = data
	refs.Title.Text = data.Title
	labelText(refs.State, data.StateText)
	Pop.repaint(refs.State, data.StatePaint)
	refs.Slots.Text = data.Slots
	refs.Pass.Visible = data.PassOffer
	refs.Slots.Position = if data.PassOffer then UDim2.new(1, -(PASS_W + PASS_GAP), 0, 6) else UDim2.new(1, 0, 0, 6)
	refs.Progress.Size = UDim2.fromOffset(if data.PassOffer then BODY_W - PASS_W - PASS_GAP else BODY_W, 36)
	Pop.setBar(refs.Progress, data.Progress, data.ProgressText)
	for k, b in refs.Mines do
		local mine = data.Mines[k]
		b.Button.Visible = mine ~= nil
		if mine then
			b.Id = mine.Id
			b.Label.Text = mine.Label
			b.Sub.Text = if mine.Selected then "Working here" else mine.Sub
			Pop.repaint(b.Button, if mine.Selected then "Lime" elseif mine.Open then "Blue" else PopTheme.Gray)
		end
	end
	Pop.setBar(refs.Sack, data.SackFill, data.SackText)
	refs.UpgradeNext.Text = data.UpgradeNext
	if data.UpgradePrice then
		Pop.setCoinButton(refs.Upgrade, Format.money(data.UpgradePrice), data.Affordable)
		refs.Upgrade.Visible = true
	else
		refs.Upgrade.Visible = false
	end
	labelText(refs.Main, if data.Main == "Send" then "SEND TO WORK" else "CALL BACK")
	Pop.repaint(refs.Main, if not data.MainEnabled then PopTheme.Gray elseif data.Main == "Send" then "Green" else "Orange")
	Pop.repaint(refs.Collect, if data.CollectEnabled then "Yellow" else PopTheme.Gray)
	Pop.repaint(refs.Sell, if data.SellEnabled then "Red" else PopTheme.Gray)
	refs.Stats.Text = data.Stats
	refs.Note.Text = data.Note
end

-- A Pop button's text ("SELL" / "SURE?").
function WorkerView.setButtonText(button: GuiObject, text: string)
	labelText(button, text)
end

-- A message on the note line (a refusal, "+25 ore").
function WorkerView.say(refs: Refs, text: string, color: Color3?)
	refs.Note.Text = text
	refs.Note.TextColor3 = color or Color3.new(1, 1, 1)
end

return WorkerView
