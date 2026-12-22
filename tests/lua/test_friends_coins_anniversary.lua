-- Run: luajit tests/lua/test_friends_coins_anniversary.lua [source-root]
-- Loads the real Anniversary Calendar, the friend system and the Store reader with a fake database.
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

local function eq(actual, expected, label)
	if actual ~= expected then
		error((label or "value") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
	end
end

-- fake database: rows by a piece of the query
local answers = {}
db = {
	query = function()
		return true
	end,
	storeQuery = function(query)
		for piece, rows in pairs(answers) do
			if query:find(piece, 1, true) and #rows > 0 then
				return { rows = rows, at = 1 }
			end
		end
		return false
	end,
}
Result = {
	getNumber = function(result, column)
		return result.rows[result.at][column]
	end,
	getString = function(result, column)
		return tostring(result.rows[result.at][column])
	end,
	next = function(result)
		result.at = result.at + 1
		return result.at <= #result.rows
	end,
	free = function() end,
}

-- Anniversary Calendar ---------------------------------------------------------------------------------------------
configManager = {
	getString = function()
		return "06:00"
	end,
}
configKeys = {}
dofile(sourceRoot .. "/data/modules/scripts/anniversary_calendar/anniversary_calendar.lua")

local realTime = os.time
local function at(year, month, day, hour)
	local now = realTime({ year = year, month = month, day = day, hour = hour, min = 0, sec = 0 })
	os.time = function(date)
		return date and realTime(date) or now
	end
end

local function newPlayer(claims)
	local kv = { claimed = {} }
	for index = 0, claims - 1 do
		kv.claimed[tostring(index)] = true
	end
	local scope = {
		get = function(_, key)
			return kv[key]
		end,
		set = function(_, key, value)
			kv[key] = value
		end,
	}
	local player = { mounts = {}, achievements = {} }
	function player:kv()
		return {
			scoped = function()
				return scope
			end,
		}
	end
	function player:addMount(id)
		self.mounts[#self.mounts + 1] = id
		return true
	end
	function player:addAchievement(name)
		self.achievements[#self.achievements + 1] = name
	end
	return player
end

local calendar = AnniversaryCalendar
test("the NPC is there from December 1 to January 15, at the server save", function()
	at(2026, 12, 1, 5)
	eq(calendar.isRunning(), false, "before the save")
	at(2026, 12, 1, 7)
	eq(calendar.isRunning(), true, "first day")
	at(2027, 1, 15, 5)
	eq(calendar.isRunning(), true, "last hours")
	at(2027, 1, 15, 7)
	eq(calendar.isRunning(), false, "over")
end)
test("the mounts are handed out from January 7 to 15", function()
	at(2027, 1, 7, 5)
	eq(calendar.mountWindow(), "soon")
	at(2027, 1, 7, 7)
	eq(calendar.mountWindow(), "open")
	at(2027, 1, 15, 7)
	eq(calendar.mountWindow(), "over")
end)
test("30 claims give one mount, once, with its achievement", function()
	at(2027, 1, 10, 12)
	local short = newPlayer(29)
	eq(calendar.mountState(short), "claims")
	eq(calendar.giveMount(short, "horse", "red"), false, "29 claims")
	local player = newPlayer(30)
	eq(calendar.mountState(player), "ready")
	eq(calendar.giveMount(player, "horse", "achievement"), false, "not a colour")
	eq(calendar.giveMount(player, "horse", "purple"), false, "unknown colour")
	eq(calendar.giveMount(player, "spider", "green"), true, "mount")
	eq(player.mounts[1], 244, "Green Spidey")
	eq(player.achievements[1], "Eight Legs to Party")
	eq(calendar.giveMount(player, "horse", "red"), false, "second mount")
	eq(#player.mounts, 1, "mounts")
end)
test("no mount outside the days", function()
	at(2027, 1, 6, 12)
	eq(calendar.giveMount(newPlayer(36), "horse", "red"), false)
end)
os.time = realTime

-- friends: the accounts that may inspect ---------------------------------------------------------------------------
test("inspection by friend group", function()
	local received
	local character = {
		getAccountId = function()
			return 7
		end,
		-- nobody has a character of this account in a list
		hasCharacterInfoAccess = function()
			return false
		end,
		setInspectFriends = function(_, everyone, accounts)
			received = { everyone = everyone, accounts = table.concat(accounts, ",") }
		end,
	}
	Game = {
		getPlayers = function()
			return { character }
		end,
	}
	dofile(sourceRoot .. "/data/libs/systems/friends.lua")
	answers = {
		account_friend_settings = {
			{ friend_group = 0, show_character_info = 0, show_account_info = 0, allow_inspect = 0 },
			{ friend_group = 1, show_character_info = 0, show_account_info = 0, allow_inspect = 1 },
			{ friend_group = 2, show_character_info = 0, show_account_info = 0, allow_inspect = 0 },
		},
		account_friends = { { friend_account_id = 11, friend_group = 1 }, { friend_account_id = 12, friend_group = 2 } },
	}
	-- the key of the settings is a longer name than the one of the list: keep only the query that applies
	local store = db.storeQuery
	db.storeQuery = function(query)
		if query:find("`account_friends`", 1, true) then
			return { rows = answers.account_friends, at = 1 }
		elseif query:find("account_friend_settings", 1, true) then
			return { rows = answers.account_friend_settings, at = 1 }
		end
		return false
	end
	local groups = FriendSystem.getSettings(7)
	local open, closed
	for group, setting in pairs(groups) do
		if group == 1 then
			open = setting.allowInspect
		elseif group == 2 then
			closed = setting.allowInspect
		end
	end
	eq(open, true, "group 1")
	eq(closed, false, "group 2")
	FriendSystem.refreshInspection(7)
	eq(received.everyone, false, "everyone")
	eq(received.accounts, "11", "accounts")
	answers.account_friend_settings[1] = nil
	received = nil
	FriendSystem.refreshInspection(99)
	eq(received, nil, "nobody online in this account")
	db.storeQuery = store
end)

-- coins sold in parts ----------------------------------------------------------------------------------------------
test("coins sold in parts: one answer with all the sales", function()
	local sent
	package.loaded["gamestore.helpers"] = {}
	package.loaded["gamestore.senders"] = {
		sendTransactionDetails = function(_, _, details)
			sent = details
		end,
	}
	GameStore = { RecivedPackets = { C_GetTransactionDetails = 0xC9 }, StoreErrors = {}, PurchaseDataTypes = {}, TransactionCurrency = { TIBIA_COINS = 0, GOLD = 1 } }
	Player = function()
		return {
			getAccountId = function()
				return 7
			end,
		}
	end
	local parsers = assert(loadfile(sourceRoot .. "/data/libs/gamestore/parsers.lua"))()
	local player = {
		getId = function()
			return 1
		end,
		getVocation = function()
			return {
				getId = function()
					return 1
				end,
			}
		end,
	}
	local message = {
		getU32 = function()
			return 500
		end,
	}
	local single = { time = 100, description = "x", coin_amount = -25, character_name = "Seller", coins = 25, piece_price = 10, total_price = 250, offer_id = 9, offer_created = 50 }
	local sales = {
		{ time = 100, description = "x", character_name = "Seller", coins = 25, piece_price = 10, total_price = 250, offer_left = 75 },
		{ time = 200, description = "x", character_name = "Seller", coins = 50, piece_price = 10, total_price = 500, offer_left = 25 },
	}
	local open = { { amount = 25 } }
	db.storeQuery = function(query)
		local rows = query:find("market_offers", 1, true) and open or query:find("ORDER BY", 1, true) and sales or { single }
		return #rows > 0 and { rows = rows, at = 1 } or false
	end
	parsers.onRecvbyte(player, message, 0xC9)
	eq(#sent.parts, 2, "parts")
	eq(sent.totalCoins, 100, "total")
	eq(sent.soldCoins, 75, "sold")
	eq(sent.coinsInMarket, 25, "in the Market")
	eq(sent.receivedGold, 750, "gold")
	eq(sent.parts[2].balance, 500, "gold of the second sale")

	open = {}
	parsers.onRecvbyte(player, message, 0xC9)
	eq(sent.coinsInMarket, 0, "offer cancelled")

	sales = { { time = 100, description = "x", character_name = "Seller", coins = 25, piece_price = 10, total_price = 250, offer_left = 0 } }
	parsers.onRecvbyte(player, message, 0xC9)
	eq(sent.parts, nil, "sold at once: the single form")
	eq(sent.coins, -25, "coins")
	single.offer_id = 0
	parsers.onRecvbyte(player, message, 0xC9)
	eq(sent.parts, nil, "sale older than the columns")
end)

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
