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
      'Swamp: Requires Township level 15',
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
      'Requires Township level 35',
    );
    expect(
      town(
        level: 35,
        houses: 24,
      ).cannotBuildTownshipBuildingReason(_grasslands, _schoolId),
      'Requires 2500 population',
    );
    expect(
      town(
        level: 35,
        houses: 25,
      ).cannotBuildTownshipBuildingReason(_grasslands, _schoolId),
      isNull,
    );
  });
}
