/// Definitions of combat effects, the applicators that apply them, effect
/// tables and monster passives, parsed from Melvor's data.
///
/// See `logic/doc/combat_effects.md` for the model. Templates are merged
/// before these classes are built (see `combat_effect_parser.dart`), so a
/// [CombatEffect] is complete on its own.
library;

import 'package:logic/src/data/combat_effects/expression.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/types/conditional_modifier.dart';
import 'package:logic/src/types/modifier.dart';
import 'package:meta/meta.dart';

MelvorId _id(Object? json, String namespace) => MelvorId.fromJsonWithNamespace(
  json! as String,
  defaultNamespace: namespace,
);

List<Map<String, dynamic>> _maps(Object? json) => [
  for (final entry in json as List<dynamic>? ?? const [])
    entry as Map<String, dynamic>,
];

/// Who an effect lands on, relative to the character that applies it.
enum EffectTarget {
  self,
  target;

  factory EffectTarget.fromJson(String json) => switch (json) {
    'Self' => self,
    'Target' => target,
    _ => throw FormatException('Unknown effect target: $json'),
  };
}

/// A named effect group, such as `melvorD:StunLike` or `melvorD:BurnDOT`.
///
/// Groups drive exclusivity (one curse at a time), immunity modifiers scoped
/// by `effectGroupID`, and conditions such as "while the enemy is poisoned".
@immutable
class CombatEffectGroup {
  const CombatEffectGroup({
    required this.id,
    required this.name,
    this.adjective,
  });

  factory CombatEffectGroup.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    return CombatEffectGroup(
      id: _id(json['id'], namespace),
      name: json['name'] as String,
      adjective: json['adjective'] as String?,
    );
  }

  final MelvorId id;
  final String name;

  /// Status text, such as "Stunned" or "Poisoned".
  final String? adjective;
}

/// Well-known effect groups the engine itself checks.
abstract final class EffectGroupIds {
  static const stunLike = MelvorId('melvorD:StunLike');
  static const sleep = MelvorId('melvorD:Sleep');
  static const curse = MelvorId('melvorD:Curse');
  static const debuff = MelvorId('melvorD:Debuff');

  /// Corruptions (Into the Abyss): a character with one is corrupted
  /// (`Character.isCorrupted`).
  static const corruption = MelvorId('melvorItA:Corruption');
}

/// Combat effects the game applies by rule rather than from data.
abstract final class CombatEffectIds {
  /// Random Evasion: every other turn, up to `endOfTurnEvasion2` percent
  /// evasion for its holder.
  static const randomEvasion = MelvorId('melvorF:RandomEvasion');
}

/// What a [DamageRoll] scales from (attacks.js `getDamageRoll`).
enum DamageRollType {
  currentHP('CurrentHP'),
  currentHPCapped200('CurrentHPCapped200'),
  maxHP('MaxHP'),
  baseMaxHP('BaseMaxHP'),
  damageDealt('DamageDealt'),
  damageTaken('DamageTaken'),
  maxHit('MaxHit'),
  minHit('MinHit'),
  fixed('Fixed'),
  magicScaling('MagicScaling'),
  one('One'),
  rend('Rend'),
  poisoned('Poisoned'),
  bleeding('Bleeding'),
  poisonMin35('PoisonMin35'),
  poisonMax35('PoisonMax35'),
  poisonFixed100('PoisonFixed100'),
  burnFixed100('BurnFixed100'),
  burnMaxHit100('BurnMaxHit100'),
  cursedFixed100('CursedFixed100'),
  fixedPlusMaxHit50('FixedPlusMaxHit50'),
  hpUnder90('HPUnder90'),
  poisonedMaxHit('PoisonedMaxHit'),
  maxHitDR('MaxHitDR'),
  maxHitScaledByHP('MaxHitScaledByHP'),
  maxHitScaledByHP2x('MaxHitScaledByHP2x'),
  reflection('Reflection'),
  defenceLevel('DefenceLevel'),
  crystallize('Crystallize');

