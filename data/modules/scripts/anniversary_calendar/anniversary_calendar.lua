-- Anniversary Calendar (Winter Update 2026), only for OTClient 15.40: one reward per day from December 1 to January 7, a
-- bonus of +1% XP for each reward claimed and the Anniversary Mount for 30 claims.
--
-- Packet 0x5A (server -> client), the layout of the official 15.40 client (client.exe, functions 140676940 and 140567270):
--   bool open (1 shows the window), u8 claims, u8 required claims, u8 days,
--   per day: u8 n, n x { s32 amount, u8 unit character ('%' shows a percentage, 'x' a multiplier), string tooltip text,
--            u8 reward type }, u8 state (0 locked, 1 available, 2 claimed, 3 expired: ASSUMED(15.40)), bool (the client
--            asks a confirmation before claiming when it is 1: we send 0), bool isToday (ASSUMED(15.40)), bool hasTimer,
--            [u32 seconds: for a locked day the time until it unlocks, for an available one the time left to claim it]
-- The date of each day is not sent: the client has the titles "December 01" to "January 09" and uses the index.
-- The reward type numbers (our KIND table) are ASSUMED(15.40): the official table of 14 types was not decoded.
-- Packet 0x5E (client -> server): u8 index of the day (0 = first day).
AnniversaryCalendar = AnniversaryCalendar or {}

local SERVER_PACKET = 0x5A
local CLIENT_PACKET = 0x5E

local KIND = { cosmeticTokens = 1, proficiencyXp = 2, huntingPoints = 3, transcendence = 4, presents = 5, preyWildcards = 6 }

AnniversaryCalendar.config = {
	startYear = 2026,
	startMonth = 12,
	startDay = 1,
	days = 38, -- December 1 to January 7
	requiredClaims = 30,
	claimWindow = 2 * 86400, -- each reward can be claimed for two days after it unlocks
	xpPercentPerClaim = 1,
	proficiencyBoostSeconds = 2 * 3600,
	presentItemId = 3599, -- candy cane
}

-- The first six days follow the screenshots of the official client; the rest repeats the same kinds (our own list)
local PATTERN = {
	{ kind = KIND.cosmeticTokens, amount = 5, text = "Cosmetic Reward Tokens" },
	{ kind = KIND.proficiencyXp, amount = 100, text = "Weapon Proficiency XP for 2h" },
	{ kind = KIND.huntingPoints, amount = 1000, text = "Hunting Task Points" },
	{ kind = KIND.transcendence, amount = 1, text = "Transcendence for 2h" },
	{ kind = KIND.cosmeticTokens, amount = 5, text = "Cosmetic Reward Tokens" },
	{ kind = KIND.presents, amount = 2, text = "Presents from Santa Claus" },
}

