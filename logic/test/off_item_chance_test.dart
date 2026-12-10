import 'dart:math';

import 'package:logic/logic.dart';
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

void main() {
  late MiningAction copper;
  late SkillAction oak;
  late Item birdNest;
  late Item gem;

  setUpAll(() async {
    await loadTestRegistries();
    copper = testRegistries.miningAction('Copper');
    oak = testRegistries.woodcuttingAction('Oak Tree');
    birdNest = testItems.byName('Bird Nest');
    gem = testItems.byId(
      (testDrops.randomGems as DropTable).entries.first.itemID,
    );
  });

  StateUpdateBuilder roll(
    SkillAction action,
    double random, {
    int offItemChance = 0,
  }) {
    final builder = StateUpdateBuilder(GlobalState.test(testRegistries));
    rollAndCollectDrops(
      builder,
      action,
      StubModifierProvider({'offItemChance': offItemChance}),
      _FixedRandom(random),
      const NoSelectedRecipe(),
    );
    return builder;
  }

  // Melvor (utils.js): rollForOffItem(chance) rolls chance * (1 +
  // offItemChance / 100). It applies to global rare items, mastery tokens,
  // bird nests, mining gems and firemaking products.
  group('offItemChance', () {
    test('multiplies the chance of a mining gem', () {
      // Base gem chance is 1%: a roll of 1.5% misses, but succeeds at 2%.
      final base = roll(copper, 0.015);
      final boosted = roll(copper, 0.015, offItemChance: 100);
      // Gems found are the only drops that can differ here.
      int gems(StateUpdateBuilder b) => (testDrops.randomGems as DropTable)
          .entries
          .fold(0, (sum, e) => sum + b.state.inventory.countById(e.itemID));
      expect(gems(base), 0);
      expect(gems(boosted), 1);
    });

    test('multiplies the chance of a bird nest from woodcutting', () {
      // Each tree lists its own nests (WoodcuttingTree.randomProducts).
      final nestDrop = (oak as WoodcuttingTree).randomProducts.firstWhere(
        (d) => d.itemId == birdNest.id,
      );
      final between = nestDrop.rate * 1.5;
      final base = roll(oak, between);
      final boosted = roll(oak, between, offItemChance: 100);
      expect(base.state.inventory.countOfItem(birdNest), 0);
      expect(boosted.state.inventory.countOfItem(birdNest), 1);
    });

    test('multiplies the chance of a mastery token', () {
      const drop = MasteryTokenDrop(skill: Skill.woodcutting);
      final unlocked = GlobalState.test(
        testRegistries,
      ).unlockedActionsCount(Skill.woodcutting);
      final between = drop.dropChance(unlocked) * 1.5;
      ItemStack? token(num offItemChance) => rollMasteryToken(
        testRegistries,
        Skill.woodcutting,
        realm: Realm.melvor,
        unlockedActions: unlocked,
        modifiers: StubModifierProvider({'offItemChance': offItemChance}),
        random: _FixedRandom(between),
      );
      expect(token(0), isNull);
      expect(token(100), isNotNull);
    });

    test('multiplies the chance of a rare drop', () {
      const drop = RareDrop(
        itemId: MelvorId('melvorD:Bird_Nest'),
        chance: FixedChance(0.01),
      );
      ItemStack? rare(double multiplier) => drop.rollWithContext(
        testItems,
        _FixedRandom(0.015),
        skillLevel: 1,
        totalMastery: 0,
        hasRequiredItem: true,
        chanceMultiplier: multiplier,
      );
      expect(rare(1), isNull);
      expect(rare(2), isNotNull);
    });

    test('without the modifier nothing changes', () {
      expect(roll(copper, 0.015).state.inventory.countOfItem(gem), 0);
    });
  });
}
