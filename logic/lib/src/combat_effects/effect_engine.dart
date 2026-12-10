/// Runs combat effects: applies them, raises combat events to their
/// behaviors, fires their timers, and freezes the result back into a
/// [CombatEffectsState].
///
/// The rules come from Melvor's `character.js` (`applyCombatEffect`,
/// `processEffectApplicator`, `removeCombatEffect`) and `combatEffects.js`
/// (`ActiveCombatEffect`, the behavior classes). See
/// `logic/doc/combat_effects.md`.
library;

import 'dart:math';

import 'package:logic/src/combat_effects/effects_state.dart';
import 'package:logic/src/combat_effects/merged_applicator.dart';
import 'package:logic/src/data/combat_effects/combat_effect.dart';
import 'package:logic/src/data/combat_effects/combat_effect_registry.dart';
import 'package:logic/src/data/combat_effects/expression.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/tick.dart';
import 'package:logic/src/types/conditional_modifier.dart';

/// What the engine needs to read about a combatant. Built by the combat
/// loop from player or monster stats; values are fixed for one battle.
abstract interface class CombatantView {
  /// Maximum hitpoints.
  int get maxHitpoints;

  /// Whether the combatant is a boss monster.
  bool get isBoss;

  /// Total of modifier [name], counting entries scoped to any of
  /// [effectGroups] (for `effectImmunity` and `effectIgnoreChance`).
  num modifier(String name, {Set<MelvorId> effectGroups = const {}});

  /// A combat stat by Melvor's name: `maxHit`, `minHit`, `accuracy`,
  /// `maxHitpoints`, `attackInterval`, `damageReduction`, `evasion.melee`,
  /// ... Unknown names read as 0.
  num stat(String name);

  /// A combat level by Melvor's skill name (`Hitpoints`, `Magic`, ...).
  num level(String skill);

  /// An abyssal level by Melvor's skill name (`Corruption`, ...); 0 for one
  /// the combatant doesn't have (`Character.abyssalLevels`).
  num abyssalLevel(String skill);

  /// Percent of the opponent's damage this combatant resists.
  num get resistance;

  /// Applies this combatant's outgoing damage modifiers to [damage]
  /// (Character.applyDamageModifiers).
  num applyDamageModifiers(num damage);

  /// Whether this combatant is immune to everything its opponent does
  /// (attack-type immunity), which also blocks the opponent's effects.
  bool get isImmuneToOpponent;
}

/// The effects of [count] different corruptions for [side] to take
/// (`CorruptionEffectTable.getApplicators`).
typedef CorruptionDraw =
    List<MelvorId> Function(CombatSide side, int count, Random random);

/// Where an application came from, carried into the new effect.
typedef EffectSource = ({
  EffectSourceKind kind,
  num damageDealt,
  num damageTaken,
});

/// One instance of effect damage: `holder` took `amount` from an effect
/// `source` applied. `damageType` is the DoT's type (`Poison`, `Burn`),
/// null for other effect damage; `dealt` is the damage before the Burn
/// bonus, what the DamageCharacter behavior pays currency on.
typedef EffectDamage = ({
  CombatSide holder,
  CombatSide source,
  String? damageType,
  num dealt,
  int amount,
});

/// A source with no damage attached.
const EffectSource otherSource = (
  kind: EffectSourceKind.other,
  damageDealt: 0,
  damageTaken: 0,
);

/// A mutable working copy of both combatants' effects for one combat event.
///
/// Create one, drive it with [raise], [applyEffect], [processApplicators]
/// and [advanceTimers], then read [hp], [wasInterrupted] and [state].
/// Behaviors run synchronously and may trigger more behaviors, as in
/// Melvor. A dispatch runs to completion on a snapshot of the handlers, so
/// a behavior removing its own effect does not stop later behaviors for the
/// same event (Melvor's `mitt` emitter copies its handler list too).
class EffectBattle {
  EffectBattle({
    required this.registry,
    required this.random,
    required CombatEffectsState state,
    required CombatantView player,
    required CombatantView monster,
    required int playerHp,
    required int monsterHp,
    required this.numberMultiplier,
    int monsterBarrier = 0,
    bool Function(CombatSide holder, ModifierCondition condition)?
    conditionHolds,
    this.onDamage,
    this.drawCorruptions,
  }) : _initial = state,
       _views = [player, monster],
       _hp = [playerHp, monsterHp],
       _barrier = [0, monsterBarrier],
       _conditionHolds = conditionHolds ?? ((_, _) => false) {
    for (final side in CombatSide.values) {
      _live[side.index] = [
        for (final active in state[side].effects)
          _LiveEffect.fromState(registry.effect(active.effectId), side, active),
      ];
    }
  }

