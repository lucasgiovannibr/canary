-- The OTClient asks for the bonuses after the login and when the Bonus Analyser opens.
local COOLDOWN = 300 -- ms

local lastRequest = {}

local bonusAnalyser = CreatureEvent("BonusAnalyser")

function bonusAnalyser.onExtendedOpcode(player, opcode, buffer)
	if opcode ~= BonusAnalyser.OPCODE then
		return true
	end
	local now = systemTime()
	local playerId = player:getId()
	if now - (lastRequest[playerId] or 0) < COOLDOWN then
		return true
	end
	lastRequest[playerId] = now
	BonusAnalyser.send(player)
	return true
end

bonusAnalyser:register()
