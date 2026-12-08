--[[
	Migrations: brings a loaded save up to DataTemplate.Version and cleans
	up types. Runs on every load (DataService.migrate) and is idempotent:
	running it again changes nothing. Pure (no services), so the Lune tests
	run it.

	Newer saves (docs/SAVE_AUDIT.md #1(b)): anything a newer build may have
	written that this server doesn't know is KEPT, never "repaired" away:
	ore ids, grades, recipes, item kinds, keep modes, golem kinds, enchant /
	gear / boost / artifact ids, and levels above what this server sells
	(clamped only to MAX_LEVEL_KEPT, a junk guard). Unknown items in machine
	queues and on the train move to the pen (the runtime drops queue items
	it can't read), where they wait. The readers clamp or ignore what they
	don't know (BlasterData.get / skin, TrainConfig levels,
	MachineData.keepsOre, PodiumService.podiumDesc, ...). Only junk types
	are dropped. tests/Migration.spec.luau runs a "future" save through and
	requires it unchanged. (DataService refuses saves with a higher Version
	outright; this is the second line for content added without a bump.)

	Version 2 (step d): PlacedMachines entries may carry In/Out queues.
	- MachineInventory: only string ids with whole counts >= 1 stay; a count
	  above MachineData.MaxInventory (999) is capped to it, never dropped.
	  Unknown ids are kept (a newer server may know them).
	- PlacedMachines: junk entries are dropped. X/Z are floored and R
	  becomes 0-3. A known machine without usable X/Z goes back to the
	  inventory (refunded at its Price when that type is at the cap).
	  In/Out items need a string K and O; well-formed items of a kind or
	  ore this server doesn't know move to Storage (kept: the machines would
	  drop queue items they can't read).
	- Storage: entries that aren't tables are dropped, and so is a dropper's
	  Drop (DropperConfig: never kept; in machine queues too).
	Layout repair (off the plot, overlapping) is NOT done here:
	Placement.sanitize does it when the plot spawns, so the player gets a toast.
	Platforms (same Version 3): an entry's level L is a whole number >= 1 or
	nil (the ground); 0 and junk become nil. Saves without L are unchanged.

	Version 3 (design v2):
	- Pickaxes are gone: Pickaxe/OwnedPickaxes are removed, BlasterLevel is a
	  whole number 1..MAX_LEVEL_KEPT and BlasterOre a short id string or "".
	- Retired machines (MachineData.Retired: Storage Crate, Sell Chute, Anvil)
	  leave the plot and the inventory; their queued items go to the pen
	  (data.Storage) and each machine is refunded at its price.
	- Podiums is a list of at least 4 strings: a storage key of a cleaned
	  ore, or "". A readable non-clean item on a podium moves to the pen; a
	  four-part key this server can't read stays. Slots past the 4th (a
	  newer build's, up to MAX_PODIUM_SLOTS_KEPT) stay when "" or four-part.
	- Coins, TotalEarned and LastSeen are finite numbers >= 0.

	No train (Version 18, owner 2026-11-17: "completely remove this system";
	the trains were step 2's): a save's data.Train goes on its first load
	here. Its cargo (waiting at the station or on the way: Cargo and
	TripCargo, every well-formed item) goes into the pen; the coins its
	capacity and speed levels cost come back (OLD_TRAIN_*_PRICES, frozen),
	and, once (Version < 18), so do the coins of the pen's level 2 (the
	train's Direct Unload: Upgrades.PenAutomation 2 -> 1) and the Forge
	Stars of the Star Shop's Express Rails (StarPerks.ExpressRails); the
	tutorial's step number moves down past the train's two steps (one
	"Take it home" step now).

	Machines + automation (step 3, same Version 3; DataTemplate fills the
	records in):
	- MachineUpgrades: { [string machine id] = { [string kind] = level } }
	  with whole levels 0..MAX_LEVEL_KEPT. Unknown machines, upgrade kinds
	  and levels above what this server sells are kept (a newer server may
	  sell them, as with MachineInventory); readers clamp to what is sold
	  (EconomyConfig.upgradeLevel, MachineData.speedMult / gradeOdds).
	  Retired machines, non-string keys and non-number levels are dropped,
	  empty records removed.
	- KeepMode is a short mode name (else the default; an unknown one reads
	  as the default); KeepList keeps short ore ids mapped to a boolean (true
	  keep, false send on; MachineData.keepsOre).
	- (Foundry.Stock: the Foundry's ingots, until Version 8.)
	- Upgrades is a record and Upgrades.PenAutomation a whole number
	  0..MAX_LEVEL_KEPT (readers clamp to EconomyConfig.PenAutomation; a newer
	  server may sell more levels).

	The owner's ore picture (2026-10-18, same Version 3): ores of the old
	roster that were replaced become their OreData.Renamed ore (same rarity)
	before anything else runs, wherever the save names an ore: item O fields
	(pen, machine queues, train, Foundry), storage keys ("Clean|Ruby|..." on
	podiums and in any other string), BlasterOre, the keys of Discovered,
	KeepList and OreCodex.Seen (steps 6-7; an existing entry of the new ore
	wins). This is the first step of run(): everything below (the steps 6-7
	records included) already sees the new ids. Golem kinds named after
	replaced ores are renamed by migrateSteps67 (GolemConfig.Renamed).

	The Royal Railway collection went (owner 2026-11-13: three collections
	for the three cases of his museum model; same Version, no new names):
	right after renameOres, on every load, each of its six artifacts a save
	still holds leaves Artifacts.Found and pays its coins once
	(RETIRED_ARTIFACT_COINS by rarity: Common 1,000, Uncommon 2,500, Rare
	6,000, Epic 15,000; one payment per artifact found, its duplicates paid
	their shards when found), its chapter flag goes and Equipped =
	"RoyalRailway" falls back to the last completed collection (nil).

	Steps 6-7 (same Version 3; DataTemplate fills the records in; `now` =
	os.time() unless the caller passes one, for the time caps). As with
	MachineInventory and MachineUpgrades, well-formed entries this server
	doesn't know are KEPT (Roblox keeps old servers running after an update:
	a player who joins one must not lose the golems, enchants, artifacts or
	gear levels a newer server gave them, paid ones included). Only junk
	types are dropped; the config readers clamp or ignore what they don't
	know (GearConfig.level, EnchantConfig.tierOf, GolemConfig.stats/equip,
	ArtifactConfig.countOf).
	- Gear: string keys with whole levels 0..MAX_LEVEL_KEPT (the four lines
	  this server sells always exist, broken = 0; other junk keys dropped).
	  The old CarryLevel N (1..5) folds into Backpack level N - 1 (same
	  capacity; the higher of the two wins) and CarryLevel is removed. A
	  save that still has CarryLevel is from before the Gear shop, when
	  everyone walked at 18: it gets Boots level 1 (18, GearConfig) at
	  least, so nobody walks slower after the update.
	- Enchants.Owned: string ids -> whole tiers 1..MAX_LEVEL_KEPT.
	  Enchants.Slots: at least EnchantConfig.MaxSlots strings; a slot keeps an
	  owned id only once (also in a slot the blaster level hasn't opened yet:
	  the readers count open slots only, so a rebirth never unslots).
	  Slots past MaxSlots (a newer build's, up to MAX_ENCHANT_SLOTS_KEPT)
	  stay when "" or an owned id not slotted before (readers skip them).
	- Boosts: finite whole os.time() seconds >= 0, at most now +
	  BoostConfig.MaxSavedSeconds (a year: a junk guard only; paid boost
	  time beyond MaxStackSeconds is kept, it is never lost).
	- Golems.Owned: entries { Id, Kind, ... } with a whole unique Id
	  1..MAX_GOLEM_ID and a string Kind (unknown kinds too), at most
	  GolemConfig.MaxSaved. Paid and Locked must be booleans (else dropped).
	  Other fields a newer server adds (trading flags, sources) are KEPT when
	  they are well-formed scalars: a string key of at most
	  MAX_FIELD_KEY_LENGTH characters with a boolean, finite number or string
	  of at most MAX_FIELD_TEXT_LENGTH characters; at most MAX_GOLEM_FIELDS of
	  them per entry (the first by name); anything else is dropped. A Kind
	  in GolemConfig.Renamed (RubyKnight, StormcoreTitan, StarmetalSovereign:
	  the 36-ore roster's names) becomes its new id. Equipped:
	  at most GolemConfig.EquipSlots unique owned ids (unknown kinds too:
	  GolemConfig.stats / equippedKinds skip them). NextId
	  is a whole number above every owned Id.
	- Daily (the retired 7-day Ember Chest streak, replaced by the daily
	  wheel: docs/plans/V2_PLAN.md) is removed.
	- Wheel.NextSpinAt: finite whole >= 0, at most now + WheelConfig.CooldownSeconds.
	  Wheel.Spins (the bought spins held): a whole number >= 0 (junk = 0), at
	  most WheelConfig.MaxSavedSpins (a junk guard no purchase gets near:
	  bought spins are never cut).
	- Artifacts.Found: string ids -> whole counts 1..ArtifactConfig.MaxCount;
	  Chapters: string ids -> true; Equipped: a string of at most
	  MAX_EQUIPPED_LENGTH characters (unknown ids kept: ArtifactConfig.
	  equipped ignores them), anything else nil.
	- Stats is a record; Stats.ArtifactsFound / CapsulesOpened / WheelSpins /
	  WheelOres / StarsEarned / BestBlaster / RunForged / BlastersPaid /
	  BlasterCredit are whole numbers >= 0; Stats.RunPaid is a boolean.
	- Rebirth (RebirthConfig): Rebirths and Stars are whole numbers >= 0;
	  StarPerks maps short string ids to whole levels 1..MAX_LEVEL_KEPT (a
	  newer build's perks and levels kept, junk and levels below 1 dropped);
	  PlotGlow is a short id or "" (a colour this build doesn't know stays).
	- Star blasters (StarBlasterData): RebirthWeapons and RebirthWeaponPasses
	  map short string ids to true (a newer build's weapons kept, junk
	  dropped); StarBlaster is a short id or "".
	- Not here: Settings (SettingsService.read) and OreCodex
	  (CodexService.prepare) are repaired by their services once per load
	  (DataService.onLoaded, after this chain), next to the code that owns
	  their rules.
	Every step above runs once per load, in this order, inside run(); the
	Version stayed 3 (all of it is additive and idempotent).

	Step 8 (Robux receipts, same Version 3):
	- PurchaseLog: [purchaseId] = { Product = a short string, At = finite
	  >= 0 } (other fields kept); entries whose id left Purchases (trimmed
	  together) and junk are dropped.
	- Golems.Pending (when present): { Kind = a short string, Paid =
	  boolean? } entries, renamed kinds renamed, at most
	  GolemConfig.MaxPending; junk dropped.
	- Enchants.Passes (when present): owned enchant ids -> true.

	Version 4 (bigger plots: the build grid went from 12x12 to 16x16 cells,
	docs: build/reviews/bigger_plots_plan.md section 4):
	- A save loaded with a Version below 4 (or none that is a number) moves
	  every PlacedMachines entry by X + 2, Z + 4, once: the old layout keeps
	  its plot-local place, centred across and against the back wall, so its
	  belts stay on the PEN / TRAIN / FOUNDRY chutes (X 3/6/9 -> 5/8/11 on
	  the back row Z 11 -> 15). Decks (L) move with their platform; queues
	  and settings stay. Junk X/Z still goes to the inventory, as above.
	- The trigger is the loaded Version, never a template field: ProfileStore
	  reconciles the template in BEFORE this runs, so a new field would
	  already read "done". Saves with Version 4 or more are never moved.

	Version 6 (one Furnace, owner 2026-10-24): the Brick, Blast and Plasma
	Furnaces are the Furnace's tiers now (MachineData Retired: refunded and
	taken off the plot like the other retired machines, above), and the
	Furnace takes crushed ore only. A save loaded with a Version below 6
	(the trigger is the loaded Version, as for Version 4), once:
	- gets back the coins of the Speed levels it bought for those three
	  furnaces (the upgrade records go with the retired machines);
	- moves what isn't crushed ore out of its Furnaces' queues to the pen;
	- gets a Crusher in its Build menu if its starter kit was given and it
	  has none placed or waiting there.

	Version 7 (owner 2026-10-24: three free podiums and two for Robux): the
	podium list has 5 slots (a 4-slot list gets an empty 5th, always: the
	repair below); slot 3 is free now and the Podiums perk unlocks 4 and 5.
	The bump keeps an older server (4 slots, slot 3 behind the perk) from
	loading a 5-slot save.

	Version 8 (owner 2026-10-24: no Foundry, blasters come from the Vault
	only): a save loaded with a Version below 8, once: the Foundry's ingot
	stock (data.Foundry.Stock) goes into the Ore Pen (every well-formed
	item, junk dropped) and data.Foundry goes. The bump keeps an older
	server (which forges and rebuilds data.Foundry) from loading the save.
	Stats.RunForged now counts the levels bought with coins in the run
	(VaultService), and Stats.RunIncome (a number >= 0, the coins / s kept
	at the last rebirth) floors the run's Vault prices.

	Version 9 (owner 2026-10-24: the backpack): no ore is carried in the
	hands any more, everything goes into the backpack.
	- data.BackpackItems = { [storage key] = whole count }: key-shaped keys
	  (a newer build's ores and grades too) with counts 1..MAX_BACKPACK_KEPT,
	  junk dropped (every load).
	- data.Backpacks = { Equipped, Owned = { [id] = true } }: short ids (an
	  id this build doesn't know stays: a newer build's pack; its capacity
	  reads as the starter's); the starter pack is always owned; an equipped
	  KNOWN pack that isn't owned falls back to the starter (every load).
	- Once (loaded Version below 9): the Gear shop's old Ore Backpack level
	  (Gear.Backpack, capacities 1 / 2 / 3 / 5 / 8 / 12 by level) becomes
	  the smallest pack holding at least as much, owned and equipped if it
	  is bigger than the one worn; Gear.Backpack goes (the line left the
	  Gear shop), and the coins its levels cost (OLD_BACKPACK_PRICES for the
	  Gear levels bought, OLD_CARRY_PRICES for an old CarryLevel folded in the
	  same load: the larger), less that pack's own price, go back into
	  data.Coins (review 2026-10-27).

	Version 11 (owner 2026-10-29: the egg panel's trash icon): a no-op step.
	data.Golems.AutoDelete = { [kind] = true } (the golem kinds the player
	auto-deletes from coin eggs: CapsuleService) comes in by reconcile; the
	bump keeps an older server from loading a save that names it. Every
	load, when present: short string kinds -> true (renamed kinds renamed,
	a newer build's kinds kept), at most MAX_AUTO_DELETE; junk dropped.

	Version 13 (owner 2026-11-06: "Ano, vypnout"): once (loaded Version below
	13), Golems.AutoDelete loses the kinds whose rarity rose with the v12
	golem stats (V13_RAISED_KINDS). A trash icon set while CoalChomper was
	Common would otherwise delete the 1 % Epic it is now. The player can set
	it again; later loads leave it.

	Version 17 (owner 2026-11-15: floors bought one by one in the elevator,
	ElevatorService): Upgrades.Floors = { [floor Id] = true }, the floors
	bought. Every load: a missing or junk set becomes {}; short string ids
	with true stay (a newer build's floors too), anything else goes. A save
	that bought the old one-time elevator (Upgrades.Elevator == true) paid
	for every floor: it owns every floor with a price (MineFloors.priceOf
	> 0), and the old Upgrades.Elevator field goes (true, false or junk).
	That step consumes its own trigger, so it runs on every load without a
	version gate (idempotent); the bump keeps an older server, which would
	read the elevator as not bought, from loading the save.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ArtifactConfig = require(Shared.Config.ArtifactConfig)
local BackpackData = require(Shared.Config.BackpackData)
local BoostConfig = require(Shared.Config.BoostConfig)
local EnchantConfig = require(Shared.Config.EnchantConfig)
local GameConfig = require(Shared.Config.GameConfig)
local GearConfig = require(Shared.Config.GearConfig)
local GolemConfig = require(Shared.Config.GolemConfig)
local LevelConfig = require(Shared.Config.LevelConfig)
local WheelConfig = require(Shared.Config.WheelConfig)
local ItemData = require(Shared.Config.ItemData)
local MachineData = require(Shared.Config.MachineData)
local MineFloors = require(Shared.Config.MineFloors)
local OreData = require(Shared.Config.OreData)
local WorkerLogic = require(Shared.Workers.WorkerLogic)
local DataTemplate = require(script.Parent.DataTemplate)

local Migrations = {}

Migrations.Latest = 19 -- 19: the Golem Workers and the Auto Miner (no step: new names a save can hold, so an older server refuses the save: the pad machine ids GolemPad, GolemPadLava, GolemPadCrystal, GolemPadRoyal, the records' Kind, the AutoMiner machine id and data.AutoMine; data.Workers is matched to the Golem Pads on every load, WorkerLogic.reconcile); 18: no train (data.Train, the Direct Unload level and the Express Rails perk go once, paid back, see run()); 5: the player LEVEL record (repaired below on every load); 6: one Furnace, a Crusher once; 7: five podiums (3 free); 8: no Foundry; 9: the backpack; 10: secret ores (no step: new ore ids a save can name, so an older server refuses the save; Stats.SecretsFound comes in by reconcile); 11: the golems' auto-delete (a no-op step, see run()); 12: the HUGE golems (no step: new golem kinds a save can name, so an older server refuses the save); 13: the auto-delete flags of the golems that got rarer go once; 14: Night Shift's crate (no step: a new field, so an older server refuses the save; data.NightShift is repaired below on every load); 15: the one belt's level (no step: MachineUpgrades.Conveyor.Speed is a new value a save can name, so an older server, where a bought level would run at 1x, refuses the save); 16: the Ore Feeder (no step: a new machine id, its queue and its Capacity level are names a save can hold, so an older server refuses the save); 17: floors bought one by one (Upgrades.Floors; an old bought Upgrades.Elevator owns every floor with a price, on every load, see run())

export type Report = { Moved: number, Dropped: number }

local MAX_INVENTORY = MachineData.MaxInventory
-- Highest saved level of any upgrade line (readers clamp to what is sold).
local MAX_LEVEL_KEPT = GameConfig.MaxLevelKept
local PODIUM_SLOTS = 5 -- EconomyConfig.Podiums.Max (Version 7: 3 free + 2 for Robux; 4 before)
-- Version 4: the 12 -> 16 grid move of a placed machine's cell. Frozen numbers of
-- THIS step, never derived from GameConfig.PlotCells: a later resize would then
-- mis-move the version 3 saves (a later resize adds its own step).
local V4_SHIFT_X = 2 -- (16 - 12) / 2: keeps the old layout's plot-local X (centred across)
local V4_SHIFT_Z = 4 -- 16 - 12: keeps it against the back wall, on the chutes
-- a newer build may sell more podiums: its slots past PODIUM_SLOTS are kept up to here
local MAX_PODIUM_SLOTS_KEPT = 16
-- and more enchant slots: kept past EnchantConfig.MaxSlots up to here
local MAX_ENCHANT_SLOTS_KEPT = 16
local MAX_GOLEM_ID = 2 ^ 31 - 1
-- extra golem entry fields a newer server may add (see the header)
local MAX_GOLEM_FIELDS = 8
local MAX_FIELD_KEY_LENGTH = 32
local MAX_FIELD_TEXT_LENGTH = 64
-- data.Artifacts.Equipped: a collection id (or "" = none) is never longer
local MAX_EQUIPPED_LENGTH = 64
-- The Royal Railway collection's artifacts (gone 2026-11-13) -> the coins each one found pays
-- once, by its rarity (frozen: retireRailway)
local RETIRED_ARTIFACT_COINS: { [string]: number } = {
	GoldenSpike = 1000, -- Common
	ConductorWhistle = 1000, -- Common
	RailLantern = 2500, -- Uncommon
	LastTicket = 2500, -- Uncommon
	RoyalTimetable = 6000, -- Rare
	LocomotiveCrest = 15000, -- Epic
}
local RETIRED_COLLECTION = "RoyalRailway"
local GOLEM_FLAGS = { Paid = true, Locked = true } -- booleans or nothing
local MAX_AUTO_DELETE = 64 -- Golems.AutoDelete kinds kept (CapsuleService.MaxAutoDelete)
-- Version 13: the kinds whose rarity rose from save v11 to v12 (frozen)
local V13_RAISED_KINDS = { "CopperTinker", "CoalChomper", "QuartzSprite", "DiamondDuke" }
local OLD_CARRY_LEVELS = 5 -- the retired ToolData carry levels 1..5
-- Version 9: what the Gear shop's retired Ore Backpack held at each level 0..5 (frozen)
local OLD_BACKPACK_CAPACITY = { 1, 2, 3, 5, 8, 12 }
-- ... and what its levels 1..5 cost (frozen): the coins paid past the pack it becomes go back
local OLD_BACKPACK_PRICES = { 800, 5000, 30000, 180000, 1100000 }
-- what the retired ToolData carry levels 1..5 cost (frozen): a save that still had CarryLevel
-- (folded into Gear.Backpack this load) paid these, not the Gear shop's prices
local OLD_CARRY_PRICES = { 0, 300, 1500, 6000, 25000 }
-- Version 18: what the train's capacity levels 1..9 and speed levels 1..5 cost (frozen, the
-- old TrainConfig), the pen's level 2 (the train's Direct Unload) and each level of the Star
-- Shop's Express Rails (Forge Stars): all paid back when the train goes
local OLD_TRAIN_CAPACITY_PRICES = { 2000, 15000, 120000, 900000, 6e6, 40e6, 250e6, 1.5e9, 10e9 }
local OLD_TRAIN_SPEED_PRICES = { 3000, 25000, 200000, 1.5e6, 10e6 }
local OLD_DIRECT_UNLOAD_PRICE = 250000
local OLD_EXPRESS_RAILS_STARS = { 2, 2, 2 }
-- the most of one item a backpack keeps (2x the biggest pack with Strong Back, and room
-- for a newer build's bigger packs)
local MAX_BACKPACK_KEPT = 5000
-- ids this server doesn't know (a newer build's ores, grades, kinds, modes)
-- are kept when they are short strings (docs/SAVE_AUDIT.md #1(b))
local MAX_ID_LENGTH = 64
local MAX_KEY_LENGTH = 160 -- a storage key "Kind|Ore|Grade|Recipe"

-- A short string id (known to this server or not).
local function idLike(v: any): boolean
	return type(v) == "string" and v ~= "" and #v <= MAX_ID_LENGTH
end

-- A storage key of four parts with a kind and an ore (known to this server or not).
local function keyLike(v: any): boolean
	if type(v) ~= "string" or #v > MAX_KEY_LENGTH then
		return false
	end
	local parts = string.split(v, "|")
	return #parts == 4 and parts[1] ~= "" and parts[2] ~= ""
end

local function isFinite(v: any): boolean
	return type(v) == "number" and v == v and v > -math.huge and v < math.huge
end

-- Values of a table in a fixed order: number keys ascending, then the rest
-- by name. Saves are plain arrays, but a damaged one might not be.
local function values(t: { [any]: any }): { any }
	local keys = {}
	for k in t do
		table.insert(keys, k)
	end
	table.sort(keys, function(a: any, b: any): boolean
		local an, bn = type(a) == "number", type(b) == "number"
		if an ~= bn then
			return an
		end
		if an then
			return a < b
		end
		return tostring(a) < tostring(b)
	end)
	local list = {}
	for _, k in keys do
		table.insert(list, t[k])
	end
	return list
end

-- Replaces the contents of `t` with `list` (keeps the table itself).
local function refill(t: { [any]: any }, list: { any })
	table.clear(t)
	for i, v in list do
		t[i] = v
	end
end

local function wellFormed(item: any): boolean
	return type(item) == "table"
		and type(item.K) == "string"
		and type(item.O) == "string"
		and (item.G == nil or type(item.G) == "string")
		and (item.R == nil or type(item.R) == "string")
end

-- Ores of the old roster -> their replacements (OreData.Renamed), everywhere a save names an ore.
local function renameOres(data: { [string]: any })
	local renamed = OreData.Renamed
	local function storageKey(text: string): string
		local kind, ore, rest = string.match(text, "^([^|]*)|([^|]*)(.*)$")
		if kind and ore and rest and ItemData.Kinds[kind] and renamed[ore] then
			return kind .. "|" .. renamed[ore] .. rest
		end
		return text
	end
	local seen: { [any]: boolean } = {}
	local function walk(t: { [any]: any }, depth: number)
		if depth > 8 or seen[t] then
			return
		end
		seen[t] = true
		if type(t.O) == "string" and renamed[t.O] then
			t.O = renamed[t.O]
		end
		for k, v in t do
			if type(v) == "table" then
				walk(v, depth + 1)
			elseif type(v) == "string" and string.find(v, "|", 1, true) then
				t[k] = storageKey(v)
			end
		end
	end
	walk(data, 0)
	-- the backpack is keyed by storage key: a renamed ore's stack joins its new key
	local items = data.BackpackItems
	if type(items) == "table" then
		local keys = {}
		for key in items do
			table.insert(keys, key)
		end
		for _, key in keys do
			local new = if type(key) == "string" then storageKey(key) else key
			local count = items[key]
			if new ~= key and type(count) == "number" then
				items[key] = nil
				items[new] = (if type(items[new]) == "number" then items[new] else 0) + count
			end
		end
	end
	if type(data.BlasterOre) == "string" and renamed[data.BlasterOre] then
		data.BlasterOre = renamed[data.BlasterOre]
	end
	-- ore-keyed maps: Discovered, KeepList and the ORE CODEX's seen ores (steps 6-7,
	-- so a renamed ore the player had looked at gets no NEW badge again)
	local codex = data.OreCodex
	local maps = { data.Discovered, data.KeepList, if type(codex) == "table" then codex.Seen else nil }
	for i = 1, 3 do
		local map = maps[i]
		if type(map) == "table" then
			local moves = {}
			for old, new in renamed do
				if map[old] ~= nil then
					table.insert(moves, { old, new })
				end
			end
			for _, move in moves do
				if map[move[2]] == nil then
					map[move[2]] = map[move[1]]
				end
				map[move[1]] = nil
			end
		end
	end
end

-- The keys of a table (so entries can be removed while walking them).
local function keysOf(t: { [any]: any }): { any }
	local keys = {}
	for k in t do
		table.insert(keys, k)
	end
	return keys
end

local function deepCopy(v: any): any
	if type(v) ~= "table" then
		return v
	end
	local out = {}
	for k, x in v do
		out[k] = deepCopy(x)
	end
	return out
end

-- data[field] as a table: anything else is replaced by a copy of the
-- template's record (counted as dropped when it wasn't nil).
local function record(data: { [string]: any }, field: string, report: Report): { [any]: any }
	local t = data[field]
	if type(t) ~= "table" then
		if t ~= nil then
			report.Dropped += 1
		end
		t = deepCopy((DataTemplate :: any)[field])
		data[field] = t
	end
	return t
end

-- t[field] as a table (a fresh empty one when missing or junk).
local function subTable(t: { [any]: any }, field: string, report: Report): { [any]: any }
	local sub = t[field]
	if type(sub) ~= "table" then
		if sub ~= nil then
			report.Dropped += 1
		end
		sub = {}
		t[field] = sub
	end
	return sub
end

-- A whole number in lo..hi from a finite number (floored, clamped); nil for junk.
local function wholeIn(v: any, lo: number, hi: number): number?
	if not isFinite(v) then
		return nil
	end
	return math.clamp(math.floor(v), lo, hi)
end

-- One well-formed golem entry: Id and Kind, Paid / Locked when they are
-- booleans, and the extra scalar fields a newer server added (header).
local function cleanGolem(entry: { [any]: any }, id: number, kind: string, report: Report): { [string]: any }
	local clean: { [string]: any } = { Id = id, Kind = kind }
	local extras = {}
	for key, value in entry do
		if key == "Id" or key == "Kind" then
			continue
		end
		if GOLEM_FLAGS[key] then
			if type(value) == "boolean" then
				clean[key] = value
			else
				report.Dropped += 1
			end
		elseif
			type(key) == "string"
			and #key <= MAX_FIELD_KEY_LENGTH
			and (type(value) == "boolean" or isFinite(value) or (type(value) == "string" and #value <= MAX_FIELD_TEXT_LENGTH))
		then
			table.insert(extras, key)
		else
			report.Dropped += 1
		end
	end
	table.sort(extras)
	for i, key in extras do
		if i > MAX_GOLEM_FIELDS then
			report.Dropped += 1
		else
			clean[key] = entry[key]
		end
	end
	return clean
end

-- Steps 6-7: gear, enchants, boosts, golems, wheel, artifacts, new stats.
local function migrateSteps67(data: { [string]: any }, now: number, report: Report)
	-- the retired 7-day Ember Chest streak (the daily wheel replaced it)
	if data.Daily ~= nil then
		data.Daily = nil
	end

	-- gear levels (unknown lines and levels kept); the old CarryLevel N becomes Backpack level N - 1
	local gear = record(data, "Gear", report)
	for _, key in keysOf(gear) do
		local v = gear[key]
		local level = if type(key) == "string" then wholeIn(v, 0, MAX_LEVEL_KEPT) else nil
		if level == nil then
			-- junk (a known line comes back as 0 below)
			report.Dropped += 1
			gear[key] = nil
		elseif level ~= v then
			gear[key] = level
		end
	end
	for _, lineId in GearConfig.LineIds do
		if gear[lineId] == nil then
			gear[lineId] = 0
		end
	end
	local carry = data.CarryLevel
	if carry ~= nil then
		if isFinite(carry) then
			-- the old levels were 1..OLD_CARRY_LEVELS: higher junk never gives more
			local backpack = math.clamp(math.floor(carry) - 1, 0, OLD_CARRY_LEVELS - 1)
			gear.Backpack = math.max(tonumber(gear.Backpack) or 0, backpack)
		end
		data.CarryLevel = nil
		-- from before the Gear shop: the old walk speed (18) is Boots I now
		gear.Boots = math.max(gear.Boots, 1)
	end

	-- enchants: owned tiers (unknown ids and tiers kept), then slots (owned, unique, opened by the blaster level)
	local enchants = record(data, "Enchants", report)
	local owned = subTable(enchants, "Owned", report)
	for _, id in keysOf(owned) do
		local tier = owned[id]
		local whole = if type(id) == "string" and isFinite(tier) and tier >= 1 then wholeIn(tier, 1, MAX_LEVEL_KEPT) else nil
		if whole == nil then
			owned[id] = nil
			report.Dropped += 1
		elseif whole ~= tier then
			owned[id] = whole
		end
	end
	local slots = enchants.Slots
	if slots ~= nil and type(slots) ~= "table" then
		report.Dropped += 1
	end
	local cleanSlots = {}
	local slotted: { [string]: boolean } = {}
	for i = 1, EnchantConfig.MaxSlots do
		local id = if type(slots) == "table" then slots[i] else nil
		-- (a slot the blaster level hasn't opened keeps its enchant: EnchantConfig.stats reads
		-- open slots only, so it works again once the level opens it, e.g. after a rebirth)
		if type(id) == "string" and id ~= "" and owned[id] ~= nil and not slotted[id] then
			slotted[id] = true
			cleanSlots[i] = id
		else
			if id ~= nil and id ~= "" then
				report.Dropped += 1
			end
			cleanSlots[i] = ""
		end
	end
	-- slots a newer build added stay ("" or an owned id once; the readers only look at 1..MaxSlots)
	local function extraSlot(id: any): boolean
		return id == "" or (type(id) == "string" and owned[id] ~= nil and not slotted[id])
	end
	local lastExtra = EnchantConfig.MaxSlots
	if type(slots) == "table" then
		for i = EnchantConfig.MaxSlots + 1, MAX_ENCHANT_SLOTS_KEPT do
			if extraSlot(slots[i]) then
				lastExtra = i
			end
		end
	end
	for i = EnchantConfig.MaxSlots + 1, MAX_ENCHANT_SLOTS_KEPT do
		local id = if type(slots) == "table" then slots[i] else nil
		if i <= lastExtra and extraSlot(id) then
			if id ~= "" then
				slotted[id] = true
			end
			cleanSlots[i] = id
		else
			if id ~= nil and id ~= "" then
				report.Dropped += 1
			end
			if i <= lastExtra then
				cleanSlots[i] = ""
			end
		end
	end
	enchants.Slots = cleanSlots
	-- step 8: the Mythic enchants a game pass gave (string ids -> true; a refund takes back
	-- only these); a mark for an enchant that isn't owned is dropped
	local passes = enchants.Passes
	if passes ~= nil then
		if type(passes) ~= "table" then
			enchants.Passes = {}
			report.Dropped += 1
		else
			for _, id in keysOf(passes) do
				if type(id) ~= "string" or passes[id] ~= true or owned[id] == nil then
					passes[id] = nil
					report.Dropped += 1
				end
			end
		end
	end

	-- boosts: whole os.time() seconds, never absurdly far ahead (MaxSavedSeconds
	-- is a junk guard: paid time stacked past MaxStackSeconds is kept)
	local boosts = record(data, "Boosts", report)
	for _, kindId in BoostConfig.KindIds do
		local field = BoostConfig.Kinds[kindId].Field
		local v = boosts[field]
		if not isFinite(v) or v < 0 then
			if v ~= nil then
				report.Dropped += 1
			end
			boosts[field] = 0
		else
			boosts[field] = math.min(math.floor(v), now + BoostConfig.MaxSavedSeconds)
		end
	end

	-- golems: well-formed unique entries (unknown kinds kept), equipped ids of
	-- known kinds that exist, NextId above them all
	local golems = record(data, "Golems", report)
	local ownedGolems = {}
	local kinds: { [number]: string } = {}
	local maxId = 0
	local list = golems.Owned
	if type(list) == "table" then
		for _, entry in values(list) do
			local id = if type(entry) == "table" then entry.Id else nil
			local kind = if type(entry) == "table" then entry.Kind else nil
			-- a renamed kind (GolemConfig.Renamed) takes its new id
			local renamed = if type(kind) == "string" then GolemConfig.Renamed[kind] else nil
			if renamed then
				kind = renamed
			end
			if
				isFinite(id)
				and id >= 1
				and id <= MAX_GOLEM_ID
				and id == math.floor(id)
				and not kinds[id]
				and type(kind) == "string"
				and kind ~= ""
				and #ownedGolems < GolemConfig.MaxSaved
			then
				kinds[id] = kind
				maxId = math.max(maxId, id)
				table.insert(ownedGolems, cleanGolem(entry, id, kind, report))
			else
				report.Dropped += 1
			end
		end
	elseif list ~= nil then
		report.Dropped += 1
	end
	golems.Owned = ownedGolems
	local equipped = {}
	local wearing = golems.Equipped
	if type(wearing) == "table" then
		for _, id in values(wearing) do
			-- (a newer build's kinds stay equipped: GolemConfig.stats / equippedKinds skip them)
			local kind = if type(id) == "number" then kinds[id] else nil
			if kind and not table.find(equipped, id) and #equipped < GolemConfig.EquipSlots then
				table.insert(equipped, id)
			else
				report.Dropped += 1
			end
		end
	elseif wearing ~= nil then
		report.Dropped += 1
	end
	golems.Equipped = equipped
	local nextId = golems.NextId
	local wholeNext = if isFinite(nextId) then math.floor(nextId) else 1
	golems.NextId = math.clamp(math.max(wholeNext, maxId + 1), 1, MAX_GOLEM_ID + 1)
	-- step 8: paid golems waiting past MaxSaved (a Royal capsule receipt's credit):
	-- { Kind, Paid? } entries (unknown kinds kept, renamed ones renamed), at most MaxPending
	local pending = golems.Pending
	if pending ~= nil then
		local waiting = {}
		if type(pending) == "table" then
			for _, entry in values(pending) do
				local kind = if type(entry) == "table" then entry.Kind else nil
				local paid = if type(entry) == "table" then entry.Paid else nil
				if type(kind) == "string" and GolemConfig.Renamed[kind] then
					kind = GolemConfig.Renamed[kind]
				end
				if idLike(kind) and (paid == nil or type(paid) == "boolean") and #waiting < GolemConfig.MaxPending then
					entry.Kind = kind -- (the entry itself: fields a newer build adds stay)
					table.insert(waiting, entry)
				else
					report.Dropped += 1
				end
			end
			refill(pending, waiting)
		else
			golems.Pending = waiting
			report.Dropped += 1
		end
	end

	-- Version 11 (the egg panel's trash, owner 2026-10-29): Golems.AutoDelete, the golem kinds
	-- the player auto-deletes from coin eggs (CapsuleService), comes in by reconcile: a no-op step
	-- (nothing moves; the version says a save may name it, so an older server refuses the save).
	-- Every load, when present: short string kinds -> true (renamed kinds renamed, a newer
	-- build's kinds kept: CapsuleService reads known ones), at most MAX_AUTO_DELETE; junk dropped.
	local autoDelete = golems.AutoDelete
	if autoDelete ~= nil then
		if type(autoDelete) ~= "table" then
			golems.AutoDelete = {}
			report.Dropped += 1
		else
			local count = 0
			for _, kind in keysOf(autoDelete) do
				local renamed = if type(kind) == "string" then GolemConfig.Renamed[kind] else nil
				if renamed and autoDelete[kind] == true then
					autoDelete[kind] = nil
					autoDelete[renamed] = true
				end
			end
			for _, kind in keysOf(autoDelete) do
				if not idLike(kind) or autoDelete[kind] ~= true or count >= MAX_AUTO_DELETE then
					autoDelete[kind] = nil
					report.Dropped += 1
				else
					count += 1
				end
			end
		end
	end

	-- the daily wheel: a whole time, at most one cooldown ahead
	local wheel = record(data, "Wheel", report)
	local spinAt = wheel.NextSpinAt
	if not isFinite(spinAt) or spinAt < 0 then
		if spinAt ~= nil then
			report.Dropped += 1
		end
		wheel.NextSpinAt = 0
	else
		wheel.NextSpinAt = math.min(math.floor(spinAt), now + WheelConfig.CooldownSeconds)
	end
	-- the bought spins held: a whole count (paid: kept, only junk repaired)
	local spins = wheel.Spins
	if spins == nil then
		wheel.Spins = 0
	elseif not isFinite(spins) or spins < 0 then
		wheel.Spins = 0
		report.Dropped += 1
	else
		wheel.Spins = math.min(math.floor(spins), WheelConfig.MaxSavedSpins)
	end

	-- artifacts: string ids with whole counts, chapters read (unknown ids kept)
	local artifacts = record(data, "Artifacts", report)
	local found = subTable(artifacts, "Found", report)
	for _, id in keysOf(found) do
		local n = found[id]
		local whole = if type(id) == "string" and isFinite(n) and n >= 1 then wholeIn(n, 1, ArtifactConfig.MaxCount) else nil
		if whole == nil then
			found[id] = nil
			report.Dropped += 1
		elseif whole ~= n then
			found[id] = whole
		end
	end
	local chapters = subTable(artifacts, "Chapters", report)
	for _, id in keysOf(chapters) do
		if type(id) ~= "string" or chapters[id] ~= true then
			chapters[id] = nil
			report.Dropped += 1
		end
	end
	-- whose title + podium skin show: a short string ("" = none), else nil (the last completed)
	local pick = artifacts.Equipped
	if pick ~= nil and (type(pick) ~= "string" or #pick > MAX_EQUIPPED_LENGTH) then
		artifacts.Equipped = nil
		report.Dropped += 1
	end

	-- the new stats
	local stats = record(data, "Stats", report)
	local wholeStats = {
		"ArtifactsFound",
		"CapsulesOpened",
		"WheelSpins",
		"WheelOres",
		"StarsEarned",
		"BestBlaster",
		"RunForged",
		"BlastersPaid",
		"BlasterCredit",
	}
	for _, field in wholeStats do
		local v = stats[field]
		stats[field] = if isFinite(v) and v > 0 then math.floor(math.min(v, 1e15)) else 0
	end

	-- the coins / s kept at the last rebirth (a floor under the run's Vault prices)
	local runIncome = stats.RunIncome
	stats.RunIncome = if isFinite(runIncome) and runIncome > 0 then math.min(runIncome, 1e27) else 0

	if stats.RunPaid ~= nil and type(stats.RunPaid) ~= "boolean" then
		stats.RunPaid = false
		report.Dropped += 1
	end

	-- rebirth: whole counts, Star Shop levels by short ids (unknown perks and levels kept)
	for _, field in { "Rebirths", "Stars" } do
		local v = data[field]
		if v ~= nil and not isFinite(v) then
			report.Dropped += 1
		end
		data[field] = if isFinite(v) and v > 0 then math.floor(math.min(v, 1e15)) else 0
	end
	-- the Plot Glow pick: a short id (a newer build's colour kept) or "" (off)
	if data.PlotGlow ~= nil and data.PlotGlow ~= "" and not idLike(data.PlotGlow) then
		report.Dropped += 1
		data.PlotGlow = ""
	elseif data.PlotGlow == nil then
		data.PlotGlow = ""
	end
	local perks = record(data, "StarPerks", report)
	for _, id in keysOf(perks) do
		local level = perks[id]
		local whole = if idLike(id) and isFinite(level) and level >= 1 then wholeIn(level, 1, MAX_LEVEL_KEPT) else nil
		if whole == nil then
			perks[id] = nil
			report.Dropped += 1
		elseif whole ~= level then
			perks[id] = whole
		end
	end
	-- the star blasters: sets of short ids (a newer build's weapons kept), the equipped id or ""
	for _, field in { "RebirthWeapons", "RebirthWeaponPasses" } do
		local set = record(data, field, report)
		for _, id in keysOf(set) do
			if not idLike(id) or set[id] ~= true then
				set[id] = nil
				report.Dropped += 1
			end
		end
	end
	if data.StarBlaster ~= nil and data.StarBlaster ~= "" and not idLike(data.StarBlaster) then
		report.Dropped += 1
		data.StarBlaster = ""
	elseif data.StarBlaster == nil then
		data.StarBlaster = ""
	end
end

-- Step 8: data.PurchaseLog[purchaseId] = { Product, At } for the granted
-- receipts (MonetizationService). Entries need a short string Product and a
-- finite At >= 0 (other fields a newer build adds stay); an entry whose id
-- isn't in Purchases any more (trimmed with it, DataService.trimPurchases)
-- or that is junk is dropped.
local function migrateStep8(data: { [string]: any }, report: Report)
	local log = record(data, "PurchaseLog", report)
	local purchases = if type(data.Purchases) == "table" then data.Purchases else {}
	for _, id in keysOf(log) do
		local entry = log[id]
		local ok = (type(id) == "string" or type(id) == "number")
			and purchases[id] ~= nil
			and type(entry) == "table"
			and idLike(entry.Product)
			and isFinite(entry.At)
			and entry.At >= 0
		if not ok then
			log[id] = nil
			report.Dropped += 1
		end
	end
end

-- Cleans one machine queue. Returns the kept items, or nil when none are left.
local function cleanQueue(queue: any, storage: { any }, report: Report): { any }?
	if queue == nil then
		return nil
	end
	if type(queue) ~= "table" then
		report.Dropped += 1
		return nil
	end
	local kept = {}
	for _, item in values(queue) do
		if not wellFormed(item) then
			report.Dropped += 1
		elseif item.K == "Drop" then
			-- a dropper's Drop is never kept (DropperConfig): an autosave may have caught one in a queue
			report.Dropped += 1
		elseif ItemData.Kinds[item.K] and (OreData.ById[item.O] or (item.K == "Relic" and ArtifactConfig.ById[item.O])) then
			-- (a dusty relic in a Restoration Table or Cleaning Station queue stays there)
			table.insert(kept, item)
		else
			-- a newer build's kind or ore: into the pen, where it waits safely
			-- (MachineService / ProcessingService drop queue items they can't read)
			table.insert(storage, item)
			report.Moved += 1
		end
	end
	return if #kept > 0 then kept else nil
end

-- The Royal Railway collection went (owner 2026-11-13): each of its artifacts a save still holds
-- leaves Artifacts.Found and pays its coins once (RETIRED_ARTIFACT_COINS); its chapter flag goes
-- and an Equipped pick of it falls back to the last completed collection. Idempotent: what paid
-- is gone. Returns the coins paid.
local function retireRailway(data: { [string]: any }): number
	local artifacts = data.Artifacts
	if type(artifacts) ~= "table" then
		return 0
	end
	local paid = 0
	local found = artifacts.Found
	if type(found) == "table" then
		for id, coins in RETIRED_ARTIFACT_COINS do
			local count = found[id]
			if count ~= nil then
				found[id] = nil
				if isFinite(count) and count >= 1 then
					paid += coins
				end
			end
		end
	end
	if type(artifacts.Chapters) == "table" then
		artifacts.Chapters[RETIRED_COLLECTION] = nil
	end
	if artifacts.Equipped == RETIRED_COLLECTION then
		artifacts.Equipped = nil
	end
	if paid > 0 then
		data.Coins = (if isFinite(data.Coins) then data.Coins else 0) + paid
	end
	return paid
end

function Migrations.run(data: { [string]: any }, now: number?): Report
	-- read FIRST: the end of run() sets data.Version to Latest
	local loadedVersion = data.Version
	-- a save from before the 16-cell grid moves its layout once (Version 4)
	local gridShift = not (isFinite(loadedVersion) and loadedVersion >= 4)
	-- a save from before the one Furnace: the v6 steps run once (Version 6)
	local v6Step = not (isFinite(loadedVersion) and loadedVersion >= 6)
	-- a save from before the Foundry went: its ingots go to the pen once (Version 8)
	local v8Step = not (isFinite(loadedVersion) and loadedVersion >= 8)
	-- a save from before the backpack: the Gear shop's Ore Backpack becomes a pack once (Version 9)
	local v9Step = not (isFinite(loadedVersion) and loadedVersion >= 9)
	-- a save from before the golems' new rarities: their auto-delete flags go once (Version 13)
	local v13Step = not (isFinite(loadedVersion) and loadedVersion >= 13)
	-- a save from before the train went: its Direct Unload level and Express Rails perk are paid back once (Version 18)
	local v18Step = not (isFinite(loadedVersion) and loadedVersion >= 18)
	local report: Report = { Moved = 0, Dropped = 0 }
	local clock = math.floor(if isFinite(now) then now :: number else os.time())

	-- replaced ores take their new ids first, so nothing below drops them
	renameOres(data)
	-- the Royal Railway's artifacts become coins once (the collection went)
	retireRailway(data)

	-- MachineInventory first, so machines sent back below add to clean counts
	local inventory = data.MachineInventory
	if type(inventory) ~= "table" then
		if inventory ~= nil then
			report.Dropped += 1
		end
		inventory = {}
		data.MachineInventory = inventory
	end
	local keys = {}
	for key in inventory do
		table.insert(keys, key)
	end
	for _, key in keys do
		local count = inventory[key]
		local whole = if type(count) == "number" then math.floor(count) else nil
		if type(key) ~= "string" or whole == nil or whole ~= whole or whole < 1 then
			inventory[key] = nil
			report.Dropped += 1
		elseif whole > MAX_INVENTORY then
			-- capped, never dropped: the cap is a DataStore guard, not a penalty
			inventory[key] = MAX_INVENTORY
		elseif whole ~= count then
			inventory[key] = whole
		end
	end

	-- Storage: drop anything that isn't an item table
	local storage = data.Storage
	if type(storage) ~= "table" then
		if storage ~= nil then
			report.Dropped += 1
		end
		storage = {}
		data.Storage = storage
	else
		local kept = {}
		for _, item in values(storage) do
			-- (a dropper's Drop is never kept: DropperConfig)
			if type(item) == "table" and item.K ~= "Drop" then
				table.insert(kept, item)
			else
				report.Dropped += 1
			end
		end
		refill(storage, kept)
	end

	-- the ores taken out of the pen and not put back yet (PenService): a whole number 0..1000
	local penTaken = data.PenTaken
	data.PenTaken = if isFinite(penTaken) and penTaken > 0 then math.min(math.floor(penTaken), 1000) else 0

	-- PlacedMachines
	local placed = data.PlacedMachines
	if type(placed) ~= "table" then
		if placed ~= nil then
			report.Dropped += 1
		end
		placed = {}
		data.PlacedMachines = placed
	end
	local kept = {}
	for _, entry in values(placed) do
		if type(entry) ~= "table" or type(entry.Id) ~= "string" then
			report.Dropped += 1
			continue
		end
		entry.In = cleanQueue(entry.In, storage, report)
		entry.Out = cleanQueue(entry.Out, storage, report)
		-- the machine's own setting (Sorter threshold): a whole number or nothing
		-- (readers clamp to the rarities they know; a newer build may have more)
		if entry.C ~= nil then
			entry.C = if isFinite(entry.C) then math.clamp(math.floor(entry.C), 1, MAX_LEVEL_KEPT) else nil
		end
		-- the level (platforms): a whole number >= 1 or nothing (the ground);
		-- 0 and junk become nothing, a newer build's higher level is kept
		-- (Placement.sanitize sends an entry on a level this server doesn't
		-- know back to the inventory when the plot spawns)
		if entry.L ~= nil then
			local level = entry.L
			entry.L = if isFinite(level) and level == math.floor(level) and level >= 1 then math.min(level, MAX_LEVEL_KEPT) else nil
		end
		if isFinite(entry.X) and isFinite(entry.Z) then
			entry.X = math.floor(entry.X)
			entry.Z = math.floor(entry.Z)
			if gridShift then
				entry.X += V4_SHIFT_X
				entry.Z += V4_SHIFT_Z
			end
			entry.R = if isFinite(entry.R) then math.floor(entry.R) % 4 else 0
			table.insert(kept, entry)
		else
			-- nowhere to put it: its contents go to Storage, the machine to the inventory
			for _, queue in { entry.In, entry.Out } do
				if queue then
					for _, item in queue do
						table.insert(storage, item)
						report.Moved += 1
					end
				end
			end
			local info = MachineData.ById[entry.Id]
			if info then
				local have = inventory[entry.Id] or 0
				if have < MAX_INVENTORY then
					inventory[entry.Id] = have + 1
				else
					-- that type is at the cap: refunded, never lost
					data.Coins = (if isFinite(data.Coins) then data.Coins else 0) + info.Price
				end
				report.Moved += 1
			else
				warn(`[Migrations] dropped unknown machine {entry.Id} without a position`)
				report.Dropped += 1
			end
		end
	end
	refill(placed, kept)

	-- v3: retired machines leave (items to the pen, coins back)
	local retired = MachineData.Retired
	local stillPlaced = {}
	for _, entry in placed do
		if retired[entry.Id] then
			for _, queue in { entry.In, entry.Out } do
				if queue then
					for _, item in queue do
						table.insert(storage, item)
						report.Moved += 1
					end
				end
			end
			data.Coins = (if isFinite(data.Coins) then data.Coins else 0) + MachineData.ById[entry.Id].Price
			report.Moved += 1
		else
			table.insert(stillPlaced, entry)
		end
	end
	refill(placed, stillPlaced)
	for id in retired do
		local count = inventory[id]
		if count then
			data.Coins = (if isFinite(data.Coins) then data.Coins else 0) + MachineData.ById[id].Price * count
			inventory[id] = nil
			report.Moved += 1
		end
	end

	-- v6 (once): the coins of the retired furnaces' Speed levels come back (the
	-- cleanup below drops those records with the machines)
	local upgradeRecords = data.MachineUpgrades
	if v6Step and type(upgradeRecords) == "table" then
		local tiers = MachineData.ById.ClayFurnace.Tiers :: { MachineData.Tier }
		for _, step in tiers do
			local record = upgradeRecords[step.Look]
			local level = if type(record) == "table" then record.Speed else nil
			local prices = MachineData.upgradePrices(step.Look, "Speed")
			if isFinite(level) and prices then
				local paid = 0
				for i = 1, math.clamp(math.floor(level), 0, #prices) do
					paid += prices[i]
				end
				if paid > 0 then
					data.Coins = (if isFinite(data.Coins) then data.Coins else 0) + paid
					report.Moved += 1
				end
			end
		end
	end
	-- v6 (once): the Furnace takes crushed ore only: what else waits in its queue goes to the pen
	if v6Step then
		for _, entry in placed do
			if entry.Id == "ClayFurnace" and type(entry.In) == "table" then
				local smeltable = {}
				for _, item in entry.In do
					if type(item) == "table" and item.K == "Crushed" then
						table.insert(smeltable, item)
					else
						table.insert(storage, item)
						report.Moved += 1
					end
				end
				entry.In = if #smeltable > 0 then smeltable else nil
			end
		end
	end
	-- v6 (once): the Furnace takes crushed ore only: a Crusher, unless the save has one (a
	-- save whose starter kit wasn't given yet gets the kit's Crusher with it)
	if v6Step and data.StarterKitGiven == true then
		local has = isFinite(inventory.Crusher) and inventory.Crusher >= 1
		for _, entry in placed do
			if entry.Id == "Crusher" then
				has = true
				break
			end
		end
		if not has then
			inventory.Crusher = 1
			report.Moved += 1
		end
	end

	-- crystal shards: a whole number >= 0
	data.Shards = if isFinite(data.Shards) and data.Shards > 0 then math.floor(data.Shards) else 0
	-- shard rolls of crushed piles (ProcessingService): a whole number >= 0
	local rolls = data.ShardRolls
	data.ShardRolls = if isFinite(rolls) and rolls > 0 then math.floor(math.min(rolls, 100000)) else 0

	-- v3: blasters instead of pickaxes
	data.Pickaxe = nil
	data.OwnedPickaxes = nil
	-- a level above this server's top and an ore it doesn't know stay (a newer
	-- build's; BlasterData.get and BlasterData.skin clamp / fall back for the readers)
	local level = data.BlasterLevel
	data.BlasterLevel = if isFinite(level) then math.clamp(math.floor(level), 1, MAX_LEVEL_KEPT) else 1
	if data.BlasterOre ~= "" and not idLike(data.BlasterOre) then
		data.BlasterOre = ""
	end

	-- v3 / v7: at least 5 podium strings (4 before Version 7), each a cleaned ore or "".
	-- A key this server can't read (a newer build's ore or grade) stays as it is:
	-- PodiumService shows that slot empty, and the newer server reads it again. Slots
	-- past the 5th (a newer build's) stay as they are when "" or key-shaped.
	local podiums = data.Podiums
	local slots = {}
	local lastPodium = PODIUM_SLOTS
	if type(podiums) == "table" then
		for i = PODIUM_SLOTS + 1, MAX_PODIUM_SLOTS_KEPT do
			if podiums[i] == "" or keyLike(podiums[i]) then
				lastPodium = i
			end
		end
	end
	for i = 1, PODIUM_SLOTS do
		local key = if type(podiums) == "table" then podiums[i] else nil
		local desc = if type(key) == "string" and key ~= "" then ItemData.parseKey(key) else nil
		if desc and desc.K == "Clean" then
			slots[i] = ItemData.storageKey(desc)
		elseif desc then
			table.insert(storage, desc)
			report.Moved += 1
			slots[i] = ""
		elseif keyLike(key) then
			slots[i] = key
		else
			if key ~= nil and key ~= "" then
				report.Dropped += 1
			end
			slots[i] = ""
		end
	end
	for i = PODIUM_SLOTS + 1, MAX_PODIUM_SLOTS_KEPT do
		local key = if type(podiums) == "table" then podiums[i] else nil
		if i <= lastPodium and (key == "" or keyLike(key)) then
			slots[i] = key
		else
			if key ~= nil and key ~= "" then
				report.Dropped += 1
			end
			if i <= lastPodium then
				slots[i] = ""
			end
		end
	end
	data.Podiums = slots

	-- v3: money and time are finite and not negative
	for _, field in { "Coins", "TotalEarned", "LastSeen" } do
		local v = data[field]
		if not isFinite(v) or v < 0 then
			data[field] = 0
		end
	end
	-- Night Shift's crate: a table, a finite time, a true / false
	local night = data.NightShift
	if type(night) ~= "table" then
		night = {}
		data.NightShift = night
	end
	if not isFinite(night.CrateAt) or night.CrateAt < 0 then
		night.CrateAt = 0
	end
	night.Ready = night.Ready == true
	-- Robux-bought coins not spent yet: finite, 0..Coins
	if not isFinite(data.PaidCoins) or data.PaidCoins < 0 then
		data.PaidCoins = 0
	elseif data.PaidCoins > data.Coins then
		data.PaidCoins = data.Coins
	end
	-- daily / weekly quests and the 7-day login streak: the record shapes and the streak
	-- numbers (QuestService rerolls broken quest lists on load, QuestLogic.refresh)
	if type(data.Quests) ~= "table" then
		data.Quests = { Day = 0, Daily = {}, Week = 0, Weekly = {} }
	end
	local streak = data.Streak
	if
		type(streak) ~= "table"
		or not isFinite(streak.Last)
		or not isFinite(streak.Day)
		or streak.Day ~= math.floor(streak.Day)
		or streak.Day < 0
		or streak.Day > 7
	then
		data.Streak = { Day = 0, Last = 0 }
	end
	-- the player LEVEL record (LevelConfig): a whole level 1..MaxLevel, XP 0..need, known
	-- counters only in Seen (fractions stay: play time pays 1/30 XP a second)
	LevelConfig.sanitize(data)
	-- the Starter Pack record (StarterPackService): when it was bought, how many times
	local starter = data.StarterPack
	if type(starter) ~= "table" then
		data.StarterPack = { BoughtAt = 0, Count = 0 }
	else
		if not isFinite(starter.BoughtAt) or starter.BoughtAt < 0 then
			starter.BoughtAt = 0
		end
		if not isFinite(starter.Count) or starter.Count < 0 then
			starter.Count = 0
		else
			starter.Count = math.floor(starter.Count)
		end
	end

	-- Version 18: no train (owner 2026-11-17). Its cargo goes into the pen and its levels are paid
	-- back in coins; then the record goes (only a save from before still has one: any load)
	local train = data.Train
	if train ~= nil then
		if type(train) == "table" then
			for _, field in { "Cargo", "TripCargo" } do
				local list = train[field]
				if type(list) == "table" then
					for _, item in values(list) do
						if wellFormed(item) then
							table.insert(storage, item)
							report.Moved += 1
						else
							report.Dropped += 1
						end
					end
				end
			end
			local function paid(level: any, prices: { number }): number
				local sum = 0
				for i = 1, math.min(wholeIn(level, 0, MAX_LEVEL_KEPT) or 0, #prices) do
					sum += prices[i]
				end
				return sum
			end
			local refund = paid(train.CapacityLevel, OLD_TRAIN_CAPACITY_PRICES) + paid(train.SpeedLevel, OLD_TRAIN_SPEED_PRICES)
			if refund > 0 then
				data.Coins = (if isFinite(data.Coins) then data.Coins else 0) + refund
			end
		else
			report.Dropped += 1
		end
		data.Train = nil
		-- (the trips' counter goes with it: no quest, badge or level reads it now)
		if type(data.Stats) == "table" then
			data.Stats.TrainTrips = nil
		end
	end

	-- step 3: machine upgrades, whole levels in range (unknown ones kept for newer servers)
	local machineUpgrades = data.MachineUpgrades
	if type(machineUpgrades) ~= "table" then
		if machineUpgrades ~= nil then
			report.Dropped += 1
		end
		machineUpgrades = {}
		data.MachineUpgrades = machineUpgrades
	end
	local upgradeIds = {}
	for id in machineUpgrades do
		table.insert(upgradeIds, id)
	end
	for _, id in upgradeIds do
		local record = machineUpgrades[id]
		if type(id) ~= "string" or MachineData.Retired[id] or type(record) ~= "table" then
			machineUpgrades[id] = nil
			report.Dropped += 1
			continue
		end
		local kinds = {}
		for kind in record do
			table.insert(kinds, kind)
		end
		for _, kind in kinds do
			local upgradeLevel = record[kind]
			if type(kind) ~= "string" or not isFinite(upgradeLevel) then
				record[kind] = nil
				report.Dropped += 1
				continue
			end
			local whole = math.clamp(math.floor(upgradeLevel), 0, MAX_LEVEL_KEPT)
			if whole ~= upgradeLevel then
				record[kind] = whole
			end
		end
		if next(record) == nil then
			machineUpgrades[id] = nil
		end
	end

	-- step 3: the keep mode is a mode name (a newer build's too: MachineData
	-- treats an unknown one as Keep.Default), the keep list maps ore ids to booleans
	if not MachineData.isKeepMode(data.KeepMode) and not idLike(data.KeepMode) then
		if data.KeepMode ~= nil then
			report.Dropped += 1
		end
		data.KeepMode = MachineData.Keep.Default
	end
	local keepList = data.KeepList
	if type(keepList) ~= "table" then
		if keepList ~= nil then
			report.Dropped += 1
		end
		keepList = {}
		data.KeepList = keepList
	end
	local keepKeys = {}
	for oreId in keepList do
		table.insert(keepKeys, oreId)
	end
	for _, oreId in keepKeys do
		if not idLike(oreId) or type(keepList[oreId]) ~= "boolean" then
			keepList[oreId] = nil
			report.Dropped += 1
		end
	end

	-- v8 (once): the Foundry went (owner 2026-10-24): its ingots go to the pen
	if v8Step and data.Foundry ~= nil then
		local stock = if type(data.Foundry) == "table" then data.Foundry.Stock else nil
		if type(stock) == "table" then
			for _, item in values(stock) do
				if wellFormed(item) then
					table.insert(storage, item)
					report.Moved += 1
				else
					report.Dropped += 1
				end
			end
		end
		data.Foundry = nil
	end

	-- step 3: pen automation level (sorting billboard, Direct Unload)
	local bought = data.Upgrades
	if type(bought) ~= "table" then
		if bought ~= nil then
			report.Dropped += 1
		end
		-- (a deep copy: the template's Floors set is never shared with a save)
		bought = deepCopy(DataTemplate.Upgrades)
		data.Upgrades = bought
	end
	local automation = bought.PenAutomation
	bought.PenAutomation = if isFinite(automation) then math.clamp(math.floor(automation), 0, MAX_LEVEL_KEPT) else 0
	-- Version 18, once: the pen's level 2 was the train's Direct Unload (no train now): back to
	-- level 1 and its coins back; the Star Shop's Express Rails (shorter train trips) gives its
	-- Forge Stars back (before the perks' repair in steps 6-7 keeps it as a newer build's)
	if v18Step then
		if bought.PenAutomation >= 2 then
			bought.PenAutomation = 1
			data.Coins = (if isFinite(data.Coins) then data.Coins else 0) + OLD_DIRECT_UNLOAD_PRICE
		end
		local perks = data.StarPerks
		local rails = if type(perks) == "table" then wholeIn(perks.ExpressRails, 0, MAX_LEVEL_KEPT) else nil
		if rails then
			local stars = 0
			for i = 1, math.min(rails, #OLD_EXPRESS_RAILS_STARS) do
				stars += OLD_EXPRESS_RAILS_STARS[i]
			end
			data.Stars = (if isFinite(data.Stars) then data.Stars else 0) + stars
		end
		if type(perks) == "table" then
			perks.ExpressRails = nil
		end
		-- the tutorial lost a step with the train (Load 3 and Off it goes 4 -> Take it home 3; Clean
		-- 5 and every later step one lower: a player half way through keeps their place)
		local tutorial = data.Tutorial
		local step = if type(tutorial) == "table" then tutorial.Step else nil
		if isFinite(step) and step >= 4 then
			tutorial.Step = if step >= 5 then math.floor(step) - 1 else 3
		end
	end

	-- Version 17: the elevator floors bought, a set of short string ids (a newer build's too)
	local floors = subTable(bought, "Floors", report)
	for _, id in keysOf(floors) do
		if not idLike(id) or floors[id] ~= true then
			floors[id] = nil
			report.Dropped += 1
		end
	end
	-- the old one-time elevator paid for every floor: each floor with a price is bought (every
	-- load, no version gate: the old field goes here, so it happens once)
	if bought.Elevator ~= nil then
		if bought.Elevator == true then
			for _, floor in MineFloors.List do
				if MineFloors.priceOf(floor.Index) > 0 then
					floors[floor.Id] = true
				end
			end
		end
		bought.Elevator = nil
	end

	-- steps 6-7 (after the blaster level is clean: it opens the enchant slots); they fold
	-- an old CarryLevel into Gear.Backpack (the v9 refund below pays what it really cost)
	local foldedCarry = if isFinite(data.CarryLevel) then math.floor(data.CarryLevel) else nil
	local gearBefore = if type(data.Gear) == "table" then wholeIn(data.Gear.Backpack, 0, MAX_LEVEL_KEPT) else nil
	migrateSteps67(data, clock, report)
	migrateStep8(data, report)

	-- Version 13, once (after the repair in steps 6-7: renamed kinds have their new ids, a junk set is empty)
	if v13Step and type(data.Golems.AutoDelete) == "table" then
		for _, kind in V13_RAISED_KINDS do
			data.Golems.AutoDelete[kind] = nil
		end
	end

	-- Version 9: the backpack (after steps 6-7: they fold the old CarryLevel into Gear.Backpack)
	local items = record(data, "BackpackItems", report)
	for _, key in keysOf(items) do
		local count = items[key]
		-- a whole count of at least 1 (0, negative or a fraction under 1 is no stack)
		local floored = if keyLike(key) and isFinite(count) then math.floor(count) else nil
		local whole = if floored and floored >= 1 then math.min(floored, MAX_BACKPACK_KEPT) else nil
		if whole == nil then
			items[key] = nil
			report.Dropped += 1
		elseif whole ~= count then
			items[key] = whole
		end
	end
	-- the pen's Take credit (PenService) never exceeds what the backpack holds
	local backpackHeld = 0
	for _, n in items do
		backpackHeld += n
	end
	if isFinite(data.PenTaken) and data.PenTaken > backpackHeld then
		data.PenTaken = math.floor(backpackHeld)
	end
	local packs = record(data, "Backpacks", report)
	local ownedPacks = subTable(packs, "Owned", report)
	for _, id in keysOf(ownedPacks) do
		if not idLike(id) or ownedPacks[id] ~= true then
			ownedPacks[id] = nil
			report.Dropped += 1
		end
	end
	ownedPacks[BackpackData.StarterId] = true
	if v9Step then
		local gearRecord = data.Gear
		local gearLevel = if type(gearRecord) == "table" then wholeIn(gearRecord.Backpack, 0, MAX_LEVEL_KEPT) else nil
		if gearLevel then
			local held = OLD_BACKPACK_CAPACITY[math.min(gearLevel, #OLD_BACKPACK_CAPACITY - 1) + 1]
			local pick: BackpackData.Backpack? = nil
			for _, pack in BackpackData.List do
				if pack.Capacity >= held and (pick == nil or pack.Capacity < (pick :: BackpackData.Backpack).Capacity) then
					pick = pack
				end
			end
			if pick then
				ownedPacks[pick.Id] = true
				if pick.Capacity > BackpackData.capacity(packs.Equipped) then
					packs.Equipped = pick.Id
				end
				-- the coins paid for the old levels, less the pack's own price, come back (a level
				-- folded from the old CarryLevel this load: what those carry levels cost)
				local paid = 0
				if foldedCarry then
					for i = 1, math.clamp(foldedCarry, 0, #OLD_CARRY_PRICES) do
						paid += OLD_CARRY_PRICES[i]
					end
				end
				-- a Gear level bought before the fold wins it (max): its Gear prices count then
				if gearBefore then
					local gearPaid = 0
					for i = 1, math.min(gearBefore, #OLD_BACKPACK_PRICES) do
						gearPaid += OLD_BACKPACK_PRICES[i]
					end
					paid = math.max(paid, gearPaid)
				end
				local refund = math.max(0, paid - pick.Price)
				if refund > 0 then
					data.Coins = (if isFinite(data.Coins) then data.Coins else 0) + refund
				end
			end
		end
		if type(gearRecord) == "table" then
			gearRecord.Backpack = nil
		end
	end
	local equipped = packs.Equipped
	if not idLike(equipped) then
		if equipped ~= nil then
			report.Dropped += 1
		end
		packs.Equipped = BackpackData.StarterId
	elseif BackpackData.ById[equipped] and ownedPacks[equipped] ~= true then
		-- a known pack nobody bought: the starter (an unknown id stays: a newer build's)
		packs.Equipped = BackpackData.StarterId
		report.Dropped += 1
	end

	-- Golem Workers (Version 19): one whole record per Golem Pad owned, each placed
	-- pad naming its golem (after the machines and the inventory are clean above)
	WorkerLogic.reconcile(data)

	local version = data.Version
	if type(version) ~= "number" or version ~= version or version < Migrations.Latest then
		data.Version = Migrations.Latest
	end
	return report
end

return Migrations
