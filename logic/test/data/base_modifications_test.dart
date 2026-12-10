import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/data/registries_io.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

/// The base game's own data modifications (melvorFull patching melvorDemo's
/// objects, #293), checked against the real data.
void main() {
  setUpAll(loadTestRegistries);

  const coal = MelvorId('melvorD:Coal_Ore');
  const ash = MelvorId('melvorF:Ash');
  const stardust = MelvorId('melvorF:Stardust');
  const fireSpirit = MelvorId('melvorD:Generous_Fire_Spirit');
  const charcoal = MelvorId('melvorTotH:Charcoal');

  FiremakingAction burn(Registries registries, String logs) =>
      registries.firemaking.byId(MelvorId('melvorD:$logs'))!;

  Map<MelvorId, Drop> productsById(FiremakingAction action) => {
    for (final drop in action.products) drop.itemId: drop,
  };

  group('Firemaking products', () {
    test('a log without its own list gets the default products', () {
      final products = productsById(burn(testRegistries, 'Normal_Logs'));
      expect(products.keys, unorderedEquals([coal, ash, fireSpirit]));
      expect(products[coal]!.rate, closeTo(0.40, 1e-9));
      // Ash scales with the 2s base interval: floor(1 * 0.001 * 2000).
      expect(products[ash]!.rate, closeTo(0.20, 1e-9));
      expect(products[ash]!.count, 2);
      expect(products[fireSpirit]!.rate, closeTo(0.001, 1e-9));
    });

    test('Magic Logs gains Ash and Stardust from melvorFull', () {
      final action = burn(testRegistries, 'Magic_Logs');
      final products = productsById(action);
      expect(products.keys, unorderedEquals([coal, ash, stardust, fireSpirit]));
      expect(products[stardust]!.rate, closeTo(0.01, 1e-9));
      expect(
        products[ash]!.count,
        (0.001 * action.maxDuration.inMilliseconds).floor(),
      );
    });

    test('only Magic Logs gives Stardust', () {
      final withStardust = testRegistries.firemaking.actions
          .where((a) => productsById(a).containsKey(stardust))
          .map((a) => a.id.localId.localId);
      expect(withStardust, ['Magic_Logs']);
    });

    test('products are per log, not skill-wide drops', () {
      final skillDropIds = testRegistries.drops
          .forSkill(Skill.firemaking)
          .whereType<Drop>()
          .map((d) => d.itemId);
      expect(skillDropIds, isNot(contains(coal)));
      expect(skillDropIds, isNot(contains(ash)));
    });

    test('Throne of the Herald adds Charcoal to every base log', () async {
      final registries = await loadCachedRegistries(
        expansions: {Expansion.throneOfTheHerald},
      );
      for (final logs in ['Normal_Logs', 'Magic_Logs']) {
        final products = productsById(burn(registries, logs));
        expect(products[charcoal]?.rate, closeTo(0.01, 1e-9), reason: logs);
      }
    });
  });

  test('the Firemaking skillcape always gives Ash', () {
    final cape = testItems.byId(const MelvorId('melvorD:Firemaking_Skillcape'));
    final scoped = cape.modifiers.byName('randomProductChance')!.entries;
    expect(
      scoped.map((e) => (e.scope?.itemId, e.value)),
      containsAll([(coal, 100), (ash, 100)]),
    );

    final action = burn(testRegistries, 'Normal_Logs');
    final state = GlobalState.test(
      testRegistries,
      equipment: Equipment(
        foodSlots: List.filled(foodSlotCount, null),
        selectedFoodSlot: 0,
        gearSlots: {EquipmentSlot.cape: cape},
      ),
    );
    final builder = StateUpdateBuilder(state);
    rollAndCollectDrops(
      builder,
      action,
      state.testModifiersFor(action),
      Random(0),
      const NoSelectedRecipe(),
    );
    expect(builder.state.inventory.countById(ash), 2);
    expect(builder.state.inventory.countById(coal), 1);
  });

  test('the burning amulets add Ash and Stardust chances', () {
    double chance(String amulet, MelvorId item) => testItems
        .byId(MelvorId('melvorD:$amulet'))
        .modifiers
        .byName('randomProductChance')!
        .entries
        .singleWhere((e) => e.scope?.itemId == item)
        .value
        .toDouble();
    expect(chance('Burning_Amulet_of_Ash', ash), 10);
    expect(chance('Burning_Amulet_of_Stardust', stardust), 20);
  });

  test('Mac deals more damage in slayer areas', () {
    final mac = testRegistries.pets.byId(const MelvorId('melvorD:Mac'));
    final modifier = mac.modifiers.byName('damageDealtToMonstersInArea')!;
    expect(
      modifier.entries.single.scope?.categoryId,
      const MelvorId('melvorF:SlayerAreas'),
    );
  });

  test('the Passive slot unlocks by completing Into the Mist', () {
    final passive = testSlots[EquipmentSlot.passive]!;
    expect(passive.unlockDungeonId, const MelvorId('melvorF:Into_the_Mist'));
  });

  test('dungeons are listed in Melvor order', () {
    final ids = testRegistries.combat.dungeons.all
        .map((d) => d.id.localId)
        .toList();
    expect(ids, [
      'Chicken_Coop',
      'Undead_Graveyard',
      'Bandit_Base',
      'Hall_of_Wizards',
      'Spider_Forest',
      'Miolite_Caves',
      'Deep_Sea_Ship',
      'Frozen_Cove',
      'Dragons_Den',
      'Volcanic_Cave',
      'Infernal_Stronghold',
      'Air_God_Dungeon',
      'Water_God_Dungeon',
      'Earth_God_Dungeon',
      'Fire_God_Dungeon',
      'Into_the_Mist',
      'Impending_Darkness',
    ]);
  });
}