  const DamageRollType(this.json);

  factory DamageRollType.fromJson(String json) {
    for (final type in values) {
      if (type.json == json) return type;
    }
    throw FormatException('Unknown damage roll type: $json');
  }

  /// The value as written in data.
  final String json;
}

/// Which character a [DamageRoll] reads its scaling value from.
enum DamageRollCharacter {
  attacker,
  target;

  factory DamageRollCharacter.fromJson(String json) => switch (json) {
    'Attacker' => attacker,
    'Target' => target,
    _ => throw FormatException('Unknown damage character: $json'),
  };
}

/// One term of a damage formula, used by effect damage groups and by
/// special attacks (attacks.js `damageReducer`).
///
/// With [roll] the damage is uniform between the min and max values,
/// otherwise it is the max value.
@immutable
class DamageRoll {
  const DamageRoll({
    required this.character,
    required this.maxRoll,
    required this.maxPercent,
    required this.roll,
    this.minRoll,
    this.minPercent = 0,
    this.attackCount,
  });

  factory DamageRoll.fromJson(Map<String, dynamic> json) {
    final minRoll = json['minRoll'] as String?;
    return DamageRoll(
      character: DamageRollCharacter.fromJson(json['character'] as String),
      maxRoll: DamageRollType.fromJson(json['maxRoll'] as String),
      maxPercent: json['maxPercent'] as num,
      roll: json['roll'] as bool? ?? false,
      minRoll: minRoll == null ? null : DamageRollType.fromJson(minRoll),
      minPercent: json['minPercent'] as num? ?? 0,
      attackCount: json['attackCount'] as int?,
    );
  }

  final DamageRollCharacter character;
  final DamageRollType maxRoll;
  final num maxPercent;
  final bool roll;
  final DamageRollType? minRoll;
  final num minPercent;

  /// When set, this term only applies on that hit of a multi-hit attack.
  final int? attackCount;
}

/// A named damage formula on an effect, read by `d.<name>`.
@immutable
class EffectDamageGroup {
  const EffectDamageGroup({
    required this.damage,
    this.applyDamageModifiers = false,
    this.dotType,
    this.applyResistance = false,
    this.damageCap,
  });

  factory EffectDamageGroup.fromJson(Map<String, dynamic> json) {
    return EffectDamageGroup(
      damage: _maps(json['damage']).map(DamageRoll.fromJson).toList(),
      applyDamageModifiers: json['applyDamageModifiers'] as bool? ?? false,
      dotType: json['applyTypeModifiers'] as String?,
      applyResistance: json['applyResistance'] as bool? ?? false,
      damageCap: json['damageCap'] as num?,
    );
  }

  /// Terms summed to give the base damage.
  final List<DamageRoll> damage;

  /// Apply the source's damage-dealt modifiers.
  final bool applyDamageModifiers;

  /// The DoT type (`Burn`, `Poison`, `Bleed`, ...) whose damage-taken
  /// modifiers on the holder apply, if any.
  final String? dotType;

  /// Reduce by the holder's resistance.
  final bool applyResistance;

  /// Cap in Melvor display units (multiplied by 10 for hitpoints).
  final num? damageCap;
}

/// A named group of modifiers and applicators on an effect. Its current
/// value on an active effect multiplies both (`statGroup.<name>`).
@immutable
class EffectStatGroup {
  const EffectStatGroup({
    this.modifiers = const ModifierDataSet([]),
    this.applicators = const [],
  });

  factory EffectStatGroup.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    final modifiers = json['modifiers'] as Map<String, dynamic>?;
    return EffectStatGroup(
      modifiers: modifiers == null
          ? const ModifierDataSet([])
          : ModifierDataSet.fromJson(modifiers, namespace: namespace),
      applicators: [
        for (final applicator in _maps(json['combatEffects']))
          EffectApplicator.fromJson(applicator, namespace: namespace),
      ],
    );
  }

  final ModifierDataSet modifiers;
  final List<EffectApplicator> applicators;
}