  final CombatEffectRegistry registry;
  final Random random;

  /// The game mode's number multiplier (`GlobalState.numberMultiplier`):
  /// internal hit points per displayed one, which scales effect damage.
  final int numberMultiplier;

  /// Called with each instance of effect damage, after it is taken
  /// (Character.damage's per-hit work, such as the player's
  /// `damageTakenAddedAsPrayerPoints`, and the DamageCharacter behavior's
  /// `currencyGainPerPoisonDamage`).
  final void Function(EffectDamage damage)? onDamage;

  /// Picks the corruptions an `ApplyCorruption` behavior applies; without
  /// it, nothing corrupts.
  final CorruptionDraw? drawCorruptions;
  final CombatEffectsState _initial;
  final List<CombatantView> _views;
  final List<int> _hp;
  final List<int> _barrier;

  /// Whether a condition holds for the applicator's holder. Applicator
  /// conditions name characters relative to the holder: `Player` is the
  /// holder itself and `Enemy` its target
  /// (`Character.checkEffectApplicatorCondition`, character.js).
  final bool Function(CombatSide holder, ModifierCondition condition)
  _conditionHolds;
  final List<List<_LiveEffect>> _live = [[], []];
  final List<bool> _interrupted = [false, false];
  final List<bool> _modifiersChanged = [false, false];
  final List<bool> _changed = [false, false];

  /// Current hitpoints of [side].
  int hp(CombatSide side) => _hp[side.index];

  /// Sets [side]'s hitpoints, after the combat loop changed them (an attack
  /// landed between effect events).
  void setHp(CombatSide side, int hp) => _hp[side.index] = hp;

  /// [side]'s barrier left (Atlas of Discovery). While it is above 0 the
  /// side takes no hitpoint damage and the opponent's effects land only if
  /// they bypass barrier (Character.isBarrierActive). A view's
  /// `maxBarrier` stat caps it.
  int barrier(CombatSide side) => _barrier[side.index];

  /// Sets [side]'s barrier, after the combat loop changed it.
  void setBarrier(CombatSide side, int barrier) =>
      _barrier[side.index] = barrier;

  /// Whether an effect interrupted [side]'s turn (its attack timer should
  /// restart).
  bool wasInterrupted(CombatSide side) => _interrupted[side.index];

  /// Whether [side]'s effect modifiers may have changed, so stats derived
  /// from them need recomputing.
  bool modifiersChanged(CombatSide side) => _modifiersChanged[side.index];

  /// The view of [side].
  CombatantView view(CombatSide side) => _views[side.index];

  /// Whether [side] has an active effect in [group] (Character.isCursed
  /// and its siblings).
  bool hasGroup(CombatSide side, MelvorId group) => _live[side.index].any(
    (effect) => effect.def.effectGroups.contains(group),
  );

  /// How many effects of [group] are active on [side]
  /// (`Character.activeEffectGroups`, as `debuffCount` reads it).
  int effectCountInGroup(CombatSide side, MelvorId group) => _live[side.index]
      .where((effect) => effect.def.effectGroups.contains(group))
      .length;

  /// Effect groups active on [side].
  Set<MelvorId> activeGroups(CombatSide side) => {
    for (final effect in _live[side.index]) ...effect.def.effectGroups,
  };

  /// The effects as they stand now. Unchanged sides keep their original
  /// instance so memoized contributions stay valid.
  CombatEffectsState get state {
    CombatantEffects side(CombatSide side) => _changed[side.index]
        ? CombatantEffects([
            for (final effect in _live[side.index]) effect.freeze(),
          ])
        : _initial[side];
    final player = side(CombatSide.player);
    final monster = side(CombatSide.monster);
    if (identical(player, _initial.player) &&
        identical(monster, _initial.monster)) {
      return _initial;
    }
    return CombatEffectsState(player: player, monster: monster);
  }

