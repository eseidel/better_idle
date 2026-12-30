/// Golbin Raid's rules in motion: starting a raid, its choices, and its
/// fights, which resolve attacks with the main combat engine's formulas.
///
/// A raid advances only through [GolbinRaid.advanceRaid], which the raid
/// screen calls while it is open. Offline catch-up never advances a raid,
/// as in Melvor, where the raid runs only while it is on screen.
library;

import 'dart:math';

import 'package:logic/src/action_state.dart' show calculateMonsterSpawnTicks;
import 'package:logic/src/activity/active_activity.dart' show MonsterRegenState;
import 'package:logic/src/combat_effects/effect_contributions.dart';
import 'package:logic/src/combat_effects/effects_state.dart';
import 'package:logic/src/combat_effects/merged_applicator.dart';
import 'package:logic/src/combat_effects/special_attacks.dart';
import 'package:logic/src/combat_magic.dart';
import 'package:logic/src/combat_rules.dart';
import 'package:logic/src/combat_stats.dart';
import 'package:logic/src/consume_ticks.dart'
    show HpRegenParams, applyHpRegenTicks;
import 'package:logic/src/data/action_id.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/combat_effects/combat_effect.dart'
    show EffectGroupIds;
import 'package:logic/src/data/combat_effects/special_attack.dart';
import 'package:logic/src/data/combat_spells.dart';
import 'package:logic/src/data/currency.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/prayer.dart';
import 'package:logic/src/data/registries.dart';
import 'package:logic/src/food_healing.dart';
import 'package:logic/src/golbin_raid/raid_data.dart';
import 'package:logic/src/golbin_raid/raid_round.dart';
import 'package:logic/src/golbin_raid/raid_rules.dart';
import 'package:logic/src/golbin_raid/raid_state.dart';
import 'package:logic/src/prayer_state.dart';
import 'package:logic/src/state.dart';
import 'package:logic/src/tick.dart';
import 'package:logic/src/types/equipment_slot.dart';
import 'package:logic/src/types/inventory.dart';
import 'package:logic/src/types/modifier.dart';
import 'package:logic/src/types/modifier_names.dart';
import 'package:logic/src/types/modifier_provider.dart';
import 'package:logic/src/types/modifier_table.dart';
import 'package:logic/src/types/statistics.dart';

/// The raid player's modifiers: raid shop upgrades, the raid's fixed
/// auto-eat modifiers, the run's picks, the gear worn, the prayers on
/// and the combat effects active (RaidPlayer.computeModifiers).
class RaidPlayerModifiers with ModifierAccessors {
  RaidPlayerModifiers._(this._table, this.effects, [this._readContext]);

  /// The modifiers for [player] attacking with [style] in a raid with
  /// [picks]; outside a raid, pass none of them for the shop's upgrades
  /// alone.
  ///
  /// [context] reads the fight, for the gear's conditional modifiers; none
  /// of them count without it. It is called only if a modifier asked for
  /// has one.
  factory RaidPlayerModifiers.of(
    Registries registries,
    ShopState shop, {
    RaidPlayer? player,
    AttackStyle? style,
    List<RaidModifier> picks = const [],
    EffectContributions effects = EffectContributions.none,
    ConditionContext Function()? context,
  }) {
    final built = RaidPlayerModifiers._unconditional(
      registries,
      shop,
      player: player,
      style: style,
      picks: picks,
      effects: effects,
    );
    if (context == null || built._table.gearConditionalModifiers.isEmpty) {
      return built;
    }
    return RaidPlayerModifiers._(built._table, effects, context);
  }

  /// The modifiers with no fight to read, from the cache when nothing
  /// they are made of changed.
  factory RaidPlayerModifiers._unconditional(
    Registries registries,
    ShopState shop, {
    required RaidPlayer? player,
    required AttackStyle? style,
    required List<RaidModifier> picks,
    required EffectContributions effects,
  }) {
    final gear = player?.gear ?? const <EquipmentSlot, Item>{};
    final prayers = player?.prayer.active ?? const <MelvorId>{};
    final cached = _cache;
    if (cached != null &&
        identical(cached.registries, registries) &&
        identical(cached.shop, shop) &&
        identical(cached.gear, gear) &&
        cached.style == style &&
        identical(cached.picks, picks) &&
        identical(cached.prayers, prayers) &&
        identical(cached.modifiers.effects, effects)) {
      return cached.modifiers;
    }
    final modifiers = RaidPlayerModifiers._(
      ModifierTable.fromSources(
        registries,
        modifiers: [
          for (final MapEntry(key: id, value: count)
              in shop.purchaseCounts.entries)
            if (count > 0)
              if (registries.shop.byId(id) case final purchase?
                  when registries.shop.isGolbinRaidPurchase(purchase))
                for (var i = 0; i < count; i++)
                  ...purchase.contains.modifiers.modifiers,
          ...registries.golbinRaid.playerModifiers.modifiers,
          for (final pick in picks) _modifierData(pick),
          // The selected style's hidden levels and interval, as for the
          // main player.
          if (style != null)
            ...registries.attackStyles.modifiersFor(style).modifiers,
          for (final id in prayers)
            ...?registries.prayers.maybeById(id)?.modifiers.modifiers,
        ],
        gearSlots: gear,
      ),
      effects,
    );
    _cache = (
      registries: registries,
      shop: shop,
      gear: gear,
      style: style,
      picks: picks,
      prayers: prayers,
      modifiers: modifiers,
    );
    return modifiers;
  }

  /// The last modifiers built: a raid asks for the same ones every event.
  static ({
    Registries registries,
    ShopState shop,
    Map<EquipmentSlot, Item> gear,
    AttackStyle? style,
    List<RaidModifier> picks,
    Set<MelvorId> prayers,
    RaidPlayerModifiers modifiers,
  })?
  _cache;

  final ModifierTable _table;

  final ConditionContext Function()? _readContext;
  late final ConditionContext? _context = _readContext?.call();

  /// What the player's active combat effects add.
  final EffectContributions effects;

  /// The applicators of the gear worn, merged.
  List<MergedApplicator> get gearApplicators => _table.applicators;

  @override
  num getModifier(
    String name, {
    MelvorId? skillId,
    MelvorId? actionId,
    MelvorId? itemId,
    MelvorId? categoryId,
    MelvorId? currencyId,
    Set<MelvorId>? subcategoryIds,
  }) => _sum(
    name,
    ModifierQuery(
      skillId: skillId,
      actionId: actionId,
      itemId: itemId,
      categoryId: categoryId,
      currencyId: currencyId,
      subcategoryIds: subcategoryIds ?? const {},
      effectGroups: effects.groups,
    ),
  );

  /// Modifier [name] counting entries scoped to [effectGroups], for
  /// `effectImmunity` and `effectIgnoreChance`.
  num effectGroupModifier(String name, Set<MelvorId> effectGroups) =>
      _sum(name, ModifierQuery(effectGroups: effectGroups));

  num _sum(String name, ModifierQuery query) {
    var total =
        _table.sum(name, query) +
        effects.modifier(name, effectGroups: query.effectGroups);
    for (final conditional in _table.conditionalModifiersGiving(name)) {
      if (_context?.evaluate(conditional.condition) ?? false) {
        total += conditional.modifiers.sum(name, query);
      }
    }
    return total;
  }
}

ModifierData _modifierData(RaidModifier modifier) => ModifierData(
  name: modifier.name,
  entries: [ModifierEntry(value: modifier.value)],
);

