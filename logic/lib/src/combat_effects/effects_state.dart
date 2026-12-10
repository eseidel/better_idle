/// Serializable state of the combat effects active in a fight.
///
/// See `logic/doc/combat_effects.md`. This is plain data: the rules live in
/// `effect_engine.dart`.
library;

import 'dart:math';

import 'package:collection/collection.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/tick.dart';
import 'package:meta/meta.dart';

/// One of the two combatants.
enum CombatSide {
  player,
  monster;

  /// The other combatant.
  CombatSide get opponent => this == player ? monster : player;
}

/// How an effect came to be applied (combatEffects.js `source.type`).
enum EffectSourceKind {
  /// By an attack, possibly carrying the damage it dealt.
  attack,

  /// By another effect.
  effect,

  /// By anything else (start of fight, being hit, ...).
  other,
}

/// Converts a timer interval in milliseconds to ticks, at least one.
///
/// Melvor ticks every 50 ms and we tick every 100 ms, so a 250 ms proc
/// lands on the 300 ms tick. The number of procs is unchanged.
Tick effectIntervalTicks(num ms) => max(1, msToTicks(ms));

/// A combat effect active on one combatant.
@immutable
class ActiveEffect {
  const ActiveEffect({
    required this.effectId,
    required this.source,
    this.sourceKind = EffectSourceKind.other,
    this.damageDealt = 0,
    this.damageTaken = 0,
    this.parameters = const {},
    this.statGroups = const {},
    this.timers = const {},
  });

  factory ActiveEffect.fromJson(Map<String, dynamic> json) {
    Map<String, num> numbers(String key) => {
      for (final MapEntry(:key, :value)
          in (json[key] as Map<String, dynamic>? ?? const {}).entries)
        key: value as num,
    };
    return ActiveEffect(
      effectId: MelvorId.fromJson(json['effectId'] as String),
      source: CombatSide.values.byName(json['source'] as String),
      sourceKind: EffectSourceKind.values.byName(
        json['sourceKind'] as String? ?? EffectSourceKind.other.name,
      ),
      damageDealt: json['damageDealt'] as num? ?? 0,
      damageTaken: json['damageTaken'] as num? ?? 0,
      parameters: numbers('parameters'),
      statGroups: numbers('statGroups'),
      timers: {
        for (final MapEntry(:key, :value) in numbers('timers').entries)
          key: value.toInt(),
      },
    );
  }

  final MelvorId effectId;

  /// The combatant that applied the effect (`sc.` in expressions).
  final CombatSide source;
  final EffectSourceKind sourceKind;

  /// Damage the applying attack dealt, for `DamageDealt` rolls.
  final num damageDealt;

  /// Damage the holder had taken when hit, for `DamageTaken` rolls.
  final num damageTaken;

  /// Current parameter values (turns, procs, stacks, ...).
  final Map<String, num> parameters;

  /// Current stat group values; each scales that group's modifiers.
  final Map<String, num> statGroups;

  /// Running timers: name to ticks until it fires. Stopped timers are
  /// absent.
  final Map<String, Tick> timers;

  /// Ticks until this effect's next timer fires, or null if none runs.
  Tick? get ticksUntilNextTimer => timers.values.minOrNull;

  Map<String, dynamic> toJson() => {
    'effectId': effectId.toJson(),
    'source': source.name,
    if (sourceKind != EffectSourceKind.other) 'sourceKind': sourceKind.name,
    if (damageDealt != 0) 'damageDealt': damageDealt,
    if (damageTaken != 0) 'damageTaken': damageTaken,
    if (parameters.isNotEmpty) 'parameters': parameters,
    if (statGroups.isNotEmpty) 'statGroups': statGroups,
    if (timers.isNotEmpty) 'timers': timers,
  };

