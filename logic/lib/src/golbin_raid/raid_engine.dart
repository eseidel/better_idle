/// Golbin Raid's rules in motion: starting a raid, its choices, and its
/// fights, which resolve attacks with the main combat engine's formulas.
///
/// A raid advances only through [GolbinRaid.advanceRaid], which the raid
/// screen calls while it is open. Offline catch-up never advances a raid,
/// as in Melvor, where the raid runs only while it is on screen.
library;

import 'dart:math';

import 'package:logic/src/action_state.dart' show calculateMonsterSpawnTicks;
import 'package:logic/src/combat_magic.dart';
import 'package:logic/src/combat_stats.dart';
import 'package:logic/src/consume_ticks.dart'
    show HpRegenParams, applyHpRegenTicks;
import 'package:logic/src/data/action_id.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/combat_spells.dart';
import 'package:logic/src/data/currency.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/prayer.dart';
import 'package:logic/src/data/registries.dart';
import 'package:logic/src/food_healing.dart';
import 'package:logic/src/golbin_raid/raid_data.dart';
import 'package:logic/src/golbin_raid/raid_rules.dart';
import 'package:logic/src/golbin_raid/raid_state.dart';
import 'package:logic/src/prayer_state.dart';
import 'package:logic/src/state.dart';
import 'package:logic/src/tick.dart';
import 'package:logic/src/types/equipment_slot.dart';
import 'package:logic/src/types/inventory.dart';
import 'package:logic/src/types/modifier.dart';
import 'package:logic/src/types/modifier_names.dart';
import 'package:logic/src/types/modifier_table.dart';
import 'package:logic/src/types/statistics.dart';

/// The raid player's modifiers: raid shop upgrades, the raid's fixed
/// auto-eat modifiers, the run's picks, the gear worn and the prayers on
/// (RaidPlayer.computeModifiers).
class RaidPlayerModifiers with ModifierAccessors {
  RaidPlayerModifiers._(this._table);

