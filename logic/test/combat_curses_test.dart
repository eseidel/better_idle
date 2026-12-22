import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// A Random that rolls mid-range: no 1-in-N chance (pets, rune
/// preservation) ever comes up, so every cast pays its runes. Always-zero
/// rolls found Salem (+5% rune preservation) on the first attack.
class _Even implements Random {
  @override
  double nextDouble() => 0.5;

  @override
  int nextInt(int max) => 0;

  @override
  bool nextBool() => false;
}

const _blinding = MelvorId('melvorF:BlindingI');
const _confusion = MelvorId('melvorF:Confusion');

MelvorId _rune(String name) => MelvorId('melvorD:${name}_Rune');

/// Player.castCurseSpell: the curse is cast as each attack starts, paid
/// for only when the monster lacks its effect; without its runes it is
/// deselected and attacks carry on.
void main() {
  setUpAll(loadTestRegistries);

  /// A mage fighting a Moss Giant with Blinding I selected, holding
  /// [body] Body runes and plenty of the rest.
  StateUpdateBuilder fight({int body = 100, MelvorId curse = _blinding}) {
    final state = GlobalState.test(
      testRegistries,
      attackStyle: AttackStyle.standard,
      equipment: armedFor(AttackStyle.standard),
      skillStates: {
        Skill.magic: SkillState(xp: startXpForLevel(99), masteryPoolXp: 0),
      },
      inventory: Inventory.fromItems(testItems, [
        ItemStack(testItems.byId(_rune('Air')), count: 100),
        ItemStack(testItems.byId(_rune('Mind')), count: 100),
        if (body > 0) ItemStack(testItems.byId(_rune('Body')), count: body),
        ItemStack(testItems.byId(_rune('Chaos')), count: 100),
      ]),
    ).toggleCurse(testRegistries.spells.curse(curse)!);
    final monster = testRegistries.combatAction('Moss Giant');
    final builder = StateUpdateBuilder(
      state.startAction(monster, random: Random(0)),
    );
    consumeTicks(
      builder,
      builder.state.combatProgress!.spawnTicksRemaining!,
      random: _Even(),
    );
    return builder;
  }

  void attack(StateUpdateBuilder builder) => consumeTicks(
    builder,
    builder.state.combatProgress!.playerAttackTicksRemaining,
    random: _Even(),
  );

  int count(StateUpdateBuilder builder, String rune) =>
      builder.state.inventory.countById(_rune(rune));

  test('curses the monster and pays its runes once', () {
    final builder = fight();
    attack(builder);
    expect(builder.state.combatProgress!.effects.monster[_blinding], isNotNull);
    // Blinding I: 2 Mind and 1 Body; Wind Strike: 2 Air and 1 Mind.
    expect(count(builder, 'Body'), 99);
    expect(count(builder, 'Mind'), 97);

    // Still cursed: the next attack pays only for Wind Strike.
    attack(builder);
    expect(count(builder, 'Body'), 99);
    expect(count(builder, 'Mind'), 96);
  });

  test('without its runes the curse is dropped and attacks go on', () {
    final builder = fight(body: 0);
    attack(builder);
    expect(builder.state.combatProgress!.effects.monster[_blinding], isNull);
    expect(builder.state.spellSelection.curseId, isNull);
    expect(builder.state.combatProgress, isNotNull);
    // Only Wind Strike was paid for.
    expect(count(builder, 'Mind'), 99);
    expect(count(builder, 'Air'), 98);
  });

  // Character.attack (character.js): a landed attack costs its attacker
  // min(10000, floor(hp * currentHPDamageTakenOnAttack / 100)) hit points,
  // reduced by its resistance. Confusion gives the cursed monster 2%.
  test('Confusion costs the cursed monster 2% of its hit points per hit', () {
    final builder = fight(curse: _confusion);
    attack(builder);
    final combat = builder.state.combatProgress!;
    expect(combat.effects.monster[_confusion], isNotNull);
    expect(
      combat.monsterAttackTicksRemaining,
      lessThan(combat.playerAttackTicksRemaining),
    );
    final hpBefore = combat.monsterHp;
    final playerHpBefore = builder.state.playerHp;
    consumeTicks(builder, combat.monsterAttackTicksRemaining, random: _Even());
    // The monster's hit landed on the player.
    expect(builder.state.playerHp, lessThan(playerHpBefore));
    expect(
      builder.state.combatProgress!.monsterHp,
      hpBefore - hpBefore * 2 ~/ 100,
    );
  });
}
