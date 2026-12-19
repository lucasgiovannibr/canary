-- Run: lua tests/lua/test_winterlight_solstice.lua [source-root]
-- Loads the real boat and login scripts of the Percht Queen's island.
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
	return {
		x = x,
		y = y,
		z = z,
		sendMagicEffect = function() end,
		isInRange = function(self, from, to)
			return self.x >= from.x and self.x <= to.x and self.y >= from.y and self.y <= to.y and self.z >= from.z and self.z <= to.z
		end,
	}
end

local boat, login
function Action()
	boat = { aid = function() end, register = function() end }
	return boat
end
function CreatureEvent()
	login = { register = function() end }
	return login
end
function GlobalEvent()
	return { register = function() end }
end
MESSAGE_EVENT_ADVANCE = 1
CONST_ME_TELEPORT = 1
dofile(sourceRoot .. "/data-otservbr-global/scripts/world_changes/winterlight_solstice.lua")

local function newPlayer(position, access)
	return {
		position = position,
		getPosition = function(self)
			return self.position
		end,
		teleportTo = function(self, destination)
			self.position = destination
		end,
		getGroup = function()
			return {
				getAccess = function()
					return access or false
				end,
			}
		end,
		sendTextMessage = function(self, _, text)
			self.text = text
		end,
	}
end

local function at(player, x, y, z)
	local p = player.position
	assert(p.x == x and p.y == y and p.z == z, ("at %d, %d, %d"):format(p.x, p.y, p.z))
end

local svargrond = { actionid = 35744 }
local island = { actionid = 35745 }

test("the boat does not sail outside the event", function()
	WinterlightSolsticeActive = nil
	local player = newPlayer(Position(32327, 31105, 7))
	boat.onUse(player, svargrond)
	at(player, 32327, 31105, 7)
	assert(player.text)
end)

test("the boat sails during the event", function()
	WinterlightSolsticeActive = true
	local player = newPlayer(Position(32327, 31105, 7))
	boat.onUse(player, svargrond)
	at(player, 33776, 31111, 7)
end)

test("the way back always works", function()
	for _, active in ipairs({ true, false }) do
		WinterlightSolsticeActive = active
		local player = newPlayer(Position(33775, 31111, 7))
		boat.onUse(player, island)
		at(player, 32326, 31105, 7)
	end
end)

test("login on the island after the event goes to Svargrond", function()
	WinterlightSolsticeActive = nil
	local player = newPlayer(Position(33820, 31050, 8))
	assert(login.onLogin(player) == true)
	at(player, 32326, 31105, 7)
end)

test("login during the event, of staff and in the Soul War stays", function()
	WinterlightSolsticeActive = true
	local player = newPlayer(Position(33820, 31050, 8))
	login.onLogin(player)
	at(player, 33820, 31050, 8)
	WinterlightSolsticeActive = nil
	player = newPlayer(Position(33820, 31050, 8), true)
	login.onLogin(player)
	at(player, 33820, 31050, 8)
	player = newPlayer(Position(33894, 31019, 8))
	login.onLogin(player)
	at(player, 33894, 31019, 8)
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
