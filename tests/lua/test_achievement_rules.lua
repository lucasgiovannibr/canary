-- Achievements of collections and kills (data/libs/systems/achievement_rules.lua).
--   luajit tests/lua/test_achievement_rules.lua   (from the root of the server)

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

local function newKV()
	local kv = { values = {}, scopes = {} }
	function kv:get(key)
		return self.values[key]
	end
	function kv:set(key, value)
		self.values[key] = value
	end
	function kv:scoped(name)
		self.scopes[name] = self.scopes[name] or newKV()
		return self.scopes[name]
	end
	return kv
end

local current
Player = setmetatable({}, {
	__call = function()
		return current
	end,
})
Player.__index = Player
function Player:addOutfit(look, addons)
	self.outfits[look] = math.max(self.outfits[look] or 0, addons or 0)
	return true
end
function Player:addOutfitAddon(look, addon)
	self.outfits[look] = bit.bor(self.outfits[look] or 0, addon)
	return true
end
function Player:addMount(id)
	self.mounts[id] = true
	return true
end
function Player:hasOutfit(look, addons)
	return self.staff or self.outfits[look] ~= nil and bit.band(self.outfits[look], addons) == addons
end
function Player:hasMount(id)
	return self.staff or self.mounts[id] == true
end
function Player:hasAchievement(id)
	return self.got[id] == true
end
function Player:addAchievement(id)
	assert(not self.got[id], "granted twice: " .. tostring(id))
	self.got[id] = true
end
function Player:addAchievementProgress(id, total)
	self.progress[id] = math.min((self.progress[id] or 0) + 1, total)
	if self.progress[id] == total and not self.got[id] then
		self.got[id] = true
	end
end
function Player:kv()
	return self.store
end
function Player:getId()
	return 1
end
function Player:getGroup()
	return {
		getAccess = function()
			return self.staff == true
		end,
	}
end
function Player:getHazardSystemPoints()
	return self.hazard or 0
end
function Player:getTaintLevel()
	return self.taints
end
function Player:getBestiaryKillCount(race)
	return self.bestiary[race] or 0
end
function Player:getStorageValue(key)
	return self.storages[key] or -1
end
function Player:setStorageValue(key, value)
	local old = self:getStorageValue(key)
	self.storages[key] = value
	if value ~= old then
		AchievementRules.onStorageUpdate(self, key)
	end
end
function Player:hasAnimusMastery(name)
	return self.masteries[name] == true
end
local function newPlayer(fields)
	current = setmetatable({ storages = {}, masteries = {}, outfits = {}, mounts = {}, got = {}, progress = {}, bestiary = {}, store = newKV() }, Player)
	for key, value in pairs(fields or {}) do
		current[key] = value
	end
	return current
end
local function count(player)
	local total = 0
	for _ in pairs(player.got) do
		total = total + 1
	end
	return total
end

local types = {}
local function addType(name, race, stars)
	types[name] = {
		name = function()
			return name
		end,
		raceId = function()
			return race
		end,
		BestiarytoKill = function()
			return race > 0 and 1000 or 0
		end,
		BestiaryStars = function()
			return stars
		end,
		Bestiaryrace = function()
			return race == 500 and 2 or 1
		end,
	}
end
for i = 1, 100 do
	addType("Easy " .. i, i, 2)
end
addType("Variant", 1, 2)
addType("Trivial", 500, 1)
function MonsterType(name)
	return types[name]
