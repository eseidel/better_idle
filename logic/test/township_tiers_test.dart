import 'package:logic/logic.dart';
import 'package:test/test.dart';

const _grasslands = MelvorId('melvorF:Grasslands');
const _swamp = MelvorId('melvorF:Swamp');
const _houseId = MelvorId('melvorF:House');
const _schoolId = MelvorId('melvorF:Large_School');

TownshipBuilding _building(
  MelvorId id, {
  required int tier,
  required Set<MelvorId> biomes,
  int population = 0,
}) => TownshipBuilding(
  id: id,
  name: id.localId,
  tier: tier,
  validBiomes: biomes,
  biomeData: {
    for (final biome in biomes)
      biome: BuildingBiomeData(
        biomeId: biome,
        costs: const {},
        population: population,
        happiness: 0,
        education: 0,
        storage: 0,
        production: const {},
        worship: 0,
      ),
  },
);

// Melvor: township.js `populationForTier`, `checkTierReqs`,
// `isBiomeUnlocked` and `canBuildTierOfBuilding`.
void main() {
  final registry = TownshipRegistry(
    biomes: const [
      TownshipBiome(id: _grasslands, name: 'Grasslands', tier: 1),
      TownshipBiome(id: _swamp, name: 'Swamp', tier: 2),
    ],
    buildings: [
      _building(
        _houseId,
        tier: 1,
        biomes: {_grasslands, _swamp},
        population: 100,
      ),
      _building(_schoolId, tier: 3, biomes: {_grasslands}),
    ],
  );
  final registries = Registries.test(township: registry);

  GlobalState town({int level = 1, int houses = 0}) => GlobalState.test(
    registries,
    skillStates: {
      Skill.town: SkillState(xp: startXpForLevel(level), masteryPoolXp: 0),
    },
    township: TownshipState(registry: registry).withBiomeState(
      _grasslands,
      BiomeState(buildings: {_houseId: BuildingState(count: houses)}),
    ),
  );

  test("each tier's level and population", () {
    expect(TownshipTierRequirement.of(2).level, 15);
    expect(TownshipTierRequirement.of(2).population, 0);
    expect(TownshipTierRequirement.of(3).population, 2500);
    // Throne of the Herald's tier 7 buildings no longer throw.
    expect(TownshipTierRequirement.of(7).level, 110);
    expect(TownshipTierRequirement.of(7).population, 175000);
    expect(() => TownshipTierRequirement.of(9), throwsArgumentError);
  });

  test('a tier 2 biome opens at Township level 15', () {
    final swamp = registry.biomeById(_swamp)!;
    expect(town(level: 14).isTownshipBiomeUnlocked(swamp), isFalse);
    expect(
      town(level: 14).cannotBuildTownshipBuildingReason(_swamp, _houseId),
      'Swamp: Requires Township level 15 (now 14)',
    );
    expect(town(level: 15).isTownshipBiomeUnlocked(swamp), isTrue);
    expect(
      town(level: 15).cannotBuildTownshipBuildingReason(_swamp, _houseId),
      isNull,
    );
  });

  test('a tier 3 building needs level 35 and 2500 population', () {
    expect(
      town(
        level: 34,
        houses: 25,
      ).cannotBuildTownshipBuildingReason(_grasslands, _schoolId),
      'Requires Township level 35 (now 34)',
    );
    expect(
      town(
        level: 35,
        houses: 24,
      ).cannotBuildTownshipBuildingReason(_grasslands, _schoolId),
      'Requires 2,500 population (now 2,400)',
    );
    expect(
      town(
        level: 35,
        houses: 25,
      ).cannotBuildTownshipBuildingReason(_grasslands, _schoolId),
      isNull,
    );
  });

  List<String> unmet(GlobalState state) => [
    for (final r in state.unmetTownshipBuildingRequirements(
      registry.buildingById(_schoolId)!,
    ))
      r.message,
  ];

  test('every unmet requirement is listed, not just the first', () {
    expect(unmet(town(level: 34, houses: 24)), [
      'Requires Township level 35 (now 34)',
      'Requires 2,500 population (now 2,400)',
    ]);
    expect(unmet(town(level: 35, houses: 25)), isEmpty);
  });

  test('a population held back only by health says so', () {
    final state = town(level: 35, houses: 25);
    final sick = state.copyWith(township: state.township.copyWith(health: 80));
    expect(unmet(sick), [
      'Requires 2,500 population (now 2,000 at 80% health)',
    ]);
  });

  // Melvor: currentPopulation is of townData.population, which has the
  // season's and the player's happiness in it.
  test("the season's happiness counts toward the population needed", () {
    const deity = MelvorId('melvorF:Deity');
    const happy = TownshipSeason(
      id: MelvorId('melvorF:Happy'),
      name: 'Happy',
      media: null,
      seasonLength: 1,
      order: 0,
      modifiers: ModifierDataSet([
        ModifierData(
          name: 'flatTownshipHappiness',
          entries: [ModifierEntry(value: 50)],
        ),
      ]),
    );
    final state = town(level: 35, houses: 20);
    expect(unmet(state), hasLength(1));
    final seasonal = TownshipRegistry(
      biomes: registry.biomes,
      buildings: registry.buildings,
      seasons: const [happy],
      // A season applies once a deity is chosen.
      deities: const [TownshipDeity(id: deity, name: 'Deity')],
    );
    final inSeason = GlobalState.test(
      Registries.test(township: seasonal),
      skillStates: state.skillStates,
      township: TownshipState(
        registry: seasonal,
        biomes: state.township.biomes,
        worshipId: deity,
        seasonId: happy.id,
      ),
    );
    expect(inSeason.townshipStats.effectivePopulation, 3000);
    expect(unmet(inSeason), isEmpty);
  });
}
