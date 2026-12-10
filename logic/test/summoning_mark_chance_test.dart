import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

// Melvor summoning.js getChanceForMark: an equipped familiar multiplies the
// chance of finding its own mark by 2.5 in a skill with mastery and by 2 in
// one without. The interval is the skill's masteryModifiedInterval.
void main() {
  late SummoningAction ent;
  late SkillAction normalTree;

  setUpAll(() async {
    await loadTestRegistries();
    ent = testRegistries.summoning.byId(const MelvorId('melvorF:Ent'))!;
    normalTree = testRegistries.woodcutting.actions.first;
  });

  group('familiarMarkChanceModifier', () {
    test('is 1 when the familiar is not equipped', () {
      expect(
        familiarMarkChanceModifier(
          familiarEquipped: false,
          skillHasMastery: true,
        ),
        1,
      );
    });

    test('is 2.5 in a skill with mastery', () {
      expect(
        familiarMarkChanceModifier(
          familiarEquipped: true,
          skillHasMastery: true,
        ),
        2.5,
      );
    });

    test('is 2 in a skill without mastery', () {
      expect(
        familiarMarkChanceModifier(
          familiarEquipped: true,
          skillHasMastery: false,
        ),
        2,
      );
    });
  });

  group('equipped familiar while woodcutting', () {
    // Ent is tier 1, so its base chance on a 3s tree is 3 / 800 = 0.375%.
    // Equipped it is 0.9375%. A roll of 0.5% lands between the two.
    final roll = FixedRandom(0.005);

    int entMarksAfterOneChop({required bool equipped}) {
      var equipment = const Equipment.empty();
      if (equipped) {
        (equipment, _) = equipment.equipSummonTablet(
          testItems.byId(ent.productId),
          EquipmentSlot.summon1,
          10,
        );
      }
      final state = GlobalState.test(testRegistries, equipment: equipment);
      final builder = StateUpdateBuilder(state);
      completeAction(builder, normalTree, random: roll);
      return builder.build().summoning.marksFor(ent.productId);
    }

    test('the base chance misses the roll', () {
      expect(normalTree.masteryActionTime, 3);
      expect(entMarksAfterOneChop(equipped: false), 0);
    });

    test('the equipped familiar finds its mark', () {
      expect(entMarksAfterOneChop(equipped: true), 1);
    });
  });
}
