-- Run: lua tests/lua/test_world_quests.lua [source-root]
-- Loads the real scripts of the yearly festivals and checks their rules without a server.
local sourceRoot = arg[1] or "."
local passed, failed = 0, 0

local function test(name, callback)
	local ok, err = pcall(callback)
	if ok then
		passed = passed + 1
	else
		failed = failed + 1
		print("FAIL: " .. name .. ": " .. tostring(err))
	end
end

local function equal(expected, actual, what)
	if expected ~= actual then
		error(string.format("%s: expected %s, got %s", what or "value", tostring(expected), tostring(actual)), 2)
	end
end

-- ---------------------------------------------------------------- the server, as small as it gets

setmetatable(_G, {
	__index = function(_, name)
		if type(name) == "string" and name:match("^[A-Z][A-Z0-9]*_[A-Z0-9_]+$") then
			return name
		end
	end,
})
unpack = unpack or table.unpack
CONTAINER_POSITION = 65535
DATA_DIRECTORY = sourceRoot .. "/data-otservbr-global"
function table.contains(list, value)
	for _, entry in pairs(list) do
		if entry == value then
			return true
		end
	end
	return false
end

local positionMeta = {}
positionMeta.__index = positionMeta
positionMeta.__eq = function(a, b)
	return a.x == b.x and a.y == b.y and a.z == b.z
end
function positionMeta:sendMagicEffect() end
function positionMeta:isInRange(from, to)
	return self.x >= from.x and self.x <= to.x and self.y >= from.y and self.y <= to.y and self.z >= from.z and self.z <= to.z
end
function Position(x, y, z)
	return setmetatable({ x = x, y = y, z = z }, positionMeta)
end

local function newStore()
	local store = { values = {}, scopes = {} }
	function store:get(key)
		return self.values[key]
	end
	function store:set(key, value)
		self.values[key] = value
	end
	function store:scoped(name)
		self.scopes[name] = self.scopes[name] or newStore()
		return self.scopes[name]
	end
	return store
end
local world = newStore()
kv = {
	scoped = function(name)
		return world:scoped(name)
	end,
}

local events = {}
local function event(name)
	local object = { name = name, ids = {} }
	for _, method in ipairs({ "interval", "type", "position", "allowFarUse", "aid" }) do
		object[method] = function() end
	end
	function object:id(...)
		self.ids = { ... }
	end
	function object:register()
		if self.name then
			events[self.name] = self
		end
		for _, id in ipairs(self.ids) do
			events[id] = self
		end
	end
	return object
end
GlobalEvent, CreatureEvent, Action, MoveEvent = event, event, event, event

