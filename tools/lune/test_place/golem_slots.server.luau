-- TEST FILE ONLY: in Roblox Studio every player has the "+2 Golem Slots" pass's perk
-- (6 Golem Workers instead of 4; the pass has no Robux id yet). Delete it for the real game.
local RunService = game:GetService("RunService")
if not RunService:IsStudio() then
	return
end
local Players = game:GetService("Players")
local function grant(player: Player)
	player:SetAttribute("Perk_WorkerSlots", true)
	print("[TEST] +2 golem slots for " .. player.Name)
end
Players.PlayerAdded:Connect(grant)
for _, player in Players:GetPlayers() do
	grant(player)
end
