/**
 * Canary - A free and open-source MMORPG server emulator
 * Copyright (©) 2019–present OpenTibiaBR <opentibiabr@outlook.com>
 * Repository: https://github.com/opentibiabr/canary
 * License: https://github.com/opentibiabr/canary/blob/main/LICENSE
 * Contributors: https://github.com/opentibiabr/canary/graphs/contributors
 * Website: https://docs.opentibiabr.com/
 */

#include "creatures/players/player.hpp"
#include "creatures/players/grouping/groups.hpp"
#include "game/game.hpp"
#include "items/containers/container.hpp"
#include "items/containers/depot/depotchest.hpp"
#include "items/containers/inbox/inbox.hpp"
#include "items/item.hpp"
#include "items/tile.hpp"
#include "lib/logging/in_memory_logger.hpp"

// Retrieving from the depot search moves the items themselves, nothing is created again or lost
class PlayerDepotRetrieveTest : public ::testing::Test {
protected:
	static constexpr uint16_t kBackpackId = 65010;
	static constexpr uint16_t kSwordId = 65011;
	static constexpr uint16_t kGoldId = 65012;
	static constexpr uint32_t kBackpackSlots = 4;

	// config.lua is not loaded here, so the limit of items of a container would be zero
	class TestBackpack : public Container {
	public:
		TestBackpack() :
			Container(kBackpackId, kBackpackSlots) {
			m_maxItems = 1000;
		}
	};

	static void SetUpTestSuite() {
		previousTestContainer = DI::getTestContainer();
		InMemoryLogger::install(injector);
		DI::setTestContainer(&injector);

		auto &items = Item::items.getItems();
		originalItemsSize = items.size();
		for (uint16_t id = kBackpackId; id <= kGoldId; ++id) {
			if (id < originalItemsSize) {
				originals.emplace_back(std::move(items[id]));
			}
		}
		if (items.size() <= kGoldId) {
			items.resize(kGoldId + 1);
		}

		configure(items[kBackpackId], kBackpackId);
		items[kBackpackId].group = ITEM_GROUP_CONTAINER;
		items[kBackpackId].type = ITEM_TYPE_CONTAINER;
		items[kBackpackId].maxItems = kBackpackSlots;
		items[kBackpackId].slotPosition = SLOTP_BACKPACK;

		configure(items[kSwordId], kSwordId);
		items[kSwordId].weight = 100;

		configure(items[kGoldId], kGoldId);
		items[kGoldId].weight = 10;
		items[kGoldId].stackable = true;
		items[kGoldId].stackSize = 100;
	}

	static void TearDownTestSuite() {
		auto &items = Item::items.getItems();
		for (size_t i = 0; i < originals.size(); ++i) {
			items[kBackpackId + i] = std::move(originals[i]);
		}
		originals.clear();
		items.resize(originalItemsSize);
		DI::setTestContainer(previousTestContainer);
	}

	static void configure(ItemType &itemType, uint16_t id) {
		itemType = ItemType {};
		itemType.id = id;
		itemType.name = "test item";
		itemType.pickupable = true;
		itemType.movable = true;
		itemType.slotPosition = 0;
	}

	void SetUp() override {
		player = std::make_shared<Player>(std::shared_ptr<ProtocolGame> {});
		player->setGroup(std::make_shared<Group>());
		// the weight is updated through the top parent, which is the player only while standing on a tile
		tile = std::make_shared<StaticTile>(100, 100, 7);
		player->setParent(tile);
		backpack = std::make_shared<TestBackpack>();
		std::static_pointer_cast<Cylinder>(player)->internalAddThing(CONST_SLOT_BACKPACK, backpack);
		inbox = player->getInbox();
	}

	// The backpack weighs all but this much of the capacity
	void leaveFreeCapacity(uint32_t freeCapacity) const {
		backpack->setAttribute(ItemAttribute_t::WEIGHT, player->getCapacity() - freeCapacity);
		player->updateState();
		ASSERT_EQ(freeCapacity, player->getFreeCapacity());
	}

	std::shared_ptr<Item> store(uint16_t id, uint16_t count = 1) const {
		const auto item = std::make_shared<Item>(id, count);
		inbox->internalAddThing(item);
		return item;
	}