end
Game = {
	getMonstersByBestiaryStars = function(stars)
		local list = {}
		for _, entry in pairs(types) do
			if entry.BestiaryStars() == stars then
				list[#list + 1] = entry
			end
		end
		return list
	end,
}
local events = {}
function addEvent(fn)
	events[#events + 1] = fn
end
local function runEvents()
	local list = events
	events = {}
	for _, fn in ipairs(list) do
		fn()
	end
end
local function monster(name, summoned)
	if not types[name] then
		addType(name, 0, 0)
	end
	return {
		getType = function()
			return types[name]
		end,
		getMaster = function()
			return summoned and {} or nil
		end,
	}
end

function table.contains(list, value)
	for _, entry in ipairs(list) do
		if entry == value then
			return true
		end
	end
	return false
end

-- the storages come from the real file, so a renamed one breaks here
dofile("data/libs/systems/achievement_rules.lua")
dofile("data-otservbr-global/lib/core/storages.lua")
local function loadQuests()
	dofile("data-otservbr-global/scripts/quests/quest_achievements.lua")
end
loadQuests()

test("both addons are needed, one at a time", function()
	local player = newPlayer()
	player:addOutfit(128, 0)
	player:addOutfitAddon(128, 1)
	eq(count(player), 0)
	player:addOutfitAddon(128, 2)
	eq(player.got[151], true)
	eq(count(player), 1)
end)
test("second Insectoid addon alone is enough", function()
	local player = newPlayer()
	player:addOutfit(465, 1)
	eq(player.got[283], nil)
	player:addOutfitAddon(465, 2)
	eq(player.got[283], true)
end)
test("Mage and Summoner change by sex", function()
	local player = newPlayer()
	player:addOutfit(130, 3)
	eq(player.got[169], true)
	eq(player.got[162], nil)
	player:addOutfit(138, 3)
	eq(player.got[162], true)
end)
test("mount: any barrel, only once", function()
	local player = newPlayer()
	player:addMount(157)
	player:addMount(156)
	eq(player.got[497], true)
	eq(count(player), 1)
end)
test("staff wears everything and earns nothing by it", function()
	local player = newPlayer({ staff = true })
	AchievementRules.onLogin(player)
	eq(count(player), 0)
end)
test("login grants what the character already had", function()
	local player = newPlayer({ outfits = { [156] = 3 }, mounts = { [11] = true } })
	AchievementRules.onLogin(player)
	eq(player.got[146], true)
	eq(player.got[390], true)
end)
test("loading the lib again does not stack the wrappers", function()
	dofile("data/libs/systems/achievement_rules.lua")
	dofile("data/libs/systems/achievement_rules.lua")
	local player = newPlayer()
	player:addMount(11)
	eq(count(player), 1)
end)
test("kill counter, summons do not count", function()
	local player = newPlayer()
	for _ = 1, 200 do
		AchievementRules.onKill(player, monster("Enraged White Deer"))
	end
	AchievementRules.onKill(player, monster("Enraged White Deer", true))
	for _ = 1, 199 do
		AchievementRules.onKill(player, monster("Desperate White Deer"))
	end
	eq(player.got[213], nil)
	AchievementRules.onKill(player, monster("Desperate White Deer"))
	eq(player.got[213], true)
end)
test("Soul Mender needs the five with the 5 taints", function()
	local player = newPlayer({ taints = 4 })
	local bosses = { "Goshnar's Malice", "Goshnar's Hatred", "Goshnar's Spite", "Goshnar's Cruelty", "Goshnar's Greed" }
	for _, name in ipairs(bosses) do
		AchievementRules.onKill(player, monster(name))
	end
	player.taints = 5
	for i = 1, 4 do
		AchievementRules.onKill(player, monster(bosses[i]))
		AchievementRules.onKill(player, monster(bosses[i]))
	end
	eq(player.got[513], nil)
	AchievementRules.onKill(player, monster(bosses[5]))
	eq(player.got[513], true)
end)
test("Royalty of Hazard at level 11", function()
	local player = newPlayer({ hazard = 10 })
	AchievementRules.onKill(player, monster("The Primal Menace"))
	eq(player.got[538], nil)
	player.hazard = 11
	AchievementRules.onKill(player, monster("The Primal Menace"))
	eq(player.got[538], true)
end)
test("Bestiary: permit, 10 and 100, variants count once", function()
	local player = newPlayer()
	local function finish(name)
		local race = types[name].raceId()
		player.bestiary[race] = 999
		AchievementRules.onKill(player, monster(name))
		player.bestiary[race] = 1000 -- added after the callback
		runEvents()
	end
	finish("Trivial")
	eq(player.got[436], true)
	for i = 1, 9 do
		finish("Easy " .. i)
	end
	eq(player.got[430], nil)
	finish("Easy 10")
	eq(player.got[430], true)
	for i = 11, 99 do
		finish("Easy " .. i)
	end
	eq(player.got[431], nil)
	finish("Easy 100")
	eq(player.got[431], true)
end)
test("a finished creature schedules nothing", function()
	local player = newPlayer({ bestiary = { [1] = 1000 } })
	AchievementRules.onKill(player, monster("Easy 1"))
	eq(#events, 0)
end)
test("trips by NPC", function()
	local player = newPlayer()
	local function npc(name)
		return {
			getName = function()
				return name
			end,
		}
	end
	AchievementRules.onTravel(player, npc("Pino"))
	AchievementRules.onTravel(player, npc("Captain Bluebear"))
	eq(player.progress["High-Flyer"], 1)
	for _ = 1, 100 do
		AchievementRules.onTravel(player, npc("Brodrosch"))
	end
	eq(player.got["Steampunked"], true)
end)

local Quest = Storage.Quest
test("quest: only at the value that finishes it, once", function()
	local player = newPlayer()
	player:setStorageValue(Quest.U8_2.TheThievesGuildQuest.Mission08, 1)
	player:setStorageValue(Quest.U8_2.TheThievesGuildQuest.Mission08, 2)
	eq(player.got[51], nil)
	player:setStorageValue(Quest.U8_2.TheThievesGuildQuest.Mission08, 3)
	eq(player.got[51], true)
	player:setStorageValue(Quest.U8_2.TheThievesGuildQuest.Mission08, 4)
	eq(count(player), 1)
end)
test("Just in Time needs the two missions, in any order", function()
	for _, first in ipairs({ true, false }) do
		local player = newPlayer()
		local ice, cheese = Quest.U7_6.ExplorerSociety.TheIceDelivery, Quest.U8_1.TheTravellingTrader.Mission03
		player:setStorageValue(first and ice or cheese, first and 8 or 3)
		eq(player.got[44], nil)
		player:setStorageValue(first and cheese or ice, first and 3 or 8)
		eq(player.got[44], true)
	end
end)
test("free quests give access, not achievements", function()
	local path = "data-otservbr-global/scripts/creaturescripts/customs/freequests.lua"
	local player = newPlayer()
	QuestBannersMuted = true
	local total = 0
	for name, value in assert(io.open(path, "rb")):read("*a"):gmatch("storage = Storage%.([%w_%.]+), storageValue = (%d+)") do
		local key = Storage
		for part in name:gmatch("[^%.]+") do
			key = key[part]
		end
		player:setStorageValue(key, tonumber(value))
		total = total + 1
	end
	QuestBannersMuted = false
	assert(total > 200, total)
	eq(count(player), 0)
	AchievementRules.onLogin(player)
	eq(count(player), 0)
end)
test("login grants a quest finished before the rules", function()
	local player = newPlayer({ storages = { [Quest.U8_2.TheDemonOak.Done] = 4 } })
	AchievementRules.onLogin(player)
	eq(player.got[56], true)
	eq(count(player), 1)
end)
test("Lost Palace Raider: brother and Flaming Orchid, in any order", function()
	local player = newPlayer()
	player:setStorageValue(Quest.U10_80.TheLostBrotherQuest, 3)
	eq(player.got[405], nil)
	AchievementRules.onKill(player, monster("The Flaming Orchid"))
	eq(player.got[405], true)
	player = newPlayer()
	AchievementRules.onKill(player, monster("The Flaming Orchid"))
	eq(player.got[405], nil)
	player:setStorageValue(Quest.U10_80.TheLostBrotherQuest, 3)
	eq(player.got[405], true)
end)
test("Culinary Master: the 14 dishes, twice each", function()
	local player = newPlayer()
	local dishes = Quest.U8_5.HotCuisineQuest
	for year = 1, 2 do
		for dish = 2, 15 do
			eq(player.got[5], nil)
			player:setStorageValue(dishes["LastInteractionDate" .. dish], year)
		end
	end
	eq(player.got[5], true)
	player = newPlayer()
	for year = 1, 40 do
		player:setStorageValue(dishes.LastInteractionDate2, year)
	end
	eq(player.got[5], nil)
end)
test("Dream Scar: 20 bosses for the chosen court only", function()
	local player = newPlayer()
	AchievementRules.onKill(player, monster("Plagueroot"))
	player:setStorageValue(Quest.U12_00.TheDreamCourts.Main.TheWinterCourt, 1)
	for _ = 1, 19 do
		AchievementRules.onKill(player, monster("Maxxenius"))
	end
	eq(player.got[484], nil)
	AchievementRules.onKill(player, monster("Izcandar the Banished"))
	eq(player.got[484], true)
	eq(player.progress[483], nil)
end)
test("Yalahar: loyal to one side or turncoat", function()
	local yalahar = Quest.U8_4.InServiceOfYalahar
	for _, case in ipairs({ { 1, 5, nil, 18 }, { 2, nil, 5, 17 }, { 1, 4, 0, 88 }, { 2, 0, 4, 88 } }) do
		local player = newPlayer()
		player.storages[yalahar.SideDecision] = case[1]
		player.storages[yalahar.GoodSide] = case[2]
		player.storages[yalahar.BadSide] = case[3]
		AchievementRules.onYalaharDecision(player)
		eq(player.got[case[4]], true)
		eq(count(player), 1)
	end
end)
test("Soul Crusher: one mastery in every class", function()
	local player = newPlayer({ masteries = { ["Easy 7"] = true } })
	AchievementRules.checkAnimusMastery(player)
	eq(player.got[554], nil)
	player.masteries["Trivial"] = true
	AchievementRules.checkAnimusMastery(player)
	eq(player.got[554], true)
end)
test("Dungeon Cleaner and Dream Catcher", function()
	local player = newPlayer()
	for _, name in ipairs({ "Deathstrike", "Gnomevil", "Abyssador" }) do
		eq(player.got[308], nil)
		AchievementRules.onKill(player, monster(name))
	end
	eq(player.got[308], true)
	player:addOutfit(1146)
	eq(player.got[482], true)
end)

-- every id and name used by the scripts exists, with the look types and mounts of the XML files
local registered, byName = {}, {}
for id, name in assert(io.open("data/scripts/lib/register_achievements.lua", "rb")):read("*a"):gmatch('%[(%d+)%] = { name = "([^"]+)"') do
	registered[tonumber(id)] = name
	byName[name] = true
end
test("ids and creatures of the rules exist", function()
	local xml = assert(io.open("data/XML/outfits.xml", "rb")):read("*a")
	local mounts = assert(io.open("data/XML/mounts.xml", "rb")):read("*a")
	for id, rule in pairs(AchievementRules.outfits) do
		assert(registered[id], id)
		for _, look in ipairs(rule.looks) do
			assert(xml:find('looktype="' .. look .. '"', 1, true), look)
		end
	end
	for id, list in pairs(AchievementRules.mounts) do
		assert(registered[id], id)
		for _, mount in ipairs(list) do
			assert(mounts:find('<mount id="' .. mount .. '"', 1, true), mount)
		end
	end
	for _, rule in pairs(AchievementRules.kills) do
		assert(registered[rule[1]], rule[1])
	end
	for id in pairs(AchievementRules.killSets) do
		assert(registered[id], id)
	end
	for _, list in ipairs({ AchievementRules.quests, AchievementRules.sideKills }) do
		assert(#list > 0)
		for _, rule in ipairs(list) do
			assert(registered[rule.id], rule.id)
		end
	end
	for _, id in ipairs({ 5, 17, 18, 88, 554 }) do
		assert(registered[id], id)
	end
	for _, name in ipairs({
		"Top TBI Agent",
		"Yalahari of Wisdom",
		"Yalahari of Power",
		"Merry Adventures",
		"Navigational Error",
		"The Professor's Nut",
	}) do
		assert(byName[name], name)
	end
end)
test("names used with the progress function exist", function()
	local files = {
		"data/modules/scripts/taskboard/rules.lua",
		"data/scripts/actions/objects/wall_mirror.lua",
		"data/scripts/actions/objects/windows.lua",
		"data/scripts/actions/items/lottery_ticket.lua",
		"data/scripts/actions/items/dolls.lua",
		"data/scripts/actions/items/christmas_bundle.lua",
		"data/scripts/actions/items/potions.lua",
		"data/scripts/actions/tools/sickle.lua",
		"data/scripts/movements/swimming.lua",
		"data/scripts/movements/special_tiles.lua",
		"data-otservbr-global/scripts/movements/teleport/turtles.lua",
		"data-otservbr-global/scripts/actions/other/baking.lua",
		"data-otservbr-global/scripts/actions/other/fishing.lua",
		"data-otservbr-global/scripts/lib/register_actions.lua",
		"data-otservbr-global/lib/quests/their_masters_voice.lua",
		"data-otservbr-global/npc/lynda.lua",
	}
	local seen = 0
	for _, path in ipairs(files) do
		for name in assert(io.open(path, "rb")):read("*a"):gmatch('addAchievementProgress%("([^"]+)"') do
			assert(byName[name], path .. ": " .. name)
			seen = seen + 1
		end
	end
	assert(seen > 20, seen)
	for _, rule in pairs(AchievementRules.trips) do
		assert(byName[rule[1]], rule[1])
	end
	assert(byName["Inner Peace"] and byName["Areas of Effect"] and byName["Seasoned Adventurer"])
end)

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