/// What makes a behavior run.
enum EffectEvent {
  /// The effect was applied and was not already active.
  effectApplied,

  /// The effect was applied while already active.
  effectReapplied,

  /// The effect is about to be removed.
  effectRemoved,

  /// The holder finished a turn.
  endOfTurn,

  /// The holder's opponent finished a turn.
  targetEndOfTurn,
  hitWithAttack,
  missedWithAttack,
  hitByAttack,
  evadedAttack,

  /// The holder finished an attack (hit or miss).
  postAttack,

  /// The holder was attacked (hit or miss).
  wasAttacked,

  /// The fight ended (monster died or the player left).
  endOfFight,

  /// The player's equipment changed.
  equipmentChanged,

  /// The player paid prayer points for one active prayer
  /// (`Player.consumePrayerPoints`). Soul points don't count.
  prayerPointUse,

  /// One of the effect's parameters changed ([EffectTrigger.name]).
  parameterChanged,

  /// One of the effect's stat groups changed ([EffectTrigger.name]).
  statsChanged,

  /// One of the effect's timers fired ([EffectTrigger.name]).
  timerFired,
}

/// A comparison that must hold for a trigger to fire.
@immutable
class TriggerCondition {
  const TriggerCondition(this.left, this.operator, this.right);

  factory TriggerCondition.fromJson(Map<String, dynamic> json) {
    return TriggerCondition(
      EffectExpression.fromJson(json['lhValue'] as Object),
      BinaryOperator.comparisonFromJson(json['operator'] as String),
      EffectExpression.fromJson(json['rhValue'] as Object),
    );
  }

  final EffectExpression left;
  final BinaryOperator operator;
  final EffectExpression right;

  /// Whether the comparison holds in [scope].
  bool holds(EffectScope scope) =>
      operator.apply(left.evaluate(scope), right.evaluate(scope)) != 0;

  /// References read by either side.
  Iterable<EffectRef> get references => [
    ...left.references,
    ...right.references,
  ];
}

/// When an [EffectApplicator]'s chance counts
/// (`CombatEffectApplicator.getConditionFromData`, combatEffects.js).
///
/// Applicators read a few things modifier conditions cannot: the damage of
/// the hit that triggered them, and comparisons of expressions over the
/// character applying them. Anything else is a combat [ModifierCondition].
/// Expressions read `self` as the applying character and `target` as its
/// opponent.
@immutable
sealed class ApplicatorCondition {
  const ApplicatorCondition();

  factory ApplicatorCondition.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    List<ApplicatorCondition> nested() => [
      for (final condition in _maps(json['conditions']))
        ApplicatorCondition.fromJson(condition, namespace: namespace),
    ];
    BinaryOperator operator() =>
        BinaryOperator.comparisonFromJson(json['operator'] as String);
    EffectExpression rhValue() =>
        EffectExpression.fromJson(json['rhValue'] as Object);
    return switch (json['type']) {
      'Every' => AllApplicatorConditions(nested()),
      'Some' => AnyApplicatorCondition(nested()),
      'DamageDealt' => HitDamageCondition(
        HitDamage.dealt,
        operator(),
        rhValue(),
      ),
      'DamageTaken' => HitDamageCondition(
        HitDamage.taken,
        operator(),
        rhValue(),
      ),
      'CharacterValue' => CharacterValueCondition(
        TriggerCondition.fromJson(json),
      ),
      _ => ModifierApplicatorCondition(
        ModifierCondition.fromJson(json, namespace: namespace),
      ),
    };
  }
}

/// Holds when every one of [conditions] holds.
class AllApplicatorConditions extends ApplicatorCondition {
  const AllApplicatorConditions(this.conditions);
  final List<ApplicatorCondition> conditions;
}

/// Holds when any one of [conditions] holds.
class AnyApplicatorCondition extends ApplicatorCondition {
  const AnyApplicatorCondition(this.conditions);
  final List<ApplicatorCondition> conditions;
}

