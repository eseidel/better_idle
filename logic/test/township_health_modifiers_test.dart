// townshipHealth (Into the Abyss Township relic) raises the town's maximum
// health (Township.maxHealth: BASE_MAX_HEALTH + townshipHealth), and
// disableTownshipHealthDegradation (a Township relic) stops the 25% hourly
// chance to lose 1% health at level 15+ (Township.applyPreTickTownUpdates).
import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  const herbsId = MelvorId('melvorF:Herbs');
  const biomeId = MelvorId('melvorD:Grasslands');
  const buildingId = MelvorId('melvorD:Test_Building');

  // 100 herbs an hour: one health percent costs 10 herbs.
  final registry = TownshipRegistry(
    buildings: [
      TownshipBuilding(
        id: buildingId,
        name: 'Herb Garden',
        tier: 1,
        validBiomes: {biomeId},
        biomeData: {
          biomeId: BuildingBiomeData(
            biomeId: biomeId,
            costs: const {},
            population: 0,
            happiness: 0,
            education: 0,
            storage: 0,
            production: {herbsId: 100},
            worship: 0,
          ),
        },
      ),
    ],
    biomes: const [TownshipBiome(id: biomeId, name: 'Grasslands', tier: 1)],
    resources: const [
      TownshipResource(id: herbsId, name: 'Herbs', type: 'Raw'),
    ],
  );

  TownshipState town({double health = 100}) => TownshipState(
    registry: registry,
    resources: {herbsId: 1000},
    health: health,
    biomes: {
      biomeId: BiomeState(
        buildings: {buildingId: const BuildingState(count: 1)},
      ),
    },
  );

  const bonus = TownshipModifiers(healthBonus: 25);

  group('townshipHealth', () {
    test('raises the maximum health', () {
      expect(TownshipModifiers.none.maxHealth, 100);
      expect(bonus.maxHealth, 125);
    });

    test('heals past 100 up to the raised maximum', () {
      expect(town().maxHealableWith(HealingResource.herbs), 0);
      expect(
        town().maxHealableWith(HealingResource.herbs, modifiers: bonus),
        25,
      );
      final healed = town().healWith(
        HealingResource.herbs,
        30,
        modifiers: bonus,
      );
      expect(healed.health, 125);
    });

    test('health above 100 puts more citizens to work', () {
      final stats = TownshipStats.calculate(
        town(health: 125),
        modifiers: bonus,
      );
      expect(stats.health, 125);
      expect(
        TownshipStats.calculate(town(health: 125)).health,
        TownshipStats.maxHealth,
      );
    });

    test('read from the player modifiers', () {
      final state = GlobalState.test(
        testRegistries,
        equipment: ringWithModifier('townshipHealth', 25),
      );
      expect(state.townshipModifiers.maxHealth, 125);
    });
  });

  group('disableTownshipHealthDegradation', () {
    double healthAfter(int updates, TownshipModifiers modifiers) {
      final random = Random(1);
      var state = town();
      for (var i = 0; i < updates; i++) {
        state = processTownUpdate(
          state,
          registry,
          random,
          townshipLevel: 15,
          modifiers: modifiers,
        ).state;
      }
      return state.health;
    }

    test('stops health decay', () {
      expect(healthAfter(40, TownshipModifiers.none), lessThan(100));
      expect(
        healthAfter(
          40,
          const TownshipModifiers(disableHealthDegradation: true),
        ),
        100,
      );
    });

    test('read from the player modifiers', () {
      final state = GlobalState.test(
        testRegistries,
        equipment: ringWithModifier('disableTownshipHealthDegradation', 1),
      );
      expect(state.townshipModifiers.disableHealthDegradation, isTrue);
    });
  });
}