	static uint32_t countIn(const std::shared_ptr<Container> &container) {
		uint32_t total = 0;
		for (const auto &item : container->getItemList()) {
			total += item->getItemCount();
		}
		return total;
	}

	std::shared_ptr<Tile> tile;
	std::shared_ptr<Player> player;
	std::shared_ptr<Container> backpack;
	std::shared_ptr<Container> inbox;

	inline static di::extension::injector<> injector {};
	inline static di::extension::injector<>* previousTestContainer = nullptr;
	inline static size_t originalItemsSize = 0;
	inline static std::vector<ItemType> originals;
};

TEST_F(PlayerDepotRetrieveTest, MovesTheSameItemWithItsAttributes) {
	const auto sword = store(kSwordId);
	sword->setAttribute(ItemAttribute_t::CHARGES, 7);
	sword->setAttribute(ItemAttribute_t::TEXT, std::string("mine"));

	EXPECT_EQ(RETURNVALUE_NOERROR, player->moveItemsToInventory({ sword }));

	ASSERT_EQ(1U, backpack->size());
	EXPECT_EQ(sword, backpack->getItemByIndex(0));
	EXPECT_EQ(7, sword->getAttribute<uint16_t>(ItemAttribute_t::CHARGES));
	EXPECT_EQ("mine", sword->getAttribute<std::string>(ItemAttribute_t::TEXT));
	EXPECT_TRUE(inbox->empty());
}

TEST_F(PlayerDepotRetrieveTest, LeavesWhatHasNoRoomWhereItWas) {
	ItemVector swords;
	for (uint32_t i = 0; i < kBackpackSlots + 2; ++i) {
		swords.emplace_back(store(kSwordId));
	}

	EXPECT_EQ(RETURNVALUE_NOTENOUGHROOM, player->moveItemsToInventory(swords));
	EXPECT_EQ(kBackpackSlots, backpack->size());
	EXPECT_EQ(2U, inbox->size());
}

TEST_F(PlayerDepotRetrieveTest, SplitsAStackOverTheOnesOfTheInventory) {
	for (uint32_t i = 0; i < kBackpackSlots; ++i) {
		backpack->internalAddThing(std::make_shared<Item>(kGoldId, 80));
	}
	const auto gold = store(kGoldId, 100);

	EXPECT_EQ(RETURNVALUE_NOTENOUGHROOM, player->moveItemsToInventory({ gold }));
	EXPECT_EQ(400U, countIn(backpack));
	EXPECT_EQ(20U, countIn(inbox));
}

TEST_F(PlayerDepotRetrieveTest, MovesOnlyWhatTheCapacityCarries) {
	leaveFreeCapacity(300);
	const auto gold = store(kGoldId, 100);

	EXPECT_EQ(RETURNVALUE_NOTENOUGHCAPACITY, player->moveItemsToInventory({ gold }));
	EXPECT_EQ(30U, countIn(backpack));
	EXPECT_EQ(70U, countIn(inbox));
}

TEST_F(PlayerDepotRetrieveTest, StopsWithoutCapacityForTheSecondItem) {
	leaveFreeCapacity(150);

	EXPECT_EQ(RETURNVALUE_NOTENOUGHCAPACITY, player->moveItemsToInventory({ store(kSwordId), store(kSwordId) }));
	EXPECT_EQ(1U, backpack->size());
	EXPECT_EQ(1U, inbox->size());
}

TEST_F(PlayerDepotRetrieveTest, UsesTheBagsInsideAFullBackpack) {
	const auto bag = std::make_shared<TestBackpack>();
	backpack->internalAddThing(bag);
	while (backpack->size() < kBackpackSlots) {
		backpack->internalAddThing(std::make_shared<Item>(kSwordId));
	}
	const auto sword = store(kSwordId);

	EXPECT_EQ(RETURNVALUE_NOERROR, player->moveItemsToInventory({ sword }));
	ASSERT_EQ(1U, bag->size());
	EXPECT_EQ(sword, bag->getItemByIndex(0));
}

