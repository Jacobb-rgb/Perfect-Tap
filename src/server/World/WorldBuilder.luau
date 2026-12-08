--[[
	Builds the whole Terra map into Workspace.Map.

	The same code runs in two places:
	  1. tools/lune/bake.luau bakes the map into build/TerraForge.rbxl, so you
	     can see and edit it in Studio.
	  2. WorldService at runtime, if Workspace has no Map (e.g. an empty place
	     synced with Rojo) or the baked map is from an older builder version.

	To keep a hand-edited map, give Workspace.Map the attribute KeepMap = true.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")

local Rng = require(Shared.Util.Rng)
local WorldLayout = require(Shared.Config.WorldLayout)
local Land = require(script.Parent.Land)
local Town = require(script.Parent.Town)
local PlotBuilder = require(script.Parent.PlotBuilder)
local TrainDisplay = require(script.Parent.TrainDisplay)
local PlotCave = require(script.Parent.PlotCave)
local Meadow = require(script.Parent.Lobby.Flora.Meadow)
local Wilds = require(script.Parent.Lobby.Flora.Wilds)
local Stream = require(script.Parent.Lobby.Flora.Stream)
local Ambience = require(script.Parent.Lobby.Ambience)
local Life = require(script.Parent.Lobby.Plaza.Life)
local StreetLamps = require(script.Parent.Lobby.Plaza.StreetLamps)

local MineFloors = require(Shared.Config.MineFloors)
local Mine = script.Parent.Mine

local WorldBuilder = {}

WorldBuilder.Version = 87 -- 87: the DROPPERS house, its half-round apron, its two street lamps and its keeper's spot gone with the droppers (owner 2026-11-29: the Auto Miner and the Golem Workers replace the droppers and smelters; the space is free for the phones' budget); 86: the game's round blasters in place of the Kenney long rifles (owner 2026-11-21, his Studio shot of the Blaster Vault: "ať drží blastery a ne pistole ... a nad tím trezorem taky"): the giant stone kings raise LV 9's Royal Aurum Sunlance (the Vault's two, THE GREAT FORGE's two, the Ember King), the hologram over the Vault's roof is LV 10's Heartstone Heartlance, two LV 9s lie back to back over its front gable's medallion, one LV 10 stands on its back on its counter and an LV 9 and an LV 10 hang on its rack (Vault/Kit.minigun); 85: the passage from the Ember Caves back to the quarry walled (owner 2026-11-17: "on the way back you still see out: just put a wall there with a way through to the next location, and take the red off, it looks better without it"): a stone wall right behind the quarry model's mine door with the model's own door in it, a stone frame round that door, a ceiling from the DEPTHS lintel to the wall, sides, a cap behind the lintel and a roof over the tunnel (Floor1Quarry.Passage; the model is drawn from the front only and was see-through from the tunnel), and the Ember Caves' red curtain no longer drawn (only its lighting portal stays), a sand sill with ramps over the model's jagged back edge at the caves' wall (it showed with the curtain gone); 84: round 2 of the review fixes (2026-11-18): no underlay over the Heartstone Core's void (MineFloors.VoidFloors), the quarry's town-side face out into the corner hills and up to the ramp's edge, the track mound over the newest set's rails (Top 1.3), the town-side belt trees a head taller (Kit.RoadMinHeight); 83: the integrator's review fixes (2026-11-17): the newest quarry closes its back corners and the town's face (Floor1Quarry BackFill, TownFace, TownEdge) and covers the old track bed, every diorama floor gets an underlay (no void under its tiles), the plot-side belt trees stand tall again (MeshNature minHeight, Kit.LeanReach), the mesh elevator tower gets an invisible collider; 82: two more rocks in every VIP cave's middle (owner 2026-11-17 night: "two more ores in the middle, from location 4"): the Sunken Palace's own Royal Shard and Geode (floor 4's ores, health and blaster level; BaseLayout.VipCave.FloorRocks), and every cave rock's markers carry the rare ores of floors 5 and 6 ("a really small chance": RareFloors / RareChance 0.5 % per ore, MiningService.rareOres); 81: the VIP caves wider and deeper (owner 2026-11-17 evening: "widen the VIP cave a bit, it's terribly narrow in there; and put the new ore in there"): a room 40 x 18 x 12 behind a door 10 wide and 8.6 high, running back past the island's edge (PlotCave.openEdge: a window in Land's boundary wall behind each, the coastal rocks inside lowered under its floor), the mound 54 wide over the coast, its 5 rock spots round an open middle, each with the owner's Meshy rock model (the Deep Hollow's geodes, Azure Shards and Golden Rock: marker RockFloor / RockKind, MiningService builds them with RockBuilder); 80: the quarry from the owner's whole model (his upload of 2026-11-17, Scene 79309516213795: Floor_QuarryCHD_01..16, MeshCatalog.FloorsNext, MineFloors.usesNextSet; owner: "finish it and smooth it exactly like on this model"): its own cliffs with grass tops all round, no mossy cliff walls of ours, no old studded rim, corner hills or track cover; a smooth lawn at the town's level from under its sides out to the mountains, a grassy bank on the east over the old grotto hollow's dark wall, invisible walls on its west, east and back edges (Mine/Diorama.Floors.QuarryNext, Floor1Quarry.smoothSurround); 79: the VIP cave on every plot (owner 2026-11-17: "a little cave on every plot where the train unloaded ore ... it opens only with the pass", "in the rainbow mountain style with waterfalls round it"): behind the middle of each yard's back wall a mound of rainbow voxel columns with grass tops like the mountains round the island, a waterfall down either wing into a pool, GLIMMER GROTTO over the door, a dark room inside with cyan crystals and the grotto's cave light (World/PlotCave, BaseLayout.VipCave); its door a glowing curtain in the back wall between two tall posts (PlotBuilder's VipDoor, solid on the server: AccessController opens it for the plot's owner with the Forgemaster's Pass); its 5 Glimmer Grotto rock spots carry their plot (after every other spot: the others' SpawnIndex stays), they grow only while that owner has the pass (AccessService, MiningService's gates); 78: the VIP mine at the quarry gone (owner 2026-11-17: "remove the VIP mine"; his new VIP cave comes to every plot): the quarry's east wall runs on over the old door (a sandy bay in front), its mega crystal shards and the slot's and grotto tunnel's mossy linings go; Land's grotto loses its crystals, door and sign (the room and tunnel stay a closed, empty hollow, the mountains as they were) and the Grotto zone grows no rocks; 77: the quarry's train band closed (owner 2026-11-17: "remove all departures, rails and holes in the wall"): its side walls' mossy rock, body, slab and grass top run on over the band, the band's mossy linings go, a sandy bay stays where the track ran (Diorama.Floors.Quarry.Openings, Floor1Quarry.OpeningLinings), and the old line modelled into the diorama's floor lies under a low sand mound west of the still train's platform (Floor1Quarry.TrackCover); 76: feat/train-removal (Návrhy strojů, its own 74 on main 73) merged: [no railway (owner 2026-11-17: "remove the train tracks completely ... the train should basically become just a static decorative object sitting on a platform"): the quarry line, its wall portals, the Mine Station, the coastal lines with their south portals and buffer stops and the yards' train stops are gone; the red locomotive with two loaded wagons stands still on a flagstone platform where the Mine Station stood (World/TrainDisplay), and the Mine Lifts went before (owner 2026-11-14)]; 75: the quarry's mossy walls hold you where they show (owner 2026-11-17: "the walls are still invisible": the rock was looks only, its slab 4.8 behind it, and off a high terrace a player fell into the wall): an invisible body from the rock's front on every mesh-faced wall piece and both corner hills (Mine/Diorama.MeshBodyIn, Floor1Quarry.CornerHills), the walk boxes ending within 5 studs of a body run on to it (Diorama.ledges), the mossy chunks stop the camera only (solid and queryable in WorldService's camera-only collision group); and the quarry's back wall moved in to stand in front of the Ember Caves' south wall (Meshy chat's review: it, the side walls' back ends and the corner hills stood up to 6 studs inside the caves by their way out; Diorama look.WallLimits, Diorama.lines); 74: fx/pro-polish (the owner's Meshy models on art/meshy-models and the quality pass) merged onto main 73, its own steps numbered 73..79 there: [79: the quarry's back wall (owner 2026-11-16: "the gap's still there: board it up, an earth hill round it"): mossy cliff as tall as the sides with their grass top, both back corners closed, open only for the DEPTHS portal's block; the rim behind it dark and smooth; an earth hill (mossy cliff, grass top) in each back corner in front of the massif's waterfalls, which read as a gap (Floor1Quarry.CornerHills); 78: the mossy cliff chunks of the walls, the VIP slot and the openings' linings looks only again (owner 2026-11-16: "as if the wall were there but invisible": their collision boxes stood where the ragged rock is not); the slabs and the rim behind them stop the camera; 77: the quarry's train band openings, its tunnel portals' surrounds and the grotto tunnel to the VIP door lined with the owner's mossy cliff, the old slate behind them dark and smooth (owner 2026-11-16: "no wall there, you can see behind the 3D object"; Floor1Quarry.OpeningLinings, the VIP slot's lining in front of the cut terraces' ends, Railway.DioramaStone); 76: the dioramas' room walls stop the player's camera (owner 2026-11-16, his quarry shots: "no wall there, you can see behind the 3D object"): the mossy cliff chunks of the walls and of the VIP door's slot solid and queryable, the slabs, lintels and ceilings queryable (Mine/Diorama.CameraStops); 75: the mine floors 3-6's diorama lights lower (owner 2026-11-15 evening, his Studio test: "from Location 3 to the last, slightly reduce the brightness"; Mine/Diorama.Floors: 1.8 -> 1.4, 1.6 -> 1.5, 2.4 -> 2.0, 2.4 -> 1.7, with LightingConfig's exposure step); 74: no lake meshes (owner 2026-11-15): every pond keeps its part look (water, lily pads, koi, reeds), and the podium pedestal mesh casts no shadow (perf); 73: the owner's own 3D models (Meshy, 2026-11-13; MeshKit, docs/plans/MESHY_MODELS_PLAN.md), once his upload is in the repo: the six mine floors are his dioramas (Mine/Diorama: tiles, ground boxes, spawns), the elevator towers, the trees, ponds and mossy rocks of the town (MeshNature) and the plot floors (no upload: the map as 72)]; 73: the premium eggs' glow streams flow as one stream (wider, closer joints: the egg opening polish, owner 2026-11-15), so the SKY EGG on its Sky Haven podium (GolemBuilder.themedEgg) changes; 72: the airship right of the event board, out of its sight lines from the spawn, the plaza and every plot (owner 2026-11-12 "Ano, posunout"); 71: the event board higher, its leg kinked 30 degrees forward at the board's lower edge and the whole board leaning with it toward the town, the airship up over it (owner 2026-11-11); 70: the big iron billboard planted in the mountains, ~390 studs from the spawn (owner 2026-11-07 and 2026-11-10, Lobby/Plaza/EventBoard); 69: the Vault's display crates in the void look (owner 2026-11-06: his futuristic crates, Builders/CaseBuilder), they and their rims in the colour of the blaster inside; 68: the name back to TERRA FORGE (owner 2026-11-06): the dragon's sign, THE GREAT FORGE board and FORGEKEEPERS' GUILD as before 67; 67: the game renamed DEEP TERRA for a while (owner 2026-10-30); 66: the golden statue shaded one more step (GoldenStatue.shade follows the town's exposure, 0.12 -> 0.27: owner 2026-10-28 "a bit more brightness, not on the statue"); 65: the BACKPACKS shop's display plates build nearer the player (DisplayRange roof 36, porch 30, golem and inside 28: the phones' budget spots stay clear) and the golem by its porch drops an unused attribute; 64: the BACKPACKS shop (owner 2026-10-24) in place of the ROCK SCANNER in front of the Blaster Vault (the scanner removed, owner: the Ore Codex opens from the side menu), its display packs and decor built by the clients, three trees round it and a golem with a pack by its porch, and Plaza Life's miners are mining golems (owner 2026-10-25); 63: the golden statue's colors one step deeper (GoldenStatue.shade, from the Surface preset's exposure) so it looks as it did while the town gets a tiny bit brighter (owner 2026-10-28); 62: the PointLights of mine floors 3, 5 and 6 at 60 % (owner 2026-10-27: "you can barely see anything"; MineKit.LightScale, with the softer bloom and lower cave exposure in LightingConfig); 61: the golden dragon toned down (owner's Studio test 2026-10-25: "terribly overexposed"): no lights or sparkles on it, a deeper gold, the big neon wing panels and the mohawk and tail flames plain hot orange, gentler flames; 60: the whole yard is the Ore Pen's slate tile floor (owner 2026-10-25: "no green at all"): the yard's lawn pad becomes one tile pad with painted seams, its gravel paths and the Cleaning Station's separate pad go; 59: THE GOLDEN DRAGON in place of the plaza's fire crystal (owner 2026-10-25): the Flamewing golem cast in gold with burning wings, its arms raised, two gold poles holding the TERRA FORGE marquee sign (TERRA | crossed hammers | FORGE, readable from both sides) over its head, on an octagonal pedestal with gold pilasters inside the kept mechanical ring; the Star Forge prompt at the pedestal's front; 58: no Foundry in the yards (owner 2026-10-24: blasters come from the Vault only): its placeholder building, its gravel apron and walk and the FOUNDRY chute go, the lawn stays; where it stood the yard's own Cleaning Station stands on a slate pad (the Ore Pen's floor; the station itself is built for the plot's owner at runtime, owner 2026-10-25); 57: the road fences in the street lamps' style (owner): dark metal posts and rails with an orange neon strip and glowing end caps, along every road behind the lamps (the plot roads' town side behind the tree belt), in place of the timber fences, their lanterns and the belt's timber runs (merged onto main 56); 56: a 5th podium on every plot (owner 2026-10-24: three free, two for Robux); 55: the five blocky shopkeepers (Outfitter, Forgemaster Ulda, Tobin, the Enchanter, the Blastsmith) give way to keeper spots (ShopkeeperConfig.mark: tagged Attachments, no parts) where a big golem stands client-side, a different one per shop (the DROPPERS shop's counter too), with emotes; none in the EGGS temple (owner 2026-10-24; renumber the pending podiums / no-Foundry / backpacks after it); 54: the town lawn back to full density (owner: quality over limits); 53: the DROPPERS shop (owner 2026-10-23: a walk-in town-style shop, stone and timber, DROPPERS sign, a little gold dropper on the gable; inside the droppers on display along the walls and the DropperCounter in the middle, it opens the Tech shop) north-east of the plaza with its entrance to the fire crystal (where the FOSSIL DIG stood; the dig moved by the Tech shop), a half-round neon apron out to the plaza rim with two street lamps; the showroom inside (the real droppers, the DARK MATTER DROPPER behind the counter, the Dropper Master) is built by the clients near the camera (DropperShopBuilder); 52: SKY HAVEN's parkour stones are little floating islets (grass, dirt, a hanging rock tip, a touch on top) and its spire has moss on the ledges, vines, mossy outcrops, bushes and a crystal crown, and 12 vines with glowing buds hang from under the island (owner); 51: the SKY EGG podium on Sky Haven carries the EggPodium tag (the Open prompt and the odds board); 50: the EGGS temple (owner 2026-10-22: wider and bigger, the eggs further apart, CapsuleStall 25 x 18 at (-44.5, 20.3) facing east: thick curved navy walls with emblems, windows and banners, crystal shard clusters, a plinth and staircase, glowing floor rings and rays, the giant crowned egg); 49: six more floating islands round the map (crystal, blossom, windmill, lava, twin islets, jungle) and SKY HAVEN (a parkour spire off the south-east coast up to a village island with the premium SKY EGG on its podium and a lit path to it), reached through a gate in the island's invisible south wall (WorldLayout.SouthGate: a walled corridor onto the plank bridge, an outer wall along the rim's sea edge); 48: the sea bay behind the Vault filled with island (owner): one straight south coast, the lawn behind the Vault with a koi pond, voxel trees, flower beds and a butterfly (Meadow.SouthLawn); 47: the EGGS rotunda replaces the CAPSULES stall (owner's concept: round gold pillars, EGGS sign with crowns, a giant crowned egg with orbit rings and a beam on the roof, the three eggs on podiums); 46: the HALL OF FAME gets a fifth board, LEVEL (owner 2026-10-21: player levels; boards 3.78 wide in the same hall); 45: bigger plots (owner): a 16x16 build grid in place of 12x12, the plots and their yards 16 studs further out, the plot columns 64 studs longer to the south, the island wider and longer to match, the south band (MINE hill, stream and pond, portals, hamlet lane) moved south with them; 44: the wilds (owner, nature chat): groups of pebbles, mossy rocks, tall grass, flowers, berry and blossom bushes, ferns, stumps, logs and mushrooms on the free lawns and the mountains' green tops, and five secrets (a lost miner's camp, a buried chest, a fairy ring, a fossil, a Kaldrum rune stone) (merged onto main 43); 43: every road and path a dark neon walkway like the forge paths (owner), the owner's street lamp picture built along every road (Tall on the plot and rim roads, Medium on the forge paths, spurs and the lane to the next area, Small on the scanner path and the MINE lane; every other one lit) in place of the road lanterns, belt posts and west street posts, gaps in the town belt round them, the road fences behind them (merged onto main 42); 42: the THE FORGE board on the mountain works removed (another game's title, owner); 41: THE GREAT FORGE is an open passage under its roof, board and banners (owner), the bridge garden runs under it to the quarry: a pond with a bridge, a stone path with bamboo, lanterns and two little ponds; stone pillars and wide even side roofs, crystals, jungle trees, fences along the forge roads, two stone kings at the steps (merged onto main 40); 40: the giant HALL OF FAME (four tall boards side by side, the champions' pedestals; moved 5 studs forward and turned to the plaza); 39: the Stormglass Rift trimmed to 11 PointLights (phones; neon carries the rest); 38: the Stormglass Rift (floor 5, gate 8) under the Sunken Palace, the Heartstone Core now floor 6; 37: the plot pieces in the machines' style A "Soft" (owner: ano; SoftKit): soft walls and round posts, the Ore Pen, the podiums and the train stop (the Foundry building and its chute receiver are built at server start); 36: the gallery guns on display lean to their ore color (no near-black Ore Glow bodies in the dark hall); 35: the blaster gallery's guns in the Kenney shapes (owner: ano) and the Vault cases of LV 4/6/7 follow rarity (Emberite, Sapphire, Amethyst); 34: the mine floors merged with main v33 (lobby night work, loading screen); 31: merged with main v27 (perf pass 1); 30: merged with main v26 (BeamIgnore tags) and the mine floors' solid decorations tagged BeamIgnore too; 29: merged with steps 6-7; 28 (mine): mine ambience spots (tagged Attachments on parts the five mine floors already have: no new parts); 27: mine floors 1-3 trimmed to ~3,450 parts together (phones at the quarry rim); 26: mine floors 4-5 trimmed under 2,400 parts each; 25: the five mine floor areas replace the quarry pit and the caves (MineFloors.Placement); main 33: the timber sheds in the town belts removed (owner); 32: main's perf pass 1 merged into the review branch (main's 27: perf pass 1 (plots: opaque holo-rings, no shadows from small trim, brick courses on the side walls; SHOP/UPGRADES share their bay pieces behind the walls; SPIN & WIN without hidden neon; the west-sea ships lie still); 26: the Blaster Vault's interior decorations carry the BeamIgnore tag (the mining beam's line of sight)); 31: main's steps 6-7 map merged into the review branch (main's 25: steps 6-7: the SPIN & WIN disc shows the daily wheel's 8 real prizes clockwise (WheelConfig.Segments), its crown on the frame, and an artifact museum in every plot's yard (ArtifactService, MuseumBuilder)); 30: lobby ambience spots (tagged Attachments on the waterfalls, the ponds, the stream, the forge and the spawn: no new parts); 29: the meadow ponds come back (a finer search, a small size where the drawn one finds no room, kept off the stream's pond and behind the forge); 28: phone trims (fewer grass tufts, lighter flower beds, 2-part fence lanterns, 4-part plaza lanterns); 27: the meadow keeps off the ore outcrops (no pond over an ore rock); 26: the horizon fleet lies still (no Spin bob: phone performance); 25: plaza life (miners, hanging lanterns and props at the stall fronts), the stream with its humped bridge and the waterfall off the south rim (the rim notch) (+ the concept pass: lanterns on the fences, bushes and rocks on the lawns, autumn jungle crowns, no spire shadows); 24: the Blaster Vault's crystals opaque with glowing tips (phones: 102 fewer see-through parts); 23: the 36 ores of the owner's ore picture (new looks in the rocks and on display); 22: the blaster gallery in THE GREAT FORGE's hall (LV 1-10 + LV 11 coming soon); 21: the Blaster Vault's display cases in the shop's case looks (BlasterData.Vault.Ores); 20: the town houses removed (owner), ponds and jungle trees on the lawns and the mountains; 19: the meadow (grass tufts, grass patches, flower beds, fences along the roads) and the paved main roads with kerbs and glowing studs; 18: the near west sea without its deep-water bands (no dark rectangle next to the horizon sea); 17: the horizon around the map (outer sea, Kenney kit isles and ships, ocean liner, more planets, constellations); 16: the owner's Candy mountains (Spectrum colours on the massif and the Land range, the voxel spire skyline); 15: the Blaster Vault at the end of the south road (giant statues, jungle trees), the MINE moved to the south-west corner, the MAP/WORKS/garden cottage hamlet in the south-east corner with its dirt lane, autumn trees off the MINE hill; 14: metal plot floors (slate band, light metal plate with tile seams, glowing strips); 13: lobby review merged with the railway; 12: lobby fix round 3 (THE GREAT FORGE board in front of the gable, glowing furnace hall, blue-grey slate plaza with thin neon tubes, planters and benches, a free-standing giant wheel, CAPSULES in the spawn view with a rounded glass pod, compact Hall of Fame by the forge porch, big open FOSSIL DIG, armored SHOP/UPGRADES, Tobin restyled, violet planet clear of the cliff, higher softer clouds, continuous town belts, plot hedges); 11: lobby fix round 2 (wider hero framing, koi pond + humped bridge, giant wheel with readable stairs, dark wet slate plaza, blue Tech neon, CAPSULES front-left with a wide glass jar, opaque two-tone clouds, taller Great Forge, FOSSIL DIG turned to the hero, west street); 10: lobby fix round 1 (wheel behind SHOP, front koi pond + humped bridge, town belts, slate plaza, restyled stalls, smaller planets); 9: wide SHOP/UPGRADES/SPIN & WIN, town re-sited, stall aprons; 8: visual upgrade (concept v2 stalls, plaza, planets, brick plot walls, town); 7: rocks keep off the train station, track and lifts; 6: lobby polish (plot lawns, massif, falls, clouds, signs); 4: base yards / 9: railway (quarry line, Mine Station, tunnel portals, coastal lines, Mine Lifts); 8: visual upgrade (concept v2 stalls, plaza, planets, brick plot walls, town); 7: rocks keep off the train station, track and lifts; 6: lobby polish (plot lawns, massif, falls, clouds, signs); 4: base yards

export type NodeSpawn = {
	Position: Vector3,
	Zone: string,
	Floor: number?,
	Deep: boolean?,
	Kind: string?,
	PlotId: number?,
	RockFloor: string?,
	RockKind: string?,
	RareFloors: string?,
	RareChance: number?,
}

-- The mine floor areas in floor order (src/server/World/Mine, contract in MineKit's header).
type FloorModule = { build: (Instance, CFrame, { Cutaway: boolean? }?) -> Model }
local FLOORS: { FloorModule } = {
	require(Mine.Floor1Quarry) :: any,
	require(Mine.Floor2Ember) :: any,
	require(Mine.Floor3Lagoon) :: any,
	require(Mine.Floor4Palace) :: any,
	require(Mine.Floor5Storm) :: any,
	require(Mine.Floor6Core) :: any,
}

-- Builds the mine floors into map.MineFloors and returns their rock spawns (the floors'
-- RockSpawns and GiantSpawn markers become NodeSpawns; the markers themselves are removed).
function WorldBuilder.buildMine(map: Instance): { NodeSpawn }
	local folder = Instance.new("Folder")
	folder.Name = "MineFloors"
	folder.Parent = map
	local spawns: { NodeSpawn } = {}
	for index, Floor in FLOORS do
		local floor = MineFloors.get(index)
		local model = Floor.build(folder, MineFloors.Placement[index], { Cutaway = false })
		local rockSpawns = model:FindFirstChild("RockSpawns")
		if rockSpawns then
			for _, p in rockSpawns:GetChildren() do
				if p:IsA("BasePart") then
					table.insert(
						spawns,
						{ Position = p.CFrame.Position, Zone = floor.ZoneId, Floor = index, Deep = p:GetAttribute("Deep") == true }
					)
				end
			end
			rockSpawns:Destroy()
		end
		local giant = model:FindFirstChild("GiantSpawn")
		if giant and giant:IsA("BasePart") then
			table.insert(spawns, { Position = giant.CFrame.Position, Zone = floor.ZoneId, Floor = index, Kind = "Giant" })
			giant:Destroy()
		end
	end
	return spawns
end

-- Deterministic node spots for every zone (rejection sampling with spacing).
function WorldBuilder.generateNodeSpawns(): { NodeSpawn }
	local rng = Rng.new(WorldLayout.Seed * 7 + 11)
	local spawns: { NodeSpawn } = {}
	-- the town's starter outcrops grow small Greystone rocks (mine floor 1's rocks)
	for _, spot in WorldLayout.OutcropSpots do
		table.insert(spawns, { Position = spot, Zone = "Outcrops", Floor = 1, Kind = "Small" })
	end
	for _, zone in WorldLayout.Zones do
		if zone.NodeCount > 0 then
			local placed = 0
			local tries = 0
			local margin = 9
			local minX, maxX = zone.Min.X + margin, zone.Max.X - margin
			local minZ, maxZ = zone.Min.Z + margin, zone.Max.Z - margin
			while placed < zone.NodeCount and tries < 4000 do
				tries += 1
				local p = Vector3.new(rng:range(minX, maxX), zone.FloorY, rng:range(minZ, maxZ))
				local ok = not WorldLayout.isKeepOut(p, 5) and not PlotBuilder.isInYard(p, 6)
				if ok then
					for _, other in spawns do
						if (other.Position - p).Magnitude < 12 then
							ok = false
							break
						end
					end
				end
				if ok then
					table.insert(spawns, { Position = p, Zone = zone.Id })
					placed += 1
				end
			end
		end
	end
	return spawns
end

function WorldBuilder.build(parent: Instance): Model
	local map = Instance.new("Model")
	map.Name = "Map"
	map:SetAttribute("BuilderVersion", WorldBuilder.Version)
	map:SetAttribute("Seed", WorldLayout.Seed)

	local spawns = WorldBuilder.generateNodeSpawns()
	local avoid = {}
	for _, s in spawns do
		table.insert(avoid, s.Position)
	end

	Land.build(map, Rng.new(WorldLayout.Seed + 1), avoid)
	Town.build(map, Rng.new(WorldLayout.Seed + 2))
	PlotBuilder.build(map, Rng.new(WorldLayout.Seed + 3))
	TrainDisplay.build(map) -- the train as a still decoration in the quarry (owner 2026-11-17)
	for _, s in WorldBuilder.buildMine(map) do
		table.insert(spawns, s)
	end
	-- the VIP cave behind every yard (owner 2026-11-17): its rock spots carry their plot, after
	-- every other spot (their SpawnIndex, the rocks' seeds, stay as they were)
	for _, s in PlotCave.buildAll(map, Rng.new(WorldLayout.Seed + 31)) do
		table.insert(spawns, {
			Position = s.Position,
			Zone = s.Zone,
			PlotId = s.PlotId,
			RockFloor = s.RockFloor,
			RockKind = s.RockKind,
			Floor = s.Floor,
			Kind = s.Kind,
			RareFloors = s.RareFloors,
			RareChance = s.RareChance,
		})
	end
	-- the stream and the plaza life take their ground first, then the meadow
	-- fills what is left: grass, flowers, fences and trees where nothing stands
	Stream.build(map, Rng.new(WorldLayout.Seed + 5))
	Life.build(map, Rng.new(WorldLayout.Seed + 6))
	StreetLamps.build(map) -- after everything that stands by the roads, before the meadow fills the rest
	Meadow.build(map, Rng.new(WorldLayout.Seed + 4))
	-- then the wilds (owner, nature chat): groups of pebbles, tall grass, flowers,
	-- bushes, stumps and mushrooms on the lawns and the mountains' green tops,
	-- and five hidden secrets near the island's edges
	Wilds.build(map, Rng.new(WorldLayout.Seed + 7))
	-- the ambience spots ride on parts that are there now (waterfalls, ponds, the forge)
	Ambience.build(map)

	-- Invisible markers. Move/duplicate them in Studio to change where ore grows.
	local markers = Instance.new("Folder")
	markers.Name = "NodeSpawns"
	markers.Parent = map
	for index, s in spawns do
		local marker = Instance.new("Part")
		marker.Name = "NodeSpawn"
		marker.Anchored = true
		marker.CanCollide = false
		marker.CanTouch = false
		marker.CanQuery = false
		marker.CastShadow = false
		marker.Transparency = 1
		marker.Size = Vector3.new(2, 2, 2)
		marker.CFrame = CFrame.new(s.Position + Vector3.new(0, 1, 0))
		marker:SetAttribute("Zone", s.Zone)
		marker:SetAttribute("SpawnIndex", index)
		if s.Floor then
			marker:SetAttribute("Floor", s.Floor)
			marker:SetAttribute("Deep", s.Deep == true)
		end
		if s.Kind then
			marker:SetAttribute("Kind", s.Kind)
		end
		if s.PlotId then
			marker:SetAttribute("PlotId", s.PlotId)
		end
		-- (a zone rock with a floor's Meshy rock model: MiningService builds it with RockBuilder)
		if s.RockFloor and s.RockKind then
			marker:SetAttribute("RockFloor", s.RockFloor)
			marker:SetAttribute("RockKind", s.RockKind)
		end
		-- (a rare ore of other floors in its rock: MiningService.rareOres)
		if s.RareFloors and s.RareChance then
			marker:SetAttribute("RareFloors", s.RareFloors)
			marker:SetAttribute("RareChance", s.RareChance)
		end
		marker:AddTag("NodeSpawn")
		marker.Parent = markers
	end

	map.Parent = parent
	return map
end

return WorldBuilder
