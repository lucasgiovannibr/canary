function Party:onJoin(player)
	local playerUid = player:getGuid()
	addEvent(function(playerFuncUid)
		local playerEvent = Player(playerFuncUid)
		if not playerEvent then
			return
		end
		local party = playerEvent:getParty()
		if not party then
			return
		end
		party:refreshHazard()
	end, 100, playerUid)
	return true
end

function Party:onLeave(player)
	local playerUid = player:getGuid()
	local members = self:getMembers()
	table.insert(members, self:getLeader())
	local memberUids = {}
	for _, member in ipairs(members) do
		if member:getGuid() ~= playerUid then
			table.insert(memberUids, member:getGuid())
		end
	end

	addEvent(function(playerFuncUid, memberUidsTableEvent)
		local playerEvent = Player(playerFuncUid)
		if playerEvent then
			playerEvent:updateHazard()
		end

		for _, memberUid in ipairs(memberUidsTableEvent) do
			local member = Player(memberUid)
			if member then
				local party = member:getParty()
				if party then
					party:refreshHazard()
					return -- Only one player needs to refresh the hazard for the party
				end
			end
		end
	end, 100, playerUid, memberUids)
	return true
end

function Party:onDisband()
	local members = self:getMembers()
	table.insert(members, self:getLeader())
	local memberIds = {}
	for _, member in ipairs(members) do
		if member:getId() ~= playerId then
			table.insert(memberIds, member:getId())
		end
	end
	addEvent(function()
		for _, memberId in ipairs(memberIds) do
			local member = Player(memberId)
			if member then
				member:updateHazard()
			end
		end
	end, 100)
	return true
end

-- Shared experience bonus by number of distinct vocations in the party (TibiaWiki "Party", read 2026-12-08:
-- 20%, 35%, 70%, 100%; the tibia.com manual 5.3.13 c still shows the older 30% and 60%). Four or more vocations
-- (monks included) stay at 100%. The bonus does not depend on the party size.
local SHARED_EXPERIENCE_BONUS = { [1] = 0.20, [2] = 0.35, [3] = 0.70 }

-- bonusAllowed is false when the creature usually yields less than 20 experience points (manual 5.3.13 c).
function Party:onShareExperience(exp, bonusAllowed)
	local partySize = self:getMemberCount() + 1
	local multiplier = 1
	if bonusAllowed ~= false then
		local vocations = self:getUniqueVocationsCount()
		multiplier = 1 + (SHARED_EXPERIENCE_BONUS[vocations] or (vocations >= 4 and 1.0 or 0))
		-- the reward of Furb of Fun, one of the wizards of The Colours of Magic
		if ColoursOfMagic and ColoursOfMagic.isWinner("orange") then
			multiplier = multiplier + ColoursOfMagic.config.partyBonus
		end
		-- the reward of The Lightbearer
		if Lightbearer and Lightbearer.quest.reward then
			multiplier = multiplier + Lightbearer.config.partyBonus
		end
	end

	-- even division, rounded up to the next integer (manual 5.3.13 c)
	return math.ceil((exp * multiplier) / partySize)
end