// Stash, market and depot search depend on the position only, not on the floor tile that was stepped on
TEST_F(PlayerDepotRetrieveTest, DepotMenusFollowThePosition) {
	const auto place = [](uint16_t x, uint32_t flags) {
		const auto placed = g_game().map.getOrCreateTile(x, 200, 7);
		placed->setFlag(static_cast<TileFlags_t>(flags));
		return placed;
	};
	const auto locker = place(200, TILESTATE_DEPOT);
	const auto beside = place(201, TILESTATE_PROTECTIONZONE);
	const auto away = place(202, TILESTATE_PROTECTIONZONE);
	const auto outside = place(199, TILESTATE_NONE);

	const auto moveTo = [this](const std::shared_ptr<Tile> &to) {
		player->setParent(to);
		player->updateDepotAvailability();
	};

	moveTo(away);
	EXPECT_FALSE(player->isDepotSearchAvailable());

	moveTo(beside);
	EXPECT_TRUE(player->isDepotSearchAvailable());
	EXPECT_TRUE(player->isStashMenuAvailable());
	EXPECT_TRUE(player->isMarketMenuAvailable());

	// the step out script of a floor tile and the hireling do not turn it off beside a locker
	player->setSpecialMenuAvailable(false, false, false);
	EXPECT_TRUE(player->isDepotSearchAvailable());
	player->setSpecialMenuAvailable(true, false, false);
	EXPECT_TRUE(player->isDepotSearchAvailable());

	moveTo(outside);
	EXPECT_FALSE(player->isDepotSearchAvailable());
	moveTo(beside);
	EXPECT_TRUE(player->isDepotSearchAvailable());
	moveTo(away);
	EXPECT_FALSE(player->isDepotSearchAvailable());
	EXPECT_FALSE(player->isStashMenuAvailable());
}

// The limit counts every box, also what was stored after the locker was opened
TEST_F(PlayerDepotRetrieveTest, DepotLimitCountsEveryBox) {
	const auto depot = std::make_shared<TestBackpack>();
	std::vector<std::shared_ptr<DepotChest>> boxes;
	for (int i = 0; i < 2; ++i) {
		const auto box = std::make_shared<DepotChest>(kBackpackId);
		box->setMaxDepotItems(3);
		depot->internalAddThing(box);
		box->setParent(depot);
		boxes.emplace_back(box);
	}
	const auto query = [](const std::shared_ptr<DepotChest> &box, const std::shared_ptr<Item> &item) {
		return box->queryAdd(INDEX_WHEREEVER, item, item->getItemCount(), 0);
	};

	const auto stored = std::make_shared<Item>(kSwordId);
	boxes[0]->internalAddThing(stored);
	boxes[0]->internalAddThing(std::make_shared<Item>(kSwordId));
	EXPECT_EQ(RETURNVALUE_NOERROR, query(boxes[1], std::make_shared<Item>(kSwordId)));

	boxes[1]->internalAddThing(std::make_shared<Item>(kSwordId));
	EXPECT_EQ(RETURNVALUE_DEPOTISFULL, query(boxes[1], std::make_shared<Item>(kSwordId)));
	EXPECT_EQ(RETURNVALUE_DEPOTISFULL, query(boxes[0], std::make_shared<Item>(kSwordId)));

	// a full depot, or one over the limit after the premium time, can still be sorted
	EXPECT_EQ(RETURNVALUE_NOERROR, query(boxes[1], stored));
	boxes[1]->setMaxDepotItems(1);
	EXPECT_EQ(RETURNVALUE_NOERROR, query(boxes[1], stored));
	EXPECT_EQ(RETURNVALUE_DEPOTISFULL, query(boxes[1], std::make_shared<Item>(kSwordId)));

	// a bag counts with what is inside
	boxes[1]->setMaxDepotItems(5);
	const auto bag = std::make_shared<TestBackpack>();
	bag->internalAddThing(std::make_shared<Item>(kSwordId));
	// without config.lua the limit of containers is zero, which refuses the bag for another reason
	EXPECT_NE(RETURNVALUE_DEPOTISFULL, query(boxes[1], bag));
	bag->internalAddThing(std::make_shared<Item>(kSwordId));
	EXPECT_EQ(RETURNVALUE_DEPOTISFULL, query(boxes[1], bag));
}