  /// This effect with every timer [ticks] closer to firing.
  ActiveEffect elapse(Tick ticks) {
    if (timers.isEmpty || ticks == 0) return this;
    return ActiveEffect(
      effectId: effectId,
      source: source,
      sourceKind: sourceKind,
      damageDealt: damageDealt,
      damageTaken: damageTaken,
      parameters: parameters,
      statGroups: statGroups,
      timers: timers.map((name, left) => MapEntry(name, left - ticks)),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ActiveEffect &&
      other.effectId == effectId &&
      other.source == source &&
      other.sourceKind == sourceKind &&
      other.damageDealt == damageDealt &&
      other.damageTaken == damageTaken &&
      const MapEquality<String, num>().equals(other.parameters, parameters) &&
      const MapEquality<String, num>().equals(other.statGroups, statGroups) &&
      const MapEquality<String, int>().equals(other.timers, timers);

  @override
  int get hashCode => Object.hash(
    effectId,
    source,
    sourceKind,
    damageDealt,
    damageTaken,
    const MapEquality<String, num>().hash(parameters),
    const MapEquality<String, num>().hash(statGroups),
    const MapEquality<String, int>().hash(timers),
  );

  @override
  String toString() => 'ActiveEffect($effectId, $parameters, $statGroups)';
}

/// The effects active on one combatant, in the order they were applied.
@immutable
class CombatantEffects {
  const CombatantEffects([this.effects = const []]);

  factory CombatantEffects.fromJson(List<dynamic> json) => CombatantEffects([
    for (final effect in json)
      ActiveEffect.fromJson(effect as Map<String, dynamic>),
  ]);

  static const none = CombatantEffects();

  final List<ActiveEffect> effects;

  bool get isEmpty => effects.isEmpty;

  /// The active effect with [effectId], if any.
  ActiveEffect? operator [](MelvorId effectId) =>
      effects.firstWhereOrNull((effect) => effect.effectId == effectId);

  /// Ticks until any timer here fires, or null if none runs.
  Tick? get ticksUntilNextTimer =>
      effects.map((e) => e.ticksUntilNextTimer).nonNulls.minOrNull;

  /// These effects with every timer [ticks] closer to firing.
  CombatantEffects elapse(Tick ticks) {
    if (ticks == 0 || effects.every((e) => e.timers.isEmpty)) return this;
    return CombatantEffects([for (final e in effects) e.elapse(ticks)]);
  }

  List<dynamic> toJson() => [for (final effect in effects) effect.toJson()];

  @override
  bool operator ==(Object other) =>
      other is CombatantEffects &&
      const ListEquality<ActiveEffect>().equals(other.effects, effects);

  @override
  int get hashCode => const ListEquality<ActiveEffect>().hash(effects);
}

/// The combat effects active on both combatants in a fight.
@immutable
class CombatEffectsState {
  const CombatEffectsState({
    this.player = CombatantEffects.none,
    this.monster = CombatantEffects.none,
  });

  factory CombatEffectsState.fromJson(Map<String, dynamic> json) {
    CombatantEffects side(String key) {
      final effects = json[key] as List<dynamic>?;
      return effects == null
          ? CombatantEffects.none
          : CombatantEffects.fromJson(effects);
    }

    return CombatEffectsState(player: side('player'), monster: side('monster'));
  }

  /// Deserializes, treating null as no effects.
  factory CombatEffectsState.maybeFromJson(dynamic json) => json == null
      ? none
      : CombatEffectsState.fromJson(json as Map<String, dynamic>);

  static const none = CombatEffectsState();

  final CombatantEffects player;
  final CombatantEffects monster;

  /// The effects on [side].
  CombatantEffects operator [](CombatSide side) =>
      side == CombatSide.player ? player : monster;

  bool get isEmpty => player.isEmpty && monster.isEmpty;

  /// Ticks until any effect timer fires, or null if none runs.
  Tick? get ticksUntilNextTimer {
    final a = player.ticksUntilNextTimer;
    final b = monster.ticksUntilNextTimer;
    if (a == null) return b;
    if (b == null) return a;
    return min(a, b);
  }

  /// This state after [ticks] pass with no timer firing.
  CombatEffectsState elapse(Tick ticks) {
    assert(
      ticks < (ticksUntilNextTimer ?? ticks + 1),
      'elapse must stop short of the next timer; use the engine to fire it',
    );
    if (ticks == 0 || ticksUntilNextTimer == null) return this;
    return CombatEffectsState(
      player: player.elapse(ticks),
      monster: monster.elapse(ticks),
    );
  }

  /// This state with [side]'s effects replaced.
  CombatEffectsState withSide(CombatSide side, CombatantEffects effects) =>
      side == CombatSide.player
      ? CombatEffectsState(player: effects, monster: monster)
      : CombatEffectsState(player: player, monster: effects);

  /// JSON, or null when there are no effects (the common case).
  Map<String, dynamic>? toJson() => isEmpty
      ? null
      : {
          if (!player.isEmpty) 'player': player.toJson(),
          if (!monster.isEmpty) 'monster': monster.toJson(),
        };

  @override
  bool operator ==(Object other) =>
      other is CombatEffectsState &&
      other.player == player &&
      other.monster == monster;

  @override
  int get hashCode => Object.hash(player, monster);
}
