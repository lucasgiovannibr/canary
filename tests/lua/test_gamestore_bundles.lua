-- Run from the repository root: lua tests/lua/test_gamestore_bundles.lua
-- Real catalog, senders and purchases: the packets of the Bundles, Mounts, Outfits and Potions pages and of the Home are
-- decoded with the layout of the official 0xFC (15.40), and the bundles are bought by a simulated player.
-- With STORE_PACKET_DIR set, the bytes of each page are written there, to be opened in the client.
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
MESSAGE_EVENT_ADVANCE, ITEM_ATTRIBUTE_STORE, ITEM_ATTRIBUTE_DESCRIPTION, ITEM_ATTRIBUTE_DATE = 1, 3, 4, 5
ITEM_DECORATION_KIT = 23398
ITEM_HEALTH_CASK_START, ITEM_HEALTH_CASK_END, ITEM_MANA_CASK_START, ITEM_MANA_CASK_END, ITEM_SPIRIT_CASK_START, ITEM_SPIRIT_CASK_END = 1, 0, 1, 0, 1, 0
HIRELING_OUTFITS = {}
HIRELING_SKILLS = { BANKER = { 1001 }, COOKING = { 1002 }, STEWARD = { 1003 }, TRADER = { 1004 } }
for index, name in ipairs({ "BANKER", "COOKING", "STEWARD", "TRADER", "SERVANT", "HYDRA", "FERUMBRAS", "BONELORD", "DRAGON" }) do
	HIRELING_OUTFITS[name] = { 2000 + index, name:lower() }
end
function GetHirelingSkillNameById() end
function GetHirelingOutfitNameById() end
function ItemType(id)
	return {
		getId = function()
			return id
		end,
		getName = function()
			return "item"
		end,
		getStackSize = function()
			return 100
		end,
		isStackable = function()
			return id == 238 or id == 239
		end,
		getWeight = function(_, count)
			return 10 * (count or 1)
		end,
	}
end
function BatchUpdate()
	return { add = function() end, delete = function() end }
end
-- client ids of the mounts used here, from data/XML/mounts.xml
local mountClientIds = {}
for line in io.lines(ROOT .. "data/XML/mounts.xml") do
	local id, clientId = line:match('<mount id="(%d+)" clientid="(%d+)"')
	if id then
		mountClientIds[tonumber(id)] = tonumber(clientId)
	end
end
function Mount(id)
	return mountClientIds[id] and {
		getClientId = function()
			return mountClientIds[id]
		end,
	}
end
function systemTime()
	return 0
