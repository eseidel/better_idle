/// Rates for fighting a monster, measured on the engine (#1047).
///
/// A fight has no completions to count: the player and the monster trade
/// blows on their own timers until one dies, and the player respawns after
/// a death. So a measurement plays the fight for a fixed window from a
/// canonical copy of the state, several times with fresh health, and divides
/// what changed (XP in each skill, GP, loot, deaths) by the ticks that
/// passed. After a death the window fights on from the respawn, as the
/// controller does, so deaths cost what they cost in a real run.
///
/// Every combat level moves the rates (accuracy, max hit, evasion), so the
/// key holds them all; most else that makes modifiers is compared by
/// identity, as in [RateKey].
library;

import 'dart:math';

import 'package:logic/src/consume_ticks.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/currency.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/registries.dart';
import 'package:logic/src/data/xp.dart';
import 'package:logic/src/solver/analysis/estimate_rates.dart' show Rates;
import 'package:logic/src/solver/analysis/measured_rates.dart' show RateKey;
import 'package:logic/src/state.dart';
import 'package:logic/src/state_update_builder.dart';
import 'package:logic/src/township_state.dart';
import 'package:logic/src/types/health.dart';
import 'package:logic/src/types/inventory.dart';
import 'package:logic/src/types/loot_state.dart';
import 'package:logic/src/types/stunned.dart';
import 'package:logic/src/types/time_away.dart';
import 'package:meta/meta.dart';

/// The skills whose levels change a fight's rates.
const List<Skill> fightSkills = [
  Skill.attack,
  Skill.strength,
  Skill.defence,
  Skill.hitpoints,
  Skill.ranged,
  Skill.magic,
  Skill.prayer,
];

/// What a fight's measured rates depend on.
@immutable
class FightKey {
  FightKey(GlobalState state, this.monster, this.style)
    : levels = [for (final s in fightSkills) state.skillState(s).skillLevel],
      _identities = [
        state.equipment,
        state.unlockedPets,
        state.astrology,
        state.agility,
        state.selectedPotions,
        state.summoning,
        state.prayer,
        state.shop,
      ];

  final CombatAction monster;
  final AttackStyle style;

  /// The level of each of [fightSkills], in order.
  final List<int> levels;

  final List<Object> _identities;

  @override
  bool operator ==(Object other) {
    if (other is! FightKey ||
        other.monster != monster ||
        other.style != style) {
      return false;
    }
    for (var i = 0; i < levels.length; i++) {
      if (levels[i] != other.levels[i]) return false;
    }
    for (var i = 0; i < _identities.length; i++) {
      if (!identical(_identities[i], other._identities[i])) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    monster,
    style,
    Object.hashAll(levels),
    Object.hashAll(_identities.map(identityHashCode)),
  );
}

/// Measures and caches fight rates by playing fights on the engine.
class FightRateOracle {
  /// The oracle for [registries]; one cache per set of game data.
  factory FightRateOracle.of(Registries registries) =>
      _byRegistries[registries] ??= FightRateOracle._();

  FightRateOracle._();

  static final _byRegistries = Expando<FightRateOracle>('FightRateOracle');

  /// A measurement plays [windows] windows of [windowTicks] each, every one
  /// from the canonical state at full health. Short windows keep the XP
  /// gained inside one from levelling the skills much.
  static const windows = 4;
  static const windowTicks = 1500;

  static const _seed = 0xf16;

  final Map<FightKey, Rates> _cache = {};

  /// Measurements taken (cache misses), for profiling.
  int get measurements => _measurements;
  int _measurements = 0;

  /// Expected flows per tick for fighting [monster] in [style] from
  /// [state]; [Rates.empty] if the fight can't start.
  Rates ratesFor(GlobalState state, CombatAction monster, AttackStyle style) =>
      _cache.putIfAbsent(FightKey(state, monster, style), () {
        _measurements++;
        return _measure(state, monster, style);
      });

  static Rates _measure(
    GlobalState state,
    CombatAction monster,
    AttackStyle style,
  ) {
    final random = Random(_seed);
    final canonical = _canonical(state, style);
    var ticks = 0;
    var gp = 0;
    var hpLost = 0;
    final xp = <Skill, double>{};
    final items = <MelvorId, int>{};
    for (var i = 0; i < windows; i++) {
      final GlobalState start;
      try {
        start = canonical.startAction(monster, random: random);
      } on Object {
        return Rates.empty;
      }
      // Fight the window out, starting again after each death at whatever
      // HP the respawn leaves, as the controller does.
      var end = start;
      var elapsed = 0;
      while (elapsed < windowTicks) {
        final builder = StateUpdateBuilder(end);
        consumeTicks(builder, windowTicks - elapsed, random: random);
        end = builder.build();
        elapsed += builder.ticksElapsed;
        if (builder.stopReason != ActionStopReason.playerDied ||
            builder.ticksElapsed == 0) {
          break;
        }
        hpLost += end.maxPlayerHp;
        try {
          end = end.startAction(monster, random: random);
        } on Object {
          break;
        }
      }
      ticks += elapsed;
      gp += end.currency(Currency.gp) - start.currency(Currency.gp);
      hpLost += max(0, start.playerHp - end.playerHp);
      for (final skill in fightSkills) {
        final gained = end.skillState(skill).xp - start.skillState(skill).xp;
        if (gained > 0) xp[skill] = (xp[skill] ?? 0) + gained;
      }
      void count(Iterable<ItemStack> stacks, int sign) {
        for (final stack in stacks) {
          items[stack.item.id] =
              (items[stack.item.id] ?? 0) + sign * stack.count;
        }
      }

      count(end.inventory.items, 1);
      count(end.loot.stacks, 1);
      count(start.inventory.items, -1);
      count(start.loot.stacks, -1);
    }
    if (ticks <= 0) return Rates.empty;
    final t = ticks.toDouble();
    final made = {
      for (final MapEntry(:key, :value) in items.entries)
        if (value > 0) key: value / t,
    };
    return Rates(
      directGpPerTick: max(0, gp) / t,
      itemFlowsPerTick: made,
      xpPerTickBySkill: {
        for (final MapEntry(:key, :value) in xp.entries) key: value / t,
      },
      itemTypesPerTick: made.length / t,
      hpLossPerTick: max(0, hpLost) / t,
    );
  }

  /// [state] as a measurement starts from it: each fight skill's XP at the
  /// start of its level, an empty bank and loot, no Township, full health,
  /// fighting in [style].
  static GlobalState _canonical(GlobalState state, AttackStyle style) {
    var s = state.copyWith(
      skillStates: {
        ...state.skillStates,
        for (final skill in fightSkills)
          skill: state
              .skillState(skill)
              .copyWith(
                xp: startXpForLevel(state.skillState(skill).skillLevel),
              ),
      },
      inventory: Inventory.empty(state.registries.items),
      loot: const LootState.empty(),
      township: const TownshipState.empty(),
      health: const HealthState.full(),
      stunned: const StunnedState.fresh(),
    );
    if (s.activeActivity != null) s = s.clearAction();
    return s.setAttackStyle(style);
  }
}