local function reward(day)
	return PATTERN[((day - 1) % #PATTERN) + 1]
end

local function startTime()
	local config = AnniversaryCalendar.config
	return os.time({ year = config.startYear, month = config.startMonth, day = config.startDay, hour = 0, min = 0, sec = 0 })
end

-- Unit character sent with each amount: '%' for percentages, 'x' (the client writes "5 x text") for counts
local UNIT_PERCENT = string.byte("%")
local UNIT_COUNT = string.byte("x")
local PERCENT_KINDS = { [KIND.proficiencyXp] = true, [KIND.transcendence] = true }

local function scoped(player)
	return player:kv():scoped("anniversary-calendar")
end

local function isOtClient(player)
	local client = player:getClient()
	return client.os >= CLIENTOS_OTCLIENT_LINUX and client.os <= CLIENTOS_OTCLIENT_MAC and client.version >= 1540
end

local function claimedDays(player)
	return scoped(player):get("claimed") or {}
end

local function countClaims(claimed)
	local total = 0
	for _ in pairs(claimed) do
		total = total + 1
	end
	return total
end

-- 0 locked, 1 available, 2 claimed, 3 expired; the second value is the seconds for the timer
local function dayState(index, now, claimed)
	if claimed[tostring(index)] then
		return 2
	end
	local unlock = startTime() + index * 86400
	if now < unlock then
		return 0, unlock - now
	end
	local expire = unlock + AnniversaryCalendar.config.claimWindow
	if now >= expire then
		return 3
	end
	return 1, expire - now
end

function AnniversaryCalendar.getXpPercent(player)
	if not isOtClient(player) then
		return 0
	end
	return countClaims(claimedDays(player)) * AnniversaryCalendar.config.xpPercentPerClaim
end

function AnniversaryCalendar.send(player, open)
	if not isOtClient(player) then
		return
	end
	local config = AnniversaryCalendar.config
	local now = os.time()
	local claimed = claimedDays(player)
	local msg = NetworkMessage()
	msg:addByte(SERVER_PACKET)
	msg:addByte(open and 1 or 0)
	msg:addByte(countClaims(claimed))
	msg:addByte(config.requiredClaims)
	msg:addByte(config.days)
	local lockedShown = false
	for index = 0, config.days - 1 do
		local entry = reward(index + 1)
		msg:addByte(1)
		msg:addU32(entry.amount)
		msg:addByte(PERCENT_KINDS[entry.kind] and UNIT_PERCENT or UNIT_COUNT)
		msg:addString(entry.text)
		msg:addByte(entry.kind)
		local state, seconds = dayState(index, now, claimed)
		if state == 0 then
			-- as in the official client: only the next locked day shows the countdown
			if lockedShown then
				seconds = nil
			end
			lockedShown = true
		end
		msg:addByte(state)
		msg:addByte(0) -- no confirmation before claiming
		msg:addByte(state == 1 and 1 or 0) -- today's reward: the one that can be claimed now
		msg:addByte(seconds and 1 or 0)
		if seconds then
			msg:addU32(seconds)
		end
	end
	msg:sendToPlayer(player)
end

local function grant(player, entry)
	local config = AnniversaryCalendar.config
	if entry.kind == KIND.cosmeticTokens then
		player:setCosmeticTokens(player:getCosmeticTokens() + entry.amount)
	elseif entry.kind == KIND.huntingPoints then
		player:addTaskHuntingPoints(entry.amount)
	elseif entry.kind == KIND.proficiencyXp then
		-- read by the weapon proficiency (weapon_proficiency.cpp): the gain is multiplied while it lasts
		scoped(player):set("proficiency-boost-until", os.time() + config.proficiencyBoostSeconds)
		scoped(player):set("proficiency-boost-percent", entry.amount)
	elseif entry.kind == KIND.transcendence then
		-- the effect of Transcendence does not exist in this server: only the timer is kept
		scoped(player):set("transcendence-until", os.time() + config.proficiencyBoostSeconds)
	elseif entry.kind == KIND.preyWildcards then
		player:addPreyCards(entry.amount)
	elseif entry.kind == KIND.presents then
		local inbox = player:getStoreInbox()
		local item = inbox and inbox:addItem(config.presentItemId, entry.amount)
		if not item then
			return false
		end
	end
	return true
end

function AnniversaryCalendar.claim(player, index)
	local config = AnniversaryCalendar.config
	if index < 0 or index >= config.days then
		return false
	end
	local claimed = claimedDays(player)
	local state = dayState(index, os.time(), claimed)
	if state ~= 1 then
		player:sendCancelMessage("This reward cannot be claimed now.")
		return false
	end
	if not grant(player, reward(index + 1)) then
		player:sendCancelMessage("Something went wrong and we could not deliver your reward.")
		return false
	end
	claimed[tostring(index)] = true
	scoped(player):set("claimed", claimed)
	if countClaims(claimed) == config.requiredClaims then
		-- the Anniversary Mount is not defined yet: only the eligibility is recorded
		scoped(player):set("mount-eligible", true)
		player:sendTextMessage(MESSAGE_EVENT_ADVANCE, "You are now eligible for the Anniversary Mount.")
	end
	return true
end

function onRecvbyte(player, msg, byte)
	if byte ~= CLIENT_PACKET or not isOtClient(player) then
		return
	end
	if msg:getUnreadBytes() < 1 then
		return
	end
	AnniversaryCalendar.claim(player, msg:getByte())
	AnniversaryCalendar.send(player, false)
end
