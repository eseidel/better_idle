import 'dart:convert';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  group('ActionState', () {
    group('toJson/fromJson', () {
      test('round-trips empty ActionState', () {
        final restored = ActionState.fromJson(ActionState.empty.toJson());
        expect(restored.masteryXp, 0);
      });

      test('round-trips ActionState with only masteryXp', () {
        final restored = ActionState.fromJson(
          ActionState(masteryXp: 500).toJson(),
        );
        expect(restored.masteryXp, 500);
      });

      // SkillWithMastery.encode writes mastery XP as a float64.
      test('round-trips fractional masteryXp through JSON text', () {
        final restored = ActionState.fromJson(
          jsonDecode(jsonEncode(ActionState(masteryXp: 12.75).toJson()))
              as Map<String, dynamic>,
        );
        expect(restored.masteryXp, 12.75);
      });

      test('round-trips a fractional mastery pool through JSON text', () {
        const skill = SkillState(
          xp: 0,
          masteryPoolXp: 3.25,
          otherRealmPoolXp: {Realm.abyssal: 0.5},
        );
        final restored = SkillState.fromJson(
          jsonDecode(jsonEncode(skill.toJson())) as Map<String, dynamic>,
        );
        expect(restored.masteryPoolXp, 3.25);
        expect(restored.masteryPoolXpIn(Realm.abyssal), 0.5);
      });

      // Skill.encode writes skill XP as a float64.
      test('round-trips fractional skill XP through JSON text', () {
        const skill = SkillState(xp: 83.4, masteryPoolXp: 0);
        final restored = SkillState.fromJson(
          jsonDecode(jsonEncode(skill.toJson())) as Map<String, dynamic>,
        );
        expect(restored.xp, 83.4);
        expect(restored.skillLevel, 2);
      });

      // Skill.encode writes abyssal XP as a float64 too.
      test('round-trips fractional abyssal XP through JSON text', () {
        final start = startXpForAbyssalLevel(2);
        final skill = SkillState(
          xp: 0,
          masteryPoolXp: 0,
          abyssalXp: start + 0.25,
          abyssalLevelCap: 60,
        );
        final restored = SkillState.fromJson(
          jsonDecode(jsonEncode(skill.toJson())) as Map<String, dynamic>,
          abyssalLevelCap: 60,
        );
        expect(restored.abyssalXp, start + 0.25);
        expect(restored.abyssalLevel, 2);
      });

      test('loads a whole-number abyssal XP save unchanged', () {
        final restored = SkillState.fromJson(const {
          'xp': 0,
          'masteryPoolXp': 0,
          'abyssalXp': 1500,
        });
        expect(restored.abyssalXp, 1500.0);
      });

      test('loads a whole-number skill XP save unchanged', () {
        final restored = SkillState.fromJson(const {
          'xp': 83,
          'masteryPoolXp': 0,
        });
        expect(restored.xp, 83.0);
      });

      test('ignores a saved combat entry', () {
        // Older saves kept a copy of the fight on the monster's ActionState.
        // The fight lives on CombatActivity, so the key is dropped on load.
        final restored = ActionState.fromJson(const {
          'masteryXp': 100,
          'cumulativeTicks': 0,
          'combat': {
            'monsterId': 'melvorD:Combat/melvorD:Cow',
            'monsterHp': 50,
            'playerAttackTicksRemaining': 24,
            'monsterAttackTicksRemaining': 30,
          },
        });
        expect(restored.masteryXp, 100);
        expect(restored.toJson().containsKey('combat'), isFalse);
      });
    });
  });

  group('CombatProgressState', () {
    test('start waits for the spawn with full attack timers', () {
      final cow = testRegistries.combatAction('Cow');
      final progress = CombatProgressState.start(
        cow,
        const Stats(
          minHit: 1,
          maxHit: 10,
          damageReduction: 0,
          attackSpeed: 2.4,
        ),
        spawnTicks: 30,
      );
      expect(progress.monsterHp, 0);
      expect(progress.playerAttackTicksRemaining, 24);
      expect(
        progress.monsterAttackTicksRemaining,
        attackIntervalTicks(cow.attackSpeed),
      );
      expect(progress.spawnTicksRemaining, 30);
      expect(progress.isSpawning, isTrue);
    });

    // #964: the fight's first attack floors a part-tick interval the same
    // way an attack reset does (Melvor's Timer.start).
    test('start floors a part-tick attack interval', () {
      final cow = testRegistries.combatAction('Cow');
      final progress = CombatProgressState.start(
        cow,
        const Stats(
          minHit: 1,
          maxHit: 10,
          damageReduction: 0,
          attackSpeed: 2.25,
        ),
        spawnTicks: 30,
      );
      expect(progress.playerAttackTicksRemaining, 22);
    });

    test('isSpawning returns false when spawnTicksRemaining is null', () {
      const progress = CombatProgressState(
        monsterHp: 50,
        playerAttackTicksRemaining: 24,
        monsterAttackTicksRemaining: 28,
      );
      expect(progress.isSpawning, isFalse);
    });

    test('withSummonAttackTicks sets and clears the familiar timer', () {
      const progress = CombatProgressState(
        monsterHp: 50,
        playerAttackTicksRemaining: 24,
        monsterAttackTicksRemaining: 28,
        paused: true,
        rolledAttackType: AttackType.magic,
      );
      final withFamiliar = progress.withSummonAttackTicks(12);
      expect(withFamiliar.summonAttackTicksRemaining, 12);
      expect(withFamiliar.monsterHp, 50);
      expect(withFamiliar.paused, isTrue);
      expect(withFamiliar.rolledAttackType, AttackType.magic);
      expect(
        withFamiliar.withSummonAttackTicks(null).summonAttackTicksRemaining,
        isNull,
      );
    });
  });

  group('GlobalState.combatProgress', () {
    test("is the active combat activity's progress", () {
      const progress = CombatProgressState(
        monsterHp: 50,
        playerAttackTicksRemaining: 24,
        monsterAttackTicksRemaining: 30,
      );
      final state = GlobalState.test(
        testRegistries,
        activeActivity: const CombatActivity(
          context: MonsterCombatContext(monsterId: MelvorId('melvorD:Cow')),
          progress: progress,
          progressTicks: 0,
          totalTicks: 24,
        ),
      );
      expect(state.combatProgress, same(progress));
    });

    test('is null outside combat', () {
      expect(GlobalState.test(testRegistries).combatProgress, isNull);
    });
  });
}
