import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// Wins every roll.
class _Lucky implements Random {
  @override
  double nextDouble() => 0;

  @override
  int nextInt(int max) => 0;

  @override
  bool nextBool() => false;
}

/// Loses every roll.
class _Unlucky implements Random {
  @override
  double nextDouble() => 0.999;

  @override
  int nextInt(int max) => max - 1;

  @override
  bool nextBool() => true;
}

const _spring = MelvorId('melvorF:Spring');
const _summer = MelvorId('melvorF:Summer');
const _winter = MelvorId('melvorF:Winter');
const _nightfall = MelvorId('melvorF:Nightfall');
const _aeris = MelvorId('melvorF:Aeris');
const _food = MelvorId('melvorF:Food');

// Melvor: township.js `tickSeason` and `addProvidedStats`, and the
// skillData.Township.seasons data.
void main() {
  late TownshipRegistry registry;

  setUpAll(() async {
    await loadTestRegistries();
    registry = testRegistries.township;
  });

  GlobalState town({MelvorId? seasonId, MelvorId deity = _aeris}) =>
      GlobalState.test(
        testRegistries,
        township: TownshipState(
          registry: registry,
          worshipId: deity,
          seasonId: seasonId,
        ),
      );

  group('season data', () {
    test('a new town starts in Spring', () {
      expect(TownshipState(registry: registry).season?.id, _spring);
    });

    test("each season's modifiers reach the town", () {
      final spring = town().townshipModifiers;
      expect(spring.flatHappiness, 50);
      expect(spring.flatEducation, 50);
      expect(spring.repairCostPercent, -25);
      expect(spring.resourceProductionPercent[_food], 25);

      // Summer gives +25 education and +25% GP; the old enum had none.
      final summer = town(seasonId: _summer).townshipModifiers;
      expect(summer.flatHappiness, 0);
      expect(summer.flatEducation, 25);
      expect(summer.gpProductionPercent, 25);

      final winter = town(seasonId: _winter).townshipModifiers;
      expect(winter.flatEducation, -50);
      expect(winter.gpProductionPercent, -50);
      expect(winter.repairCostPercent, 50);
    });

    test('the season applies only once a deity is chosen', () {
      final unfounded = GlobalState.test(testRegistries);
      expect(unfounded.townshipModifiers.flatHappiness, 0);
    });
  });

  group('tickSeason', () {
    test('a season lasts its seasonLength in town updates', () {
      var state = TownshipState(registry: registry);
      for (var i = 0; i < 71; i++) {
        state = state.tickSeason(_Lucky());
      }
      expect(state.season?.id, _spring);
      expect(state.seasonUpdatesRemaining, 1);
      state = state.tickSeason(_Lucky());
      expect(state.season?.id, _summer);
      expect(state.seasonUpdatesRemaining, 72);
    });

    test('Winter is followed by Spring', () {
      final state = TownshipState(
        registry: registry,
        seasonId: _winter,
        seasonUpdatesRemaining: 1,
      ).tickSeason(_Lucky());
      expect(state.season?.id, _spring);
    });

    test('an enabled rare season can replace the next one', () {
      final ending = TownshipState(
        registry: registry,
        seasonId: _summer,
        seasonUpdatesRemaining: 1,
      );
      expect(
        ending.tickSeason(_Unlucky(), rareSeasonOrders: [4]).season?.id,
        isNot(_nightfall),
      );
      final night = ending.tickSeason(_Lucky(), rareSeasonOrders: [4]);
      expect(night.season?.id, _nightfall);
      expect(night.previousSeasonId, _summer);

      // After it, the cycle resumes after the season before it.
      final after = night
          .copyWith(seasonUpdatesRemaining: 1)
          .tickSeason(_Unlucky(), rareSeasonOrders: [4]);
      expect(after.season?.id, const MelvorId('melvorF:Fall'));
    });

    test('updates over a boundary change the season and its modifiers', () {
      final start = town().copyWith(
        township: town().township.copyWith(seasonUpdatesRemaining: 1),
      );
      expect(start.township.seasonTicksRemaining, ticksPerHour);
      final builder = StateUpdateBuilder(start);
      consumeTicks(builder, ticksPerHour * 2, random: Random(1));
      final after = builder.state;
      expect(after.township.season?.id, _summer);
      expect(after.townshipModifiers.gpProductionPercent, 25);
    });
  });

  group('deities', () {
    test("a deity's season doubles only its bonuses", () {
      // Aeris: Mountains +25% at four of five checkpoints, Desert -50%,
      // building cost -25% at 95%; x2 in Spring.
      final aeris = registry.deityById(_aeris)!;
      const mountains = MelvorId('melvorF:Mountains');
      const desert = MelvorId('melvorF:Desert');
      expect(aeris.productionModifierForBiome(mountains, 100), 100);
      expect(
        aeris.productionModifierForBiome(mountains, 100, seasonId: _spring),
        200,
      );
      expect(
        aeris.productionModifierForBiome(mountains, 100, seasonId: _summer),
        100,
      );
      expect(
        aeris.productionModifierForBiome(desert, 100, seasonId: _spring),
        -50,
      );
      expect(aeris.buildingCostModifier(100, seasonId: _spring), -50);
    });

    test('the deity cannot change during Nightfall', () {
      final night = town(seasonId: _nightfall);
      expect(night.township.season?.disableWorshipChange, isTrue);
      expect(
        () => night.selectWorship(const MelvorId('melvorF:Glacia')),
        throwsStateError,
      );
      expect(
        town()
            .addCurrency(Currency.gp, GlobalState.worshipChangeCost)
            .selectWorship(const MelvorId('melvorF:Glacia'))
            .township
            .worshipId,
        const MelvorId('melvorF:Glacia'),
      );
    });
  });

  // Melvor: township.js `confirmChangeOfWorship` removes WORSHIP_CHANGE_COST
  // (50M GP); the first choice of deity (`confirmWorship`) is free.
  group('changing deity', () {
    const glacia = MelvorId('melvorF:Glacia');

    // Melvor: TownshipWorship.unlockRequirements. Bane needs Impending
    // Darkness completed once (melvorFull.json).
    test('a locked deity is refused until its requirement is met', () {
      const bane = MelvorId('melvorF:Bane');
      const darkness = MelvorId('melvorF:Impending_Darkness');
      expect(registry.deityById(bane)!.unlockRequirements, [
        const DungeonCompletionRequirement(dungeonId: darkness, count: 1),
      ]);
      final fresh = GlobalState.test(
        testRegistries,
        township: TownshipState(registry: registry),
      );
      expect(fresh.unmetDeityRequirements(bane), hasLength(1));
      expect(fresh.unmetDeityRequirements(_aeris), isEmpty);
      expect(fresh.cannotSelectWorshipReason(bane), 'Bane is locked');
      expect(() => fresh.selectWorship(bane), throwsStateError);

      final cleared = fresh.copyWith(dungeonCompletions: {darkness: 1});
      expect(cleared.cannotSelectWorshipReason(bane), isNull);
      expect(cleared.selectWorship(bane).township.worshipId, bane);
    });

    test('the first deity is free', () {
      final fresh = GlobalState.test(
        testRegistries,
        township: TownshipState(registry: registry),
      );
      expect(fresh.cannotSelectWorshipReason(_aeris), isNull);
      final chosen = fresh.selectWorship(_aeris);
      expect(chosen.township.worshipId, _aeris);
      expect(chosen.gp, 0);
    });

    // Melvor: Township.addStartingBuildings, when the town is created.
    test('the first deity founds the town with its starting buildings', () {
      final fresh = GlobalState.test(
        testRegistries,
        township: TownshipState(registry: registry),
      );
      final town = fresh.selectWorship(_aeris).township;
      for (final (:biome, :building) in TownshipState.startingBuildings) {
        expect(registry.buildingById(building), isNotNull);
        expect(town.buildingState(biome, building).count, 1);
      }
      expect(town.unmodifiedStats.population, greaterThan(0));

      // Changing deity later doesn't add them again.
      final rich = fresh
          .copyWith(township: fresh.township.copyWith(worshipId: _aeris))
          .addCurrency(Currency.gp, GlobalState.worshipChangeCost);
      final changed = rich.selectWorship(glacia).township;
      expect(changed.builtBuildings, isEmpty);
    });

    test('re-selecting the current deity is free', () {
      expect(town().cannotSelectWorshipReason(_aeris), isNull);
      expect(town().selectWorship(_aeris).gp, 0);
    });

    test('changing costs 50M GP', () {
      expect(GlobalState.worshipChangeCost, 50000000);
      final rich = town().addCurrency(
        Currency.gp,
        GlobalState.worshipChangeCost + 7,
      );
      final changed = rich.selectWorship(glacia);
      expect(changed.township.worshipId, glacia);
      expect(changed.gp, 7);
    });

    test('changing is refused without the GP', () {
      final poor = town().addCurrency(
        Currency.gp,
        GlobalState.worshipChangeCost - 1,
      );
      expect(poor.cannotSelectWorshipReason(glacia), contains('GP'));
      expect(() => poor.selectWorship(glacia), throwsStateError);
    });
  });
}
