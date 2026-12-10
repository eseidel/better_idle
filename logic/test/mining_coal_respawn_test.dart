import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/modifier_rewards.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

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
  late MiningAction essence;

  setUpAll(() async {
    await loadTestRegistries();
    copper = testRegistries.miningAction('Copper');
    essence = testRegistries.miningAction('Rune Essence');
  });

  const coal = MelvorId('melvorD:Coal_Ore');

  // Melvor (rockTicking.js, Mining.actionRewards): bonusCoalMining adds that
  // much coal to every swing on an ore rock, not on essence.
  group('bonusCoalMining', () {
    int coalAfterSwing(MiningAction action, Map<String, num> modifiers) {
      final builder = StateUpdateBuilder(GlobalState.test(testRegistries));
      rollAndCollectDrops(
        builder,
        action,
        StubModifierProvider(modifiers),
        _FixedRandom(0.5),
        const NoSelectedRecipe(),
      );
      return builder.state.inventory.countById(coal);
    }

    test('gives coal alongside each ore', () {
      expect(coalAfterSwing(copper, {}), 0);
      expect(coalAfterSwing(copper, {'bonusCoalMining': 3}), 3);
    });

    test('essence gives no coal', () {
      expect(coalAfterSwing(essence, {'bonusCoalMining': 3}), 0);
    });
  });

  // Melvor (Mining.startRespawningRock): the respawn takes
  // base * (1 + miningNodeRespawnInterval / 100), at least 250ms.
  group('miningNodeRespawnInterval', () {
    test('scales the respawn time', () {
      final base = copper.respawnTicks;
      expect(copper.respawnTicksWith(intervalPercent: 0), base);
      expect(copper.respawnTicksWith(intervalPercent: -50), base ~/ 2);
      expect(copper.respawnTicksWith(intervalPercent: 100), base * 2);
    });

    test('never drops below 250ms', () {
      expect(copper.respawnTicksWith(intervalPercent: -100), 3);
    });

    int respawnAfterDepleting(int intervalPercent) {
      final builder = StateUpdateBuilder(GlobalState.test(testRegistries))
        ..depleteResourceNode(
          copper.id,
          copper,
          5,
          respawnIntervalPercent: intervalPercent,
        );
      return builder.state.miningState
          .rockState(copper.id.localId)
          .respawnTicksRemaining!;
    }

    test('a depleted rock respawns on the modified interval', () {
      expect(respawnAfterDepleting(0), copper.respawnTicks);
      expect(respawnAfterDepleting(-50), copper.respawnTicks ~/ 2);
    });

    test('a swing that depletes a rock applies the equipped modifier', () {
      const item = Item(
        id: MelvorId('test:respawn_ring'),
        name: 'Respawn ring',
        itemType: 'Equipment',
        sellsFor: 1,
        validSlots: [EquipmentSlot.ring],
        modifiers: ModifierDataSet([
          ModifierData(
            name: 'miningNodeRespawnInterval',
            entries: [ModifierEntry(value: -50, scope: ModifierScope())],
          ),
        ]),
      );
      final equipment = const Equipment.empty()
          .equipGear(item, EquipmentSlot.ring)
          .$1;
      final state = GlobalState.test(
        testRegistries,
        equipment: equipment,
        // One swing from empty: the rock has taken more than its HP.
        miningState: MiningPersistentState(
          rockStates: {copper.id.localId: const MiningState(totalHpLost: 99)},
        ),
      );
      final random = _FixedRandom(0.99);
      final builder = StateUpdateBuilder(
        state.startAction(copper, random: random),
      );
      consumeTicks(builder, 30, random: random);
      final remaining = builder.state.miningState
          .rockState(copper.id.localId)
          .respawnTicksRemaining!;
      expect(remaining, lessThanOrEqualTo(copper.respawnTicks ~/ 2));
    });
  });

  // Melvor (CombatManager.onDungeonCompletion): a 1% roll for that much coal.
  group('bonusCoalOnDungeonCompletion', () {
    int coalAfter(Map<String, num> modifiers, double roll) {
      final builder = StateUpdateBuilder(GlobalState.test(testRegistries));
      rollDungeonCoal(
        builder,
        StubModifierProvider(modifiers),
        _FixedRandom(roll),
      );
      return builder.state.inventory.countById(coal);
    }

    test('gives the coal on the 1% roll', () {
      expect(coalAfter({'bonusCoalOnDungeonCompletion': 50}, 0.005), 50);
    });

    test('gives nothing on a missed roll or without the modifier', () {
      expect(coalAfter({'bonusCoalOnDungeonCompletion': 50}, 0.5), 0);
      expect(coalAfter({}, 0), 0);
    });
  });
}
