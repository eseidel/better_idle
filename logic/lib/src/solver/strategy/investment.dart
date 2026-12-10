/// Permanent investments the strategic layer weighs (#889): a shop skill
/// upgrade, agility obstacles built into the course, an agility pillar, or
/// a level of an Astrology constellation's modifier.
///
/// An investment costs GP and maybe items, may need skill levels, and once
/// made changes rates for good. The projection buys it when the GP covers
/// it and the levels are met, making its items first; the controller does
/// the same on the engine.
library;

import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/currency.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/realm.dart';
import 'package:logic/src/data/shop.dart';
import 'package:logic/src/state.dart';
import 'package:logic/src/types/modifier.dart';
import 'package:meta/meta.dart';

/// A farming plot unlocked with GP: one more crop growing at a time.
@immutable
class PlotInvestment extends Investment {
  const PlotInvestment(this.plot);

  final FarmingPlot plot;

  @override
  String get name => plot.id.localId;

  @override
  int? gpCost(GlobalState state) {
    var total = 0;
    for (final cost in plot.currencyCosts.costs) {
      if (cost.currency != Currency.gp) return null;
      total += cost.amount;
    }
    return total;
  }

  @override
  Map<MelvorId, int> itemCost(GlobalState state) => const {};

  @override
  Iterable<SkillLevelRequirement> levelRequirements(GlobalState state) => [
    SkillLevelRequirement(skill: Skill.farming, level: plot.level),
  ];

  @override
  bool isEligible(GlobalState state) =>
      !state.unlockedPlots.contains(plot.id) &&
      state.unmetPlotRequirement(plot) == null;

  @override
  GlobalState apply(GlobalState state) =>
      state.copyWith(unlockedPlots: {...state.unlockedPlots, plot.id});

  @override
  GlobalState buy(GlobalState state) =>
      state.unlockPlot(plot.id) ??
      (throw StateError('Cannot unlock ${plot.id}'));

  @override
  bool touches(Skill skill) => skill == Skill.farming;

  @override
  bool operator ==(Object other) =>
      other is PlotInvestment && other.plot.id == plot.id;

  @override
  int get hashCode => plot.id.hashCode;
}

/// The next plot to unlock in each farming category of the Melvor realm:
/// the first locked one, as the game lists them (cheapest first).
Iterable<PlotInvestment> plotInvestments(GlobalState state) sync* {
  final farming = state.registries.farming;
  for (final category in farming.categoriesForRealm(Realm.melvor)) {
    for (final plot in farming.plotsForCategory(category.id)) {
      if (plot.abyssalLevel > 0 || state.unlockedPlots.contains(plot.id)) {
        continue;
      }
      yield PlotInvestment(plot);
      break;
    }
  }
}

/// A permanent investment toward a goal.
@immutable
sealed class Investment {
  const Investment();

  String get name;

  /// The GP it costs from [state], or null if it costs anything the
  /// strategic layer can't plan for (a currency nothing it trains earns).
  int? gpCost(GlobalState state);

  /// The items it costs from [state]; the projection makes them first.
  Map<MelvorId, int> itemCost(GlobalState state);

  /// The skill levels it needs, for the projection's rate boundaries.
  Iterable<SkillLevelRequirement> levelRequirements(GlobalState state);

  /// Whether [state] could make it now, given the GP and items: its
  /// requirements met and nothing it depends on missing.
  bool isEligible(GlobalState state);

  /// [state] with it made and not paid for: the projection charges GP and
  /// items itself.
  GlobalState apply(GlobalState state);

  /// [state] with it bought on the engine, paying its GP and items.
  /// Throws if [state] can't pay.
  GlobalState buy(GlobalState state);

  /// Whether every modifier it adds can touch [skill]'s rates.
  bool touches(Skill skill);

  @override
  String toString() => name;
}

/// A shop skill upgrade: an axe, a pickaxe, Master of Nature.
@immutable
class ShopInvestment extends Investment {
  const ShopInvestment(this.purchase);

