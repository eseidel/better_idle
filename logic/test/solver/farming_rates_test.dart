import 'package:logic/logic.dart';
import 'package:logic/src/solver/analysis/farming_rates.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

void main() {
  late GlobalState fresh;
  late FarmingRateOracle oracle;
  late FarmingCrop potato;

  setUpAll(() async {
    await loadTestRegistries();
    fresh = GlobalState.empty(testRegistries);
    oracle = FarmingRateOracle.of(testRegistries);
    potato = testRegistries.farming.crops.firstWhere(
      (c) => c.seedId == const MelvorId('melvorD:Potato_Seed'),
    );
  });

  Item item(String id) => testRegistries.items.byId(MelvorId(id));

  /// Per-harvest totals, the way a player counts them.
  Map<String, double> perHarvest(
    Map<MelvorId, double> perPlotTick,
    int ticks,
  ) => {
    for (final MapEntry(:key, :value) in perPlotTick.entries)
      key.localId: value * ticks,
  };

  group('FarmingRateOracle', () {
    test('a plot with no compost loses about half its crops', () {
      // Farming.harvestPlot: a crop survives with (50 + compost)% chance.
      final bare = oracle.ratesFor(fresh, potato);
      final full = oracle.ratesFor(
        fresh,
        potato,
        compost: item('melvorD:Compost'),
      );
      final bareMade = perHarvest(bare.madePerPlotTick, bare.growthTicks);
      final fullMade = perHarvest(full.madePerPlotTick, full.growthTicks);
      expect(bareMade['Potatoes']! / fullMade['Potatoes']!, closeTo(0.5, 0.1));
      expect(bare.xpPerPlotTick, lessThan(full.xpPerPlotTick));
      expect(bare.growthTicks, fresh.cropGrowthTicks(potato));
    });

    test('spends the seeds and the compost each planting takes', () {
      final compost = item('melvorD:Compost');
      final rates = oracle.ratesFor(fresh, potato, compost: compost);
      final used = perHarvest(rates.usedPerPlotTick, rates.growthTicks);
      expect(used['Potato_Seed'], closeTo(fresh.cropSeedCost(potato), 1e-9));
      // Compost is worth 10 of the plot's 50; nothing preserves it yet.
      expect(
        used['Compost'],
        closeTo(maxPlotCompost / compost.compostValue!, 1e-9),
      );
    });

    test("Weird Gloop's harvest bonus grows more per plot than Compost", () {
      final compost = oracle.ratesFor(
        fresh,
        potato,
        compost: item('melvorD:Compost'),
      );
      final gloop = oracle.ratesFor(
        fresh,
        potato,
        compost: item('melvorD:Weird_Gloop'),
      );
      expect(
        gloop.madePerPlotTick[potato.productId],
        greaterThan(compost.madePerPlotTick[potato.productId]!),
      );
      final used = perHarvest(gloop.usedPerPlotTick, gloop.growthTicks);
      expect(used['Weird_Gloop'], closeTo(1, 1e-9));
    });

    test('caches by mastery band, not by Farming level', () {
      final first = oracle.ratesFor(fresh, potato);
      final leveled = fresh.addSkillXp(Skill.farming, startXpForLevel(20));
      expect(identical(oracle.ratesFor(leveled, potato), first), isTrue);
      final mastered = fresh.addActionMasteryXp(
        potato.id,
        startXpForLevel(50).toDouble(),
      );
      expect(identical(oracle.ratesFor(mastered, potato), first), isFalse);
    });
  });
}
