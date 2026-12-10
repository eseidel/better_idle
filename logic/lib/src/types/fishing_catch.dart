import 'dart:math';

import 'package:logic/src/data/fishing.dart';
import 'package:logic/src/data/items.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/types/drop.dart';
import 'package:logic/src/types/inventory.dart';
import 'package:meta/meta.dart';

/// What a fishing catch turns out to be. Each catch is exactly one of these
/// (Melvor: `FishingRewardType`).
enum FishingCatch {
  /// The fish: the primary product, with full XP.
  fish,

  /// A junk item, worth 1 XP.
  junk,

  /// An item from the realm's special table, with full XP.
  special,
}

/// The chances (0 to 1) of each [FishingCatch], summing to 1 (Melvor:
/// `FishingAreaChances`).
@immutable
class FishingCatchChances {
  const FishingCatchChances({
    required this.fish,
    required this.junk,
    required this.special,
  });

  /// The area's own chances, before modifiers.
  FishingCatchChances.ofArea(FishingArea area)
    : this(
        fish: area.fishChance,
        junk: area.junkChance,
        special: area.specialChance,
      );

  final double fish;
  final double junk;
  final double special;

  /// The chance of a [kind] catch.
  double chanceOf(FishingCatch kind) => switch (kind) {
    FishingCatch.fish => fish,
    FishingCatch.junk => junk,
    FishingCatch.special => special,
  };

  /// The area's chances with the fishing modifiers applied, in Melvor's
  /// order (`Fishing.getAreaChances`): [bonusSpecial] (bonusFishingSpecial
  /// Chance) takes from junk first, then fish; [fishToSpecial]
  /// (fishingSpecialChance) moves fish to special; [noJunk] (cannotFishJunk)
  /// turns all junk into fish. Amounts are percentage points.
  FishingCatchChances withModifiers({
    required num bonusSpecial,
    required num fishToSpecial,
    required bool noJunk,
  }) {
    var chances = _addBonusSpecial(
      bonusSpecial / 100,
    )._shiftFishToSpecial(fishToSpecial / 100);
    if (noJunk) chances = chances._shiftJunkToFish(chances.junk);
    return chances;
  }

  FishingCatchChances _addBonusSpecial(double amount) {
    final fromJunk = amount.clamp(-special, junk);
    final fromFish = (amount - fromJunk).clamp(-(special + fromJunk), fish);
    return FishingCatchChances(
      fish: fish - fromFish,
      junk: junk - fromJunk,
      special: special + fromJunk + fromFish,
    );
  }

  FishingCatchChances _shiftFishToSpecial(double amount) {
    final shift = amount.clamp(-special, fish);
    return FishingCatchChances(
      fish: fish - shift,
      junk: junk,
      special: special + shift,
    );
  }

  FishingCatchChances _shiftJunkToFish(double amount) {
    final shift = amount.clamp(-fish, junk);
    return FishingCatchChances(
      fish: fish + shift,
      junk: junk - shift,
      special: special,
    );
  }

  /// One roll for what a catch is (`FishingAreaChances.rollForRewardType`).
  FishingCatch roll(Random random) {
    final r = random.nextDouble();
    if (r < fish) return FishingCatch.fish;
    if (r < fish + junk) return FishingCatch.junk;
    return FishingCatch.special;
  }

  @override
  bool operator ==(Object other) =>
      other is FishingCatchChances &&
      other.fish == fish &&
      other.junk == junk &&
      other.special == special;

  @override
  int get hashCode => Object.hash(fish, junk, special);

  @override
  String toString() =>
      'FishingCatchChances(fish: $fish, junk: $junk, special: $special)';
}

/// A fishing completion's catch: the fish, a junk item or a special item,
/// decided by one roll on [chances] (Melvor: `Fishing.actionRewards`).
///
/// The tick loop rolls with the modified chances
/// (`FishingCatchChances.withModifiers`); [roll] and [expectedItems] use the
/// area's own.
@immutable
class FishingCatchDrop extends Droppable {
  const FishingCatchDrop({
    required this.fish,
    required this.chances,
    this.junk,
    this.special,
  });

  /// The area's fish.
  final Drop fish;

  /// The junk items, or null if the game has none.
  final DropTable? junk;

  /// The realm's special items, or null if the realm has none; such a
  /// catch gives the fish instead.
  final DropTable? special;

  /// The area's chances, before modifiers.
  final FishingCatchChances chances;

  /// The table [kind] draws from, or null for the fish.
  DropTable? tableFor(FishingCatch kind) => switch (kind) {
    FishingCatch.fish => null,
    FishingCatch.junk => junk,
    FishingCatch.special => special,
  };

  /// What a catch of [kind] gives, before any quantity modifiers.
  ItemStack catchOf(FishingCatch kind, ItemRegistry items, Random random) =>
      tableFor(kind)?.roll(items, random) ?? fish.toItemStack(items);

  @override
  ItemStack roll(ItemRegistry items, Random random) =>
      catchOf(chances.roll(random), items, random);

  @override
  Map<MelvorId, double> get expectedItems {
    final result = <MelvorId, double>{};
    void add(Map<MelvorId, double> items, double chance) {
      for (final MapEntry(:key, :value) in items.entries) {
        result[key] = (result[key] ?? 0) + value * chance;
      }
    }

    for (final kind in FishingCatch.values) {
      final chance = chances.chanceOf(kind);
      if (chance <= 0) continue;
      add(tableFor(kind)?.expectedItems ?? fish.expectedItems, chance);
    }
    return result;
  }
}
