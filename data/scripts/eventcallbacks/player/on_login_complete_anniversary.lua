-- Sends the Anniversary Calendar to OTClient 15.40 at login, and opens it once a day
local callback = EventCallback("AnniversaryCalendarPlayerOnLoginComplete")

function callback.playerOnLoginComplete(player)
	local calendar = rawget(_G, "AnniversaryCalendar")
	if not calendar then
		return
	end
	local today = os.date("%Y-%m-%d")
	local kv = player:kv():scoped("anniversary-calendar")
	local open = kv:get("last-open") ~= today
	if open then
		kv:set("last-open", today)
	end
	calendar.send(player, open)
end

callback:register()
