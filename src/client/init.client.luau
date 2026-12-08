--[[
	Terra Forge client bootstrap. Controllers are modules with optional
	init() and start(); same lifecycle as the server services.
	The client only does visuals and input; the server decides everything else.
	A controller listed here that doesn't exist yet is skipped with a warning.
]]

local Controllers = script:WaitForChild("Controllers")

local ORDER = {
	"StateController",
	"LightingController",
	"DecorController",
	"StudStyleController", -- the studded style: Roblox studs on the parts that stream in (StudStyleConfig)
	"HudController",
	-- (must stay before every other OpenUI listener: a remote's queued events go to its first
	-- connection only, and "Offline" fires early on a slow load)
	"NightShiftController", -- the "While you were away" window (owner 2026-11-07)
	"FxController",
	"MiningController",
	"InteractController",
	"AccessController",
	"PromptController",
	"CleaningController",
	"CleaningLookController", -- the store-card spray look (Cleaning/CardLook) on the cleaning minigame
	"MachineFxController",
	"PowerController", -- cables between poles and the machines they power
	"PenController",
	"IronBoxController",
	"PodiumController",
	"SellController",
	"BackpackController", -- the backpack inventory window: the HUD's backpack button, Q, gamepad R1
	"BlasterSlotController", -- the light HUD's BLASTER slot left of the backpack (Roblox's hotbar off): click, tap, 1
	"TechShopController",
	"MachineUpgradeController", -- a machine's upgrades at the machine (owner 2026-11-07)
	"FeederController", -- the Ore Feeder's counter on its side (owner 2026-11-07)
	"ElevatorTravelController", -- the elevator's travel cinematic (ElevatorController hands it the rides)
	"ElevatorController",
	"VaultController", -- the Blaster Vault shop and its crate opening
	"HoverboardController", -- the hoverboards panel (the side menu's HOVER), RIDE, every rider's board
	"GearShopController", -- the Gear shop at the SHOP stall
	"GearFxController", -- head lamps on characters, the Ore Magnet's pull lines
	"BackpackShopController", -- the backpack shop at the BACKPACKS stall (OpenUI "Backpacks")
	"BackpackWearController", -- every player's backpack on their back, the stall's display packs
	"BoostController", -- luck boosts view + the boost chips under the HUD coins
	"EnchantController", -- the Enchant shop at the rune table
	"ShopkeeperController", -- a big golem behind every shop counter: idle, emotes, waves, talks
	"WorkerController", -- Golem Workers: builds each Golem Pad's golem near the camera (WorkerService attributes)
	"MinerController", -- the Auto Miner's drill, cracks and the ore down its chute into the Ore Cleaner (MinerService attributes)
	"GolemController", -- golem inventory + followers (step 7; the side menu's GOLEMS opens it)
	"RoyalCapeController", -- the Dragon King's royal cape on every player who has it equipped (built on each client)
	"WorldMotionController", -- world animations: golem hops / equip jump, ore pops, hit flash, sell cash burst
	"MineJuiceController", -- the mining reel (Config/JuiceConfig): growing cracks + gold glints, chips, tok, ore into the bag
	"CapsuleController", -- capsule shop, the opening, the stall's odds board (step 7)
	"EggPanelController", -- the EGGS temple: the panel over the nearest egg, Buy Egg! (E), Auto (after CapsuleController)
	"PlacementController",
	"TeleportController", -- the quick-teleport bar at the top centre (after HudController)
	"MusicController", -- background music per zone (MusicConfig; volume = the TerraForgeMusic SoundGroup)
	"AmbienceController", -- quiet lobby sounds at the waterfalls, ponds, forge (AmbienceConfig; volume = the TerraForgeAmbience SoundGroup)
	"WeatherController", -- the weather on the surface: rain, storms, hail, snow, wind, heatwave, rainbow (WeatherConfig)
	"WeatherBonusController", -- a short word when the weather's bonus starts (owner 2026-11-07)
	"EventBoardController", -- the big iron billboard (owner 2026-11-07)
	"WheelController", -- step 7: the daily wheel screen and the FREE SPIN! chip
	"ArtifactController", -- step 7: the found moment, the collection book, the journal
	"LeaderboardController", -- the lobby boards + the HALL OF FAME panel
	"LevelController", -- the player LEVEL: the XP bar, orbs, the juicy level-up moment
	"CodexController", -- the ORE CODEX (side menu)
	"SettingsController", -- the SETTINGS panel; applies volumes / shake / rumble
	"ReduceMotionController", -- Reduce motion (SETTINGS + Roblox's own) -> UI/Motion.reduced(), with UI motion on or off
	"RebirthController", -- rebirth STAR FORGE: the window, the moment, the stars over names
	"StoreController", -- the Robux STORE window (side menu STORE, the HUD's Shop button)
	"QuestController", -- daily / weekly quests, the login streak popup (before the side menu that opens it)
	"StarterPackController", -- the one-time Starter Pack popup (first hour of play)
	"SideMenuController", -- the button column on the left (after the panels it opens)
	"TutorialController", -- the tutorial bubble and the guide beam to the step's target
	"LightWorldController", -- the light UI's world labels and prompts (only with UIConfig.LightUI on)
	"MoveController", -- the player's procedural moves (carry, throw, recoil, celebrations) on every R15 character near you
	"EmoteController", -- the EMOTES menu: the N key, the EMOTES tile (AnimConfig.Emotes)
	"UIMotionController", -- UI/Motion everywhere: windows pop, buttons squash, shop cards breathe, cash flies in
	"PixelFxController", -- the pixel reels' motion: rays turn, gleams sweep, pictures lean
	"SecretRevealController", -- the SECRET ores: the jackpot screen, the chat line
}

local loaded = {}
for _, name in ORDER do
	local module = Controllers:FindFirstChild(name)
	if module then
		loaded[name] = require(module) :: any
	else
		warn("[TerraForge] missing controller " .. name)
	end
end

for _, name in ORDER do
	local controller = loaded[name]
	if controller and controller.init then
		local ok, err = pcall(controller.init)
		if not ok then
			warn(`[TerraForge] {name}.init failed: {err}`)
		end
	end
end

for _, name in ORDER do
	local controller = loaded[name]
	if controller and controller.start then
		task.spawn(function()
			local ok, err = pcall(controller.start)
			if not ok then
				warn(`[TerraForge] {name}.start failed: {err}`)
			end
		end)
	end
end