/// Golbin names: a trait and "Golbin" (Golbin.getName draws from the
/// game's supporters, which this game doesn't ship).
const _golbinTraits = [
  'Brave',
  'Humble',
  'Sneaky',
  'Grumpy',
  'Hungry',
  'Fierce',
  'Clumsy',
  'Cunning',
  'Mighty',
  'Rowdy',
  'Shifty',
  'Stubborn',
];

/// The standard spellbook, the only one a raid player can cast from.
const _standardSpellbook = MelvorId('melvorD:Standard');

/// Ticks between spawns before modifiers (RaidPlayer.baseSpawnInterval).
const _raidSpawnInterval = Duration(milliseconds: 1500);

/// Always an alt offer, with two random specials.
const _mysteryWand = MelvorId('melvorD:Mystery_Wand');

/// The last raid attack selection built: it changes only with the gear,
/// alt attacks, combat type or spell.
({
  Map<EquipmentSlot, Item> gear,
  Map<EquipmentSlot, List<MelvorId>> alt,
  CombatType combatType,
  MelvorId? spell,
  Object registry,
  AttackSelection selection,
})?
_selectionCache;

/// Golbin Raid on the game state.
extension GolbinRaid on GlobalState {
  /// The raid player's modifiers for the run in progress, or the shop's
  /// raid upgrades alone between raids.
  RaidPlayerModifiers get raidModifiers => raidModifiersFor(golbinRaid.run);

  /// The raid player's modifiers in [run], or the shop's raid upgrades
  /// alone with no run. During a fight, the gear's conditional modifiers
  /// that hold count.
  RaidPlayerModifiers raidModifiersFor(RaidRun? run) =>
      _raidModifiers(run, playerHp: true);

  /// [raidModifiersFor], with the player's hit points left out of what
  /// conditions read unless [playerHp]: max hit points are read from these,
  /// so they can't depend on them.
  RaidPlayerModifiers _raidModifiers(RaidRun? run, {required bool playerHp}) {
    final phase = run?.phase;
    return RaidPlayerModifiers.of(
      registries,
      shop,
      player: run?.player,
      style: run == null ? null : raidAttackStyle(run),
      picks: run?.playerModifiers ?? const [],
      effects: run == null
          ? EffectContributions.none
          : EffectContributions.of(
              run.effects.player,
              registries.combatEffects,
            ),
      context: run != null && phase is RaidFighting
          ? () => raidConditionContext(
              this,
              run,
              phase.golbin,
              playerHp: playerHp ? raidPlayerHp(run) : null,
              playerMaxHp: playerHp ? raidPlayerMaxHp(run) : null,
              golbinHp: phase.golbinHp,
              golbinMaxHp: golbinStats(run, phase.golbin).maxHitpoints,
            )
          : null,
    );
  }

  /// Remembers [difficulty] for the next raid.
  GlobalState selectRaidDifficulty(RaidDifficulty difficulty) =>
      copyWith(golbinRaid: golbinRaid.copyWith(selectedDifficulty: difficulty));

  /// Starts a raid on the selected difficulty with the starting kit
  /// (RaidPlayer.setEquipmentToDefault). Difficulties with modifier picks
  /// open with them (RaidManager.preStartRaid).
  GlobalState startRaid(Random random) {
    if (golbinRaid.run != null) throw StateError('A raid is in progress');
    final data = registries.golbinRaid;
    final modifiers = raidModifiers;
    var player = RaidPlayer(
      prayer: PrayerState(points: modifiers.golbinRaidStartingPrayerPoints),
    );
    final weapon = _defaultWeapon(modifiers);
    if (weapon != null) player = player.equip(weapon);
    final ammo = data.startingAmmo;
    if (ammo != null) player = player.equip(ammo.item, quantity: ammo.count);
    final food = data.startingFood;
    if (food != null) player = player.withFood(ItemStack(food, count: 10));
    for (final rune in data.startingRunes) {
      player = player.addingRunes(
        rune.item.id,
        rune.count + modifiers.golbinRaidStartingRuneCount,
      );
    }
    final difficulty = golbinRaid.selectedDifficulty;
    final run = RaidRun(
      difficulty: difficulty,
      player: player,
      phase: const RaidSpawning(0),
    );
    return _withRun(
      difficulty.positiveModifierCount + difficulty.negativeModifierCount > 0
          ? run.copyWith(
              phase: _modifierPick(
                random,
                positive: difficulty.positiveModifierCount,
                negative: difficulty.negativeModifierCount,
              ),
            )
          : _nextSpawn(run),
    );
  }

  /// Takes offer [index] of the modifier pick in progress
  /// (RaidManager.selectRandomModifier).
  GlobalState pickRaidModifier(int index, Random random) {
    final run = _requireRun();
    final phase = run.phase;
    if (phase is! RaidChoosingModifier) {
      throw StateError('No modifier pick in progress');
    }
    final offer = phase.offers[index];
    var next = offer.toGolbins
        ? run.copyWith(
            golbinModifiers: [...run.golbinModifiers, offer.modifier],
          )
        : run.copyWith(
            playerModifiers: [...run.playerModifiers, offer.modifier],
          );
    final positive = phase.isPositive
        ? phase.positivePicksLeft - 1
        : phase.positivePicksLeft;
    final negative = phase.isPositive
        ? phase.negativePicksLeft
        : phase.negativePicksLeft - 1;
    if (positive > 0 || negative > 0) {
      next = next.copyWith(
        phase: _modifierPick(random, positive: positive, negative: negative),
      );
    } else if (run.wave == 0 && run.kills == 0) {
      next = _nextSpawn(next);
    } else {
      next = next.copyWith(phase: const RaidChoosingCategory());
    }
    return _withRun(next);
  }

  /// The item categories offered between waves, passives only on every
  /// fifth wave once the passive slot is unlocked
  /// (RaidManager.fireCategorySelectModal).
  List<RaidItemCategory> raidCategories() {
    final run = _requireRun();
    final passives =
        raidModifiers.golbinRaidPassiveSlotUnlocked > 0 &&
        run.wave >= 5 &&
        run.wave % 5 == 0;
    return [
      for (final category in RaidItemCategory.values)
        if (category != RaidItemCategory.passives || passives) category,
    ];
  }

  /// Rolls offers from [category] (RaidManager.setEquipmentSelection).
  /// Passives are rerolled at once rather than offered
  /// (RaidManager.rerollPassiveCallback).
  GlobalState chooseRaidCategory(RaidItemCategory category, Random random) {
    final run = _requireRun();
    if (run.phase is! RaidChoosingCategory) {
      throw StateError('Not choosing a category');
    }
    if (!raidCategories().contains(category)) {
      throw StateError('$category is not offered now');
    }
    final offers = _rollOffers(run, category, random);
    if (category == RaidItemCategory.passives) {
      final player = offers.isEmpty
          ? run.player
          : run.player.equip(offers.first.item, slot: EquipmentSlot.passive);
      return _withRun(_nextSpawn(run.copyWith(player: player)));
    }
    final hasTopUp =
        category == RaidItemCategory.ammo || category == RaidItemCategory.runes;
    return _withRun(
      run.copyWith(
        phase: RaidChoosingItem(
          category: category,
          offers: offers,
          topUp: hasTopUp ? _offerQuantity(run, category, random) : null,
        ),
      ),
    );
  }

