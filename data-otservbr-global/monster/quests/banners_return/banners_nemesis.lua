-- Banner's Nemesis, Banner's Return Quest, 15.40.
-- Fonte: TibiaWiki/Fandom (lido em 2026-12-05): mitigation 3.69, terra 60% de dano recebido, tempo maximo de luta 900 s,
-- boss. raceId 2902 e lookType 1992 do staticdata do client 15.40.
-- ASSUMED(15.40): vida, experiencia, ataques, defesas, velocidade, corpo, Bosstiary e todo o loot (a wiki nao tem tabela).
-- As botas "corrupted moonsilver" (15.40) entram como pecas do pity "so ate o 1o drop"; a janela 0x2F deste boss segue
-- em aberto (P11 do guia 24 do OTClient), entao ele nao tem textos registrados no Boss Difficulty System.
local mType = Game.createMonsterType("Banner's Nemesis")
local monster = {}

monster.description = "Banner's Nemesis"
monster.experience = 4000000 -- ASSUMED(15.40)
monster.outfit = {
	lookType = 1992,
	lookHead = 0,
	lookBody = 0,
	lookLegs = 0,
	lookFeet = 0,
	lookAddons = 1,
	lookMount = 0,
}

monster.health = 500000 -- ASSUMED(15.40)
monster.maxHealth = 500000
monster.race = "blood"
monster.corpse = 18126 -- ASSUMED(15.40)
monster.speed = 250 -- ASSUMED(15.40)
monster.manaCost = 0

monster.changeTarget = {
	interval = 4000,
	chance = 10,
}

monster.bosstiary = {
	bossRaceId = 2902,
	bossRace = RARITY_ARCHFOE, -- ASSUMED(15.40)
}

monster.strategiesTarget = {
	nearest = 70,
	health = 10,
	damage = 10,
	random = 10,
}

monster.flags = {
	summonable = false,
	attackable = true,
	hostile = true,
	convinceable = false,
	pushable = false,
	rewardBoss = true,
	illusionable = false,
	canPushItems = true,
	canPushCreatures = true,
	staticAttackChance = 90,
	targetDistance = 1,
	runHealth = 0,
	healthHidden = false,
	isBlockable = false,
	canWalkOnEnergy = true,
	canWalkOnFire = true,
	canWalkOnPoison = true,
}

monster.light = {
	level = 0,
	color = 0,
}

monster.voices = {
	interval = 5000,
	chance = 10,
}

monster.loot = {
	{ name = "crystal coin", chance = 100000, minCount = 15, maxCount = 40 },
	{ name = "ultimate mana potion", chance = 30000, minCount = 20, maxCount = 30 },
	{ name = "supreme health potion", chance = 30000, minCount = 5, maxCount = 10 },
	{ name = "ultimate spirit potion", chance = 20000, minCount = 10, maxCount = 20 },
	{ name = "giant emerald", chance = 20000 },
	{ name = "giant sapphire", chance = 20000 },
	{ id = 55131, chance = 1000 }, -- corrupted moonsilver sabatons
	{ id = 55132, chance = 1000 }, -- corrupted moonsilver scorchsteps
	{ id = 55228, chance = 1000 }, -- corrupted moonsilver footwraps
	{ id = 55229, chance = 1000 }, -- corrupted moonsilver flamestrider
	{ id = 55230, chance = 1000 }, -- corrupted moonsilver ashstrider
}

-- ASSUMED(15.40): a wiki nao publica os ataques; resistencia a terra sugere criatura de terra.
monster.attacks = {
	{ name = "melee", interval = 2000, chance = 100, minDamage = -1300, maxDamage = -3200 },
	{ name = "combat", interval = 2000, chance = 20, type = COMBAT_EARTHDAMAGE, minDamage = -1600, maxDamage = -2500, radius = 3, effect = CONST_ME_SMALLPLANTS, target = false },
	{ name = "combat", interval = 2000, chance = 15, type = COMBAT_EARTHDAMAGE, minDamage = -1400, maxDamage = -2300, range = 7, radius = 2, shootEffect = CONST_ANI_EARTH, effect = CONST_ME_SMALLPLANTS, target = true },
	{ name = "combat", interval = 2000, chance = 15, type = COMBAT_PHYSICALDAMAGE, minDamage = -1500, maxDamage = -2600, length = 5, spread = 0, effect = CONST_ME_EXPLOSIONHIT, target = false },
}

monster.defenses = {
	defense = 140,
	armor = 140,
	mitigation = 3.69,
	{ name = "combat", interval = 3000, chance = 10, type = COMBAT_HEALING, minDamage = 1500, maxDamage = 3000, effect = CONST_ME_MAGIC_BLUE, target = false },
}

monster.elements = {
	{ type = COMBAT_PHYSICALDAMAGE, percent = 0 },
	{ type = COMBAT_ENERGYDAMAGE, percent = 0 },
	{ type = COMBAT_EARTHDAMAGE, percent = 40 },
	{ type = COMBAT_FIREDAMAGE, percent = 0 },
	{ type = COMBAT_LIFEDRAIN, percent = 0 },
	{ type = COMBAT_MANADRAIN, percent = 0 },
	{ type = COMBAT_DROWNDAMAGE, percent = 0 },
	{ type = COMBAT_ICEDAMAGE, percent = 0 },
	{ type = COMBAT_HOLYDAMAGE, percent = 0 },
	{ type = COMBAT_DEATHDAMAGE, percent = 0 },
}

monster.immunities = {
	{ type = "paralyze", condition = true },
	{ type = "outfit", condition = false },
	{ type = "invisible", condition = true },
	{ type = "bleed", condition = false },
}

mType:register(monster)