  final ShopPurchase purchase;

  @override
  String get name => purchase.name;

  @override
  int? gpCost(GlobalState state) {
    if (purchase.cost.items.isNotEmpty) return null;
    final costs = purchase.cost.currencyCosts(
      bankSlotsPurchased: state.shop.bankSlotsPurchased,
      hasMerchantsPermit: state.hasMerchantsPermit,
    );
    if (costs.length != 1 || costs.single.$1 != Currency.gp) return null;
    return costs.single.$2;
  }

  @override
  Map<MelvorId, int> itemCost(GlobalState state) => const {};

  @override
  Iterable<SkillLevelRequirement> levelRequirements(GlobalState state) =>
      state.registries.shop.skillLevelRequirements(purchase);

  @override
  bool isEligible(GlobalState state) =>
      state.registries.shop
          .visiblePurchases(state.shop.purchaseCounts, gameMode: state.gameMode)
          .contains(purchase) &&
      levelRequirements(
        state,
      ).every((r) => state.skillState(r.skill).skillLevel >= r.level);

  @override
  GlobalState apply(GlobalState state) =>
      state.copyWith(shop: state.shop.withPurchase(purchase.id));

  @override
  GlobalState buy(GlobalState state) =>
      apply(state).addCurrency(Currency.gp, -gpCost(state)!);

  @override
  bool touches(Skill skill) => purchase.contains.modifiers.skillIntervalSkillIds
      .any((id) => id == skill.id);

  @override
  bool operator ==(Object other) =>
      other is ShopInvestment && other.purchase == purchase;

  @override
  int get hashCode => purchase.hashCode;
}

/// Agility obstacles built into the next empty slots of the Melvor course,
/// in slot order. An obstacle's modifiers apply only while every slot
/// before it is built (`AgilityCourseState.activeObstacleCount`), so an
/// obstacle worth having in slot 5 comes with fillers for the slots before
/// it.
@immutable
class CourseInvestment extends Investment {
  CourseInvestment(this.firstSlot, this.obstacles)
    : assert(obstacles.isNotEmpty, 'builds nothing');

  /// The slot the first of [obstacles] goes in.
  final int firstSlot;

  /// The obstacles, one per slot from [firstSlot] on.
  final List<AgilityObstacle> obstacles;

  /// The obstacle the investment is for: the last; the others fill the
  /// slots before it.
  AgilityObstacle get target => obstacles.last;

  @override
  String get name {
    if (obstacles.length == 1) return target.name;
    final fillers = obstacles.take(obstacles.length - 1).map((o) => o.name);
    return '${target.name} (after ${fillers.join(', ')})';
  }

  @override
  int? gpCost(GlobalState state) {
    var total = 0;
    for (final obstacle in obstacles) {
      for (final MapEntry(key: currency, value: amount)
          in state.agilityObstacleBuildCosts(obstacle).currencies.entries) {
        if (currency != Currency.gp) return null;
        total += amount;
      }
    }
    return total;
  }

  @override
  Map<MelvorId, int> itemCost(GlobalState state) {
    final total = <MelvorId, int>{};
    for (final obstacle in obstacles) {
      for (final MapEntry(:key, :value)
          in state.agilityObstacleBuildCosts(obstacle).items.entries) {
        total[key] = (total[key] ?? 0) + value;
      }
    }
    return total;
  }

  @override
  Iterable<SkillLevelRequirement> levelRequirements(GlobalState state) => [
    SkillLevelRequirement(skill: Skill.agility, level: target.unlockLevel),
    for (final obstacle in obstacles)
      ...obstacle.requirements.whereType<SkillLevelRequirement>(),
  ];

  @override
  bool isEligible(GlobalState state) =>
      state.agility.course(Realm.melvor).activeObstacleCount == firstSlot &&
      obstacles.every((o) => state.unmetAgilityRequirements(o).isEmpty);

