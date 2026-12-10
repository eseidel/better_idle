import 'dart:math';

import 'package:logic/src/data/combat_effects/combat_effect.dart'
    show EffectApplicator;
import 'package:logic/src/data/damage_type.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/types/conditional_modifier.dart';
import 'package:logic/src/types/modifier.dart';
import 'package:meta/meta.dart';

/// Which set of prayers a prayer belongs to.
///
/// Only prayers from one book may be active at once (Melvor's
/// `Player.togglePrayer` rejects mixing them).
enum PrayerBook {
  /// The base game's prayers, paid for with prayer points.
  standard,

  /// Into the Abyss's unholy prayers, which need unholy gear to use and scale
  /// with the player's unholy marks.
  unholy,

  /// Into the Abyss's abyssal prayers, paid for with soul points.
  abyssal;

  /// Whether this book's prayers are paid for with soul points rather than
  /// prayer points (`ActivePrayer.useSoulPoints`).
  bool get usesSoulPoints => this == abyssal;
}

/// The events that cost prayer points while a prayer is active.
enum PrayerTrigger {
  /// The player attacks (`Player.attack`).
  playerAttack,

  /// The enemy attacks the player, hit or miss (`Player.postAttack`).
  enemyAttack,

  /// The player regenerates hitpoints (`Player.regen`).
  regen,
}

/// A prayer the player can activate in combat for a stream of modifiers,
/// paid for with prayer points, or soul points for [PrayerBook.abyssal].
@immutable
class Prayer {
  const Prayer({
    required this.id,
    required this.name,
    required this.level,
    this.media,
    this.abyssalLevel = 0,
    this.pointsPerPlayer = 0,
    this.pointsPerEnemy = 0,
    this.pointsPerRegen = 0,
    this.modifiers = const ModifierDataSet([]),
    this.enemyModifiers = const ModifierDataSet([]),
    this.conditionalModifiers = const [],
    this.book = PrayerBook.standard,
    this.combatEffects = const [],
    this.allowedDamageTypes,
  });

  factory Prayer.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    ModifierDataSet parseModifiers(String key) {
      final modifiers = json[key] as Map<String, dynamic>?;
      return modifiers == null
          ? const ModifierDataSet([])
          : ModifierDataSet.fromJson(modifiers, namespace: namespace);
    }

