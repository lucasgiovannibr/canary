-- Titles by kill and by quest, and the Goshnar's Taint score (data/libs/systems/title_rules.lua).
--   luajit tests/lua/test_title_rules.lua   (from the root of the server)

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

CONST_SLOT_HEAD, CONST_SLOT_ARMOR, CONST_SLOT_LEGS, CONST_SLOT_FEET = 1, 4, 7, 8
local queries = {}
db = {
	asyncQuery = function(query)
		queries[#queries + 1] = query
	end,
}
dofile("data/libs/systems/title_rules.lua")

local QUEST_LOG = 500
Storage = { Quest = { U8_5 = { HotCuisineQuest = { QuestLog = QUEST_LOG } } } }
dofile("data-otservbr-global/scripts/quests/quest_titles.lua")

local function newPlayer(items, storages)
	return {
		titles = {},
		getGuid = function()
			return 77
		end,
		getSlotItem = function(_, slot)
			local id = (items or {})[slot]
			return id and {
				getId = function()
					return id
				end,
			}
		end,
		getStorageValue = function(_, key)
			return (storages or {})[key] or -1
		end,
		addTitle = function(self, id)
			self.titles[id] = true
		end,
	}
end
local function monster(name, summon)
	return {
		getName = function()
			return name
		end,
		getMaster = function()
			return summon
		end,
	}
end

test("Goshnar's Taint: 1 point for an aspect, 10 for the last boss", function()
	local player = newPlayer()
	for _, name in ipairs({ "Malice", "Hatred", "Spite", "Cruelty", "Greed" }) do
		queries = {}
		TitleRules.onKill(player, monster("Goshnar's " .. name))
		eq(queries[1], "UPDATE `players` SET `goshnar_taint` = `goshnar_taint` + 1 WHERE `id` = 77")
	end
	queries = {}
	TitleRules.onKill(player, monster("Goshnar's Megalomania"))
	eq(queries[1], "UPDATE `players` SET `goshnar_taint` = `goshnar_taint` + 10 WHERE `id` = 77")
	queries = {}
	TitleRules.onKill(player, monster("Rat"))
	TitleRules.onKill(player, monster("Goshnar's Greed", {}))
	eq(#queries, 0)
end)
test("Challenger of the Iks: only in the whole attire", function()
	local attire = { [1] = 40532, [4] = 40533, [7] = 40531, [8] = 40534 }
	local player = newPlayer(attire)
	TitleRules.onKill(player, monster("Iks Aucar"))
	eq(player.titles[79], nil)
	TitleRules.onKill(player, monster("Ahau"))
	eq(player.titles[79], true)
	for slot in pairs(attire) do
		local partial = {}
		for key, id in pairs(attire) do
			partial[key] = key ~= slot and id or nil
		end
		player = newPlayer(partial)
		TitleRules.onKill(player, monster("Ahau"))
		eq(player.titles[79], nil)
	end
end)
test("Chompmeister: with the last dish, or at the login of who had finished", function()
	local player = newPlayer()
	TitleRules.onStorageUpdate(player, QUEST_LOG, 15)
	TitleRules.onStorageUpdate(player, QUEST_LOG + 1, 16)
	eq(player.titles[83], nil)
	TitleRules.onStorageUpdate(player, QUEST_LOG, 16)
	eq(player.titles[83], true)
	player = newPlayer(nil, { [QUEST_LOG] = 15 })
	TitleRules.onLogin(player)
	eq(player.titles[83], nil)
	player = newPlayer(nil, { [QUEST_LOG] = 16 })
	TitleRules.onLogin(player)
	eq(player.titles[83], true)
end)
test("the free quests do not give titles", function()
	local player = newPlayer()
	QuestBannersMuted = true
	TitleRules.onStorageUpdate(player, QUEST_LOG, 16)
	QuestBannersMuted = false
	eq(player.titles[83], nil)
end)

print(string.format("title rules: %d passed, %d failed", passed, failed))
if failed > 0 then
	os.exit(1)
end
