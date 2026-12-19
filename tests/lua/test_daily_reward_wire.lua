-- Standalone tests: bytes of the reward wall packets (0xE4 tail and 0xE2) by client version.
-- Run from the repository root with: lua tests/lua/test_daily_reward_wire.lua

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
		error(string.format("%s: expected %s, got %s", message or "value", tostring(expected), tostring(actual)), 2)
	end
end

-- engine stubs used while loading and sending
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
db = {
	query = function()
		return true
	end,
	escapeString = function(s)
		return "'" .. s .. "'"
	end,
}
logger = { warn = function() end }
local LAST_SERVER_SAVE = 5
function GetDailyRewardLastServerSave()
	return LAST_SERVER_SAVE
end
function GetDailyRewardServerSaveCount()
	return 1
end
-- every value written is kept in order, whatever its size
function NetworkMessage()
	local msg = { bytes = {} }
	local function add(self, v)
		table.insert(self.bytes, v)
	end
	msg.addByte, msg.addU16, msg.addU32, msg.addU64, msg.addString = add, add, add, add, add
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

local function makePlayer(version, streak, jokers, taken)
	local player = { sent = {} }
	setmetatable(player, { __index = Player })
	function player:getId()
		return 1
	end
	function player:getStorageValue(key)
		if key == DailyReward.storages.avoidDouble and taken then
			return LAST_SERVER_SAVE
		end
		return -1
	end
	function player:getJokerTokens()
		return jokers
	end
	function player:getDayStreak()
		return 2
	end
	function player:getStreakLevel()
		return streak
	end
	function player:isPremium()
		return false
	end
	function player:getClient()
		return { version = version, os = 10, otcr = true }
	end
	currentPlayer = player
	return player
end

local function tail(bytes, count)
	local out = {}
	for index = #bytes - count + 1, #bytes do
		out[#out + 1] = bytes[index]
	end
	return out
end

test("15.40: 0xE4 ends with the streak bonus table and the streak", function()
	local player = makePlayer(1540, 12, 0, false)
	player:sendDailyReward()
	local bytes = player.sent[1]
	assert_equal(0xE4, bytes[1], "opcode")
	local last = tail(bytes, 9)
	assert_equal(7, last[1], "table size")
	for chance = 1, 7 do
		assert_equal(chance, last[chance + 1], "chance " .. chance)
	end
	assert_equal(12, last[9], "streak")
end)

test("15.40: a new character sends streak 0", function()
	local player = makePlayer(1540, 0, 0, false)
	player:sendDailyReward()
	assert_equal(0, tail(player.sent[1], 1)[1], "streak")
end)

test("older clients keep the bonus names and the final byte", function()
	local player = makePlayer(1525, 12, 0, false)
	player:sendDailyReward()
	local last = tail(player.sent[1], 14)
	assert_equal(6, last[1], "bonus count")
	assert_equal("Hit Point Regeneration", last[2], "first bonus")
	assert_equal(7, last[13], "last bonus id")
	assert_equal(1, last[14], "final byte")
end)

test("15.40: 0xE2 not collected sends the jokers needed (0), not the balance", function()
	local player = makePlayer(1540, 12, 2, false)
	player:sendOpenRewardWall(1)
	local bytes = player.sent[1]
	-- opcode, shrine, next reward time, day, state, streak state, deadline, jokers needed, streak
	assert_equal(9, #bytes, "fields")
	assert_equal(0xE2, bytes[1], "opcode")
	assert_equal(1, bytes[2], "shrine")
	assert_equal(0, bytes[5], "state")
	assert_equal(2, bytes[6], "streak state")
	assert_equal(0, bytes[8], "jokers needed")
	assert_equal(12, bytes[9], "streak")
end)

test("15.40: 0xE2 collected sends state 1 and the u16 even with no jokers", function()
	local player = makePlayer(1540, 12, 0, true)
	player:sendOpenRewardWall(0)
	local bytes = player.sent[1]
	-- opcode, shrine, next reward time, day, state, message, streak state, jokers needed, streak
	assert_equal(9, #bytes, "fields")
	assert_equal(1, bytes[5], "state")
	assert_equal(1, bytes[7], "streak state")
	assert_equal(0, bytes[8], "jokers needed")
	assert_equal(12, bytes[9], "streak")
end)

test("older clients still get the joker balance in 0xE2", function()
	local player = makePlayer(1525, 12, 2, false)
	player:sendOpenRewardWall(0)
	assert_equal(2, player.sent[1][8], "balance")
	player = makePlayer(1525, 12, 0, true)
	player:sendOpenRewardWall(0)
	-- no jokers: the old format sends 0 and no u16
	assert_equal(8, #player.sent[1], "fields")
	assert_equal(0, player.sent[1][7], "no joker flag")
end)

-- cosmetic tokens balance: the player keeps it in a scoped kv
local function withTokens(player, amount)
	local scope = {}
	function scope:scoped()
		return scope
	end
	function scope:get()
		return amount
	end
	function scope:set(_, value)
		amount = value
	end
	function player:kv()
		return scope
	end
	return player
end

test("15.40: the Cosmetic Tokens balance goes as resource 0x59 with 32 bits", function()
	local player = withTokens(makePlayer(1540, 0, 0, false), 15)
	player:setCosmeticTokens(17)
	local bytes = player.sent[1]
	assert_equal(3, #bytes, "fields")
	assert_equal(0xEE, bytes[1], "opcode")
	assert_equal(0x59, bytes[2], "resource")
	assert_equal(17, bytes[3], "balance")
end)

test("older OTClient still gets the resource 22", function()
	local player = withTokens(makePlayer(1525, 0, 0, false), 15)
	player:setCosmeticTokens(17)
	assert_equal(22, player.sent[1][2], "resource")
	assert_equal(17, player.sent[1][3], "balance")
end)

print(string.format("daily reward wire: %d passed, %d failed", passed, failed))
for _, e in ipairs(errors) do
	print("FAIL " .. e.name .. ": " .. tostring(e.err))
end
if failed > 0 then
	error("tests failed")
end