  @override
  GlobalState apply(GlobalState state) {
    var agility = state.agility;
    for (var i = 0; i < obstacles.length; i++) {
      agility = agility.withObstacle(
        Realm.melvor,
        firstSlot + i,
        obstacles[i].id,
      );
    }
    return state.copyWith(agility: agility);
  }

  @override
  GlobalState buy(GlobalState state) {
    var s = state;
    for (var i = 0; i < obstacles.length; i++) {
      s = s.buildAgilityObstacle(firstSlot + i, obstacles[i].id);
    }
    return s;
  }

  /// Every obstacle touches Agility: the course is how Agility trains, so
  /// each one built changes its XP rate (#1002). Other skills are touched
  /// as [_modifiersTouch] says.
  @override
  bool touches(Skill skill) =>
      skill == Skill.agility ||
      obstacles.any((o) => _modifiersTouch(o.modifiers, skill));

  @override
  bool operator ==(Object other) =>
      other is CourseInvestment &&
      other.firstSlot == firstSlot &&
      _sameObstacles(other.obstacles, obstacles);

  @override
  int get hashCode => Object.hash(firstSlot, Object.hashAll(obstacles));
}

/// The control for scoring [inner]: costs the same and is made at the same
/// point, but changes nothing. A projection that makes it differs from one
/// that makes [inner] only by [inner]'s effect on rates. Each purchase also
/// splits a stage, and re-solving there alone can shave a projection by a
/// percent (mastery moves rates only between stages); without the control,
/// that passed for a payback.
@immutable
class PlaceboInvestment extends Investment {
  const PlaceboInvestment(this.inner);

  final Investment inner;

  @override
  String get name => 'placebo for ${inner.name}';

  @override
  int? gpCost(GlobalState state) => inner.gpCost(state);

  @override
  Map<MelvorId, int> itemCost(GlobalState state) => inner.itemCost(state);

  @override
  Iterable<SkillLevelRequirement> levelRequirements(GlobalState state) =>
      inner.levelRequirements(state);

  @override
  bool isEligible(GlobalState state) => inner.isEligible(state);

  @override
  GlobalState apply(GlobalState state) => state;

  @override
  GlobalState buy(GlobalState state) =>
      throw UnsupportedError('A placebo is only projected');

  @override
  bool touches(Skill skill) => inner.touches(skill);

  @override
  bool operator ==(Object other) =>
      other is PlaceboInvestment && other.inner == inner;

  @override
  int get hashCode => Object.hash(PlaceboInvestment, inner);
}

/// An agility pillar built into its slot of the Melvor course. Its
/// modifiers apply only while the course has the slot's obstacle count
/// built, so it is a candidate only then.
@immutable
class PillarInvestment extends Investment {
  const PillarInvestment(this.pillar);

  final AgilityPillar pillar;

  @override
  String get name => pillar.name;

  @override
  int? gpCost(GlobalState state) {
    final currencies = state.agilityPillarBuildCosts(pillar).currencies;
    if (currencies.keys.any((c) => c != Currency.gp)) return null;
    return currencies[Currency.gp] ?? 0;
  }

  @override
  Map<MelvorId, int> itemCost(GlobalState state) =>
      state.agilityPillarBuildCosts(pillar).items;

  @override
  Iterable<SkillLevelRequirement> levelRequirements(GlobalState state) => [
    if (state.registries.agility.pillarSlot(pillar.slot, pillar.realm)
        case final slot?)
      SkillLevelRequirement(skill: Skill.agility, level: slot.level),
  ];

  @override
  bool isEligible(GlobalState state) {
    final slot = state.registries.agility.pillarSlot(pillar.slot, pillar.realm);
    final course = state.agility.course(pillar.realm);
    return slot != null &&
        course.pillars[pillar.slot] == null &&
        course.activeObstacleCount >= slot.obstacleCount &&
        state.isAgilityPillarSlotUnlocked(pillar.slot, pillar.realm);
  }

