import 'dart:math';

import 'package:logic/src/data/damage_type.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/prayer.dart';
import 'package:logic/src/types/modifier_names.dart';
import 'package:meta/meta.dart';

/// Why a prayer can't be turned on right now.
enum PrayerBlocker {
  levelTooLow('Prayer level too low'),
  abyssalLevelTooLow('Abyssal Prayer level too low'),
  wrongDamageType("Can't be used with the damage your weapon deals"),
  tooManyActive('Only two prayers can be active at once'),
  mixedBooks("Can't mix prayers from different books"),
  needsUnholyGear('Equip two unholy items to use unholy prayers'),
  notEnoughPoints('Not enough prayer points'),
  notEnoughSoulPoints('Not enough soul points'),
  raidLocked('Buy Prayer in the Golbin Raid shop first');

  const PrayerBlocker(this.message);

  /// A short explanation to show the player.
  final String message;
}

/// How many prayers paid prayer points in one drain: `standard` ones and
/// `unholy` ones. Abyssal prayers pay soul points and aren't counted.
typedef PrayerPayments = ({int standard, int unholy});

/// The player's prayer and soul points and which prayers are on.
///
/// Mirrors Melvor's `Player.prayerPoints`, `Player.soulPoints` and the
/// equipment set's `prayerSelection`. Unlike Melvor, it also remembers the
/// last set of prayers the player turned on, so a set that ran out of
/// points comes back with one tap.
@immutable
class PrayerState {
  const PrayerState({
    this.points = 0,
    this.soulPoints = 0,
    this.active = const {},
    this.lastActive = const {},
  }) : assert(points >= 0, 'Prayer points cannot be negative'),
       assert(soulPoints >= 0, 'Soul points cannot be negative');

  const PrayerState.empty() : this();

  factory PrayerState.fromJson(Map<String, dynamic> json) {
    Set<MelvorId> ids(String key) => (json[key] as List<dynamic>? ?? const [])
        .map((id) => MelvorId.fromJson(id as String))
        .toSet();
    return PrayerState(
      points: json['points'] as int? ?? 0,
      soulPoints: json['soulPoints'] as int? ?? 0,
      active: ids('active'),
      lastActive: ids('lastActive'),
    );
  }

  static PrayerState? maybeFromJson(dynamic json) {
    if (json == null) return null;
    return PrayerState.fromJson(json as Map<String, dynamic>);
  }

  /// Melvor's limit on active prayers (`Player.togglePrayer`).
  static const maxActive = 2;

  /// Current prayer points.
  final int points;

  /// Current soul points, which pay for abyssal prayers.
  final int soulPoints;

  /// Prayers that are on.
  final Set<MelvorId> active;

  /// The prayers on after the player last turned one on. Kept when prayers
  /// run out or are turned off, so the set can be restored.
  final Set<MelvorId> lastActive;

  bool isActive(MelvorId id) => active.contains(id);

  /// The points that pay for [prayer]: soul points for an abyssal prayer,
  /// prayer points otherwise.
  int pointsFor(Prayer prayer) =>
      prayer.book.usesSoulPoints ? soulPoints : points;

  bool get hasActive => active.isNotEmpty;

  /// Whether [lastActive] holds prayers that aren't all on.
  bool get canRestore =>
      lastActive.isNotEmpty && !lastActive.every(active.contains);

  Map<String, dynamic> toJson() => {
    'points': points,
    if (soulPoints > 0) 'soulPoints': soulPoints,
    if (active.isNotEmpty) 'active': active.map((id) => id.toJson()).toList(),
    if (lastActive.isNotEmpty)
      'lastActive': lastActive.map((id) => id.toJson()).toList(),
  };

  PrayerState copyWith({
    int? points,
    int? soulPoints,
    Set<MelvorId>? active,
    Set<MelvorId>? lastActive,
  }) => PrayerState(
    points: points ?? this.points,
    soulPoints: soulPoints ?? this.soulPoints,
    active: active ?? this.active,
    lastActive: lastActive ?? this.lastActive,
  );

  PrayerState addPoints(int amount) =>
      amount == 0 ? this : copyWith(points: max(0, points + amount));

  PrayerState addSoulPoints(int amount) =>
      amount == 0 ? this : copyWith(soulPoints: max(0, soulPoints + amount));

