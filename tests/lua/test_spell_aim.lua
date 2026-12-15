-- Standalone tests: position of the area spells cast with the Target Options of the 15.40 client (spell_aim.lua).
-- Run from the repository root with: lua tests/lua/test_spell_aim.lua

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

-- engine stubs
RETURNVALUE_DESTINATIONOUTOFREACH = 99
local now = 100000
function systemTime()
	return now
end
local missingTiles, walls = {}, {}
local function key(position)
	return position.x .. "," .. position.y .. "," .. position.z
end
local positionMethods = {}
positionMethods.__index = positionMethods
function positionMethods:getDistance(other)
	return math.max(math.abs(self.x - other.x), math.abs(self.y - other.y))
end
function positionMethods:isSightClear(other)
	return not walls[key(other)]
end
function Position(x, y, z)
	return setmetatable({ x = x, y = y, z = z }, positionMethods)
end
function Tile(position)
	if missingTiles[key(position)] then
		return nil
	end
	return {}
end
local registered
function CreatureEvent()
	return {
		register = function(self)
			registered = self
		end,
	}
end

dofile("data/scripts/creaturescripts/others/spell_aim.lua")

local function newPlayer(option, position, target)
	return {
		getId = function()
			return 1
		end,
		getPosition = function()
			return Position(100, 100, 7)
		end,
		getSpellAim = function()
			return option, position
		end,
		getTarget = function()
			return target and {
				getPosition = function()
					return target
				end,
			} or nil
		end,
	}
end

local function same(position, x, y, z)
	return position ~= nil and position.x == x and position.y == y and position.z == z
end

test("crosshair and cursor use the aimed position", function()
	for option = 1, 2 do
		local position = SpellAim.areaPosition(newPlayer(option, Position(104, 97, 7)), "exori dir moe", 7)
		assert_equal(true, same(position, 104, 97, 7))
	end
end)

test("aimed position out of range, on another floor, without tile or behind a wall is refused", function()
	local position, reason = SpellAim.areaPosition(newPlayer(1, Position(108, 100, 7)), "exori dir moe", 7)
	assert_equal(nil, position)
	assert_equal(RETURNVALUE_DESTINATIONOUTOFREACH, reason)
	assert_equal(nil, (SpellAim.areaPosition(newPlayer(2, Position(101, 100, 6)), "exori dir moe", 7)))
	missingTiles["103,100,7"] = true
	assert_equal(nil, (SpellAim.areaPosition(newPlayer(1, Position(103, 100, 7)), "exori dir moe", 7)))
	walls["102,100,7"] = true
	assert_equal(nil, (SpellAim.areaPosition(newPlayer(1, Position(102, 100, 7)), "exori dir moe", 7)))
	assert_equal(nil, (SpellAim.areaPosition(newPlayer(1, nil), "exori dir moe", 7)))
	missingTiles, walls = {}, {}
end)

test("the range of the spell limits the aimed position", function()
	assert_equal(true, same(SpellAim.areaPosition(newPlayer(1, Position(101, 101, 7)), "exori mas amp pug", 1), 101, 101, 7))
	assert_equal(nil, (SpellAim.areaPosition(newPlayer(1, Position(102, 100, 7)), "exori mas amp pug", 1)))
end)

test("target option: the target, or the caster without one", function()
	assert_equal(true, same(SpellAim.areaPosition(newPlayer(3, nil, Position(103, 103, 7)), "exori dir san", 7), 103, 103, 7))
	assert_equal(true, same(SpellAim.areaPosition(newPlayer(3, nil, nil), "exori dir san", 7), 100, 100, 7))
end)

test("target out of range is refused", function()
	local position, reason = SpellAim.areaPosition(newPlayer(3, nil, Position(109, 100, 7)), "exori dir san", 7)
	assert_equal(nil, position)
	assert_equal(RETURNVALUE_DESTINATIONOUTOFREACH, reason)
end)

test("cast on yourself ignores the target", function()
	assert_equal(true, same(SpellAim.areaPosition(newPlayer(4, nil, Position(103, 103, 7)), "exori dir san", 7), 100, 100, 7))
	assert_equal(true, same(SpellAim.consume(newPlayer(4, nil, Position(103, 103, 7)), "exevo mort ora"), 100, 100, 7))
end)

test("no option behaves as the target option", function()
	assert_equal(true, same(SpellAim.areaPosition(newPlayer(0, nil, Position(102, 100, 7)), "exori dir san", 7), 102, 100, 7))
	assert_equal(true, same(SpellAim.areaPosition(newPlayer(0, nil, nil), "exori dir san", 7), 100, 100, 7))
end)

test("older clients: the position sent by extended opcode is used once and expires", function()
	local player = newPlayer(0, nil, nil)
	registered.onExtendedOpcode(player, 228, "103,101,7,exori dir moe")
	assert_equal(true, same(SpellAim.areaPosition(player, "exori dir moe", 7), 103, 101, 7))
	assert_equal(true, same(SpellAim.areaPosition(player, "exori dir moe", 7), 100, 100, 7), "used twice")
	registered.onExtendedOpcode(player, 228, "103,101,7,exori dir moe")
	now = now + 5000
	assert_equal(true, same(SpellAim.areaPosition(player, "exori dir moe", 7), 100, 100, 7), "expired aim used")
	registered.onExtendedOpcode(player, 228, "103,101,7,exevo mort ora")
	assert_equal(true, same(SpellAim.areaPosition(player, "exori dir moe", 7), 100, 100, 7), "aim of another spell used")
end)

print(string.format("%d passed, %d failed", passed, failed))
for _, entry in ipairs(errors) do
	print("FAIL " .. entry.name .. ": " .. tostring(entry.err))
end
os.exit(failed == 0 and 0 or 1)
