// cspell:words Dragonbreath onhit prehit
/// Special attacks: the attacks monsters, weapons and spells can use in
/// place of a normal one (Melvor's `attacks` data, attacks2.js
/// `SpecialAttack`).
library;

import 'package:logic/src/data/combat_effects/combat_effect.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:meta/meta.dart';

/// An attack style a [SpecialAttack] can be limited to.
enum SpecialAttackType {
  melee,
  ranged,
  magic;

  factory SpecialAttackType.fromJson(String json) =>
      values.firstWhere((type) => type.name == json);
}

/// The parameter of an effect on the target that adds hits to an attack,
/// and is removed when the attack ends (Mark of Death stacks).
typedef ConsumedEffect = ({MelvorId effectId, String parameter});

/// One attack a character can make: how many hits, how far apart, what
/// each deals and what it applies.
///
/// A normal attack is [SpecialAttack.normal]; every other attack comes from
/// data and is interpreted by the combat loop, with no per-attack code.
@immutable
class SpecialAttack {
  const SpecialAttack({
    required this.id,
    required this.name,
    required this.damage,
    this.description = '',
    this.defaultChance = 0,
    this.prehitEffects = const [],
    this.onhitEffects = const [],
    this.cantMiss = false,
    this.minAccuracy,
    this.attackCount = 1,
    this.attackIntervalMs = 0,
    this.lifesteal = 0,
    this.canNormalAttack = false,
    this.isDragonbreath = false,
    this.usesRunesPerProc = false,
    this.usesPrayerPointsPerProc = false,
    this.attackTypes,
    this.consumesEffect,
    this.extraRunes = const {},
  });

  factory SpecialAttack.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    MelvorId id(Object? value) => MelvorId.fromJsonWithNamespace(
      value! as String,
      defaultNamespace: namespace,
    );
    List<EffectApplicator> applicators(String key) => [
      for (final entry in json[key] as List<dynamic>? ?? const [])
        EffectApplicator.fromJson(
          entry as Map<String, dynamic>,
          namespace: namespace,
        ),
    ];
    final consumes = json['consumesEffect'] as Map<String, dynamic>?;
    final attackTypes = json['attackTypes'] as List<dynamic>?;
    return SpecialAttack(
      id: id(json['id']),
      name: json['name'] as String,
      description: json['description'] as String? ?? '',
      defaultChance: json['defaultChance'] as num? ?? 0,
      damage: [
        for (final entry in json['damage'] as List<dynamic>? ?? const [])
          _damageFromJson(entry as Map<String, dynamic>),
      ],
      prehitEffects: applicators('prehitEffects'),
      onhitEffects: applicators('onhitEffects'),
      cantMiss: json['cantMiss'] as bool? ?? false,
      minAccuracy: json['minAccuracy'] as num?,
      attackCount: json['attackCount'] as int? ?? 1,
      attackIntervalMs: json['attackInterval'] as int? ?? 0,
      lifesteal: json['lifesteal'] as num? ?? 0,
      canNormalAttack: json['canNormalAttack'] as bool? ?? false,
      isDragonbreath: json['isDragonbreath'] as bool? ?? false,
      usesRunesPerProc: json['usesRunesPerProc'] as bool? ?? false,
      usesPrayerPointsPerProc:
          json['usesPrayerPointsPerProc'] as bool? ?? false,
      attackTypes: attackTypes == null
          ? null
          : {
              for (final type in attackTypes)
                SpecialAttackType.fromJson(type as String),
            },
      consumesEffect: consumes == null
          ? null
          : (
              effectId: id(consumes['effectID']),
              parameter: consumes['paramName'] as String,
            ),
      extraRunes: {
        for (final entry
            in json['extraRuneConsumption'] as List<dynamic>? ?? const [])
          id((entry as Map<String, dynamic>)['id']): entry['quantity'] as int,
      },
    );
  }

  /// A plain attack: one hit between min and max hit (game.normalAttack).
  static const normal = SpecialAttack(
    id: MelvorId('melvorD:Normal'),
    name: 'Normal Attack',
    damage: [normalDamage],
  );

  /// One hit of min to max hit, as a [DamageRoll].
  static const normalDamage = DamageRoll(
    character: DamageRollCharacter.attacker,
    maxRoll: DamageRollType.maxHit,
    maxPercent: 100,
    roll: true,
    minRoll: DamageRollType.minHit,
    minPercent: 100,
  );

  final MelvorId id;
  final String name;

  /// Melvor's description template, with `${...}` placeholders.
  final String description;

  /// Percent chance to use this attack, unless the user overrides it.
  final num defaultChance;

  /// Damage of each hit: the sum of the terms that apply to that hit.
  final List<DamageRoll> damage;

  /// Applied before each hit is rolled.
  final List<EffectApplicator> prehitEffects;

  /// Applied when a hit lands.
  final List<EffectApplicator> onhitEffects;

  /// Whether hits always land, when the attacker's accuracy is at least
  /// [minAccuracy].
  final bool cantMiss;

  /// The accuracy [cantMiss] needs; null means any.
  final num? minAccuracy;

  /// Hits in one use of the attack.
  final int attackCount;

  /// Milliseconds between hits after the first.
  final int attackIntervalMs;

  /// Percent of damage dealt healed, on top of the attacker's lifesteal.
  final num lifesteal;

  /// Whether this attack is passed over while one of its effects is still
  /// active (isAttackAlreadyActive), so it is not reapplied every turn.
  final bool canNormalAttack;

  /// Whether the target's `dragonBreathDamage` modifier scales its damage.
  final bool isDragonbreath;

  /// Whether a magic user pays runes for every hit, not just the first.
  final bool usesRunesPerProc;

  /// Whether prayers are paid for every hit, not just the first.
  final bool usesPrayerPointsPerProc;

  /// The attack styles a player can use it with; null means all.
  final Set<SpecialAttackType>? attackTypes;

  /// An effect on the target whose parameter adds hits, and which the
  /// attack removes when it ends.
  final ConsumedEffect? consumesEffect;

  /// Runes paid on top of the spell's on each paid hit.
  final Map<MelvorId, int> extraRunes;

  /// Whether a hit by an attacker with [accuracy] always lands.
  bool cantMissWith(num accuracy) =>
      cantMiss && accuracy >= (minAccuracy ?? double.negativeInfinity);

  bool get isNormal => identical(this, normal) || id == normal.id;

  /// The damage terms of hit number [hit] (0-based): those for every hit
  /// plus those for that hit only (damageReducer's attackCount check).
  Iterable<DamageRoll> damageForHit(int hit) => damage.where(
    (term) => term.attackCount == null || term.attackCount == hit,
  );

  @override
  String toString() => 'SpecialAttack($id)';
}