/// Which damage of the triggering hit a [HitDamageCondition] reads.
enum HitDamage {
  /// Damage the applying character dealt (`DamageDealt`).
  dealt,

  /// Damage the applying character took (`DamageTaken`).
  taken,
}

/// Compares the triggering hit's damage against [threshold]: the Fighter
/// Amulet stuns on melee hits taken above 30% of max hitpoints.
///
/// Applicators fired by no hit read 0 damage.
class HitDamageCondition extends ApplicatorCondition {
  const HitDamageCondition(this.damage, this.operator, this.threshold);
  final HitDamage damage;
  final BinaryOperator operator;
  final EffectExpression threshold;
}

/// A comparison of two expressions over the applying character, such as
/// `self.modifier.onHitSlowMagnitude > 0`.
class CharacterValueCondition extends ApplicatorCondition {
  const CharacterValueCondition(this.comparison);
  final TriggerCondition comparison;
}

/// A combat modifier condition (attack type, hitpoints, effect groups...).
class ModifierApplicatorCondition extends ApplicatorCondition {
  const ModifierApplicatorCondition(this.condition);
  final ModifierCondition condition;
}

/// When a behavior runs: an [event], optionally narrowed by [name] (the
/// parameter, stat group or timer), equipment, and a [condition].
@immutable
class EffectTrigger {
  const EffectTrigger(
    this.event, {
    this.name,
    this.condition,
    this.isEquipped = const [],
    this.isNotEquipped = const [],
    this.isUnholy,
  });

  factory EffectTrigger.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    final type = json['type'] as String;
    final event = switch (type) {
      'EffectApplied' => EffectEvent.effectApplied,
      'EffectReapplied' => EffectEvent.effectReapplied,
      'EffectRemoved' => EffectEvent.effectRemoved,
      'EndOfTurn' =>
        json['target'] == 'Target'
            ? EffectEvent.targetEndOfTurn
            : EffectEvent.endOfTurn,
      'HitWithAttack' => EffectEvent.hitWithAttack,
      'MissedWithAttack' => EffectEvent.missedWithAttack,
      'HitByAttack' => EffectEvent.hitByAttack,
      'EvadedAttack' => EffectEvent.evadedAttack,
      'PostAttack' => EffectEvent.postAttack,
      'WasAttacked' => EffectEvent.wasAttacked,
      'EndOfFight' => EffectEvent.endOfFight,
      'EquipmentChanged' => EffectEvent.equipmentChanged,
      'PrayerPointUse' => EffectEvent.prayerPointUse,
      'ParameterChange' => EffectEvent.parameterChanged,
      'StatsChange' => EffectEvent.statsChanged,
      'TimerFired' => EffectEvent.timerFired,
      _ => throw FormatException('Unknown effect trigger: $type'),
    };
    final condition = json['condition'] as Map<String, dynamic>?;
    List<MelvorId> ids(String key) => [
      for (final id in json[key] as List<dynamic>? ?? const [])
        _id(id, namespace),
    ];
    return EffectTrigger(
      event,
      name:
          json['paramName'] as String? ??
          json['statGroupName'] as String? ??
          json['timerName'] as String?,
      condition: condition == null
          ? null
          : TriggerCondition.fromJson(condition),
      isEquipped: ids('isEquipped'),
      isNotEquipped: ids('isNotEquipped'),
      isUnholy: json['isUnholy'] as bool?,
    );
  }

  final EffectEvent event;

  /// The parameter, stat group or timer for named events.
  final String? name;
  final TriggerCondition? condition;

  /// For [EffectEvent.equipmentChanged]: items that must all be equipped.
  final List<MelvorId> isEquipped;

  /// For [EffectEvent.equipmentChanged]: items none of which may be
  /// equipped.
  final List<MelvorId> isNotEquipped;

  /// For [EffectEvent.prayerPointUse]: whether only unholy (true) or only
  /// other (false) prayers' payments fire it; null fires on any
  /// (`PrayerPointUseTrigger.doesEventMatch`).
  final bool? isUnholy;
}

