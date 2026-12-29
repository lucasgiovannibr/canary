-- Bonus Analyser (project extension, OTClient only): tells the client the bonuses it cannot know by itself, in the
-- extended opcode 232. The XP boosts are not here: they already come in the official 0xA0.
-- One line per bonus, fields separated by tabs: kind, name, item id (0 = none), seconds left, total seconds, 1 when the
-- time runs by itself or 0 when it only runs as the player gains experience.
-- Kinds: E global event, P active potion, C potion cooldown, F food cooldown.
BonusAnalyser = {
	OPCODE = 232,
	-- cooldowns of the special foods: the cupcakes have one each, the other dishes share one
	FOOD_SCOPES = {
		"special-foods-cooldown",
		"blueberry-cupcake-cooldown",
		"strawberry-cupcake-cooldown",
		"lemon-cupcake-cooldown",
	},
}

local function addLine(lines, kind, name, itemId, left, total, running)
	table.insert(lines, table.concat({ kind, name, itemId, math.floor(left), math.floor(math.max(total, left)), running and 1 or 0 }, "\t"))
end

function BonusAnalyser.build(player)
	local lines = {}
	local now = os.time()

	for _, event in ipairs(EventsScheduler.getActiveEvents()) do
		addLine(lines, "E", event.name, 0, event.endTime - now, event.endTime - event.startTime, true)
	end

	Concoction.eachStatus(player, function(concoction, active, cooldown)
		if active > 0 then
			addLine(lines, "P", concoction.name, concoction.id, active, concoction:totalDuration(), concoction:tickType() == ConcoctionTickType.Online)
		end
		if cooldown > 0 then
			addLine(lines, "C", concoction.name, concoction.id, cooldown, concoction:cooldown(), true)
		end
	end)

	local foods = player:kv():scoped("food-cooldown")
	for _, scope in ipairs(BonusAnalyser.FOOD_SCOPES) do
		local left = player:getExhaustion(scope)
		if left > 0 then
			-- a cooldown started before the food was stored has no item
			local itemId = foods:get(scope) or 0
			local name = itemId > 0 and ItemType(itemId):getName() or "special food"
			addLine(lines, "F", name, itemId, left, foods:get(scope .. "-total") or left, true)
		end
	end
	return table.concat(lines, "\n")
end

function BonusAnalyser.send(player)
	if player:isUsingOtClient() then
		player:sendExtendedOpcode(BonusAnalyser.OPCODE, BonusAnalyser.build(player))
	end
end

function BonusAnalyser.setFood(player, scope, seconds, itemId)
	local foods = player:kv():scoped("food-cooldown")
	foods:set(scope, itemId)
	foods:set(scope .. "-total", seconds)
	BonusAnalyser.send(player)
end
