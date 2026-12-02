-- Aiming of the spells that take a position (OTClient only): the client sends "x,y,z,words" right before the words of
-- the spell, and the spell uses that position on its next cast (see death_echo.lua). Modes: crosshair, cursor position
-- and the feet of the target; the client decides which one and only sends the final position.
local OPCODE_SPELL_AIM = 228
local MAX_AGE = 1500 -- ms between the position and the cast
local MAX_DISTANCE = 7

_G.SpellAim = _G.SpellAim or { positions = {} }

-- Returns the position aimed for the spell of that words, or the position of the caster when there is none.
function SpellAim.consume(player, words)
	local aim = SpellAim.positions[player:getId()]
	SpellAim.positions[player:getId()] = nil
	if aim and aim.words == words and systemTime() - aim.time <= MAX_AGE then
		return aim.position
	end
	return player:getPosition()
end

local spellAim = CreatureEvent("SpellAim")

function spellAim.onExtendedOpcode(player, opcode, buffer)
	if opcode ~= OPCODE_SPELL_AIM then
		return true
	end

	local x, y, z, words = buffer:match("^(%d+),(%d+),(%d+),([%a ]+)$")
	if not x then
		return true
	end

	local position = Position(tonumber(x), tonumber(y), tonumber(z))
	local origin = player:getPosition()
	if position.z ~= origin.z or origin:getDistance(position) > MAX_DISTANCE or not Tile(position) then
		position = origin
	end
	SpellAim.positions[player:getId()] = { position = position, words = words:lower(), time = systemTime() }
	return true
end

spellAim:register()