    final allowed = json['allowedDamageTypeIDs'] as List<dynamic>?;
    final book = json['isAbyssal'] == true
        ? PrayerBook.abyssal
        : json['isUnholy'] == true
        ? PrayerBook.unholy
        : PrayerBook.standard;
    return Prayer(
      id: MelvorId.fromJsonWithNamespace(
        json['id'] as String,
        defaultNamespace: namespace,
      ),
      name: json['name'] as String,
      media: (json['media'] as String?)?.split('?').first,
      level: json['level'] as int,
      abyssalLevel: json['abyssalLevel'] as int? ?? 0,
      pointsPerPlayer: json['pointsPerPlayer'] as int? ?? 0,
      pointsPerEnemy: json['pointsPerEnemy'] as int? ?? 0,
      pointsPerRegen: json['pointsPerRegen'] as int? ?? 0,
      modifiers: parseModifiers('modifiers'),
      enemyModifiers: parseModifiers('enemyModifiers'),
      conditionalModifiers: [
        for (final conditional
            in (json['conditionalModifiers'] as List<dynamic>? ?? const [])
                .cast<Map<String, dynamic>>())
          ConditionalModifier.fromJson(conditional, namespace: namespace),
      ],
      book: book,
      combatEffects: EffectApplicator.listFromJson(
        json['combatEffects'],
        namespace: namespace,
      ),
      allowedDamageTypes: allowed == null
          ? null
          : {
              for (final id in allowed)
                DamageType.fromJsonField(id, namespace: namespace),
            },
    );
  }

  /// Protect Item keeps the player's gear on death. The `freeProtectItem`
  /// modifier makes it cost nothing.
  static const protectItemId = MelvorId('melvorF:Protect_Item');

  final MelvorId id;
  final String name;
  final String? media;

  /// Prayer level needed to activate it.
  final int level;

  /// Abyssal Prayer level needed to activate it; 0 when there is none.
  final int abyssalLevel;

  /// Points spent each time the player attacks.
  final int pointsPerPlayer;

  /// Points spent each time the enemy attacks the player.
  final int pointsPerEnemy;

  /// Points spent each time the player regenerates hitpoints.
  final int pointsPerRegen;

  /// Modifiers given to the player while the prayer is active.
  final ModifierDataSet modifiers;

  /// Modifiers given to the enemy while the prayer is active.
  final ModifierDataSet enemyModifiers;

  /// Modifiers given to the player or the enemy while the prayer is active
  /// and their condition holds (Defile's while the enemy is cursed).
  final List<ConditionalModifier> conditionalModifiers;

  /// [conditionalModifiers] as they apply with [unholyMultiplier]
  /// ([modifierMultiplier]; `BaseManager.computeActiveConditionalModifiers`
  /// scales an unholy prayer's).
  List<ConditionalModifier> conditionalModifiersFor(num unholyMultiplier) {
    final multiplier = modifierMultiplier(unholyMultiplier);
    if (multiplier == 0) return const [];
    if (multiplier == 1) return conditionalModifiers;
    return [
      for (final conditional in conditionalModifiers)
        conditional.scaled(multiplier, negative: multiplier),
    ];
  }

  /// Effects the player applies in combat while the prayer is active.
  final List<EffectApplicator> combatEffects;

  final PrayerBook book;

  /// The damage types the player may deal while this prayer is on, or null
  /// for any. Base-game prayers allow Normal and Pure; abyssal ones
  /// Abyssal, Eternal and Pure.
  final Set<DamageType>? allowedDamageTypes;

  /// How strongly this prayer's modifiers apply: fully, or for an unholy
  /// prayer, [unholyMultiplier] times, the Unholy Mark stacks on the enemy
  /// (`Player.addPrayerModifiers`, `updateUnholyPrayerMultiplier`).
  num modifierMultiplier(num unholyMultiplier) =>
      book == PrayerBook.unholy ? unholyMultiplier : 1;

  /// Whether the player can turn this prayer on dealing [damageType]
  /// (`BasePrayer.canUseWithDamageType`).
  bool canUseWith(DamageType damageType) =>
      allowedDamageTypes?.contains(damageType) ?? true;

  /// Points spent on one [trigger] event, before modifiers.
  int costFor(PrayerTrigger trigger) => switch (trigger) {
    PrayerTrigger.playerAttack => pointsPerPlayer,
    PrayerTrigger.enemyAttack => pointsPerEnemy,
    PrayerTrigger.regen => pointsPerRegen,
  };

  /// Whether this prayer is Protect Item.
  bool get isProtectItem => id == protectItemId;

  /// The largest of the three per-event costs, before modifiers.
  ///
  /// Melvor keeps a prayer on only while the player can pay this
  /// (`Player.computePrayerMaxCost`).
  int get baseMaxCost =>
      max(pointsPerPlayer, max(pointsPerEnemy, pointsPerRegen));

  /// Whether using this prayer trains Prayer: only prayers paid for on the
  /// player's attack do (`Player.rewardXPAndPetsForDamage`). Abyssal
  /// prayers train abyssal Prayer, and only with Abyssal damage.
  bool get grantsXp => pointsPerPlayer > 0;
}

/// Every prayer in the loaded data.
@immutable
class PrayerRegistry {
  PrayerRegistry(List<Prayer> prayers)
    : all = List.unmodifiable(_byUnlockLevel(prayers)),
      _byId = {for (final prayer in prayers) prayer.id: prayer};

  const PrayerRegistry.empty() : all = const [], _byId = const {};

  /// Every prayer, ordered by the level that unlocks it.
  final List<Prayer> all;
  final Map<MelvorId, Prayer> _byId;

  /// Returns the prayer with [id], or throws if there is none.
  Prayer byId(MelvorId id) =>
      _byId[id] ?? (throw StateError('Missing prayer with id: $id'));

  /// Returns the prayer with [id], or null if there is none.
  Prayer? maybeById(MelvorId id) => _byId[id];

  static List<Prayer> _byUnlockLevel(List<Prayer> prayers) =>
      [...prayers]..sort(
        (a, b) => a.abyssalLevel != b.abyssalLevel
            ? a.abyssalLevel.compareTo(b.abyssalLevel)
            : a.level.compareTo(b.level),
      );

  /// Prayers from [book], ordered by unlock level.
  List<Prayer> inBook(PrayerBook book) =>
      all.where((p) => p.book == book).toList();
}
