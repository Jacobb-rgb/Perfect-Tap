--[[
	Game pass perks as player attributes (readable by the client for UI,
	but only the server can set them). MonetizationService sets them when a
	player owns or buys a pass.
	Perk ids: "StrongBack" (2x carry), "ForgeVip" (Glimmer Grotto), "Workshop" (extra slots),
	"Podiums" (podiums 4 and 5), "OfflineExtension" (Night Shift at 50 % for 12 h, not 25 % for 8),
	"WorkerSlots" (the +2 Golem Slots pass: 6 Golem Workers, WorkerConfig.PassPerk),
	"DoubleMoney" (the 2x Money pass: podium income and sell value x2,
	Bonuses.moneyMult), "TripleLucky" / "HexaLucky" (the forever luck passes:
	golem eggs x3, ore luck x8; BoostConfig.Passes). The big pass grants Podiums + OfflineExtension + more.
]]

local Perks = {}

function Perks.has(player: Player, perkId: string): boolean
	return player:GetAttribute("Perk_" .. perkId) == true
end

function Perks.set(player: Player, perkId: string, owned: boolean)
	player:SetAttribute("Perk_" .. perkId, if owned then true else nil)
end

return Perks