local broadcasts, created, removedMonsters, tiles = {}, {}, {}, {}
Game = {
	broadcastMessage = function(message)
		broadcasts[#broadcasts + 1] = message
	end,
	createNpc = function(name, position)
		created[#created + 1] = name
		return {
			setMasterPos = function() end,
			getPosition = function()
				return position
			end,
		}
	end,
	createMonster = function(name)
		created[#created + 1] = name
		local id = #created
		return {
			getId = function()
				return id
			end,
		}
	end,
	createItem = function(id)
		local item = { id = id, inside = {} }
		function item:addItem(inner, count)
			self.inside[inner] = count
		end
		return item
	end,
	getSpectators = function()
		return {}
	end,
	getPlayers = function()
		return {}
	end,
	getTowns = function()
		local towns = {}
		for index, name in ipairs({ "Thais", "Carlin", "Event Room" }) do
			towns[index] = {
				getName = function()
					return name
				end,
				getTemplePosition = function()
					return Position(100, 100, 7)
				end,
			}
		end
		return towns
	end,
}
function Monster(id)
	if removedMonsters[id] then
		return nil
	end
	return {
		registerEvent = function() end,
		getPosition = function()
			return Position(1, 1, 7)
		end,
		remove = function()
			removedMonsters[id] = true
		end,
	}
end
local loot = {}
function MonsterType(name)
	return {
		createLoot = function(_, items)
			loot[name] = items
		end,
	}
end
logger = {
	warn = function(...)
		error("warning: " .. table.concat({ ... }, " "))
	end,
}
CyclopediaMap = { eventRaids = {} }
addEvent = function() end

local function key(position)
	return position.x .. "," .. position.y .. "," .. position.z
end
local function newItem(id, name)
	local item = { itemid = id, name = name or "thing", type = 0, count = 1 }
	function item:getId()
		return self.itemid
	end
	function item:getName()
		return self.name
	end
	function item:isItem()
		return true
	end
	function item:isCreature()
		return false
	end
	function item:getPosition()
		return Position(1, 1, 7)
	end
	function item:decay() end
	function item:transform(newId, subType)
		self.itemid = newId
		self.type = subType or self.type
	end
	function item:remove(amount)
		self.count = self.count - (amount or self.count)
	end
	return item
end
function Tile(position)
	local tile = tiles[key(position)]
	return {
		isWalkable = function()
			return true
		end,
		getGround = function()
			return tile and tile.ground
		end,
		getItemById = function(_, id)
			return tile and tile.item and tile.item.itemid == id and tile.item or nil
		end,
	}
end

local nextPlayer = 0
local function newPlayer()
	nextPlayer = nextPlayer + 1
	local player = { id = nextPlayer, items = {}, achievements = {}, messages = {}, store = newStore(), position = Position(1, 1, 7), full = false }
	function player:getId()
		return self.id
	end
	function player:getName()
		return "Tester"
	end
	function player:kv()
		return self.store
	end
	function player:getPosition()
		return self.position
	end
	function player:addItem(id, count)
		if self.full then
			return nil
		end
		self.items[id] = (self.items[id] or 0) + (count or 1)
		return { setAttribute = function() end }
	end
	function player:addItemEx(item)
		if self.full then
			return "RETURNVALUE_NOTENOUGHROOM"
		end
		self.items[item.id] = (self.items[item.id] or 0) + 1
		for id, count in pairs(item.inside) do
			self.items[id] = (self.items[id] or 0) + count
		end
		return RETURNVALUE_NOERROR
	end
	function player:removeItem(id, count)
		self.items[id] = (self.items[id] or 0) - count
		return true
	end
	function player:getItemCount(id)
		return self.items[id] or 0
	end
	function player:addAchievement(name)
		self.achievements[name] = true
	end
	function player:addAchievementProgress(name)
		self.achievements[name] = (self.achievements[name] or 0) + 1
	end
	function player:sendTextMessage(_, message)
		self.messages[#self.messages + 1] = message
	end
	function player:addCondition(condition)
		self.condition = condition
	end
	function player:getLevel()
		return 100
	end
	function player:addExperience(amount)
		self.experience = (self.experience or 0) + amount
	end
	function player:addMoney(amount)
		self.money = (self.money or 0) + amount
	end
	function player:say() end
	return player
end
function Condition()
	return { setTicks = function() end, setOutfit = function() end, setParameter = function() end }
end

local function load(path)
	dofile(DATA_DIRECTORY .. path)
end
load("/lib/others/world_quest.lua")
for _, script in ipairs({ "lightbearer", "annual_autumn_vintage", "demons_lullaby", "bewitched", "flower_month", "spring_into_life" }) do
	load("/scripts/world_changes/" .. script .. ".lua")
end
load("/scripts/actions/other/flower_pots.lua")

local HOUR, DAY = 3600, 86400
local start = os.time()

-- ---------------------------------------------------------------- shared rules

test("the reward begins once, after the event, and ends", function()
	local quest = WorldQuest.new("sample", { needed = 2, rewardTime = 7 * DAY, experience = 1.5 })
	equal(true, quest:keepEdition(start))
	equal(false, quest:keepEdition(start + DAY))
	equal(false, quest:add(1))
	equal(true, quest:add(1))
	equal(false, quest:add(1), "completed only once")
	equal(true, quest:updateReward(start + 2 * DAY))
	equal(1.5, WorldQuest.getExperienceFactor())
	equal(true, quest:updateReward(start + 8 * DAY), "a restart does not end it")
	equal(false, quest:updateReward(start + 9 * DAY + 1))
	equal(1, WorldQuest.getExperienceFactor())
	equal(true, quest:keepEdition(start + 365 * DAY))
	equal(0, quest:progress())
end)

test("an unfinished quest has no reward", function()
	local quest = WorldQuest.new("sample2", { needed = 2, rewardTime = 7 * DAY, experience = 1.5 })
	quest:keepEdition(start)
	quest:add(1)
	equal(false, quest:updateReward(start + DAY))
end)

-- ---------------------------------------------------------------- The Lightbearer

local function lightAll(player, now, amount)
	for index = 1, amount do
		equal(true, Lightbearer.light(player, Lightbearer.config.basins[index].position, now))
	end
end

test("lightbearer: one torch for each basin, success and prizes", function()
	local all, one, none = newPlayer(), newPlayer(), newPlayer()
	LightbearerActive = true
	Lightbearer.start(start)
	equal(false, Lightbearer.light(all, Position(5, 5, 7), start), "not a basin")
	lightAll(all, start, 10)
	lightAll(all, start, 1)
	equal(10, Lightbearer.countLit(all))
	assert(all.items[9615] >= 10 and all.items[9615] <= 30, "1 to 3 shards for each basin")
	lightAll(one, start + HOUR, 1)
	for step = 0, 4 * DAY, HOUR do
		if step % (2 * HOUR) == 0 then
			lightAll(newPlayer(), start + step, 10)
		end
		Lightbearer.check(start + step)
	end
	equal(false, Lightbearer.hasFailed())
	equal(false, Lightbearer.canClaim(all, start + 4 * DAY), "not before the end")
	LightbearerActive = nil
	Lightbearer.finish(start + 4 * DAY + HOUR)
	equal(true, Lightbearer.quest.reward)
	local now = start + 5 * DAY
	one.full = true
	Lightbearer.useStatue(one, now)
	equal(nil, one.achievements["Keeper of the Flame"], "no room, nothing lost")
	one.full = false
	Lightbearer.useStatue(one, now)
	Lightbearer.useStatue(one, now)
	equal(1, one.items[9627], "silver trophy")
	equal(nil, one.achievements["True Lightbearer"])
	Lightbearer.openChest(one, true, now)
	equal(nil, one.items[8860], "the inner chest needs ten basins")
	Lightbearer.openChest(one, false, now)
	Lightbearer.openChest(one, false, now)
	equal(1, one.items[8860])
	Lightbearer.useStatue(all, now)
	equal(1, all.items[9626], "golden trophy")
	equal(true, all.achievements["True Lightbearer"])
	Lightbearer.openChest(all, false, now)
	Lightbearer.openChest(all, true, now)
	equal(2, all.items[8860])
	equal(1, all.items[9604], "moon backpack")
	Lightbearer.useStatue(none, now)
	equal(nil, none.items[9627])
end)

test("lightbearer: the shards of the winners, up to 80 a year for experience", function()
	local rich, now = newPlayer(), start + 5 * DAY
	rich.items[9615] = 100
	equal(80, (Lightbearer.getExperienceOffer(rich, now)))
	LightbearerActive = true
	equal(0, (Lightbearer.getExperienceOffer(rich, now)), "only after the event")
	LightbearerActive = nil
	equal(true, Lightbearer.tradeForExperience(rich, now))
	equal(80 * 300 * 100, rich.experience)
	equal(20, rich.items[9615])
	equal(false, Lightbearer.tradeForExperience(rich, now), "no more this year")
	equal(true, Lightbearer.tradeForGold(rich))
	equal(20000, rich.money)
	equal(false, Lightbearer.tradeForGold(rich))
end)

test("lightbearer: the spirits stay for the first day", function()
	local won = start + 4 * DAY + HOUR
	equal(true, Lightbearer.areSpiritsOut(won + DAY - 1))
	equal(false, Lightbearer.areSpiritsOut(won + DAY))
	Lightbearer.placeSpirits()
	equal(2 * Lightbearer.config.spirits.amount, #Lightbearer.spirits)
	local first = Lightbearer.spirits[1]
	Lightbearer.removeSpirits()
	equal(true, removedMonsters[first])
	equal(nil, Lightbearer.spirits)
end)

test("lightbearer: one basin out and the world fails until the next year", function()
	local later = start + 365 * DAY
	LightbearerActive = true
	Lightbearer.start(later)
	equal(false, Lightbearer.hasFailed())
	Lightbearer.check(later + 3 * HOUR - 1)
	equal(false, Lightbearer.hasFailed())
	Lightbearer.check(later + 3 * HOUR)
	equal(true, Lightbearer.hasFailed())
	for step = 4 * HOUR, 5 * DAY, HOUR do
		Lightbearer.check(later + step)
	end
	Lightbearer.start(later + 5 * DAY)
	equal(true, Lightbearer.hasFailed(), "a restart does not give a second chance")
	LightbearerActive = nil
	Lightbearer.finish(later + 5 * DAY + HOUR)
	equal(false, Lightbearer.quest.reward)
end)

test("lightbearer: the flames wait while the server is off", function()
	local later = start + 730 * DAY
	LightbearerActive = true
	Lightbearer.start(later)
	Lightbearer.check(later + 2 * HOUR)
	Lightbearer.start(later + 10 * HOUR)
	Lightbearer.check(later + 10 * HOUR + 1800)
	equal(false, Lightbearer.hasFailed())
	Lightbearer.check(later + 11 * HOUR)
	equal(true, Lightbearer.hasFailed())
	LightbearerActive = nil
end)

-- ---------------------------------------------------------------- Annual Autumn Vintage

test("vintage: ten bunches a day and the three phases", function()
	VintageActive = true
	local config = Vintage.config
	for x = config.vat.from.x, config.vat.from.x + 9 do
		for y = config.vat.from.y, config.vat.from.y + 9 do
			tiles[key(Position(x, y, 8))] = { ground = newItem(12258) }
		end
	end
	Vintage.quest:keepEdition(start)
	Vintage.findVat()
	equal(100, Vintage.count)
	local player = newPlayer()
	for _ = 1, 10 do
		equal("Squish!", (Vintage.squish(player, start)))
	end
	equal("You already delivered all of your winterberries for today.", (Vintage.squish(player, start)))
	equal(10, Vintage.leftToday(player, start + DAY))
	for _ = 1, 9 do
		local other = newPlayer()
		for _ = 1, 10 do
			Vintage.squish(other, start)
		end
	end
	equal(true, Vintage.isTreading(), "100 bunches fill the vat")
	equal(12254, tiles[key(config.vat.from)].ground.itemid)
	local breaks, steps = 0, 0
	while Vintage.isTreading() do
		for _, position in ipairs(Vintage.places) do
			Vintage.tread(player, position)
			if Vintage.needsBreak() then
				breaks = breaks + 1
				equal(false, Vintage.tread(player, position), "nobody treads during the break")
				local bucket = newItem(2873)
				bucket.type = 1
				equal(true, Vintage.pour(player, bucket, config.vat.from))
				equal(0, bucket.type, "the bucket is empty")
				equal(9, Vintage.wants.water)
				local sugar = newItem(12275)
				equal(true, WorldQuest.itemMoved(player, sugar, 1, config.vat.from))
				equal(0, sugar.count)
				for _, kind in ipairs({ "sugar", "water", "pests" }) do
					while Vintage.wants and Vintage.wants[kind] > 0 do
						Vintage.give(kind)
					end
				end
				equal(false, Vintage.needsBreak())
			end
		end
		Vintage.goBack()
		steps = steps + 1
		assert(steps < 100, "the vat never ends")
	end
	equal(2, breaks)
	equal(1, Vintage.quest:progress())
	equal(0, Vintage.quest:number("berries"))
	Vintage.quest:add(39)
	VintageActive = nil
	equal(true, Vintage.quest:updateReward(start + DAY))
	Vintage.rewardPlayer(player)
	Vintage.rewardPlayer(player)
	equal(1, Vintage.quest:getTotal(player, "years"))
	equal(nil, player.achievements["Berry Picker"])
end)

-- ---------------------------------------------------------------- Demon's Lullaby

test("lullaby: every wish can be granted", function()
	for index, wish in ipairs(DemonsLullaby.wishes) do
		local player = newPlayer()
		if wish.place then
			equal(false, DemonsLullaby.isWish(wish, player, "", nil), wish.text)
			player.position = wish.place.from
			equal(true, DemonsLullaby.isWish(wish, player, "", nil), wish.text)
		else
			equal(true, DemonsLullaby.isWish(wish, player, wish.names[1], nil), wish.text)
			equal(false, DemonsLullaby.isWish(wish, player, "rock", nil), wish.text)
		end
		assert(index <= 20)
	end
end)

test("lullaby: six wishes, sleep, doll once a year", function()
	DemonsLullabyActive = true
	DemonsLullaby.quest:keepEdition(start)
	local player, now = newPlayer(), start
	equal(true, DemonsLullaby.giveBaby(player))
	local infant = newItem(12178, "demon infant")
	for wishNumber = 1, 6 do
		DemonsLullaby.listen(player, infant, now)
		assert(infant.itemid == 12179 or infant.itemid == 12182, "it asks for something")
		if wishNumber == 1 then
			DemonsLullaby.offer(player, infant, newItem(1, "dragon ham"), nil, now + 16)
			equal(12178, infant.itemid, "too late, it cries again")
			DemonsLullaby.listen(player, infant, now)
		end
		for _ = 1, 3 do
			local wish = DemonsLullaby.currentWish(player)
			if infant.itemid ~= 12179 and infant.itemid ~= 12182 then
				break
			end
			player.position = wish.place and wish.place.from or Position(1, 1, 7)
			DemonsLullaby.offer(player, infant, newItem(1, wish.names and wish.names[1] or "rock"), nil, now + 5)
		end
		equal(wishNumber, DemonsLullaby.done(player))
		equal(wishNumber == 6 and 12181 or 12180, infant.itemid)
		infant.itemid = wishNumber == 6 and 12181 or 12178
	end
	DemonsLullaby.returnBaby(player)
	equal(nil, player.achievements["Baby Sitter"], "the baby is not in the inventory")
	player.items[12181] = 1
	DemonsLullaby.returnBaby(player)
	equal(true, player.achievements["Baby Sitter"])
	equal(0, player.items[12181])
	equal(1, DemonsLullaby.quest:progress())
	player.items[12181] = 1
	DemonsLullaby.returnBaby(player)
	equal(1, DemonsLullaby.quest:progress(), "once a year")
	DemonsLullabyActive = nil
end)

-- ---------------------------------------------------------------- Bewitched

test("bewitched: ingredients, favour and the prices of Minzy", function()
	BewitchedActive = true
	Bewitched.start(start)
	equal(1, Bewitched.phase(start))
	equal(12, Bewitched.phase(start + 4 * DAY - 1))
	equal(nil, Bewitched.phase(start + 4 * DAY))
	local player = newPlayer()
	equal(0, Bewitched.brew(player, 11539, 5, start), "the first one is always dirt")
	equal(100, Bewitched.brew(player, 9692, 100, start))
	equal(500, Bewitched.getFavour(player))
	equal(true, player.achievements["Banebringers' Bane"])
	equal(100, Bewitched.brew(player, 9692, 150, start), "only what is missing")
	equal(0, Bewitched.brew(player, 9692, 1, start))
	equal(1000, Bewitched.getFavour(player))
	equal(true, player.achievements["Bewitcher"])
	equal(1, Bewitched.quest:progress())
	player.full = true
	Bewitched.buyRaven(player, "black", 2027)
	equal(1000, Bewitched.getFavour(player), "no room, nothing paid")
	player.full = false
	Bewitched.buyRaven(player, "black", 2027)
	equal(1, player.items[30371])
	equal(0, Bewitched.getFavour(player))
	Bewitched.burn(player)
	equal(true, player.achievements["Fire Lighter"])
	Bewitched.quest:addTotal(player, "favour", 2000)
	Bewitched.buyRaven(player, "white", 2027)
	equal(nil, player.items[30373], "one raven each year")
	Bewitched.buyRaven(player, "white", 2028)
	equal(1, player.items[30373])
	Bewitched.buyPotions(player, Bewitched.config.potions[1], 10)
	equal(10, player.items[23373])
	equal(2001 - 1000 - 370, Bewitched.getFavour(player))
	equal(Bewitched.ingredient(5), Bewitched.ingredient(5), "the ingredient of a phase does not change")
	for phase = 2, 12 do
		Bewitched.brew(player, Bewitched.ingredient(phase)[1], 200, start + (phase - 1) * 8 * HOUR)
	end
	BewitchedActive = nil
	equal(true, Bewitched.quest:updateReward(start + 4 * DAY))
	equal(1.5, WorldQuest.getExperienceFactor())
	Bewitched.quest.reward = false
end)

-- ---------------------------------------------------------------- Flower Month and Spring into Life

test("flower pots: from the seed to the everlasting plant", function()
	equal(321, (FlowerPots.water(324)))
	equal(316, (FlowerPots.water(330)))
	local plants = {}
	for _, plant in ipairs(FlowerPots.plants) do
		plants[plant[1]] = plant
	end
	for _ = 1, 50 do
		local id, grown = FlowerPots.water(329)
		local plant = assert(plants[id], "a young plant")
		equal(false, grown)
		local grownId, isGrown = FlowerPots.water(plant[2])
		equal(plant[3], grownId)
		equal(true, isGrown)
		equal(plant[3], (FlowerPots.water(plant[4])))
		equal(plant[1], (FlowerPots.water(plant[5])), "a withered plant goes back")
		equal(plant[6], FlowerPots.preserve(plant[3]))
	end
	equal(nil, (FlowerPots.water(1)))
end)

test("dryads: five waves and then they leave", function()
	FlowerMonthActive = true
	FlowerMonth.nextRaid = start
	local before = #created
	FlowerMonth.check(start)
	assert(#broadcasts > 0)
	local count = 1
	for step = 60, 74 * 60, 60 do
		FlowerMonth.check(start + step)
	end
	equal(30, #created - before, "five waves of six")
	assert(next(CyclopediaMap.eventRaids), "marked on the map")
	FlowerMonth.check(start + 75 * 60)
	equal(nil, next(CyclopediaMap.eventRaids))
	equal(nil, FlowerMonth.monsters)
	FlowerMonthActive = nil
end)

test("spring: 70 nests in 14 cities and the hatchlings", function()
	local cities, nests = 0, 0
	for _, city in ipairs(SpringIntoLife.config.cities) do
		cities = cities + 1
		nests = nests + #city
	end
	equal(14, cities)
	equal(70, nests)
	equal(1, SpringIntoLife.getExperienceFactor("Dragon Hatchling"))
	SpringIntoLifeActive = true
	equal(1.25, SpringIntoLife.getExperienceFactor("Dragon Hatchling"))
	equal(1, SpringIntoLife.getExperienceFactor("Dragon"))
	SpringIntoLife.check(start)
	SpringIntoLife.check(start + HOUR)
	for _, young in ipairs(SpringIntoLife.young) do
		equal(2, #young)
	end
	SpringIntoLifeActive = nil
end)

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
