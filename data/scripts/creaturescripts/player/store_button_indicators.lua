-- Packet 0x19 (15.40, two bools): flags "sale" and "new" over the Store button of the client.
-- Sale: some offer in state SALE that has not expired (same rule the Store pages use, validUntil = day of the month);
-- new: some offer in state NEW.
local PACKET_STORE_BUTTON_INDICATORS = 0x19

local function getStoreButtonIndicators()
	local isSale, isNew = false, false
	local today = tonumber(os.date("*t").day)
	for _, category in ipairs(GameStore and GameStore.Categories or {}) do
		for _, offer in ipairs(category.offers or {}) do
			if offer.state == GameStore.States.STATE_NEW then
				isNew = true
			elseif offer.state == GameStore.States.STATE_SALE and offer.validUntil and offer.validUntil - today >= 0 then
				isSale = true
			end
		end
	end
	return isSale, isNew
end

local storeButtonIndicatorsLogin = CreatureEvent("StoreButtonIndicatorsLogin")

function storeButtonIndicatorsLogin.onLogin(player)
	if player:getClient().version < 1540 then
		return true
	end
	local isSale, isNew = getStoreButtonIndicators()
	local msg = NetworkMessage()
	msg:addByte(PACKET_STORE_BUTTON_INDICATORS)
	msg:addByte(isSale and 1 or 0)
	msg:addByte(isNew and 1 or 0)
	msg:sendToPlayer(player)
	return true
end

storeButtonIndicatorsLogin:register()