  /// Takes item offer [index] (RaidManager.equipItemCallback,
  /// addRunesCallback, addFoodCallback), or with [index] null the top-up
  /// of held ammo or runes (addExistingRunesCallback), then moves on to
  /// the next wave.
  GlobalState takeRaidOffer(int? index) {
    final run = _requireRun();
    final phase = run.phase;
    if (phase is! RaidChoosingItem) throw StateError('No item offer');
    var player = run.player;
    if (index == null) {
      final topUp = phase.topUp;
      if (topUp == null) throw StateError('${phase.category} has no top-up');
      if (phase.category == RaidItemCategory.runes) {
        player = player.addingToEveryRune(topUp);
      } else if (player.gear[EquipmentSlot.quiver] case final ammo?) {
        player = player.equip(ammo, quantity: topUp);
      }
    } else {
      final offer = phase.offers[index];
      player = switch (phase.category) {
        RaidItemCategory.food => player.withFood(
          ItemStack(offer.item, count: offer.quantity),
        ),
        RaidItemCategory.runes => player.addingRunes(
          offer.item.id,
          offer.quantity,
        ),
        _ => player.equip(
          offer.item,
          quantity: offer.quantity,
          altAttackIds: offer.altAttackIds,
        ),
      };
    }
    return _withRun(_nextSpawn(run.copyWith(player: player)));
  }

  /// Passes on the offers and moves on (RaidManager.selectNothingCallback).
  GlobalState skipRaidOffer() {
    final run = _requireRun();
    if (!run.isChoosing || run.phase is RaidChoosingModifier) {
      throw StateError('No item choice to skip');
    }
    return _withRun(_nextSpawn(run));
  }

  /// Raid Coins skipping the current wave costs (RaidManager.waveSkipCost).
  int get raidWaveSkipCost => RaidRules.waveSkipCost(
    _requireRun().wave,
    skipCostPercent: raidModifiers.golbinRaidWaveSkipCost,
  );

  /// Pays [raidWaveSkipCost] to end the wave at once (RaidManager.skipWave).
  GlobalState skipRaidWave() {
    final run = _requireRun();
    if (run.isChoosing) throw StateError('Cannot skip while choosing');
    final cost = raidWaveSkipCost;
    if (currency(Currency.raidCoins) < cost) {
      throw StateError('Not enough Raid Coins');
    }
    return addCurrency(Currency.raidCoins, -cost)._withRun(_completeWave(run));
  }

  /// Ends the raid by fleeing, paying its Raid Coins (RaidManager.stop).
  GlobalState fleeRaid() => _endRaid(_requireRun(), died: false);

  /// Chooses [style] for the raid player's attacks with its combat type,
  /// this raid and later ones.
  GlobalState setRaidAttackStyle(AttackStyle style) => copyWith(
    golbinRaid: golbinRaid.copyWith(
      attackStyles: {...golbinRaid.attackStyles, style.combatType: style},
    ),
  );

  /// Chooses [spell] for the raid player's magic attacks, this raid and
  /// later ones.
  GlobalState setRaidAttackSpell(AttackSpell spell) =>
      copyWith(golbinRaid: golbinRaid.copyWith(attackSpellId: spell.id));

  /// The style the raid player attacks with in [run].
  AttackStyle raidAttackStyle(RaidRun run) =>
      golbinRaid.attackStyleFor(run.player.combatType);

  /// The raid player's combat levels on the current wave
  /// (RaidPlayer.getSkillLevel).
  MonsterLevels raidPlayerLevels(int wave) {
    final level = RaidRules.playerLevel(wave);
    return MonsterLevels(
      hitpoints: RaidRules.playerHitpointsLevel(wave),
      attack: level,
      strength: level,
      defense: level,
      ranged: level,
      magic: level,
    );
  }

  /// The raid player's maximum hit points.
  int raidPlayerMaxHp(RaidRun run) => applyMaxHpModifiers(
    numberMultiplier * RaidRules.playerHitpointsLevel(run.wave),
    _raidModifiers(run, playerHp: false),
    numberMultiplier: numberMultiplier,
  );

  /// The raid player's current hit points.
  int raidPlayerHp(RaidRun run) =>
      max(0, raidPlayerMaxHp(run) - run.player.health.lostHp);

  /// The standard spells the raid player can cast on [run]'s wave, weakest
  /// first.
  List<AttackSpell> raidCastableSpells(RaidRun run) {
    final magicLevel = RaidRules.playerLevel(run.wave);
    return [
      for (final spell in registries.spells.attackSpells)
        if (spell.spellbookId == _standardSpellbook &&
            spell.level <= magicLevel &&
            spell.requirements.isEmpty &&
            (spell.requiredItemId == null || run.wears(spell.requiredItemId!)))
          spell,
    ];
  }

  /// Whether the raid player's runes pay for one cast of [spell].
  bool raidCanAffordSpell(RaidRun run, AttackSpell spell) =>
      _hasRunes(run.player, _runeCost(run.player, spell, raidModifiers));

  /// The spell the raid player's magic attacks cast: the chosen one while
  /// castable, else the strongest standard spell the held runes pay for,
  /// else the first castable.
  AttackSpell? raidAttackSpell(RaidRun run) {
    final castable = raidCastableSpells(run);
    if (castable.isEmpty) return null;
    final chosen = golbinRaid.attackSpellId;
    for (final spell in castable) {
      if (spell.id == chosen) return spell;
    }
    final modifiers = raidModifiersFor(run);
    for (final spell in castable.reversed) {
      if (_hasRunes(run.player, _runeCost(run.player, spell, modifiers))) {
        return spell;
      }
    }
    return castable.first;
  }

  /// The raid player's stats against the current golbin.
  PlayerCombatStats raidPlayerStats(RaidRun run) {
    final modifiers = raidModifiersFor(run);
    final isMagic = run.player.combatType == CombatType.magic;
    return PlayerCombatStats.compute(
      levels: raidPlayerLevels(run.wave),
      attackStyle: raidAttackStyle(run),
      bonuses: modifiers,
      numberMultiplier: numberMultiplier,
      attackSpell: isMagic ? raidAttackSpell(run) : null,
      magicDamageBonus: isMagic
          ? playerMagicDamageBonus(run.player.weapon, modifiers)
          : 0,
      attackIntervalScale: 0.5,
    );
  }

  /// [golbin]'s stats in [run], with the difficulty's scaling, the picks
  /// given to golbins and its passives' modifiers.
  MonsterCombatStats golbinStats(RaidRun run, Golbin golbin) {
    final passives = golbinModifiers(run, golbin);
    num modifier(String name) {
      var total = passives(name) + run.golbinPickTotal(name);
      // Golbin.modifyAttackInterval halves the interval.
      if (name == 'halveAttackInterval') total += 1;
      return total;
    }

    final difficulty = run.difficulty;
    return MonsterCombatStats.withModifiers(
      _golbinAction(run, golbin),
      modifier,
      numberMultiplier: numberMultiplier,
      scale: EnemyStatScale(
        accuracy: 1 + difficulty.enemyAccuracyPercent / 100,
        maxHit: 1 + difficulty.enemyMaxHitPercent / 100,
        evasion: 1 + difficulty.enemyEvasionPercent / 100,
        maxHitpoints: 1 + difficulty.enemyHpPercent / 100,
      ),
      standardMagicMaxHit: true,
    );
  }

  /// [golbin]'s modifiers from its passives and its active effects.
  MonsterModifiers golbinModifiers(RaidRun run, Golbin golbin) {
    final registry = registries.combatEffects;
    return MonsterModifiers([
      for (final id in golbin.passiveIds) registry.passive(id),
    ], effects: EffectContributions.of(run.effects.monster, registry));
  }

