-- The gift that the "Welcome back!" window of the client promises to an account that was away for long: 7 days of premium, an XP boost
-- and a set of blessings for the first character that logs in, which spawns in the temple of Thais if it is already on the main
-- continent. The web login service shows the window with the same number of days (OT_RETURNER_INACTIVE_DAYS).
-- ASSUMED(15.40): the number of days (6 months, from the answer of a fan site), the length and the strength of the boost (the ones of the
-- Store) and that the set is one of each of the seven regular blessings.
Returner = {
	inactiveDays = 180, -- 0 turns it off
	premiumDays = 7,
	boostPercent = 50,
	boostTime = 60 * 60, -- seconds
	maxBlessings = 5,
	beginnerTowns = { ["Dawnport"] = true, ["Dawnport Tutorial"] = true, ["Rookgaard"] = true, ["Rookgaard Tutorial Island"] = true, ["Island of Destiny"] = true },
}

local function granted()
	return kv.scoped("returner")
end

-- The time of the last login of any character of the account; the new login is not in the database yet
---@return number 0 when the account never played
function Returner.getLastVisit(accountId)
	local last = 0
	local result = db.storeQuery("SELECT MAX(GREATEST(`lastlogin`, `lastlogout`)) AS `last` FROM `players` WHERE `account_id` = " .. accountId)
	if result then
		last = Result.getNumber(result, "last")
		Result.free(result)
	end
	return last
end

function Returner.isReturner(accountId, lastVisit, now)
	local limit = Returner.inactiveDays * 24 * 60 * 60
	if limit <= 0 or lastVisit <= 0 or now - lastVisit < limit then
		return false
	end
	-- the database only knows of this login when the character is saved
	return now - (tonumber(granted():get(tostring(accountId))) or 0) >= limit
end

function Returner.giveReward(player, accountId, now)
	granted():set(tostring(accountId), now)

	player:addPremiumDays(Returner.premiumDays)
	if configManager.getBoolean(configKeys.VIP_SYSTEM_ENABLED) then
		player:onAddVip(Returner.premiumDays)
	end
	player:setXpBoostPercent(Returner.boostPercent)
	player:setXpBoostTime(player:getXpBoostTime() + Returner.boostTime)
	for _, blessing in pairs(Blessings.All) do
		if blessing.type ~= Blessings.Types.PvP and player:getBlessingCount(blessing.id) < Returner.maxBlessings then
			player:addBlessing(blessing.id, 1, Blessings.HistoryType.COMPENSATION)
		end
	end
	player:sendTextMessage(MESSAGE_EVENT_ADVANCE, string.format("Welcome back! King Tibianus has given you %d days of Premium Time, an XP boost and a set of blessings.", Returner.premiumDays))
end

-- Characters that never left the beginner islands stay there
function Returner.getSpawn(player)
	local town, thais = player:getTown(), Town("Thais")
	if not town or not thais or Returner.beginnerTowns[town:getName()] then
		return nil
	end
	return thais:getTemplePosition()
end

local login = CreatureEvent("ReturnerLogin")
function login.onLogin(player)
	local accountId, now = player:getAccountId(), os.time()
	if not Returner.isReturner(accountId, Returner.getLastVisit(accountId), now) then
		return true
	end
	Returner.giveReward(player, accountId, now)
	local spawn = Returner.getSpawn(player)
	if spawn then
		addEvent(function(playerId)
			local returner = Player(playerId)
			if returner then
				returner:teleportTo(spawn)
				spawn:sendMagicEffect(CONST_ME_TELEPORT)
			end
		end, 100, player:getId())
	end
	return true
end
login:register()
