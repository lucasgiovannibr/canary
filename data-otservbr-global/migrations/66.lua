function onUpdateDatabase()
	logger.info("Updating database to version 66 (friend system of the Social dialog: friends, invitations, blacklist, settings and badges)")

	-- One row per side of a friendship: each account keeps its own friend group (FRIENDSYSTEM_GROUP_*, 1 to 3).
	if
		not db.query([[
		CREATE TABLE IF NOT EXISTS `account_friends` (
		    `account_id` int(11) UNSIGNED NOT NULL,
		    `friend_account_id` int(11) UNSIGNED NOT NULL,
		    `friend_group` tinyint(3) UNSIGNED NOT NULL DEFAULT '2',
		    `created_at` int(11) UNSIGNED NOT NULL DEFAULT '0',
		    CONSTRAINT `account_friends_pk` PRIMARY KEY (`account_id`, `friend_account_id`),
		    INDEX `account_friends_friend` (`friend_account_id`),
		    CONSTRAINT `account_friends_account_fk`
		        FOREIGN KEY (`account_id`) REFERENCES `accounts` (`id`)
		        ON DELETE CASCADE,
		    CONSTRAINT `account_friends_friend_fk`
		        FOREIGN KEY (`friend_account_id`) REFERENCES `accounts` (`id`)
		        ON DELETE CASCADE
		) ENGINE=InnoDB DEFAULT CHARSET=utf8
	]])
	then
		logger.error("Failed to create the account_friends table.")
		return false
	end

	-- Pending invitations; inviter_player_id is the character that sent it ("Invited By").
	if
		not db.query([[
		CREATE TABLE IF NOT EXISTS `account_friend_invites` (
		    `inviter_account_id` int(11) UNSIGNED NOT NULL,
		    `invitee_account_id` int(11) UNSIGNED NOT NULL,
		    `inviter_player_id` int(11) NOT NULL,
		    `created_at` int(11) UNSIGNED NOT NULL DEFAULT '0',
		    CONSTRAINT `account_friend_invites_pk` PRIMARY KEY (`inviter_account_id`, `invitee_account_id`),
		    INDEX `account_friend_invites_invitee` (`invitee_account_id`),
		    CONSTRAINT `account_friend_invites_inviter_fk`
		        FOREIGN KEY (`inviter_account_id`) REFERENCES `accounts` (`id`)
		        ON DELETE CASCADE,
		    CONSTRAINT `account_friend_invites_invitee_fk`
		        FOREIGN KEY (`invitee_account_id`) REFERENCES `accounts` (`id`)
		        ON DELETE CASCADE,
		    CONSTRAINT `account_friend_invites_player_fk`
		        FOREIGN KEY (`inviter_player_id`) REFERENCES `players` (`id`)
		        ON DELETE CASCADE
		) ENGINE=InnoDB DEFAULT CHARSET=utf8
	]])
	then
		logger.error("Failed to create the account_friend_invites table.")
		return false
	end

	-- Accounts that may not send invitations to this account.
	if
		not db.query([[
		CREATE TABLE IF NOT EXISTS `account_friend_blacklist` (
		    `account_id` int(11) UNSIGNED NOT NULL,
		    `blocked_account_id` int(11) UNSIGNED NOT NULL,
		    `created_at` int(11) UNSIGNED NOT NULL DEFAULT '0',
		    CONSTRAINT `account_friend_blacklist_pk` PRIMARY KEY (`account_id`, `blocked_account_id`),
		    CONSTRAINT `account_friend_blacklist_account_fk`
		        FOREIGN KEY (`account_id`) REFERENCES `accounts` (`id`)
		        ON DELETE CASCADE,
		    CONSTRAINT `account_friend_blacklist_blocked_fk`
		        FOREIGN KEY (`blocked_account_id`) REFERENCES `accounts` (`id`)
		        ON DELETE CASCADE
		) ENGINE=InnoDB DEFAULT CHARSET=utf8
	]])
	then
		logger.error("Failed to create the account_friend_blacklist table.")
		return false
	end

	-- "Friends Config": what each group (FRIENDSYSTEM_GROUP_*, 0 = others) may see.
	if
		not db.query([[
		CREATE TABLE IF NOT EXISTS `account_friend_settings` (
		    `account_id` int(11) UNSIGNED NOT NULL,
		    `friend_group` tinyint(3) UNSIGNED NOT NULL,
		    `show_character_info` tinyint(1) NOT NULL DEFAULT '0',
		    `show_account_info` tinyint(1) NOT NULL DEFAULT '0',
		    `allow_inspect` tinyint(1) NOT NULL DEFAULT '0',
		    CONSTRAINT `account_friend_settings_pk` PRIMARY KEY (`account_id`, `friend_group`),
		    CONSTRAINT `account_friend_settings_account_fk`
		        FOREIGN KEY (`account_id`) REFERENCES `accounts` (`id`)
		        ON DELETE CASCADE
		) ENGINE=InnoDB DEFAULT CHARSET=utf8
	]])
	then
		logger.error("Failed to create the account_friend_settings table.")
		return false
	end

	-- "Display Badge": only badges hidden by the account need a row (no row = displayed).
	if
		not db.query([[
		CREATE TABLE IF NOT EXISTS `account_badge_visibility` (
		    `account_id` int(11) UNSIGNED NOT NULL,
		    `badge_id` int(11) UNSIGNED NOT NULL,
		    `visible` tinyint(1) NOT NULL DEFAULT '1',
		    CONSTRAINT `account_badge_visibility_pk` PRIMARY KEY (`account_id`, `badge_id`),
		    CONSTRAINT `account_badge_visibility_account_fk`
		        FOREIGN KEY (`account_id`) REFERENCES `accounts` (`id`)
		        ON DELETE CASCADE
		) ENGINE=InnoDB DEFAULT CHARSET=utf8
	]])
	then
		logger.error("Failed to create the account_badge_visibility table.")
		return false
	end

	return true
end
