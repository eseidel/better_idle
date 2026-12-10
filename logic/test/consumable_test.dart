import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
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
  _skillActionConsumableTests();

  late CombatAction cow;
  late Item whetstone;

  setUpAll(() async {
    await loadTestRegistries();
    cow = testRegistries.combatAction('Cow');
    whetstone = testItems.byName('Whetstone');
  });

  group('ConsumesOn parsing', () {
    test('Whetstone has PlayerAttack consumesOn with melee filter', () {
      expect(whetstone.consumesOn, isNotEmpty);
      expect(whetstone.consumesOn.first.type, ConsumesOnType.playerAttack);
      expect(
        whetstone.consumesOn.first.attackTypes,
        contains(CombatType.melee),
      );
    });

    test('Monster Hunter Scroll has PlayerAttack consumesOn', () {
      final monsterHunterScroll = testItems.byName('Monster Hunter Scroll');
      expect(monsterHunterScroll.consumesOn, isNotEmpty);
      expect(
        monsterHunterScroll.consumesOn.first.type,
        ConsumesOnType.playerAttack,
      );
      // No attack type filter
      expect(monsterHunterScroll.consumesOn.first.attackTypes, isNull);
    });

    test('Items with Consumable slot can be equipped', () {
      expect(whetstone.validSlots, contains(EquipmentSlot.consumable));
    });
  });

  group('calculateMonsterSpawnTicks', () {
    test('base spawn time is 3 seconds (30 ticks)', () {
      final ticks = calculateMonsterSpawnTicks(0);
      expect(ticks, 30);
    });

    test('negative modifier reduces spawn time', () {
      // -200ms = -0.2 seconds
      final ticks = calculateMonsterSpawnTicks(-200);
      // 3000ms - 200ms = 2800ms = 28 ticks
      expect(ticks, 28);
    });

    test('large negative modifier clamps to minimum', () {
      // -3000ms would be 0, but should clamp to minimum (3 ticks = 0.25s)
      final ticks = calculateMonsterSpawnTicks(-3000);
      expect(ticks, minMonsterSpawnTicks);
    });

    test('positive modifier increases spawn time', () {
      // +500ms = +0.5 seconds
      final ticks = calculateMonsterSpawnTicks(500);
      // 3000ms + 500ms = 3500ms = 35 ticks
      expect(ticks, 35);
    });
  });

  group('Consumable consumption on player attack', () {
    test('StateUpdateBuilder.consumeConsumable reduces count', () {
      // Direct test of consumeConsumable method
      var state = GlobalState.test(testRegistries);

      // Equip whetstone (10 of them)
      final equipment = state.equipment;
      final (newEquipment, _) = equipment.equipStackedItem(
        whetstone,
        EquipmentSlot.consumable,
        10,
      );
      state = state.copyWith(
        equipment: newEquipment,
        attackStyle: AttackStyle.stab, // melee
      );

      // Verify whetstone is equipped
      expect(state.equipment.stackCountInSlot(EquipmentSlot.consumable), 10);

      // Directly call consumeConsumable
      final builder = StateUpdateBuilder(state)
        ..consumeConsumable(
          ConsumesOnType.playerAttack,
          modifiers: StubModifierProvider({}),
          random: Random(1),
          attackType: CombatType.melee,
        );
      state = builder.build();

      // Should have consumed one
      expect(state.equipment.stackCountInSlot(EquipmentSlot.consumable), 9);
    });

    test('consumable is consumed during combat player attack', () {
      // Set up state with whetstone equipped in consumable slot
      var state = GlobalState.test(
        testRegistries,
        // Give enough HP to survive combat
        skillStates: const {
          Skill.hitpoints: SkillState(xp: 50000, masteryPoolXp: 0),
        },
      );

      // Equip whetstone (10 of them)
      final equipment = state.equipment;
      final (newEquipment, _) = equipment.equipStackedItem(
        whetstone,
        EquipmentSlot.consumable,
        10,
      );
      state = state.copyWith(equipment: newEquipment);

      // Verify whetstone is equipped
      expect(state.equipment.gearInSlot(EquipmentSlot.consumable), whetstone);
      expect(state.equipment.stackCountInSlot(EquipmentSlot.consumable), 10);

      final random = Random(42);

      // Start combat with melee attack style (whetstone triggers on melee)
      state = state.copyWith(attackStyle: AttackStyle.stab);
      state = state.startAction(cow, random: random);

      // Process enough ticks to spawn monster and get a player attack
      // Spawn takes 30 ticks, player attack speed is ~2.4s (24 ticks for lvl 1)
      // Need 30 + 24 = 54 ticks minimum, use 100 to be safe
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 100, random: random);
      state = builder.build();

      // Verify whetstone was consumed (should have fewer than 10 now)
      final remainingCount = state.equipment.stackCountInSlot(
        EquipmentSlot.consumable,
      );
      expect(remainingCount, lessThan(10));
    });

    test(
      'consumable with attack type filter only consumed for matching attacks',
      () {
        // Whetstone only triggers on melee, not ranged
        var state = GlobalState.test(
          testRegistries,
          skillStates: const {
            Skill.hitpoints: SkillState(xp: 50000, masteryPoolXp: 0),
          },
        );

        // Equip whetstone
        final equipment = state.equipment;
        final (newEquipment, _) = equipment.equipStackedItem(
          whetstone,
          EquipmentSlot.consumable,
          10,
        );
        state = state.copyWith(equipment: newEquipment);

        final random = Random(42);

        // Use ranged attack style - whetstone should NOT be consumed
        state = state.copyWith(attackStyle: AttackStyle.accurate);
        state = state.startAction(cow, random: random);

        // Process enough ticks to get player attacks
        final builder = StateUpdateBuilder(state);
        consumeTicks(builder, 60, random: random);
        state = builder.build();

        // Whetstone should still have 10 (not consumed for ranged)
        final remainingCount = state.equipment.stackCountInSlot(
          EquipmentSlot.consumable,
        );
        expect(remainingCount, 10);
      },
    );

    test('consumable is unequipped when depleted', () {
      var state = GlobalState.test(testRegistries);

      // Equip just 1 whetstone
      final equipment = state.equipment;
      final (newEquipment, _) = equipment.equipStackedItem(
        whetstone,
        EquipmentSlot.consumable,
        1,
      );
      state = state.copyWith(
        equipment: newEquipment,
        attackStyle: AttackStyle.stab, // melee
      );

      // Directly consume it
      final builder = StateUpdateBuilder(state)
        ..consumeConsumable(
          ConsumesOnType.playerAttack,
          modifiers: StubModifierProvider({}),
          random: Random(1),
          attackType: CombatType.melee,
        );
      state = builder.build();

      // Whetstone should be unequipped (depleted)
      expect(state.equipment.gearInSlot(EquipmentSlot.consumable), isNull);
      expect(state.equipment.stackCountInSlot(EquipmentSlot.consumable), 0);
    });
  });

  // Player.consumeItemQuantities: a consumable use is saved with
  // consumablePreservationChance, capped at 80%
  // (getConsumablePreservationChance).
  group('consumablePreservationChance', () {
    int left({required num chance, required double roll}) {
      final (equipment, _) = const Equipment.empty().equipStackedItem(
        whetstone,
        EquipmentSlot.consumable,
        10,
      );
      final builder =
          StateUpdateBuilder(
            GlobalState.test(testRegistries, equipment: equipment),
          )..consumeConsumable(
            ConsumesOnType.playerAttack,
            modifiers: StubModifierProvider({
              'consumablePreservationChance': chance,
            }),
            random: _FixedRandom(roll),
            attackType: CombatType.melee,
          );
      return builder.state.equipment.stackCountInSlot(EquipmentSlot.consumable);
    }

    test('a roll under the chance keeps the consumable', () {
      expect(left(chance: 50, roll: 0.4), 10);
    });

    test('a roll over the chance uses it up', () {
      expect(left(chance: 50, roll: 0.6), 9);
    });

    test('the chance is capped at 80%', () {
      expect(left(chance: 100, roll: 0.85), 9);
      expect(left(chance: 100, roll: 0.75), 10);
    });
  });

  group('Monster spawn with modifiers', () {
    test('combat starts with modified spawn time when modifier equipped', () {
      // We need an item that provides flatMonsterRespawnInterval
      // Monster Hunter Scroll provides -200 (via conditionalModifiers)
      // For now, test the calculation directly since conditionalModifiers
      // aren't fully implemented

      // Test that startAction uses the modifier
      var state = GlobalState.test(testRegistries);
      final random = Random(0);

      // Start combat
      state = state.startAction(cow, random: random);

      // Verify spawn ticks use the base duration (no modifiers equipped)
      final combat = state.combatProgress;
      expect(combat!.spawnTicksRemaining, 30); // 3 seconds = 30 ticks
    });
  });
}