/// Something an effect does when one of its [triggers] fires.
@immutable
sealed class EffectBehavior {
  const EffectBehavior({
    required this.triggers,
    this.chance,
    this.priority = 0,
  });

  factory EffectBehavior.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    final type = json['type'] as String;
    final triggers = [
      for (final trigger in _maps(json['triggersOn']))
        EffectTrigger.fromJson(trigger, namespace: namespace),
    ];
    final chanceJson = json['chance'] as Object?;
    final chance = chanceJson == null
        ? null
        : EffectExpression.fromJson(chanceJson);
    final priority = json['priority'] as int? ?? 0;
    EffectExpression expr(String key) =>
        EffectExpression.fromJson(json[key] as Object);
    String name(String key) => json[key] as String;

    return switch (type) {
      'InterruptTurn' => InterruptTurn(
        triggers: triggers,
        chance: chance,
        priority: priority,
      ),
      'ApplyCorruption' => ApplyCorruption(
        triggers: triggers,
        chance: chance,
        priority: priority,
      ),
      'ProcessApplicator' => ProcessApplicator(
        EffectApplicator.fromJson(
          json['applicator'] as Map<String, dynamic>,
          namespace: namespace,
        ),
        triggers: triggers,
        chance: chance,
        priority: priority,
      ),
      'RemoveEffect' => RemoveEffect(
        triggers: triggers,
        chance: chance,
        priority: priority,
      ),
      'ModifyStats' => ModifyStats(
        name('statGroupName'),
        expr('newValue'),
        triggers: triggers,
        chance: chance,
        priority: priority,
      ),
      'ModifyParameter' => ModifyParameter(
        name('paramName'),
        expr('newValue'),
        triggers: triggers,
        chance: chance,
        priority: priority,
      ),
      'DamageCharacter' => DamageCharacter(
        expr('value'),
        damageType: json['damageType'] as String?,
        triggers: triggers,
        chance: chance,
        priority: priority,
      ),
      'DamageBarrier' => DamageBarrier(
        expr('value'),
        triggers: triggers,
        chance: chance,
        priority: priority,
      ),
      'HealCharacter' => HealCharacter(
        expr('value'),
        triggers: triggers,
        chance: chance,
        priority: priority,
      ),
      'HealBarrier' => HealBarrier(
        expr('value'),
        triggers: triggers,
        chance: chance,
        priority: priority,
      ),
      'StartTimer' => StartTimer(
        name('timerName'),
        expr('value'),
        triggers: triggers,
        chance: chance,
        priority: priority,
      ),
      'StopTimer' => StopTimer(
        name('timerName'),
        triggers: triggers,
        chance: chance,
        priority: priority,
      ),
      'UpdatePrayerModifiers' => UpdatePrayerModifiers(
        expr('updateTo'),
        triggers: triggers,
        chance: chance,
        priority: priority,
      ),
      _ => throw FormatException('Unknown effect behavior: $type'),
    };
  }

  final List<EffectTrigger> triggers;

  /// Percent chance to run when triggered; always runs when null.
  final EffectExpression? chance;

  /// Higher priorities run first.
  final int priority;

  /// Expressions this behavior evaluates, for load-time validation.
  Iterable<EffectExpression> get expressions => [?chance];
}

/// Resets the holder's attack timer, cancelling the attack in progress.
class InterruptTurn extends EffectBehavior {
  const InterruptTurn({required super.triggers, super.chance, super.priority});
}

/// Corrupts the holder: it takes corruptions from the Corruption skill's
/// table (combatEffects.js `ApplyCorruption`).
class ApplyCorruption extends EffectBehavior {
  const ApplyCorruption({
    required super.triggers,
    super.chance,
    super.priority,
  });
}

