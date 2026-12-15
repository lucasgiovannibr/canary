/**
 * Canary - A free and open-source MMORPG server emulator
 * Copyright (c) 2019-present OpenTibiaBR <opentibiabr@outlook.com>
 * Repository: https://github.com/opentibiabr/canary
 * License: https://github.com/opentibiabr/canary/blob/main/LICENSE
 * Contributors: https://github.com/opentibiabr/canary/graphs/contributors
 * Website: https://docs.opentibiabr.com/
 */

#include "game/scheduling/dispatcher.hpp"
#include "lib/logging/in_memory_logger.hpp"
#include "lib/thread/thread_pool.hpp"

// Windows delivers the close of the console in a thread of its own, numbered after every slot of the dispatcher
TEST(DispatcherExternalThreadTest, AcceptsEventsOfMoreThreadsThanSlots) {
	InMemoryLogger logger;
	ThreadPool pool(logger, 1);
	Dispatcher dispatcher(pool);

	constexpr int threadCount = 64;
	std::atomic_int accepted = 0;
	for (int i = 0; i < threadCount; ++i) {
		std::jthread([&] {
			if (dispatcher.addEvent([] {}, "DispatcherExternalThreadTest")) {
				++accepted;
			}
		});
	}

	EXPECT_EQ(threadCount, accepted.load());
}
