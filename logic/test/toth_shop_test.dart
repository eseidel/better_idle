import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// Throne of the Herald's tools and cooking upgrades extend the base game's
/// upgrade chains. Melvor re-roots its `shopUpgradeChains` at the Divine
/// tools (`modifications.shopUpgradeChains`); our chains are walked from the
/// purchase requirements, so the new tiers join with no patch.
void main() {
  late Registries throne;

  setUpAll(() async {
    await loadTestRegistries();
    throne = await loadCachedRegistries(
      expansions: {Expansion.throneOfTheHerald},
    );
  });

  List<MelvorId> ids(String namespace, List<String> names) => [
    for (final name in names) MelvorId('$namespace:$name'),
  ];

  for (final (skill, tool) in [
    (Skill.mining, 'Pickaxe'),
    (Skill.woodcutting, 'Axe'),
    (Skill.fishing, 'Fishing_Rod'),
  ]) {
    test('the ${skill.name} chain runs on to the Divine $tool', () {
      final baseChain = testRegistries.shop.skillUpgradeChain(skill);
      expect(baseChain.last, MelvorId('melvorD:Dragon_$tool'));
      expect(throne.shop.skillUpgradeChain(skill), [
        ...baseChain,
        ...ids('melvorTotH', [
          'Corundum_$tool',
          'Augite_$tool',
          'Meteorite_$tool',
          'Divine_$tool',
        ]),
      ]);
    });
  }

  test('cooking chains run on to the expansion upgrades', () {
    final shop = throne.shop;
    expect(
      shop.cookingFireChain.reversed.take(3).toList().reversed,
      ids('melvorTotH', [
        'SpruceCookingFire',
        'ElderWoodCookingFire',
        'CarrionCookingFire',
      ]),
    );
    expect(
      shop.cookingFurnaceChain.reversed.take(3).toList().reversed,
      ids('melvorTotH', ['CorundumFurnace', 'AugiteFurnace', 'DivineFurnace']),
    );
    expect(
      shop.cookingPotChain.reversed.take(3).toList().reversed,
      ids('melvorTotH', ['IridiumPot', 'PalladiumPot', 'DivinePot']),
    );
    expect(
      shop.cookingFireChain.length,
      testRegistries.shop.cookingFireChain.length + 3,
    );
  });
}