  /// Moves every timer [ticks] closer, firing those that reach zero:
  /// the player's first, each side in application order.
  void advanceTimers(Tick ticks) {
    if (ticks <= 0) return;
    final due = <(_LiveEffect, String)>[];
    for (final side in CombatSide.values) {
      for (final effect in _live[side.index]) {
        if (effect.timers.isEmpty) continue;
        _changed[side.index] = true;
        for (final name in effect.timers.keys.toList()) {
          final left = effect.timers[name]! - ticks;
          effect.timers[name] = left;
          if (left <= 0) due.add((effect, name));
        }
      }
    }
    for (final (effect, name) in due) {
      if (effect.removed || (effect.timers[name] ?? 1) > 0) continue;
      effect.timers.remove(name);
      _dispatch(effect, EffectEvent.timerFired, name: name);
    }
  }

  /// Raises a combat [event] that happened to [side]: its effects' matching
  /// behaviors run. [EffectEvent.endOfTurn] also runs the opponent's
  /// effects that count the holder's target's turns.
  void raise(CombatSide side, EffectEvent event) {
    for (final effect in [..._live[side.index]]) {
      _dispatch(effect, event);
    }
    if (event == EffectEvent.endOfTurn) {
      for (final effect in [..._live[side.opponent.index]]) {
        _dispatch(effect, EffectEvent.targetEndOfTurn);
      }
    }
  }

  /// The player's equipment changed; [isEquipped] says whether an item is
  /// now worn. Matching `EquipmentChanged` behaviors run on both sides.
  void equipmentChanged(bool Function(MelvorId item) isEquipped) {
    bool matches(EffectTrigger trigger) =>
        trigger.isEquipped.every(isEquipped) &&
        !trigger.isNotEquipped.any(isEquipped);
    for (final side in CombatSide.values) {
      for (final effect in [..._live[side.index]]) {
        _dispatch(effect, EffectEvent.equipmentChanged, matches: matches);
      }
    }
  }

  /// The player paid prayer points for one prayer, an unholy one if
  /// [isUnholy]. Matching `PrayerPointUse` behaviors run on both sides
  /// (the Unholy Mark, on the enemy, loses a stack).
  void prayerPointsUsed({required bool isUnholy}) {
    bool matches(EffectTrigger trigger) =>
        trigger.isUnholy == null || trigger.isUnholy == isUnholy;
    for (final side in CombatSide.values) {
      for (final effect in [..._live[side.index]]) {
        _dispatch(effect, EffectEvent.prayerPointUse, matches: matches);
      }
    }
  }

  /// Ends the fight: `EndOfFight` behaviors run on both sides.
  void endFight() {
    raise(CombatSide.player, EffectEvent.endOfFight);
    raise(CombatSide.monster, EffectEvent.endOfFight);
  }

  /// Tries each of [applicators] as [by] (processEffectApplicator), with
  /// chances scaled by [chanceMultiplier].
  void processApplicators(
    CombatSide by,
    Iterable<EffectApplicator> applicators, {
    EffectSource source = otherSource,
    num chanceMultiplier = 1,
  }) {
    for (final applicator in applicators) {
      processApplicator(
        by,
        applicator,
        source: source,
        chanceMultiplier: chanceMultiplier,
      );
    }
  }

  /// Tries one applicator as [by].
  void processApplicator(
    CombatSide by,
    EffectApplicator applicator, {
    EffectSource source = otherSource,
    num chanceMultiplier = 1,
  }) {
    final condition = applicator.condition;
    final chance = condition == null || _holds(by, condition, source)
        ? applicator.chance * chanceMultiplier
        : 0;
    if (chance < 100 && !_rollPercent(chance)) return;
    _land(by, applicator, source);
  }

  /// Tries [merged] as [by]: one roll at the sum of its chances whose
  /// conditions hold (CombatEffectApplicator.getChance).
  void processMerged(
    CombatSide by,
    MergedApplicator merged, {
    EffectSource source = otherSource,
  }) {
    num chance = 0;
    for (final (chance: part, :condition) in merged.chances) {
      if (condition == null || _holds(by, condition, source)) chance += part;
    }
    if (chance < 100 && !_rollPercent(chance)) return;
    _land(by, merged.applicator, source);
  }

