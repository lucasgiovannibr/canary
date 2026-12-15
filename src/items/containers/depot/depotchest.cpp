/**
 * Canary - A free and open-source MMORPG server emulator
 * Copyright (©) 2019–present OpenTibiaBR <opentibiabr@outlook.com>
 * Repository: https://github.com/opentibiabr/canary
 * License: https://github.com/opentibiabr/canary/blob/main/LICENSE
 * Contributors: https://github.com/opentibiabr/canary/graphs/contributors
 * Website: https://docs.opentibiabr.com/
 */

#include "items/containers/depot/depotchest.hpp"

#include "utils/tools.hpp"

DepotChest::DepotChest(uint16_t type) :
	Container(type) {
	maxDepotItems = 2000;
	maxSize = 32;
	pagination = true;
}

ReturnValue DepotChest::queryAdd(int32_t index, const std::shared_ptr<Thing> &thing, uint32_t count, uint32_t flags, const std::shared_ptr<Creature> &actor /* = nullptr*/) {
	const auto &item = thing->getItem();
	if (item == nullptr) {
		return RETURNVALUE_NOTPOSSIBLE;
	}
	if (actor && item->hasOwner() && !item->isOwner(actor)) {
		return RETURNVALUE_ITEMISNOTYOURS;
	}

	const bool skipLimit = hasBitSet(FLAG_NOLIMIT, flags);
	if (!skipLimit) {
		int32_t addCount = 0;

		if ((item->isStackable() && item->getItemCount() != count)) {
			addCount = 1;
		}

		// Moving between the boxes does not change what the depot holds
		if (!isInSameDepot(item)) {
			if (const std::shared_ptr<Container> &container = item->getContainer()) {
				addCount = container->getItemHoldingCount() + 1;
			} else {
				addCount = 1;
			}
		}

		if (addCount > 0 && getDepotItemCount() + addCount > maxDepotItems) {
			return RETURNVALUE_DEPOTISFULL;
		}
	}

	return Container::queryAdd(index, thing, count, flags, actor);
}

uint32_t DepotChest::getDepotItemCount() {
	const auto &depot = getRealParent();
	const auto &depotContainer = depot ? depot->getContainer() : nullptr;
	if (!depotContainer) {
		return getItemHoldingCount();
	}

	// The count cached by the parent misses what was added to the boxes later, as getParent() skips it
	uint32_t total = 0;
	for (const auto &box : depotContainer->getItemList()) {
		if (const auto &boxContainer = box->getContainer()) {
			total += boxContainer->getItemHoldingCount();
		}
	}
	return total;
}

bool DepotChest::isInSameDepot(const std::shared_ptr<Item> &item) {
	const auto &topParent = item->getTopParent();
	if (!topParent) {
		return false;
	}
	if (topParent.get() == this) {
		return true;
	}

	const auto &otherBox = topParent->getDepotChest();
	const auto &depot = getRealParent();
	return otherBox && depot && otherBox->getRealParent() == depot;
}

void DepotChest::postAddNotification(const std::shared_ptr<Thing> &thing, const std::shared_ptr<Cylinder> &oldParent, int32_t index, CylinderLink_t) {
	const std::shared_ptr<Cylinder> &localParent = getParent();
	if (localParent != nullptr) {
		localParent->postAddNotification(thing, oldParent, index, LINK_PARENT);
	}
}

void DepotChest::postRemoveNotification(const std::shared_ptr<Thing> &thing, const std::shared_ptr<Cylinder> &newParent, int32_t index, CylinderLink_t) {
	const std::shared_ptr<Cylinder> &localParent = getParent();
	if (localParent != nullptr) {
		localParent->postRemoveNotification(thing, newParent, index, LINK_PARENT);
	}
}

std::shared_ptr<Cylinder> DepotChest::getParent() {
	const auto &parentLocked = m_parent.lock();
	if (parentLocked && parentLocked->getParent()) {
		return parentLocked->getParent()->getParent();
	}
	return nullptr;
}
