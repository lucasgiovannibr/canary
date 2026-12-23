/**
 * Canary - A free and open-source MMORPG server emulator
 * Copyright (©) 2019–present OpenTibiaBR <opentibiabr@outlook.com>
 * Repository: https://github.com/opentibiabr/canary
 * License: https://github.com/opentibiabr/canary/blob/main/LICENSE
 * Contributors: https://github.com/opentibiabr/canary/graphs/contributors
 * Website: https://docs.opentibiabr.com/
 */

#include <gtest/gtest.h>

#include "creatures/players/components/wheel/player_wheel.hpp"

TEST(GiftOfLifeTest, OnlyFatalDamageTriggers) {
	EXPECT_FALSE(PlayerWheel::isOverkillSurvivable(499, 500, 1000, 20));
	EXPECT_TRUE(PlayerWheel::isOverkillSurvivable(500, 500, 1000, 20));
}

TEST(GiftOfLifeTest, OverkillHasToBeBelowThePercentage) {
	EXPECT_TRUE(PlayerWheel::isOverkillSurvivable(699, 500, 1000, 20));
	EXPECT_FALSE(PlayerWheel::isOverkillSurvivable(700, 500, 1000, 20));
	EXPECT_TRUE(PlayerWheel::isOverkillSurvivable(700, 500, 1000, 25));
	EXPECT_FALSE(PlayerWheel::isOverkillSurvivable(500, 500, 1000, 0));
}

TEST(GiftOfLifeTest, BigNumbersDoNotOverflow) {
	EXPECT_FALSE(PlayerWheel::isOverkillSurvivable(2000000000, 100, 50000, 30));
}

TEST(GiftOfLifeTest, OverkillIsTakenFromTheHealedHitPoints) {
	// 500 hit points, healed to 700, hit by 600: 100 left
	EXPECT_EQ(600, PlayerWheel::getDamageAfterGiftOfLife(600, 700));
}

TEST(GiftOfLifeTest, CharacterAlwaysSurvives) {
	EXPECT_EQ(999, PlayerWheel::getDamageAfterGiftOfLife(1100, 1000));
	EXPECT_EQ(0, PlayerWheel::getDamageAfterGiftOfLife(10, 0));
}
