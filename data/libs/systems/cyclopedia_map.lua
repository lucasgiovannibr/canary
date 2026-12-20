-- Cyclopedia Map (0xDD server -> client, 0xDB client -> server).
-- Byte layouts are the official ones, read from 15.40 (client.exe): 0xDD reader 0x1406693f0, 0xDB writer 0x140687a10
-- The reader also takes a position (u16 x, u16 y, u8 z) through a second reader in subtypes 0, 2, 5 (per entry) and 6.
-- Subtype 10 exists and reads a u16 like 0xB.
-- What each field means is not in the client: the names below are ASSUMED(15.40).
--
-- The OTClient reads the same bytes in modules/game_cyclopedia/tab/map/map.lua (Cyclopedia.readMapData).
-- Exploration state lives in the player KV (scope "cyclopedia-map"); there is no table in the database.
-- The donations and the Improved Respawn Rate follow the published rules (see the section below).
-- Raids, passages, creatures of a subarea and the speed bonus have no official rule or data here:
-- their senders exist (same layout as the client reads) but nothing calls them.

if not CyclopediaMapAreas then
	dofile(CORE_DIRECTORY .. "/modules/scripts/cyclopedia_map/areas_data.lua")
end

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
	DATA_CURRENT_AREA = 10, -- ASSUMED(15.40): area where the player stands
	DATA_EXPLORING_SUBAREA = 11, -- ASSUMED(15.40): subarea being discovered (controller.currentExploringSubAreaID)

	-- 0xDB first byte, 15.40 (client.exe)
	ACTION_START_DISCOVERING = 0, -- u16 subarea  ASSUMED(15.40): "Start Discovering"
	ACTION_DONATE = 1, -- u16 area, u32 gold (CyclopediaMapDialog.qml donateMoneyForArea(areaID, amount))
	ACTION_RESET_POINTS = 2, -- u16 subarea  ASSUMED(15.40): "Reset Points of Interest"

	-- ASSUMED(15.40): the client comment counts 7 points of interest per subarea; no official number found
	POINTS_PER_SUBAREA = 7,
	-- ASSUMED(15.40): a point counts as found when the player stands on it or next to it
	FIND_RANGE = 1,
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

local function insideRect(rect, pos)
	return pos.z == rect[3] and pos.x >= rect[1] and pos.x < rect[1] + rect[4] and pos.y >= rect[2] and pos.y < rect[2] + rect[5]
end

function CyclopediaMap.isDiscoverable(subareaId)
	local sub = subareas[subareaId]
	if not sub or not sub.rects then
		return false
	end
	local area = areas[sub.parent]
	return area ~= nil and area.flag == 0
end

-- smallest picture rectangle that contains the position (as CyclopediaMapData.subareaAt in the client)
function CyclopediaMap.subareaAt(pos)
	local best, bestSize
	for id, sub in pairs(subareas) do
		if sub.rects then
			for _, rect in ipairs(sub.rects) do
				local size = rect[4] * rect[5]
				if (not bestSize or size < bestSize) and insideRect(rect, pos) then
					best, bestSize = id, size
				end
			end
		end
	end
	return best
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

