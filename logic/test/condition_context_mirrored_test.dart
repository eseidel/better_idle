import 'package:logic/logic.dart';
import 'package:logic/src/types/conditional_modifier.dart';
import 'package:test/test.dart';

/// Applicator conditions name characters relative to the holder
/// (`Character.checkEffectApplicatorCondition` and
/// `CharacterBooleanCondition.isMetForCharacter`, conditionalModifiers.js):
/// on a monster's passive, `Player` means the monster.
void main() {
  const context = ConditionContext(
    playerAttackType: CombatType.melee,
    enemyAttackType: CombatType.magic,
    playerHpPercent: 90,
    enemyHpPercent: 20,
    activeEffectGroups: {'player:melvorD:PoisonDOT', 'enemy:melvorD:BurnDOT'},
    isFightingSlayerTask: true,
  );

  test('swaps attack types', () {
    // ElementalistI: "if this character is using magic".
    const usesMagic = CombatTypeCondition(
      character: ConditionCharacter.player,
      thisAttackType: CombatType.magic,
    );
    expect(context.evaluate(usesMagic), isFalse);
    expect(context.mirrored.evaluate(usesMagic), isTrue);
  });

  test('swaps hitpoints', () {
    const below50 = HitpointsCondition(
      character: ConditionCharacter.player,
      operator: ComparisonOperator.lessThan,
      value: 50,
    );
    expect(context.evaluate(below50), isFalse);
    expect(context.mirrored.evaluate(below50), isTrue);
  });

  test('swaps effect groups', () {
    // Jungle Labyrinth: the enemy applies Deadly Poison if its target is
    // poisoned.
    const targetPoisoned = CombatEffectGroupCondition(
      character: ConditionCharacter.enemy,
      groupId: MelvorId('melvorD:PoisonDOT'),
    );
    expect(context.evaluate(targetPoisoned), isFalse);
    expect(context.mirrored.evaluate(targetPoisoned), isTrue);
    expect(context.mirrored.activeEffectGroups, {
      'enemy:melvorD:PoisonDOT',
      'player:melvorD:BurnDOT',
    });
  });

  test('drops state only the player has', () {
    expect(
      context.mirrored.evaluate(const FightingSlayerTaskCondition()),
      isFalse,
    );
  });
}
