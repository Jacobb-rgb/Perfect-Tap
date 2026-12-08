--[[
	Terra Forge server bootstrap.

	Every module in Services/ is a table with optional init() and start().
	init() runs first for all services in ORDER (set up state, remotes,
	MachineService behaviours), then start() runs for each in its own thread
	(loops, connections). MachineService spawns machines in start(), so every
	behaviour is registered before the first machine appears.
	A service listed here that doesn't exist yet is skipped with a warning
	(feature packages add theirs over time).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Net = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Net"))

local Services = script:WaitForChild("Services")

-- Remotes exist before any client script asks for them.
Net.setupServer()
game:GetService("Players").PlayerRemoving:Connect(Net.forget)

local ORDER = {
	"DataService",
	"WorldService",
	"StudStyleService", -- the studded style switch (Workspace attributes) + the custom stud materials
	"StateService",
	"ItemService",
	"ToolService",
	"MovementService", -- the movement check: samples characters, trustedPosition for range checks (logging only)
	"MiningService",
	"CarryService", -- the backpack's contents and the auto-pickup (owner 2026-10-24)
	"BackpackService", -- the packs you own / wear and the BACKPACKS shop counter
	"PlotService",
	"MachineService",
	"IntakeService",
	"ConveyorService", -- belts + chutes: before PenService, which feeds its chute
	"EconomyService",
	"PenService",
	"PodiumService",
	"CleaningService",
	"ProcessingService",
	"IronBoxService",
	"SellService",
	"LogisticsService", -- Splitter, Sorter, Robot Arm, Sell Box
	"FeederService", -- the Ore Feeder: holds the ore you put in, feeds it to the line (owner 2026-11-07)
	"PowerService", -- power networks: machine speeds, cable attributes
	"ShopService",
	"WorkerService", -- Golem Workers: links each Golem Pad to its golem, the pads' attributes, State "Workers" (after Machine, Shop, State)
	"MinerService", -- the Auto Miner -> Ore Cleaner -> Ore Pen chain (after Machine, Processing, Pen; Elevator only in its ticks)
	"ElevatorService", -- the mine elevator (after EconomyService, StateService and WorldService)
	"VaultService", -- the Blaster Vault shop (buy the next blaster level, the crate opening)
	"MonetizationService", -- the one ProcessReceipt callback (grant handlers register in init)
	"HoverboardService", -- hoverboards: buy, equip, ride (after Carry, Cleaning, Elevator, Monetization)
	"GearService", -- the Gear shop at the SHOP stall (boots, lamp, backpack, gloves, magnet)
	"BoostService", -- luck boosts (Triple / Hexa Lucky), purchase prompts, boost expiry pushes
	"EnchantService", -- the Enchant shop at the rune table (EnchantCounter)
	"GolemService", -- golem pets: GolemAction, the followers attribute (step 7)
	"CapsuleService", -- golem capsules: CapsuleAction, the CapsuleStall prompt (step 7)
	"BuildService",
	"AccessService",
	"TeleportService", -- the quick teleports (BASE / LOBBY / VAULT / elevator)
	"BadgeService", -- badges from save data (BadgeConfig)
	"AnalyticsService", -- onboarding funnel, progression and coin flow (Roblox AnalyticsService)
	"WheelService", -- step 7: the free daily wheel (EmberChest prompt, WheelAction)
	"ArtifactService", -- step 7: artifact finds, the book / journal prompts, the base museums
	"LevelService", -- the player LEVEL: XP from the counters, level-up coins + income bonus (before LeaderboardService)
	"FindOfDayService", -- the Find of the Day, on the iron billboard (owner 2026-11-07)
	"NightShiftService", -- Night Shift: the free crate on return (owner 2026-11-07)
	"LeaderboardService", -- the 4 lobby leaderboards + hours played (after PodiumService)
	"ChampionService", -- the #1 avatars hopping on the HALL OF FAME (after LeaderboardService)
	"SettingsService", -- the side menu's SETTINGS record
	"CodexService", -- the ORE CODEX's NEW badges (seen ores)
	"RebirthService", -- rebirth STAR FORGE: the reset, Forge Stars, the Star Shop (after Plot, Podium)
	"ServerBoostService", -- Server Luck: x2 ore luck for the whole server (the "ServerBoost" receipts)
	"StoreService", -- the Robux STORE window: StoreAction -> purchase prompts (grants: MonetizationService)
	"QuestService", -- daily / weekly quests + the 7-day login streak (after Capsule, Wheel, Podium, State)
	"StarterPackService", -- the one-time Starter Pack: its receipt handler and the State offer
	"TutorialService", -- the first-time tutorial: steps from the save data, Skip / Got it
	"MoveService", -- the player's moves: Net "Move", celebrations from the existing hooks, the Spray loop
	"EmoteService", -- the emotes: Net "Emote" (whitelist, cooldown), the Emote character attribute
	"SecretService", -- the SECRET ores: the drop roll, the find (data), the chat line, Rainbow Nova on every server
}

local loaded = {}
for _, name in ORDER do
	local module = Services:FindFirstChild(name)
	if module then
		loaded[name] = require(module) :: any
	else
		warn("[TerraForge] missing service " .. name)
	end
end

for _, name in ORDER do
	local service = loaded[name]
	if service and service.init then
		local ok, err = pcall(service.init)
		if not ok then
			warn(`[TerraForge] {name}.init failed: {err}`)
		end
	end
end

for _, name in ORDER do
	local service = loaded[name]
	if service and service.start then
		task.spawn(function()
			local ok, err = pcall(service.start)
			if not ok then
				warn(`[TerraForge] {name}.start failed: {err}`)
			end
		end)
	end
end

print("[TerraForge] server ready")
