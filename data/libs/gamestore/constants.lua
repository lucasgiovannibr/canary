local GameStore = {
	ModuleName = "GameStore",
	Developers = { "Cjaker", "metabob", "Rick", "Dudantas" },
	Version = "2.0",
	LastUpdated = "21-10-2025 9:37PM",
}

GameStore.OfferTypes = {
	OFFER_TYPE_NONE = 0,
	OFFER_TYPE_ITEM = 1,
	OFFER_TYPE_STACKABLE = 2,
	OFFER_TYPE_CHARGES = 3,
	OFFER_TYPE_OUTFIT = 4,
	OFFER_TYPE_OUTFIT_ADDON = 5,
	OFFER_TYPE_MOUNT = 6,
	OFFER_TYPE_NAMECHANGE = 7,
	OFFER_TYPE_SEXCHANGE = 8,
	OFFER_TYPE_HOUSE = 9,
	OFFER_TYPE_EXPBOOST = 10,
	OFFER_TYPE_PREYSLOT = 11,
	OFFER_TYPE_PREYBONUS = 12,
	OFFER_TYPE_TEMPLE = 13,
	OFFER_TYPE_BLESSINGS = 14,
	OFFER_TYPE_PREMIUM = 15,
	-- 16, -- Empty
	OFFER_TYPE_ALLBLESSINGS = 17,
	OFFER_TYPE_INSTANT_REWARD_ACCESS = 18,
	OFFER_TYPE_CHARMS = 19,
	OFFER_TYPE_HIRELING = 20,
	OFFER_TYPE_HIRELING_NAMECHANGE = 21,
	OFFER_TYPE_HIRELING_SEXCHANGE = 22,
	OFFER_TYPE_HIRELING_SKILL = 23,
	OFFER_TYPE_HIRELING_OUTFIT = 24,
	OFFER_TYPE_WEEKLY_TASK_EXPANSION = 25,
	OFFER_TYPE_ITEM_BED = 26,
	OFFER_TYPE_ITEM_UNIQUE = 27,
	OFFER_TYPE_DEATH_REDEMPTION = 28,
	-- bought through the dialogs that 0xE1 opens (types 2 and 4) and paid only when the dialog is answered (0xE9)
	OFFER_TYPE_WORLD_TRANSFER = 29,
	OFFER_TYPE_MAIN_CHARACTER_CHANGE = 30,
	-- several offers of the catalog for one price (offer.products)
	OFFER_TYPE_BUNDLE = 31,
}

-- what a bundle may contain: types delivered without asking anything to the player
GameStore.BundleProductTypes = {
	[GameStore.OfferTypes.OFFER_TYPE_OUTFIT] = true,
	[GameStore.OfferTypes.OFFER_TYPE_MOUNT] = true,
	[GameStore.OfferTypes.OFFER_TYPE_HOUSE] = true,
	[GameStore.OfferTypes.OFFER_TYPE_STACKABLE] = true,
	[GameStore.OfferTypes.OFFER_TYPE_CHARGES] = true,
	[GameStore.OfferTypes.OFFER_TYPE_PREYBONUS] = true,
}

GameStore.SubActions = {
	PREY_THIRDSLOT_REAL = 0,
	PREY_WILDCARD = 1,
	INSTANT_REWARD = 2,
	BLESSING_TWIST = 3,
	BLESSING_SOLITUDE = 4,
	BLESSING_PHOENIX = 5,
	BLESSING_SUNS = 6,
	BLESSING_SPIRITUAL = 7,
	BLESSING_EMBRACE = 8,
	BLESSING_BLOOD = 9,
	BLESSING_HEART = 10,
	BLESSING_ALL_PVE = 11,
	BLESSING_ALL_PVP = 12,
	CHARM_EXPANSION = 13,
	WEEKLY_TASK_EXPANSION = 14,
	PREY_THIRDSLOT_REDIRECT = 15,
	PREY_WILDCARD_BUNDLE = 16,
	DEATH_REDEMPTION = 17,
}

-- The outfit dialog (0xC8) sends, for an outfit sold in the Store, OUTFIT_OFFER_ID_BASE + its look type: the ids of
-- the outfit offers are assigned when the catalog loads (gamestore.lua), so the C++ cannot know them. OPEN_OFFER turns
-- that number back into the real offer (GameStore.getOfferIdByOutfitLookType). Mount offers use the mount id.
GameStore.OUTFIT_OFFER_ID_BASE = 0x100000

