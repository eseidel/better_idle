import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  Prayer prayer(String id) => testRegistries.prayers.byId(MelvorId(id));

  group('prayer data', () {
    test('loads the 31 base-game prayers, ordered by level', () {
      final prayers = testRegistries.prayers.all;
      expect(prayers, hasLength(31));
      expect(prayers.first.id, const MelvorId('melvorF:Thick_Skin'));
      expect(prayers.last.id, const MelvorId('melvorF:Battleheart'));
      final levels = prayers.map((p) => p.level).toList();
      expect(levels, orderedEquals([...levels]..sort()));
      expect(prayers.every((p) => p.book == PrayerBook.standard), isTrue);
    });

    test('parses costs and modifiers', () {
      final piety = prayer('melvorF:Piety');
      expect(piety.name, 'Piety');
      expect(piety.level, 83);
      expect(piety.pointsPerPlayer, 7);
      expect(piety.pointsPerEnemy, 0);
      expect(piety.baseMaxCost, 7);
      expect(piety.grantsXp, isTrue);
      expect(piety.modifiers.byName('meleeMaxHit')!.entries.single.value, 25);

      final protectMelee = prayer('melvorF:Protect_from_Melee');
      expect(protectMelee.pointsPerEnemy, 10);
      expect(protectMelee.grantsXp, isFalse);
      expect(
        protectMelee.modifiers.byName('meleeProtection')!.entries.single.value,
        80,
      );

      final rapidHeal = prayer('melvorF:Rapid_Heal');
      expect(rapidHeal.pointsPerRegen, 4);
      expect(rapidHeal.baseMaxCost, 4);
    });

    test('Battleheart carries enemy modifiers', () {
      final battleheart = prayer('melvorF:Battleheart');
      expect(battleheart.enemyModifiers.byName('flatResistance'), isNotNull);
    });

    test('Protect Item is identified', () {
      expect(prayer('melvorF:Protect_Item').isProtectItem, isTrue);
      expect(prayer('melvorF:Piety').isProtectItem, isFalse);
    });

    test('parses unholy and abyssal books', () {
      final unholy = Prayer.fromJson(const {
        'id': 'Maim',
        'name': 'Maim',
        'level': 40,
        'isUnholy': true,
      }, namespace: 'melvorAoD');
      expect(unholy.book, PrayerBook.unholy);
      expect(unholy.id, const MelvorId('melvorAoD:Maim'));

      final abyssal = Prayer.fromJson(const {
        'id': 'Savagery',
        'name': 'Savagery',
        'level': 99,
        'abyssalLevel': 1,
        'isAbyssal': true,
      }, namespace: 'melvorItA');
      expect(abyssal.book, PrayerBook.abyssal);
      expect(abyssal.abyssalLevel, 1);

      final registry = PrayerRegistry([abyssal, unholy]);
      expect(registry.all.first, unholy);
      expect(registry.inBook(PrayerBook.abyssal), [abyssal]);
      expect(registry.maybeById(const MelvorId('x:y')), isNull);
      expect(() => registry.byId(const MelvorId('x:y')), throwsStateError);
    });
  });

  group('bone data', () {
    test('bones carry their prayer points', () {
      final bones = testRegistries.items.byId(const MelvorId('melvorD:Bones'));
      expect(bones.isBone, isTrue);
      expect(bones.prayerPoints, 1);
      final dragon = testRegistries.items.byId(
        const MelvorId('melvorD:Dragon_Bones'),
      );
      expect(dragon.prayerPoints, 5);
    });

    test('other items are not bones', () {
      final logs = testRegistries.items.byId(
        const MelvorId('melvorD:Normal_Logs'),
      );
      expect(logs.isBone, isFalse);
      expect(logs.prayerPoints, isNull);
    });
  });
}