/// attacks2.js `constructDamageFromData`: `Normal` damage is a share of the
/// attacker's min to max hit; `Custom` damage is a [DamageRoll] as written.
DamageRoll _damageFromJson(Map<String, dynamic> json) {
  if (json['damageType'] == 'Normal') {
    final amplitude = json['amplitude'] as num;
    return DamageRoll(
      character: DamageRollCharacter.attacker,
      maxRoll: DamageRollType.maxHit,
      maxPercent: amplitude,
      roll: true,
      minRoll: DamageRollType.minHit,
      minPercent: amplitude,
      attackCount: json['attackCount'] as int?,
    );
  }
  return DamageRoll.fromJson(json);
}

/// An attack and its percent chance to be chosen.
typedef AttackChance = ({SpecialAttack attack, num chance});

/// Chooses each turn's attack from [attacks] by chance; whatever chance is
/// left over is a normal attack (Enemy/Player.computeAttackSelection).
/// Chances over 100 in total are scaled down to 100.
@immutable
class AttackSelection {
  AttackSelection(List<AttackChance> attacks) : attacks = _normalize(attacks);

  /// Always a normal attack.
  static final none = AttackSelection(const []);

  /// Every possible attack with its chance, summing to 100. Specials come
  /// first; a normal attack, if any chance is left, last.
  final List<AttackChance> attacks;

  bool get hasSpecials => attacks.any((entry) => !entry.attack.isNormal);

  static List<AttackChance> _normalize(List<AttackChance> attacks) {
    final total = attacks.fold<num>(0, (sum, entry) => sum + entry.chance);
    if (total > 100) {
      return [
        for (final entry in attacks)
          (attack: entry.attack, chance: entry.chance * 100 / total),
      ];
    }
    return [
      ...attacks,
      if (total < 100) (attack: SpecialAttack.normal, chance: 100 - total),
    ];
  }

  /// The attack for a roll in [0, 100) (queueNextAction).
  SpecialAttack pick(double roll) {
    num total = 0;
    for (final entry in attacks) {
      total += entry.chance;
      if (total > roll) return entry.attack;
    }
    return attacks.isEmpty ? SpecialAttack.normal : attacks.last.attack;
  }
}
