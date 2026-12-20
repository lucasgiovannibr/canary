-- "Allow Inspect" of the friend groups: the permissions of the account are given to the character at the login
local callback = EventCallback("FriendInspectionPlayerOnLoginComplete")

function callback.playerOnLoginComplete(player)
	local friends = rawget(_G, "FriendSystem")
	if friends then
		friends.refreshInspection(player:getAccountId())
	end
end

callback:register()
