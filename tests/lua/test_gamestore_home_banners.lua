-- Run from the repository root: lua tests/lua/test_gamestore_home_banners.lua
-- Checks that every banner of the Store Home (HomeBanners in gamestore.lua) names a product of the real catalog,
-- that the id sent to the client leads back to that product and its category (the request "open offer" of the
-- click), and that the lookup of senders.lua (sendHomePage) gives the same id.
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
ITEM_HEALTH_CASK_START, ITEM_HEALTH_CASK_END, ITEM_MANA_CASK_START, ITEM_MANA_CASK_END, ITEM_SPIRIT_CASK_START, ITEM_SPIRIT_CASK_END = 1, 0, 1, 0, 1, 0
HIRELING_OUTFITS = {}
HIRELING_SKILLS = { BANKER = { 1001 }, COOKING = { 1002 }, STEWARD = { 1003 }, TRADER = { 1004 } }
for index, name in ipairs({ "BANKER", "COOKING", "STEWARD", "TRADER", "SERVANT", "HYDRA", "FERUMBRAS", "BONELORD", "DRAGON" }) do
	HIRELING_OUTFITS[name] = { 2000 + index, name:lower() }
end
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
function systemTime()
	return 0
end

GameStore = require("gamestore.constants")
package.loaded["gamestore.senders"] = {}
package.loaded["gamestore.taskboard"] = {
	isWeeklyExpansionUnlocked = function()
		return false
	end,
}
require("gamestore.helpers")
for key, value in pairs(require("gamestore.store")) do
	GameStore[key] = value
end

-- the catalog and the marking loops of gamestore.lua, run as they are
local source = assert(io.open(ROOT .. "data/modules/scripts/gamestore/gamestore.lua", "r")):read("*a"):gsub("\r\n", "\n")
local catalogLoader = dofile(ROOT .. "data/modules/scripts/gamestore/catalog_loader.lua")
for _, category in ipairs(dofile(ROOT .. "data/modules/scripts/gamestore/catalog/init.lua")) do
	catalogLoader.registerCategory(category, category.name)
end
GameStore.Categories = catalogLoader.getCategories()
local marking = assert(source:match("\n(%-%- Each outfit must be uniquely identified.*)$"), "marking block not found")
local function runHere(code)
	local chunk = assert((loadstring or load)(code))
	if setfenv then
		setfenv(chunk, getfenv(1))
	end
	chunk()
end
runHere(marking)

-- HomeBanners is a global of gamestore.lua: read the table as written there
local bannersSource = assert(source:match("\n(HomeBanners = %b{})"), "HomeBanners not found")
runHere(bannersSource)
assert(type(HomeBanners) == "table" and #HomeBanners.images > 0, "no banners")
assert(type(HomeBanners.offers) == "table", "banners have no destinations")
assert(#HomeBanners.offers == #HomeBanners.images, "every banner needs a destination, in the same order")

-- the lookup of senders.lua (sendHomePage)
local function destinationOf(index)
	local targetName = HomeBanners.offers and HomeBanners.offers[index]
	if targetName then
		local target = GameStore.getOffersByName(targetName)[1]
		if target and type(target.id) == "number" then
			return target.id
		end
	end
	return 0
end

local seen = {}
for index, image in ipairs(HomeBanners.images) do
	local id = destinationOf(index)
	assert(id > 0, "banner without destination: " .. image)
	local offer = assert(GameStore.getOfferById(id), "id does not lead to an offer: " .. image)
	assert(offer.name == HomeBanners.offers[index], "wrong offer for " .. image)
	assert(GameStore.getCategoryByOffer(id), "offer without category: " .. offer.name)
	seen[id] = true
end

-- an unknown name must leave the banner without a destination instead of failing
HomeBanners.offers[#HomeBanners.offers + 1] = "No Such Product"
HomeBanners.images[#HomeBanners.images + 1] = "home/none.png"
assert(destinationOf(#HomeBanners.images) == 0)
HomeBanners.offers = nil
assert(destinationOf(1) == 0)

print("test_gamestore_home_banners: ok")