  /// Whether an applicator's [condition] holds for [by], applying it on
  /// the hit described by [source]
  /// (Character.checkEffectApplicatorCondition).
  bool _holds(
    CombatSide by,
    ApplicatorCondition condition,
    EffectSource source,
  ) {
    return switch (condition) {
      AllApplicatorConditions(:final conditions) => conditions.every(
        (c) => _holds(by, c, source),
      ),
      AnyApplicatorCondition(:final conditions) => conditions.any(
        (c) => _holds(by, c, source),
      ),
      HitDamageCondition(:final damage, :final operator, :final threshold) =>
        operator.apply(switch (damage) {
              HitDamage.dealt => source.damageDealt,
              HitDamage.taken => source.damageTaken,
            }, threshold.evaluate(_Scope.character(this, by))) !=
            0,
      CharacterValueCondition(:final comparison) => comparison.holds(
        _Scope.character(this, by),
      ),
      ModifierApplicatorCondition(:final condition) => _conditionHolds(
        by,
        condition,
      ),
    };
  }

  /// Applies what [applicator] selects, after its chance has rolled.
  void _land(CombatSide by, EffectApplicator applicator, EffectSource source) {
    final selection = switch (applicator.selection) {
      final SingleEffect single => single,
      EffectTableRoll(:final tableId) => _rollTable(registry.table(tableId)),
    };
    final effect = registry.effect(selection.effectId);
    final target = applicator.targetOverride ?? effect.target;
    final to = target == EffectTarget.self ? by : by.opponent;
    // Effects aimed at an immune opponent, or at one behind a barrier
    // unless they bypass it, do not land (processEffectApplicator).
    if (to != by &&
        (view(to).isImmuneToOpponent ||
            (_barrier[to.index] > 0 && !applicator.bypassBarrier))) {
      return;
    }
    applyEffect(
      effect,
      to: to,
      by: by,
      source: source,
      initialParams: selection.initialParams,
    );
  }

  /// Applies [effect] to [to] (Character.applyCombatEffect).
  void applyEffect(
    CombatEffect effect, {
    required CombatSide to,
    required CombatSide by,
    EffectSource source = otherSource,
    Map<String, num> initialParams = const {},
  }) {
    final ignoreChance = _ignoreChance(to, effect);
    if (ignoreChance >= 100 || _rollPercent(ignoreChance)) return;
    final applicatorParams = {...effect.parameters, ...initialParams};
    final existing = _find(to, effect.id);
    if (existing != null) {
      _dispatch(
        existing,
        EffectEvent.effectReapplied,
        applicatorParams: applicatorParams,
      );
      return;
    }
    final active = activeGroups(to);
    if (effect.exclusiveGroups.any(active.contains)) return;
    final live = _LiveEffect(
      def: effect,
      holder: to,
      source: by,
      sourceKind: source.kind,
      damageDealt: source.damageDealt,
      damageTaken: source.damageTaken,
      parameters: applicatorParams,
    );
    _live[to.index].add(live);
    _changed[to.index] = true;
    _modifiersChanged[to.index] = true;
    _dispatch(
      live,
      EffectEvent.effectApplied,
      applicatorParams: applicatorParams,
    );
  }

  /// Removes the effect [effectId] from [side], if active.
  void removeEffect(CombatSide side, MelvorId effectId) {
    final effect = _find(side, effectId);
    if (effect != null) _remove(effect);
  }

  /// Removes every effect from [side] (on death).
  void removeAll(CombatSide side) {
    [..._live[side.index]].forEach(_remove);
  }

  /// The active effect [effectId] on [side]'s current value of parameter
  /// [name], or null if the effect is not active. Special attacks that
  /// consume an effect read its stacks this way.
  num? parameterOf(CombatSide side, MelvorId effectId, String name) =>
      _find(side, effectId)?.parameters[name];

  /// Rolls the sum of [damage] terms, read from [attacker] and its opponent
  /// (attacks.js `damageReducer`).
  num rollDamage(
    Iterable<DamageRoll> damage, {
    required CombatSide attacker,
    num damageDealt = 0,
    num damageTaken = 0,
  }) {
    num total = 0;
    for (final term in damage) {
      final character = term.character == DamageRollCharacter.attacker
          ? attacker
          : attacker.opponent;
      final max = _rollValue(
        character,
        term.maxRoll,
        term.maxPercent,
        damageDealt,
        damageTaken,
      );
      if (term.roll) {
        final minRoll = term.minRoll;
        final min = minRoll == null
            ? 0
            : _rollValue(
                character,
                minRoll,
                term.minPercent,
                damageDealt,
                damageTaken,
              );
        total += _rollInteger(min.floor(), max.floor());
      } else {
        total += max;
      }
    }
    return total;
  }

