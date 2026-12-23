import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  group('attack style', () {
    test('follows the equipped weapon and always picks one', () {
      final unarmed = GlobalState.test(testRegistries);
      expect(unarmed.combatType, CombatType.melee);
      expect(unarmed.attackStyle, AttackStyle.stab);

      final withBow = unarmed.copyWith(
        equipment: armedFor(AttackStyle.accurate),
      );
      expect(withBow.combatType, CombatType.ranged);
      expect(withBow.attackStyle, AttackStyle.accurate);

      final withStaff = unarmed.copyWith(
        equipment: armedFor(AttackStyle.standard),
      );
      expect(withStaff.attackStyle, AttackStyle.standard);
    });

    test('remembers the pick for each combat type', () {
      final state = GlobalState.test(
        testRegistries,
      ).setAttackStyle(AttackStyle.block).setAttackStyle(AttackStyle.rapid);
      // Still unarmed, so melee and the melee pick.
      expect(state.attackStyle, AttackStyle.block);
      final withBow = state.copyWith(equipment: armedFor(AttackStyle.rapid));
      expect(withBow.attackStyle, AttackStyle.rapid);
      expect(
        withBow.copyWith(equipment: const Equipment.empty()).attackStyle,
        AttackStyle.block,
      );
    });

    test('the picks survive a save and load', () {
      final state = GlobalState.test(testRegistries)
          .setAttackStyle(AttackStyle.slash)
          .setAttackStyle(AttackStyle.longRange)
          .setAttackStyle(AttackStyle.defensive);
      final loaded = GlobalState.fromJson(testRegistries, state.toJson());
      expect(loaded.selectedAttackStyles, state.selectedAttackStyles);
    });
  });
}