  /// [golbin]'s maximum hit points (Golbin.modifyMaxHP): its
  /// [golbinStats]' with the difficulty's scaling, its passives and the
  /// golbin picks.
  int golbinMaxHp(RaidRun run, Golbin golbin) =>
      golbinStats(run, golbin).maxHitpoints;

  /// Advances the raid [ticks]: spawns and fights until the raid waits on
  /// a choice or ends.
  GlobalState advanceRaid(int ticks, Random random) {
    var state = this;
    var left = ticks;
    while (left > 0) {
      final run = state.golbinRaid.run;
      if (run == null || run.isChoosing) break;
      final (next, used) = state._step(run, left, random);
      state = next;
      left -= used;
    }
    return state;
  }

  /// Opens a Golbin Crate: buys it, then unlocks a random crate item not
  /// yet owned (RaidManager.openGolbinCrate). Returns the item unlocked.
  (GlobalState, Item?) openGolbinCrate(Random random) {
    final crate = registries.shop.all.firstWhere(
      (purchase) => purchase.contains.lootBox,
      orElse: () => throw StateError('No Golbin Crate in the shop'),
    );
    final owned = golbinRaid.ownedCrateItems;
    final rolled = RaidRules.rollCrateItem(
      random,
      registries.golbinRaid.crateItems,
      (crateItem) => owned.contains(crateItem.item.id),
    );
    if (rolled == null) throw StateError('Every crate item is owned');
    final bought = purchaseShopItem(crate.id);
    return (
      bought.copyWith(
        golbinRaid: bought.golbinRaid.copyWith(
          ownedCrateItems: {...owned, rolled.item.id},
        ),
      ),
      rolled.item,
    );
  }

  /// Whether the raid shop's Prayer unlock is bought
  /// (RaidPlayer.prayerUnlocked).
  bool get raidPrayerUnlocked => raidModifiers.golbinRaidPrayerUnlocked > 0;

  /// The raid player's Prayer level (RaidPlayer.getSkillLevel).
  int get raidPrayerLevel =>
      RaidRules.playerPrayerLevel(raidModifiers.golbinRaidPrayerLevel);

  /// Why the raid player can't turn [prayer] on, or null if it can.
  PrayerBlocker? raidPrayerBlocker(Prayer prayer) {
    if (!raidPrayerUnlocked) return PrayerBlocker.raidLocked;
    return _requireRun().player.prayer.blockerFor(
      prayer,
      level: raidPrayerLevel,
      costs: PrayerCosts.fromModifiers(raidModifiers),
      prayers: registries.prayers,
    );
  }

  /// Turns the raid player's [prayer] off if it's on, otherwise on. Throws
  /// if it can't be turned on; check [raidPrayerBlocker] first.
  GlobalState toggleRaidPrayer(Prayer prayer) {
    final player = _requireRun().player;
    if (player.prayer.isActive(prayer.id)) {
      return _withRaidPrayer(player.prayer.deactivate(prayer.id));
    }
    final blocker = raidPrayerBlocker(prayer);
    if (blocker != null) {
      throw StateError("Can't activate ${prayer.name}: ${blocker.message}");
    }
    return _withRaidPrayer(player.prayer.activate(prayer.id));
  }

  /// Turns every raid prayer off.
  GlobalState deactivateRaidPrayers() =>
      _withRaidPrayer(_requireRun().player.prayer.deactivateAll());

  /// Turns back on the raid prayers that were last on, as far as the rules
  /// allow.
  GlobalState restoreRaidPrayers() {
    if (!raidPrayerUnlocked) return this;
    return _withRaidPrayer(
      _requireRun().player.prayer.restoreLast(
        level: raidPrayerLevel,
        costs: PrayerCosts.fromModifiers(raidModifiers),
        prayers: registries.prayers,
      ),
    );
  }

  // --- Internals ---

  GlobalState _withRaidPrayer(PrayerState prayer) {
    final run = _requireRun();
    return _withRun(run.copyWith(player: run.player.withPrayer(prayer)));
  }

  /// [player] after paying its prayers' costs for [trigger]
  /// (Player.consumePrayerPoints).
  RaidPlayer _drainPrayer(
    RaidPlayer player,
    PrayerTrigger trigger,
    Random random,
  ) {
    final prayer = player.prayer;
    if (!prayer.hasActive) return player;
    final drained = prayer.drain(
      trigger,
      prayers: registries.prayers,
      costs: PrayerCosts.fromModifiers(raidModifiers),
      random: random,
    );
    return identical(drained, prayer) ? player : player.withPrayer(drained);
  }

  RaidRun _requireRun() =>
      golbinRaid.run ?? (throw StateError('No raid in progress'));

  GlobalState _withRun(RaidRun? run) =>
      copyWith(golbinRaid: golbinRaid.withRun(run));

  Item? _defaultWeapon(ModifierAccessors modifiers) {
    final weapons = registries.golbinRaid.startingWeapons;
    if (weapons.isEmpty) return null;
    return weapons[min(modifiers.golbinRaidStartingWeapon, weapons.length - 1)];
  }

  RaidChoosingModifier _modifierPick(
    Random random, {
    required int positive,
    required int negative,
  }) {
    final isPositive = positive > 0;
    final choices = [...registries.golbinRaid.modifierChoices]..shuffle(random);
    return RaidChoosingModifier(
      offers: [
        for (final choice in choices.take(3))
          RaidModifierOffer(
            RaidModifier(
              choice.name,
              choice.baseValue * (1 + random.nextInt(5)),
            ),
            // Positive picks give the player benefits and golbins
            // drawbacks; negative picks the reverse.
            toGolbins: choice.isHarmful == isPositive,
          ),
      ],
      positivePicksLeft: positive,
      negativePicksLeft: negative,
    );
  }

  int _offerQuantity(RaidRun run, RaidItemCategory category, Random random) {
    final modifiers = raidModifiers;
    return RaidRules.rollOfferQuantity(
      random,
      category,
      run.wave,
      maximumPercent: switch (category) {
        RaidItemCategory.ammo => modifiers.golbinRaidMaximumAmmo,
        RaidItemCategory.runes => modifiers.golbinRaidMaximumRunes,
        _ => 0,
      },
      minimumFood: modifiers.golbinRaidMinimumFood,
    );
  }

  /// Distinct offers from [category]'s pool, skipping equipped items
  /// (RaidManager.getItemChoices).
  List<RaidItemOffer> _rollOffers(
    RaidRun run,
    RaidItemCategory category,
    Random random,
  ) {
    final pool =
        registries.golbinRaid
            .offerPool(
              category,
              bracket: RaidRules.waveBracket(run.wave),
              ownedCrateItems: golbinRaid.ownedCrateItems,
            )
            .where((item) => !run.player.hasEquipped(item))
            .toSet()
            .toList()
          ..shuffle(random);
    return [
      for (final item in pool.take(category.offerCount))
        RaidItemOffer(
          item,
          _offerQuantity(run, category, random),
          altAttackIds: _rollAltAttacks(item, random),
        ),
    ];
  }

  /// The random special attacks an offer of [item] comes with, or none
  /// (RaidManager.getItemChoices and equipItemCallback): equipment with
  /// specials is an alt offer [RaidRules.altAttackChance] percent of the
  /// time, and always for the Mystery Wand, which gets two.
  List<MelvorId> _rollAltAttacks(Item item, Random random) {
    final pool = registries.golbinRaid.specialAttackIds;
    if (!item.isEquippable || item.specialAttacks.isEmpty || pool.isEmpty) {
      return const [];
    }
    final isWand = item.id == _mysteryWand;
    if (!isWand && random.nextInt(100) >= RaidRules.altAttackChance) {
      return const [];
    }
    return [
      for (var i = 0; i < (isWand ? 2 : 1); i++)
        pool[random.nextInt(pool.length)],
    ];
  }

