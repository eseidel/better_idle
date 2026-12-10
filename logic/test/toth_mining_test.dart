import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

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

/// Gem rolls on a mining swing (rockTicking.js, `Mining.actionRewards`):
/// every rock rolls a 1% gem (`getRockGemChance`), which Pure Essence turns
/// into Runestone (`addRandomGemReward`), and Throne of the Herald's gem
/// rocks roll a superior gem too (`getRockSuperiorGemChance`).
void main() {
  late Registries throne;
  late Set<MelvorId> gemIds;
  late Set<MelvorId> superiorGemIds;

  setUpAll(() async {
    await loadTestRegistries();
    throne = await loadCachedRegistries(
      expansions: {Expansion.throneOfTheHerald},
    );
    gemIds = {
      for (final entry in (throne.drops.randomGems as DropTable).entries)
        entry.itemID,
    };
    superiorGemIds = {
      for (final entry in throne.drops.randomSuperiorGems!.entries)
        entry.itemID,
    };
  });

  const runestone = MelvorId('melvorTotH:Runestone');

  MiningAction rock(Registries registries, String id) =>
      registries.mining.byId(MelvorId(id))!;

  /// Mines [action] once with [modifiers], every roll landing on [roll].
  Inventory mine(
    Registries registries,
    MiningAction action,
    double roll, {
    Map<String, num> modifiers = const {},
  }) {
    final builder = StateUpdateBuilder(GlobalState.test(registries));
    rollAndCollectDrops(
      builder,
      action,
      StubModifierProvider(modifiers),
      _FixedRandom(roll),
      const NoSelectedRecipe(),
    );
    return builder.state.inventory;
  }

  int count(Inventory inventory, Set<MelvorId> ids) =>
      ids.fold(0, (sum, id) => sum + inventory.countById(id));

  /// Superior gems found mining [action], not counting the rock's own
  /// product (an Onyx rock yields Onyx).
  int superiorGems(Inventory inventory, MiningAction action) =>
      count(inventory, superiorGemIds) -
      (superiorGemIds.contains(action.productId) ? action.baseQuantity : 0);

  group('essence', () {
    test('Rune Essence finds a gem on the base 1% chance', () {
      final essence = testRegistries.miningAction('Rune Essence');
      final baseGems = {
        for (final entry in (testDrops.randomGems as DropTable).entries)
          entry.itemID,
      };
      expect(count(mine(testRegistries, essence, 0.005), baseGems), 1);
      expect(count(mine(testRegistries, essence, 0.015), baseGems), 0);
    });

    test('miningGemChance does not raise an essence rock', () {
      final essence = testRegistries.miningAction('Rune Essence');
      final copper = testRegistries.miningAction('Copper');
      const boost = {'miningGemChance': 100};
      final baseGems = {
        for (final entry in (testDrops.randomGems as DropTable).entries)
          entry.itemID,
      };
      expect(
        count(mine(testRegistries, essence, 0.5, modifiers: boost), baseGems),
        0,
      );
      expect(
        count(mine(testRegistries, copper, 0.5, modifiers: boost), baseGems),
        1,
      );
    });

    test('Pure Essence gives Runestone instead of a gem', () {
      final pure = rock(throne, 'melvorTotH:Pure_Essence');
      final inventory = mine(throne, pure, 0.005);
      expect(inventory.countById(runestone), 1);
      expect(count(inventory, gemIds), 0);
    });

    test('miningGemChance does not raise Pure Essence', () {
      final pure = rock(throne, 'melvorTotH:Pure_Essence');
      final inventory = mine(
        throne,
        pure,
        0.5,
        modifiers: {'miningGemChance': 100},
      );
      expect(inventory.countById(runestone), 0);
    });
  });

  group('superior gems', () {
    test('a gem rock rolls 10% for a superior gem', () {
      final onyx = rock(throne, 'melvorTotH:Onyx');
      expect(onyx.superiorGemChancePercent, 10);
      expect(superiorGems(mine(throne, onyx, 0.05), onyx), 1);
      expect(superiorGems(mine(throne, onyx, 0.15), onyx), 0);
    });

    test('qualitySuperiorGemChance adds percentage points', () {
      final onyx = rock(throne, 'melvorTotH:Onyx');
      final inventory = mine(
        throne,
        onyx,
        0.15,
        modifiers: {'qualitySuperiorGemChance': 10},
      );
      expect(superiorGems(inventory, onyx), 1);
    });

    test('Meteorite gives superior gems only through the modifier', () {
      final meteorite = rock(throne, 'melvorTotH:Meteorite_Ore');
      expect(meteorite.superiorGemChancePercent, 0);
      expect(count(mine(throne, meteorite, 0.05), superiorGemIds), 0);
      final boosted = mine(
        throne,
        meteorite,
        0.05,
        modifiers: {'qualitySuperiorGemChance': 10},
      );
      expect(count(boosted, superiorGemIds), 1);
    });

    test('ore rocks never roll superior gems', () {
      final corundumite = rock(throne, 'melvorTotH:Corundumite_Ore');
      expect(corundumite.superiorGemChancePercent, isNull);
      final inventory = mine(
        throne,
        corundumite,
        0.05,
        modifiers: {'qualitySuperiorGemChance': 100},
      );
      expect(count(inventory, superiorGemIds), 0);
    });

    test('base-game data has no superior gem table', () {
      expect(testDrops.randomSuperiorGems, isNull);
    });

    test('item doubling never doubles a superior gem', () {
      final onyx = rock(throne, 'melvorTotH:Onyx');
      final inventory = mine(
        throne,
        onyx,
        0.05,
        modifiers: {'skillItemDoublingChance': 100},
      );
      // The rock's own product (Onyx, itself a superior gem) doubles; the
      // superior gem found does not.
      expect(count(inventory, superiorGemIds), onyx.baseQuantity * 2 + 1);
    });
  });

  group('gem doubling and extra gems', () {
    Set<MelvorId> baseGems() => {
      for (final entry in (testDrops.randomGems as DropTable).entries)
        entry.itemID,
    };

    test('item doubling doubles a random gem', () {
      final copper = testRegistries.miningAction('Copper');
      final inventory = mine(
        testRegistries,
        copper,
        0.005,
        modifiers: {'skillItemDoublingChance': 100},
      );
      expect(count(inventory, baseGems()), 2);
    });

    test('Mole + Octopus finds another gem with each gem', () {
      final copper = testRegistries.miningAction('Copper');
      final inventory = mine(
        testRegistries,
        copper,
        0.005,
        modifiers: {'summoningSynergy_4_5': 100},
      );
      expect(count(inventory, baseGems()), 2);
      // No gem, no extra gem.
      final none = mine(
        testRegistries,
        copper,
        0.5,
        modifiers: {'summoningSynergy_4_5': 100},
      );
      expect(count(none, baseGems()), 0);
    });
  });
}
