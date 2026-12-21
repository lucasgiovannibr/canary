-- Echo Raids: events of the system (rules in data/libs/systems/echo_raids.lua).
dofile(CORE_DIRECTORY .. "/libs/systems/echo_raids.lua")

-- the system needs the executable that has its settings and the marks of the Warden
if not configKeys.ECHO_RAIDS_ENABLED then
	logger.warn("[Echo Raids] turned off: this canary.exe is older than the scripts")
	return
end

local startup = GlobalEvent("EchoRaidsStartup")

function startup.onStartup()
	EchoRaids.onStartup()
	return true
end

startup:register()

local respawn = GlobalEvent("EchoRaidsRespawn")

function respawn.onThink(interval, lastExecution)
	EchoRaids.updateEchoes()
	return true
end

respawn:interval(15 * 1000)
respawn:register()

local aura = GlobalEvent("EchoRaidsAura")

function aura.onThink(interval, lastExecution)
	EchoRaids.updateAura()
	return true
end

aura:interval(1000)
aura:register()

local step = MoveEvent()

function step.onStepIn(creature, item, position, fromPosition)
	local player = creature:getPlayer()
	-- a hidden game master can walk over it
	if player and not player:isInGhostMode() then
		EchoRaids.activate(player, position)
	end
	return true
end

step:type("stepin")
step:id(EchoRaids.ITEM_ECHO)
step:register()

local use = Action()

function use.onUse(player, item, fromPosition, target, toPosition, isHotkey)
	EchoRaids.activate(player, item:getPosition())
	return true
end

use:id(EchoRaids.ITEM_ECHO)
use:register()

local throw = EventCallback("EchoRaidsMoveItem")

function throw.playerOnMoveItem(player, item, count, fromPosition, toPosition, fromCylinder, toCylinder)
	if toPosition.x ~= CONTAINER_POSITION and EchoRaids.getEcho(toPosition) then
		player:sendCancelMessage(RETURNVALUE_NOTPOSSIBLE)
		return false
	end
	return true
end

throw:register()

-- before the message of the loot is written
local loot = EventCallback("EchoWardenDropLoot")

function loot.monsterOnDropLoot(monster, corpse)
	if monster:isEchoWarden() and EchoRaids.wardens[monster:getId()] then
		EchoRaids.addWardenLoot(corpse)
	end
end

loot:register()

local killed = EventCallback("EchoRaidsKilledMonster")

function killed.monsterPostDropLoot(monster, corpse)
	EchoRaids.onMonsterKilled(monster)
end

killed:register()

local death = CreatureEvent("EchoWardenDeath")

function death.onDeath(creature, corpse, killer, mostDamageKiller, unjustified, mostDamageUnjustified)
	EchoRaids.onWardenDeath(creature)
	return true
end

death:register()
