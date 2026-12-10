import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/modifier_rewards.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

Item _ring(String name, String modifierName, num value) => Item.test(
  name,
  gp: 0,
  modifiers: ModifierDataSet([
    ModifierData(
      name: modifierName,
      entries: [ModifierEntry(value: value)],
    ),
  ]),
);

Equipment _wearing(Item ring) => Equipment(
  foodSlots: const [null, null, null],
  selectedFoodSlot: 0,
  gearSlots: {EquipmentSlot.ring: ring},
);

const _maxed = SkillState(xp: 13034431, masteryPoolXp: 0);

GlobalState _fight(String monster, {Equipment? equipment}) => GlobalState.test(
  testRegistries,
  equipment: equipment ?? const Equipment.empty(),
  skillStates: const {
    Skill.attack: _maxed,
    Skill.strength: _maxed,
    Skill.hitpoints: _maxed,
  },
).startAction(testRegistries.combatAction(monster), random: Random(0));

GlobalState _run(GlobalState state, int ticks) {
  final builder = StateUpdateBuilder(state);
  consumeTicks(builder, ticks, random: Random(42));
  return builder.build();
}

int _stacksNamed(GlobalState state, String name) =>
    state.loot.stacks.where((s) => s.item.name == name).length;

void main() {
  setUpAll(loadTestRegistries);

  group('allowSignetDrops', () {
    // Skill.rollForRareDrops: `drop.altItem !== undefined &&
    // game.modifiers.allowSignetDrops` swaps the item.
    const ring = MelvorId('melvorD:Gold_Topaz_Ring');
    const half = MelvorId('melvorD:Signet_Ring_Half_A');
    const drop = RareDrop(
      itemId: ring,
      altItemId: half,
      chance: FixedChance(1),
    );

    ItemStack? roll(RareDrop drop, {required bool useAltItem}) =>
        drop.rollWithContext(
          testItems,
          Random(1),
          skillLevel: 1,
          totalMastery: 0,
          hasRequiredItem: true,
          useAltItem: useAltItem,
        );

    test('without the modifier the original item drops', () {
      expect(roll(drop, useAltItem: false)!.item.id, ring);
    });

    test('with the modifier the alternative item drops', () {
      expect(roll(drop, useAltItem: true)!.item.id, half);
    });

    test('a drop with no alternative keeps its item', () {
      const plain = RareDrop(itemId: ring, chance: FixedChance(1));
      expect(roll(plain, useAltItem: true)!.item.id, ring);
    });

    test('the skill data carries the alternative item', () {
      final rares = testRegistries.drops
          .allDropsForAction(
            testRegistries.woodcuttingAction('Normal Tree'),
            const NoSelectedRecipe(),
          )
          .whereType<RareDrop>();
      expect(rares.map((r) => r.altItemId), contains(half));
    });
  });

  group('allowLootContainerStacking', () {
    // CombatManager.dropEnemyLoot: `loot.add(item, quantity, stack)` with
    // stack set by the modifier.
    test('loot stacks only when asked to', () {
      final feathers = testItems.byName('Feathers');
      final (once, _) = const LootState.empty().addItem(
        ItemStack(feathers, count: 1),
        merge: false,
      );
      final (plain, _) = once.addItem(
        ItemStack(feathers, count: 2),
        merge: false,
      );
      final (merged, _) = once.addItem(
        ItemStack(feathers, count: 2),
        merge: true,
      );
      expect(plain.stacks.map((s) => s.count), [1, 2]);
      expect(merged.stacks.map((s) => s.count), [3]);
    });

    test('the modifier merges repeated drops in combat', () {
      final ring = _ring('Stacking Ring', 'allowLootContainerStacking', 1);
      final plain = _run(_fight('Chicken'), 3000);
      final stacking = _run(_fight('Chicken', equipment: _wearing(ring)), 3000);
      expect(_stacksNamed(plain, 'Feathers'), greaterThan(1));
      expect(_stacksNamed(stacking, 'Feathers'), 1);
    });
  });

  group('convertBoneDropsIntoCake', () {
    // CombatManager.dropEnemyBones swaps the bones for Birthday_Cake_Slice.
    test('bones drop as cake slices', () {
      final ring = _ring('Cake Ring', 'convertBoneDropsIntoCake', 1);
      final plain = _run(_fight('Chicken'), 3000);
      final cake = _run(_fight('Chicken', equipment: _wearing(ring)), 3000);
      expect(_stacksNamed(plain, 'Bones'), 1);
      expect(_stacksNamed(cake, 'Bones'), 0);
      expect(_stacksNamed(cake, 'Birthday Cake Slice'), 1);
    });
  });

  group('doubleBoneDrops', () {
    // CombatManager.dropEnemyBones: a BoneItem's quantity doubles. Same
    // seed, so the same kills: twice the bones.
    int bones(GlobalState state) => state.loot.stacks
        .where((s) => s.item.name == 'Bones')
        .fold(0, (sum, s) => sum + s.count);

    test('doubles the bones a monster drops', () {
      final ring = _ring('Bone Ring', 'doubleBoneDrops', 1);
      final plain = _run(_fight('Chicken'), 3000);
      final doubled = _run(_fight('Chicken', equipment: _wearing(ring)), 3000);
      expect(bones(plain), greaterThan(0));
      expect(bones(doubled), 2 * bones(plain));
    });
  });

  // CombatManager.dropSignetHalfB: combatLevel / 5000 percent per kill.
  group('signet drop', () {
    late CombatAction dragon;
    setUp(() => dragon = testRegistries.combatAction('Black Dragon'));

    double chance(CombatAction monster) => monster.combatLevel / 5000;

    test('drops a Gold Topaz Ring under the chance', () {
      final roll = _FixedRandom((chance(dragon) - 1e-6) / 100);
      expect(
        rollSignetDrop(
          dragon,
          StubModifierProvider(),
          roll,
          playerDamageType: DamageType.normal,
        ),
        goldTopazRingId,
      );
    });

    test('allowSignetDrops drops the signet half instead', () {
      final roll = _FixedRandom(0);
      expect(
        rollSignetDrop(
          dragon,
          StubModifierProvider({'allowSignetDrops': 1}),
          roll,
          playerDamageType: DamageType.normal,
        ),
        signetRingHalfBId,
      );
    });

    test('drops nothing at the chance', () {
      final roll = _FixedRandom(chance(dragon) / 100);
      expect(
        rollSignetDrop(
          dragon,
          StubModifierProvider(),
          roll,
          playerDamageType: DamageType.normal,
        ),
        isNull,
      );
    });

    test('both rings exist in the data', () {
      expect(testItems.byId(goldTopazRingId).name, 'Gold Topaz Ring');
      expect(testItems.byId(signetRingHalfBId).name, isNotEmpty);
    });
  });

  // CombatManager.dropEnemyBones: a SoulItem's quantity is doubled
  // doubleSoulDrops times, and doubleSoulDropChance adds to its loot
  // doubling chance. Real bones take neither.
  group('soul drops', () {
    late Item soul;
    late Item bones;
    setUpAll(() async {
      final abyss = await loadCachedRegistries(
        expansions: {Expansion.intoTheAbyss},
      );
      soul = abyss.items.byId(const MelvorId('melvorItA:Weak_Soul'));
      bones = testItems.byName('Bones');
    });

    test('doubleSoulDrops doubles a soul that many times', () {
      expect(soul.isSoul, isTrue);
      expect(boneDropQuantity(soul, 3, StubModifierProvider()), 3);
      expect(
        boneDropQuantity(soul, 3, StubModifierProvider({'doubleSoulDrops': 1})),
        6,
      );
      expect(
        boneDropQuantity(soul, 3, StubModifierProvider({'doubleSoulDrops': 2})),
        12,
      );
      // doubleBoneDrops is for bones.
      expect(
        boneDropQuantity(soul, 3, StubModifierProvider({'doubleBoneDrops': 1})),
        3,
      );
    });

    test('bones double on doubleBoneDrops only', () {
      expect(
        boneDropQuantity(
          bones,
          1,
          StubModifierProvider({'doubleSoulDrops': 1}),
        ),
        1,
      );
      expect(
        boneDropQuantity(
          bones,
          1,
          StubModifierProvider({'doubleBoneDrops': 1}),
        ),
        2,
      );
    });

    test('doubleSoulDropChance adds to the doubling chance of a soul', () {
      final modifiers = StubModifierProvider({'doubleSoulDropChance': 20});
      expect(boneDropDoublingPercent(soul, 5, modifiers), 25);
      expect(boneDropDoublingPercent(bones, 5, modifiers), 5);
    });
  });

  // CombatManager.rewardForEnemyDeath: with noCombatDropChance the kill
  // drops no bones, loot or signet half, but still pays its currency.
  group('noCombatDropChance', () {
    test('rolls only with the modifier', () {
      expect(rollNoCombatDrops(StubModifierProvider(), _FixedRandom(0)), false);
      final ring = StubModifierProvider({'noCombatDropChance': 3});
      expect(rollNoCombatDrops(ring, _FixedRandom(0.02)), isTrue);
      expect(rollNoCombatDrops(ring, _FixedRandom(0.04)), isFalse);
    });

    test('a kill drops nothing but still pays its GP', () {
      final ring = _ring('Deception', 'noCombatDropChance', 100);
      final plain = _run(_fight('Chicken'), 3000);
      final deceived = _run(_fight('Chicken', equipment: _wearing(ring)), 3000);
      expect(plain.loot.stacks, isNotEmpty);
      expect(deceived.loot.stacks, isEmpty);
      expect(deceived.currency(Currency.gp), greaterThan(0));
    });
  });
}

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
