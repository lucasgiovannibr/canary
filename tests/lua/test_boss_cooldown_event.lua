-- Run: lua tests/lua/test_boss_cooldown_event.lua [source-root]
-- Loads the real Game, Player and Lever helpers and the real Forgotten Knowledge kill script.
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

local function equal(actual, expected)
	assert(actual == expected, "expected " .. tostring(expected) .. ", got " .. tostring(actual))
end

-- any name the files use while loading and the test does not control
local function anything()
	local object = {}
	return setmetatable(object, {
		__index = function()
			return anything()
		end,
		__call = function()
			return anything()
		end,
		__concat = function()
			return ""
		end,
	})
end

local now = 1000000
local rate = nil
local world = {
	os = setmetatable({
		time = function()
			return now
		end,
	}, { __index = os }),
}
world._G = world
setmetatable(world, {
	__index = function(_, key)
		if _G[key] ~= nil then
			return _G[key]
		end
		return anything()
	end,
})
world.Game, world.Player, world.Lever = {}, {}, {}
world.MESSAGE_EVENT_ADVANCE = 1
world.MonsterType = function()
	return {
		raceId = function()
			return 7
		end,
	}
end
world.toKey = function(text)
	return text
end
world.KV = {
	scoped = function(scope)
		equal(scope, "eventscheduler")
		return {
			get = function(_, key)
				equal(key, "boss-cooldown")
				return rate
			end,
		}
	end,
}

local function load(path)
	local chunk = assert(loadfile(sourceRoot .. "/" .. path))
	setfenv(chunk, world)
	chunk()
end

load("data/libs/functions/game.lua")
load("data/libs/functions/player.lua")
load("data/libs/functions/lever.lua")

local function newPlayer()
	local store, storages, messages = {}, {}, {}
	local player = { messages = messages, storages = storages }
	player.kv = function()
		return {
			get = function(_, key)
				return store[key]
			end,
			set = function(_, key, value)
				store[key] = value
				return true
			end,
		}
	end
	player.sendBosstiaryCooldownTimer = function() end
	player.sendTextMessage = function(_, _, text)
		messages[#messages + 1] = text
	end
	player.setStorageValue = function(_, key, value)
		storages[key] = value
	end
	player.getPosition = function()
		return { sendMagicEffect = function() end }
	end
	return setmetatable(player, { __index = world.Player })
end

local HOUR = 3600

test("no event keeps the cooldown", function()
	rate = nil
	local player = newPlayer()
	player:setBossCooldown("Boss", now + 20 * HOUR)
	equal(player:getBossCooldown("Boss"), now + 20 * HOUR)
end)

test("50 halves it, 0 removes it and 200 doubles it", function()
	for value, hours in pairs({ [50] = 10, [0] = 0, [200] = 40 }) do
		rate = value
		local player = newPlayer()
		player:setBossCooldown("Boss", now + 20 * HOUR)
		equal(player:getBossCooldown("Boss"), now + hours * HOUR)
		equal(player:canFightBoss("Boss"), hours == 0)
	end
end)

test("a cooldown that was already running does not change", function()
	rate = nil
	local player = newPlayer()
	player:setBossCooldown("Boss", now + 20 * HOUR)
	rate = 50
	equal(player:getBossCooldown("Boss"), now + 20 * HOUR)
end)

test("clearing a cooldown still works", function()
	rate = 50
	local player = newPlayer()
	player:setBossCooldown("Boss", now + 20 * HOUR)
	player:setBossCooldown("Boss", 0)
	equal(player:getBossCooldown("Boss"), 0)
	equal(player:canFightBoss("Boss"), true)
end)

test("setting it twice in the same fight does not halve it twice", function()
	rate = 50
	local player = newPlayer()
	player:setBossCooldown("Boss", now + 20 * HOUR)
	player:setBossCooldown("Boss", now + 20 * HOUR)
	equal(player:getBossCooldown("Boss"), now + 10 * HOUR)
end)

test("the lever tells the time that is left", function()
	rate = 50
	local player = newPlayer()
	player:setBossCooldown("Boss", now + 20 * HOUR)
	local lever = {
		getInfoPositions = function()
			return { { creature = player } }
		end,
	}
	equal(world.Lever.canUseLever(lever, player, "Boss"), false)
	equal(player.messages[1], "You or a member in your team have to wait 10 hours to face Boss again!")
end)

test("a boss that keeps its cooldown in a storage follows the event", function()
	rate = 50
	local player = newPlayer()
	local event = {}
	world.CreatureEvent = function()
		return setmetatable(event, {
			__index = function()
				return function() end
			end,
		})
	end
	world.onDeathForDamagingPlayers = function(creature, callback)
		callback(creature, player)
	end
	load("data-otservbr-global/scripts/quests/forgotten_knowledge/creaturescripts_bosses_kill.lua")
	event.onDeath({
		getName = function()
			return "Lloyd"
		end,
	})
	local _, value = next(player.storages)
	equal(value, now + 10 * HOUR)
end)

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
