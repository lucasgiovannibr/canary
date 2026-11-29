-- "Details" of a Store history row, asked by OTClient (extended opcode).
-- Request: the id of the history row.
-- Answer: "ok|time|coins|piecePrice|totalPrice|character|description", "none|date" (rows older than the
-- first detailed one), "none|" (no details at all) or "wait".
local OPCODE_STORE_HISTORY_DETAILS = 225
local COOLDOWN = 500 -- ms

local lastRequest = {}

local storeHistoryDetails = CreatureEvent("StoreHistoryDetails")

local function firstDetailedDate()
	local resultId = db.storeQuery("SELECT MIN(h.`time`) AS `first` FROM `store_history` h INNER JOIN `store_history_market` m ON m.`history_id` = h.`id`")
	if not resultId then
		return ""
	end

	local first = Result.getNumber(resultId, "first")
	Result.free(resultId)
	return first > 0 and os.date("%Y-%m-%d", first) or ""
end

function storeHistoryDetails.onExtendedOpcode(player, opcode, buffer)
	if opcode ~= OPCODE_STORE_HISTORY_DETAILS then
		return true
	end

	local id = buffer:match("^%d+$") and tonumber(buffer)
	if not id then
		return true
	end

	local now = systemTime()
	local playerId = player:getId()
	if now - (lastRequest[playerId] or 0) < COOLDOWN then
		player:sendExtendedOpcode(OPCODE_STORE_HISTORY_DETAILS, "wait")
		return true
	end
	lastRequest[playerId] = now

	-- only a row of the player's own account
	local resultId = db.storeQuery("SELECT h.`time`, h.`description`, m.`character_name`, m.`coins`, m.`piece_price`, m.`total_price` FROM `store_history` h INNER JOIN `store_history_market` m ON m.`history_id` = h.`id` WHERE h.`id` = " .. id .. " AND h.`account_id` = " .. player:getAccountId())
	if not resultId then
		player:sendExtendedOpcode(OPCODE_STORE_HISTORY_DETAILS, "none|" .. firstDetailedDate())
		return true
	end

	local answer = table.concat({
		"ok",
		Result.getNumber(resultId, "time"),
		Result.getNumber(resultId, "coins"),
		Result.getNumber(resultId, "piece_price"),
		Result.getNumber(resultId, "total_price"),
		Result.getString(resultId, "character_name"),
		Result.getString(resultId, "description"),
	}, "|")
	Result.free(resultId)
	player:sendExtendedOpcode(OPCODE_STORE_HISTORY_DETAILS, answer)
	return true
end

storeHistoryDetails:register()