GameStore.ActionType = {
	OPEN_HOME = 0,
	OPEN_PREMIUM_BOOST = 1,
	OPEN_CATEGORY = 2,
	OPEN_USEFUL_THINGS = 3,
	OPEN_OFFER = 4,
	OPEN_SEARCH = 5,
}

GameStore.CoinType = {
	Coin = 0,
	Transferable = 1,
}

-- Cosmetic Tokens (Daily Reward): 1 token is worth 1 Tibia Coin, bound to the character and only for the
-- offers of the categories marked with cosmeticTokens in the catalog. Custom, only understood by OTClient.
GameStore.CosmeticTokens = {
	Opcode = 226, -- extended opcode: ids of the offers on the page that accept tokens, "1,2,3"
	ProductType = 100, -- product type of the buy packet that means "pay with tokens"
	HistoryCoinType = 3, -- coin_type of the store history; official client.exe enum STORE_CURRENCY: TIBIA_COINS 0, TRUSTED_TIBIA_COINS 1, TOURNAMENT_COINS 2, COSMETIC_TOKENS 3 (was 2 before 2026-12-03, which collides with TOURNAMENT_COINS)
	Resource = 22,
}

GameStore.Kv = {
	expBoostCount = "exp-boost-count",
	purchaseCooldown = "purchase-cooldown",
}

GameStore.ConverType = {
	SHOW_NONE = 0,
	SHOW_MOUNT = 1,
	SHOW_OUTFIT = 2,
	SHOW_ITEM = 3,
	SHOW_HIRELING = 4,
}

GameStore.ConfigureOffers = {
	SHOW_NORMAL = 0,
	SHOW_CONFIGURE = 1,
}

GameStore.ClientOfferTypes = {
	CLIENT_STORE_OFFER_OTHER = 0,
	CLIENT_STORE_OFFER_NAMECHANGE = 1,
	CLIENT_STORE_OFFER_HIRELING = 3,
}

-- Types of 0xE1 REQUESTPURCHASEDATA, 15.40 (client.exe 14066f4e0): 2, 4 and 6 carry data after the type.
-- 1 asks for a character name, 3 for the name and sex of a new hireling (no data in 15.40).
GameStore.PurchaseDataTypes = {
	NAME_CHANGE = 1,
	WORLD_TRANSFER = 2, -- bool express, u8 n x {string16 world, bool, bool, u8 pvp type}, 5 bool conditions
	HIRELING = 3,
	MAIN_CHARACTER_CHANGE = 4, -- u8 n x {string16 name, string16 world, string16 vocation, u16 level}
	TEXT = 6, -- string16; ASSUMED(15.40): the official dialog of this type was not found in the QML
}

-- Events of 0xE9 STOREEVENT, 15.40 (client.exe 140686700): u8 event, then by the type of the open dialog:
-- 0: u32 only in the dialog of type 2; 1: string16; 2: u8 (field +0x20 in the dialog of type 4); 3: u32 only in
-- the dialog of type 6; any other: nothing. ASSUMED(15.40): the meaning of each event (only the layout comes
-- from the client.exe).
GameStore.StoreEvents = {
	CLOSE = 0, -- the dialog of the pending purchase was closed (u32 offer id only in type 2)
	CHOICE = 1, -- string16: world (type 2) or character (type 4) chosen in the dialog
	BYTE = 2, -- u8: read and ignored. ASSUMED(15.40): the official type 4 may choose the character by this index
	CONFIRM = 3, -- the dialog of type 6 was confirmed (u32 offer id)
}

GameStore.HistoryTypes = {
	HISTORY_TYPE_NONE = 0,
	HISTORY_TYPE_GIFT = 1,
	HISTORY_TYPE_REFUND = 2,
}

GameStore.States = {
	STATE_NONE = 0,
	STATE_NEW = 1,
	STATE_SALE = 2,
	STATE_TIMED = 3,
}

