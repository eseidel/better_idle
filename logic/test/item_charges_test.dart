import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

// Behavior from itemCharges.js (ItemCharges.removeCharges) and player.js
// (consumeItemCharges, assignEquipmentEventHandlers: consumesChargesOn).

const _glovesId = MelvorId('melvorF:Thieving_Gloves');

void main() {
  setUpAll(loadTestRegistries);

  late Item gloves;
  late ThievingAction man;

  setUp(() {
    gloves = testItems.byId(_glovesId);
    man = testRegistries.thievingAction('Man');
  });

  GlobalState equipped({int charges = 5}) => GlobalState.test(
    testRegistries,
    equipment: Equipment(
      foodSlots: const [null, null, null],
      selectedFoodSlot: 0,
      gearSlots: {EquipmentSlot.gloves: gloves},
    ),
    itemCharges: charges > 0 ? {_glovesId: charges} : const {},
  );

  /// Pickpockets until the charge count changes, returning the new state.
  GlobalState pickpocketOnce(GlobalState start) {
    var state = start.startAction(man, random: Random(0));
    final random = Random(1);
    for (var i = 0; i < 400; i++) {
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 1, random: random);
      state = builder.build();
      if (state.itemCharges[_glovesId] != start.itemCharges[_glovesId]) {
        return state;
      }
    }
    fail('the thieving action never completed');
  }

  // Melvor gameEvents.js SkillActionEventMatcher.doesEventMatch: realms,
  // actions and categories each narrow the event when present. Mining's
  // matcher names its category list `categories`.
  group('ConsumesOn.admits', () {
    const ore = MelvorId('melvorD:Ore');
    const copper = MelvorId('melvorD:Copper');
    const melvor = MelvorId('melvorD:Melvor');
    const abyssal = MelvorId('melvorItA:Abyssal');

    test('Perfect Swing narrows mining to its categories and realm', () {
      final potion = testItems.byId(
        const MelvorId('melvorF:Perfect_Swing_Potion_I'),
      );
      final entry = potion.consumesOn.single;
      expect(entry.type, ConsumesOnType.miningAction);
      expect(
        entry.admits(actionId: copper, categoryId: ore, realm: melvor),
        isTrue,
      );
      expect(
        entry.admits(
          actionId: copper,
          categoryId: const MelvorId('melvorD:Gem'),
          realm: melvor,
        ),
        isFalse,
      );
    });

    test('realms narrow the event', () {
      final entry = ConsumesOn.fromJson(const {
        'type': 'WoodcuttingAction',
        'realms': ['melvorD:Melvor'],
      }, namespace: 'melvorD');
      expect(
        entry.admits(actionId: copper, categoryId: null, realm: melvor),
        isTrue,
      );
      expect(
        entry.admits(actionId: copper, categoryId: null, realm: abyssal),
        isFalse,
      );
    });
  });

  group('ConsumesOn.matches', () {
    test('matches its own event type only', () {
      const entry = ConsumesOn(type: ConsumesOnType.thievingAction);
      expect(entry.matches(ConsumesOnType.thievingAction), isTrue);
      expect(entry.matches(ConsumesOnType.miningAction), isFalse);
    });

    test('a successful-only entry ignores failures', () {
      const entry = ConsumesOn(
        type: ConsumesOnType.thievingAction,
        successful: true,
      );
      expect(entry.matches(ConsumesOnType.thievingAction), isTrue);
      expect(
        entry.matches(ConsumesOnType.thievingAction, wasSuccessful: false),
        isFalse,
      );
    });

    test('attack type filters apply to attacks', () {
      const entry = ConsumesOn(
        type: ConsumesOnType.playerAttack,
        attackTypes: [CombatType.ranged],
      );
      expect(
        entry.matches(
          ConsumesOnType.playerAttack,
          attackType: CombatType.ranged,
        ),
        isTrue,
      );
      expect(
        entry.matches(
          ConsumesOnType.playerAttack,
          attackType: CombatType.melee,
        ),
        isFalse,
      );
      expect(entry.matches(ConsumesOnType.playerAttack), isFalse);
    });
  });

  test('thieving gloves parse their charge events', () {
    expect(gloves.consumesChargesOn, hasLength(1));
    expect(gloves.consumesChargesOn.single.type, ConsumesOnType.thievingAction);
  });

  group('consumeItemChargesForAction', () {
    test('spends one charge of an equipped item on a matching event', () {
      final builder = StateUpdateBuilder(equipped())
        ..consumeItemChargesForAction(man);
      expect(builder.build().itemCharges[_glovesId], 4);
    });

    test('ignores other events', () {
      final builder = StateUpdateBuilder(equipped())
        ..consumeItemChargesForAction(testRegistries.miningAction('Copper'));
      expect(builder.build().itemCharges[_glovesId], 5);
    });

    test('ignores an item that is not equipped', () {
      final state = GlobalState.test(
        testRegistries,
        itemCharges: {_glovesId: 5},
      );
      final builder = StateUpdateBuilder(state)
        ..consumeItemChargesForAction(man);
      expect(builder.build().itemCharges[_glovesId], 5);
    });

    test('the last charge removes the entry', () {
      final builder = StateUpdateBuilder(equipped(charges: 1))
        ..consumeItemChargesForAction(man);
      expect(builder.build().itemCharges, isNot(contains(_glovesId)));
      expect(builder.changes.outOfCharges, {_glovesId});
    });

    test("an action outside the item's scope spends nothing", () {
      int chargesAfter(String itemName, MiningAction rock) {
        final item = testItems.byName(itemName);
        final state = GlobalState.test(
          testRegistries,
          equipment: Equipment(
            foodSlots: const [null, null, null],
            selectedFoodSlot: 0,
            gearSlots: {EquipmentSlot.gloves: item},
          ),
          itemCharges: {item.id: 5},
        );
        final builder = StateUpdateBuilder(state)
          ..consumeItemChargesForAction(rock);
        return builder.build().itemCharges[item.id]!;
      }

      final copper = testRegistries.miningAction('Copper');
      final essence = testRegistries.miningAction('Rune Essence');
      expect(essence.giveGems, isFalse);
      expect(chargesAfter('Mining Gloves', copper), 4);
      expect(chargesAfter('Mining Gloves', essence), 5);
      expect(chargesAfter('Gem Gloves', copper), 4);
      expect(chargesAfter('Gem Gloves', essence), 5);
    });
  });

  group('while pickpocketing', () {
    test('each completed action spends one charge', () {
      expect(pickpocketOnce(equipped()).itemCharges[_glovesId], 4);
    });

    test('the stealth bonus lasts only while charges remain', () {
      num stealth(GlobalState state) => state
          .createActionModifierProvider(
            man,
            conditionContext: ConditionContext.empty,
            consumesOnType: null,
          )
          .thievingStealth(actionId: man.id.localId);
      // Thieving mastery adds a little stealth either way; the gloves add 75.
      final withoutGloves = stealth(equipped(charges: 0));
      expect(stealth(equipped()) - withoutGloves, 75);
    });
  });

  group('losing the item', () {
    test('dying with the gloves worn can lose their charges', () {
      // Every slot but gloves is empty, so the only way to lose something is
      // to roll the gloves slot; try seeds until it does.
      for (var seed = 0; seed < 200; seed++) {
        final builder = StateUpdateBuilder(equipped())
          ..applyDeathPenalty(Random(seed));
        final state = builder.build();
        if (state.equipment.gearSlots.isEmpty) {
          expect(state.itemCharges, isNot(contains(_glovesId)));
          return;
        }
      }
      fail('never rolled the gloves slot');
    });

    test('selling the last copy scraps the charges', () {
      final state = GlobalState.test(
        testRegistries,
        inventory: Inventory.empty(
          testItems,
        ).adding(ItemStack(gloves, count: 1)),
        itemCharges: {_glovesId: 5},
      );
      expect(
        state.sellItem(ItemStack(gloves, count: 1)).itemCharges,
        isNot(contains(_glovesId)),
      );
    });

    test('selling a spare copy keeps the charges', () {
      final state = GlobalState.test(
        testRegistries,
        inventory: Inventory.empty(
          testItems,
        ).adding(ItemStack(gloves, count: 2)),
        itemCharges: {_glovesId: 5},
      );
      expect(
        state.sellItem(ItemStack(gloves, count: 1)).itemCharges[_glovesId],
        5,
      );
    });
  });
}