  /// [run] waiting for its next golbin.
  RaidRun _nextSpawn(RaidRun run) => run.copyWith(
    phase: RaidSpawning(
      calculateMonsterSpawnTicks(
        raidModifiers.flatMonsterRespawnInterval,
        base: _raidSpawnInterval,
      ),
    ),
  );

  /// [run] with its wave complete: prayer points, then a modifier pick on
  /// every tenth wave or else an item choice (RaidManager.loadNextEnemy).
  RaidRun _completeWave(RaidRun run) {
    final wave = run.wave + 1;
    final modifiers = raidModifiers;
    var player = run.player;
    if (modifiers.golbinRaidPrayerUnlocked > 0) {
      player = player.withPrayer(
        player.prayer.addPoints(
          RaidRules.prayerPointsPerWave(
            modifiers.golbinRaidPrayerPointsPerWave,
          ),
        ),
      );
    }
    final positive = run.difficulty.positiveModifierCount;
    final next = run.copyWith(wave: wave, waveProgress: 0, player: player);
    if (wave % 10 == 0 && positive > 0) {
      return next.copyWith(
        phase: _modifierPick(
          Random(Object.hash(wave, run.kills, run.ticks)),
          positive: positive,
          negative: run.difficulty.negativeModifierCount,
        ),
      );
    }
    return next.copyWith(phase: const RaidChoosingCategory());
  }

  /// Ends [run], paying its Raid Coins and recording it
  /// (RaidManager.stop and recordRaidHistory).
  GlobalState _endRaid(RaidRun run, {required bool died}) {
    final coins = RaidRules.coinsEarned(run.wave, run.difficulty);
    final entry = RaidHistoryEntry(
      difficulty: run.difficulty,
      wavesCompleted: run.wave,
      kills: run.kills,
      coinsEarned: coins,
      ticks: run.ticks,
      died: died,
      gear: run.gearIds,
    );
    final history = [...golbinRaid.history, entry];
    final raid = golbinRaid
        .copyWith(
          history: history.sublist(
            max(0, history.length - GolbinRaidState.historyLength),
          ),
        )
        .withRun(null);
    final paid = coins > 0 ? addCurrency(Currency.raidCoins, coins) : this;
    return paid.copyWith(
      golbinRaid: raid,
      statistics: paid.statistics.recordingRaid(
        kills: run.kills,
        waves: run.wave,
        ticks: run.ticks,
        coins: coins,
        died: died,
      ),
    );
  }

  /// Runs the next event of [run] within [ticks]: returns the new state and
  /// the ticks used.
  (GlobalState, int) _step(RaidRun run, int ticks, Random random) {
    final phase = run.phase;
    return switch (phase) {
      RaidSpawning() => _stepSpawn(run, phase, ticks, random),
      RaidFighting() => _stepFight(run, phase, ticks, random),
      _ => (this, ticks),
    };
  }

  (GlobalState, int) _stepSpawn(
    RaidRun run,
    RaidSpawning phase,
    int ticks,
    Random random,
  ) {
    if (ticks < phase.ticks) {
      return (
        _withRun(
          run.copyWith(
            phase: RaidSpawning(phase.ticks - ticks),
            ticks: run.ticks + ticks,
            player: _regen(run, ticks, random),
          ),
        ),
        ticks,
      );
    }
    final isBoss = RaidRules.isBoss(run.wave, run.waveProgress);
    final golbin = _rollGolbin(run, isBoss: isBoss, random: random);
    var player = _regen(run, phase.ticks, random);
    if (run.waveProgress == 0) {
      player = player.withHealth(player.health.heal(numberMultiplier));
    }
    final spawned = run.copyWith(
      player: player,
      ticks: run.ticks + phase.ticks,
    );
    final round = RaidRound(
      this,
      spawned,
      golbin,
      golbinHp: golbinMaxHp(spawned, golbin),
      random: random,
    );
    final golbinHp = round.startFight(round.golbin.maxHitpoints);
    return (
      _withRun(
        round.finish().copyWith(
          phase: RaidFighting(
            golbin: golbin,
            golbinHp: golbinHp,
            playerTicks: attackIntervalTicks(round.player.stats.attackSpeed),
            golbinTicks: attackIntervalTicks(round.golbin.stats.attackSpeed),
            // Enemy.setStatsFromMonster starts the regen timer on spawn.
            regen: MonsterRegenState.start(round.golbin.modifier),
          ),
        ),
      ),
      phase.ticks,
    );
  }

  Golbin _rollGolbin(
    RaidRun run, {
    required bool isBoss,
    required Random random,
  }) {
    int level({bool hitpoints = false}) => RaidRules.rollGolbinLevel(
      random,
      run.wave,
      isBoss: isBoss,
      hitpoints: hitpoints,
    );
    final levels = MonsterLevels(
      hitpoints: level(hitpoints: true),
      attack: level(),
      strength: level(),
      defense: level(),
      ranged: level(),
      magic: level(),
    );
    const attackTypes = [AttackType.melee, AttackType.ranged, AttackType.magic];
    final attackType = attackTypes[random.nextInt(attackTypes.length)];
    final passives = registries.golbinRaid.golbinPassiveIds;
    final trait = _golbinTraits[random.nextInt(_golbinTraits.length)];
    return Golbin(
      name: isBoss ? 'The $trait Golbin Chief' : 'The $trait Golbin',
      levels: levels,
      attackType: attackType,
      isBoss: isBoss,
      passiveIds: [
        if (passives.isNotEmpty && random.nextInt(100) < 50)
          passives[random.nextInt(passives.length)],
      ],
    );
  }

  /// [run]'s player after [ticks] of hit point regeneration, paying its
  /// prayers' regeneration costs for each heal. While [fighting] a golbin
  /// with more average evasion, `hpRegenWhenEnemyHasMoreEvasion` adds to
  /// the regeneration (Player.regen).
  RaidPlayer _regen(RaidRun run, int ticks, Random random, {Golbin? fighting}) {
    final player = run.player;
    if (player.health.isFullHealth) return player;
    final modifiers = raidModifiersFor(run);
    final stats = raidPlayerStats(run);
    final result = applyHpRegenTicks(
      player.health,
      raidPlayerMaxHp(run),
      ticks,
      params: HpRegenParams.fromModifiers(
        modifiers,
        attackType: player.combatType,
        maxHit: stats.maxHit,
        numberMultiplier: numberMultiplier,
        enemyHasMoreEvasion:
            fighting != null &&
            modifiers.hpRegenWhenEnemyHasMoreEvasion > 0 &&
            stats.averageEvasion < golbinStats(run, fighting).averageEvasion,
      ),
    );
    var healed = player.withHealth(result.state);
    for (var i = 0; i < result.heals && healed.prayer.hasActive; i++) {
      healed = _drainPrayer(healed, PrayerTrigger.regen, random);
    }
    return healed;
  }