/// Processes an applicator as the holder (e.g. stun applies stun immunity).
class ProcessApplicator extends EffectBehavior {
  const ProcessApplicator(
    this.applicator, {
    required super.triggers,
    super.chance,
    super.priority,
  });
  final EffectApplicator applicator;
}

/// Removes the effect from its holder.
class RemoveEffect extends EffectBehavior {
  const RemoveEffect({required super.triggers, super.chance, super.priority});
}

/// Sets a stat group's value, which scales its modifiers and applicators.
class ModifyStats extends EffectBehavior {
  const ModifyStats(
    this.statGroup,
    this.value, {
    required super.triggers,
    super.chance,
    super.priority,
  });
  final String statGroup;
  final EffectExpression value;

  @override
  Iterable<EffectExpression> get expressions => [...super.expressions, value];
}

/// Sets a parameter's value.
class ModifyParameter extends EffectBehavior {
  const ModifyParameter(
    this.parameter,
    this.value, {
    required super.triggers,
    super.chance,
    super.priority,
  });
  final String parameter;
  final EffectExpression value;

  @override
  Iterable<EffectExpression> get expressions => [...super.expressions, value];
}

/// Damages the holder. With a [damageType] (a DoT type such as `Burn`) the
/// source heals by its lifesteal for that type.
class DamageCharacter extends EffectBehavior {
  const DamageCharacter(
    this.value, {
    required super.triggers,
    this.damageType,
    super.chance,
    super.priority,
  });
  final EffectExpression value;
  final String? damageType;

  @override
  Iterable<EffectExpression> get expressions => [...super.expressions, value];
}

/// Damages the holder's barrier (Into the Abyss).
class DamageBarrier extends EffectBehavior {
  const DamageBarrier(
    this.value, {
    required super.triggers,
    super.chance,
    super.priority,
  });
  final EffectExpression value;

  @override
  Iterable<EffectExpression> get expressions => [...super.expressions, value];
}

/// Heals the holder.
class HealCharacter extends EffectBehavior {
  const HealCharacter(
    this.value, {
    required super.triggers,
    super.chance,
    super.priority,
  });
  final EffectExpression value;

  @override
  Iterable<EffectExpression> get expressions => [...super.expressions, value];
}

/// Restores the holder's barrier (Into the Abyss).
class HealBarrier extends EffectBehavior {
  const HealBarrier(
    this.value, {
    required super.triggers,
    super.chance,
    super.priority,
  });
  final EffectExpression value;

  @override
  Iterable<EffectExpression> get expressions => [...super.expressions, value];
}

/// Starts (or restarts) a timer with an interval in milliseconds.
class StartTimer extends EffectBehavior {
  const StartTimer(
    this.timer,
    this.intervalMs, {
    required super.triggers,
    super.chance,
    super.priority,
  });
  final String timer;
  final EffectExpression intervalMs;

  @override
  Iterable<EffectExpression> get expressions => [
    ...super.expressions,
    intervalMs,
  ];
}

/// Stops a timer.
class StopTimer extends EffectBehavior {
  const StopTimer(
    this.timer, {
    required super.triggers,
    super.chance,
    super.priority,
  });
  final String timer;
}

/// Sets how strongly the player's unholy prayers apply
/// (combatEffects.js, `Player.updateUnholyPrayerMultiplier`).
///
/// The multiplier is not stored: the Unholy Mark sets it to its stacks
/// whenever they change and to 0 when it goes, so it is read from the
/// active effects instead (`EffectContributions.prayerMultiplier`).
class UpdatePrayerModifiers extends EffectBehavior {
  const UpdatePrayerModifiers(
    this.updateTo, {
    required super.triggers,
    super.chance,
    super.priority,
  });
  final EffectExpression updateTo;

  @override
  Iterable<EffectExpression> get expressions => [
    ...super.expressions,
    updateTo,
  ];
}

