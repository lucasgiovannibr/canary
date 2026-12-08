/**
 * Canary - A free and open-source MMORPG server emulator
 * Copyright (c) 2019-present OpenTibiaBR <opentibiabr@outlook.com>
 * Repository: https://github.com/opentibiabr/canary
 * License: https://github.com/opentibiabr/canary/blob/main/LICENSE
 * Contributors: https://github.com/opentibiabr/canary/graphs/contributors
 * Website: https://docs.opentibiabr.com/
 */

#pragma once

#include "creatures/players/components/pvp/expert_pvp_definitions.hpp"

#ifndef USE_PRECOMPILED_HEADERS
	#include <memory>
	#include <string_view>
#endif

class Creature;
class Item;
class Player;
enum CreatureMark_t : uint8_t;

class ExpertPvp {
public:
	ExpertPvp() = delete;

	// True only in Open PvP (WorldRules::isExpertModeAvailable).
	[[nodiscard]] static bool isEnabled();
	[[nodiscard]] static bool isValidMode(PvpMode_t mode);

	[[nodiscard]] static ExpertPvpModeResult defaultModeForClient();
	[[nodiscard]] static ExpertPvpModeResult modeFromClientByte(uint8_t rawMode);
	[[nodiscard]] static ExpertPvpModeResult normalizeMode(PvpMode_t requestedMode, ExpertPvpModeSource source = ExpertPvpModeSource::StoredPlayerState);

	[[nodiscard]] static ExpertPvpRelationResult classifyRelation(const ExpertPvpRelationContext &context);
	[[nodiscard]] static ExpertPvpRelationResult classifyRelation(const std::shared_ptr<Player> &actor, const std::shared_ptr<const Creature> &subject);
	[[nodiscard]] static ExpertPvpRelationResult classifyFieldRelation(const ExpertFieldContext &fieldContext, const std::shared_ptr<Creature> &subject);
	[[nodiscard]] static ExpertPvpDecision evaluateCombatAction(ExpertPvpActionKind actionKind, const ExpertPvpRelationContext &relationContext);
	[[nodiscard]] static ExpertPvpDecision evaluateCombatAction(PvpMode_t actorMode, ExpertPvpActionKind actionKind, const ExpertPvpRelationContext &relationContext);
	[[nodiscard]] static ExpertPvpWalkthroughDecision canWalkThrough(const ExpertPvpRelationContext &relationContext);
	[[nodiscard]] static ExpertPvpWalkthroughDecision evaluateWalkthrough(const ExpertPvpRelationContext &relationContext);
	[[nodiscard]] static ExpertPvpFieldStepDecision evaluateFieldStep(const ExpertFieldContext &fieldContext, const ExpertPvpRelationContext &relationContext);
	[[nodiscard]] static ExpertPvpFieldDamageDecision evaluateFieldDamage(const ExpertFieldContext &fieldContext, const ExpertPvpRelationContext &relationContext);
	[[nodiscard]] static ExpertPvpFieldVisualDecision getFieldClientId(const ExpertFieldContext &fieldContext, const ExpertPvpRelationContext &relationContext);
	[[nodiscard]] static ExpertPvpSituationMark getSituationMark(const std::shared_ptr<Player> &subject, const std::shared_ptr<Player> &viewer);
	[[nodiscard]] static CreatureMark_t getSituationCreatureMark(const std::shared_ptr<Player> &subject, const std::shared_ptr<Player> &viewer);
	// Manual 5.3.12 e: summons carry the frame of the player who owns them.
	[[nodiscard]] static CreatureMark_t getSituationCreatureMark(const std::shared_ptr<Creature> &subject, const std::shared_ptr<Player> &viewer);
	static void refreshCreatureMarkForViewer(const std::shared_ptr<Player> &viewer, const std::shared_ptr<Player> &subject);
	static void refreshVisibleSituationMarks(const std::shared_ptr<Player> &first, const std::shared_ptr<Player> &second);
	static void refreshAllVisibleSituationMarks();
	static void applyCombatSideEffects(const ExpertPvpDecision &decision, const ExpertPvpRelationContext &relationContext);
	static void applyFieldStepSideEffects(const ExpertPvpFieldStepDecision &decision, const ExpertPvpRelationContext &relationContext);

	// Join Aggression (tibia.com manual 5.3.11 g, packet 0x8E): the player enters the PvP situations of a party or guild
	// member, as if he had attacked each of those characters himself. With secure mode on, every one of those attacks
	// must fit the player's expert mode.
	enum class JoinAggressionResult : uint8_t {
		Joined = 0,
		NotPossible,
		NothingToJoin,
		SecureModeBlocks,
	};
	[[nodiscard]] static JoinAggressionResult joinAggression(const std::shared_ptr<Player> &player, const std::shared_ptr<Player> &ally);

	[[nodiscard]] static bool isExpertFieldItem(uint16_t itemId);
	[[nodiscard]] static ExpertFieldContext makeFieldContext(uint32_t ownerGuid, PvpMode_t ownerMode, uint16_t itemId, bool ownerWasPlayerOrSummon);
	[[nodiscard]] static ExpertFieldContext getFieldContext(const std::shared_ptr<Item> &item);
	[[nodiscard]] static ExpertFieldContext attachFieldContext(const std::shared_ptr<Item> &item, const std::shared_ptr<Creature> &owner);
};
