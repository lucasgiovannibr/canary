-- Cyclopedia Map: raids running now and raids of the next hour (rules in data/libs/systems/cyclopedia_map.lua).
if not CyclopediaMap then
	dofile(CORE_DIRECTORY .. "/libs/systems/cyclopedia_map.lua")
end

local creatures = GlobalEvent("CyclopediaMapCreatures")

-- reads the spawns of the whole map once, before the first login
function creatures.onStartup()
	CyclopediaMap.getSubareaCreatures()
	return true
end

creatures:register()

local raids = GlobalEvent("CyclopediaMapRaids")

function raids.onThink(interval, lastExecution)
	CyclopediaMap.updateRaids()
	return true
end

raids:interval(10 * 1000)
raids:register()