  (GlobalState, int) _stepFight(
    RaidRun run,
    RaidFighting fight,
    int ticks,
    Random random,
  ) {
    // The next event: an attack or an effect timer (a DoT proc).
    final effectTicks = run.effects.ticksUntilNextTimer;
    var next = min(fight.playerTicks, fight.golbinTicks);
    if (effectTicks != null) next = min(next, effectTicks);
    var regen = fight.regen;
    if (regen != null) next = min(next, regen.ticksRemaining);
    if (ticks < next) {
      return (
        _withRun(
          run.copyWith(
            player: _regen(run, ticks, random, fighting: fight.golbin),
            ticks: run.ticks + ticks,
            effects: run.effects.elapse(ticks),
            phase: fight.copyWith(
              playerTicks: fight.playerTicks - ticks,
              golbinTicks: fight.golbinTicks - ticks,
              regen: regen?.elapse(ticks),
            ),
          ),
        ),
        ticks,
      );
    }
    // Effect timers fire first.
    final timersDue = effectTicks != null && effectTicks <= next;
    final golbin = fight.golbin;
    final round = RaidRound(
      this,
      run.copyWith(
        player: _regen(run, next, random, fighting: fight.golbin),
        ticks: run.ticks + next,
        effects: timersDue ? run.effects : run.effects.elapse(next),
      ),
      golbin,
      golbinHp: fight.golbinHp,
      random: random,
    );
    var golbinHp = fight.golbinHp;
    if (timersDue) {
      golbinHp = round.run(
        golbinHp,
        (battle) => battle.advanceTimers(next),
        always: true,
      );
    }
    // The golbin regenerates on its own timer (Enemy.regen).
    if (regen != null) {
      (hp: golbinHp, :regen) = regen.advance(
        next,
        round.golbin.modifier,
        hp: golbinHp,
        maxHp: round.golbin.maxHitpoints,
        numberMultiplier: numberMultiplier,
      );
    }
    var playerTicks = fight.playerTicks - next;
    var golbinTicks = fight.golbinTicks - next;
    final triangle = CombatTriangle.getModifiers(
      run.player.combatType,
      golbin.attackType,
      type: run.difficulty.combatTriangle,
    );

    var attacks = fight.attacks;
    if (playerTicks <= 0 && golbinHp > 0) {
      final turn = _playerTurn(round, triangle, random, golbinHp, attacks);
      golbinHp = turn.golbinHp;
      attacks = turn.attacks;
      regen = regen?.afterHit(
        turn.damage,
        round.golbin.modifier('regenPerDamageTaken'),
      );
      playerTicks = turn.continues
          ? hitIntervalTicks(turn.attack)
          : attackIntervalTicks(raidPlayerStats(round.raid).attackSpeed);
    }

    if (golbinHp > 0 && golbinTicks <= 0) {
      golbinHp = _golbinTurn(round, triangle, random, golbinHp);
      golbinTicks = attackIntervalTicks(round.golbin.stats.attackSpeed);
    }

    if (golbinHp <= 0) {
      round.endFight(golbinHp);
      final current = round.finish();
      final waveProgress = current.waveProgress + 1;
      final killed = current.copyWith(
        kills: current.kills + 1,
        waveProgress: waveProgress,
      );
      return (
        _withRun(
          waveProgress >= killed.waveLength
              ? _completeWave(killed)
              : _nextSpawn(killed),
        )._rewardGolbinPet(killed.kills),
        next,
      );
    }

    final current = round.finish();
    if (raidPlayerHp(current) <= 0) {
      return (_endRaid(current, died: true), next);
    }

    // An interrupted turn (a stun) starts the attack timer over and ends a
    // multi-hit special attack.
    if (round.battle.wasInterrupted(CombatSide.player)) {
      playerTicks = attackIntervalTicks(round.player.stats.attackSpeed);
      attacks = attacks.withSide(CombatSide.player, attacks.player?.stopped);
    }
    if (round.battle.wasInterrupted(CombatSide.monster)) {
      golbinTicks = attackIntervalTicks(round.golbin.stats.attackSpeed);
    }

    return (
      _withRun(
        current.copyWith(
          phase: fight.copyWith(
            golbinHp: golbinHp,
            playerTicks: playerTicks,
            golbinTicks: golbinTicks,
            attacks: attacks,
            regen: regen,
          ),
        ),
      ),
      next,
    );
  }

  /// Unlocks the Golbin's kill pet once its kills, with the raid's
  /// [raidKills] so far, reach the pet's (BaseManager.onEnemyDeath counts
  /// raid golbins toward it).
  GlobalState _rewardGolbinPet(int raidKills) {
    final pet = registries.combat
        .monsterById(Statistics.golbinMonsterId)
        .killPet;
    if (pet == null || unlockedPets.contains(pet.petId)) return this;
    final kills =
        statistics.killPetCount(Statistics.golbinMonsterId) + raidKills;
    if (kills < pet.kills) return this;
    return copyWith(unlockedPets: {...unlockedPets, pet.petId});
  }

  /// The raid player's turn: an attack unless an effect stops it
  /// (`cantAttack`, a stun), with its effect hooks, then the turn's end
  /// once the attack has made all its hits. The attack is the next hit of
  /// a special under way, else one picked from the raid gear's specials
  /// (Character.queueNextAction).
  ({
    int golbinHp,
    CombatAttacksState attacks,
    SpecialAttack attack,
    bool continues,
    int damage,
  })
  _playerTurn(
    RaidRound round,
    CombatTriangleModifiers triangle,
    Random random,
    int golbinHp,
    CombatAttacksState attacks,
  ) {
    const player = CombatSide.player;
    var hp = golbinHp;
    var nextAttacks = attacks;
    var continues = false;
    var damage = 0;
    final canAttack = round.player.modifier('cantAttack') <= 0;
    final (:attack, hit: hitIndex) = canAttack
        ? nextAttack(
            side: player,
            progress: attacks.player,
            selection: raidAttackSelection(round.raid),
            cantSpecialAttack: round.player.modifier('cantSpecialAttack') > 0,
            effects: round.battle.state,
            registry: registries.combatEffects,
            roll: random.nextDouble,
          )
        : (attack: SpecialAttack.normal, hit: 0);
    if (canAttack) {
      hp = round.beforeAttack(player, hp, attack: attack);
      final first = hitIndex == 0 || (attacks.player?.hitsLanded ?? 0) == 0;
      final result = _playerAttack(
        round,
        triangle,
        random,
        attack: attack,
        hitIndex: hitIndex,
        firstLanding: first,
        golbinHp: hp,
      );
      if (result == null) {
        nextAttacks = attacks.withSide(player, null);
      } else {
        hp -= result.damage;
        damage = result.damage;
        hp = result.hit
            ? round.onHit(
                player,
                hp,
                damage: result.damage,
                first: first,
                attack: attack,
              )
            : round.onMiss(player, hp);
        hp = round.afterAttack(player, hp, damage: result.damage);
        final selfDamage = round.attackSelfDamage(
          player,
          attacks.player,
          hitpoints: round.playerHp,
          hitIndex: hitIndex,
          landed: result.hit,
        );
        if (selfDamage > 0) round.playerHp -= selfDamage;
        (nextAttacks, continues) = round.afterHit(
          attacks,
          player,
          attack,
          hitIndex: hitIndex,
          landed: result.hit,
        );
        if (!continues) hp = round.consumeEffect(player, attack, hp);
      }
    } else {
      nextAttacks = attacks.withSide(player, null);
    }
    if (!continues) hp = round.endTurn(player, hp);
    return (
      golbinHp: hp,
      attacks: nextAttacks,
      attack: attack,
      continues: continues,
      damage: damage,
    );
  }

