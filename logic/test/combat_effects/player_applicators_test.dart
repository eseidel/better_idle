import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/combat_effects/combat_round.dart';
import 'package:logic/src/combat_effects/merged_applicator.dart';
import 'package:logic/src/data/combat_effects/combat_effect.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

/// A Random that wins every roll and hits every attack.
class _Lucky implements Random {
  @override
  double nextDouble() => 0;

  @override
  int nextInt(int max) => 0;

  @override
  bool nextBool() => false;
}

const _poison = MelvorId('melvorD:Poison');

Item _item(String id) => testItems.byId(MelvorId(id));

GlobalState _wearing(Map<EquipmentSlot, Item> gear) => GlobalState.test(
  testRegistries,
  equipment: Equipment(
    foodSlots: const [null, null, null],
    selectedFoodSlot: 0,
    gearSlots: gear,
  ),
);

EffectApplicator _applicator(
  String effectId, {
  num chance = 100,
  ApplicatorTrigger trigger = ApplicatorTrigger.hitWithAttack,
}) => EffectApplicator(
  selection: SingleEffect(MelvorId(effectId)),
  chance: chance,
  appliesWhen: trigger,
);

void main() {
  setUpAll(loadTestRegistries);

  test('items load the effects they apply', () {
    final ring = _item('melvorF:Poison_Virulence_Ring');
    final applicator = ring.combatEffects.single;
    expect((applicator.selection as SingleEffect).effectId, _poison);
    expect(applicator.chance, 20);
    expect(applicator.appliesWhen, ApplicatorTrigger.hitWithAttack);
  });

  test("the Fighter Amulet's stun needs a melee hit above 30% max HP", () {
    final amulet = _item('melvorF:Fighter_Amulet');
    final condition = amulet.combatEffects.single.condition!;
    final every = condition as AllApplicatorConditions;
    expect(every.conditions.first, isA<ModifierApplicatorCondition>());
    final damage = every.conditions.last as HitDamageCondition;
    expect(damage.damage, HitDamage.taken);
  });

  // Character.mergeEffectApplicator: matching applicators add chances.
  group('MergedApplicator.mergeAll', () {
    test('adds the chances of matching applicators', () {
      final merged = MergedApplicator.mergeAll([
        _applicator('melvorD:Poison', chance: 20),
        _applicator('melvorD:Poison', chance: 15),
      ]);
      expect(merged.single.chances.map((c) => c.chance), [20, 15]);
    });

    test('keeps different effects and triggers apart', () {
      final merged = MergedApplicator.mergeAll([
        _applicator('melvorD:Poison'),
        _applicator('melvorD:Burn'),
        _applicator(
          'melvorD:Poison',
          trigger: ApplicatorTrigger.hitByFirstAttack,
        ),
      ]);
      expect(merged, hasLength(3));
    });

    test('merges more sources into an existing list', () {
      final gear = MergedApplicator.mergeAll([
        _applicator('melvorD:Burn', chance: 10),
      ]);
      final merged = MergedApplicator.mergeAll([
        _applicator('melvorD:Burn', chance: 10),
      ], into: gear);
      expect(merged.single.chances, hasLength(2));
      expect(gear.single.chances, hasLength(1));
    });
  });

  group('player applicators', () {
    test('come from equipped gear and are reused with it', () {
      final state = _wearing({
        EquipmentSlot.ring: _item('melvorF:Poison_Virulence_Ring'),
      });
      final applicators = CombatRound.playerApplicatorsOf(state);
      expect(applicators.single.chances.single.chance, 20);
      expect(
        CombatRound.playerApplicatorsOf(state.copyWith()),
        same(applicators),
      );
      expect(CombatRound.playerApplicatorsOf(_wearing(const {})), isEmpty);
    });

    test("a ring's poison lands on the monster when the player hits", () {
      final monster = testRegistries.combatAction('Moss Giant');
      final state = _wearing({
        EquipmentSlot.ring: _item('melvorF:Poison_Virulence_Ring'),
      }).startAction(monster, random: Random(0));
      final builder = StateUpdateBuilder(state);
      final spawn = builder.state.combatState!.spawnTicksRemaining!;
      consumeTicks(builder, spawn, random: _Lucky());
      final attack = builder.state.combatState!.playerAttackTicksRemaining;
      consumeTicks(builder, attack, random: _Lucky());
      expect(builder.state.combatState!.effects.monster[_poison], isNotNull);
    });

    test('nothing lands without the ring', () {
      final monster = testRegistries.combatAction('Moss Giant');
      final state = _wearing(const {}).startAction(monster, random: Random(0));
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 60, random: _Lucky());
      expect(builder.state.combatState!.effects.monster[_poison], isNull);
    });
  });
}
