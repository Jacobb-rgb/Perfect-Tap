--[[
	Money in design v2: podiums earn coins every second, also while you are
	offline (at a lower rate, for a limited time). The Ore Pen on every base
	holds your ore (data.Storage). Unwanted ore is sold at the Sell stall in
	town (Tobin the miner).
	Income formula: ItemData.income(desc) * EconomyConfig.multiplier(...).
	The Tech shop (step 3) sells machines, slot upgrades and pen automation;
	a machine's upgrades and Bellows are the same catalog, bought at the
	machine (owner 2026-11-07) (TechShop, techItem, techPrice below).
]]

local MachineData = require(script.Parent.MachineData)
local WorkerConfig = require(script.Parent.WorkerConfig)
local WorkerLogic = require(script.Parent.Parent.Workers.WorkerLogic)

local EconomyConfig = {}

EconomyConfig.IncomeTick = 1 -- seconds between podium payouts
-- Podium income alone pushes a State snapshot at most this often; the HUD
-- counts the coins up from Income in between (other changes push at once).
EconomyConfig.StatePushSeconds = 10

EconomyConfig.Podiums = {
	Free = 3, -- every base (owner 2026-10-24: three free, two for Robux)
	Max = 5, -- podiums 4 and 5 come with the Podiums perk (Robux)
	Kinds = { Clean = true }, -- only cleaned ore can go on a podium
}

EconomyConfig.Offline = {
	-- Night Shift (owner 2026-11-07: free as in his picture; the pass stays as strong as it was)
	Rate = 0.25, -- share of the normal income while offline
	PassRate = 0.5, -- with the OfflineExtension perk (big pass or 99 R$)
	BaseHours = 8,
	ExtendedHours = 12, -- with the OfflineExtension perk
	MinSeconds = 60, -- shorter absences pay nothing (and show no popup)
}

EconomyConfig.Pen = {
	BaseCapacity = 40,
	PerLevel = 20, -- each pen upgrade adds this much room
	Prices = { 1500, 12000, 90000, 600000, 4e6, 25e6, 150e6 }, -- pen upgrade levels 1..7
	-- level 7 = 40 + 7 * 20 = 180; the DataStore cap (GameConfig.MaxStoredItems) is 300
}

EconomyConfig.Sell = {
	MaxPerRequest = 50, -- items of the Ore Pen one Sell request can sell
	-- items of the backpack one request can sell: a whole full backpack in one press (the
	-- biggest pack x Strong Back x Deep Pockets III = 1000 x 2 x 1.3; the backpack keeps counts)
	MaxBackpackPerRequest = 3000,
	ComboWindow = 0.8, -- sales closer together than this count as one combo (popups)
}

-- Items one Sell request may sell from a section ("Hands" = the backpack, else the pen).
function EconomyConfig.sellCap(from: any): number
	return if from == "Hands" then EconomyConfig.Sell.MaxBackpackPerRequest else EconomyConfig.Sell.MaxPerRequest
end

