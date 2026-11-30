--[[
	ServerBoostService: Server Luck (owner 2026-10-20; owner 2026-11-29: four
	tiers, x2 / x3 / x5 / x6 ore luck, each for 30 minutes or 1 hour, the
	Store's "ServerLuck<Mult>x<Minutes>" products). A player buys one; everyone
	on this server gets that ore luck while it runs. Not saved: it ends with
	the server (the products' text says "while it runs").

	- Each tier keeps its own end time; the HIGHEST tier still running is the
	  one that counts (activeMult). A buy extends its own tier only: x2 bought
	  while x5 runs waits under it and takes over when x5 ends.
	- The "ServerBoost" receipt handler (MonetizationService.register)
	  extends the entry's tier (entry.Mult) by its Seconds, stacking and never
	  cut (a paid receipt always gets its time); MaxSeconds is only the
	  Store's prompt-time "Full" (full()). It thanks the buyer in a server-wide
	  Notify. MonetizationService writes the buyer's PurchaseLog as for every grant.
	- The effect is a Bonuses provider "ServerLuck": OreLuckMult x activeMult.
	  OreLuckMult multiplies with the other multipliers (Hexa Lucky, the
	  Octo Lucky Forever pass) up to its cap (StatConfig, x8): the products'
	  text says so. It changes ore odds: a paid random item (MonetizationConfig
	  PaidRandom, PolicyService rules in the Store).
	- Clients read ReplicatedStorage attributes ServerLuckUntil (when the
	  active tier ends, on workspace:GetServerTimeNow()'s clock, 0 = off),
	  ServerLuckMult (the active tier, 1 = off) and ServerLuckBy (the last
	  buyer's display name) for the HUD chip.
	- When a tier runs out every player's Bonuses cache is cleared and a fresh
	  State pushed (one timer for the next end, re-planned on every extend).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local MonetizationConfig = require(Shared.Config.MonetizationConfig)
local Net = require(Shared.Net)
local Bonuses = require(script.Parent.Parent.Bonuses)
local StateService = require(script.Parent.StateService)
local MonetizationService = require(script.Parent.MonetizationService)

local ServerBoostService = {}

ServerBoostService.Tiers = MonetizationConfig.ServerLuckTiers -- { 2, 3, 5, 6 }
ServerBoostService.MaxSeconds = 6 * 3600 -- a tier at most this far ahead
ServerBoostService.UntilAttribute = "ServerLuckUntil"
ServerBoostService.MultAttribute = "ServerLuckMult"
ServerBoostService.ByAttribute = "ServerLuckBy"

local untilByMult: { [number]: number } = {} -- tier -> os.time() second it ends
local plannedFor = 0

-- (tests swap the clock and the timer)
local clock: () -> number = os.time
local after: (seconds: number, fn: () -> ()) -> () = function(seconds, fn)
	task.delay(seconds, fn)
end

local function isTier(mult: any): boolean
	return type(mult) == "number" and table.find(ServerBoostService.Tiers, mult) ~= nil
end

-- The tier that counts now (the highest one running), 1 when none runs.
function ServerBoostService.activeMult(now: number?): number
	local t = now or clock()
	local best = 1
	for mult, untilTime in untilByMult do
		if untilTime > t and mult > best then
			best = mult
		end
	end
	return best
end

-- Seconds left of a tier (default: the active one; 0 = off).
function ServerBoostService.left(now: number?, mult: number?): number
	local t = now or clock()
	local tier = mult or ServerBoostService.activeMult(t)
	return math.max(0, (untilByMult[tier] or 0) - t)
end

-- Is any tier running?
function ServerBoostService.active(now: number?): boolean
	return ServerBoostService.activeMult(now) > 1
end

-- Would `seconds` more of tier `mult` pass MaxSeconds? (the Store answers "Full")
function ServerBoostService.full(seconds: number, mult: number?, now: number?): boolean
	local tier = if isTier(mult) then mult :: number else ServerBoostService.Tiers[1]
	return ServerBoostService.left(now, tier) + seconds > ServerBoostService.MaxSeconds
end

-- A ReplicatedStorage attribute for the clients (the Lune tests' stand-in has none).
local function share(name: string, value: any)
	pcall(function()
		ReplicatedStorage:SetAttribute(name, value)
	end)
end

local function publish(now: number)
	local mult = ServerBoostService.activeMult(now)
	local left = ServerBoostService.left(now, mult)
	local ok, serverNow = pcall(function(): number
		return Workspace:GetServerTimeNow()
	end)
	local base = if ok then serverNow else now
	share(ServerBoostService.UntilAttribute, if left > 0 then base + left else 0)
	share(ServerBoostService.MultAttribute, if left > 0 then mult else 1)
end

-- (tests swap the player list)
local everyone: () -> { Player } = function()
	return Players:GetPlayers()
end

local function refreshAll()
	for _, player in everyone() do
		Bonuses.invalidate(player)
		StateService.push(player)
	end
end

-- The next second a running tier ends (0: none runs).
local function nextEnd(now: number): number
	local soonest = 0
	for _, untilTime in untilByMult do
		if untilTime > now and (soonest == 0 or untilTime < soonest) then
			soonest = untilTime
		end
	end
	return soonest
end

local function plan()
	local target = nextEnd(clock())
	if target <= 0 or target == plannedFor then
		return
	end
	plannedFor = target
	after(math.max(0, target - clock()) + 0.5, function()
		if plannedFor ~= target or clock() < target then
			return -- another end was planned since (that timer handles it), or not yet
		end
		plannedFor = 0
		local now = clock()
		local before = ServerBoostService.activeMult(target - 1)
		for mult, untilTime in untilByMult do
			if untilTime <= now then
				untilByMult[mult] = nil
			end
		end
		local mult = ServerBoostService.activeMult(now)
		publish(now)
		refreshAll()
		if mult ~= before then
			Net.fireAll("Notify", {
				Text = if mult > 1 then `Server Luck is x{mult} now.` else "Server Luck ran out.",
				Kind = "Info",
			})
		end
		plan()
	end)
end

-- Adds `seconds` of Server Luck tier `mult` (x2 when it isn't a tier). A paid
-- receipt is never cut (`uncapped`: two prompts racing near the cap both get
-- their full time); otherwise at most MaxSeconds ahead. Returns the seconds
-- left of that tier.
function ServerBoostService.extend(seconds: number, buyer: Player?, uncapped: boolean?, mult: number?): number
	local tier = if isTier(mult) then mult :: number else ServerBoostService.Tiers[1]
	local now = clock()
	local start = math.max(now, untilByMult[tier] or 0)
	untilByMult[tier] = if uncapped then start + seconds else math.min(start + seconds, now + ServerBoostService.MaxSeconds)
	publish(now)
	if buyer then
		share(ServerBoostService.ByAttribute, buyer.DisplayName)
	end
	refreshAll()
	plannedFor = 0 -- (re-plan: this tier may end before or after the planned one)
	plan()
	return untilByMult[tier] - now
end

-- The "ServerBoost" receipt handler.
local function grantServerBoost(player: Player, _data: { [string]: any }, entry: MonetizationConfig.Entry): boolean
	local seconds = entry.Seconds
	if entry.ServerBoost ~= "Luck" or type(seconds) ~= "number" or seconds <= 0 or not isTier(entry.Mult) then
		return false
	end
	local mult = entry.Mult :: number
	local left = ServerBoostService.extend(seconds, player, true, mult)
	local active = ServerBoostService.activeMult()
	local waits = if active > mult then ` (after x{active} ends)` else ""
	Net.fireAll("Notify", {
		Text = `Server Luck x{mult}: {math.ceil(left / 60)} min for everyone{waits}. Thanks, {player.DisplayName}!`,
		Kind = "Reward",
	})
	return true
end

-- Registers the "ServerBoost" receipt handler (init(); idempotent).
function ServerBoostService.registerGrants()
	MonetizationService.register("ServerBoost", grantServerBoost)
end

function ServerBoostService.init()
	ServerBoostService.registerGrants()
	Bonuses.register("ServerLuck", function()
		local mult = ServerBoostService.activeMult()
		if mult > 1 then
			return { OreLuckMult = mult }
		end
		return {}
	end)
	share(ServerBoostService.UntilAttribute, 0)
	share(ServerBoostService.MultAttribute, 1)
end

function ServerBoostService.start() end

-- Test hooks.
ServerBoostService._test = {
	setClock = function(fn: () -> number)
		clock = fn
	end,
	setAfter = function(fn: (number, () -> ()) -> ())
		after = fn
	end,
	reset = function()
		table.clear(untilByMult)
		plannedFor = 0
	end,
	setPlayers = function(fn: () -> { Player })
		everyone = fn
	end,
	grant = grantServerBoost,
}

return ServerBoostService