  // --- Internals ---------------------------------------------------------

  _LiveEffect? _find(CombatSide side, MelvorId effectId) {
    for (final effect in _live[side.index]) {
      if (effect.def.id == effectId) return effect;
    }
    return null;
  }

  void _remove(_LiveEffect effect) {
    if (effect.removed) return;
    effect.removed = true;
    _live[effect.holder.index].remove(effect);
    _changed[effect.holder.index] = true;
    _modifiersChanged[effect.holder.index] = true;
    _dispatch(effect, EffectEvent.effectRemoved);
  }

  /// Whether [side] has the effect [effectId] active.
  bool hasEffect(CombatSide side, MelvorId effectId) =>
      _find(side, effectId) != null;

  /// The percent chance [side] shrugs off [effect]
  /// (Character.getEffectIgnoreChance).
  num ignoreChance(CombatSide side, CombatEffect effect) =>
      _ignoreChance(side, effect);

  num _ignoreChance(CombatSide side, CombatEffect effect) {
    final holder = view(side);
    final groups = effect.effectGroups;
    if (holder.modifier('effectImmunity', effectGroups: groups) > 0) {
      return 100;
    }
    return holder.modifier('effectIgnoreChance', effectGroups: groups);
  }

  bool _rollPercent(num chance) => random.nextDouble() * 100 < chance;

  int _rollInteger(int min, int max) =>
      max <= min ? min : min + random.nextInt(max - min + 1);

  SingleEffect _rollTable(CombatEffectTable table) {
    var roll = random.nextInt(table.totalWeight);
    for (final row in table.rows) {
      roll -= row.weight;
      if (roll < 0) return row.effect;
    }
    return table.rows.last.effect;
  }

  /// Runs [effect]'s behaviors triggered by [event] (and [name], for
  /// named events).
  void _dispatch(
    _LiveEffect effect,
    EffectEvent event, {
    String? name,
    Map<String, num>? applicatorParams,
    bool Function(EffectTrigger trigger)? matches,
  }) {
    final scope = _Scope(this, effect, applicatorParams);
    for (final behavior in effect.def.behaviors) {
      for (final trigger in behavior.triggers) {
        if (trigger.event != event || trigger.name != name) continue;
        final condition = trigger.condition;
        if (condition != null && !condition.holds(scope)) continue;
        if (matches != null && !matches(trigger)) continue;
        final chance = behavior.chance;
        if (chance != null && !_rollPercent(chance.evaluate(scope))) continue;
        _execute(effect, behavior, scope);
      }
    }
  }

  void _execute(_LiveEffect effect, EffectBehavior behavior, _Scope scope) {
    final holder = effect.holder;
    switch (behavior) {
      case InterruptTurn():
        _interrupted[holder.index] = true;
      case ProcessApplicator(:final applicator):
        processApplicator(
          holder,
          applicator,
          source: (
            kind: EffectSourceKind.effect,
            damageDealt: 0,
            damageTaken: 0,
          ),
        );
      case RemoveEffect():
        _remove(effect);
      case ModifyStats(:final statGroup, :final value):
        _setStats(effect, statGroup, value.evaluate(scope));
      case ModifyParameter(:final parameter, :final value):
        _setParameter(effect, parameter, value.evaluate(scope));
      case DamageCharacter(:final value, :final damageType):
        _damage(effect, value.evaluate(scope), damageType);
      case HealCharacter(:final value):
        _heal(holder, value.evaluate(scope));
      case StartTimer(:final timer, :final intervalMs):
        effect.timers[timer] = effectIntervalTicks(intervalMs.evaluate(scope));
        _changed[holder.index] = true;
      case StopTimer(:final timer):
        effect.timers.remove(timer);
        _changed[holder.index] = true;
      // The unholy prayer multiplier is read from the active effects
      // (EffectContributions.prayerMultiplier), not stored.
      case UpdatePrayerModifiers():
        break;
      // Barrier Bleed and Barrier Burn (the DamageBarrier behavior): only the
      // barrier takes the damage.
      case DamageBarrier(:final value):
        final damage = min(value.evaluate(scope), _barrier[holder.index]);
        if (damage > 0) _barrier[holder.index] -= damage.floor();
      // Barrier Regeneration (the HealBarrier behavior): up to the max barrier,
      // even after it broke.
      case HealBarrier(:final value):
        final amount = value.evaluate(scope);
        if (amount > 0) {
          _barrier[holder.index] = min(
            _barrier[holder.index] + amount.floor(),
            view(holder).stat('maxBarrier').floor(),
          );
        }
      case ApplyCorruption():
        _corrupt(holder);
    }
  }