  @override
  GlobalState apply(GlobalState state) => state.copyWith(
    agility: state.agility.withPillar(pillar.realm, pillar.slot, pillar.id),
  );

  @override
  GlobalState buy(GlobalState state) => state.buildAgilityPillar(pillar);

  @override
  bool touches(Skill skill) => _modifiersTouch(pillar.modifiers, skill);

  @override
  bool operator ==(Object other) =>
      other is PillarInvestment && other.pillar == pillar;

  @override
  int get hashCode => pillar.hashCode;
}

/// One more level of an Astrology constellation's modifier, bought with
/// stardust ([AstrologyModifierType.standard]) or golden stardust
/// ([AstrologyModifierType.unique]). It needs the constellation's mastery
/// level, which the projection accrues; the stardust is made by studying.
@immutable
class AstrologyInvestment extends Investment {
  const AstrologyInvestment(
    this.constellation,
    this.type,
    this.index,
    this.level,
  );

  final AstrologyAction constellation;
  final AstrologyModifierType type;

  /// Which of the constellation's modifiers of [type].
  final int index;

  /// The modifier's level once bought (1 for the first purchase).
  final int level;

  AstrologyModifier get modifier => constellation.modifiersOf(type)[index];

  @override
  String get name =>
      '${constellation.name} ${type.name} ${index + 1} level $level';

  @override
  int? gpCost(GlobalState state) => 0;

  @override
  Map<MelvorId, int> itemCost(GlobalState state) => {
    type.currencyItemId: ?state.astrologyUpgradeCost(
      constellation,
      modifier,
      level - 1,
    ),
  };

  @override
  Iterable<SkillLevelRequirement> levelRequirements(GlobalState state) => [
    SkillLevelRequirement(
      skill: Skill.astrology,
      level: constellation.unlockLevel,
    ),
  ];

  int _levelIn(GlobalState state) =>
      state.astrology.stateFor(constellation.id.localId).levelFor(type, index);

  @override
  bool isEligible(GlobalState state) =>
      _levelIn(state) == level - 1 &&
      state.skillState(Skill.astrology).skillLevel >=
          constellation.unlockLevel &&
      state.isAstrologyModifierUnlocked(constellation, modifier);

  @override
  GlobalState apply(GlobalState state) {
    final id = constellation.id.localId;
    return state.copyWith(
      astrology: state.astrology.withConstellationState(
        id,
        state.astrology.stateFor(id).withIncrementedLevel(type, index),
      ),
    );
  }

  @override
  GlobalState buy(GlobalState state) => state.purchaseAstrologyModifier(
    constellationId: constellation.id.localId,
    modifierType: type,
    modifierIndex: index,
  );

  @override
  bool touches(Skill skill) => _modifiersTouch(modifier.modifiers, skill);

  @override
  bool operator ==(Object other) =>
      other is AstrologyInvestment &&
      other.constellation == constellation &&
      other.type == type &&
      other.index == index &&
      other.level == level;

  @override
  int get hashCode => Object.hash(constellation, type, index, level);
}

/// Whether [modifiers] touch [skill]: a modifier scoped to it, or one of
/// the unscoped skilling modifiers; unscoped combat modifiers (max hit,
/// evasion) don't count.
bool _modifiersTouch(ModifierDataSet modifiers, Skill skill) =>
    modifiers.modifiers.any(
      (m) => m.entries.any(
        (e) => switch (e.scope?.skillId) {
          final id? => id == skill.id,
          null => _unscopedSkillingModifiers.contains(m.name),
        },
      ),
    );

/// Modifiers that move every skill's rates when they have no skill scope.
const _unscopedSkillingModifiers = {
  'skillXP',
  'masteryXP',
  'skillInterval',
  'skillPreservationChance',
  'skillItemDoublingChance',
  'globalItemDoublingChance',
  'currencyGain',
};

