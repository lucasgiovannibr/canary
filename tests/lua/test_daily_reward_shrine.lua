-- Standalone tests: a free daily reward claim needs a reward wall opened at a shrine.
-- Run from the repository root with: lua tests/lua/test_daily_reward_shrine.lua

local passed, failed, errors = 0, 0, {}

local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then
		passed = passed + 1
	else
		failed = failed + 1
		table.insert(errors, { name = name, err = err })
	end
end

local function assert_equal(expected, actual, message)
	if expected ~= actual then
		error(message or string.format("expected %s, got %s", tostring(expected), tostring(actual)), 2)
	end
end

-- engine stubs used while loading and claiming
-- Player(id or player) returns the player under test, as the engine does
local currentPlayer
Player = setmetatable({}, {
	__call = function(_, value)
		if type(value) == "table" then
			return value
		end
		return currentPlayer
	end,
})
configManager = {
	getBoolean = function()
		return false
	end,
}
configKeys = {}
CLIENTOS_OTCLIENT_LINUX, CLIENTOS_OTCLIENT_MAC = 10, 12
CONST_ME_FIREWORK_YELLOW = 0
ITEM_ATTRIBUTE_STORE = 0
db = {
	query = function()
		return true
	end,
	escapeString = function(s)
		return "'" .. s .. "'"
	end,
}
logger = { warn = function() end }
local now = 1000000
local realTime = os.time
os.time = function(...)
	if select("#", ...) > 0 then
		return realTime(...)
	end
	return now
end
function GetDailyRewardLastServerSave()
	return 5
end
function GetDailyRewardServerSaveCount()
	return 1
end
function NetworkMessage()
	local msg = { bytes = {} }
	function msg:addByte(v)
		table.insert(self.bytes, v)
	end
	function msg:addU16(v)
		table.insert(self.bytes, v)
	end
	function msg:addU32(v)
		table.insert(self.bytes, v)
	end
	function msg:addU64(v)
		table.insert(self.bytes, v)
	end
	function msg:addString(v)
		table.insert(self.bytes, v)
	end
	function msg:sendToPlayer(player)
		table.insert(player.sent, self.bytes)
	end
	return msg
end

function ItemType()
	return {
		getName = function()
			return "item"
		end,
	}
end

dofile("data/modules/scripts/daily_reward/daily_reward.lua")

-- the reward itself is not under test: record which kind of claim went through
local processed
DailyReward.processReward = function(playerId, target)
	processed = target
	return true
end
DailyReward.insertHistory = function()
	return true
end

-- each test has its own player: shrine walls are kept by player id
local nextId = 0

local function makePlayer(x, y, z, tokens)
	nextId = nextId + 1
	local id = nextId
	local storage = {}
	local kv = {}
	local player = {
		pos = { x = x, y = y, z = z },
		tokens = tokens,
		sent = {},
		errors = {},
	}
	setmetatable(player, { __index = Player })
	function player:getId()
		return id
	end
	function player:getGuid()
		return 1
	end
	function player:getName()
		return "Tester"
	end
	function player:getPosition()
		return self.pos
	end
	function player:getStorageValue(key)
		return storage[key] or -1
	end
	function player:setStorageValue(key, value)
		storage[key] = value
	end
	function player:getCollectionTokens()
		return self.tokens
	end
	function player:setCollectionTokens(v)
		self.tokens = v
	end
	function player:getJokerTokens()
		return 0
	end
	function player:getDayStreak()
		return 0
	end
	function player:getStreakLevel()
		return 0
	end
	function player:isPremium()
		return false
	end
	function player:getClient()
		return { version = 1525, os = 10 }
	end
	function player:kv()
		local scope = {}
		function scope:scoped()
			return scope
		end
		function scope:get(k)
			return kv[k]
		end
		function scope:set(k, v)
			kv[k] = v
		end
		return scope
	end
	function player:sendError(text)
		table.insert(self.errors, text)
	end
	function player:sendExtendedOpcode() end
	currentPlayer = player
	return player
end

local claimByte = function(byte)
	return {
		getByte = function()
			return byte
		end,
	}
end

-- the server answers the wall with the shrine flag as its second byte
local function lastWallShrineFlag(player)
	for index = #player.sent, 1, -1 do
		local bytes = player.sent[index]
		if bytes[1] == 0xE2 then
			return bytes[2]
		end
	end
end

test("a shrine claim from anywhere is not free", function()
	local player = makePlayer(100, 100, 7, 0)
	processed = nil
	player:selectDailyReward(claimByte(0))
	assert_equal(nil, processed, "claimed without a shrine and without tokens")
	assert_equal(1, #player.errors)
end)

test("the wall opened at a shrine makes the claim free next to it", function()
	local player = makePlayer(100, 100, 7, 0)
	DailyReward.loadDailyReward(player, 0, { x = 101, y = 100, z = 7 })
	assert_equal(1, lastWallShrineFlag(player), "wall not marked as shrine")
	processed = nil
	player:selectDailyReward(claimByte(0))
	assert_equal(0, processed, "free claim at the shrine refused")
	assert_equal(0, player.tokens)
end)

test("walking away from the shrine makes it a panel claim", function()
	local player = makePlayer(100, 100, 7, 1)
	DailyReward.loadDailyReward(player, 0, { x = 101, y = 100, z = 7 })
	player.pos = { x = 110, y = 100, z = 7 }
	processed = nil
	player:selectDailyReward(claimByte(0))
	assert_equal(1, processed, "claim away from the shrine was free")
	assert_equal(0, player.tokens, "the Instant Reward Access was not spent")
end)

test("another floor does not count as next to the shrine", function()
	local player = makePlayer(101, 100, 6, 0)
	DailyReward.loadDailyReward(player, 0, { x = 101, y = 100, z = 7 })
	processed = nil
	player:selectDailyReward(claimByte(0))
	assert_equal(nil, processed)
end)

test("a shrine wall expires after 15 minutes", function()
	local player = makePlayer(100, 100, 7, 0)
	DailyReward.loadDailyReward(player, 0, { x = 101, y = 100, z = 7 })
	now = now + 15 * 60 + 1
	processed = nil
	player:selectDailyReward(claimByte(0))
	assert_equal(nil, processed, "old shrine wall still free")
end)

test("a refresh asked by the client next to the shrine stays a shrine wall", function()
	local player = makePlayer(100, 100, 7, 0)
	DailyReward.loadDailyReward(player, 0, { x = 101, y = 100, z = 7 })
	onRecvbyte(player, {}, 0xD8)
	assert_equal(1, lastWallShrineFlag(player))
	player.pos = { x = 120, y = 100, z = 7 }
	onRecvbyte(player, {}, 0xD8)
	assert_equal(0, lastWallShrineFlag(player))
end)

test("the panel claim still spends one Instant Reward Access", function()
	local player = makePlayer(100, 100, 7, 2)
	processed = nil
	player:selectDailyReward(claimByte(1))
	assert_equal(1, processed)
	assert_equal(1, player.tokens)
end)

os.time = realTime
print(string.format("\n%d passed, %d failed", passed, failed))
if #errors > 0 then
	print("\nFailed tests:")
	for _, entry in ipairs(errors) do
		print(string.format("  FAIL: %s\n        %s", entry.name, entry.err))
	end
	os.exit(1)
end