  /// The raid player's attacks: the casting spell's special, else the
  /// specials of the gear worn, alt offers' in place of their items' own
  /// (RaidPlayer.getSlotAttacks).
  AttackSelection raidAttackSelection(RaidRun run) {
    final player = run.player;
    final combatType = player.combatType;
    final spellAttackId = combatType == CombatType.magic
        ? raidAttackSpell(run)?.specialAttackId
        : null;
    final cached = _selectionCache;
    if (cached != null &&
        identical(cached.gear, player.gear) &&
        identical(cached.alt, player.altAttacks) &&
        cached.combatType == combatType &&
        cached.spell == spellAttackId &&
        identical(cached.registry, registries.combatEffects)) {
      return cached.selection;
    }
    final selection = gearAttackSelection(
      gear: player.gear,
      altAttacks: player.altAttacks,
      combatType: combatType,
      spellAttackId: spellAttackId,
      registry: registries.combatEffects,
    );
    _selectionCache = (
      gear: player.gear,
      alt: player.altAttacks,
      combatType: combatType,
      spell: spellAttackId,
      registry: registries.combatEffects,
      selection: selection,
    );
    return selection;
  }

  /// The golbin's turn, like [_playerTurn], then auto-eat. Returns the
  /// golbin's hit points.
  int _golbinTurn(
    RaidRound round,
    CombatTriangleModifiers triangle,
    Random random,
    int golbinHp,
  ) {
    const golbin = CombatSide.monster;
    var hp = golbinHp;
    if (round.golbin.modifier('cantAttack') <= 0) {
      hp = round.beforeAttack(golbin, hp);
      final attack = _golbinAttack(round, triangle, random, golbinHp: hp);
      hp = min(round.golbin.maxHitpoints, hp + attack.healed);
      hp -= attack.reflected;
      hp = attack.hit
          ? round.onHit(golbin, hp, damage: attack.damage, first: true)
          : round.onMiss(golbin, hp);
      hp = round.afterAttack(golbin, hp, damage: attack.damage);
      // Prayers are paid for after each golbin attack, hit or miss.
      round.raid = round.raid.copyWith(
        player: _drainPrayer(
          round.raid.player,
          PrayerTrigger.enemyAttack,
          random,
        ),
      );
    }
    hp = round.endTurn(golbin, hp);
    round.raid = round.raid.copyWith(
      player: _autoEat(round.raid, raidModifiersFor(round.raid), random),
    );
    return hp;
  }

  /// Hit [hitIndex] of [attack] by the raid player in [round]: pays runes
  /// or ammo on the first hit (and runes every hit for attacks that use
  /// them per hit), falling back to the default weapon when it can't
  /// (RaidPlayer.onMagicAttackFailure and onRangedAttackFailure), then
  /// rolls the hit. Returns whether it hit and the damage, or null when it
  /// couldn't attack. When [firstLanding] (no earlier hit of the attack
  /// landed), a hit that lands is reflected (Character.attack).
  ({bool hit, int damage})? _playerAttack(
    RaidRound round,
    CombatTriangleModifiers triangle,
    Random random, {
    required SpecialAttack attack,
    required int hitIndex,
    required bool firstLanding,
    required int golbinHp,
  }) {
    final run = round.raid;
    final golbin = round.golbin;
    final modifiers = raidModifiersFor(run);
    var player = run.player;
    final firstHit = hitIndex == 0;
    switch (player.combatType) {
      case CombatType.magic when firstHit || attack.usesRunesPerProc:
        final spell = raidAttackSpell(run);
        final spellCost = spell == null
            ? null
            : _runeCost(player, spell, modifiers);
        final cost = spellCost == null
            ? null
            : {
                ...spellCost,
                for (final MapEntry(:key, :value) in attack.extraRunes.entries)
                  key: (spellCost[key] ?? 0) + value,
              };
        if (cost == null || !_hasRunes(player, cost)) {
          round.raid = run.copyWith(
            player: _withDefaultWeapon(player, modifiers),
          );
          return null;
        }
        if (!rollRunePreservation(modifiers, random)) {
          player = player.spendingRunes(cost);
        }
      case CombatType.ranged when firstHit:
        final ammo = player.gear[EquipmentSlot.quiver];
        final weapon = player.weapon;
        if (weapon?.ammoTypeRequired != null &&
            (!weapon!.canFire(ammo) || player.quiverCount <= 0)) {
          round.raid = run.copyWith(
            player: _withDefaultWeapon(player, modifiers),
          );
          return null;
        }
        if (ammo != null && !rollAmmoPreservation(modifiers, random)) {
          player = player.spendingAmmo();
        }
      case CombatType.melee || CombatType.magic || CombatType.ranged:
        break;
    }
    final stats = round.player.stats;
    final target = golbin.stats;
    final hitChance = attack.cantMissWith(stats.accuracy)
        ? 1.0
        : CombatCalculator.withAttackRolls(
            playerHitChance(
              stats,
              golbin,
              target,
              player.combatType,
              monsterHp: golbinHp,
            ),
            modifiers.attackRolls,
          );
    // Prayers are paid for after the attack, so they help it: once per
    // attack, or every hit for attacks that use prayer points per hit.
    round.raid = run.copyWith(
      player: firstHit || attack.usesPrayerPointsPerProc
          ? _drainPrayer(player, PrayerTrigger.playerAttack, random)
          : player,
    );
    if (!CombatCalculator.rollHit(random, hitChance)) {
      return (hit: false, damage: 0);
    }
    // Character.getFlatAttackDamageBonus, before the crit roll. The raid
    // casts only standard spells, which allow damage modifiers.
    final rolled = rollCrit(
      (attack.isNormal
              ? stats.rollDamage(random)
              : round.rollAttackDamage(
                  CombatSide.player,
                  attack,
                  hitIndex,
                  golbinHp,
                )) +
          CombatCalculator.flatAttackDamageBonus(
            modifiers.getModifier,
            targetHp: max(0, golbinHp),
            targetMaxHp: golbin.maxHitpoints,
            selfMaxHp: round.player.maxHitpoints,
            numberMultiplier: numberMultiplier,
          ).floor(),
      modifier: modifiers.getModifier,
      combatType: player.combatType,
      random: random,
    );
    final damage = CombatCalculator.playerHitDamage(
      rolled,
      triangle: triangle,
      target: target,
      damageDealtPercent: modifiers.damageDealt,
      damageModifierPercent:
          round.playerDamageModifier(modifiers) +
          round.situationalDamageModifier(
            CombatSide.player,
            monsterHp: golbinHp,
          ),
      dragonBreathDamage: attack.isDragonbreath
          ? golbin.modifier('dragonBreathDamage')
          : 0,
    );
    // Character.lifesteal: the player's lifesteal plus the attack's.
    final healed = CombatCalculator.attackLifesteal(
      modifiers.getModifier,
      player.combatType,
      min(damage, max(0, golbinHp)),
      targetHp: golbinHp,
      targetCursed: round.battle.hasGroup(
        CombatSide.monster,
        EffectGroupIds.curse,
      ),
      attackLifesteal: attack.lifesteal,
    );
    if (healed > 0) {
      final health = round.raid.player.health;
      round.raid = round.raid.copyWith(
        player: round.raid.player.withHealth(health.heal(healed)),
      );
    }
    if (firstLanding) {
      final reflected = monsterReflect(
        golbin,
        damage: damage,
        rawDamage: rolled,
        playerResistance: stats.damageReduction,
        playerHp: round.playerHp,
        random: random,
        numberMultiplier: numberMultiplier,
      );
      if (reflected > 0) {
        round.raid = round.raid.copyWith(
          player: _damagePlayer(round.raid.player, reflected, modifiers),
        );
      }
    }
    return (hit: true, damage: damage);
  }

