function onUpdateDatabase()
	logger.info("Updating database to version 67 (trusted devices of the web login)")

	-- "Trusted Device" of the two-factor dialog (15.40, client.exe: trusteddevicetoken). Written and read only by
	-- the login web service; only the SHA-256 of the token is stored.
	if
		not db.query([[
		CREATE TABLE IF NOT EXISTS `account_trusted_devices` (
		    `id` int(11) UNSIGNED NOT NULL AUTO_INCREMENT,
		    `account_id` int(11) UNSIGNED NOT NULL,
		    `token_hash` char(64) NOT NULL,
		    `created_at` bigint(20) UNSIGNED NOT NULL,
		    `expires_at` bigint(20) UNSIGNED NOT NULL,
		    `last_used_at` bigint(20) UNSIGNED NOT NULL DEFAULT '0',
		    CONSTRAINT `account_trusted_devices_pk` PRIMARY KEY (`id`),
		    UNIQUE KEY `account_trusted_devices_token` (`token_hash`),
		    INDEX `account_trusted_devices_account` (`account_id`, `expires_at`),
		    CONSTRAINT `account_trusted_devices_account_fk`
		        FOREIGN KEY (`account_id`) REFERENCES `accounts` (`id`)
		        ON DELETE CASCADE
		) ENGINE=InnoDB DEFAULT CHARSET=utf8
	]])
	then
		logger.error("Failed to create the account_trusted_devices table.")
		return false
	end

	return true
end
