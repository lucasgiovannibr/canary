-- Cyclopedia Map (0xDD server -> client, 0xDB client -> server).
-- Byte layouts and the sense of the fields are the official ones, read from 15.40 (client.exe): 0xDD reader
-- 0x1406693f0 and its handler 0x1402c3710, 0xDB writer 0x140687a10. Where the client does not settle a rule, the
-- value is marked ASSUMED(15.40).
--
-- The OTClient reads the same bytes in modules/game_cyclopedia/tab/map/map.lua (Cyclopedia.readMapData).
-- Exploration state lives in the player KV (scope "cyclopedia-map"); there is no table in the database.
-- The donations and the Improved Respawn Rate follow the published rules (see the section below).

if not CyclopediaMapAreas then
	dofile(CORE_DIRECTORY .. "/modules/scripts/cyclopedia_map/areas_data.lua")
end
if not CyclopediaMapGrid then
	dofile(CORE_DIRECTORY .. "/modules/scripts/cyclopedia_map/grid_data.lua")
end
if not CyclopediaMapPassages then
	dofile(CORE_DIRECTORY .. "/modules/scripts/cyclopedia_map/passages_data.lua")
end

-- speed given now to each player, by id: kept when the scripts are reloaded, to be taken back later
local appliedSpeed = CyclopediaMap and CyclopediaMap.appliedSpeed or {}

CyclopediaMap = {
	OPCODE_DATA = 0xDD,
	OPCODE_ACTION = 0xDB,

	-- 0xDD subtypes, 15.40 (client.exe) switch cases
	DATA_MINIMAP_MARKER = 0, -- position, u8 icon, string16 (sent by the C++ ProtocolGame::sendAddMarker)
	DATA_DISCOVERY = 1,
	DATA_ACTIVE_RAID = 2,
	DATA_IMMINENT_RAID_AREA = 3,
	DATA_IMMINENT_RAID_SUBAREA = 4,
	DATA_SUBAREA = 5,
	DATA_PASSAGE = 6,
	DATA_SUBAREA_CREATURES = 7,
	DATA_CREATURE_BESTIARY = 8,
	DATA_DONATIONS = 9,
	DATA_CURRENT_AREA = 10, -- CyclopediaMapPlayerArea  ASSUMED(15.40): the subarea where the player stands
	DATA_EXPLORATION_REWARD = 11, -- CyclopediaMapExplorationRewardInfo: speed bonus of the discovered areas

	-- 0xDB first byte, CYCLOPEDIA_MAP_ACTION_* of 15.40 (client.exe)
	ACTION_RESET_POINTS = 0, -- u16 subarea: RESET_VIEWPOINTS
	ACTION_DONATE = 1, -- u16 area, u32 gold: DONATE_AREA
	ACTION_GET_PROGRESS = 2, -- u16 subarea: RETRIEVE_SUBAREA_EXPLORATION_PROGRESS, sent when a subarea is selected

	-- EXPLORE_GRADE_* (u8 after the area in subtype 1)
	GRADE_NEWBIE = 0,
	GRADE_ONE = 1, -- from 30%: NPCs
	GRADE_TWO = 2, -- from 70%: passages
	GRADE_FULLY_EXPLORED = 3, -- creatures, raid warnings and speed

	-- RAID_CHANGE_* (subtype 2) and VIEWPOINT_TYPE_* (entries of subtype 5)
	RAID_ADD = 0,
	RAID_REMOVE = 1,
	VIEWPOINT_REACHED = 1,

	-- MONSTER_OCCURRENCES_IN_VICINITY_* (subtype 7)
	OCCURRENCE_COMMON = 0,
	OCCURRENCE_RARE = 1,
	OCCURRENCE_VARYING = 2,
	-- ASSUMED(15.40): a creature is rare when it takes at least this long to come back or is alone in the subarea
	RARE_INTERVAL = 10 * 60,

	-- the client shows 7/7 for a complete subarea
	POINTS_PER_SUBAREA = 7,
	-- ASSUMED(15.40): a point counts as found when the player stands on it or next to it
	FIND_RANGE = 1,

	-- Summer Update 2026 (15.30): 100 for the first fully discovered area, up to 195 (5 for each other one)
	SPEED_FIRST_AREA = 100,
	SPEED_PER_AREA = 5,
	SPEED_MAX = 195,
	appliedSpeed = appliedSpeed,

	-- seconds before a raid in which the area and the subarea are announced to who has discovered the area
	RAID_AREA_NOTICE = 60 * 60,
	RAID_SUBAREA_NOTICE = 15 * 60,
	-- ASSUMED(15.40): the raid stays on the map for this long after its last wave
	RAID_ACTIVE_TIME = 30 * 60,

	-- percentage above 100 tells the client that the area cannot be explored (QML: percentExplored > 1)
	NOT_EXPLORABLE = 255,

	KV_SCOPE = "cyclopedia-map",

	-- Improved Respawn Rate: gold that an area needs to win and chance of one more area picked at random, once per
	-- server save (TibiaWiki, Cyclopedia: rules since the update 12.08, still listed for the current version)
	DONATION_THRESHOLD = 10000000,
	RANDOM_AREA_CHANCE = 33,
}

