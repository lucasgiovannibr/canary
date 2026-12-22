-- Info banners (0x75) of quests and of the Cyclopedia map, and the creature lists sent to the OTClient.
--   luajit tests/lua/test_info_banners.lua   (from the root of the server)

local passed, failed = 0, 0
local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then
		passed = passed + 1
	else
		failed = failed + 1
		print("FAIL: " .. name .. "\n      " .. tostring(err))
	end
end
local function eq(actual, expected)
	if actual ~= expected then
		error("expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
	end
end

GAME_EVENT_QUEST, GAME_EVENT_SUBAREA_UNLOCKED, GAME_EVENT_AREA_UNLOCKED = 8, 15, 16

-- only the two functions of the banners are taken from quests.lua: the rest needs the server
local source = assert(io.open("data/libs/functions/quests.lua", "rb")):read("*a")
local function piece(from, to)
	local first = assert(source:find(from, 1, true), from)
	return source:sub(first, assert(source:find(to, first, true), to) - 1)
end
Player = {}
Quests = {
	{ name = "Single", startStorageId = 10, startStorageValue = 1, missions = { { storageId = 11, startValue = 1, endValue = 3 } } },
	{ name = "Ended", startStorageId = 20, startStorageValue = 1, endStorageId = 21, endStorageValue = 5, missions = {} },
	{ name = "NoMission", startStorageId = 30, startStorageValue = 1, missions = {} },
	{ name = "SameStorage", startStorageId = 40, startStorageValue = 1, missions = { { storageId = 40, startValue = 1, endValue = 2 } } },
}
Game = {
	getQuest = function(id)
		return Quests[id]
	end,
}
assert(loadstring(piece("local function questUsesStorageKey", "local function retryAutoTrackCurrentQuestMissions") .. piece("QuestBannersMuted = false", "function Player.updateStorage")))()

local storages, events = {}, {}
local player = {
	getStorageValue = function(_, key)
		return storages[key] or -1
	end,
	sendGameEvent = function(_, kind, name, completed)
		eq(kind, GAME_EVENT_QUEST)
		events[#events + 1] = name .. (completed and ":completed" or ":started")
	end,
}
local function set(key, value)
	local old = storages[key] or -1
	storages[key] = value
	events = {}
	Player.sendQuestBanners(player, key, value, old)
	return table.concat(events, ",")
end

test("a quest starts once and completes once", function()
	eq(set(10, 1), "Single:started")
	eq(set(10, 1), "")
	eq(set(10, 2), "")
	eq(set(11, 1), "")
	eq(set(11, 3), "Single:completed")
	eq(set(11, 4), "")
end)
test("the end storage decides when there is one", function()
	eq(set(21, 4), "")
	eq(set(20, 1), "Ended:started")
	eq(set(21, 5), "Ended:completed")
end)
test("a quest with nothing to complete only starts", function()
	eq(set(30, 1), "NoMission:started")
end)
test("same storage for the start and the mission", function()
	eq(set(40, 1), "SameStorage:started")
	eq(set(40, 2), "SameStorage:completed")
end)
test("free quests and unrelated storages are silent", function()
	storages = {}
	QuestBannersMuted = true
	eq(set(10, 1), "")
	QuestBannersMuted = false
	eq(set(999, 1), "")
end)

-- Cyclopedia map: the last two subareas of an area
test("map: subarea banner always, area banner with the last one", function()
	local map = assert(io.open("data/libs/systems/cyclopedia_map.lua", "rb")):read("*a")
	local first = assert(map:find("local function completeSubarea", 1, true))
	local body = map:sub(first, assert(map:find("-- called by the player think", first, true)) - 1)
	local sent, done = {}, {}
	local env = {
		GAME_EVENT_SUBAREA_UNLOCKED = 15,
		GAME_EVENT_AREA_UNLOCKED = 16,
		subareas = { [7] = { parent = 2, name = "Seven" }, [8] = { parent = 2, name = "Eight" } },
		setCompleted = function() end,
		setExploring = function() end,
		hidePoints = function() end,
		updateQuestLog = function() end,
		currentPoints = {},
		string = string,
		MESSAGE_EVENT_ADVANCE = 1,
		MESSAGE_GAME_HIGHLIGHT = 2,
		giveRewards = function() end,
		discoveredAreas = function()
			return {}, 1
		end,
		updateSpeed = function() end,
		lastSubarea = {},
		sendAreaRewards = function() end,
		kv = function()
			return { remove = function() end }
		end,
		CyclopediaMap = {
			getCompleted = function()
				return done
			end,
			POINTS_PER_SUBAREA = 5,
			OUTFIT_AREAS = { 10 },
			speedBonus = function()
				return 0
			end,
			sendExplorationReward = function() end,
			sendRaidNotices = function() end,
			areaPercent = function(_, completed)
				return (completed[7] and completed[8]) and 100 or 50
			end,
			sendSubarea = function() end,
			sendExploringSubarea = function() end,
			sendDiscoveryData = function() end,
		},
	}
	local complete = setfenv(assert(loadstring(body .. " return completeSubarea")), env)()
	local explorer = {
		sendTextMessage = function() end,
		getId = function()
			return 1
		end,
		sendGameEvent = function(_, kind, id)
			sent[#sent + 1] = kind .. ":" .. id
		end,
	}
	complete(explorer, 7)
	eq(table.concat(sent, " "), "15:7")
	complete(explorer, 8)
	eq(table.concat(sent, " "), "15:7 15:8 16:2")
end)

print(string.format("info banners: %d passed, %d failed", passed, failed))
if failed > 0 then
	os.exit(1)
end