  /// Spends [amount] of the points that pay for [prayer], down to 0.
  PrayerState _spendFor(Prayer prayer, int amount) =>
      prayer.book.usesSoulPoints ? addSoulPoints(-amount) : addPoints(-amount);

  /// Turns [id] on and remembers the new set.
  PrayerState activate(MelvorId id) {
    final next = {...active, id};
    return copyWith(active: next, lastActive: next);
  }

  /// Turns [id] off. The remembered set is kept.
  PrayerState deactivate(MelvorId id) =>
      copyWith(active: {...active}..remove(id));

  /// Why [prayer] can't be turned on by a praying character of Prayer
  /// [level] and abyssal Prayer [abyssalLevel] whose costs are [costs], or
  /// null if it can (or is already on, in which case it can always be
  /// turned off).
  ///
  /// Follows `Player.togglePrayer` and `Player.canEnablePrayer`: usable
  /// with the player's [damageType], an unholy prayer only with
  /// [unholyAllowed] (two unholy items worn), at most two prayers, all from
  /// one book, and enough of the book's points for the dearest cost.
  /// Melvor checks the levels in its menu; this checks them here.
  PrayerBlocker? blockerFor(
    Prayer prayer, {
    required int level,
    required PrayerCosts costs,
    required PrayerRegistry prayers,
    int abyssalLevel = 0,
    DamageType damageType = DamageType.normal,
    bool unholyAllowed = false,
  }) {
    if (isActive(prayer.id)) return null;
    if (level < prayer.level) return PrayerBlocker.levelTooLow;
    if (abyssalLevel < prayer.abyssalLevel) {
      return PrayerBlocker.abyssalLevelTooLow;
    }
    if (!prayer.canUseWith(damageType)) return PrayerBlocker.wrongDamageType;
    if (prayer.book == PrayerBook.unholy && !unholyAllowed) {
      return PrayerBlocker.needsUnholyGear;
    }
    if (_resolve(prayers).any((p) => p.book != prayer.book)) {
      return PrayerBlocker.mixedBooks;
    }
    if (active.length >= maxActive) return PrayerBlocker.tooManyActive;
    if (costs.maxCost(prayer) > pointsFor(prayer)) {
      return prayer.book.usesSoulPoints
          ? PrayerBlocker.notEnoughSoulPoints
          : PrayerBlocker.notEnoughPoints;
    }
    return null;
  }

  /// Turns off every prayer, then turns back on those of [lastActive] the
  /// rules allow (see [blockerFor]).
  PrayerState restoreLast({
    required int level,
    required PrayerCosts costs,
    required PrayerRegistry prayers,
    int abyssalLevel = 0,
    DamageType damageType = DamageType.normal,
    bool unholyAllowed = false,
  }) => activateOnly(
    lastActive,
    level: level,
    abyssalLevel: abyssalLevel,
    costs: costs,
    prayers: prayers,
    damageType: damageType,
    unholyAllowed: unholyAllowed,
  );

  /// Turns off every prayer, then turns on those of [ids] the rules allow
  /// (see [blockerFor]). [lastActive] is kept as it was, so a partly
  /// restored set isn't forgotten.
  PrayerState activateOnly(
    Set<MelvorId> ids, {
    required int level,
    required PrayerCosts costs,
    required PrayerRegistry prayers,
    int abyssalLevel = 0,
    DamageType damageType = DamageType.normal,
    bool unholyAllowed = false,
  }) {
    var state = deactivateAll();
    for (final id in ids) {
      final prayer = prayers.maybeById(id);
      if (prayer == null ||
          state.blockerFor(
                prayer,
                level: level,
                abyssalLevel: abyssalLevel,
                costs: costs,
                prayers: prayers,
                damageType: damageType,
                unholyAllowed: unholyAllowed,
              ) !=
              null) {
        continue;
      }
      state = state.activate(prayer.id);
    }
    return state.copyWith(lastActive: lastActive);
  }

  /// Turns off every prayer except those in [keep].
  PrayerState deactivateAll({Set<MelvorId> keep = const {}}) =>
      copyWith(active: active.where(keep.contains).toSet());

