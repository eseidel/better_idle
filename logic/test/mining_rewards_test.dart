import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'synergy_test_helper.dart';
import 'test_helper.dart';

/// A Random whose nextDouble always returns [_value].
class _FixedRandom implements Random {
  _FixedRandom(this._value);

  final double _value;

  @override
  double nextDouble() => _value;

  @override
  int nextInt(int max) => 0;

  @override
  bool nextBool() => false;
}

void main() {
  late MiningAction copper;
  late Set<MelvorId> gemIds;

  setUpAll(() async {
    await loadTestRegistries();
    copper = testRegistries.miningAction('Copper');
    gemIds = {
      for (final entry in (testDrops.randomGems as DropTable).entries)
        entry.itemID,
    };
  });

  /// Mines [action] once with [modifiers] and [random]; returns the builder.
  StateUpdateBuilder mine(
    SkillAction action,
    Map<String, num> modifiers,
    double roll,
  ) {
    final builder = StateUpdateBuilder(GlobalState.test(testRegistries));
    rollAndCollectDrops(
      builder,
      action,
      StubModifierProvider(modifiers),
      _FixedRandom(roll),
      const NoSelectedRecipe(),
    );
    return builder;
  }

  int gemsIn(StateUpdateBuilder builder) =>
      gemIds.fold(0, (sum, id) => sum + builder.state.inventory.countById(id));

  // Melvor (rockTicking.js, Mining.getRockGemChance): the gem chance is
  // (1 + miningGemChance) percent, times (1 + offItemChance / 100).
  group('miningGemChance', () {
    test('a swing rarely finds a gem without the modifier', () {
      expect(gemsIn(mine(copper, {}, 0.5)), 0);
    });

    test('adds percentage points to the 1% base chance', () {
      expect(gemsIn(mine(copper, {'miningGemChance': 100}, 0.5)), 1);
      // 49 points is not enough for a roll of 0.5 (1% + 49% = 50%).
      expect(gemsIn(mine(copper, {'miningGemChance': 48}, 0.5)), 0);
    });
  });

  // Melvor (skill.js, rollForAdditionalItems): additionalRandomGemChance
  // rolls one random gem on any skill action.
  group('additionalRandomGemChance', () {
    test('grants a random gem on a mining swing', () {
      expect(gemsIn(mine(copper, {'additionalRandomGemChance': 100}, 0.5)), 1);
    });

    test('applies to other skills too', () {
      final oak = testRegistries.woodcuttingAction('Oak Tree');
      expect(gemsIn(mine(oak, {}, 0.5)), 0);
      expect(gemsIn(mine(oak, {'additionalRandomGemChance': 100}, 0.5)), 1);
    });

    test('does not roll when the chance is not positive', () {
      final oak = testRegistries.woodcuttingAction('Oak Tree');
      expect(gemsIn(mine(oak, {'additionalRandomGemChance': 0}, 0)), 0);
    });
  });

  // Melvor (rockTicking.js, Mining.actionRewards): miningBarChance gives the
  // bar version of the ore (smelting recipes in the Bars category).
  group('miningBarChance', () {
    const bronzeBar = MelvorId('melvorD:Bronze_Bar');

    test('bar for ore comes from the smelting recipes', () {
      final smithing = testRegistries.smithing;
      expect(smithing.barForOre(copper.productId), bronzeBar);
      expect(
        smithing.barForOre(const MelvorId('melvorD:Iron_Ore')),
        const MelvorId('melvorD:Iron_Bar'),
      );
      // Coal is a smelting ingredient but never turns into a bar.
      expect(smithing.barForOre(const MelvorId('melvorD:Coal_Ore')), isNull);
      expect(smithing.barForOre(const MelvorId('melvorD:Bronze_Bar')), isNull);
    });

    test('no bar without the modifier', () {
      expect(mine(copper, {}, 0.5).state.inventory.countById(bronzeBar), 0);
    });

    test('a successful roll adds one bar next to the ore', () {
      final builder = mine(copper, {'miningBarChance': 60}, 0.5);
      expect(builder.state.inventory.countById(bronzeBar), 1);
      expect(builder.state.inventory.countById(copper.productId), 1);
    });

    test('a failed roll adds no bar', () {
      expect(
        mine(copper, {
          'miningBarChance': 40,
        }, 0.5).state.inventory.countById(bronzeBar),
        0,
      );
    });

    test('the Mole + Salamander synergy turns mined ore into bars', () {
      final synergy = synergyWithModifier('miningBarChance');
      var state = withSynergyActive(GlobalState.test(testRegistries), synergy);
      final random = _FixedRandom(0);
      state = state.startAction(copper, random: random);
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 30, random: random);
      expect(builder.state.inventory.countById(bronzeBar), greaterThan(0));
    });

    test('rocks without a smelted version give no bar', () {
      final essence = testRegistries.miningAction('Rune Essence');
      final builder = mine(essence, {'miningBarChance': 100}, 0);
      expect(
        builder.state.inventory.items.any(
          (stack) => stack.item.id.name.endsWith('Bar'),
        ),
        isFalse,
      );
    });
  });
}
