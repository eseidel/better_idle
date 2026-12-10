import 'dart:math';

import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/prayer.dart';
import 'package:logic/src/types/modifier_names.dart';
import 'package:meta/meta.dart';

/// Why a prayer can't be turned on right now.
enum PrayerBlocker {
  levelTooLow('Prayer level too low'),
  tooManyActive('Only two prayers can be active at once'),
  mixedBooks("Can't mix prayers from different books"),
  unsupportedBook('Unholy and abyssal prayers are not supported yet'),
  notEnoughPoints('Not enough prayer points'),
  raidLocked('Buy Prayer in the Golbin Raid shop first');

  const PrayerBlocker(this.message);

  /// A short explanation to show the player.
  final String message;
}

/// The player's prayer points and which prayers are on.
///
/// Mirrors Melvor's `Player.prayerPoints` and the equipment set's
/// `prayerSelection`. Unlike Melvor, it also remembers the last set of
/// prayers the player turned on, so a set that ran out of points comes back
/// with one tap.
@immutable
class PrayerState {
  const PrayerState({
    this.points = 0,
    this.active = const {},
    this.lastActive = const {},
  }) : assert(points >= 0, 'Prayer points cannot be negative');

  const PrayerState.empty() : this();

  factory PrayerState.fromJson(Map<String, dynamic> json) {
    Set<MelvorId> ids(String key) => (json[key] as List<dynamic>? ?? const [])
        .map((id) => MelvorId.fromJson(id as String))
        .toSet();
    return PrayerState(
      points: json['points'] as int? ?? 0,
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

  /// Prayers that are on.
  final Set<MelvorId> active;

  /// The prayers on after the player last turned one on. Kept when prayers
  /// run out or are turned off, so the set can be restored.
  final Set<MelvorId> lastActive;

  bool isActive(MelvorId id) => active.contains(id);

  bool get hasActive => active.isNotEmpty;

  /// Whether [lastActive] holds prayers that aren't all on.
  bool get canRestore =>
      lastActive.isNotEmpty && !lastActive.every(active.contains);

  Map<String, dynamic> toJson() => {
    'points': points,
    if (active.isNotEmpty) 'active': active.map((id) => id.toJson()).toList(),
    if (lastActive.isNotEmpty)
      'lastActive': lastActive.map((id) => id.toJson()).toList(),
  };

  PrayerState copyWith({
    int? points,
    Set<MelvorId>? active,
    Set<MelvorId>? lastActive,
  }) => PrayerState(
    points: points ?? this.points,
    active: active ?? this.active,
    lastActive: lastActive ?? this.lastActive,
  );

  PrayerState addPoints(int amount) =>
      amount == 0 ? this : copyWith(points: max(0, points + amount));

  /// Turns [id] on and remembers the new set.
  PrayerState activate(MelvorId id) {
    final next = {...active, id};
    return copyWith(active: next, lastActive: next);
  }

  /// Turns [id] off. The remembered set is kept.
  PrayerState deactivate(MelvorId id) =>
      copyWith(active: {...active}..remove(id));

  /// Why [prayer] can't be turned on by a praying character of Prayer
  /// [level] whose costs are [costs], or null if it can (or is already on,
  /// in which case it can always be turned off).
  ///
  /// Follows `Player.togglePrayer` and `Player.canEnablePrayer`: at most two
  /// prayers, all from one book, and enough points for the dearest cost.
  /// Melvor checks the level in its menu; this checks it here.
  PrayerBlocker? blockerFor(
    Prayer prayer, {
    required int level,
    required PrayerCosts costs,
    required PrayerRegistry prayers,
  }) {
    if (isActive(prayer.id)) return null;
    if (prayer.book != PrayerBook.standard) {
      return PrayerBlocker.unsupportedBook;
    }
    if (level < prayer.level) return PrayerBlocker.levelTooLow;
    if (_resolve(prayers).any((p) => p.book != prayer.book)) {
      return PrayerBlocker.mixedBooks;
    }
    if (active.length >= maxActive) return PrayerBlocker.tooManyActive;
    if (costs.maxCost(prayer) > points) return PrayerBlocker.notEnoughPoints;
    return null;
  }

  /// Turns off every prayer, then turns back on those of [lastActive] the
  /// rules allow (see [blockerFor]).
  PrayerState restoreLast({
    required int level,
    required PrayerCosts costs,
    required PrayerRegistry prayers,
  }) => activateOnly(lastActive, level: level, costs: costs, prayers: prayers);

  /// Turns off every prayer, then turns on those of [ids] the rules allow
  /// (see [blockerFor]). [lastActive] is kept as it was, so a partly
  /// restored set isn't forgotten.
  PrayerState activateOnly(
    Set<MelvorId> ids, {
    required int level,
    required PrayerCosts costs,
    required PrayerRegistry prayers,
  }) {
    var state = deactivateAll();
    for (final id in ids) {
      final prayer = prayers.maybeById(id);
      if (prayer == null ||
          state.blockerFor(
                prayer,
                level: level,
                costs: costs,
                prayers: prayers,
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
  /// Mirrors `Player.consumePrayerPoints`: each prayer is paid for, and
  /// rolled for preservation, separately, and as soon as the points left
  /// can't cover the dearest active prayer, every prayer turns off and the
  /// rest go unpaid.
  PrayerState drain(
    PrayerTrigger trigger, {
    required PrayerRegistry prayers,
    required PrayerCosts costs,
    required Random random,
  }) {
    var state = this;
    for (final prayer in _resolve(prayers)) {
      if (!state.isActive(prayer.id) || costs.isFree(prayer)) continue;
      final base = prayer.costFor(trigger);
      if (base <= 0) continue;
      state = state
          .copyWith(points: max(0, state.points - costs.roll(base, random)))
          .deactivateIfUnaffordable(prayers: prayers, costs: costs);
    }
    return state;
  }

  /// Turns every prayer off when [points] can't cover the dearest active
  /// one. A free Protect Item stays on (`Player.disableActivePrayers`).
  PrayerState deactivateIfUnaffordable({
    required PrayerRegistry prayers,
    required PrayerCosts costs,
  }) {
    final active = _resolve(prayers);
    final dearest = active.map(costs.maxCost).fold(0, max);
    if (points >= dearest) return this;
    return deactivateAll(
      keep: {
        for (final prayer in active)
          if (costs.isFree(prayer)) prayer.id,
      },
    );
  }

  /// Prayer XP for dealing [damage] with these prayers on.
  ///
  /// `Player.rewardForDamage` gives a third of the active prayers' summed
  /// per-attack cost per point of damage. Damage here is in Melvor's
  /// internal units, so this divides by its numberMultiplier (10), as
  /// `CombatXpGrant` does. At least 1 XP when any is due.
  int xpForDamage(int damage, PrayerRegistry prayers) {
    if (damage <= 0) return 0;
    final perAttack = _resolve(
      prayers,
    ).fold(0, (sum, prayer) => sum + prayer.pointsPerPlayer);
    if (perAttack <= 0) return 0;
    return max(1, (damage * perAttack / 3 / 10).floor());
  }

  /// The active prayers that exist in [prayers]. A save can name a prayer
  /// from an expansion that is no longer loaded; it is ignored.
  Iterable<Prayer> _resolve(PrayerRegistry prayers) =>
      active.map(prayers.maybeById).nonNulls;

  @override
  bool operator ==(Object other) =>
      other is PrayerState &&
      other.points == points &&
      _setEquals(other.active, active) &&
      _setEquals(other.lastActive, lastActive);

  @override
  int get hashCode => Object.hash(
    points,
    Object.hashAllUnordered(active),
    Object.hashAllUnordered(lastActive),
  );

  static bool _setEquals(Set<MelvorId> a, Set<MelvorId> b) =>
      a.length == b.length && a.containsAll(b);
}

/// The modifiers that change what prayers cost, read once.
@immutable
class PrayerCosts {
  const PrayerCosts({
    this.flatCost = 0,
    this.costPercent = 0,
    this.preservationChance = 0,
    this.freeProtectItem = false,
  });

  factory PrayerCosts.fromModifiers(ModifierAccessors modifiers) => PrayerCosts(
    flatCost: modifiers.flatPrayerPointCost,
    costPercent: modifiers.prayerPointCost,
    preservationChance: modifiers.prayerPointPreservationChance,
    freeProtectItem: modifiers.freeProtectItem > 0,
  );

  static const none = PrayerCosts();

  /// `flatPrayerPointCost`: points added to every cost.
  final int flatCost;

  /// `prayerPointCost`: percent change to every cost.
  final int costPercent;

  /// `prayerPointPreservationChance`: percent chance a cost is waived.
  final int preservationChance;

  /// `freeProtectItem`: Protect Item costs nothing and never turns off.
  final bool freeProtectItem;

  /// Whether [prayer] costs nothing to keep on.
  bool isFree(Prayer prayer) => freeProtectItem && prayer.isProtectItem;

  /// A base cost after the cost modifiers, at least 1
  /// (`Player.applyCostModifiersToPrayerCost`).
  int modifiedCost(int base) =>
      max(((base + flatCost) * (1 + costPercent / 100)).floor(), 1);

  /// The most [prayer] can cost on one event: it stays on only while the
  /// player has this many points (`Player.computePrayerMaxCost`).
  int maxCost(Prayer prayer) =>
      isFree(prayer) ? 0 : modifiedCost(prayer.baseMaxCost);

  /// What one payment of [base] actually costs: the modified cost, or 0 if
  /// preservation (capped at 80%) waives it
  /// (`Player.applyModifiersToPrayerCost`).
  int roll(int base, Random random) {
    final cost = modifiedCost(base);
    final chance = preservationChance.clamp(0, 80);
    if (chance > 0 && random.nextDouble() * 100 < chance) return 0;
    return cost;
  }
}
