/**
 * Canary - A free and open-source MMORPG server emulator
 * Copyright (©) 2019–present OpenTibiaBR <opentibiabr@outlook.com>
 * Repository: https://github.com/opentibiabr/canary
 * License: https://github.com/opentibiabr/canary/blob/main/LICENSE
 * Contributors: https://github.com/opentibiabr/canary/graphs/contributors
 * Website: https://docs.opentibiabr.com/
 */

#pragma once

class Signals {
	asio::signal_set set;

public:
	explicit Signals(asio::io_service &service);
	~Signals();

	Signals(const Signals &) = delete;
	Signals &operator=(const Signals &) = delete;

private:
	void asyncWait();
	static void dispatchSignalHandler(int signal);

#ifdef _WIN32
	static void consoleBreakHandler(int signal);

	inline static std::atomic<asio::io_service*> breakService { nullptr };
#endif

	static void sigbreakHandler();
	static void sigintHandler();
	static void sighupHandler();
	static void sigtermHandler();
	static void sigusr1Handler();
};
