-- Echo Raids and Echo Wardens (Summer Update 2026), rules of the version 15.40 (changes until 27/10/2026).
--
-- Published by CipSoft: an Echo waits on the ground and starts a raid of its own species when a player steps on it or
-- uses it; "wild" Echoes come with the time, others are left by killed creatures (no limit per subarea). Both are
-- limited to common and uncommon creatures of the Bestiary, neither summons nor raid monsters, and never appear in boss
-- rooms; the wild ones also not where there are no fiendish creatures nor in very small subareas; no Echo is left by the
-- creatures killed in Rookgaard or Newhaven. The creatures of the raid give loot, experience and Bestiary kills as usual and vanish
-- after 10 minutes. An Echo Warden comes with 4 creatures, makes the creatures near it 20% stronger, gives extra
-- experience, 50 dust, one Basic Imbuement Scroll, one Proficiency Catalyst and, the first time per creature, Charm
-- Points. The numbers that CipSoft has not published are in config.lua (echoRaids*), marked there as not public.

if not CyclopediaMap then
	dofile(CORE_DIRECTORY .. "/libs/systems/cyclopedia_map.lua")
end

EchoRaids = EchoRaids or {}

EchoRaids.ITEM_ECHO = 54133
EchoRaids.FORMATION_NORMAL = "normal"
EchoRaids.FORMATION_INFLUENCED = "influenced"
EchoRaids.FORMATION_WARDEN = "warden"
EchoRaids.CREATURES = { normal = 8, influenced = 4, warden = 4 }

EchoRaids.BASIC_SCROLL_FIRST = 53751
EchoRaids.BASIC_SCROLL_LAST = 53774
EchoRaids.CATALYST_LESSER = 54266
EchoRaids.CATALYST = 51588
EchoRaids.CATALYST_GREATER = 51589

-- by the stars of the Bestiary, 0 (harmless) to 5 (challenging); the client shows the same numbers
EchoRaids.CHARM_POINTS = { [0] = 1, 2, 5, 10, 15, 30 }
-- Occurrence of the Bestiary: 0 common, 1 uncommon, 2 rare, 3 very rare
EchoRaids.MAX_OCCURRENCE = 1
EchoRaids.DEFEATED_KEY = "echo-wardens-defeated"

EchoRaids.ACHIEVEMENTS_ACTIVATED = { { "Echo Initiate", 1 }, { "Echo Hunter", 50 }, { "Echo Walker", 500 } }
EchoRaids.ACHIEVEMENT_WARDENS = { "Echo Conqueror", 100 }

-- ASSUMED(15.40): what counts as a "very small subarea" is not public
EchoRaids.SMALL_SUBAREA_SPAWNS = 8
-- a place from which fewer squares can be reached is taken as closed (Echoes must be reachable)
EchoRaids.MIN_REACHABLE = 30
EchoRaids.PLACE_TRIES = 12

-- kept when the scripts are reloaded
EchoRaids.echoes = EchoRaids.echoes or {} -- position key -> { position, raceId, subarea, expires, formation }
EchoRaids.nextSpawn = EchoRaids.nextSpawn or {} -- subarea -> time of its next wild Echo
EchoRaids.creatures = EchoRaids.creatures or {} -- id of a creature of a raid -> true
EchoRaids.wardens = EchoRaids.wardens or {} -- id -> true
EchoRaids.empowered = EchoRaids.empowered or {} -- id -> true

local NEIGHBOURS = { { 0, -1 }, { 1, 0 }, { 0, 1 }, { -1, 0 }, { 1, -1 }, { 1, 1 }, { -1, 1 }, { -1, -1 } }

local function number(key)
	return configManager.getNumber(configKeys[key])
end

local function float(key)
	return configManager.getFloat(configKeys[key])
end

local function chance(percent)
	return math.random() * 100 < percent
end

local function positionKey(position)
	return position.x .. "," .. position.y .. "," .. position.z
end

function EchoRaids.isEnabled()
	return configManager.getBoolean(configKeys.ECHO_RAIDS_ENABLED)
end

-- where an Echo can be --------------------------------------------------------------------------------------------

function EchoRaids.isBossRoom(position)
	for _, zone in pairs(Position(position):getZones() or {}) do
		if zone:getName():sub(1, 5) == "boss." then
			return true
		end
	end
	return false
