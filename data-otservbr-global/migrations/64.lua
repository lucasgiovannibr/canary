function onUpdateDatabase()
	logger.info("Updating database to version 64 (weight of unjustified kills, Open PvP)")

	-- Thousandths of a kill: 1000 = one full kill. Open PvP shares a kill among the attackers.
	if not db.query([[
		ALTER TABLE `player_kills`
		    ADD `weight` smallint(5) UNSIGNED NOT NULL DEFAULT '1000'
	]]) then
		logger.error("Failed to add the weight column to player_kills.")
		return false
	end

	return true
end