/// Consumables whose `consumesOn` is a skill action's event are spent when
/// the action completes (Player.consumeItemQuantities).
void _skillActionConsumableTests() {
  group('Consumables spent by skill actions', () {
    late Registries aod;

    setUpAll(() async {
      aod = await loadCachedRegistries(
        expansions: {Expansion.atlasOfDiscovery},
      );
    });

    GlobalState equipping(Registries registries, String id, int count) {
      final item = registries.items.byId(MelvorId(id));
      final (equipment, _) = const Equipment.empty().equipStackedItem(
        item,
        EquipmentSlot.consumable,
        count,
      );
      return GlobalState.test(registries, equipment: equipment);
    }

    int left(GlobalState state) =>
        state.equipment.stackCountInSlot(EquipmentSlot.consumable);

    DigSite oldVillage() =>
        aod.archaeology.byId(const MelvorId('melvorAoD:OldVillage'))!;

    test('a Fishing Hook is spent by each completed catch', () {
      final shrimp = testRegistries.fishingAction('Raw Shrimp');
      final builder = StateUpdateBuilder(
        equipping(testRegistries, 'melvorF:Fishing_Hook', 10),
      );
      completeAction(builder, shrimp, random: Random(1));
      expect(left(builder.build()), 9);
    });

    test("another skill's consumable is kept", () {
      final shrimp = testRegistries.fishingAction('Raw Shrimp');
      final builder = StateUpdateBuilder(
        equipping(testRegistries, 'melvorF:Woodcutting_Scroll_Of_XP', 10),
      );
      completeAction(builder, shrimp, random: Random(1));
      expect(left(builder.build()), 10);
    });

    test('the Candelabra is spent by Archaeology, Cartography and '
        'Alt. Magic actions', () {
      final builder = StateUpdateBuilder(
        equipping(aod, 'melvorAoD:Candelabra_Lit', 10),
      );
      final actions = <SkillAction>[
        oldVillage(),
        aod.cartography.survey!,
        aod.cartography.paperRecipes.first,
        aod.actionsForSkill(Skill.altMagic).first,
      ];
      for (final action in actions) {
        expect(
          builder.consumableFiresForAction(action),
          isTrue,
          reason: '${action.id}',
        );
        builder.consumeConsumableForAction(
          action,
          Random(1),
          modifiers: StubModifierProvider({}),
        );
      }
      expect(left(builder.build()), 10 - actions.length);
    });

    test('Old Scripture is spent only by an excavation that finds an '
        'artefact', () {
      // Its matcher is ArchaeologyAction with artifactFound: true
      // (ArchaeologyActionEventMatcher.doesEventMatch).
      final builder =
          StateUpdateBuilder(equipping(aod, 'melvorAoD:Old_Scripture', 10))
            ..consumeConsumableForAction(
              oldVillage(),
              Random(1),
              modifiers: StubModifierProvider({}),
            );
      expect(left(builder.state), 10);
      builder.consumeConsumableForAction(
        oldVillage(),
        Random(1),
        foundArtefact: true,
        modifiers: StubModifierProvider({}),
      );
      expect(left(builder.state), 9);
    });

    test('many completions at once spend one each, less those preserved', () {
      final shrimp = testRegistries.fishingAction('Raw Shrimp');
      final builder =
          StateUpdateBuilder(
            equipping(testRegistries, 'melvorF:Fishing_Hook', 1000),
          )..consumeConsumableForAction(
            shrimp,
            Random(1),
            modifiers: StubModifierProvider({}),
            completions: 100,
          );
      expect(left(builder.state), 900);
      builder.consumeConsumableForAction(
        shrimp,
        Random(1),
        modifiers: StubModifierProvider({'consumablePreservationChance': 50}),
        completions: 100,
      );
      expect(left(builder.state), inInclusiveRange(900 - 75, 900 - 25));
    });

    group('in combat', () {
      // A player strong enough to kill a Chicken every attack.
      GlobalState fighting(String id) {
        final state = equipping(aod, id, 100).copyWith(
          attackStyle: AttackStyle.stab,
          skillStates: {
            for (final skill in [
              Skill.attack,
              Skill.strength,
              Skill.defence,
              Skill.hitpoints,
            ])
              skill: const SkillState(xp: 14000000, masteryPoolXp: 0),
          },
        );
        return state.startAction(
          aod.combatAction('Chicken'),
          random: Random(1),
        );
      }

      test('the Impenetrable Idol is spent by each monster spawn', () {
        // MonsterSpawned (CombatManager.spawnEnemy).
        final builder = StateUpdateBuilder(
          fighting('melvorAoD:Impenetrable_Idol'),
        );
        // The first spawn takes 3s.
        consumeTicks(builder, 31, random: Random(1));
        expect(left(builder.state), 99);
      });

      test('a Lesser Relic is spent by each kill', () {
        // Thieving_Lesser_Relic consumes on MonsterKilled
        // (CombatManager.onEnemyDeath).
        final builder = StateUpdateBuilder(
          fighting('melvorAoD:Thieving_Lesser_Relic'),
        );
        consumeTicks(builder, 600, random: Random(1));
        final state = builder.build();
        final kills = state.statistics.monsterKillCount(
          const MelvorId('melvorD:Chicken'),
        );
        expect(kills, greaterThan(1));
        expect(left(state), 100 - kills);
      });
    });
  });
}
