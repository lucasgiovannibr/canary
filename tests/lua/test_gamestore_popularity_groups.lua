-- Run from the repository root: lua tests/lua/test_gamestore_popularity_groups.lua
-- Real senders.lua + store.lua with a recording NetworkMessage: decodes a 15.40 category page with the layout of the
-- official 0xFC (header with the group menu, per product: group string, popularity u16, new-until u32) and checks
-- the popularity counts read from store_history.
local ROOT = CANARY_ROOT or ""
CORE_DIRECTORY = ROOT .. "data"
package.path = ROOT .. "data/libs/?.lua;" .. package.path

unpack = unpack or table.unpack
function table.contains(list, value)
	for _, entry in pairs(list) do
		if entry == value then
			return true
		end
	end
	return false
end
PLAYERSEX_FEMALE, PLAYERSEX_MALE = 0, 1
configKeys = { VIP_SYSTEM_ENABLED = 1 }
configManager = {
	getBoolean = function()
		return false
	end,
}
logger = { warn = print, error = error, debug = function() end }
ITEM_DECORATION_KIT = 23398
HIRELING_OUTFITS, HIRELING_SKILLS = {}, { BANKER = { 1 }, COOKING = { 2 }, STEWARD = { 3 }, TRADER = { 4 } }
function ItemType()
	return {
		getName = function()
			return "item"
		end,
	}
end
function BatchUpdate()
	return { add = function() end, delete = function() end }
end

-- store_history rows: description -> times bought
local rows = { { "Mount A", 3 }, { "Mount A (extra)", 2 }, { "Mount B", 70000 }, { "Mount C", 1 } }
local queries = 0
local current, cursor
db = {
	storeQuery = function(query)
		assert(query:find("store_history"), query)
		queries = queries + 1
		cursor = 1
		return 1
	end,
}
Result = {
	getString = function()
		return rows[cursor][1]
	end,
	getNumber = function()
		return rows[cursor][2]
	end,
	next = function()
		cursor = cursor + 1
		return rows[cursor] ~= nil
	end,
	free = function() end,
}

-- NetworkMessage that records what is written
local sent
function NetworkMessage()
	local bytes = {}
	local msg = {}
	local function put(kind, value)
		bytes[#bytes + 1] = { kind, value }
	end
	function msg:addByte(v)
		put("u8", v)
	end
	function msg:addU16(v)
		put("u16", v)
	end
	function msg:addU32(v)
		put("u32", v)
	end
	function msg:addString(v)
		put("str", v)
	end
	function msg:sendToPlayer()
		sent = bytes
	end
	function msg:delete() end
	return msg
end

GameStore = require("gamestore.constants")
package.loaded["gamestore.taskboard"] = {
	isWeeklyExpansionUnlocked = function()
		return false
	end,
}
local helpers = require("gamestore.helpers")
for key, value in pairs(require("gamestore.store")) do
	GameStore[key] = value
end
local senders = require("gamestore.senders")

-- popularity: counts of the product, the " (detail)" rows add up, capped at u16, cached
assert(GameStore.getPopularityScore("Mount A") == 5)
assert(GameStore.getPopularityScore("Mount B") == 0xFFFF)
assert(GameStore.getPopularityScore("Mount C") == 1)
assert(GameStore.getPopularityScore("Nothing") == 0)
assert(queries == 1, "the counts must be read once and cached")

-- new until: only offers in state NEW; a catalog date wins
local now = os.time()
assert(GameStore.getNewUntil({ state = GameStore.States.STATE_NONE }) == 0)
assert(GameStore.getNewUntil({ state = GameStore.States.STATE_NEW }) >= now + 29 * 86400)
assert(GameStore.getNewUntil({ state = GameStore.States.STATE_NEW, newUntil = 123 }) == 123)

local function offer(id, name, extra)
	local o = { id = id, name = name, count = 1, price = 100, coinType = 1, type = GameStore.OfferTypes.OFFER_TYPE_NONE, icons = { name .. ".png" }, description = "d" }
	for key, value in pairs(extra or {}) do
		o[key] = value
	end
	return o
end
local category = {
	name = "Test",
	offers = {
		offer(1, "Mount A", { group = "Group One" }),
		offer(2, "Mount B", { group = "Group Two", state = GameStore.States.STATE_NEW }),
		offer(3, "Mount C"),
		offer(4, "Mount D", { group = "Group One" }),
	},
}
local player = {
	getClient = function()
		return { version = 1540 }
	end,
	canBuyOffer = function()
		return { disabled = 0 }
	end,
	getSex = function()
		return PLAYERSEX_MALE
	end,
	getOutfit = function()
		return {}
	end,
	sendButtonIndication = function() end,
	getId = function()
		return 1
	end,
	isUsingOtClient = function()
		return true
	end,
}
function Player()
	return player
end

senders.sendShowStoreOffers(1, category)
local at = 0
local function nextOf(kind)
	at = at + 1
	local entry = assert(sent[at], "packet ended early at " .. at)
	assert(entry[1] == kind, string.format("field %d: expected %s, got %s", at, kind, entry[1]))
	return entry[2]
end
nextOf("u8") -- opcode
assert(nextOf("str") == "Test")
nextOf("u32") -- redirect
nextOf("u8") -- window type
local groups = {}
for _ = 1, nextOf("u8") do
	groups[#groups + 1] = nextOf("str")
end
assert(#groups == 2 and groups[1] == "Group One" and groups[2] == "Group Two", table.concat(groups, ","))
assert(nextOf("str") == "") -- group the page opens filtered by
assert(nextOf("u16") == 0) -- disable reasons
assert(nextOf("u16") == 4) -- offers
local seen = {}
for _ = 1, 4 do
	local name = nextOf("str")
	assert(nextOf("u8") == 1) -- sub-offers
	nextOf("u32")
	nextOf("u16")
	nextOf("u32")
	nextOf("u8")
	nextOf("u8")
	nextOf("u8")
	nextOf("u8") -- id count price coin disabled state tokens
	nextOf("u8") -- visual type (none)
	nextOf("str") -- icon
	nextOf("u8") -- try on
	local group = nextOf("str")
	local popularity = nextOf("u16")
	local newUntil = nextOf("u32")
	nextOf("u8") -- configurable
	nextOf("u16") -- products capacity
	seen[name] = { group = group, popularity = popularity, newUntil = newUntil }
end
assert(seen["Mount A"].group == "Group One" and seen["Mount A"].popularity == 5 and seen["Mount A"].newUntil == 0)
assert(seen["Mount B"].group == "Group Two" and seen["Mount B"].popularity == 0xFFFF and seen["Mount B"].newUntil > now)
assert(seen["Mount C"].group == "" and seen["Mount C"].popularity == 1)
assert(seen["Mount D"].group == "Group One" and seen["Mount D"].popularity == 0)
assert(sent[at + 1] == nil, "extra bytes after the last product")

print("test_gamestore_popularity_groups: ok")
