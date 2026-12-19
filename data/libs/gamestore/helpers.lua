local constants = require("gamestore.constants")

local helpers = {}

function helpers.convertType(type)
	local types = {
		[constants.OfferTypes.OFFER_TYPE_OUTFIT] = constants.ConverType.SHOW_OUTFIT,
		[constants.OfferTypes.OFFER_TYPE_OUTFIT_ADDON] = constants.ConverType.SHOW_OUTFIT,
		[constants.OfferTypes.OFFER_TYPE_MOUNT] = constants.ConverType.SHOW_MOUNT,
		[constants.OfferTypes.OFFER_TYPE_ITEM] = constants.ConverType.SHOW_ITEM,
		[constants.OfferTypes.OFFER_TYPE_STACKABLE] = constants.ConverType.SHOW_ITEM,
		[constants.OfferTypes.OFFER_TYPE_HOUSE] = constants.ConverType.SHOW_ITEM,
		[constants.OfferTypes.OFFER_TYPE_CHARGES] = constants.ConverType.SHOW_ITEM,
		[constants.OfferTypes.OFFER_TYPE_HIRELING] = constants.ConverType.SHOW_HIRELING,
		[constants.OfferTypes.OFFER_TYPE_ITEM_BED] = constants.ConverType.SHOW_NONE,
		[constants.OfferTypes.OFFER_TYPE_ITEM_UNIQUE] = constants.ConverType.SHOW_ITEM,
	}

	if not types[type] then
		return constants.ConverType.SHOW_NONE
	end

	return types[type]
end

function helpers.useOfferConfigure(type)
	local types = {
		[constants.OfferTypes.OFFER_TYPE_NAMECHANGE] = constants.ConfigureOffers.SHOW_CONFIGURE,
		[constants.OfferTypes.OFFER_TYPE_HIRELING] = constants.ConfigureOffers.SHOW_CONFIGURE,
		-- OFFER_TYPE_HIRELING_NAMECHANGE is bought with "Buy": the name is asked afterwards by 0xDB (15.40)
		[constants.OfferTypes.OFFER_TYPE_HIRELING_SEXCHANGE] = constants.ConfigureOffers.SHOW_CONFIGURE,
	}

	if not types[type] then
		return constants.ConfigureOffers.SHOW_NORMAL
	end

	return types[type]
end

-- Offers paid only when the dialog opened by the purchase is answered (0xE9 or 0xEC), never by parseBuyStoreOffer
function helpers.isPaidOnAnswer(type)
	return type == constants.OfferTypes.OFFER_TYPE_WORLD_TRANSFER
		or type == constants.OfferTypes.OFFER_TYPE_MAIN_CHARACTER_CHANGE
		or type == constants.OfferTypes.OFFER_TYPE_HIRELING_NAMECHANGE
end

return helpers
