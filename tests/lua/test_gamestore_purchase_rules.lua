-- Run from the repository root: lua tests/lua/test_gamestore_purchase_rules.lua
-- Casks are paid only with transferable coins and the restrictions of an offer are checked again when it is bought.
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
MESSAGE_EVENT_ADVANCE, CONST_ME_MAGIC_GREEN, ITEM_ATTRIBUTE_STORE, ITEM_ATTRIBUTE_DESCRIPTION, ITEM_ATTRIBUTE_DATE = 1, 2, 3, 4, 5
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

local history = {}
db = {
	query = function(query)
		history[#history + 1] = query
		return true
	end,
	escapeString = function(text)
		return "'" .. text .. "'"
	end,
}

local alerts, successes = {}, {}
function addPlayerEvent(callback, _, ...)
	callback(...)
end

Player = {}
function systemTime()
	return 0
end
GameStore = require("gamestore.constants")
package.loaded["gamestore.senders"] = {
	openStore = function() end,
	sendShowStoreOffers = function() end,
	sendShowStoreOffersOnOldProtocol = function() end,
	sendStoreError = function(_, _, message)
		alerts[#alerts + 1] = message
	end,
	sendStorePurchaseSuccessful = function(_, message)
		successes[#successes + 1] = message
	end,
	sendUpdatedStoreBalances = function() end,
	sendStoreTransactionHistory = function() end,
	sendHomePage = function() end,
	sendStoreBalanceUpdating = function() end,
	sendRequestPurchaseData = function() end,
}
package.loaded["gamestore.taskboard"] = {
	isWeeklyExpansionUnlocked = function()
		return false
	end,
}

local helpers = require("gamestore.helpers")
local storeLib = require("gamestore.store")
for key, value in pairs(storeLib) do
	GameStore[key] = value
end
for key, value in pairs(require("gamestore.purchases")) do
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
local chunk = assert((loadstring or load)(marking))
if setfenv then
	setfenv(chunk, getfenv(1))
end
chunk()

local playerLib = require("gamestore.player")
local parsers = require("gamestore.parsers")

local cosmeticCategories = { Mounts = true, Outfits = true, Decorations = true, Furniture = true, Beds = true, ["Hireling Dresses"] = true }
local eligible = 0
for _, category in ipairs(GameStore.Categories) do
	for _, offer in ipairs(category.offers or {}) do
		if offer.cosmeticTokens then
			assert(cosmeticCategories[category.name], "non cosmetic offer accepts tokens: " .. offer.name)
			-- the buy packet only carries the id: it must lead back to this offer
			assert(GameStore.getOfferById(offer.id) == offer, "offer id shared with another offer: " .. offer.name)
			eligible = eligible + 1
		end
	end
end
for name in pairs(cosmeticCategories) do
	local category = assert(GameStore.getCategoryByName(name), name)
	local smallest = {}
	for _, offer in ipairs(category.offers) do
		smallest[offer.name] = math.min(smallest[offer.name] or math.huge, offer.count or 1)
	end
	for _, offer in ipairs(category.offers) do
		assert((offer.cosmeticTokens == true) == ((offer.count or 1) == smallest[offer.name]), "wrong amount marked: " .. offer.name)
	end
end

local function newPlayer(tokens, coins)
	local player = { tokens = tokens, coins = coins, mounts = {}, delivered = 0 }
	local kv = {}
	for key, value in pairs(playerLib) do
		player[key] = value
	end
	player.getId = function()
		return 1
	end
	player.getClient = function()
		return { version = 1525 }
	end
	player.getAccountId = function()
		return 7
	end
	player.getVocation = function()
		return {
			getId = function()
				return 4
			end,
		}
	end
	player.kv = function()
		return {
			get = function(_, key)
				return kv[key]
			end,
			set = function(_, key, value)
				kv[key] = value
			end,
		}
	end
	player.resetCooldown = function()
		kv = {}
	end
	player.getCosmeticTokens = function()
		return player.tokens
	end
	player.setCosmeticTokens = function(_, value)
		player.tokens = value
	end
	player.getTibiaCoins = function()
		return player.regular or 0
	end
	player.removeTransferableCoins = function(_, amount)
		player.coins = player.coins - amount
		return true
	end
	player.getTransferableCoins = function()
		return player.coins
	end
	player.removeTransferableAndTibiaCoins = function(_, amount)
		player.coins = player.coins - amount
		return true
	end
	player.hasMount = function(_, id)
		return player.mounts[id] == true
	end
	player.addMount = function(_, id)
		player.mounts[id] = true
	end
	player.canReceiveStoreItems = function()
		return true
	end
	player.getStoreInbox = function()
		return {
			addItem = function()
				player.delivered = player.delivered + 1
				return { setAttribute = function() end, setCustomAttribute = function() end }
			end,
		}
	end
	player.sendTextMessage = function() end
	player.updateUIExhausted = function() end
	player.createTransactionSummary = function() end
	player.showInfoModal = function(_, _, message)
		error(message)
	end
	return player
end

local current
function Player()
	return current
end

local function buy(offer, productType)
	local values = { offer.id, productType }
	local msg = {
		getU32 = function()
			return table.remove(values, 1)
		end,
		getByte = function()
			return table.remove(values, 1)
		end,
	}
	alerts, successes, history = {}, {}, {}
	current.resetCooldown()
	parsers.parseBuyStoreOffer(1, msg)
end

local function offerOf(categoryName, match)
	for _, offer in ipairs(GameStore.getCategoryByName(categoryName).offers) do
		if not match or match(offer) then
			return offer
		end
	end
	error("no offer in " .. categoryName)
end


local mount = offerOf("Mounts")
local cask = offerOf("Casks")
assert(cask.transferableOnly == true and mount.transferableOnly == nil, "marking of the casks")
for _, offer in ipairs(GameStore.getCategoryByName("Casks").offers) do
	assert(offer.transferableOnly, "cask not marked: " .. offer.name)
end

-- a cask with regular coins only is refused and charges nothing
current = newPlayer(0, 0)
current.regular = 1000000
buy(cask, 0)
assert(current.delivered == 0 and current.coins == 0 and #successes == 0, "cask bought with regular coins")
assert(alerts[1] and alerts[1]:find("transferable", 1, true), "alert: " .. tostring(alerts[1]))

-- a cask with transferable coins works
current = newPlayer(0, cask.price)
buy(cask, 0)
assert(current.delivered > 0 and current.coins == 0 and #successes == 1, "cask not bought with transferable coins: " .. tostring(alerts[1]))

-- any other transferable offer can still use regular coins (combined balance)
current = newPlayer(0, 0)
current.regular = mount.price
buy(mount, 0)
assert(current.mounts[mount.id], "mount not bought with regular coins: " .. tostring(alerts[1]))

-- the restrictions are checked again: an owned mount is refused with coins, nothing charged
current = newPlayer(0, mount.price * 2)
current.mounts[mount.id] = true
buy(mount, 0)
assert(#successes == 0 and current.coins == mount.price * 2, "owned mount charged")
assert(alerts[1] and alerts[1]:find("already", 1, true), "alert: " .. tostring(alerts[1]))

-- an offer without type (disabled in the catalog) cannot be bought by a forged packet
local disabled = { id = mount.id, name = "x", price = 1, coinType = GameStore.CoinType.Transferable, disabled = true, type = mount.type, sexId = mount.sexId }
local original = GameStore.getOfferById
GameStore.getOfferById = function()
	return disabled
end
current = newPlayer(0, 100)
buy(disabled, 0)
GameStore.getOfferById = original
assert(#successes == 0 and current.coins == 100, "disabled offer bought")

print("test_gamestore_purchase_rules: ok")
