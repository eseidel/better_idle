import 'dart:math';

import 'package:collection/collection.dart';
import 'package:logic/logic.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

/// Every modifier name any source can provide.
Set<String> _allModifierNames(Registries r) => {
  for (final p in r.shop.all) ...p.contains.modifiers.modifiers.map(_name),
  for (final p in r.pets.pets) ...p.modifiers.modifiers.map(_name),
  for (final i in r.items.all) ...i.modifiers.modifiers.map(_name),
  for (final i in r.items.all)
    for (final c in i.conditionalModifiers) ...c.modifiers.modifiers.map(_name),
  for (final o in r.agility.obstacles) ...o.modifiers.modifiers.map(_name),
  for (final c in r.astrology.actions)
    for (final m in [...c.standardModifiers, ...c.uniqueModifiers])
      ...m.modifiers.modifiers.map(_name),
  for (final p in r.prayers.all) ...p.modifiers.modifiers.map(_name),
  for (final y in r.itemSynergies.all) ...y.modifiers.modifiers.map(_name),
  for (final s in EquipmentStatModifier.values) s.name,
  'halveAgilityObstacleNegatives',
};

String _name(ModifierData m) => m.name;

/// The table's sources walked one by one, as the provider did before the
/// table existed: the reference the table must agree with.
num _naiveSum(GlobalState s, String name, ModifierQuery q) {
  final r = s.registries;
  num total = 0;
  void add(Iterable<ModifierData> mods) {
    for (final mod in mods) {
      if (mod.name != name) continue;
      for (final e in mod.entries) {
        if (q.matches(e.scope)) total += e.value;
      }
    }
  }

  for (final MapEntry(:key, :value) in s.shop.purchaseCounts.entries) {
    final purchase = r.shop.byId(key)!;
    if (value > 0 && !r.shop.isGolbinRaidPurchase(purchase)) {
      add(purchase.contains.modifiers.modifiers);
    }
  }
  for (final id in s.unlockedPets) {
    add(r.pets.byId(id).modifiers.modifiers);
  }
  for (final MapEntry(:key, :value)
      in s.astrology.constellationStates.entries) {
    add(value.activeModifiers(r.astrology.byId(key)!));
  }
  for (final MapEntry(key: slot, value: item)
      in s.equipment.gearSlots.entries) {
    if (slot.isSummonSlot && item.isSummonTablet) continue;
    add(item.modifiers.modifiers);
    if (r.equipmentSlots[slot]?.providesEquipStats ?? true) {
      final stat = EquipmentStatModifier.tryFromName(name);
      if (stat != null) total += item.equipmentStats.getAsModifier(stat) ?? 0;
    }
  }
  for (final synergy in r.itemSynergies.activeFor(s.equipment)) {
    add(synergy.modifiers.modifiers);
    final stat = EquipmentStatModifier.tryFromName(name);
    if (stat != null) total += synergy.equipmentStats.getAsModifier(stat) ?? 0;
  }
  return total;
}