  /// Pays for every active prayer's cost for [trigger].
  ///
  /// Mirrors `Player.consumePrayerPoints` and `Player.consumeSoulPoints`:
  /// each prayer is paid for, and rolled for preservation, separately, and
  /// as soon as the points left can't cover the dearest active prayer, every
  /// prayer turns off and the rest go unpaid. With [unholyOnly], only the
  /// unholy prayers pay. [onPaid] hears each prayer as it is paid for.
  PrayerState drain(
    PrayerTrigger trigger, {
    required PrayerRegistry prayers,
    required PrayerCosts costs,
    required Random random,
    bool unholyOnly = false,
    void Function(Prayer prayer)? onPaid,
  }) {
    var state = this;
    for (final prayer in _resolve(prayers)) {
      if (!state.isActive(prayer.id) || costs.isFree(prayer)) continue;
      if (unholyOnly && prayer.book != PrayerBook.unholy) continue;
      final base = prayer.costFor(trigger);
      if (base <= 0) continue;
      onPaid?.call(prayer);
      state = state
          ._spendFor(prayer, costs.roll(prayer, base, random))
          .deactivateIfUnaffordable(prayers: prayers, costs: costs);
    }
    return state;
  }

  /// Turns every prayer off when the points paying for an active prayer
  /// can't cover it. A free Protect Item stays on
  /// (`Player.disableActivePrayers`).
  PrayerState deactivateIfUnaffordable({
    required PrayerRegistry prayers,
    required PrayerCosts costs,
  }) {
    final active = _resolve(prayers);
    if (active.every((p) => pointsFor(p) >= costs.maxCost(p))) return this;
    return deactivateAll(
      keep: {
        for (final prayer in active)
          if (costs.isFree(prayer)) prayer.id,
      },
    );
  }

  /// Prayer XP for dealing [damage] with these prayers on.
  ///
  /// `Player.rewardXPAndPetsForDamage` gives a third of the active
  /// non-abyssal prayers' summed per-attack cost per point of damage. Damage
  /// here is in internal hit points, so this divides by the game mode's
  /// [numberMultiplier], as `CombatXpGrant` does.
  double xpForDamage(
    int damage,
    PrayerRegistry prayers, {
    required int numberMultiplier,
  }) => _xpForDamage(
    damage,
    prayers,
    abyssal: false,
    numberMultiplier: numberMultiplier,
  );

  /// Abyssal Prayer XP for dealing [damage] as Abyssal damage: as
  /// [xpForDamage], from the active abyssal prayers.
  double abyssalXpForDamage(
    int damage,
    PrayerRegistry prayers, {
    required int numberMultiplier,
  }) => _xpForDamage(
    damage,
    prayers,
    abyssal: true,
    numberMultiplier: numberMultiplier,
  );

  double _xpForDamage(
    int damage,
    PrayerRegistry prayers, {
    required bool abyssal,
    required int numberMultiplier,
  }) {
    if (damage <= 0) return 0;
    var perAttack = 0;
    for (final prayer in _resolve(prayers)) {
      if ((prayer.book == PrayerBook.abyssal) == abyssal) {
        perAttack += prayer.pointsPerPlayer;
      }
    }
    return damage / numberMultiplier * perAttack / 3;
  }

  /// The active prayers that exist in [prayers]. A save can name a prayer
  /// from an expansion that is no longer loaded; it is ignored.
  Iterable<Prayer> _resolve(PrayerRegistry prayers) =>
      active.map(prayers.maybeById).nonNulls;

  @override
  bool operator ==(Object other) =>
      other is PrayerState &&
      other.points == points &&
      other.soulPoints == soulPoints &&
      _setEquals(other.active, active) &&
      _setEquals(other.lastActive, lastActive);

  @override
  int get hashCode => Object.hash(
    points,
    soulPoints,
    Object.hashAllUnordered(active),
    Object.hashAllUnordered(lastActive),
  );

  static bool _setEquals(Set<MelvorId> a, Set<MelvorId> b) =>
      a.length == b.length && a.containsAll(b);
}

/// The modifiers that change what one kind of point cost costs: prayer
/// points or soul points.
@immutable
class PointCosts {
  const PointCosts({
    this.flat = 0,
    this.percent = 0,
    this.preservationChance = 0,
    this.preservationChancePerPoint = 0,
  });

  static const none = PointCosts();

