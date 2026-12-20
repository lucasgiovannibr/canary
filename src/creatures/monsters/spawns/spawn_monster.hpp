/**
 * Canary - A free and open-source MMORPG server emulator
 * Copyright (©) 2019–present OpenTibiaBR <opentibiabr@outlook.com>
 * Repository: https://github.com/opentibiabr/canary
 * License: https://github.com/opentibiabr/canary/blob/main/LICENSE
 * Contributors: https://github.com/opentibiabr/canary/graphs/contributors
 * Website: https://docs.opentibiabr.com/
 */

#pragma once

#include "game/movement/position.hpp"

enum Direction : uint8_t;
struct Position;
class Monster;
class MonsterType;

struct spawnBlock_t {
	Position pos;
	std::unordered_map<std::shared_ptr<MonsterType>, uint32_t> monsterTypes {};
	int64_t lastSpawn {};
	uint32_t interval {};
	// interval with the Improved Respawn Rate, used while improved is set
	uint32_t improvedInterval {};
	bool improved = false;
	Direction direction;

	std::shared_ptr<MonsterType> getMonsterType() const;
	bool hasBoss() const;
};

class SpawnMonster : public SharedObject {
public:
	SpawnMonster(Position initPos, int32_t initRadius) :
		centerPos(initPos), radius(initRadius) { }
	~SpawnMonster();

	// non-copyable and non-moveable
	SpawnMonster(const SpawnMonster &) = delete;
	SpawnMonster &operator=(const SpawnMonster &) = delete;
	SpawnMonster(SpawnMonster &&) = delete;
	SpawnMonster &operator=(SpawnMonster &&) = delete;

	bool addMonster(const std::string &name, const Position &pos, Direction dir, uint32_t interval, uint32_t weight = 1);
	void removeMonster(const std::shared_ptr<Monster> &monster);
	void removeMonsters();

	uint32_t getInterval() const {
		return interval;
	}
	void startup(bool delayed = false);

	void startSpawnMonsterCheck();
	void stopEvent();

	bool isInSpawnMonsterZone(const Position &pos) const;
	void cleanup();

	const Position &getCenterPos() const;

	void setMonsterVariant(const std::string &variant);

	// marks the spawns inside the areas with the Improved Respawn Rate and returns how many there are
	uint32_t updateImprovedRespawn();

	const std::map<uint32_t, spawnBlock_t> &getSpawnBlocks() const {
		return spawnMonsterMap;
	}

private:
	// The map of the spawned creatures
	std::map<uint32_t, std::shared_ptr<Monster>> spawnedMonsterMap;
	// The map of creatures in the spawn
	std::map<uint32_t, spawnBlock_t> spawnMonsterMap;
	Position centerPos;
	int32_t radius;
	uint32_t interval = 30000;
	uint32_t checkSpawnMonsterEvent = 0;
	uint64_t spawnGeneration = 0;

	static bool findPlayer(const Position &pos);
	bool spawnMonster(uint32_t spawnMonsterId, spawnBlock_t &sb, const std::shared_ptr<MonsterType> &monsterType, bool startup = false);
	void checkSpawnMonster();
	void scheduleSpawn(uint32_t spawnMonsterId, const std::shared_ptr<MonsterType> &monsterType, int32_t interval, bool startup, uint64_t generation);
};

// Rectangle of an area of the Cyclopedia map
struct RespawnArea {
	uint16_t x {};
	uint16_t y {};
	uint8_t z {};
	uint16_t width {};
	uint16_t height {};
	bool improved = false;
};

class SpawnsMonster {
public:
	// The rectangles overlap: the smallest one that contains the position decides
	static void setRespawnAreas(std::vector<RespawnArea> newAreas);
	static bool isImprovedRespawn(const Position &pos);
	uint32_t updateImprovedRespawn();

	static bool isInZone(const Position &centerPos, int32_t radius, const Position &pos);

	bool loadFromXML(const std::string &filemonstername);
	void startup();
	void clear();

	bool isStarted() const;
	bool isLoaded() const;
	std::vector<std::shared_ptr<SpawnMonster>> &getspawnMonsterList();

private:
	std::vector<std::shared_ptr<SpawnMonster>> spawnMonsterList;
	std::string filemonstername;
	bool loaded = false;
	bool started = false;
};

static constexpr int32_t NONBLOCKABLE_SPAWN_MONSTER_INTERVAL = 1400;
