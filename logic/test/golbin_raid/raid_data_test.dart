import 'package:logic/logic.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

void main() {
  late GolbinRaidRegistry raid;

  setUpAll(() async {
    await loadTestRegistries();
    raid = testRegistries.golbinRaid;
  });

  Item item(String id) => testItems.byId(MelvorId(id));

  List<MelvorId> pool(RaidItemCategory category, int bracket) => raid
      .offerPool(category, bracket: bracket, ownedCrateItems: const {})
      .map((i) => i.id)
      .toList();

  group('starting kit', () {
    test('is melvorDemo golbinRaid data', () {
      expect(raid.startingWeapons.map((i) => i.id), [
        const MelvorId('melvorD:Bronze_Scimitar'),
        const MelvorId('melvorD:Adamant_Scimitar'),
      ]);
      expect(raid.startingFood?.id, const MelvorId('melvorD:Shrimp'));
      expect(
        raid.startingAmmo?.item.id,
        const MelvorId('melvorD:Bronze_Arrows'),
      );
      expect(raid.startingAmmo?.count, 200);
      expect(raid.startingAmmo?.item.ammoType, 'Arrows');
      expect(raid.startingRunes, hasLength(5));
      expect(raid.startingRunes.every((s) => s.count == 500), isTrue);
    });

    test('the raid player always auto-eats', () {
      final mods = {
        for (final m in raid.playerModifiers.modifiers) m.name: m.totalValue,
      };
      expect(mods, {
        'autoEatThreshold': 30,
        'autoEatEfficiency': 80,
        'autoEatHPLimit': 60,
      });
    });
  });

  group('crate and passives', () {
    test('38 crate items, 20 golbin passives', () {
      expect(raid.crateItems, hasLength(38));
      expect(raid.crateItems.every((c) => c.item.golbinRaidExclusive), isTrue);
      expect(raid.golbinPassiveIds, hasLength(20));
    });
  });

  group('random modifiers', () {
    RaidModifierChoice choice(String name, {required bool harmful}) => raid
        .modifierChoices
        .firstWhere((c) => c.name == name && c.isHarmful == harmful);

    test('resolve every alias key', () {
      // melvorDemo lists 58 keys; all name known modifiers.
      expect(raid.modifierChoices, hasLength(58));
    });

    test('negative aliases flip the sign', () {
      // decreasedMeleeEvasion is meleeEvasion -1: bad for its holder.
      expect(choice('meleeEvasion', harmful: true).baseValue, -1);
      expect(choice('meleeEvasion', harmful: false).baseValue, 1);
    });

    test('inverted modifiers are harmful when positive', () {
      // flatAttackInterval is inverted: +50ms is slower.
      expect(choice('flatAttackInterval', harmful: true).baseValue, 50);
      expect(choice('flatAttackInterval', harmful: false).baseValue, -50);
      expect(choice('damageTaken', harmful: true).baseValue, 1);
    });
  });

  group('item pools', () {
    test('sort equipment by its highest level requirement', () {
      expect(raidItemBracket(item('melvorD:Bronze_Scimitar')), 0);
      expect(raidItemBracket(item('melvorF:Ancient_Claw')), 1); // level 70
      expect(raidItemBracket(item('melvorF:Aeris_Godsword')), 2); // level 85
    });

    test('a bracket offers every bracket up to it', () {
      final low = pool(RaidItemCategory.weapons, 0);
      final high = pool(RaidItemCategory.weapons, 2);
      expect(low, contains(const MelvorId('melvorD:Bronze_Scimitar')));
      expect(low, isNot(contains(const MelvorId('melvorF:Ancient_Claw'))));
      expect(high, containsAll(low));
      expect(high, contains(const MelvorId('melvorF:Aeris_Godsword')));
    });

    test('categories', () {
      expect(
        pool(RaidItemCategory.ammo, 0),
        contains(const MelvorId('melvorD:Bronze_Arrows')),
      );
      expect(
        pool(RaidItemCategory.armour, 0),
        contains(const MelvorId('melvorD:Bronze_Helmet')),
      );
      expect(
        pool(RaidItemCategory.runes, 0),
        contains(const MelvorId('melvorD:Air_Rune')),
      );
      expect(
        pool(RaidItemCategory.food, 0),
        contains(const MelvorId('melvorD:Shrimp')),
      );
    });

    test('banned items are never offered', () {
      expect(
        pool(RaidItemCategory.runes, 2),
        isNot(contains(const MelvorId('melvorF:Mud_Rune'))),
      );
      expect(
        pool(RaidItemCategory.armour, 2),
        isNot(contains(const MelvorId('melvorF:Thieving_Gloves'))),
      );
    });

    test('banned passives stay armour but leave the passive pool', () {
      const mirror = MelvorId('melvorF:Mirror_Shield');
      expect(pool(RaidItemCategory.armour, 2), contains(mirror));
      expect(pool(RaidItemCategory.passives, 0), isNot(contains(mirror)));
    });

    test('crate items join only once owned', () {
      const ring = MelvorId('melvorD:Poison_Ring');
      expect(pool(RaidItemCategory.armour, 0), isNot(contains(ring)));
      final owned = raid.offerPool(
        RaidItemCategory.armour,
        bracket: 0,
        ownedCrateItems: {ring},
      );
      expect(owned.map((i) => i.id), contains(ring));
    });
  });

  test('empty registry offers nothing', () {
    const empty = GolbinRaidRegistry.empty();
    expect(
      empty.offerPool(
        RaidItemCategory.weapons,
        bracket: 2,
        ownedCrateItems: const {},
      ),
      isEmpty,
    );
  });
}
