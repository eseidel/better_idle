import 'package:logic/logic.dart';
import 'package:test/test.dart';

void main() {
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

  group('CombatActionState', () {
    group('fromActivity', () {
      test('reads a single-monster fight', () {
        const activity = CombatActivity(
          context: MonsterCombatContext(monsterId: MelvorId('melvorD:Cow')),
          progress: CombatProgressState(
            monsterHp: 50,
            playerAttackTicksRemaining: 24,
            monsterAttackTicksRemaining: 30,
            spawnTicksRemaining: 7,
          ),
          progressTicks: 0,
          totalTicks: 24,
        );

        final combat = CombatActionState.fromActivity(activity);

        expect(
          combat.monsterId,
          ActionId(Skill.combat.id, const MelvorId('melvorD:Cow')),
        );
        expect(combat.monsterHp, 50);
        expect(combat.playerAttackTicksRemaining, 24);
        expect(combat.monsterAttackTicksRemaining, 30);
        expect(combat.spawnTicksRemaining, 7);
        expect(combat.isInDungeon, isFalse);
        expect(combat.dungeonMonsterIndex, isNull);
      });

      test('reads the dungeon and monster index from the context', () {
        const activity = CombatActivity(
          context: SequenceCombatContext(
            sequenceType: SequenceType.dungeon,
            sequenceId: MelvorId('melvorD:Chicken_Coop'),
            currentMonsterIndex: 1,
            monsterIds: [MelvorId('melvorD:Chicken'), MelvorId('melvorD:Cow')],
          ),
          progress: CombatProgressState(
            monsterHp: 10,
            playerAttackTicksRemaining: 5,
            monsterAttackTicksRemaining: 6,
          ),
          progressTicks: 0,
          totalTicks: 24,
        );

        final combat = CombatActionState.fromActivity(activity);

        expect(combat.monsterId.localId, const MelvorId('melvorD:Cow'));
        expect(combat.dungeonId, const MelvorId('melvorD:Chicken_Coop'));
        expect(combat.dungeonMonsterIndex, 1);
        expect(combat.isSpawning, isFalse);
      });
    });

    test('isSpawning returns true when spawnTicksRemaining is set', () {
      final state = CombatActionState(
        monsterId: ActionId.test(Skill.combat, 'Cow'),
        monsterHp: 0,
        playerAttackTicksRemaining: 24,
        monsterAttackTicksRemaining: 28,
        spawnTicksRemaining: 30,
      );
      expect(state.isSpawning, isTrue);
    });

    test('isSpawning returns false when spawnTicksRemaining is null', () {
      final state = CombatActionState(
        monsterId: ActionId.test(Skill.combat, 'Cow'),
        monsterHp: 50,
        playerAttackTicksRemaining: 24,
        monsterAttackTicksRemaining: 28,
      );
      expect(state.isSpawning, isFalse);
    });
  });
}