/// A combat effect definition, with its templates already merged in.
@immutable
class CombatEffect {
  const CombatEffect({
    required this.id,
    required this.name,
    required this.target,
    this.media,
    this.parameters = const {},
    this.statGroups = const {},
    this.damageGroups = const {},
    this.timers = const [],
    this.behaviors = const [],
    this.effectGroups = const {},
    this.exclusiveGroups = const {},
    this.turnText,
    this.noIcon = false,
  });

  final MelvorId id;
  final String name;
  final String? media;

  /// Who the effect lands on, relative to whoever applies it.
  final EffectTarget target;

  /// Parameter names and their initial values.
  final Map<String, num> parameters;
  final Map<String, EffectStatGroup> statGroups;
  final Map<String, EffectDamageGroup> damageGroups;

  /// Names of the timers the effect can run.
  final List<String> timers;

  /// Behaviors, highest priority first.
  final List<EffectBehavior> behaviors;
  final Set<MelvorId> effectGroups;

  /// Groups that, if active on the target, stop this effect landing.
  final Set<MelvorId> exclusiveGroups;

  /// The number shown on the effect's icon (turns, stacks, procs).
  final EffectExpression? turnText;

  /// Effects with no icon are hidden from the UI.
  final bool noIcon;

  /// Every expression the effect evaluates.
  Iterable<EffectExpression> get expressions sync* {
    for (final behavior in behaviors) {
      yield* behavior.expressions;
      for (final trigger in behavior.triggers) {
        final condition = trigger.condition;
        if (condition != null) {
          yield condition.left;
          yield condition.right;
        }
      }
    }
    if (turnText != null) yield turnText!;
  }

  @override
  String toString() => 'CombatEffect($id)';
}

/// When an applicator tries to apply its effect (`appliesWhen`).
enum ApplicatorTrigger {
  preAttack('PreAttack'),
  beingAttacked('BeingAttacked'),
  hitWithAttack('HitWithAttack'),
  hitWithFirstAttack('HitWithFirstAttack'),
  critWithAttack('CritWithAttack'),
  hitByAttack('HitByAttack'),
  hitByFirstAttack('HitByFirstAttack'),
  evadedAttack('EvadedAttack'),
  postAttack('PostAttack'),
  postFirstAttack('PostFirstAttack'),
  wasAttacked('WasAttacked'),
  startOfFight('StartOfFight'),
  summonAttack('SummonAttack'),
  rebirth('Rebirth');

  const ApplicatorTrigger(this.json);

  factory ApplicatorTrigger.fromJson(String json) {
    for (final trigger in values) {
      if (trigger.json == json) return trigger;
    }
    throw FormatException('Unknown applicator trigger: $json');
  }

  /// The value as written in data.
  final String json;
}

/// What an applicator applies: one effect, or a roll on a table.
@immutable
sealed class EffectSelection {
  const EffectSelection();
}

/// Applies [effectId], overriding some of its initial parameters.
class SingleEffect extends EffectSelection {
  const SingleEffect(this.effectId, {this.initialParams = const {}});

  factory SingleEffect.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    return SingleEffect(
      _id(json['effectID'], namespace),
      initialParams: {
        for (final param in _maps(json['initialParams']))
          param['name'] as String: param['value'] as num,
      },
    );
  }

  final MelvorId effectId;
  final Map<String, num> initialParams;
}

/// Applies one row, chosen by weight, of the table [tableId].
class EffectTableRoll extends EffectSelection {
  const EffectTableRoll(this.tableId);
  final MelvorId tableId;
}

/// Applies an effect with some chance at some point in combat.
///
/// Carried by passives, items, prayers, spells, special attacks and effect
/// stat groups.
@immutable
class EffectApplicator {
  const EffectApplicator({
    required this.selection,
    this.chance = 100,
    this.condition,
    this.appliesWhen = ApplicatorTrigger.preAttack,
    this.targetOverride,
    this.bypassBarrier = false,
    this.applyEffectWhenMerged = false,
  });