  /// [side] takes one corruption, plus `extraCorruptions`, plus one more
  /// with `bonusCorruptionChance` (combatEffects.js `ApplyCorruption`).
  void _corrupt(CombatSide side) {
    final draw = drawCorruptions;
    if (draw == null) return;
    final view = this.view(side);
    var count = 1 + view.modifier('extraCorruptions').toInt();
    if (random.nextDouble() * 100 < view.modifier('bonusCorruptionChance')) {
      count++;
    }
    const source = (
      kind: EffectSourceKind.effect,
      damageDealt: 0,
      damageTaken: 0,
    );
    for (final effectId in draw(side, count, random)) {
      processApplicator(
        side,
        EffectApplicator(selection: SingleEffect(effectId)),
        source: source,
      );
    }
  }

  void _setParameter(_LiveEffect effect, String name, num value) {
    if (effect.parameters[name] == value) return;
    effect.parameters[name] = value;
    _changed[effect.holder.index] = true;
    _dispatch(effect, EffectEvent.parameterChanged, name: name);
  }

  void _setStats(_LiveEffect effect, String name, num value) {
    if ((effect.statGroups[name] ?? 0) == value) return;
    effect.statGroups[name] = value;
    _changed[effect.holder.index] = true;
    _modifiersChanged[effect.holder.index] = true;
    _dispatch(effect, EffectEvent.statsChanged, name: name);
  }

  void _damage(_LiveEffect effect, num value, String? damageType) {
    final holder = effect.holder;
    var damage = min(value, _hp[holder.index]);
    final dealt = damage;
    if (damageType != null) {
      // DoT lifesteal heals whoever applied the effect.
      final source = effect.source;
      final lifesteal = view(source).modifier(_lifestealModifier(damageType));
      final healing = (lifesteal * damage / 100).floor();
      if (healing > 0) _heal(source, healing);
    }
    // Character.damage: a barrier shields the hitpoints (only barrier
    // damage-over-time, DamageBarrier, hurts it).
    if (_barrier[holder.index] > 0) return;
    if (damageType == 'Burn') {
      // Character.damage: the opponent's maxHPBurnDamage adds a share of
      // the holder's max hitpoints.
      final bonus = view(holder.opponent).modifier('maxHPBurnDamage');
      if (bonus > 0) {
        damage += (view(holder).maxHitpoints * bonus / 100 / 10).floor();
      }
    }
    final amount = damage.floor();
    if (amount > 0) {
      _hp[holder.index] -= amount;
      onDamage?.call((
        holder: holder,
        source: effect.source,
        damageType: damageType,
        dealt: dealt,
        amount: amount,
      ));
    }
  }

  void _heal(CombatSide side, num amount) {
    final room = view(side).maxHitpoints - _hp[side.index];
    final healing = min(amount.floor(), room);
    if (healing > 0) _hp[side.index] += healing;
  }

  /// combatEffects.js `ActiveCombatEffect.getDamage`.
  num _groupDamage(_LiveEffect effect, EffectDamageGroup group) {
    final source = effect.source;
    final holder = effect.holder;
    var damage = rollDamage(
      group.damage,
      attacker: source,
      damageDealt: effect.damageDealt,
      damageTaken: effect.damageTaken,
    );
    final dotType = group.dotType;
    if (dotType == 'Bleed' || dotType == 'BarrierBleed') {
      damage +=
          numberMultiplier * view(source).modifier('flatTotalBleedDamage');
    }
    if (group.applyDamageModifiers) {
      damage = view(source).applyDamageModifiers(damage);
    }
    if (dotType != null) {
      damage *= 1 + _dotDamageTaken(holder, dotType) / 100;
    }
    final cap = group.damageCap;
    if (cap != null) damage = min(numberMultiplier * cap, damage);
    if (group.applyResistance) {
      damage *= 1 - view(holder).resistance / 100;
    }
    return damage;
  }