-- points of interest of the subarea being discovered: { x, y, z, found }
function CyclopediaMap.getPoints(player)
	local points = {}
	for entry in string.gmatch(kv(player):get("points") or "", "[^;]+") do
		local v = splitNumbers(entry)
		if #v == 4 then
			points[#points + 1] = { x = v[1], y = v[2], z = v[3], found = v[4] == 1 }
		end
	end
	return points
end

local function setExploring(player, subareaId, points)
	local parts = {}
	for _, p in ipairs(points or {}) do
		parts[#parts + 1] = string.format("%d,%d,%d,%d", p.x, p.y, p.z, p.found and 1 or 0)
	end
	kv(player):set("exploring", subareaId)
	kv(player):set("points", table.concat(parts, ";"))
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

-- senders: same order and sizes as Cyclopedia.readMapData in the OTClient --------------------------------------------

local function newMessage(subtype)
	local msg = NetworkMessage()
	msg:addByte(CyclopediaMap.OPCODE_DATA)
	msg:addByte(subtype)
	return msg
end

-- 1: u16 n x {u16 area, u8, u8 percent}, u16 n x u16, u16 n x u16  (15.40 client.exe)
-- ASSUMED(15.40): the u8 after the area is unknown (sent 0); the percent is divided by 100 in the client;
-- first list = complete subareas, second list = subareas that cannot be discovered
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

	local completeList, lockedList = {}, {}
	for id, sub in pairs(subareas) do
		if sub.rects then
			if completed[id] then
				completeList[#completeList + 1] = id
			elseif not CyclopediaMap.isDiscoverable(id) then
				lockedList[#lockedList + 1] = id
			end
		end
	end
	table.sort(completeList)
	table.sort(lockedList)

	local msg = newMessage(CyclopediaMap.DATA_DISCOVERY)
	msg:addU16(#areaIds)
	for _, id in ipairs(areaIds) do
		msg:addU16(id)
		msg:addByte(0)
		msg:addByte(CyclopediaMap.areaPercent(id, completed))
	end
	msg:addU16(#completeList)
	for _, id in ipairs(completeList) do
		msg:addU16(id)
	end
	msg:addU16(#lockedList)
	for _, id in ipairs(lockedList) do
		msg:addU16(id)
	end
	msg:sendToPlayer(player)
end

-- 2: position, u8  (15.40 client.exe)  ASSUMED(15.40): raid position and kind
function CyclopediaMap.sendActiveRaid(player, position, kind)
	if not CyclopediaMap.isSupported(player) then
		return
	end
	local msg = newMessage(CyclopediaMap.DATA_ACTIVE_RAID)
	msg:addPosition(position)
	msg:addByte(kind or 0)
	msg:sendToPlayer(player)
end

-- 3 and 4: u16 + u8  (15.40 client.exe)  ASSUMED(15.40): area (3) or subarea (4) and its number of imminent raids
function CyclopediaMap.sendImminentRaids(player, id, count, subarea)
	if not CyclopediaMap.isSupported(player) then
		return
	end
	local msg = newMessage(subarea and CyclopediaMap.DATA_IMMINENT_RAID_SUBAREA or CyclopediaMap.DATA_IMMINENT_RAID_AREA)
	msg:addU16(id)
	msg:addByte(count)
	msg:sendToPlayer(player)
end

-- 5: u16, bool, u8, u8 n x {position, u8}  (15.40 client.exe)
-- ASSUMED(15.40): subarea, complete, number of points of interest, then the points found (position, u8 kind = 0)
function CyclopediaMap.sendSubarea(player, subareaId)
	if not CyclopediaMap.isSupported(player) then
		return
	end
	local completed = CyclopediaMap.getCompleted(player)[subareaId] == true
	local found = {}
	local total = 0
	if not completed and CyclopediaMap.getExploring(player) == subareaId then
		local points = CyclopediaMap.getPoints(player)
		total = #points
		for _, p in ipairs(points) do
			if p.found then
				found[#found + 1] = p
			end
		end
	elseif completed then
		total = CyclopediaMap.POINTS_PER_SUBAREA
	end

	local msg = newMessage(CyclopediaMap.DATA_SUBAREA)
	msg:addU16(subareaId)
	msg:addByte(completed and 1 or 0)
	msg:addByte(total)
	msg:addByte(#found)
	for _, p in ipairs(found) do
		msg:addPosition(Position(p.x, p.y, p.z))
		msg:addByte(0)
	end
	msg:sendToPlayer(player)
end

-- 6: position, u8 n x u16  (15.40 client.exe)  ASSUMED(15.40): passage and the subareas it leads to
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

-- 7: u8 n x {u16, u8 n x {u16, bool, u8}}  (15.40 client.exe)
-- ASSUMED(15.40): subarea, then {race id, bool, occurrence 0 common / 1 varying / 2 rare}
-- list = { { subarea = id, creatures = { { race = id, flag = bool, occurrence = n } } } }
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
			msg:addByte(creature.flag and 1 or 0)
			msg:addByte(creature.occurrence or 0)
		end
	end
	msg:sendToPlayer(player)
end

-- 8: u16 + bool  (15.40 client.exe)  ASSUMED(15.40): race id and whether it is known in the Bestiary
function CyclopediaMap.sendCreatureBestiary(player, raceId, known)
	if not CyclopediaMap.isSupported(player) then
		return
	end
	local msg = newMessage(CyclopediaMap.DATA_CREATURE_BESTIARY)
	msg:addU16(raceId)
	msg:addByte(known and 1 or 0)
	msg:sendToPlayer(player)
end

-- 9: u64, u8 n x {u16, bool, u64}  (15.40 client.exe)
-- ASSUMED(15.40): gold needed for the Improved Respawn Rate, then {area, improved respawn won, gold donated}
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

-- 10 and 11: u16  (15.40 client.exe)
function CyclopediaMap.sendCurrentArea(player, subareaId)
	if not CyclopediaMap.isSupported(player) then
		return
	end
	local msg = newMessage(CyclopediaMap.DATA_CURRENT_AREA)
	msg:addU16(subareaId or 0)
	msg:sendToPlayer(player)
end

function CyclopediaMap.sendExploringSubarea(player)
	if not CyclopediaMap.isSupported(player) then
		return
	end
	local msg = newMessage(CyclopediaMap.DATA_EXPLORING_SUBAREA)
	msg:addU16(CyclopediaMap.getExploring(player))
	msg:sendToPlayer(player)
end

-- exploration ------------------------------------------------------------------------------------------------------

local function isFreeSpot(position)
	local tile = Tile(position)
	if not tile or not tile:isWalkable(true, false, true, true) then
		return false
	end
	return not tile:hasFlag(TILESTATE_TELEPORT)
end

-- points of interest at random free tiles of the subarea rectangles
local function generatePoints(subareaId)
	local sub = subareas[subareaId]
	local points, used = {}, {}
	local tries = 0
	while #points < CyclopediaMap.POINTS_PER_SUBAREA and tries < 400 do
		tries = tries + 1
		local rect = sub.rects[math.random(#sub.rects)]
		local x = rect[1] + math.random(0, rect[4] - 1)
		local y = rect[2] + math.random(0, rect[5] - 1)
		local key = x .. ":" .. y
		if not used[key] and isFreeSpot(Position(x, y, rect[3])) then
			used[key] = true
			points[#points + 1] = { x = x, y = y, z = rect[3], found = false }
		end
	end
	return points
end

-- "Start Discovering" and "Reset Points of Interest": new points for the subarea; the points of the subarea
-- discovered before are dropped (client.en.qm: "Careful, this will reset all points of interest ...")
function CyclopediaMap.startDiscovering(player, subareaId)
	if not CyclopediaMap.isDiscoverable(subareaId) or CyclopediaMap.getCompleted(player)[subareaId] then
		return false
	end
	local points = generatePoints(subareaId)
	if #points == 0 then
		return false
	end
	local previous = CyclopediaMap.getExploring(player)
	setExploring(player, subareaId, points)
	CyclopediaMap.sendExploringSubarea(player)
	CyclopediaMap.sendSubarea(player, subareaId)
	-- the points of the subarea explored before are dropped: send it again (total 0, no point) so the client
	-- stops showing it in progress
	if previous ~= 0 and previous ~= subareaId then
		CyclopediaMap.sendSubarea(player, previous)
	end
	return true
end

local function completeSubarea(player, subareaId)
	local completed = CyclopediaMap.getCompleted(player)
	completed[subareaId] = true
	setCompleted(player, completed)
	setExploring(player, 0, nil)
	CyclopediaMap.sendSubarea(player, subareaId)
	CyclopediaMap.sendExploringSubarea(player)
	CyclopediaMap.sendDiscoveryData(player)

	-- info banners (0x75): the subarea, and the area once none of its subareas is left
	player:sendGameEvent(GAME_EVENT_SUBAREA_UNLOCKED, subareaId)
	local areaId = subareas[subareaId] and subareas[subareaId].parent
	if areaId and CyclopediaMap.areaPercent(areaId, completed) == 100 then
		player:sendGameEvent(GAME_EVENT_AREA_UNLOCKED, areaId)
	end
end

-- called by the player think event: current area and points of interest reached
function CyclopediaMap.onPlayerThink(player)
	local position = player:getPosition()
	local subareaId = CyclopediaMap.subareaAt(position) or 0
	if lastSubarea[player:getId()] ~= subareaId then
		lastSubarea[player:getId()] = subareaId
		CyclopediaMap.sendCurrentArea(player, subareaId)
	end

	local exploring = CyclopediaMap.getExploring(player)
	if exploring == 0 then
		return
	end
	local points = CyclopediaMap.getPoints(player)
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
		completeSubarea(player, exploring)
	else
		setExploring(player, exploring, points)
		CyclopediaMap.sendSubarea(player, exploring)
	end
end

function CyclopediaMap.onLogin(player)
	lastSubarea[player:getId()] = nil
	CyclopediaMap.sendDiscoveryData(player)
	CyclopediaMap.sendDonationList(player)
	CyclopediaMap.sendExploringSubarea(player)
	local exploring = CyclopediaMap.getExploring(player)
	if exploring ~= 0 then
		CyclopediaMap.sendSubarea(player, exploring)
	end
end

function CyclopediaMap.onLogout(player)
	lastSubarea[player:getId()] = nil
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
	if action == CyclopediaMap.ACTION_START_DISCOVERING or action == CyclopediaMap.ACTION_RESET_POINTS then
		CyclopediaMap.startDiscovering(player, msg:getU16())
	elseif action == CyclopediaMap.ACTION_DONATE then
		local areaId = msg:getU16()
		CyclopediaMap.donate(player, areaId, msg:getU32())
	end
end