end
local history = {}
db = {
	query = function(query)
		history[#history + 1] = query
		return true
	end,
	storeQuery = function() end,
	escapeString = function(text)
		return "'" .. text .. "'"
	end,
}
function addPlayerEvent(callback, _, ...)
	callback(...)
end

-- NetworkMessage with the real bytes
local packets = {}
local function le(value, size)
	local out = {}
	for i = 1, size do
		out[i] = string.char(value % 256)
		value = math.floor(value / 256)
	end
	return table.concat(out)
end
function NetworkMessage()
	local bytes, msg = {}, {}
	local function writer(size)
		return function(_, value)
			value = value or 0 -- as the server does: the count of mounts and outfits is nil in the catalog
			assert(type(value) == "number", "number expected")
			bytes[#bytes + 1] = le(value, size)
		end
	end
	msg.addByte, msg.addU16, msg.addU32 = writer(1), writer(2), writer(4)
	function msg:addString(text)
		bytes[#bytes + 1] = le(#text, 2) .. text
	end
	function msg:sendToPlayer()
		packets[#packets + 1] = table.concat(bytes)
	end
	function msg:delete() end
	return msg
end

Player = {}
GameStore = nil
package.loaded["gamestore.taskboard"] = {
	isWeeklyExpansionUnlocked = function()
		return false
	end,
}
-- the module as the server loads it: once for each opcode of modules.xml
dofile(ROOT .. "data/modules/scripts/gamestore/gamestore.lua")
dofile(ROOT .. "data/modules/scripts/gamestore/gamestore.lua")
local playerLib = {}
for key, value in pairs(Player) do
	playerLib[key] = value
end

local S, T = GameStore.States, GameStore.OfferTypes
local current
Player = function()
	return current
end
local function newPlayer(coins)
	local player = { coins = coins, mounts = {}, outfits = {}, prey = 0, inbox = {}, slots = 0, capacity = 1e9, summary = {}, kvs = {} }
	for key, value in pairs(playerLib) do
		player[key] = value
	end
	local function returns(name, value)
		player[name] = function()
			return value
		end
	end
	returns("getId", 1)
	returns("getClient", { version = 1540 })
	returns("getAccountId", 7)
	returns("getSex", PLAYERSEX_MALE)
	returns("getOutfit", { lookHead = 10, lookBody = 20, lookLegs = 30, lookFeet = 40 })
	returns("getVocation", { getId = function()
		return 4
	end })
	returns("getTibiaCoins", 0)
	returns("getReservedCoins", 0)
	returns("getXpBoostTime", 0)
	returns("getHirelingsCount", 0)
	returns("getBlessingCount", 0)
	returns("getCollectionTokens", 0)
	for _, name in ipairs({ "sendTextMessage", "updateUIExhausted", "sendExtendedOpcode" }) do
		returns(name, nil)
	end
	player.kv = function()
		return {
			get = function(_, key)
				return player.kvs[key]
			end,
			set = function(_, key, value)
				player.kvs[key] = value
			end,
		}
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
	player.hasOutfit = function(_, id)
		return player.outfits[id] ~= nil
	end
	player.addOutfitAddon = function(_, id, addon)
		player.outfits[id] = addon
		return true
	end
	player.getPreyCards = function()
		return player.prey
	end
	player.addPreyCards = function(_, count)
		player.prey = player.prey + count
	end
	player.getItemById = function() end
	player.getFreeCapacity = function()
		return player.capacity
	end
	player.getStoreInbox = function()
		return {
			getItems = function()
				local items = {}
				for i = 1, player.slots + #player.inbox do
					items[i] = true
				end
				return items
			end,
			getMaxCapacity = function()
				return 2000
			end,
			addItem = function(_, id, count)
				local item = { id = id, count = count }
				player.inbox[#player.inbox + 1] = item
				return {
					setAttribute = function() end,
					setCustomAttribute = function(_, _, value)
						item.unwrap = value
					end,
				}
			end,
		}
	end
	player.createTransactionSummary = function(_, type)
		player.summary[#player.summary + 1] = type
	end
	player.showInfoModal = function(_, _, message)
		error(message)
	end
	return player
end

-- reader of the official 0xFC
local function readPage(data)
	local at = 1
	local function number(size)
		local value = 0
		for i = size - 1, 0, -1 do
			value = value * 256 + assert(data:byte(at + i), "packet ended early")
		end
		at = at + size
		return value
	end
	local function str()
		local size = number(2)
		at = at + size
		return data:sub(at - size, at - 1)
	end
	local function visual()
		local kind = number(1)
		if kind == 0 then
			return { kind = kind, icon = str() }
		elseif kind == 1 or kind == 3 then
			return { kind = kind, id = number(2) }
		elseif kind == 2 then
			return { kind = kind, id = number(2), number(1), number(1), number(1), number(1) }
		end
		error("visual " .. kind)
	end
	assert(number(1) == 0xFC)
	local page = { name = str(), redirect = number(4), sort = number(1), groups = {}, reasons = {}, offers = {} }
	for i = 1, number(1) do
		page.groups[i] = str()
	end
	str()
	for i = 1, number(2) do
		page.reasons[i] = str()
	end
	for _ = 1, number(2) do
		local offer = { name = str(), quantities = {}, products = {} }
		for i = 1, number(1) do
			local quantity = { id = number(4), count = number(2), price = number(4), coin = number(1) }
			if number(1) == 1 then
				for _ = 1, number(1) do
					quantity.reason = page.reasons[number(2) + 1]
				end
			end
			quantity.state = number(1)
			if quantity.state == S.STATE_SALE then
				quantity.validUntil, quantity.basePrice = number(4), number(4)
			end
			quantity.tokens = number(1)
			offer.quantities[i] = quantity
		end
		offer.visual = visual()
		number(1)
		offer.group, offer.popularity, offer.newUntil = str(), number(2), number(4)
		number(1)
		for i = 1, number(2) do
			offer.products[i] = { name = str(), visual = visual() }
		end
		page.offers[#page.offers + 1] = offer
		page.offers[offer.name] = offer
	end
	if page.name == "Home" then
		for _ = 1, number(1) do
			str()
			assert(number(1) == 4)
			number(4)
			number(1)
			number(1)
		end
		number(1)
	end
	assert(at == #data + 1, string.format("%s: %d bytes left", page.name, #data + 1 - at))
	return page
end

local packetDir = os.getenv("STORE_PACKET_DIR")
local function capture(fileName, send)
	packets = {}
	send()
	local out, page = {}, nil
	for _, packet in ipairs(packets) do
		if packet:byte(1) == 0xFC then
			page = readPage(packet)
		end
		if packet:byte(1) == 0xFC or packet:byte(1) == 0xEA then
			out[#out + 1] = packet
		end
	end
	if packetDir then
		local file = assert(io.open(packetDir .. "/" .. fileName .. ".hex", "wb"))
		file:write((table.concat(out):gsub(".", function(c)
			return string.format("%02x", c:byte())
		end)))
		file:close()
	end
	return assert(page, "no page sent")
end
local function category(name)
	return capture(name:lower(), function()
		sendShowStoreOffers(1, GameStore.getCategoryByName(name))
	end)
end

current = newPlayer(100000)

-- Bundles page: every state, the products with their own visual, the groups of the menu
local bundles = category("Bundles")
assert(#bundles.offers == 4 and table.concat(bundles.groups, ",") == "Cosmetics,Supplies")
local frost, archer, supplies, winter = bundles.offers["Frost Bundle"], bundles.offers["Archer Bundle"], bundles.offers["Hunting Supplies Bundle"], bundles.offers["Winter Bundle"]
assert(frost.quantities[1].state == S.STATE_NEW and frost.newUntil > os.time())
assert(archer.quantities[1].state == S.STATE_SALE and archer.quantities[1].price == 1200 and archer.quantities[1].basePrice == 1500)
assert(supplies.quantities[1].state == S.STATE_TIMED and winter.quantities[1].state == S.STATE_NONE)
assert(frost.visual.kind == 2 and frost.visual.id == 1612, "the picture is the one of the first product")
assert(#frost.products == 3)
assert(frost.products[1].visual.id == 1612 and frost.products[2].visual.kind == 1 and frost.products[2].visual.id == mountClientIds[210])
assert(frost.products[3].name == "Ice Chandelier" and frost.products[3].visual.kind == 3 and frost.products[3].visual.id == 32784)
assert(supplies.products[1].name == "100x Great Health Potion" and supplies.products[3].visual.icon == "Prey_Bonus_Reroll.png")
for _, offer in ipairs(bundles.offers) do
	assert(offer.quantities[1].tokens == 0, "bundles do not take Cosmetic Tokens")
end

-- the examples over the catalog
local mounts, outfits, potions = category("Mounts"), category("Outfits"), category("Potions")
local unicorn = mounts.offers["Blazing Unicorn"].quantities[1]
assert(unicorn.state == S.STATE_SALE and unicorn.price == 609 and unicorn.basePrice == 870 and unicorn.validUntil >= os.time())
assert(mounts.offers["Doombringer"].quantities[1].state == S.STATE_TIMED)
assert(mounts.offers["Batcat"].quantities[1].reason == "This product is currently not available.")
assert(outfits.offers["Full Dragon Knight Outfit"].quantities[1].state == S.STATE_TIMED)
local mana = potions.offers["Great Mana Potion"].quantities
assert(mana[1].state == S.STATE_NEW and mana[2].state == S.STATE_SALE and mana[2].basePrice > mana[2].price)
category("Decorations")
local home = capture("home", function()
	sendHomePage(1)
end)
assert(#home.offers["Archer Bundle"].products == 3 and home.offers["Blazing Unicorn"].quantities[1].state == S.STATE_SALE)

if packetDir then
	packets = {}
	openStore(1)
	local file = assert(io.open(packetDir .. "/menu.hex", "wb"))
	file:write((packets[1]:gsub(".", function(c)
		return string.format("%02x", c:byte())
	end)))
	file:close()
end

-- examples switched off: nothing changes
local plain = { name = "Batcat", price = 1 }
GameStore.applyExamples({ enabled = false, offers = { { offer = "no such offer" } } })
assert(not pcall(GameStore.applyExamples, { enabled = true, offers = { { offer = "no such offer" } } }))
assert(plain.price == 1)

-- purchases
local function alertOf(packet)
	return packet:byte(1) == 0xE0 and packet:sub(5) or nil
end
local function buy(name)
	local offer = GameStore.getOffersByName(name)[1]
	local values = { offer.id, 0, 0 }
	local function read()
		return table.remove(values, 1)
	end
	packets, history, current.kvs = {}, {}, {}
	parseBuyStoreOffer(1, { getU32 = read, getByte = read })
	local alert, success
	for _, packet in ipairs(packets) do
		alert = alert or alertOf(packet)
		success = success or packet:byte(1) == 0xFE
	end
	return success, alert
end

current = newPlayer(1500)
local ok, alert = buy("Frost Bundle")
assert(ok, alert)
assert(current.coins == 0 and current.outfits[1612] == 3 and current.mounts[210])
assert(#current.inbox == 1 and current.inbox[1].id == ITEM_DECORATION_KIT and current.inbox[1].unwrap == 32784)
assert(#history == 1 and history[1]:find("'Frost Bundle'", 1, true) and history[1]:find("-1500", 1, true))
assert(current.summary[1] == T.OFFER_TYPE_HOUSE and #current.summary == 1)

current.coins = 5000
ok, alert = buy("Frost Bundle")
assert(not ok and current.coins == 5000 and #current.inbox == 1, "bought twice")

-- owning only the mount refuses the whole bundle
current = newPlayer(5000)
current.mounts[23] = true
ok, alert = buy("Archer Bundle")
assert(not ok and alert == "Armoured War Horse: You already have this mount.", alert)
assert(current.coins == 5000 and next(current.outfits) == nil and #current.inbox == 0)

-- the sale price is the one charged
current = newPlayer(1200)
assert(buy("Archer Bundle") and current.coins == 0)

-- supplies: can be bought again, until one of the limits is reached
current = newPlayer(1000)
assert(buy("Hunting Supplies Bundle") and buy("Hunting Supplies Bundle"))
assert(current.coins == 880 and current.prey == 10 and #current.inbox == 4 and current.inbox[1].count == 100)
current.prey = 46
ok, alert = buy("Hunting Supplies Bundle")
assert(not ok and current.prey == 46 and #current.inbox == 4 and current.coins == 880)

-- no room, no capacity or no coins: nothing is delivered
for _, change in ipairs({ { slots = 1999 }, { capacity = 1999 }, { coins = 59 } }) do
	current = newPlayer(1000)
	for key, value in pairs(change) do
		current[key] = value
	end
	local before = current.coins
	ok, alert = buy("Hunting Supplies Bundle")
	assert(not ok and alert and #current.inbox == 0 and current.prey == 0 and current.coins == before, tostring(alert))
end

print("test_gamestore_bundles: ok")