local areas = CyclopediaMapAreas.areas
-- last subarea sent with subtype 10, by player id (userdata takes no new fields)
local lastSubarea = {}
local subareas = CyclopediaMapAreas.subareas

function CyclopediaMap.isSupported(player)
	return player and player:getClient().version >= 1200
end

-- subareas of each main area that have a picture (only those can be found on the map)
local explorableChildren = {}
for id, sub in pairs(subareas) do
	if sub.rects and sub.parent ~= 0 then
		explorableChildren[sub.parent] = explorableChildren[sub.parent] or {}
		table.insert(explorableChildren[sub.parent], id)
	end
end

function CyclopediaMap.isDiscoverable(subareaId)
	local sub = subareas[subareaId]
	if not sub or not sub.rects then
		return false
	end
	local area = areas[sub.parent]
	return area ~= nil and area.flag == 0
end

-- runs of the rows of CyclopediaMapGrid, read when the row is needed for the first time
local gridRows = {}

local function gridRow(y)
	local row = gridRows[y]
	if not row then
		row = {}
		for first, width, id in string.gmatch(CyclopediaMapGrid[y] or "", "(%d+),(%d+),(%d+)") do
			row[#row + 1] = { tonumber(first), tonumber(width), tonumber(id) }
		end
		gridRows[y] = row
	end
	return row
end

-- ASSUMED(15.40): the pictures of the subareas have only one floor; the floors above and below follow the same shape
function CyclopediaMap.subareaAt(pos)
	for _, run in ipairs(gridRow(pos.y)) do
		if pos.x < run[1] then
			return nil
		elseif pos.x < run[1] + run[2] then
			return run[3]
		end
	end
	return nil
end

-- state ------------------------------------------------------------------------------------------------------------

local function kv(player)
	return player:kv():scoped(CyclopediaMap.KV_SCOPE)
end

local function splitNumbers(text)
	local list = {}
	for value in string.gmatch(text or "", "[^,]+") do
		list[#list + 1] = tonumber(value)
	end
	return list
end

function CyclopediaMap.getCompleted(player)
	local set = {}
	for _, id in ipairs(splitNumbers(kv(player):get("completed"))) do
		set[id] = true
	end
	return set
end

local function setCompleted(player, set)
	local ids = {}
	for id in pairs(set) do
		ids[#ids + 1] = id
	end
	table.sort(ids)
	kv(player):set("completed", table.concat(ids, ","))
end

function CyclopediaMap.getExploring(player)
	return tonumber(kv(player):get("exploring")) or 0
end

local function readPoints(text)
	local points = {}
	for entry in string.gmatch(text or "", "[^;]+") do
		local v = splitNumbers(entry)
		if #v == 4 then
			points[#points + 1] = { x = v[1], y = v[2], z = v[3], found = v[4] == 1 }
		end
	end
	return points
end

-- points of interest of a subarea: { x, y, z, found }; none before the first visit
function CyclopediaMap.getPoints(player, subareaId)
	return readPoints(kv(player):get("points-" .. subareaId))
end

local function setPoints(player, subareaId, points)
	local parts = {}
	for _, p in ipairs(points) do
		parts[#parts + 1] = string.format("%d,%d,%d,%d", p.x, p.y, p.z, p.found and 1 or 0)
	end
	kv(player):set("points-" .. subareaId, table.concat(parts, ";"))
end

local function setExploring(player, subareaId)
	kv(player):set("exploring", subareaId)
end

-- before the 15.30 rule only one subarea could be discovered at a time, with its points in a single key
local function convertOldPoints(player)
	local old = kv(player):get("points")
	if old then
		local exploring = CyclopediaMap.getExploring(player)
		if old ~= "" and exploring ~= 0 then
			kv(player):set("points-" .. exploring, old)
		end
		kv(player):remove("points")
	end
end

-- percentage of the explorable subareas of a main area that are complete, or NOT_EXPLORABLE
function CyclopediaMap.areaPercent(areaId, completed)
	local area = areas[areaId]
	local children = explorableChildren[areaId]
	if not area or area.flag ~= 0 or not children or #children == 0 then
		return CyclopediaMap.NOT_EXPLORABLE
	end
	local done = 0
	for _, id in ipairs(children) do
		if completed[id] then
			done = done + 1
		end
	end
	return math.floor(done * 100 / #children)
end

function CyclopediaMap.gradeOf(percent)
	if percent > 100 or percent < 30 then
		return CyclopediaMap.GRADE_NEWBIE
	elseif percent < 70 then
		return CyclopediaMap.GRADE_ONE
	elseif percent < 100 then
		return CyclopediaMap.GRADE_TWO
	end
	return CyclopediaMap.GRADE_FULLY_EXPLORED
end

-- main areas that the player has fully discovered, as a set, and their number
local function discoveredAreas(player)
	local completed = CyclopediaMap.getCompleted(player)
	local set, count = {}, 0
	for id in pairs(areas) do
		if CyclopediaMap.areaPercent(id, completed) == 100 then
			set[id] = true
			count = count + 1
		end
	end
	return set, count
end

function CyclopediaMap.speedBonus(areaCount)
	if areaCount == 0 then
		return 0
	end
	return math.min(CyclopediaMap.SPEED_MAX, CyclopediaMap.SPEED_FIRST_AREA + CyclopediaMap.SPEED_PER_AREA * (areaCount - 1))
end

-- senders: same order and sizes as Cyclopedia.readMapData in the OTClient --------------------------------------------

local function newMessage(subtype)
	local msg = NetworkMessage()
	msg:addByte(CyclopediaMap.OPCODE_DATA)
	msg:addByte(subtype)
	return msg
end

-- 1: u16 n x {u16 area, u8 grade, u8 percent}, u16 n x u16 unlocked subarea, u16 n x u16 unlockable subarea
function CyclopediaMap.sendDiscoveryData(player)
	if not CyclopediaMap.isSupported(player) then
		return
	end
	local completed = CyclopediaMap.getCompleted(player)
	local areaIds = {}
	for id in pairs(areas) do
		areaIds[#areaIds + 1] = id
	end
	table.sort(areaIds)

	local unlocked, unlockable = {}, {}
	for id, sub in pairs(subareas) do
		if sub.rects then
			if completed[id] then
				unlocked[#unlocked + 1] = id
			elseif CyclopediaMap.isDiscoverable(id) then
				unlockable[#unlockable + 1] = id
			end
		end
	end
	table.sort(unlocked)
	table.sort(unlockable)

	local msg = newMessage(CyclopediaMap.DATA_DISCOVERY)
	msg:addU16(#areaIds)
	for _, id in ipairs(areaIds) do
		msg:addU16(id)
		local percent = CyclopediaMap.areaPercent(id, completed)
		msg:addByte(CyclopediaMap.gradeOf(percent))
		msg:addByte(percent)
	end
	msg:addU16(#unlocked)
	for _, id in ipairs(unlocked) do
		msg:addU16(id)
	end
	msg:addU16(#unlockable)
	for _, id in ipairs(unlockable) do
		msg:addU16(id)
	end
	msg:sendToPlayer(player)
end

-- 2: position, u8 change (adds or removes the raid of that position)
function CyclopediaMap.sendActiveRaid(player, position, change)
	if not CyclopediaMap.isSupported(player) then
		return
	end
	local msg = newMessage(CyclopediaMap.DATA_ACTIVE_RAID)
	msg:addPosition(position)
	msg:addByte(change)
	msg:sendToPlayer(player)
end

-- 3 and 4: u16 area (3) or subarea (4), u8 number of imminent raids. The client announces only a higher number
function CyclopediaMap.sendImminentRaids(player, id, count, subarea)
	if not CyclopediaMap.isSupported(player) then
		return
	end
	local msg = newMessage(subarea and CyclopediaMap.DATA_IMMINENT_RAID_SUBAREA or CyclopediaMap.DATA_IMMINENT_RAID_AREA)
	msg:addU16(id)
	msg:addByte(count)
	msg:sendToPlayer(player)
end

-- 5: u16 subarea, bool current, u8 number of points, u8 n x {position, u8 type}
-- "current" makes it the subarea being discovered, whose points are drawn on the map; without it the client only keeps
-- the numbers. Only the points of type VIEWPOINT_REACHED are counted
function CyclopediaMap.sendSubarea(player, subareaId)
	if not CyclopediaMap.isSupported(player) then
		return
	end
	local total, found = 0, {}
	if CyclopediaMap.getCompleted(player)[subareaId] then
		total = CyclopediaMap.POINTS_PER_SUBAREA
	elseif CyclopediaMap.isDiscoverable(subareaId) then
		local points = CyclopediaMap.getPoints(player, subareaId)
		total = #points > 0 and #points or CyclopediaMap.POINTS_PER_SUBAREA
		for _, p in ipairs(points) do
			if p.found then
				found[#found + 1] = p
			end
		end
	end

	local msg = newMessage(CyclopediaMap.DATA_SUBAREA)
	msg:addU16(subareaId)
	msg:addByte(CyclopediaMap.getExploring(player) == subareaId and 1 or 0)
	msg:addByte(total)
	msg:addByte(#found)
	for _, p in ipairs(found) do
		msg:addPosition(Position(p.x, p.y, p.z))
		msg:addByte(CyclopediaMap.VIEWPOINT_REACHED)
	end
	msg:sendToPlayer(player)
end

-- 6: position of the passage, u8 n x u16 subarea that it leads to
function CyclopediaMap.sendPassage(player, position, subareaIds)
	if not CyclopediaMap.isSupported(player) then
		return
	end
	local msg = newMessage(CyclopediaMap.DATA_PASSAGE)
	msg:addPosition(position)
	msg:addByte(#subareaIds)
	for _, id in ipairs(subareaIds) do
		msg:addU16(id)
	end
	msg:sendToPlayer(player)
end

-- 7: u8 n x {u16 subarea, u8 n x {u16 race, bool known, u8 occurrence}}
-- list = { { subarea = id, creatures = { { race = id, known = bool, occurrence = n } } } }
function CyclopediaMap.sendSubareaCreatures(player, list)
	if not CyclopediaMap.isSupported(player) then
		return
	end
	local msg = newMessage(CyclopediaMap.DATA_SUBAREA_CREATURES)
	msg:addByte(#list)
	for _, entry in ipairs(list) do
		msg:addU16(entry.subarea)
		msg:addByte(#entry.creatures)
		for _, creature in ipairs(entry.creatures) do
			msg:addU16(creature.race)
			msg:addByte(creature.known and 1 or 0)
			msg:addByte(creature.occurrence)
		end
	end
	msg:sendToPlayer(player)
end

-- 8: u16 race, bool known: sent by the C++ at the first kill (ProtocolGame::sendCyclopediaMapMonster)

-- 9: u64 gold needed for the Improved Respawn Rate, u8 n x {u16 area, bool improved, u64 gold donated}
function CyclopediaMap.sendDonations(player, threshold, list)
	if not CyclopediaMap.isSupported(player) then
		return
	end
	local msg = newMessage(CyclopediaMap.DATA_DONATIONS)
	msg:addU64(threshold)
	msg:addByte(#list)
	for _, entry in ipairs(list) do
		msg:addU16(entry.area)
		msg:addByte(entry.won and 1 or 0)
		msg:addU64(entry.donated)
	end
	msg:sendToPlayer(player)
end

-- 10: u16 subarea of the player; 11: u16 speed bonus
function CyclopediaMap.sendCurrentArea(player, subareaId)
	if not CyclopediaMap.isSupported(player) then
		return
	end
	local msg = newMessage(CyclopediaMap.DATA_CURRENT_AREA)
	msg:addU16(subareaId or 0)
	msg:sendToPlayer(player)
end

function CyclopediaMap.sendExplorationReward(player, speed)
	if not CyclopediaMap.isSupported(player) then
		return
	end
	local msg = newMessage(CyclopediaMap.DATA_EXPLORATION_REWARD)
	msg:addU16(speed)
	msg:sendToPlayer(player)
end

-- creatures and passages --------------------------------------------------------------------------------------------

-- { [subarea id] = { { race, occurrence } } }, built from the spawns of the map and from the raids
local subareaCreatures

function CyclopediaMap.getSubareaCreatures()
	if subareaCreatures then
		return subareaCreatures
	end
	local spawns = Game.getMonsterSpawns()
	if #spawns == 0 then
		return {} -- the map is still loading
	end
	local found = {}
	local function entry(subareaId, race)
		found[subareaId] = found[subareaId] or {}
		found[subareaId][race] = found[subareaId][race] or { spawns = 0, interval = math.huge }
		return found[subareaId][race]
	end
	for _, spawn in ipairs(spawns) do
		local subareaId = CyclopediaMap.subareaAt({ x = spawn[2], y = spawn[3] })
		if subareaId then
			local info = entry(subareaId, spawn[1])
			info.spawns = info.spawns + 1
			info.interval = math.min(info.interval, spawn[5])
		end
	end
	for _, raid in pairs(CyclopediaMap.getRaids()) do
		for _, name in ipairs(raid.monsters) do
			local monsterType = raid.subarea and MonsterType(name)
			-- only the creatures with a page in the Bestiary
			if monsterType and monsterType:raceId() ~= 0 and monsterType:Bestiaryclass() ~= "" then
				entry(raid.subarea, monsterType:raceId())
			end
		end
	end

	subareaCreatures = {}
	for subareaId, races in pairs(found) do
		local list = {}
		for race, info in pairs(races) do
			local occurrence = CyclopediaMap.OCCURRENCE_COMMON
			if info.spawns == 0 then
				occurrence = CyclopediaMap.OCCURRENCE_VARYING -- ASSUMED(15.40): it only comes with raids
			elseif info.spawns == 1 or info.interval >= CyclopediaMap.RARE_INTERVAL then
				occurrence = CyclopediaMap.OCCURRENCE_RARE
			end
			list[#list + 1] = { race = race, occurrence = occurrence }
		end
		table.sort(list, function(a, b)
			return a.race < b.race
		end)
		subareaCreatures[subareaId] = list
	end
	return subareaCreatures
end

-- the creatures of the subareas of a fully discovered area, in one message
local function sendAreaCreatures(player, areaId)
	local creatures = CyclopediaMap.getSubareaCreatures()
	local list = {}
	for _, id in ipairs(explorableChildren[areaId] or {}) do
		local entry = { subarea = id, creatures = {} }
		for _, creature in ipairs(creatures[id] or {}) do
			if #entry.creatures == 255 then
				break
			end
			entry.creatures[#entry.creatures + 1] = {
				race = creature.race,
				known = (player:getBestiaryKillCount(creature.race) or 0) > 0,
				occurrence = creature.occurrence,
			}
		end
		list[#list + 1] = entry
	end
	CyclopediaMap.sendSubareaCreatures(player, list)
end

local function sendAreaPassages(player, areaId)
	for _, passage in ipairs(CyclopediaMapPassages) do
		local position = Position(passage[1], passage[2], passage[3])
		local subareaId = CyclopediaMap.subareaAt(position)
		if subareaId and subareas[subareaId].parent == areaId then
			local targets = {}
			for i = 4, #passage do
				targets[#targets + 1] = passage[i]
			end
			CyclopediaMap.sendPassage(player, position, targets)
		end
	end
end

-- what an area shows from 70% and from 100% on
local function sendAreaRewards(player, areaId, completed)
	local grade = CyclopediaMap.gradeOf(CyclopediaMap.areaPercent(areaId, completed))
	if grade >= CyclopediaMap.GRADE_TWO then
		sendAreaPassages(player, areaId)
	end
	if grade == CyclopediaMap.GRADE_FULLY_EXPLORED then
		sendAreaCreatures(player, areaId)
	end
end

-- exploration ------------------------------------------------------------------------------------------------------

local function isFreeSpot(position)
	local tile = Tile(position)
	if not tile or not tile:isWalkable(true, false, true, true) then
		return false
	end
	return not tile:hasFlag(TILESTATE_TELEPORT)
end

-- points of interest at random free tiles of the subarea
local function generatePoints(subareaId)
	local sub = subareas[subareaId]
	local points, used = {}, {}
	local tries = 0
	while #points < CyclopediaMap.POINTS_PER_SUBAREA and tries < 2000 do
		tries = tries + 1
		local rect = sub.rects[math.random(#sub.rects)]
		local x = rect[1] + math.random(0, rect[4] - 1)
		local y = rect[2] + math.random(0, rect[5] - 1)
		local key = x .. ":" .. y
		if not used[key] and CyclopediaMap.subareaAt({ x = x, y = y }) == subareaId and isFreeSpot(Position(x, y, rect[3])) then
			used[key] = true
			points[#points + 1] = { x = x, y = y, z = rect[3], found = false }
		end
	end
	return points
end

-- 15.30: every subarea is active, without "Start Discovering". The points appear at the first visit
local function enterSubarea(player, subareaId)
	if not CyclopediaMap.isDiscoverable(subareaId) or CyclopediaMap.getCompleted(player)[subareaId] then
		return
	end
	if #CyclopediaMap.getPoints(player, subareaId) == 0 then
		local points = generatePoints(subareaId)
		if #points == 0 then
			return
		end
		setPoints(player, subareaId, points)
	end
	if CyclopediaMap.getExploring(player) ~= subareaId then
		setExploring(player, subareaId)
	end
	CyclopediaMap.sendSubarea(player, subareaId)
end

-- "Reset Points of Interest": new points, none of them found
function CyclopediaMap.resetPoints(player, subareaId)
	if not CyclopediaMap.isDiscoverable(subareaId) or CyclopediaMap.getCompleted(player)[subareaId] then
		return false
	end
	local points = generatePoints(subareaId)
	if #points == 0 then
		return false
	end
	setPoints(player, subareaId, points)
	CyclopediaMap.sendSubarea(player, subareaId)
	return true
end

-- the bonus works only inside the discovered areas
local function updateSpeed(player, subareaId)
	local id = player:getId()
	local speed = 0
	if subareas[subareaId] then
		local discovered, count = discoveredAreas(player)
		if discovered[subareas[subareaId].parent] then
			speed = CyclopediaMap.speedBonus(count)
		end
	end
	local current = appliedSpeed[id] or 0
	if speed ~= current then
		player:changeSpeed(speed - current)
		appliedSpeed[id] = speed ~= 0 and speed or nil
	end
end

local function completeSubarea(player, subareaId)
	local completed = CyclopediaMap.getCompleted(player)
	local areaId = subareas[subareaId].parent
	completed[subareaId] = true
	setCompleted(player, completed)
	setExploring(player, 0)
	kv(player):remove("points-" .. subareaId)
	CyclopediaMap.sendSubarea(player, subareaId)
	CyclopediaMap.sendDiscoveryData(player)

	-- info banners (0x75): the subarea, and the area once none of its subareas is left
	player:sendGameEvent(GAME_EVENT_SUBAREA_UNLOCKED, subareaId)
	if CyclopediaMap.areaPercent(areaId, completed) == 100 then
		player:sendGameEvent(GAME_EVENT_AREA_UNLOCKED, areaId)
		local _, count = discoveredAreas(player)
		CyclopediaMap.sendExplorationReward(player, CyclopediaMap.speedBonus(count))
		updateSpeed(player, lastSubarea[player:getId()] or 0)
		CyclopediaMap.sendRaidNotices(player)
	end
	sendAreaRewards(player, areaId, completed)
end

-- called by the player think event: current area and points of interest reached
function CyclopediaMap.onPlayerThink(player)
	local position = player:getPosition()
	local subareaId = CyclopediaMap.subareaAt(position) or 0
	if lastSubarea[player:getId()] ~= subareaId then
		lastSubarea[player:getId()] = subareaId
		CyclopediaMap.sendCurrentArea(player, subareaId)
		updateSpeed(player, subareaId)
		enterSubarea(player, subareaId)
	end

	if subareaId == 0 or CyclopediaMap.getExploring(player) ~= subareaId then
		return
	end
	local points = CyclopediaMap.getPoints(player, subareaId)
	local changed, remaining = false, 0
	for _, p in ipairs(points) do
		if not p.found then
			if p.z == position.z and math.abs(p.x - position.x) <= CyclopediaMap.FIND_RANGE and math.abs(p.y - position.y) <= CyclopediaMap.FIND_RANGE then
				p.found = true
				changed = true
			else
				remaining = remaining + 1
			end
		end
	end
	if not changed then
		return
	end
	if remaining == 0 then
		completeSubarea(player, subareaId)
	else
		setPoints(player, subareaId, points)
		CyclopediaMap.sendSubarea(player, subareaId)
	end
end

function CyclopediaMap.onLogin(player)
	-- the speed of the character starts again at each login
	lastSubarea[player:getId()] = nil
	appliedSpeed[player:getId()] = nil
	convertOldPoints(player)
	CyclopediaMap.sendDiscoveryData(player)
	CyclopediaMap.sendDonationList(player)

	local completed = CyclopediaMap.getCompleted(player)
	for areaId in pairs(areas) do
		sendAreaRewards(player, areaId, completed)
	end
	local _, count = discoveredAreas(player)
	CyclopediaMap.sendExplorationReward(player, CyclopediaMap.speedBonus(count))
	CyclopediaMap.sendActiveRaids(player)
	CyclopediaMap.sendRaidNotices(player)
end

function CyclopediaMap.onLogout(player)
	lastSubarea[player:getId()] = nil
	appliedSpeed[player:getId()] = nil
end

-- raids ------------------------------------------------------------------------------------------------------------
-- The map shows the raids that are running. Who has fully discovered the area is told about its raids of the next hour
-- and, 15 minutes before, about the exact subarea.

-- starts known by other scripts (raids_schedule.lua): { [raid name] = os.time() of the start }
local scheduledRaids = {}
-- raids on the map now: { [raid name] = { position, ends } }
local activeRaids = {}
-- last numbers sent: { area = { [id] = n }, subarea = { [id] = n } }
local notices = { area = {}, subarea = {} }
local raidPlaces = {}

function CyclopediaMap.scheduleRaid(name, startTime)
	scheduledRaids[name] = startTime
end

-- position of a Lua raid: the one of its zone nearest to the centre
local function zonePosition(zone)
	local positions = zone and zone:getPositions() or {}
	if #positions == 0 then
		return nil
	end
	local x, y = 0, 0
	for _, position in ipairs(positions) do
		x, y = x + position.x, y + position.y
	end
	x, y = x / #positions, y / #positions
	local best, distance
	for _, position in ipairs(positions) do
		local current = (position.x - x) ^ 2 + (position.y - y) ^ 2
		if not distance or current < distance then
			best, distance = position, current
		end
	end
	return best
end

-- every raid: { [name] = { position, subarea, area, monsters, running, startsAt } }
function CyclopediaMap.getRaids()
	local raids, now = {}, os.time()
	for _, raid in ipairs(Game.getRaids()) do
		local info = { monsters = {}, running = raid.running }
		for _, spawn in ipairs(raid.spawns) do
			info.monsters[#info.monsters + 1] = spawn.name
			info.position = info.position or spawn.position
		end
		info.startsAt = raid.startsIn and now + raid.startsIn
		raids[raid.name] = info
	end
	for name, raid in pairs(Raid.registry) do
		if raidPlaces[name] == nil then
			raidPlaces[name] = zonePosition(raid:getZone()) or false
		end
		raids[name] = {
			monsters = raid.monsterNames or {},
			position = raidPlaces[name] or nil,
			running = raid.currentStage ~= Encounter.unstarted,
			startsAt = raid:getPlannedStart(),
		}
	end
	for name, raid in pairs(raids) do
		raid.startsAt = raid.startsAt or scheduledRaids[name]
		raid.subarea = raid.position and CyclopediaMap.subareaAt(raid.position)
		raid.area = raid.subarea and subareas[raid.subarea].parent
	end
	return raids
end

function CyclopediaMap.sendActiveRaids(player)
	for _, raid in pairs(activeRaids) do
		CyclopediaMap.sendActiveRaid(player, raid.position, CyclopediaMap.RAID_ADD)
	end
end

-- all the notices that this player can see
function CyclopediaMap.sendRaidNotices(player)
	local discovered = discoveredAreas(player)
	for areaId, count in pairs(notices.area) do
		if discovered[areaId] then
			CyclopediaMap.sendImminentRaids(player, areaId, count, false)
		end
	end
	for subareaId, count in pairs(notices.subarea) do
		if discovered[subareas[subareaId].parent] then
			CyclopediaMap.sendImminentRaids(player, subareaId, count, true)
		end
	end
end

local function updateActiveRaids(raids, now)
	local changes = {}
	for name, raid in pairs(raids) do
		if raid.running and raid.position then
			if not activeRaids[name] then
				activeRaids[name] = { position = raid.position }
				changes[#changes + 1] = { raid.position, CyclopediaMap.RAID_ADD }
			end
			activeRaids[name].ends = now + CyclopediaMap.RAID_ACTIVE_TIME
		end
	end
	for name, raid in pairs(activeRaids) do
		if raid.ends <= now then
			activeRaids[name] = nil
			changes[#changes + 1] = { raid.position, CyclopediaMap.RAID_REMOVE }
		end
	end
	for _, change in ipairs(changes) do
		for _, player in ipairs(Game.getPlayers()) do
			CyclopediaMap.sendActiveRaid(player, change[1], change[2])
		end
	end
end

-- raids of the next hour by area, and of the next 15 minutes by subarea
local function countNotices(raids, now)
	local counts = { area = {}, subarea = {} }
	for _, raid in pairs(raids) do
		local left = raid.startsAt and raid.area and not raid.running and raid.startsAt - now
		if left and left <= CyclopediaMap.RAID_AREA_NOTICE and left > 0 then
			counts.area[raid.area] = (counts.area[raid.area] or 0) + 1
			if left <= CyclopediaMap.RAID_SUBAREA_NOTICE then
				counts.subarea[raid.subarea] = (counts.subarea[raid.subarea] or 0) + 1
			end
		end
	end
	return counts
end

-- called every few seconds: raids that started or ended and notices that changed
function CyclopediaMap.updateRaids()
	local raids, now = CyclopediaMap.getRaids(), os.time()
	updateActiveRaids(raids, now)

	local counts = countNotices(raids, now)
	local changes = {}
	for _, kind in ipairs({ "area", "subarea" }) do
		for id, count in pairs(counts[kind]) do
			if notices[kind][id] ~= count then
				changes[#changes + 1] = { id = id, count = count, subarea = kind == "subarea" }
			end
		end
		for id in pairs(notices[kind]) do
			if not counts[kind][id] then
				changes[#changes + 1] = { id = id, count = 0, subarea = kind == "subarea" }
			end
		end
	end
	notices = counts
	if #changes == 0 then
		return
	end
	for _, player in ipairs(Game.getPlayers()) do
		local discovered = discoveredAreas(player)
		for _, change in ipairs(changes) do
			if discovered[change.subarea and subareas[change.id].parent or change.id] then
				CyclopediaMap.sendImminentRaids(player, change.id, change.count, change.subarea)
			end
		end
	end
end

-- Improved Respawn Rate --------------------------------------------------------------------------------------------
-- One area wins with the gold donated (the highest total, from the threshold on) and, by chance, one more is picked at
-- random. Both last until the next server save. An improved area takes no donation and cannot be picked again, so it
-- never repeats on the next day. The gold of the areas that did not win stays for the following days.

local function globalKV()
	return KV.scoped(CyclopediaMap.KV_SCOPE)
end

local function canImproveRespawn(areaId)
	local area = areas[areaId]
	return area ~= nil and area.flag == 0 and explorableChildren[areaId] ~= nil
end

local function sortedRespawnAreas()
	local ids = {}
	for id in pairs(areas) do
		if canImproveRespawn(id) then
			ids[#ids + 1] = id
		end
	end
	table.sort(ids)
	return ids
end

function CyclopediaMap.getDonated(areaId)
	return tonumber(globalKV():get("donated-" .. areaId)) or 0
end

-- areas improved now: { [area id] = true }
function CyclopediaMap.getImprovedAreas()
	local set = {}
	for _, id in ipairs(splitNumbers(globalKV():get("improved"))) do
		set[id] = true
	end
	return set
end

-- number of the day that began at the last server save
function CyclopediaMap.serverSaveDay(now)
	now = now or os.time()
	local hour, minute, second = configManager.getString(configKeys.GLOBAL_SERVER_SAVE_TIME):match("(%d+):(%d+):?(%d*)")
	local date = os.date("*t", now - (tonumber(hour) or 6) * 3600 - (tonumber(minute) or 0) * 60 - (tonumber(second) or 0))
	return date.year * 10000 + date.month * 100 + date.day
end

-- picks the areas of the new day; previous = areas improved on the day that ended
function CyclopediaMap.pickImprovedAreas(previous)
	local winner, highest
	local candidates = {}
	for _, id in ipairs(sortedRespawnAreas()) do
		if not previous[id] then
			candidates[#candidates + 1] = id
			local donated = CyclopediaMap.getDonated(id)
			if donated >= CyclopediaMap.DONATION_THRESHOLD and (not highest or donated > highest) then
				winner, highest = id, donated
			end
		end
	end

	local picked = {}
	if winner then
		picked[#picked + 1] = winner
		globalKV():set("donated-" .. winner, 0)
		for index, id in ipairs(candidates) do
			if id == winner then
				table.remove(candidates, index)
				break
			end
		end
	end
	if #candidates > 0 and math.random(100) <= CyclopediaMap.RANDOM_AREA_CHANCE then
		picked[#picked + 1] = candidates[math.random(#candidates)]
	end
	return picked
end

-- tells the spawns which rectangles of the map are improved
function CyclopediaMap.applyImprovedAreas()
	local improved = CyclopediaMap.getImprovedAreas()
	local rects, names = {}, {}
	if next(improved) then
		for _, sub in pairs(subareas) do
			for _, rect in ipairs(sub.rects or {}) do
				rects[#rects + 1] = { rect[1], rect[2], rect[3], rect[4], rect[5], improved[sub.parent] == true }
			end
		end
		for id in pairs(improved) do
			names[#names + 1] = areas[id] and areas[id].name or tostring(id)
		end
	end
	local spawns = Game.setRespawnAreas(rects)
	if #names > 0 then
		logger.info("Improved Respawn Rate: {} ({} spawns)", table.concat(names, ", "), spawns)
	end
end

-- called at startup and every minute: changes the areas once per server save
function CyclopediaMap.updateImprovedAreas()
	local day = CyclopediaMap.serverSaveDay()
	if tonumber(globalKV():get("day")) == day then
		return false
	end
	globalKV():set("day", day)
	globalKV():set("improved", table.concat(CyclopediaMap.pickImprovedAreas(CyclopediaMap.getImprovedAreas()), ","))
	return true
end

function CyclopediaMap.sendDonationList(player)
	local improved = CyclopediaMap.getImprovedAreas()
	local list = {}
	for _, id in ipairs(sortedRespawnAreas()) do
		list[#list + 1] = { area = id, won = improved[id] == true, donated = CyclopediaMap.getDonated(id) }
	end
	CyclopediaMap.sendDonations(player, CyclopediaMap.DONATION_THRESHOLD, list)
end

function CyclopediaMap.donate(player, areaId, amount)
	if amount <= 0 or not canImproveRespawn(areaId) then
		return false
	end
	if CyclopediaMap.getImprovedAreas()[areaId] then
		player:sendTextMessage(MESSAGE_FAILURE, "This area already has the Improved Respawn Rate.")
		return false
	end
	if not player:removeMoneyBank(amount) then
		player:sendTextMessage(MESSAGE_FAILURE, "You do not have enough gold.")
		return false
	end
	globalKV():set("donated-" .. areaId, CyclopediaMap.getDonated(areaId) + amount)
	logger.info("[CyclopediaMap] {} donated {} gold to {}", player:getName(), amount, areas[areaId].name)
	for _, online in ipairs(Game.getPlayers()) do
		CyclopediaMap.sendDonationList(online)
	end
	return true
end

-- 0xDB: u8 action, then u16 (0 and 2) or u16 + u32 (1)  (15.40 client.exe 0x140687a10)
function CyclopediaMap.parseAction(player, msg)
	local action = msg:getByte()
	if action == CyclopediaMap.ACTION_RESET_POINTS then
		CyclopediaMap.resetPoints(player, msg:getU16())
	elseif action == CyclopediaMap.ACTION_GET_PROGRESS then
		local subareaId = msg:getU16()
		if subareas[subareaId] then
			CyclopediaMap.sendSubarea(player, subareaId)
		end
	elseif action == CyclopediaMap.ACTION_DONATE then
		local areaId = msg:getU16()
		CyclopediaMap.donate(player, areaId, msg:getU32())
	end
end
