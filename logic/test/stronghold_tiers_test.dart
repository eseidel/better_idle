import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// Always rolls [value] for nextDouble and 0 for nextInt.
class _FixedRandom implements Random {
  _FixedRandom(this.value);

  final double value;

  @override
  double nextDouble() => value;

  @override
  int nextInt(int max) => 0;

  @override
  bool nextBool() => false;
}

void main() {
  late Stronghold undead;
  late List<Item> augmentedItems;
  late List<Item> superiorItems;

  setUpAll(() async {
    await loadTestRegistries();
    undead = testRegistries.strongholds.byId(
      const MelvorId('melvorF:StrongholdOfTheUndead'),
    );
    List<Item> items(StrongholdTier tier) => [
      for (final id in undead.tier(tier).requiredItemIds) testItems.byId(id),
    ];
    augmentedItems = items(StrongholdTier.augmented);
    superiorItems = items(StrongholdTier.superior);
  });

  Equipment wearing(List<Item> items) {
    var equipment = const Equipment.empty();
    for (final item in items) {
      equipment = equipment.equipGear(item, item.validSlots.first).$1;
    }
    return equipment;
  }

  SequenceCombatContext finishedRun(StrongholdTier tier) =>
      SequenceCombatContext(
        sequenceType: SequenceType.stronghold,
        sequenceId: undead.id,
        currentMonsterIndex: undead.monsterIds.length - 1,
        monsterIds: undead.monsterIds,
        strongholdTier: tier,
      );

  group('data', () {
    test('loads all three tiers with items, passives and rewards', () {
      expect(undead.tiers.keys, StrongholdTier.values);
      final standard = undead.tier(StrongholdTier.standard);
      expect(standard.requiredItemIds, isEmpty);
      expect(standard.passiveIds, isNotEmpty);
      expect(standard.rewardChance, 100);
      expect(
        standard.rewardItems.single.itemId,
        const MelvorId('melvorF:Undead_Enhancement_Scroll'),
      );

      expect(augmentedItems, hasLength(3));
      expect(superiorItems, hasLength(3));
      final superior = undead.tier(StrongholdTier.superior);
      expect(superior.rewardChance, 1);
      expect(undead.pet?.weight, 250);
      expect(undead.bossOnlyPassiveIds, isNotEmpty);
    });

    test('names tiers as Melvor does', () {
      expect(undead.nameAt(StrongholdTier.standard), undead.name);
      expect(undead.nameAt(StrongholdTier.superior), 'Superior ${undead.name}');
    });
  });

  group('startStronghold', () {
    test('needs the tier items worn (canFightInStrongholdTier)', () {
      final bare = GlobalState.test(
        testRegistries,
      ).meetingEntryRequirementsOf(undead);
      expect(
        bare.missingStrongholdTierItems(undead, StrongholdTier.augmented),
        augmentedItems,
      );
      expect(
        () => bare.startStronghold(
          undead,
          random: Random(0),
          tier: StrongholdTier.augmented,
        ),
        throwsStateError,
      );
    });

    test('records the tier on the run and keeps it across monsters', () {
      final state =
          GlobalState.test(testRegistries, equipment: wearing(augmentedItems))
              .meetingEntryRequirementsOf(undead)
              .startStronghold(
                undead,
                random: Random(0),
                tier: StrongholdTier.augmented,
              );
      final run =
          (state.activeActivity! as CombatActivity).context
              as SequenceCombatContext;
      expect(run.strongholdTier, StrongholdTier.augmented);
      expect(
        run.advanceToNextMonster().strongholdTier,
        StrongholdTier.augmented,
      );

      final loaded = GlobalState.fromJson(testRegistries, state.toJson());
      final loadedRun =
          (loaded.activeActivity! as CombatActivity).context
              as SequenceCombatContext;
      expect(loadedRun.strongholdTier, StrongholdTier.augmented);
    });
  });

  group('during a tier run', () {
    GlobalState augmentedRun({bool swapping = false}) {
      var shop = const ShopState.empty().withPurchase(
        const MelvorId('melvorD:Extra_Equipment_Set_I'),
      );
      if (swapping) {
        shop = shop.withPurchase(
          const MelvorId('melvorF:Stronghold_Equipment_Swapping'),
        );
      }
      return GlobalState.test(
            testRegistries,
            shop: shop,
            equipment: wearing(augmentedItems),
          )
          .meetingEntryRequirementsOf(undead)
          .startStronghold(
            undead,
            random: Random(0),
            tier: StrongholdTier.augmented,
          );
    }

    test('tier items must remain equipped even with swapping unlocked', () {
      final state = augmentedRun(swapping: true);
      final item = augmentedItems.first;
      final error = state.gearSlotChangeError(item.validSlots.first);
      expect(error, contains('must remain equipped'));
      expect(state.equipmentSetSwitchError(1), contains('must remain'));
    });
  });

  group('completion rewards', () {
    test('standard grants its scroll and never the pet', () {
      final builder = StateUpdateBuilder(GlobalState.test(testRegistries))
        ..completeSequence(finishedRun(StrongholdTier.standard), Random(0));
      final scroll = testItems.byId(
        const MelvorId('melvorF:Undead_Enhancement_Scroll'),
      );
      expect(builder.state.inventory.countOfItem(scroll), 1);
      expect(builder.state.strongholdCompletions[undead.id], 1);
      expect(builder.state.unlockedPets, isEmpty);
    });

    test('superior rewards only when its 1% chance hits', () {
      final superior = testItems.byId(
        const MelvorId('melvorF:Undead_Enhancement_Superior'),
      );
      final miss = StateUpdateBuilder(GlobalState.test(testRegistries))
        ..completeSequence(
          finishedRun(StrongholdTier.superior),
          _FixedRandom(0.5),
        );
      expect(miss.state.inventory.countOfItem(superior), 0);

      final hit = StateUpdateBuilder(GlobalState.test(testRegistries))
        ..completeSequence(
          finishedRun(StrongholdTier.superior),
          _FixedRandom(0.001),
        );
      expect(hit.state.inventory.countOfItem(superior), 1);
    });

    test('superior rolls for the stronghold pet', () {
      // nextInt always 0: the 1-in-250 roll succeeds.
      final builder = StateUpdateBuilder(GlobalState.test(testRegistries))
        ..completeSequence(
          finishedRun(StrongholdTier.superior),
          _FixedRandom(0.5),
        );
      expect(builder.state.unlockedPets, contains(undead.pet!.petId));
    });
  });
}
