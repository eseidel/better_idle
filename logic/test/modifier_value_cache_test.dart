import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// Providers built from the same fixed sources share their worked-out
/// totals (ModifierValueCache); a changed source starts afresh, and
/// conditions are still evaluated on each lookup.
void main() {
  late Registries abyss;
  // Echoes of Woe: +10 minHitBasedOnMaxHit while dealing Abyssal damage.
  const echoesOfWoe = MelvorId('melvorItA:Echoes_of_Woe');

  setUpAll(() async {
    await loadTestRegistries();
    abyss = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
  });

  test('a provider evaluates conditions though the totals are shared', () {
    final state = GlobalState.test(
      abyss,
      shop: ShopState(purchaseCounts: {echoesOfWoe: 1}),
    );
    num minHitBonus(DamageType damageType) => state
        .createCombatModifierProvider(
          conditionContext: ConditionContext(playerDamageType: damageType),
        )
        .minHitBasedOnMaxHit;
    expect(minHitBonus(DamageType.normal), 0);
    expect(minHitBonus(DamageType.abyssal), 10);
    expect(minHitBonus(DamageType.normal), 0);
  });

  test('a prayer turned on changes totals already worked out', () {
    final thickSkin = testRegistries.prayers.byId(
      const MelvorId('melvorF:Thick_Skin'),
    );
    final off = GlobalState.test(testRegistries);
    num evasion(GlobalState state) => state
        .createCombatModifierProvider(conditionContext: ConditionContext.empty)
        .meleeEvasion;
    final before = evasion(off);
    final on = off.copyWith(prayer: PrayerState(active: {thickSkin.id}));
    expect(evasion(on), before + 10);
    expect(evasion(off), before);
  });

  test('providers of the same state share their values', () {
    final state = GlobalState.test(testRegistries);
    final cache = testRegistries.modifierValues;
    FixedModifierSources sourcesOf(GlobalState state) {
      final provider = state.createCombatModifierProvider(
        conditionContext: ConditionContext.empty,
      );
      return FixedModifierSources(
        table: provider.table,
        gearSlots: provider.equipment.gearSlots,
        combatTypeSkills: provider.combatTypeSkills,
        synergy: provider.activeSynergy,
        potions: const [],
        // A new list with the same prayers is the same source.
        prayers: [...provider.activePrayers],
        unholyPrayerMultiplier: provider.unholyPrayerMultiplier,
        attackStyleModifiers: provider.attackStyleModifiers,
        aura: provider.aura,
        combatEffects: provider.combatEffects,
        actionModifiers: provider.actionModifiers,
        slayerAreaEffect: provider.slayerAreaEffect,
        realm: provider.realm,
        damageType: provider.damageType,
      );
    }

    final a = sourcesOf(state);
    final b = sourcesOf(state);
    expect(a, b);
    expect(identical(cache.valuesFor(a), cache.valuesFor(b)), isTrue);
    final praying = sourcesOf(
      state.copyWith(
        prayer: PrayerState(active: {const MelvorId('melvorF:Thick_Skin')}),
      ),
    );
    expect(praying, isNot(a));
    expect(identical(cache.valuesFor(praying), cache.valuesFor(a)), isFalse);
  });

  test('RecentResults keeps the most recently used results', () {
    final recent = RecentResults<String, int>(capacity: 2)
      ..store('a', 1)
      ..store('b', 2);
    expect(recent.lookup('a'), 1);
    // 'b' is now the least recently used, so 'c' pushes it out.
    recent.store('c', 3);
    expect(recent.lookup('b'), isNull);
    expect(recent.lookup('a'), 1);
    expect(recent.lookup('c'), 3);
  });
}
