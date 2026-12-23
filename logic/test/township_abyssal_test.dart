import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

/// Into the Abyss's Township: abyssal biomes and buildings, soul storage,
/// fortification and abyssal tiers, from Melvor's township.js
/// (`computeSoulStorage`, `getMaxSoulStorage`, `computeFortification`,
/// `currentFortification`, `checkAbyssalTierReqs`, `getMaxRawCreationAmount`).
void main() {
  group('Into the Abyss data', () {
    late Registries abyss;

    setUpAll(() async {
      abyss = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
    });

    test('loads the abyssal biomes, buildings, resources and tasks', () {
      final township = abyss.township;
      final abyssal = township.biomes.where((b) => b.realm == Realm.abyssal);
      expect(abyssal.map((b) => b.name), [
        'Abyssal Plains',
        'Sulfuric Wastelands',
        'Obsidian Cliffs',
        'Ethereal Voids',
      ]);
      expect(
        township.buildings.where((b) => b.realm == Realm.abyssal),
        hasLength(39),
      );
      expect(
        township.tasksForCategory(TaskCategory.intoTheAbyss),
        hasLength(74),
      );

      final gateway = township.buildingById(
        const MelvorId('melvorItA:Abyssal_Gateway'),
      )!;
      expect(gateway.abyssalTier, 1);
      expect(gateway.requirements.single, isA<DungeonCompletionRequirement>());
      final plains = gateway.validBiomes.single;
      expect(gateway.dataForBiome(plains)!.soulStorage, 50000);

      final walls = township.buildingById(
        const MelvorId('melvorItA:Wooden_Walls'),
      )!;
      expect(walls.dataForBiome(walls.validBiomes.first)!.fortification, 0.05);

      final obsidian = township.resourceById(
        const MelvorId('melvorItA:Obsidian'),
      );
      expect(obsidian.storage, TownshipStorage.soul);
      expect(
        township.resourceById(const MelvorId('melvorF:Wood')).storage,
        TownshipStorage.normal,
      );
    });

    test("a realm's task requirement counts only that realm's tasks", () {
      final abyssalTasks = abyss.township
          .tasksForCategory(TaskCategory.intoTheAbyss)
          .toList();
      expect(abyssalTasks.every((t) => t.realm == Realm.abyssal), isTrue);
      final melvorTasks = abyss.township.tasks
          .where((t) => t.realm == Realm.melvor)
          .take(3)
          .map((t) => t.id);

      // requirements.js TownshipTaskCompletionRequirement.
      const needs = TownshipTaskRequirement(count: 2, realm: Realm.abyssal);
      GlobalState completed(Iterable<MelvorId> ids) => GlobalState.test(
        abyss,
        township: TownshipState(
          registry: abyss.township,
          completedMainTasks: ids.toSet(),
        ),
      );
      expect(needs.isMet(completed(melvorTasks)), isFalse);
      expect(
        needs.isMet(completed(abyssalTasks.take(2).map((t) => t.id))),
        isTrue,
      );
      expect(
        const TownshipTaskRequirement(count: 3).isMet(completed(melvorTasks)),
        isTrue,
      );
    });

    group('abyssal waves', () {
      const armour = MelvorId('melvorItA:ArmourWeaponry');
      const gateway = MelvorId('melvorItA:Abyssal_Gateway');
      const walls = MelvorId('melvorItA:Wooden_Walls');
      const plains = MelvorId('melvorItA:Abyssal_Plains');

      GlobalState waveTown({
        int armourWeaponry = 25000,
        double health = 100,
        int gateways = 1,
        int wallCount = 0,
      }) => GlobalState.test(
        abyss,
        township: TownshipState(
          registry: abyss.township,
          health: health,
          resources: {armour: armourWeaponry},
          biomes: {
            plains: BiomeState(
              buildings: {
                if (gateways > 0) gateway: BuildingState(count: gateways),
                if (wallCount > 0) walls: BuildingState(count: wallCount),
              },
            ),
          },
        ),
      );

      test('need the Abyssal Gateway', () {
        final state = waveTown(gateways: 0);
        expect(state.canFightAbyssalWaves, isFalse);
        expect(state.abyssalWaveSize, 0);
        expect(state.abyssalWaveBlocker, 'Build the Abyssal Gateway first');
      });

      test('a wave is 10,000 Armour & Weaponry per abyssal level', () {
        final state = waveTown();
        expect(state.abyssalWaveSize, 10000);
        final fought = state.fightAbyssalWave(random: Random(0));
        expect(fought.township.resourceAmount(armour), 15000);
        // 100 abyssal XP per point of the wave.
        expect(fought.skillState(Skill.town).abyssalXp, 1000000);
      });

      test('health weakens the defence', () {
        final weak = waveTown(armourWeaponry: 15000, health: 50);
        expect(weak.abyssalWaveDefence, 7500);
        expect(weak.abyssalWaveBlocker, 'Not enough Armour & Weaponry to win');
        expect(
          () => weak.fightAbyssalWave(random: Random(0)),
          throwsStateError,
        );
      });

      test('fortification raises the XP', () {
        // 20 walls at 0.05% each: 1% fortification.
        final state = waveTown(wallCount: 20);
        expect(state.abyssalWaveXp, 1010000);
      });
    });

    test('an abyssal biome needs Township level 99 first', () {
      final state = GlobalState.test(abyss);
      final plains = abyss.township.biomeById(
        const MelvorId('melvorItA:Abyssal_Plains'),
      )!;
      expect(
        state.townshipBiomeLockReason(plains),
        'Requires Township level 99 (now 1)',
      );
      expect(state.isTownshipBiomeUnlocked(plains), isFalse);
    });
  });

  group('abyssal mechanics', () {
    const plains = MelvorId('test:Plains');
    const deep = MelvorId('test:Deep');
    const gatewayId = MelvorId('test:Gateway');
    const wallsId = MelvorId('test:Walls');
    const forgeId = MelvorId('test:Forge');
    const woodId = MelvorId('melvorF:Wood');
    const obsidianId = MelvorId('test:Obsidian');
    const apId = MelvorId('melvorItA:AP');
    const abyssDungeon = MelvorId('melvorItA:Into_The_Abyss');

    BuildingBiomeData provides(
      MelvorId biome, {
      Map<MelvorId, int> costs = const {},
      int soulStorage = 0,
      double fortification = 0,
      Map<MelvorId, double> production = const {},
    }) => BuildingBiomeData(
      biomeId: biome,
      costs: costs,
      population: 0,
      happiness: 0,
      education: 0,
      storage: 0,
      production: production,
      soulStorage: soulStorage,
      fortification: fortification,
    );

    final registries = Registries.test(
      expansions: const {Expansion.intoTheAbyss},
      township: TownshipRegistry(
        biomes: const [
          TownshipBiome(
            id: plains,
            name: 'Plains',
            tier: 1,
            realm: Realm.abyssal,
            abyssalTier: 1,
          ),
          TownshipBiome(
            id: deep,
            name: 'Deep',
            tier: 1,
            realm: Realm.abyssal,
            abyssalTier: 3,
          ),
        ],
        buildings: [
          TownshipBuilding(
            id: gatewayId,
            name: 'Gateway',
            tier: 1,
            abyssalTier: 1,
            maxUpgrades: 1,
            validBiomes: {plains},
            requirements: const [
              DungeonCompletionRequirement(dungeonId: abyssDungeon, count: 1),
            ],
            biomeData: {
              plains: provides(
                plains,
                costs: {apId: 1000},
                soulStorage: 1000,
                production: {obsidianId: 400},
              ),
            },
          ),
          TownshipBuilding(
            id: wallsId,
            name: 'Walls',
            tier: 1,
            abyssalTier: 1,
            maxUpgrades: 100,
            validBiomes: {plains},
            biomeData: {plains: provides(plains, fortification: 0.5)},
          ),
          TownshipBuilding(
            id: forgeId,
            name: 'Forge',
            tier: 1,
            abyssalTier: 2,
            maxUpgrades: 10,
            validBiomes: {plains},
            biomeData: {plains: provides(plains)},
          ),
        ],
        resources: const [
          TownshipResource(id: woodId, name: 'Wood', type: 'Raw'),
          TownshipResource(
            id: obsidianId,
            name: 'Obsidian',
            type: 'Raw',
            storage: TownshipStorage.soul,
          ),
          TownshipResource(id: apId, name: 'Abyssal Pieces', type: 'Currency'),
        ],
      ),
    );

    GlobalState town({
      Map<MelvorId, BuildingState> plainsBuildings = const {},
      Map<MelvorId, int> resources = const {},
      int abyssalXp = 0,
      int ap = 0,
      double health = 100,
      bool abyssDone = true,
    }) => GlobalState.test(
      registries,
      skillStates: {
        Skill.town: SkillState(xp: 0, masteryPoolXp: 0, abyssalXp: abyssalXp),
      },
      currencies: {Currency.abyssalPieces: ap},
      dungeonCompletions: {if (abyssDone) abyssDungeon: 1},
      township: TownshipState(
        registry: registries.township,
        resources: resources,
        health: health,
        biomes: {plains: BiomeState(buildings: plainsBuildings)},
      ),
    );

    test('buildings provide soul storage and fortification by efficiency', () {
      final state = town(
        plainsBuildings: {
          gatewayId: const BuildingState(count: 1),
          wallsId: const BuildingState(count: 4, efficiency: 50),
        },
        health: 80,
      );
      final stats = state.township.unmodifiedStats;
      expect(stats.soulStorage, 1000);
      expect(stats.capacity(TownshipStorage.soul), 1000);
      expect(stats.fortification, 1.0);
      // Health scales the fortification that counts.
      expect(stats.currentFortification, 0.8);

      final boosted = TownshipStats.calculate(
        state.township,
        modifiers: const TownshipModifiers(maxSoulStoragePercent: 10),
      );
      expect(boosted.soulStorage, 1100);
      // Without soul storage buildings there is room for one.
      expect(town().township.unmodifiedStats.soulStorage, 1);
    });

    test('abyssal resources fill soul storage, not storage', () {
      final state = town(
        plainsBuildings: {gatewayId: const BuildingState(count: 1)},
        // Normal storage is full; soul storage is not.
        resources: {woodId: 50000, obsidianId: 700},
      );
      expect(state.township.resourcesStoredIn(TownshipStorage.soul), 700);
      expect(state.township.totalResourcesStored, 50000);
      final township = processTownUpdate(
        state.township,
        registries.township,
        Random(0),
        townshipLevel: 1,
      ).state;
      // 400 produced, 300 room left in soul storage.
      expect(township.resourceAmount(obsidianId), 1000);
      expect(township.resourceAmount(woodId), 50000);
    });

    test('an abyssal tier needs the abyssal Township level', () {
      final forge = registries.township.buildingById(forgeId)!;
      expect(
        town().townshipBuildingLockReason(forge),
        'Requires abyssal Township level 10 (now 1)',
      );
      final level10 = town(abyssalXp: startXpForAbyssalLevel(10));
      expect(level10.townshipBuildingLockReason(forge), isNull);
    });

    test('abyssal tier 3 also needs fortification', () {
      final deepBiome = registries.township.biomeById(deep)!;
      final level20 = startXpForAbyssalLevel(20);
      expect(
        town(abyssalXp: level20).townshipBiomeLockReason(deepBiome),
        'Requires 2.5% fortification (now 0%)',
      );
      final fortified = town(
        abyssalXp: level20,
        plainsBuildings: {wallsId: const BuildingState(count: 5)},
      );
      expect(fortified.townshipBiomeLockReason(deepBiome), isNull);
    });

    test('a building needs its requirements and pays Abyssal Pieces', () {
      final locked = town(abyssDone: false, ap: 5000);
      expect(
        locked.cannotBuildTownshipBuildingReason(plains, gatewayId),
        'Requirements not met',
      );
      expect(
        town().cannotBuildTownshipBuildingReason(plains, gatewayId),
        'Not enough AP (need 1000)',
      );
      final built = town(
        ap: 5000,
      ).buildTownshipBuilding(plains, gatewayId, random: Random(0));
      expect(built.currency(Currency.abyssalPieces), 4000);
      expect(built.township.totalBuildingCount(gatewayId), 1);
    });
  });
}