void main() {
  late SkillAction normalTree;
  late Set<String> names;
  late List<ModifierQuery> queries;

  setUpAll(() async {
    await loadTestRegistries();
    normalTree = testRegistries.woodcuttingAction('Normal Tree');
    names = _allModifierNames(testRegistries);
    // Global, plus every skill, plus the action and categories in use.
    queries = [
      const ModifierQuery(),
      for (final skill in Skill.values) ModifierQuery(skillId: skill.id),
      for (final currency in Currency.values)
        ModifierQuery(currencyId: currency.id),
      ModifierQuery(
        skillId: Skill.woodcutting.id,
        actionId: normalTree.id.localId,
      ),
      for (final obstacle in testRegistries.agility.obstacles.take(5))
        ModifierQuery(actionId: obstacle.id.localId),
    ];
  });

  /// A late-game save: every pet but [missingPet], every shop purchase but
  /// [missingPurchase], gear in every slot, an obstacle in every agility
  /// slot, a level of every constellation modifier, and woodcutting running
  /// with a tablet and a potion that are about to run out and mastery just
  /// short of a level.
  ({GlobalState state, Pet missingPet, ShopPurchase missingPurchase})
  lateGame() {
    final r = testRegistries;
    final missingPet = r.pets.pets.last;
    final missingPurchase = r.shop.all.firstWhere(
      (p) => p.contains.modifiers.modifiers.isNotEmpty,
    );

    final gear = <EquipmentSlot, Item>{};
    for (final item in r.items.all) {
      for (final slot in item.validSlots) {
        if (slot.isSummonSlot || slot == EquipmentSlot.consumable) continue;
        gear[slot] = item;
      }
    }
    final tablet = r.items.byId(
      r.summoning.familiarsForSkill(Skill.woodcutting).first.productId,
    );
    gear[EquipmentSlot.summon1] = tablet;

    final potion = r.items.all.lastWhere(
      (i) => i.isPotion && i.potionAction == Skill.woodcutting.id,
    );

    final obstaclesByCategory = <int, AgilityObstacle>{};
    for (final o in r.agility.obstacles) {
      obstaclesByCategory.putIfAbsent(o.category, () => o);
    }

    final state =
        GlobalState.test(
              r,
              unlockedPets: {
                for (final p in r.pets.pets)
                  if (p != missingPet) p.id,
              },
              shop: ShopState(
                purchaseCounts: {
                  for (final p in r.shop.all)
                    if (p != missingPurchase) p.id: 1,
                },
              ),
              equipment: Equipment(
                foodSlots: const [null, null, null],
                selectedFoodSlot: 0,
                gearSlots: gear,
                summonCounts: const {EquipmentSlot.summon1: 1},
              ),
              astrology: AstrologyState(
                constellationStates: {
                  for (final c in r.astrology.actions)
                    c.id.localId: ConstellationModifierState(
                      standardLevels: List.filled(
                        c.standardModifiers.length,
                        1,
                      ),
                      uniqueLevels: List.filled(c.uniqueModifiers.length, 1),
                    ),
                },
              ),
              inventory: Inventory.fromItems(r.items, [
                ItemStack(potion, count: 1),
              ]),
              selectedPotions: {Skill.woodcutting.id: potion.id},
              potionChargesUsed: {
                Skill.woodcutting.id: (potion.potionCharges ?? 1) - 1,
              },
              skillStates: {
                for (final skill in Skill.values)
                  skill: SkillState(xp: startXpForLevel(99), masteryPoolXp: 0),
              },
              actionStates: {
                normalTree.id: ActionState(masteryXp: startXpForLevel(50) - 1),
              },
            )
            .copyWith(
              agility: AgilityState(
                courses: {
                  Realm.melvor: AgilityCourseState(
                    obstacles: {
                      for (final MapEntry(:key, :value)
                          in obstaclesByCategory.entries)
                        key: value.id,
                    },
                  ),
                },
              ),
            )
            .startAction(normalTree, random: Random(0));
    return (
      state: state,
      missingPet: missingPet,
      missingPurchase: missingPurchase,
    );
  }

  /// [s] with fresh copies of every table source, so the cache cannot
  /// return a table built for [s] and builds a new one.
  GlobalState uncached(GlobalState s) => s.copyWith(
    shop: ShopState(purchaseCounts: {...s.shop.purchaseCounts}),
    unlockedPets: {...s.unlockedPets},
    agility: AgilityState(courses: {...s.agility.courses}),
    astrology: AstrologyState(
      constellationStates: {...s.astrology.constellationStates},
    ),
    equipment: s.equipment.copyWith(gearSlots: {...s.equipment.gearSlots}),
  );

  /// Every modifier for [s], from the action and combat providers, as a
  /// map from "name query" to value.
  Map<String, num> resolveAll(GlobalState s) {
    final action = s.createActionModifierProvider(
      normalTree,
      conditionContext: ConditionContext.empty,
      consumesOnType: ConsumesOnType.woodcuttingAction,
    );
    final combat = s.createCombatModifierProvider(
      conditionContext: const ConditionContext(playerHpPercent: 40),
    );
    final result = <String, num>{};
    for (final name in names) {
      for (final (i, q) in queries.indexed) {
        for (final (label, provider) in [
          ('action', action),
          ('combat', combat),
        ]) {
          result['$label $name $i'] = provider.getModifier(
            name,
            skillId: q.skillId,
            actionId: q.actionId,
            itemId: q.itemId,
            categoryId: q.categoryId,
          );
        }
      }
    }
    return result;
  }

  void expectTableMatchesSources(GlobalState s) {
    final table = s.modifierTable;
    for (final name in names) {
      for (final q in queries) {
        expect(
          table.sum(name, q),
          closeTo(_naiveSum(s, name, q), 1e-9),
          reason: '$name for skill ${q.skillId} action ${q.actionId}',
        );
      }
    }
  }

  void expectCachedMatchesUncached(GlobalState s) {
    final cached = resolveAll(s);
    final fresh = resolveAll(uncached(s));
    final differences = {
      for (final key in cached.keys)
        if (cached[key] != fresh[key]) key: (cached[key], fresh[key]),
    };
    expect(differences, isEmpty);
  }

  group('ModifierQuery', () {
    // Melvor queries currency modifiers with `Currency.modQuery`: an entry
    // scoped to a currency applies only to gains of that currency.
    test('a currency-scoped entry matches only its currency', () {
      final slayerOnly = ModifierScope(currencyId: Currency.slayerCoins.id);
      expect(
        ModifierQuery(currencyId: Currency.slayerCoins.id).matches(slayerOnly),
        isTrue,
      );
      expect(
        ModifierQuery(currencyId: Currency.gp.id).matches(slayerOnly),
        isFalse,
      );
      expect(const ModifierQuery().matches(slayerOnly), isFalse);
      expect(
        ModifierQuery(
          currencyId: Currency.gp.id,
        ).matches(const ModifierScope()),
        isTrue,
      );
    });
  });

  group('ModifierTable', () {
    test('matches walking each source on a late-game save', () {
      expectTableMatchesSources(lateGame().state);
    });
  });

  group('Golbin Raid purchases', () {
    test('do not apply to the main player', () {
      // Faster Spawns is a raid upgrade: Shop.computeProvidedStats keeps
      // raid categories in raidStats, so main combat respawns are unchanged.
      final state = GlobalState.test(
        testRegistries,
        shop: ShopState(
          purchaseCounts: {const MelvorId('melvorD:FasterSpawns'): 5},
        ),
      );
      expect(
        state.modifierTable.sum(
          'flatMonsterRespawnInterval',
          const ModifierQuery(),
        ),
        0,
      );
    });
  });

  group('ModifierSources', () {
    test('are equal when they hold the same objects', () {
      final s = lateGame().state;
      ModifierSources sources({
        Set<MelvorId>? unlockedPets,
        int checkpoints = 0,
      }) => ModifierSources(
        shop: s.shop,
        unlockedPets: unlockedPets ?? s.unlockedPets,
        astrology: s.astrology,
        gearSlots: s.equipment.gearSlots,
        townshipDeityCheckpoints: checkpoints,
      );
      expect(sources(), sources());
      expect(sources().hashCode, sources().hashCode);
      // An equal but distinct set is a new source: identity is the test.
      expect(sources(unlockedPets: {...s.unlockedPets}), isNot(sources()));
      // Checkpoints are counts, compared by value.
      expect(sources(checkpoints: 2), sources(checkpoints: 2));
      expect(sources(checkpoints: 2), isNot(sources(checkpoints: 1)));
    });
  });

  group('ModifierTableCache', () {
    test('reuses the table while the sources are unchanged', () {
      final s = lateGame().state;
      expect(identical(s.modifierTable, s.modifierTable), isTrue);
      // A copy that touches something else keeps the table.
      final copy = s.copyWith(readItems: {testItems.byName('Normal Logs').id});
      expect(identical(copy.modifierTable, s.modifierTable), isTrue);
    });

    test('rebuilds when a source changes', () {
      final s = lateGame().state;
      final copy = uncached(s);
      expect(identical(copy.modifierTable, s.modifierTable), isFalse);
    });

    test('agrees with an uncached table across a run', () {
      final (:state, :missingPet, :missingPurchase) = lateGame();
      final builder = StateUpdateBuilder(state);
      final random = Random(1);
      final masteryLevel = state.actionState(normalTree.id).masteryLevel;
      expectCachedMatchesUncached(builder.state);

      // The first completion levels mastery and uses the last tablet
      // charge and the last potion charge.
      consumeTicks(
        builder,
        normalTree.maxDuration.inMilliseconds ~/ 100,
        random: random,
      );
      final afterOne = builder.state;
      expect(
        afterOne.actionState(normalTree.id).masteryLevel,
        greaterThan(masteryLevel),
      );
      expect(afterOne.equipment.gearInSlot(EquipmentSlot.summon1), isNull);
      expect(afterOne.selectedPotions, isEmpty);
      expectCachedMatchesUncached(afterOne);

      // Equipment change.
      final (slot, ring) = afterOne.equipment.gearSlots.entries
          .where((e) => e.value.modifiers.modifiers.isNotEmpty)
          .map((e) => (e.key, e.value))
          .first;
      final unequipped = afterOne.copyWith(
        equipment: afterOne.equipment.copyWith(
          gearSlots: {...afterOne.equipment.gearSlots}..remove(slot),
        ),
      );
      expect(unequipped.equipment.hasItemEquipped(ring.id), isFalse);
      expectCachedMatchesUncached(unequipped);

      // Shop purchase.
      final bought = unequipped.copyWith(
        shop: ShopState(
          purchaseCounts: {
            ...unequipped.shop.purchaseCounts,
            missingPurchase.id: 1,
          },
        ),
      );
      expectCachedMatchesUncached(bought);

      // Pet found.
      final withPet = bought.copyWith(
        unlockedPets: {...bought.unlockedPets, missingPet.id},
      );
      expectCachedMatchesUncached(withPet);

      // Prayer toggled on. Prayers are read live, not from the table.
      final prayer = testRegistries.prayers.all.firstWhere(
        (p) => p.modifiers.modifiers.isNotEmpty,
      );
      final praying = withPet.copyWith(
        prayer: withPet.prayer.copyWith(active: {prayer.id}),
      );
      expect(praying.activePrayers, [prayer]);
      expectCachedMatchesUncached(praying);

      // Gear completing an item synergy, which the table caches with the
      // gear.
      final synergy = testRegistries.itemSynergies.all.firstWhere(
        (y) =>
            y.modifiers.modifiers.isNotEmpty &&
            y.requirements.every((r) => r is SpecificItem),
      );
      final synergyGear = {...praying.equipment.gearSlots};
      for (final requirement in synergy.requirements) {
        final item = testItems.byId((requirement as SpecificItem).id);
        synergyGear[item.validSlots.first] = item;
      }
      final withSynergy = praying.copyWith(
        equipment: praying.equipment.copyWith(gearSlots: synergyGear),
      );
      expect(
        testRegistries.itemSynergies.activeFor(withSynergy.equipment),
        contains(synergy),
      );
      expectCachedMatchesUncached(withSynergy);
      expect(withSynergy.modifierTable.itemSynergies, contains(synergy));
      expectTableMatchesSources(withSynergy);

      // And each event changed something.
      final values = [
        state,
        afterOne,
        unequipped,
        bought,
        withPet,
        praying,
        withSynergy,
      ].map(resolveAll).toList();
      for (var i = 1; i < values.length; i++) {
        expect(
          const MapEquality<String, num>().equals(values[i - 1], values[i]),
          isFalse,
          reason: 'event $i changed no modifier',
        );
      }
    });
  });
}
