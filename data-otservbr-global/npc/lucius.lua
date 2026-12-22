local internalNpcName = "Lucius"
local npcType = Game.createNpcType(internalNpcName)
local npcConfig = {}

npcConfig.name = internalNpcName
npcConfig.description = internalNpcName

npcConfig.health = 100
npcConfig.maxHealth = npcConfig.health
npcConfig.walkInterval = 2000
npcConfig.walkRadius = 2

npcConfig.outfit = {
	lookType = 325,
	lookHead = 76,
	lookBody = 79,
	lookLegs = 117,
	lookFeet = 114,
	lookAddons = 3,
}

npcConfig.flags = {
	floorchange = false,
	profession = "normal",
}
npcConfig.speechBubble = SPEECHBUBBLE_NORMAL

local keywordHandler = KeywordHandler:new()
local npcHandler = NpcHandler:new(keywordHandler)

npcType.onThink = function(npc, interval)
	npcHandler:onThink(npc, interval)
end

npcType.onAppear = function(npc, creature)
	npcHandler:onAppear(npc, creature)
end

npcType.onDisappear = function(npc, creature)
	npcHandler:onDisappear(npc, creature)
end

npcType.onMove = function(npc, creature, fromPosition, toPosition)
	npcHandler:onMove(npc, creature, fromPosition, toPosition)
end

npcType.onSay = function(npc, creature, type, message)
	npcHandler:onSay(npc, creature, type, message)
end

npcType.onCloseChannel = function(npc, creature)
	npcHandler:onCloseChannel(npc, creature)
end

-- ASSUMED(15.40): his words, and that he leads to the hall of the lightbearers and back

local function creatureSayCallback(npc, creature, type, message)
	local player = Player(creature)
	if not player or not npcHandler:checkInteraction(npc, creature) then
		return false
	end
	local playerId = player:getId()
	local config, inHall = Lightbearer.config, npc:getPosition():isInRange(Lightbearer.config.hall.from, Lightbearer.config.hall.to)
	if inHall then
		if MsgContains(message, "back") or MsgContains(message, "yalahar") then
			player:teleportTo(config.lucius)
			config.lucius:sendMagicEffect(CONST_ME_TELEPORT)
		end
	elseif MsgContains(message, "light") or MsgContains(message, "torch") then
		if not LightbearerActive then
			npcHandler:say("The veil between the worlds is safe for now.", npc, creature)
		elseif Lightbearer.hasFailed() then
			npcHandler:say("One of the basins has gone out. We have failed.", npc, creature)
		else
			npcHandler:say("Ten basins have to burn day and night to hold back the darkness. Will you be a lightbearer and take a magical torch?", npc, creature)
			npcHandler:setTopic(playerId, 1)
		end
	elseif MsgContains(message, "basin") then
		local names = {}
		for _, basin in ipairs(config.basins) do
			names[#names + 1] = basin.name
		end
		npcHandler:say("The basins burn in " .. table.concat(names, ", ") .. ".", npc, creature)
	elseif MsgContains(message, "reward") then
		if Lightbearer.canClaim(player, os.time()) then
			player:teleportTo(config.hall.entrance)
			config.hall.entrance:sendMagicEffect(CONST_ME_TELEPORT)
		else
			npcHandler:say("Rewards are for those who kept the {basins} burning, when everything is over.", npc, creature)
		end
	elseif npcHandler:getTopic(playerId) == 1 then
		npcHandler:setTopic(playerId, 0)
		if not MsgContains(message, "yes") then
			npcHandler:say("May the light be with you anyway.", npc, creature)
		elseif player:getItemCount(config.torch) > 0 then
			npcHandler:say("You already have a torch. Use it on the {basins}!", npc, creature)
		elseif player:addItem(config.torch, 1, false) then
			npcHandler:say("Take this torch and use it on the {basins}. Beware, the darkness will try to stop you!", npc, creature)
		else
			npcHandler:say("You have no room for the torch.", npc, creature)
		end
	end
	return true
end
npcHandler:setCallback(CALLBACK_MESSAGE_DEFAULT, creatureSayCallback)
npcHandler:setMessage(MESSAGE_GREET, "Greetings, |PLAYERNAME|. Have you come to bear the {light}, or for your {reward}?")
npcHandler:setMessage(MESSAGE_FAREWELL, "May the light guide you.")
npcHandler:setMessage(MESSAGE_WALKAWAY, "May the light guide you.")

npcHandler:addModule(FocusModule:new(), npcConfig.name, true, true, true)

-- npcType registering the npcConfig table
npcType:register(npcConfig)
