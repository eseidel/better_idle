// The quick run of the whole-game invariant harness
// (test/invariants/invariant_harness.dart): every skill action and a set of
// combat, slayer, dungeon, agility, farming and Township cases, on a fresh,
// a mid-game and a late-game save with every expansion, for ten minutes of
// game time each, and one of every shop purchase each save can buy.
// invariants_slow_test.dart runs the cases for eight hours.
import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'invariants/invariant_harness.dart';

Future<void> main() async {
  final registries = await loadAllExpansionRegistries();

  group('stateViolations', () {
    final before = fixtureSave(registries, Fixture.midGame);
    test('none for an untouched save', () {
      expect(stateViolations(before, before), isEmpty);
    });

    test('a negative currency', () {
      final after = before.copyWith(currencies: {Currency.gp: -5});
      expect(stateViolations(before, after), contains('gp is -5'));
    });

    test('XP that fell', () {
      final after = before.copyWith(
        skillStates: {
          ...before.skillStates,
          Skill.woodcutting: const SkillState(xp: 10, masteryPoolXp: 0),
        },
      );
      expect(
        stateViolations(before, after),
        contains(startsWith('Skill.woodcutting XP fell')),
      );
    });

    test('NaN mastery pool XP', () {
      final after = before.copyWith(
        skillStates: {
          ...before.skillStates,
          Skill.woodcutting: SkillState(
            xp: before.skillState(Skill.woodcutting).xp,
            masteryPoolXp: double.nan,
          ),
        },
      );
      expect(
        stateViolations(before, after),
        containsAll([
          'Skill.woodcutting Realm.melvor pool XP NaN',
          r'$.skillStates.Woodcutting.masteryPoolXp is NaN',
        ]),
      );
    });

    test('a negative number anywhere in the save', () {
      final after = before.copyWith(
        itemCharges: {const MelvorId('melvorD:Thieving_Gloves'): -1},
      );
      expect(
        stateViolations(before, after),
        contains(r'$.itemCharges.melvorD:Thieving_Gloves is -1'),
      );
    });
  });

  definePurchaseTests(registries);
  defineInvariantTests(registries, duration: const Duration(minutes: 10));
}