-- Pen automation (Tech shop, data.Upgrades.PenAutomation): level 1 = the sorting
-- billboard at the pen (marks the ore types to keep, data.KeepList). (Level 2 was
-- the train's Direct Unload: no train since 2026-11-17, Migrations pays it back.)
EconomyConfig.PenAutomation = {
	Prices = { 25000 }, -- level 1
	Billboard = 1, -- the level that brings the sorting billboard
}

-- Big numbers: one award can never be bigger than this (a bug, never a real payout).
EconomyConfig.MaxAward = 1e30

-- Total income multiplier from boosts (golems, passes, rebirths arrive in later steps).
function EconomyConfig.multiplier(bonuses: { number }?): number
	local total = 1
	if bonuses then
		for _, bonus in bonuses do
			total += bonus
		end
	end
	return total
end

-- Pen capacity for a pen level (0 = the starting pen).
function EconomyConfig.penCapacity(level: any, hardCap: number): number
	local n = if type(level) == "number" and level == level then math.floor(level) else 0
	n = math.clamp(n, 0, #EconomyConfig.Pen.Prices)
	return math.min(hardCap, EconomyConfig.Pen.BaseCapacity + EconomyConfig.Pen.PerLevel * n)
end

---------------------------------------------------------------- Tech shop

--[[
	Tech shop catalog (the UPGRADES stall in town; ShopBuy { Shop = "Tech",
	Item, Count?, Level? }). Item strings:
	  <machineId>                      a machine into data.MachineInventory
	                                   (MachineData.Buildable; Count 1..MaxCount,
	                                   price MachineData.Price each)
	  "Upgrade:<machineId>:Speed"      the next Speed level of a machine type
	  "Upgrade:<machineId>:Quality"    the next Quality level (Cleaning Plant)
	                                   (prices: MachineData Upgrades, saved in
	                                   data.MachineUpgrades[machineId])
	  "Bellows"                        data.Upgrades.Bellows (MachineData.Bellows)
	  "Slots"                          data.Upgrades.ExtraSlots (MachineData.SlotUpgrade)
	  "PenAutomation"                  data.Upgrades.PenAutomation (EconomyConfig.PenAutomation)
	Levelled items always buy exactly one level (Count is ignored), and only
	the Level the request names, which must be the next one (techQuote): a
	double tap or a lagging card never buys two levels in a row. Machines
	stop at MaxOwned of one type in the inventory ("MaxOwned").
	The server answers every ShopBuy with ShopResult { Item, Ok, Reason?,
	Level?, Count? } (Reason = a TechShop.Reasons code). It quotes
	(techQuote), spends the coins and writes the level / inventory in one
	step with no yield in between, so two requests can never both pass the
	quote before either writes.
]]
export type TechKind = "Machine" | "Upgrade" | "Bellows" | "Slots" | "PenAutomation"
export type TechItem = {
	Item: string, -- the ShopBuy Item string
	Kind: TechKind,
	Section: "Machines" | "Upgrades" | "Base", -- tab in the shop view
	Machine: string?, -- machine id (Machine and Upgrade items)
	Upgrade: string?, -- "Speed" | "Quality" (Upgrade items)
	Prices: { number }?, -- price of each level, level 1 first (levelled items)
}

EconomyConfig.TechShop = {
	Shop = "Tech", -- ShopBuy.Shop
	MaxCount = 20, -- machines per ShopBuy
	-- most of one machine type in data.MachineInventory (MachineData.MaxInventory;
	-- placed machines don't count, slots limit those)
	MaxOwned = MachineData.MaxInventory,
	Items = {} :: { TechItem }, -- in shop order
	ById = {} :: { [string]: TechItem }, -- Item string -> entry
	-- ShopResult.Reason code -> text for the player (the card shows it)
	Reasons = {
		BadItem = "That isn't sold here",
		BadCount = "You can't buy that many",
		MaxOwned = "Your Build menu can't hold more of these",
		Max = "Already at the top level",
		Stale = "The card was out of date, try again",
		NoCoins = "Not enough coins",
		TooFar = "Go to the UPGRADES stall to buy",
		AtMachine = "Upgrade it at the machine on your base",
		NoGolemSlots = WorkerConfig.Reasons.NoGolemSlots, -- a Golem Worker past your golem slots
		MaxGolems = WorkerConfig.Reasons.MaxGolems, -- every Golem Worker there is bought
		MinerLimit = `Your plot holds {MachineData.MaxMiners} Auto Miners at most`, -- Placement's cap, at the buy
	} :: { [string]: string },
}

local function addTech(entry: TechItem)
	table.insert(EconomyConfig.TechShop.Items, entry)
	EconomyConfig.TechShop.ById[entry.Item] = entry
end

for _, machine in MachineData.Buildable do
	if not machine.NotSold then
		addTech({ Item = machine.Id, Kind = "Machine", Section = "Machines", Machine = machine.Id })
	end
end
for _, machine in MachineData.Buildable do
	for _, kind in MachineData.UpgradeKinds do
		local prices = MachineData.upgradePrices(machine.Id, kind)
		if prices then
			addTech({
				Item = `Upgrade:{machine.Id}:{kind}`,
				Kind = "Upgrade",
				Section = "Upgrades",
				Machine = machine.Id,
				Upgrade = kind,
				Prices = prices,
			})
		end
	end
end
addTech({ Item = "Bellows", Kind = "Bellows", Section = "Base", Prices = MachineData.Bellows.Prices })
addTech({ Item = "Slots", Kind = "Slots", Section = "Base", Prices = MachineData.SlotUpgrade.Prices })
addTech({ Item = "PenAutomation", Kind = "PenAutomation", Section = "Base", Prices = EconomyConfig.PenAutomation.Prices })

-- The catalog entry for a ShopBuy Item string, or nil when it isn't sold.
function EconomyConfig.techItem(item: any): TechItem?
	if type(item) ~= "string" or #item > 64 then
		return nil
	end
	return EconomyConfig.TechShop.ById[item]
end

local function wholeLevel(value: any, max: number): number
	local n = if type(value) == "number" and value == value then math.floor(value) else 0
	return math.clamp(n, 0, max)
end

-- A machine type's upgrade level in a save (0..MachineData.upgradeMax; broken values count as 0).
function EconomyConfig.upgradeLevel(data: { [string]: any }, machineId: string, kind: string): number
	local all = data.MachineUpgrades
	local record = if type(all) == "table" then all[machineId] else nil
	local level = if type(record) == "table" then record[kind] else nil
	return wholeLevel(level, MachineData.upgradeMax(machineId, kind))
end

-- Current level and top level of a levelled item in a save (machines: 0, 0).
function EconomyConfig.techLevel(entry: TechItem, data: { [string]: any }): (number, number)
	local prices = entry.Prices
	if not prices then
		return 0, 0
	end
	local max = #prices
	if entry.Kind == "Upgrade" then
		return EconomyConfig.upgradeLevel(data, entry.Machine :: string, entry.Upgrade :: string), max
	end
	local bought = data.Upgrades
	local field = if entry.Kind == "Bellows" then "Bellows" elseif entry.Kind == "Slots" then "ExtraSlots" else "PenAutomation"
	return wholeLevel(if type(bought) == "table" then bought[field] else nil, max), max
end

-- How many machines of a type the save's inventory holds (broken values count as 0).
function EconomyConfig.inventoryCount(data: { [string]: any }, machineId: string): number
	local inventory = data.MachineInventory
	local n = if type(inventory) == "table" then inventory[machineId] else nil
	return if type(n) == "number" and n == n and n >= 0 then math.floor(math.min(n, 1e9)) else 0
end

-- How many machines of a type stand on the save's plot: the server's
-- PlacedMachines, or a client State's Placed ({ Id, X, Z, R, L? }).
function EconomyConfig.placedCount(data: { [string]: any }, machineId: string): number
	local placed = data.PlacedMachines
	if placed == nil then
		placed = data.Placed
	end
	local n = 0
	if type(placed) == "table" then
		for _, entry in placed do
			if type(entry) == "table" and entry.Id == machineId then
				n += 1
			end
		end
	end
	return n
end

-- What buying `entry` costs now: a machine times `count` (whole 1..MaxCount,
-- default 1; the inventory may not go past MaxOwned of that type), or the
-- next level of a levelled item. nil + "BadCount" | "MaxOwned" | "Max" |
-- "MinerLimit" (Auto Miners: placed + in the Build menu + n past
-- MachineData.MaxMiners, a plot's cap: a 6th could never be placed).
function EconomyConfig.techPrice(entry: TechItem, data: { [string]: any }, count: any?): (number?, string?)
	if entry.Kind == "Machine" then
		local n = if count == nil then 1 else count
		if type(n) ~= "number" or n ~= math.floor(n) or n < 1 or n > EconomyConfig.TechShop.MaxCount then
			return nil, "BadCount"
		end
		local id = entry.Machine :: string
		local golem = WorkerConfig.KindByMachine[id]
		if golem then
			-- a Golem Worker of one kind: one per buy, its kind's own price (owner 2026-12-06:
			-- money only); the slot cap (the pass) is checked where the player is known
			-- (ShopService.buy: "NoGolemSlots")
			if n ~= 1 then
				return nil, "BadCount"
			end
			if WorkerLogic.owned(data) >= WorkerConfig.MaxRecordId then
				return nil, "MaxGolems"
			end
			return golem.Price, nil
		end
		if EconomyConfig.inventoryCount(data, id) + n > EconomyConfig.TechShop.MaxOwned then
			return nil, "MaxOwned"
		end
		local machine = MachineData.ById[id]
		if
			machine.Behaviour == "Miner"
			and EconomyConfig.inventoryCount(data, id) + EconomyConfig.placedCount(data, id) + n > MachineData.MaxMiners
		then
			return nil, "MinerLimit"
		end
		return machine.Price * n, nil
	end
	local level, max = EconomyConfig.techLevel(entry, data)
	if level >= max then
		return nil, "Max"
	end
	local prices = entry.Prices :: { number }
	return prices[level + 1], nil
end

-- The server's check of a ShopBuy: techPrice, and for levelled items the
-- payload's `level` (the level being bought, as shown on the card) must be
-- exactly the current level + 1 (missing or any other value: nil, "Stale").
-- nil + "BadCount" | "MaxOwned" | "Max" | "MinerLimit" | "Stale" (all in TechShop.Reasons).
function EconomyConfig.techQuote(entry: TechItem, data: { [string]: any }, count: any?, level: any?): (number?, string?)
	local price, reason = EconomyConfig.techPrice(entry, data, count)
	if price == nil or entry.Prices == nil then
		return price, reason
	end
	local current = EconomyConfig.techLevel(entry, data)
	if level ~= current + 1 then
		return nil, "Stale"
	end
	return price, nil
end

-- The share of the normal income while offline.
function EconomyConfig.offlineRate(extended: boolean): number
	local o = EconomyConfig.Offline
	return if extended then o.PassRate else o.Rate
end

-- The hours an absence counts for.
function EconomyConfig.offlineHours(extended: boolean): number
	local o = EconomyConfig.Offline
	return if extended then o.ExtendedHours else o.BaseHours
end

-- Coins earned offline: `seconds` away at `incomePerSecond`, capped by hours.
function EconomyConfig.offlineEarnings(incomePerSecond: number, seconds: number, extended: boolean): number
	local o = EconomyConfig.Offline
	if type(seconds) ~= "number" or seconds ~= seconds or seconds < o.MinSeconds then
		return 0
	end
	if type(incomePerSecond) ~= "number" or incomePerSecond ~= incomePerSecond or incomePerSecond <= 0 then
		return 0
	end
	return incomePerSecond * EconomyConfig.offlineRate(extended) * math.min(seconds, EconomyConfig.offlineHours(extended) * 3600)
end

return EconomyConfig
