-- Tests of the Echo Raids (rules in data/libs/systems/echo_raids.lua):
-- /echo create[, normal | influenced | warden[, monster]]   Echo in front of the player; without a formation it is drawn,
--                                                           without a monster it is a dragon
-- /echo next                       goes to the nearest Echo of the map
-- /echo list                       how many Echoes there are and the subareas that wait for one
-- /echo warden | empowered | off   marks the monster in front of the player (glow of the name in the client)
-- /echo killed, <monster>          first Echo Warden of the race: Charm Points, notice and mark in the Bestiary
-- /echo forget, <monster>          takes the mark off the Bestiary again (the Charm Points stay)
local echoRaid = TalkAction("/echo")

local function getFrontPosition(player)
	local position = player:getPosition()
	position:getNextPosition(player:getDirection())
	return position
end

local actions = {}

function actions.create(player, formation, name)
	if formation ~= "" and not EchoRaids.CREATURES[formation] then
		return "The formation is normal, influenced or warden."
	end
	local monsterType = MonsterType(name ~= "" and name or "dragon")
	if not monsterType or monsterType:raceId() == 0 then
		return "There is no such monster in the Bestiary."
	end
	if not EchoRaids.placeEcho(getFrontPosition(player), monsterType:raceId(), { formation = formation ~= "" and formation or nil }) then
		return "There is no room for an Echo in front of you."
	end
end

function actions.next(player)
	local from, best, distance = player:getPosition(), nil, math.huge
	for _, echo in pairs(EchoRaids.echoes) do
		local value = math.max(math.abs(echo.position.x - from.x), math.abs(echo.position.y - from.y)) + math.abs(echo.position.z - from.z) * 100
		if value < distance then
			best, distance = echo, value
		end
	end
	if not best then
		return "There is no Echo on the map."
	end
	-- beside it: standing on it starts the raid
	player:teleportTo(EchoRaids.reachable(best.position, 1)[1] or best.position)
	player:sendTextMessage(MESSAGE_EVENT_ADVANCE, "Echo of " .. MonsterType(best.raceId):getName() .. ".")
end

function actions.list(player)
	local wild, others, waiting = 0, 0, 0
	for _, echo in pairs(EchoRaids.echoes) do
		if echo.subarea then
			wild = wild + 1
		else
			others = others + 1
		end
	end
	for _ in pairs(EchoRaids.nextSpawn) do
		waiting = waiting + 1
	end
	player:sendTextMessage(MESSAGE_EVENT_ADVANCE, string.format("%d wild Echoes, %d of killed creatures or created, %d subareas waiting.", wild, others, waiting))
end

local function mark(warden, empowered)
	return function(player)
		local tile = Tile(getFrontPosition(player))
		local creature = tile and tile:getTopCreature()
		local monster = creature and creature:getMonster()
		if not monster then
			return "There is no monster in front of you."
		end
		monster:setEchoMarks(warden, empowered)
	end
end

actions.warden = mark(true, false)
actions.empowered = mark(false, true)
actions.off = mark(false, false)

local function withRace(callback)
	return function(player, name)
		local monsterType = MonsterType(name)
		if not monsterType or monsterType:raceId() == 0 then
			return "There is no such monster in the Bestiary."
		end
		return callback(player, monsterType)
	end
end

actions.killed = withRace(function(player, monsterType)
	if not EchoRaids.rewardFirstDefeat(player, monsterType) then
		return "You have already defeated an Echo Warden of this creature."
	end
end)

actions.forget = withRace(function(player, monsterType)
	EchoRaids.setDefeated(player, monsterType:raceId(), false)
end)

function echoRaid.onSay(player, words, param)
	logCommand(player, words, param)

	local split = param:split(",")
	local action = actions[(split[1] or ""):trim():lower()]
	if not action then
		player:sendCancelMessage("Usage: /echo create[, formation[, monster]] | next | list | warden | empowered | off | killed, monster | forget, monster")
		return true
	end
	local problem = action(player, (split[2] or ""):trim():lower(), (split[3] or ""):trim():lower())
	if problem then
		player:sendCancelMessage(problem)
	end
	return true
end

echoRaid:separator(" ")
echoRaid:groupType("god")
echoRaid:register()