  /// Character.getDotDamageModifier.
  num _dotDamageTaken(CombatSide side, String dotType) {
    final holder = view(side);
    final base = dotType.replaceFirst('Barrier', '');
    final typed = '${base[0].toLowerCase()}${base.substring(1)}DOTDamageTaken';
    final ifCorrupted =
        base == 'Ablaze' && hasGroup(side, EffectGroupIds.corruption)
        ? holder.modifier('ablazeDOTDamageTakenIfCorrupted')
        : 0;
    return holder.modifier('dotDamageTaken') +
        holder.modifier(typed) +
        ifCorrupted;
  }

  /// ModifierTable.getDOTLifesteal.
  static String _lifestealModifier(String dotType) {
    final base = dotType == 'DeadlyPoison' ? 'Poison' : dotType;
    return '${base[0].toLowerCase()}${base.substring(1)}Lifesteal';
  }

  /// attacks.js `getDamageRoll`: the value [type] scales from on [side],
  /// times [percent] / 100 and floored, except where Melvor returns a
  /// fixed amount.
  num _rollValue(
    CombatSide side,
    DamageRollType type,
    num percent,
    num damageDealt,
    num damageTaken,
  ) {
    final character = view(side);
    final hp = _hp[side.index];
    num hpPercent() => 100 * hp / character.maxHitpoints;
    bool targetHas(MelvorId group) => hasGroup(side.opponent, group);
    num doubledIf(bool condition) =>
        numberMultiplier * percent * (condition ? 2 : 1);
    final maxHit = character.stat('maxHit');
    // Most types floor value * percent / 100; some are fixed amounts.
    int scaled(num value, num scale) => (value * scale / 100).floor();
    return switch (type) {
      DamageRollType.fixed => percent * numberMultiplier,
      DamageRollType.one => 1,
      DamageRollType.poisoned =>
        hasGroup(side, _poisonGroup) ? numberMultiplier * percent : 0,
      DamageRollType.bleeding =>
        hasGroup(side, _bleedGroup) ? numberMultiplier * percent : 0,
      DamageRollType.poisonFixed100 => doubledIf(targetHas(_poisonGroup)),
      DamageRollType.burnFixed100 => doubledIf(targetHas(_burnGroup)),
      DamageRollType.cursedFixed100 => doubledIf(
        targetHas(EffectGroupIds.curse),
      ),
      DamageRollType.fixedPlusMaxHit50 =>
        numberMultiplier * percent + maxHit / 2,
      DamageRollType.hpUnder90 =>
        hpPercent() <= 90 ? numberMultiplier * percent : 0,
      DamageRollType.currentHP => scaled(hp, percent),
      DamageRollType.currentHPCapped200 => scaled(
        min(hp, 200 * numberMultiplier),
        percent,
      ),
      DamageRollType.maxHP => scaled(character.maxHitpoints, percent),
      DamageRollType.baseMaxHP => scaled(
        character.level('Hitpoints') * numberMultiplier,
        percent,
      ),
      DamageRollType.damageDealt => scaled(damageDealt, percent),
      DamageRollType.damageTaken => scaled(damageTaken, percent),
      DamageRollType.maxHit => scaled(maxHit, percent),
      DamageRollType.minHit => scaled(character.stat('minHit'), percent),
      DamageRollType.magicScaling => scaled(
        (character.level('Magic') + 1) * numberMultiplier,
        percent,
      ),
      DamageRollType.rend => scaled(
        damageDealt,
        _hp[side.opponent.index] != view(side.opponent).maxHitpoints
            ? 250
            : percent,
      ),
      DamageRollType.poisonMin35 => scaled(
        character.stat('minHit'),
        percent + (targetHas(_poisonGroup) ? 35 : 0),
      ),
      DamageRollType.poisonMax35 => scaled(
        maxHit,
        percent + (targetHas(_poisonGroup) ? 35 : 0),
      ),
      DamageRollType.burnMaxHit100 => scaled(
        maxHit,
        percent + (targetHas(_burnGroup) ? 100 : 0),
      ),
      DamageRollType.maxHitDR => scaled(maxHit, percent + character.resistance),
      DamageRollType.maxHitScaledByHP => scaled(
        maxHit * hpPercent() / 100,
        percent,
      ),
      DamageRollType.maxHitScaledByHP2x => scaled(
        maxHit * hpPercent() * 2 / 100,
        percent,
      ),
      DamageRollType.poisonedMaxHit => scaled(
        targetHas(_poisonGroup) ? maxHit : 0,
        percent,
      ),
      DamageRollType.reflection => scaled(
        (character.level('Attack') +
                character.level('Ranged') +
                character.level('Magic')) *
            numberMultiplier,
        percent,
      ),
      DamageRollType.defenceLevel => scaled(
        character.level('Defence') * numberMultiplier,
        percent,
      ),
      DamageRollType.crystallize => scaled(
        hasGroup(side, _crystallizeGroup) ? maxHit : (maxHit / 2).floor(),
        percent,
      ),
    };
  }