  /// Points added to every cost (`flatPrayerPointCost`,
  /// `flatSoulPointCost`).
  final int flat;

  /// Percent change to every cost (`prayerPointCost`, `soulPointCost`).
  final int percent;

  /// Percent chance a cost is waived, capped at 80 when rolled.
  final int preservationChance;

  /// Percent added to [preservationChance] per point a payment costs
  /// (`prayerPointPreservationChancePerPoint`, the Book of Prayers), so a
  /// dearer payment is likelier waived.
  final int preservationChancePerPoint;

  /// A base cost after the cost modifiers, at least 1
  /// (`Player.applyCostModifiersToPrayerCost`,
  /// `Player.applyCostModifiersToSoulPointCost`).
  int modifiedCost(int base) =>
      max(((base + flat) * (1 + percent / 100)).floor(), 1);

  /// What one payment of [base] actually costs: the modified cost, or 0 if
  /// preservation waives it (`Player.applyPreservationToPrayerCost`,
  /// `Player.applyPreservationToSoulPointCost`).
  int roll(int base, Random random) {
    final cost = modifiedCost(base);
    final chance = (preservationChance + preservationChancePerPoint * cost)
        .clamp(0, 80);
    if (chance > 0 && random.nextDouble() * 100 < chance) return 0;
    return cost;
  }
}

/// The modifiers that change what prayers cost, read once.
@immutable
class PrayerCosts {
  const PrayerCosts({
    this.prayerPoints = PointCosts.none,
    this.unholyPrayerPoints = PointCosts.none,
    this.soulPoints = PointCosts.none,
    this.freeProtectItem = false,
  });

  factory PrayerCosts.fromModifiers(ModifierAccessors modifiers) => PrayerCosts(
    prayerPoints: PointCosts(
      flat: modifiers.flatPrayerPointCost,
      percent: modifiers.prayerPointCost,
      preservationChance: modifiers.prayerPointPreservationChance,
      preservationChancePerPoint:
          modifiers.prayerPointPreservationChancePerPoint,
    ),
    // Player.applyPreservationToPrayerCost adds
    // unholyPrayerPointPreservationChance for unholy prayers.
    unholyPrayerPoints: PointCosts(
      flat: modifiers.flatPrayerPointCost,
      percent: modifiers.prayerPointCost,
      preservationChance:
          modifiers.prayerPointPreservationChance +
          modifiers.unholyPrayerPointPreservationChance,
      preservationChancePerPoint:
          modifiers.prayerPointPreservationChancePerPoint,
    ),
    soulPoints: PointCosts(
      flat: modifiers.flatSoulPointCost,
      percent: modifiers.soulPointCost,
      preservationChance:
          modifiers.soulPointPreservationChance +
          modifiers.soulPointPreservationChanceBypass,
    ),
    freeProtectItem: modifiers.freeProtectItem > 0,
  );

  static const none = PrayerCosts();

  /// What prayer point costs cost.
  final PointCosts prayerPoints;

  /// What unholy prayers' prayer point costs cost.
  final PointCosts unholyPrayerPoints;

  /// What soul point costs cost (abyssal prayers).
  final PointCosts soulPoints;

  /// `freeProtectItem`: Protect Item costs nothing and never turns off.
  final bool freeProtectItem;

  /// The cost modifiers for the points that pay for [prayer].
  PointCosts of(Prayer prayer) => switch (prayer.book) {
    PrayerBook.standard => prayerPoints,
    PrayerBook.unholy => unholyPrayerPoints,
    PrayerBook.abyssal => soulPoints,
  };

  /// Whether [prayer] costs nothing to keep on.
  bool isFree(Prayer prayer) => freeProtectItem && prayer.isProtectItem;

  /// The most [prayer] can cost on one event: it stays on only while the
  /// player has this many points (`Player.computePrayerMaxCost`,
  /// `Player.computeSoulPointMaxCost`).
  int maxCost(Prayer prayer) =>
      isFree(prayer) ? 0 : of(prayer).modifiedCost(prayer.baseMaxCost);

  /// What one payment of [base] toward [prayer] actually costs (see
  /// [PointCosts.roll]).
  int roll(Prayer prayer, int base, Random random) =>
      of(prayer).roll(base, random);
}
