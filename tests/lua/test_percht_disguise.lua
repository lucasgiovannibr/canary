-- Run: lua tests/lua/test_percht_disguise.lua [source-root]
-- Loads the real script of the percht disguise and of the portal to the lair.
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

function Position(x, y, z)
	return { x = x, y = y, z = z, sendMagicEffect = function() end }
end

local actions, portal = {}, nil
function Action()
	return {
		id = function(self, ...)
			for _, itemId in ipairs({ ... }) do
				actions[itemId] = self
			end
		end,
		register = function() end,
	}
end
function MoveEvent()
	portal = { position = function() end, register = function() end }
	return portal
end
function Condition()
	local condition = {}
	function condition:setOutfit(outfit)
		self.outfit = outfit
	end
	function condition:setTicks(ticks)
		self.ticks = ticks
	end
	return condition
end
function table.contains(list, value)
	for _, entry in ipairs(list) do
		if entry == value then
			return true
		end
	end
	return false
end
local monsters, ground
Game = {
	createMonster = function(name)
		monsters[#monsters + 1] = name
		return {}
	end,
	createItem = function(itemId)
		ground[#ground + 1] = itemId
		return {}
	end,
	getTimeInWords = function(seconds)
		return seconds .. " seconds"
	end,
}
MESSAGE_EVENT_ADVANCE, CONDITION_OUTFIT, CONTAINER_POSITION = 1, 2, 65535
CONST_ME_TELEPORT, CONST_ME_ICEAREA, CONST_ME_MAGIC_BLUE, CONST_ME_STUN = 1, 2, 3, 4
WinterlightSolsticeActive = true
dofile(sourceRoot .. "/data-otservbr-global/scripts/quests/the_percht_queens_island/percht_disguise.lua")

local function newPlayer(bag, access)
	local store = {}
	local player = { bag = bag or {}, look = 128, position = Position(33807, 31090, 9) }
	function player:getPlayer()
		return self
	end
	function player:kv()
		return {
			scoped = function()
				return {
					get = function(_, key)
						return store[key]
					end,
					set = function(_, key, value)
						store[key] = value
					end,
				}
			end,
		}
	end
	function player:getItemCount(itemId)
		return self.bag[itemId] or 0
	end
	function player:addItem(itemId, count)
		self.bag[itemId] = self:getItemCount(itemId) + count
		return {}
	end
	function player:removeItem(itemId, count)
		self.bag[itemId] = self:getItemCount(itemId) - count
		return true
	end
	function player:removeCondition() end
	function player:addCondition(condition)
		self.look = condition.outfit.lookType
	end
	function player:getOutfit()
		return { lookType = self.look }
	end
	function player:getGroup()
		return {
			getAccess = function()
				return access or false
			end,
		}
	end
	function player:getPosition()
		return self.position
	end
	function player:teleportTo(position)
		self.position = position
	end
	function player:sendTextMessage(_, text)
		self.message = text
	end
	return player
end

local function newItem(itemId, count)
	local item = { count = count or 1 }
	function item:isItem()
		return true
	end
	function item:getId()
		return itemId
	end
	function item:getCount()
		return self.count
	end
	function item:getPosition()
		return Position(33788, 31050, 7)
	end
	function item:remove(amount)
		self.count = self.count - (amount or self.count)
	end
	return item
end

local function use(player, item, target)
	monsters, ground = {}, {}
	return actions[item:getId()].onUse(player, item, Position(1, 1, 1), target, Position(33788, 31050, 7), false)
end

test("the portal sends back who does not look like a percht", function()
	local player = newPlayer()
	portal.onStepIn(player, nil, Position(33807, 31090, 9), Position(33808, 31090, 9))
	assert(player.position.x == 33808 and player.message:find("Only perchts"))
end)

test("the three items make the disguise and the portal lets the player in", function()
	local player = newPlayer({ [30185] = 1, [30186] = 1, [30337] = 1 })
	assert(use(player, newItem(30337), newItem(30185)))
	assert(player.look == 1161)
	assert(player.bag[30185] == 0 and player.bag[30186] == 0 and player.bag[30337] == 0)
	portal.onStepIn(player, nil, Position(33807, 31090, 9), Position(33808, 31090, 9))
	assert(player.position.x == 33790 and player.position.y == 31105)
end)

test("a missing item keeps the others in the bag", function()
	local player = newPlayer({ [30185] = 1, [30337] = 1 })
	assert(use(player, newItem(30337), newItem(30185)))
	assert(player.look == 128 and player.bag[30185] == 1 and player.bag[30337] == 1)
end)

test("a large snowball needs two snowballs", function()
	local one, two = newItem(2992), newItem(2992, 2)
	assert(use(newPlayer(), one, one) == false and one.count == 1 and #ground == 0)
	assert(use(newPlayer(), two, two) and two.count == 0 and ground[1] == 30219)
end)

test("the next snowman waits half an hour", function()
	local player = newPlayer()
	assert(use(player, newItem(30193), newItem(30219)) and monsters[1] == "Animated Snowman")
	local carrot = newItem(30193)
	assert(use(player, carrot, newItem(30219)) and #monsters == 0 and carrot.count == 1)
	assert(player.message:find("You have to wait"))
end)

test("nothing is built outside the event", function()
	WinterlightSolsticeActive = false
	local ball = newItem(2992, 2)
	assert(use(newPlayer(), ball, ball) == false and use(newPlayer(), newItem(30193), newItem(30219)) == false)
	WinterlightSolsticeActive = true
end)

print(string.format("percht disguise: %d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