  static const _poisonGroup = MelvorId('melvorD:PoisonDOT');
  static const _bleedGroup = MelvorId('melvorD:BleedDOT');
  static const _burnGroup = MelvorId('melvorD:BurnDOT');
  static const _crystallizeGroup = MelvorId('melvorD:Crystallize');
}

/// A mutable working copy of one [ActiveEffect].
class _LiveEffect {
  _LiveEffect({
    required this.def,
    required this.holder,
    required this.source,
    required this.sourceKind,
    required this.damageDealt,
    required this.damageTaken,
    required Map<String, num> parameters,
  }) : parameters = {...parameters},
       statGroups = {},
       timers = {};

  _LiveEffect.fromState(this.def, this.holder, ActiveEffect active)
    : source = active.source,
      sourceKind = active.sourceKind,
      damageDealt = active.damageDealt,
      damageTaken = active.damageTaken,
      parameters = {...active.parameters},
      statGroups = {...active.statGroups},
      timers = {...active.timers};

  final CombatEffect def;
  final CombatSide holder;
  final CombatSide source;
  final EffectSourceKind sourceKind;
  final num damageDealt;
  final num damageTaken;
  final Map<String, num> parameters;
  final Map<String, num> statGroups;
  final Map<String, Tick> timers;
  bool removed = false;

  ActiveEffect freeze() => ActiveEffect(
    effectId: def.id,
    source: source,
    sourceKind: sourceKind,
    damageDealt: damageDealt,
    damageTaken: damageTaken,
    parameters: Map.unmodifiable(parameters),
    statGroups: Map.unmodifiable({
      for (final MapEntry(:key, :value) in statGroups.entries)
        if (value != 0) key: value,
    }),
    timers: Map.unmodifiable(timers),
  );
}

/// Evaluates expressions against the battle: an effect's, read relative
/// to its holder, or an applicator condition's, read relative to the
/// character applying it (with no effect, so effect references read 0).
class _Scope implements EffectScope {
  _Scope(this.battle, _LiveEffect this.effect, this.applicatorParams)
    : self = effect.holder,
      source = effect.source;

  _Scope.character(this.battle, CombatSide side)
    : effect = null,
      applicatorParams = null,
      self = side,
      source = side;

  final EffectBattle battle;
  final _LiveEffect? effect;
  final Map<String, num>? applicatorParams;
  final CombatSide self;
  final CombatSide source;

  @override
  double nextDouble() => battle.random.nextDouble();

  @override
  num read(EffectRef ref) {
    final effect = this.effect;
    return switch (ref) {
      ParameterRef(:final name) => effect?.parameters[name] ?? 0,
      StatGroupRef(:final name) => effect?.statGroups[name] ?? 0,
      ApplicatorParameterRef(:final name) => applicatorParams?[name] ?? 0,
      DamageGroupRef(:final name) =>
        effect == null
            ? 0
            : battle._groupDamage(effect, effect.def.damageGroups[name]!),
      IgnoreChanceRef() =>
        effect == null ? 0 : battle._ignoreChance(self, effect.def),
      NumberMultiplierRef() => battle.numberMultiplier,
      CharacterRef(:final character, :final property, :final key) => _character(
        character,
        property,
        key,
      ),
    };
  }

  num _character(EffectCharacter who, CharacterProperty property, String? key) {
    final side = switch (who) {
      EffectCharacter.self => self,
      EffectCharacter.target => self.opponent,
      EffectCharacter.source => source,
    };
    final view = battle.view(side);
    return switch (property) {
      CharacterProperty.hitpoints => battle.hp(side),
      CharacterProperty.isBoss => view.isBoss ? 1 : 0,
      CharacterProperty.modifier => view.modifier(key!),
      CharacterProperty.stat => view.stat(key!),
      CharacterProperty.level => view.level(key!),
      CharacterProperty.abyssalLevel => view.abyssalLevel(key!),
      // Equipment-stat reads come with the expansions.
      CharacterProperty.equipStat => 0,
    };
  }
}