  /// The modifiers for [player] attacking with [style] in a raid with
  /// [picks]; outside a raid, pass none of them for the shop's upgrades
  /// alone.
  factory RaidPlayerModifiers.of(
    Registries registries,
    ShopState shop, {
    RaidPlayer? player,
    AttackStyle? style,
    List<RaidModifier> picks = const [],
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
        identical(cached.prayers, prayers)) {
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

  @override
  num getModifier(
    String name, {
    MelvorId? skillId,
    MelvorId? actionId,
    MelvorId? itemId,
    MelvorId? categoryId,
    MelvorId? currencyId,
    Set<MelvorId>? subcategoryIds,
  }) => _table.sum(
    name,
    ModifierQuery(
      skillId: skillId,
      actionId: actionId,
      itemId: itemId,
      categoryId: categoryId,
      currencyId: currencyId,
      subcategoryIds: subcategoryIds ?? const {},
    ),
  );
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

/// Hit points a new wave's first spawn heals (RaidManager.spawnEnemy).
const _waveHeal = 10;

/// Golbin Raid on the game state.
extension GolbinRaid on GlobalState {
  /// The raid player's modifiers for the run in progress, or the shop's
  /// raid upgrades alone between raids.
  RaidPlayerModifiers get raidModifiers {
    final run = golbinRaid.run;
    return RaidPlayerModifiers.of(
      registries,
      shop,
      player: run?.player,
      style: run == null ? null : raidAttackStyle(run),
      picks: run?.playerModifiers ?? const [],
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
        _ => player.equip(offer.item, quantity: offer.quantity),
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
    RaidRules.playerHitpointsLevel(run.wave) * 10,
    raidModifiers,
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
    final modifiers = raidModifiers;
    for (final spell in castable.reversed) {
      if (_hasRunes(run.player, _runeCost(run.player, spell, modifiers))) {
        return spell;
      }
    }
    return castable.first;
  }

  /// The raid player's stats against the current golbin.
  PlayerCombatStats raidPlayerStats(RaidRun run) {
    final modifiers = raidModifiers;
    final isMagic = run.player.combatType == CombatType.magic;
    return PlayerCombatStats.compute(
      levels: raidPlayerLevels(run.wave),
      attackStyle: raidAttackStyle(run),
      bonuses: modifiers,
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
    final passives = MonsterModifiers([
      for (final id in golbin.passiveIds) registries.combatEffects.passive(id),
    ]);
    num modifier(String name) {
      var total = passives(name);
      for (final pick in run.golbinModifiers) {
        if (pick.name == name) total += pick.value;
      }
      // Golbin.modifyAttackInterval halves the interval.
      if (name == 'halveAttackInterval') total += 1;
      return total;
    }

    final difficulty = run.difficulty;
    return MonsterCombatStats.withModifiers(
      _golbinAction(run, golbin),
      modifier,
      scale: EnemyStatScale(
        accuracy: 1 + difficulty.enemyAccuracyPercent / 100,
        maxHit: 1 + difficulty.enemyMaxHitPercent / 100,
        evasion: 1 + difficulty.enemyEvasionPercent / 100,
      ),
      standardMagicMaxHit: true,
    );
  }

  /// [golbin]'s maximum hit points (Golbin.modifyMaxHP).
  int golbinMaxHp(RaidRun run, Golbin golbin) {
    var hp =
        golbin.levels.hitpoints *
        10 *
        (1 + run.difficulty.enemyHpPercent / 100);
    for (final pick in run.golbinModifiers) {
      if (pick.name == 'maxHitpoints') hp *= 1 + pick.value / 100;
    }
    return max(1, hp.floor());
  }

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
        RaidItemOffer(item, _offerQuantity(run, category, random)),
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
      player = player.withHealth(player.health.heal(_waveHeal));
    }
    final spawned = run.copyWith(
      player: player,
      ticks: run.ticks + phase.ticks,
    );
    final playerStats = raidPlayerStats(spawned);
    final golbinStats = this.golbinStats(spawned, golbin);
    return (
      _withRun(
        spawned.copyWith(
          phase: RaidFighting(
            golbin: golbin,
            golbinHp: golbinMaxHp(spawned, golbin),
            playerTicks: secondsToTicks(playerStats.attackSpeed),
            golbinTicks: secondsToTicks(golbinStats.attackSpeed),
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
  /// prayers' regeneration costs for each heal.
  RaidPlayer _regen(RaidRun run, int ticks, Random random) {
    final player = run.player;
    if (player.health.isFullHealth) return player;
    final stats = raidPlayerStats(run);
    final result = applyHpRegenTicks(
      player.health,
      raidPlayerMaxHp(run),
      ticks,
      params: HpRegenParams.fromModifiers(
        raidModifiers,
        attackType: player.combatType,
        maxHit: stats.maxHit,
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
    final next = min(fight.playerTicks, fight.golbinTicks);
    if (ticks < next) {
      return (
        _withRun(
          run.copyWith(
            player: _regen(run, ticks, random),
            ticks: run.ticks + ticks,
            phase: fight.copyWith(
              playerTicks: fight.playerTicks - ticks,
              golbinTicks: fight.golbinTicks - ticks,
            ),
          ),
        ),
        ticks,
      );
    }
    var current = run.copyWith(
      player: _regen(run, next, random),
      ticks: run.ticks + next,
    );
    var golbinHp = fight.golbinHp;
    var playerTicks = fight.playerTicks - next;
    var golbinTicks = fight.golbinTicks - next;
    final golbin = fight.golbin;
    final triangle = CombatTriangle.getModifiers(
      current.player.combatType,
      golbin.attackType,
      type: current.difficulty.combatTriangle,
    );

    if (playerTicks <= 0) {
      final (player, damage) = _playerAttack(current, golbin, triangle, random);
      current = current.copyWith(player: player);
      golbinHp -= damage;
      playerTicks = secondsToTicks(raidPlayerStats(current).attackSpeed);
    }

    if (golbinHp <= 0) {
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

    if (golbinTicks <= 0) {
      final (player, reflected) = _golbinAttack(
        current,
        golbin,
        triangle,
        random,
        golbinHp: golbinHp,
      );
      current = current.copyWith(player: player);
      golbinHp -= reflected;
      golbinTicks = secondsToTicks(golbinStats(current, golbin).attackSpeed);
      if (raidPlayerHp(current) <= 0) {
        return (_endRaid(current, died: true), next);
      }
    }

    return (
      _withRun(
        current.copyWith(
          phase: fight.copyWith(
            golbinHp: golbinHp,
            playerTicks: playerTicks,
            golbinTicks: golbinTicks,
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

  /// The raid player's attack: pays runes or ammo, falling back to the
  /// default weapon when it can't (RaidPlayer.onMagicAttackFailure and
  /// onRangedAttackFailure), then rolls the hit. Returns the player and
  /// the damage dealt.
  (RaidPlayer, int) _playerAttack(
    RaidRun run,
    Golbin golbin,
    CombatTriangleModifiers triangle,
    Random random,
  ) {
    final modifiers = raidModifiers;
    var player = run.player;
    switch (player.combatType) {
      case CombatType.magic:
        final spell = raidAttackSpell(run);
        final cost = spell == null ? null : _runeCost(player, spell, modifiers);
        if (cost == null || !_hasRunes(player, cost)) {
          return (_withDefaultWeapon(player, modifiers), 0);
        }
        if (!rollRunePreservation(modifiers, random)) {
          player = player.spendingRunes(cost);
        }
      case CombatType.ranged:
        final ammo = player.gear[EquipmentSlot.quiver];
        final required = player.weapon?.ammoTypeRequired;
        if (required != null &&
            (ammo == null ||
                ammo.ammoType != required ||
                player.quiverCount <= 0)) {
          return (_withDefaultWeapon(player, modifiers), 0);
        }
        final preserve = modifiers.ammoPreservationChance.clamp(0, 80);
        if (ammo != null && random.nextInt(100) >= preserve) {
          player = player.spendingAmmo();
        }
      case CombatType.melee:
        break;
    }
    final attacking = run.copyWith(player: player);
    final stats = raidPlayerStats(attacking);
    final target = golbinStats(attacking, golbin);
    final evasionType = switch (player.combatType) {
      CombatType.melee => AttackType.melee,
      CombatType.ranged => AttackType.ranged,
      CombatType.magic => AttackType.magic,
    };
    final hitChance = CombatCalculator.withAttackRolls(
      CombatCalculator.playerHitChance(stats, target, evasionType),
      modifiers.attackRolls,
    );
    // Prayers are paid for after the attack, so they help it.
    final paid = _drainPrayer(player, PrayerTrigger.playerAttack, random);
    if (!CombatCalculator.rollHit(random, hitChance)) return (paid, 0);
    final damage = CombatCalculator.playerHitDamage(
      stats.rollDamage(random),
      triangle: triangle,
      target: target,
      damageDealtPercent: modifiers.totalDamageDealtModifier(
        isBoss: golbin.isBoss,
        isFightingSlayerTask: false,
        // The raid has no selected area (BaseManager.areaModQuery).
        areaCategoryId: null,
      ),
    );
    return (paid, damage);
  }

  /// [golbin]'s attack on the raid player, then auto-eat. Returns the
  /// player and the damage reflected back.
  (RaidPlayer, int) _golbinAttack(
    RaidRun run,
    Golbin golbin,
    CombatTriangleModifiers triangle,
    Random random, {
    required int golbinHp,
  }) {
    final modifiers = raidModifiers;
    final stats = golbinStats(run, golbin);
    final playerStats = raidPlayerStats(run);
    var player = run.player;
    var reflected = 0;
    final hitChance = CombatCalculator.monsterHitChance(
      stats,
      playerStats,
      golbin.attackType,
    );
    if (CombatCalculator.rollHit(random, hitChance)) {
      var golbinDamageDealt = 0;
      for (final pick in run.golbinModifiers) {
        if (pick.name == 'damageDealt') golbinDamageDealt += pick.value.toInt();
      }
      final damage = CombatCalculator.enemyHitDamage(
        stats.rollDamage(random),
        damageDealtPercent: golbinDamageDealt,
        resistance: playerStats.damageReductionAgainst(golbin.attackType),
        triangle: triangle,
        defender: modifiers,
      );
      player = player.withHealth(player.health.takeDamage(damage));
      reflected = CombatCalculator.reflectDamage(
        modifiers,
        damageTaken: damage,
        triangle: triangle,
        damageDealtPercent: modifiers.totalDamageDealtModifier(
          isBoss: golbin.isBoss,
          isFightingSlayerTask: false,
          areaCategoryId: null,
        ),
        resistance: playerStats.damageReductionAgainst(golbin.attackType),
        enemyHp: golbinHp,
        random: random,
      );
    }
    // Prayers are paid for after each golbin attack, hit or miss.
    player = _drainPrayer(player, PrayerTrigger.enemyAttack, random);
    return (_autoEat(run.copyWith(player: player), modifiers), reflected);
  }

  /// Eats food below the auto-eat threshold up to its limit (Player.
  /// autoEat); the raid player always has auto-eat.
  RaidPlayer _autoEat(RaidRun run, ModifierAccessors modifiers) {
    var player = run.player;
    final maxHp = raidPlayerMaxHp(run);
    int hp() => maxHp - player.health.lostHp;
    if (hp() >= (maxHp * modifiers.autoEatThreshold / 100).ceil()) {
      return player;
    }
    final target = (maxHp * modifiers.autoEatHPLimit / 100).ceil();
    while (hp() < target) {
      final food = player.food;
      if (food == null) break;
      final heal = foodHealAmount(
        food.item,
        modifiers,
        registries.cooking,
        efficiency: modifiers.autoEatEfficiency,
      );
      if (heal <= 0) break;
      player = player.eatingOne().withHealth(player.health.heal(heal));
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