GameStore.StoreErrors = {
	STORE_ERROR_PURCHASE = 0,
	STORE_ERROR_NETWORK = 1,
	STORE_ERROR_HISTORY = 2,
	STORE_ERROR_TRANSFER = 3,
	STORE_ERROR_INFORMATION = 4,
}

-- a sale ended between the page the player sees and the purchase; ASSUMED(15.40): the official wording is not known
GameStore.SALE_ENDED_MESSAGE = "The sale of this product has ended. Your purchase has been cancelled."

GameStore.ServiceTypes = {
	SERVICE_STANDERD = 0,
	SERVICE_OUTFITS = 3,
	SERVICE_MOUNTS = 4,
	SERVICE_BLESSINGS = 5,
}

GameStore.SendingPackets = {
	S_CoinBalance = 0xDF, -- 223
	S_StoreError = 0xE0, -- 224
	S_RequestPurchaseData = 0xE1, -- 225
	S_CoinBalanceUpdating = 0xF2, -- 242
	S_OpenStore = 0xFB, -- 251
	S_StoreOffers = 0xFC, -- 252
	S_OpenTransactionHistory = 0xFD, -- 253
	S_CompletePurchase = 0xFE, -- 254
	S_TransactionDetails = 0xCB, -- 203
	S_HirelingNameChange = 0xDB, -- 219
	S_OfferDescription = 0xEA, -- 234
}

GameStore.RecivedPackets = {
	C_GetTransactionDetails = 0xC9, -- 201
	C_GetOfferDescription = 0xE8, -- 232
	C_StoreEvent = 0xE9, -- 233
	C_TransferCoins = 0xEF, -- 239
	C_ParseHirelingName = 0xEC, -- 236
	C_OpenStore = 0xFA, -- 250
	C_RequestStoreOffers = 0xFB, -- 251
	C_BuyStoreOffer = 0xFC, -- 252
	C_OpenTransactionHistory = 0xFD, -- 253
	C_RequestTransactionHistory = 0xFE, -- 254
}

GameStore.ExpBoostValues = {
	[1] = 30,
	[2] = 45,
	[3] = 90,
	[4] = 180,
	[5] = 360,
}

GameStore.DefaultValues = {
	DEFAULT_VALUE_ENTRIES_PER_PAGE = 26,
}

GameStore.DefaultDescriptions = {
	OUTFIT = { "This outfit looks nice. Only high-class people are able to wear it!", "An outfit that was created to suit you. We are sure you'll like it.", "Legend says only smart people should wear it, otherwise you will burn!" },
	MOUNT = { "This is a fantastic mount that helps to become faster, try it!", "The first rider of this mount became the leader of his country! legends say that." },
	NAMECHANGE = { "Are you hunted? Tired of that? Get a new name, a new life!", "A new name to suit your needs!" },
	SEXCHANGE = { "Bored of your character's sex? Get a new sex for him now!!" },
	EXPBOOST = { "Are you tired of leveling slow? try it!" },
	PREYSLOT = {
		"It's hunting season! Activate a prey to gain a bonus when hunting a certain monster. Every character can purchase one Permanent Prey Slot, which enables the activation of an additional prey. \\nIf you activate a prey, you can select one monster out of nine. The bonus for your prey will be selected randomly from one of the following: damage boost, damage reduction, bonus XP, improved loot. The bonus value may range from 5% to 50%. Your prey will be active for 2 hours hunting time: the duration of an active prey will only be reduced while you are hunting.",
	},
	PREYBONUS = {
		"You activated a prey but do not like the randomly selected bonus? Roll for a new one! Here you can purchase five Prey Bonus Rerolls! \\nA Bonus Reroll allows you to get a bonus with a higher value (max. 50%). The bonus for your prey will be selected randomly from one of the following: damage boost, damage reduction, bonus XP, improved loot. The 2 hours hunting time will start anew once you have rolled for a new bonus. Your prey monster will stay the same.",
	},
	TEMPLE = { "Need a quick way home? Buy this transportation service to get instantly teleported to your home temple. \\n\\nNote, you cannot use this service while having a battle sign or a protection zone block. Further, the service will not work in no-logout zones or close to your home temple." },
}

GameStore.ItemLimit = {
	PREY_WILDCARD = 50,
	INSTANT_REWARD_ACCESS = 90,
	EXPBOOST = 6,
	HIRELING = 10,
}

return GameStore