bool _sameObstacles(List<AgilityObstacle> a, List<AgilityObstacle> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// The course investments open from [state] for a goal training [skills]:
/// for each Melvor obstacle in a slot at or after the next empty one whose
/// modifiers touch one of [skills], that obstacle with the cheapest filler
/// for each slot before it. Obstacles that cost a currency other than GP
/// (slayer coins) aren't planned.
List<CourseInvestment> courseInvestments(GlobalState state, Set<Skill> skills) {
  final course = state.registries.agility.courseForRealm(Realm.melvor);
  if (course == null) return const [];
  final next = state.agility.course(Realm.melvor).activeObstacleCount;
  final bySlot = <int, List<AgilityObstacle>>{};
  for (final obstacle in state.registries.agility.obstacles) {
    if (obstacle.placement.realm != Realm.melvor) continue;
    if (obstacle.category < next) continue;
    if (CourseInvestment(0, [obstacle]).gpCost(state) == null) continue;
    bySlot.putIfAbsent(obstacle.category, () => []).add(obstacle);
  }
  int value(AgilityObstacle o) => courseValue(state, CourseInvestment(0, [o]));
  // The cheapest obstacle per slot.
  final filler = <int, AgilityObstacle>{
    for (final MapEntry(key: slot, value: options) in bySlot.entries)
      slot: options.reduce((a, b) => value(b) < value(a) ? b : a),
  };
  final result = <CourseInvestment>[];
  for (var slot = next; slot < course.obstacleSlots.length; slot++) {
    for (final obstacle in bySlot[slot] ?? const <AgilityObstacle>[]) {
      if (!skills.any(CourseInvestment(slot, [obstacle]).touches)) continue;
      final before = [for (var s = next; s < slot; s++) filler[s]];
      if (before.contains(null)) break;
      result.add(
        CourseInvestment(next, [...before.cast<AgilityObstacle>(), obstacle]),
      );
    }
  }
  return result;
}

/// What [investment] costs from [state] in GP, counting its items at what
/// they sell for.
int courseValue(GlobalState state, CourseInvestment investment) =>
    (investment.gpCost(state) ?? 0) +
    investment
        .itemCost(state)
        .entries
        .fold(
          0,
          (total, e) =>
              total + e.value * state.registries.items.byId(e.key).sellsFor,
        );

/// The pillars open from [state] for a goal training [skills]: each Melvor
/// pillar whose slot is empty and whose modifiers touch one of [skills].
/// A pillar's slot needs the course's obstacles built before it does
/// anything ([PillarInvestment.isEligible]).
List<PillarInvestment> pillarInvestments(
  GlobalState state,
  Set<Skill> skills,
) => [
  for (final pillar in state.registries.agility.pillars)
    if (pillar.realm == Realm.melvor &&
        state.agility.course(Realm.melvor).pillars[pillar.slot] == null &&
        skills.any(PillarInvestment(pillar).touches))
      PillarInvestment(pillar),
];

/// The Astrology investments open from [state] for a goal training
/// [skills]: the next level of each Melvor constellation modifier (bought
/// with stardust or golden stardust) that touches one of [skills] and that
/// [reached]'s mastery of the constellation unlocks.
List<AstrologyInvestment> astrologyInvestments(
  GlobalState state,
  GlobalState reached,
  Set<Skill> skills,
) {
  const types = [AstrologyModifierType.standard, AstrologyModifierType.unique];
  return [
    for (final constellation in state.registries.astrology.actions)
      if (constellation.placement.realm == Realm.melvor)
        for (final type in types)
          for (final (index, modifier)
              in constellation.modifiersOf(type).indexed)
            if (reached.isAstrologyModifierUnlocked(constellation, modifier) &&
                skills.any((s) => _modifiersTouch(modifier.modifiers, s)))
              if (state.astrology
                      .stateFor(constellation.id.localId)
                      .levelFor(type, index)
                  case final level when level < modifier.maxCount)
                AstrologyInvestment(constellation, type, index, level + 1),
  ];
}
