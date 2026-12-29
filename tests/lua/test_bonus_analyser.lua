-- Bonus Analyser: lines sent to the OTClient. Run from the server folder: lua tests/lua/test_bonus_analyser.lua
local now = 1000000
os.time = function() return now end
ConcoctionTickType = { Online = "online", Experience = "experience" }
EventsScheduler = { getActiveEvents = function() return { { name = "Double Skill", startTime = now - 100, endTime = now + 500 } } end }
ItemType = function(id) return { getName = function() return id == 28484 and "blueberry cupcake" or "?" end } end

local config = { durationOverride = 3600, cooldownOverride = 86400, tickTypeOverride = "online" }
configManager, configKeys = {}, {}
Condition = function() return { setParameter = function() end } end
Action = function() return { id = function() end, register = function() end } end
MESSAGE_EVENT_ADVANCE, MESSAGE_FAILURE = 1, 2
Game = { getTimeInWords = tostring }
local events = {}
addEvent = function(callback, delay, ...) events[#events + 1] = { callback, delay, ... } end

dofile("data/libs/systems/concoctions.lua")
dofile("data/libs/systems/bonus_analyser.lua")

local otclient, sent, storages, kvs = true, {}, {}, {}
local function scope(name)
	kvs[name] = kvs[name] or {}
	return {
		get = function(_, key) return kvs[name][key] end,
		set = function(_, key, value) kvs[name][key] = value return true end,
		scoped = function(_, child) return scope(name .. "." .. child) end,
	}
end
local player = {
	getId = function() return 7 end,
	kv = function() return scope("player") end,
	getStorageValue = function(_, key) return storages[key] or -1 end,
	setStorageValue = function(_, key, value) storages[key] = value end,
	getExhaustion = function(self, key) return math.max(0, (scope("player"):scoped("exhaustion"):get(key) or 0) - now) end,
	setExhaustion = function(self, key, seconds, itemId)
		scope("player"):scoped("exhaustion"):set(key, now + seconds)
		if itemId then BonusAnalyser.setFood(self, key, seconds, itemId) end
	end,
	isUsingOtClient = function() return otclient end,
	sendExtendedOpcode = function(_, opcode, buffer) sent[#sent + 1] = { opcode, buffer } end,
	updateConcoction = function() end, sendTextMessage = function() end, removeCondition = function() end, addCondition = function() end,
}
Player = function() return player end

local function eq(a, b) if a ~= b then error("expected:\n" .. tostring(b) .. "\ngot:\n" .. tostring(a), 2) end end
local EVENT = "E\tDouble Skill\t0\t500\t600\t1"

eq(BonusAnalyser.build(player), EVENT)

player:setExhaustion("blueberry-cupcake-cooldown", 600, 28484)
eq(sent[1][1], 232)
eq(sent[1][2], EVENT .. "\nF\tblueberry cupcake\t28484\t600\t600\t1")
now = now + 60
kvs["player.exhaustion"]["special-foods-cooldown"] = now + 30 -- started before the item was stored
eq(BonusAnalyser.build(player), EVENT:gsub("0\t500", "0\t500") .. "\nF\tspecial food\t0\t30\t30\t1\nF\tblueberry cupcake\t28484\t540\t600\t1")
now = now + 600

local item = { getName = function() return "Kooldown-Aid" end, remove = function() end }
local potion = Concoction.new({ id = 36723, name = "Kooldown-Aid", timeLeftStorage = 1, lastActivatedAtStorage = 2, config = config })
potion:register()
local instant = Concoction.new({ id = 36725, name = "Stamina Extension", timeLeftStorage = 3, lastActivatedAtStorage = 4,
	config = { durationOverride = 3600, cooldownOverride = 86400, tickTypeOverride = "online", callback = function() end } })
instant:register()
sent = {}
potion:activate(player, item)
eq(sent[1][2], EVENT .. "\nP\tKooldown-Aid\t36723\t3600\t3600\t1\nC\tKooldown-Aid\t36723\t86400\t86400\t1")
now = now + 30 -- between two ticks
eq(BonusAnalyser.build(player), EVENT .. "\nP\tKooldown-Aid\t36723\t3570\t3600\t1\nC\tKooldown-Aid\t36723\t86370\t86400\t1")
storages[1] = 60
now = now + 30
local tick = events[#events]
tick[1](unpack(tick, 3))
eq(sent[#sent][2], EVENT .. "\nC\tKooldown-Aid\t36723\t86340\t86400\t1")
instant:activate(player, item)
eq(sent[#sent][2], EVENT .. "\nC\tKooldown-Aid\t36723\t86340\t86400\t1\nC\tStamina Extension\t36725\t86400\t86400\t1")

otclient, sent = false, {}
BonusAnalyser.send(player)
eq(#sent, 0)
print("test_bonus_analyser: ok")