  /// The golbin's attack on the raid player in [round]. Returns whether it
  /// hit, the damage dealt, the damage reflected back and what the golbin
  /// healed by lifesteal.
  ({bool hit, int damage, int reflected, int healed}) _golbinAttack(
    RaidRound round,
    CombatTriangleModifiers triangle,
    Random random, {
    required int golbinHp,
  }) {
    final run = round.raid;
    final golbin = round.golbin;
    final modifiers = raidModifiersFor(run);
    final stats = golbin.stats;
    final playerStats = round.player.stats;
    final attackType = golbin.golbin.attackType;
    // Protection prayers and dodgeChance work against golbins too.
    final hitChance = monsterHitChanceAgainstPlayer(
      modifiers,
      attackType,
      evasionHitChance: () =>
          CombatCalculator.monsterHitChance(stats, playerStats, attackType),
    );
    if (!CombatCalculator.rollHit(random, hitChance)) {
      return (hit: false, damage: 0, reflected: 0, healed: 0);
    }
    final playerHp = round.playerHp;
    final damage = CombatCalculator.enemyHitDamage(
      rollCrit(
        stats.rollDamage(random) +
            CombatCalculator.flatAttackDamageBonus(
              golbin.modifier,
              targetHp: playerHp,
              targetMaxHp: round.player.maxHitpoints,
              selfMaxHp: golbin.maxHitpoints,
              numberMultiplier: numberMultiplier,
            ).floor(),
        modifier: golbin.modifier,
        combatType: attackType.combatType,
        random: random,
      ),
      damageDealtPercent: golbin.modifier('damageDealt'),
      damageModifierPercent: round.situationalDamageModifier(
        CombatSide.monster,
        monsterHp: golbinHp,
      ),
      resistance: playerStats.damageReductionAgainst(attackType),
      resistanceCap: playerStats.resistanceCap / 100,
      triangle: triangle,
      defender: modifiers,
    );
    final healed = CombatCalculator.attackLifesteal(
      golbin.modifier,
      attackType.combatType,
      min(damage, playerHp),
      targetHp: playerHp,
      targetCursed: round.battle.hasGroup(
        CombatSide.player,
        EffectGroupIds.curse,
      ),
    );
    final hurt = _damagePlayer(
      run.player,
      damage,
      modifiers,
      regenPerDamageTaken: modifiers.regenPerDamageTaken,
    );
    // Player.onBeingHit: points for every hit taken.
    round.raid = run.copyWith(
      player: hurt.withPrayer(
        hurt.prayer
            .addPoints(max(0, modifiers.flatPrayerPointsWhenHit))
            .addSoulPoints(max(0, modifiers.flatSoulPointsWhenHit)),
      ),
    );
    final reflected = CombatCalculator.reflectDamage(
      modifiers,
      numberMultiplier: numberMultiplier,
      damageTaken: damage,
      triangle: triangle,
      damageDealtPercent: modifiers.damageDealt,
      damageModifierPercent:
          round.playerDamageModifier(modifiers) +
          round.situationalDamageModifier(
            CombatSide.player,
            monsterHp: golbinHp,
          ),
      resistance: playerStats.damageReductionAgainst(attackType),
      enemyHp: golbinHp,
      random: random,
    );
    return (hit: true, damage: damage, reflected: reflected, healed: healed);
  }

  /// Player.damage on the raid player: [damage] off its hitpoints, then
  /// `damageTakenAddedAsPrayerPoints`. Only an attack's hit buffers
  /// [regenPerDamageTaken] (Character.attack).
  RaidPlayer _damagePlayer(
    RaidPlayer player,
    int damage,
    ModifierAccessors modifiers, {
    num regenPerDamageTaken = 0,
  }) => player
      .withHealth(
        player.health.takeDamage(
          damage,
          regenPerDamageTaken: regenPerDamageTaken,
        ),
      )
      .withPrayer(
        player.prayer.addPoints(
          CombatCalculator.prayerPointsForDamageTaken(
            damage,
            modifiers.damageTakenAddedAsPrayerPoints,
            numberMultiplier: numberMultiplier,
          ),
        ),
      );

  /// Eats food below the auto-eat threshold up to its limit (Player.
  /// autoEat); the raid player always has auto-eat. It eats every bite it
  /// needs at once, and one foodPreservationChance roll keeps all of them.
  RaidPlayer _autoEat(RaidRun run, ModifierAccessors modifiers, Random random) {
    var player = run.player;
    final maxHp = raidPlayerMaxHp(run);
    int hp() => maxHp - player.health.lostHp;
    if (!autoEatTriggers(modifiers, hp: hp(), maxHp: maxHp)) return player;
    final target = autoEatTargetHp(modifiers, maxHp);
    while (hp() < target) {
      final food = player.food;
      if (food == null) break;
      final heal = foodHealAmount(
        food.item,
        modifiers,
        registries.cooking,
        numberMultiplier: numberMultiplier,
        efficiency: modifiers.autoEatEfficiency,
      );
      if (heal <= 0) break;
      final bites = autoEatBites(
        hp: hp(),
        targetHp: target,
        heal: heal,
        available: food.count,
      );
      final eaten = rollFoodPreservation(modifiers, random)
          ? player
          : player.eating(bites);
      player = eaten.withHealth(player.health.heal(heal * bites));
    }
    return player;
  }

  RaidPlayer _withDefaultWeapon(
    RaidPlayer player,
    ModifierAccessors modifiers,
  ) {
    final weapon = _defaultWeapon(modifiers);
    return weapon == null ? player : player.equip(weapon);
  }

  Map<MelvorId, int> _runeCost(
    RaidPlayer player,
    AttackSpell spell,
    ModifierAccessors modifiers,
  ) => spellRuneCost(
    spell,
    modifiers,
    provided: runesProvidedByGear(
      player.gear,
      modifiers,
      providesStats: (slot) =>
          registries.equipmentSlots[slot]?.providesEquipStats ?? true,
    ),
  );

  bool _hasRunes(RaidPlayer player, Map<MelvorId, int> cost) => cost.entries
      .every((entry) => (player.runes[entry.key] ?? 0) >= entry.value);

  /// A [CombatAction] standing in for [golbin], so its stats come from the
  /// monster formulas (Golbin.getStats).
  CombatAction _golbinAction(RaidRun run, Golbin golbin) {
    final bonus = RaidRules.golbinStatBonus(run.wave, isBoss: golbin.isBoss);
    return CombatAction(
      id: ActionId(Skill.combat.id, const MelvorId('melvorTemp:RaidGolbin')),
      name: golbin.name,
      levels: golbin.levels,
      attackType: golbin.attackType,
      attackSpeed: RaidRules.golbinAttackIntervalMs / 1000,
      lootChance: 0,
      minGpDrop: 0,
      maxGpDrop: 0,
      isBoss: golbin.isBoss,
      canSlayer: false,
      equipmentStats: EquipmentStats({
        'stabAttackBonus': bonus,
        'meleeStrengthBonus': bonus,
        'meleeDefenceBonus': bonus,
        'rangedAttackBonus': bonus,
        'rangedStrengthBonus': bonus,
        'rangedDefenceBonus': bonus,
        'magicAttackBonus': bonus,
        'magicDamageBonus': bonus,
        if (golbin.isBoss) 'damageReduction': RaidRules.bossResistance,
      }),
    );
  }
}
