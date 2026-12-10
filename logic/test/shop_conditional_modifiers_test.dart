import 'package:logic/logic.dart';
import 'package:logic/src/types/conditional_modifier.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// Into the Abyss's depth relics (Echoes of Woe and others) grant
/// modifiers only while the player deals Abyssal damage: the purchase's
/// `contains.conditionalModifiers` (shop.js computeProvidedStats).
void main() {
  late Registries abyss;
  const echoesOfWoe = MelvorId('melvorItA:Echoes_of_Woe');

  setUpAll(() async {
    await loadTestRegistries();
    abyss = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
  });

  test('a relic parses its conditional modifiers', () {
    final conditional = abyss.shop
        .byId(echoesOfWoe)!
        .contains
        .conditionalModifiers
        .single;
    final condition = conditional.condition as DamageTypeCondition;
    expect(condition.character, ConditionCharacter.player);
    expect(condition.damageType, const MelvorId('melvorItA:Abyssal'));
    expect(conditional.modifiers.byName('minHitBasedOnMaxHit')?.totalValue, 10);
  });

  test('a bought relic joins the conditional modifiers', () {
    final relic = abyss.shop.byId(echoesOfWoe)!.contains;
    final table = GlobalState.test(abyss).modifierTable;
    expect(
      table.gearConditionalModifiers,
      isNot(contains(relic.conditionalModifiers.single)),
    );

    final bought = GlobalState.test(
      abyss,
      shop: ShopState(purchaseCounts: {echoesOfWoe: 1}),
    ).modifierTable;
    expect(
      bought.gearConditionalModifiers,
      contains(relic.conditionalModifiers.single),
    );
  });
}
