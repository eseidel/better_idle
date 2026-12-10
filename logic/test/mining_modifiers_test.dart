import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// A Random whose nextDouble always returns [_value].
class _FixedRandom implements Random {
  _FixedRandom(this._value);

  final double _value;

  @override
  double nextDouble() => _value;

  @override
  int nextInt(int max) => 0;

  @override
  bool nextBool() => false;
}

void main() {
  late MiningAction copper;
  late AgilityObstacle obstacle;

  setUpAll(() async {
    await loadTestRegistries();
    copper = testRegistries.miningAction('Copper');
    // An agility obstacle that raises node HP and can spare the node damage.
    obstacle = testRegistries.agility.obstacles.firstWhere(
      (o) =>
          o.modifiers.modifiers.any(
            (m) => m.name == 'noMiningNodeDamageChance',
          ) &&
          o.modifiers.modifiers.any((m) => m.name == 'flatMiningNodeHP'),
    );
  });

  const maxAgility = SkillState(xp: 1000000000, masteryPoolXp: 0);

  GlobalState stateWith({int masteryLevel = 1, bool obstacleBuilt = false}) {
    var state = GlobalState.test(
      testRegistries,
      skillStates: const {Skill.agility: maxAgility},
      currencies: {Currency.gp: obstacle.currencyCosts.gpCost * 2},
      inventory: Inventory.fromItems(testItems, [
        for (final entry in obstacle.recipe.inputs.entries)
          ItemStack(testItems.byId(entry.key), count: entry.value * 2),
      ]),
      actionStates: {
        copper.id: ActionState(masteryXp: startXpForLevel(masteryLevel)),
      },
    );
    if (obstacleBuilt) {
      state = state.buildAgilityObstacle(obstacle.category, obstacle.id);
    }
    return state;
  }

  // Melvor (rockTicking.js): getRockMaxHP = max(1, 5 + flatMiningNodeHP), and
  // the mastery bonus contributes +1 flatMiningNodeHP per mastery level.
  group('flatMiningNodeHP', () {
    test('a rock has 5 HP plus one per mastery level', () {
      expect(stateWith().miningRockMaxHp(copper), 6);
      expect(stateWith(masteryLevel: 50).miningRockMaxHp(copper), 55);
    });

    test('modifier sources add to the rock HP', () {
      final bonus = obstacle.modifiers.modifiers
          .firstWhere((m) => m.name == 'flatMiningNodeHP')
          .entries
          .single
          .value
          .toInt();
      expect(stateWith(obstacleBuilt: true).miningRockMaxHp(copper), 6 + bonus);
    });

    test('current HP is the max minus the HP lost', () {
      final state = stateWith().copyWith(
        miningState: MiningPersistentState(
          rockStates: {copper.id.localId: const MiningState(totalHpLost: 4)},
        ),
      );
      expect(state.miningRockCurrentHp(copper), 2);
    });
  });

  group('noMiningNodeDamageChance', () {
    int hpLostAfterOneSwing(GlobalState state, Random random) {
      final started = state.startAction(copper, random: random);
      final builder = StateUpdateBuilder(started);
      consumeTicks(builder, 30, random: random);
      return builder
          .build()
          .miningState
          .rockState(copper.id.localId)
          .totalHpLost;
    }

    test('without the modifier every swing damages the node', () {
      expect(hpLostAfterOneSwing(stateWith(), _FixedRandom(0)), 1);
    });

    test('a successful roll spares the node', () {
      final state = stateWith(obstacleBuilt: true);
      expect(hpLostAfterOneSwing(state, _FixedRandom(0)), 0);
    });

    test('a failed roll still damages the node', () {
      final state = stateWith(obstacleBuilt: true);
      expect(hpLostAfterOneSwing(state, _FixedRandom(0.99)), 1);
    });
  });
}