  factory EffectApplicator.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    final tableId = json['tableID'];
    final condition = json['condition'] as Map<String, dynamic>?;
    final appliesWhen = json['appliesWhen'] as String?;
    final targetOverride = json['targetOverride'] as String?;
    return EffectApplicator(
      selection: tableId != null
          ? EffectTableRoll(_id(tableId, namespace))
          : SingleEffect.fromJson(json, namespace: namespace),
      chance: json['chance'] as num? ?? 100,
      condition: condition == null
          ? null
          : ApplicatorCondition.fromJson(condition, namespace: namespace),
      appliesWhen: appliesWhen == null
          ? ApplicatorTrigger.preAttack
          : ApplicatorTrigger.fromJson(appliesWhen),
      targetOverride: targetOverride == null
          ? null
          : EffectTarget.fromJson(targetOverride),
      bypassBarrier: json['bypassBarrier'] as bool? ?? false,
      applyEffectWhenMerged: json['applyEffectWhenMerged'] as bool? ?? false,
    );
  }

  /// This applicator with its [chance] times [multiplier], as Melvor merges
  /// one onto a character (`EffectApplicator.clone`).
  EffectApplicator scaled(num multiplier) => EffectApplicator(
    selection: selection,
    chance: chance * multiplier,
    condition: condition,
    appliesWhen: appliesWhen,
    targetOverride: targetOverride,
    bypassBarrier: bypassBarrier,
    applyEffectWhenMerged: applyEffectWhenMerged,
  );

  /// Parses an optional `combatEffects` list, as items and synergies
  /// carry them.
  static List<EffectApplicator> listFromJson(
    Object? json, {
    required String namespace,
  }) => [
    for (final applicator in _maps(json))
      EffectApplicator.fromJson(applicator, namespace: namespace),
  ];

  final EffectSelection selection;

  /// Percent chance to apply.
  final num chance;

  /// When set, [chance] only counts while this holds.
  final ApplicatorCondition? condition;

  /// When the applicator is tried. Ignored inside special attacks, which
  /// list pre-hit and on-hit applicators separately.
  final ApplicatorTrigger appliesWhen;

  /// Overrides the effect's own [CombatEffect.target].
  final EffectTarget? targetOverride;

  /// Whether the effect lands through the target's barrier.
  final bool bypassBarrier;

  /// Whether to apply the effect as soon as the applicator is gained.
  final bool applyEffectWhenMerged;
}

/// A weighted table of effects, such as `melvorF:RandomCurse`.
@immutable
class CombatEffectTable {
  const CombatEffectTable({required this.id, required this.rows});

  factory CombatEffectTable.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    return CombatEffectTable(
      id: _id(json['id'], namespace),
      rows: [
        for (final row in _maps(json['table']))
          (
            effect: SingleEffect.fromJson(row, namespace: namespace),
            weight: row['weight'] as int,
          ),
      ],
    );
  }

  final MelvorId id;
  final List<({SingleEffect effect, int weight})> rows;

  /// Sum of every row's weight.
  int get totalWeight => rows.fold(0, (sum, row) => sum + row.weight);
}

/// A monster passive: permanent modifiers on the monster, plus applicators
/// it brings into every fight.
@immutable
class CombatPassive {
  const CombatPassive({
    required this.id,
    required this.name,
    this.description,
    this.modifiers = const ModifierDataSet([]),
    this.applicators = const [],
  });

  factory CombatPassive.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    final modifiers = json['modifiers'] as Map<String, dynamic>? ?? const {};
    return CombatPassive(
      id: _id(json['id'], namespace),
      name: json['name'] as String,
      description: json['customDescription'] as String?,
      modifiers: ModifierDataSet.fromJson(modifiers, namespace: namespace),
      applicators: [
        for (final applicator in _maps(json['combatEffects']))
          EffectApplicator.fromJson(applicator, namespace: namespace),
      ],
    );
  }

  final MelvorId id;
  final String name;

  /// Melvor's hand-written description, when it has one.
  final String? description;

  /// Modifiers on the monster that has this passive.
  final ModifierDataSet modifiers;
  final List<EffectApplicator> applicators;
}