end

-- the beginner islands do not have echo raids
function EchoRaids.isBeginnerIsland(position)
	local subarea = CyclopediaMapAreas.subareas[CyclopediaMap.subareaAt(position) or 0]
	local area = subarea and CyclopediaMapAreas.areas[subarea.parent]
	return subarea ~= nil and (subarea.name == "Rookgaard" or subarea.name == "Newhaven" or (area ~= nil and area.name == "Rookgaard"))
end

function EchoRaids.isWalkable(position)
	local tile = Tile(position)
	return tile
		and tile:getGround()
		and not tile:hasFlag(TILESTATE_BLOCKSOLID)
		and not tile:hasFlag(TILESTATE_PROTECTIONZONE)
		and not tile:hasFlag(TILESTATE_FLOORCHANGE)
		and not tile:hasFlag(TILESTATE_TELEPORT)
		and not tile:getHouse()
end

-- squares reached on foot from the position, nearest first
function EchoRaids.reachable(position, limit, range)
	local seen = { [positionKey(position)] = true }
	local found, queue, head = {}, { position }, 1
	while queue[head] and #found < limit do
		local current = queue[head]
		head = head + 1
		for _, offset in ipairs(NEIGHBOURS) do
			local new = Position(current.x + offset[1], current.y + offset[2], current.z)
			local key = positionKey(new)
			local inRange = not range or math.max(math.abs(new.x - position.x), math.abs(new.y - position.y)) <= range
			if not seen[key] and inRange then
				seen[key] = true
				if EchoRaids.isWalkable(new) then
					found[#found + 1] = new
					queue[#queue + 1] = new
				end
			end
		end
	end
	return found
end

function EchoRaids.isValidRace(monsterType)
	return monsterType ~= nil and monsterType:raceId() ~= 0 and monsterType:Bestiaryclass() ~= "" and monsterType:BestiaryOccurrence() <= EchoRaids.MAX_OCCURRENCE and not monsterType:isRewardBoss()
end

-- Echoes on the ground ---------------------------------------------------------------------------------------------

function EchoRaids.getEcho(position)
	return EchoRaids.echoes[positionKey(position)]
end

-- options: subarea (wild Echo), expires (time), formation (forced, for the tests)
function EchoRaids.placeEcho(position, raceId, options)
	position = Position(position)
	if EchoRaids.getEcho(position) or not Tile(position) then
		return false
	end
	if not Game.createItem(EchoRaids.ITEM_ECHO, 1, position) then
		return false
	end
	options = options or {}
	EchoRaids.echoes[positionKey(position)] = {
		position = position,
		raceId = raceId,
		subarea = options.subarea,
		expires = options.expires,
		formation = options.formation,
	}
	return true
end

function EchoRaids.removeEcho(position)
	local tile = Tile(position)
	local item = tile and tile:getItemById(EchoRaids.ITEM_ECHO)
	if item then
		item:remove()
	end
	EchoRaids.echoes[positionKey(position)] = nil
end

-- subarea -> { { raceId, position } }, the respawns that can become an Echo
function EchoRaids.getCandidates()
	if EchoRaids.candidates then
		return EchoRaids.candidates
	end
	local spawns = Game.getMonsterSpawns()
	if #spawns == 0 then
		return {} -- the map is still loading
	end
	local total, candidates, valid = {}, {}, {}
	for _, spawn in ipairs(spawns) do
		local raceId, position = spawn[1], { x = spawn[2], y = spawn[3], z = spawn[4] }
		local subarea = CyclopediaMap.subareaAt(position)
		if subarea then
			total[subarea] = (total[subarea] or 0) + 1
			if valid[raceId] == nil then
				local monsterType = MonsterType(raceId)
				valid[raceId] = EchoRaids.isValidRace(monsterType) and monsterType:isForgeCreature()
			end
			if valid[raceId] then
				candidates[subarea] = candidates[subarea] or {}
				table.insert(candidates[subarea], { raceId = raceId, position = position })
			end
		end
	end
	for subarea, count in pairs(total) do
		if count < EchoRaids.SMALL_SUBAREA_SPAWNS then
			candidates[subarea] = nil
		end
	end
	EchoRaids.candidates = candidates
	return candidates
end

-- a respawn of the subarea turns into an Echo
function EchoRaids.spawnWildEcho(subarea)
	local list = EchoRaids.getCandidates()[subarea]
	if not list then
		return false
	end
	for _ = 1, EchoRaids.PLACE_TRIES do
		local pick = list[math.random(#list)]
		local position = Position(pick.position)
		local tile = Tile(position)
		-- no fiendish creature is made where the logout is blocked
		if EchoRaids.isWalkable(position) and not tile:hasFlag(TILESTATE_NOLOGOUT) and not EchoRaids.getEcho(position) and not EchoRaids.isBossRoom(position) and #EchoRaids.reachable(position, EchoRaids.MIN_REACHABLE) >= EchoRaids.MIN_REACHABLE then
			local creature = tile:getTopCreature()
			local monster = creature and creature:getMonster()
			if not creature or (monster and not monster:getMaster()) then
				if monster and monster:getType():raceId() == pick.raceId then
					monster:remove()
				end
				return EchoRaids.placeEcho(position, pick.raceId, { subarea = subarea })
			end
		end
	end
	return false
end

function EchoRaids.scheduleWildEcho(subarea)
	EchoRaids.nextSpawn[subarea] = os.time() + math.random(number("ECHO_RAIDS_RESPAWN_MIN"), math.max(number("ECHO_RAIDS_RESPAWN_MIN"), number("ECHO_RAIDS_RESPAWN_MAX")))
end

-- one Echo in each subarea when the server starts
function EchoRaids.onStartup()
	if not EchoRaids.isEnabled() then
		return
	end
	local placed, failed = 0, 0
	for subarea in pairs(EchoRaids.getCandidates()) do
		if EchoRaids.spawnWildEcho(subarea) then
			placed = placed + 1
		else
			failed = failed + 1
			EchoRaids.scheduleWildEcho(subarea)
		end
	end
	logger.info("[Echo Raids] {} subareas with an Echo, {} without a free place now", placed, failed)
end

function EchoRaids.updateEchoes()
	if not EchoRaids.isEnabled() then
		return
	end
	local now = os.time()
	local lost = {}
	for _, echo in pairs(EchoRaids.echoes) do
		local tile = Tile(echo.position)
		if (echo.expires and echo.expires <= now) or not tile or not tile:getItemById(EchoRaids.ITEM_ECHO) then
			lost[#lost + 1] = echo
		end
	end
	for _, echo in ipairs(lost) do
		EchoRaids.removeEcho(echo.position)
		if echo.subarea then -- removed by hand
			EchoRaids.scheduleWildEcho(echo.subarea)
		end
	end
	for subarea, time in pairs(EchoRaids.nextSpawn) do
		if time <= now then
			if EchoRaids.spawnWildEcho(subarea) then
				EchoRaids.nextSpawn[subarea] = nil
			else
				EchoRaids.scheduleWildEcho(subarea)
			end
		end
	end
end

-- a killed creature can leave an Echo on its corpse, whatever killed it
function EchoRaids.canLeaveEcho(monster)
	if not EchoRaids.isEnabled() or monster:getMaster() or not (monster:hasSpawn() or EchoRaids.creatures[monster:getId()]) then
		return false
	end
	local position = monster:getPosition()
	return EchoRaids.isValidRace(monster:getType()) and EchoRaids.isWalkable(position) and not EchoRaids.getEcho(position) and not EchoRaids.isBossRoom(position) and not EchoRaids.isBeginnerIsland(position)
end

function EchoRaids.onMonsterKilled(monster)
	if not chance(float("ECHO_RAIDS_DEATH_CHANCE")) or not EchoRaids.canLeaveEcho(monster) then
		return
	end
	local duration = number("ECHO_RAIDS_DEATH_DURATION")
	local position = monster:getPosition()
	-- the corpse is still being filled
	addEvent(EchoRaids.placeEcho, 50, { x = position.x, y = position.y, z = position.z }, monster:getType():raceId(), { expires = duration > 0 and os.time() + duration or nil })
end

-- the raid ---------------------------------------------------------------------------------------------------------

function EchoRaids.pickFormation(player, raceId)
	local bestiary = player and player:isMonsterBestiaryUnlocked(raceId)
	if chance(number(bestiary and "ECHO_RAIDS_WARDEN_BESTIARY_CHANCE" or "ECHO_RAIDS_WARDEN_CHANCE")) then
		return EchoRaids.FORMATION_WARDEN
	end
	return chance(number("ECHO_RAIDS_INFLUENCED_CHANCE")) and EchoRaids.FORMATION_INFLUENCED or EchoRaids.FORMATION_NORMAL
end

function EchoRaids.activate(player, position)
	local echo = EchoRaids.getEcho(position)
	EchoRaids.removeEcho(position)
	if not echo then -- placed by hand on the map: it has no species
		return false
	end
	if echo.subarea then
		EchoRaids.scheduleWildEcho(echo.subarea)
	end
	for _, achievement in ipairs(EchoRaids.ACHIEVEMENTS_ACTIVATED) do
		player:addAchievementProgress(achievement[1], achievement[2])
	end
	local formation = echo.formation or EchoRaids.pickFormation(player, echo.raceId)
	-- the player is still being moved to the square of the Echo
	addEvent(EchoRaids.start, 50, { x = position.x, y = position.y, z = position.z }, echo.raceId, formation)
	return true
end

local function createCreature(name, position)
	local monster = Game.createMonster(name, position, true, false)
	if monster then
		EchoRaids.creatures[monster:getId()] = true
		monster:getPosition():sendMagicEffect(CONST_ME_TELEPORT)
	end
	return monster
end

function EchoRaids.start(position, raceId, formation)
	local monsterType = MonsterType(raceId)
	if not monsterType then
		return {}
	end
	position = Position(position)
	local name = monsterType:getTypeName()
	local places = EchoRaids.reachable(position, 24, 3)
	local function nextPlace()
		-- one of the nearest free squares
		return #places > 0 and table.remove(places, math.random(math.min(8, #places))) or position
	end

	local ids = {}
	if formation == EchoRaids.FORMATION_WARDEN then
		local warden = createCreature(name, nextPlace())
		if warden then
			local health = math.floor(warden:getMaxHealth() * float("ECHO_RAIDS_WARDEN_HEALTH"))
			warden:setMaxHealth(health)
			warden:setHealth(health)
			warden:setEchoMarks(true, false)
			warden:registerEvent("EchoWardenDeath")
			EchoRaids.wardens[warden:getId()] = true
			ids[#ids + 1] = warden:getId()
		end
	end
	for _ = 1, EchoRaids.CREATURES[formation] do
		local monster = createCreature(name, nextPlace())
		if monster then
			ids[#ids + 1] = monster:getId()
			if formation == EchoRaids.FORMATION_INFLUENCED then
				-- they do not take a place of the influenced creatures of the map
				Game.addInfluencedMonster(monster, math.random(1, 5), true)
			end
		end
	end
	EchoRaids.updateAura()
	addEvent(EchoRaids.finish, number("ECHO_RAIDS_DURATION") * 1000, ids)
	return ids
end

function EchoRaids.finish(ids)
	for _, id in ipairs(ids) do
		EchoRaids.creatures[id] = nil
		EchoRaids.wardens[id] = nil
		local monster = Monster(id)
		if monster and not monster:isDead() then
			local classification = monster:getMonsterForgeClassification()
			if classification == FORGE_INFLUENCED_MONSTER then
				Game.removeInfluencedMonster(id)
			elseif classification == FORGE_FIENDISH_MONSTER then
				-- drawn during the raid: another creature of the map takes its place
				Game.removeFiendishMonster(id, true)
			end
			monster:getPosition():sendMagicEffect(CONST_ME_POFF)
			monster:remove()
		end
	end
	EchoRaids.updateAura()
end

-- the Echo Warden --------------------------------------------------------------------------------------------------

-- marks the creatures near the Wardens; the extra damage and the dodge are in the combat of the server
function EchoRaids.updateAura()
	if not next(EchoRaids.wardens) and not next(EchoRaids.empowered) then
		return
	end
	local range = number("ECHO_RAIDS_AURA_RADIUS")
	local near = {}
	for id in pairs(EchoRaids.wardens) do
		local warden = Monster(id)
		if not warden then
			EchoRaids.wardens[id] = nil
		elseif not warden:isDead() then
			for _, creature in ipairs(Game.getSpectators(warden:getPosition(), false, false, range, range, range, range)) do
				local monster = creature:getMonster()
				local master = monster and monster:getMaster()
				if monster and not monster:isEchoWarden() and not monster:isDead() and not (master and master:isPlayer()) then
					near[monster:getId()] = true
				end
			end
		end
	end
	for id in pairs(EchoRaids.empowered) do
		if not near[id] then
			local monster = Monster(id)
			if monster then
				monster:setEchoMarks(false, false)
			end
		end
	end
	for id in pairs(near) do
		if not EchoRaids.empowered[id] then
			Monster(id):setEchoMarks(false, true)
		end
	end
	EchoRaids.empowered = near
end

function EchoRaids.setDefeated(player, raceId, defeated)
	local races = player:kv():get(EchoRaids.DEFEATED_KEY) or {}
	races[tostring(raceId)] = defeated or nil
	player:kv():set(EchoRaids.DEFEATED_KEY, races)
end

function EchoRaids.isDefeated(player, raceId)
	return (player:kv():get(EchoRaids.DEFEATED_KEY) or {})[tostring(raceId)] == true
end

-- Charm Points of the first Warden of this species
function EchoRaids.rewardFirstDefeat(player, monsterType)
	local raceId = monsterType:raceId()
	if EchoRaids.isDefeated(player, raceId) then
		return false
	end
	local points = EchoRaids.CHARM_POINTS[monsterType:BestiaryStars()] or 0
	EchoRaids.setDefeated(player, raceId, true)
	player:addCharmPoints(points)
	player:sendGameEvent(GAME_EVENT_LEADER_MONSTER_KILLED, raceId, points)
	return true
end

function EchoRaids.pickCatalyst()
	local roll = math.random() * 100
	local greater = float("ECHO_RAIDS_GREATER_CATALYST_CHANCE")
	if roll < greater then
		return EchoRaids.CATALYST_GREATER
	elseif roll < greater + float("ECHO_RAIDS_CATALYST_CHANCE") then
		return EchoRaids.CATALYST
	end
	return EchoRaids.CATALYST_LESSER
end

function EchoRaids.addWardenLoot(corpse)
	corpse:addItem(math.random(EchoRaids.BASIC_SCROLL_FIRST, EchoRaids.BASIC_SCROLL_LAST), 1, INDEX_WHEREEVER, FLAG_NOLIMIT)
	corpse:addItem(EchoRaids.pickCatalyst(), 1, INDEX_WHEREEVER, FLAG_NOLIMIT)
end

local function giveDust(player, amount)
	local total, limit = player:getForgeDusts(), player:getForgeDustLevel()
	if total >= limit then
		player:sendTextMessage(MESSAGE_EVENT_ADVANCE, "You did not receive " .. amount .. " dust for the Exaltation Forge because you have already reached the maximum of " .. limit .. " dust.")
		return
	end
	player:addForgeDusts(math.min(amount, limit - total))
	player:sendTextMessage(MESSAGE_EVENT_ADVANCE, "You received " .. amount .. " dust for the Exaltation Forge. You now have " .. player:getForgeDusts() .. " out of a maximum of " .. limit .. " dusts.")
end

-- every player who caused damage, by hand or with a summon
function EchoRaids.getParticipants(monster)
	local players = {}
	for id in pairs(monster:getDamageMap()) do
		local creature = Creature(id)
		local player = creature and (creature:getPlayer() or (creature:getMaster() and creature:getMaster():getPlayer()))
		if player then
			players[player:getId()] = player
		end
	end
	return players
end

function EchoRaids.onWardenDeath(warden)
	local id = warden:getId()
	if not EchoRaids.wardens[id] then
		return
	end
	EchoRaids.wardens[id] = nil
	EchoRaids.updateAura()
	local monsterType = warden:getType()
	for _, player in pairs(EchoRaids.getParticipants(warden)) do
		EchoRaids.rewardFirstDefeat(player, monsterType)
		-- ASSUMED(15.40): the dust goes to the same players as the Charm Points
		giveDust(player, number("ECHO_RAIDS_WARDEN_DUST"))
		player:addAchievementProgress(EchoRaids.ACHIEVEMENT_WARDENS[1], EchoRaids.ACHIEVEMENT_WARDENS[2])
	end
end
