import 'package:logic/src/data/action_id.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/currency.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/realm.dart';
import 'package:logic/src/data/shop.dart' show ShopRequirement;
import 'package:logic/src/types/modifier.dart';
import 'package:meta/meta.dart';

/// An agility obstacle that can be built in a course slot.
///
/// Each obstacle belongs to one slot ([category]) of its realm's course,
/// whose level and abyssal level it needs. It provides modifiers while
/// built and rewards when the course runs it.
@immutable
class AgilityObstacle extends SkillAction {
  const AgilityObstacle({
    required super.id,
    required super.name,
    required super.unlockLevel,
    required super.xp,
    required super.duration,
    required this.category,
    this.media,
    this.currencyCosts = CurrencyCosts.empty,
    this.currencyRewards = const [],
    this.modifiers = const ModifierDataSet([]),
    this.requirements = const [],
    super.placement,
    super.recipe,
  }) : super(skill: Skill.agility);

  /// Parses an obstacle of the course in [courses] for its realm.
  factory AgilityObstacle.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
    required Map<Realm, AgilityCourse> courses,
  }) {
    // Parse item costs as inputs
    final itemCosts = json['itemCosts'] as List<dynamic>? ?? [];
    final inputs = <MelvorId, int>{};
    for (final cost in itemCosts) {
      final costMap = cost as Map<String, dynamic>;
      final itemId = MelvorId.fromJsonWithNamespace(
        costMap['id'] as String,
        defaultNamespace: namespace,
      );
      final quantity = costMap['quantity'] as int;
      inputs[itemId] = quantity;
    }

    // Parse currency costs (mainly GP) - stored separately, not as inputs
    final currencyCosts = CurrencyCosts.fromJson(
      json['currencyCosts'] as List<dynamic>?,
    );

    // Parse currency rewards
    final currencyRewards = parseCurrencyStacks(
      json['currencyRewards'] as List<dynamic>?,
    );

    // Parse item rewards as outputs
    final itemRewards = json['itemRewards'] as List<dynamic>? ?? [];
    if (itemRewards.isNotEmpty) {
      throw ArgumentError('itemRewards are not supported: $itemRewards');
    }

    // Parse modifiers (passive bonuses while obstacle is built)
    final modifiersJson = json['modifiers'] as Map<String, dynamic>?;
    final modifiers = modifiersJson != null
        ? ModifierDataSet.fromJson(modifiersJson, namespace: namespace)
        : const ModifierDataSet([]);

    final localId = MelvorId.fromJsonWithNamespace(
      json['id'] as String,
      defaultNamespace: namespace,
    );

    // baseInterval is in milliseconds
    final baseInterval = json['baseInterval'] as int? ?? 3000;

    // The obstacle's slot sets the levels it needs
    // (AgilityCourse.getObstacleLevel, getObstacleAbyssalLevel).
    final category = json['category'] as int;
    final realm = Realm.fromJsonField(json['realm'], namespace: namespace);
    final course = courses[realm];
    if (course == null || category >= course.obstacleSlots.length) {
      throw ArgumentError('No $realm course slot $category for $localId');
    }
    final slot = course.obstacleSlots[category];
    final abyssalXp = json['baseAbyssalExperience'] as int? ?? 0;

    return AgilityObstacle(
      id: ActionId(Skill.agility.id, localId),
      name: json['name'] as String,
      unlockLevel: slot.level,
      placement: realm == Realm.melvor && slot.abyssalLevel == 0
          ? RealmPlacement.melvor
          : RealmPlacement(
              realm: realm,
              abyssalLevel: slot.abyssalLevel,
              abyssalXp: abyssalXp,
            ),
      xp: json['baseExperience'] as int? ?? 0,
      duration: Duration(milliseconds: baseInterval),
      category: json['category'] as int,
      media: json['media'] as String?,
      recipe: Recipe(inputs: inputs),
      currencyCosts: currencyCosts,
      currencyRewards: currencyRewards,
      modifiers: modifiers,
      requirements: ShopRequirement.parseEntryRequirements(
        json['skillRequirements'] as List<dynamic>?,
        namespace: namespace,
      ),
    );
  }

  /// The course slot this obstacle is built in.
  final int category;

  /// The media path for the obstacle icon.
  final String? media;

  /// Currency costs to build this obstacle (e.g., GP).
  final CurrencyCosts currencyCosts;

  /// Currency rewards for completing this obstacle.
  final List<CurrencyStack> currencyRewards;

  /// Passive modifiers applied while this obstacle is built in a course.
  /// These can be positive or negative bonuses that affect the game globally.
  final ModifierDataSet modifiers;

  /// What the player must have before building this obstacle, such as
  /// Thieving 50 for Rooftop Run (`skillRequirements`).
  final List<ShopRequirement> requirements;
}

/// An agility course configuration.
///
/// Defines the obstacle slots and their level requirements.
@immutable
class AgilityCourse {
  const AgilityCourse({
    required this.realm,
    required this.obstacleSlots,
    required this.pillarSlots,
  });

  factory AgilityCourse.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    final obstacleSlots = (json['obstacleSlots'] as List<dynamic>)
        .map(
          (slot) => AgilityObstacleSlot.fromJson(slot as Map<String, dynamic>),
        )
        .toList();

    final pillarSlotsJson = json['pillarSlots'] as List<dynamic>? ?? [];
    final pillarSlots = pillarSlotsJson
        .map((slot) => AgilityPillarSlot.fromJson(slot as Map<String, dynamic>))
        .toList();

    return AgilityCourse(
      realm: Realm.fromJsonField(json['realm'], namespace: namespace),
      obstacleSlots: obstacleSlots,
      pillarSlots: pillarSlots,
    );
  }

  /// The realm this course belongs to.
  final Realm realm;

  /// Each obstacle slot's level requirements, in course order.
  final List<AgilityObstacleSlot> obstacleSlots;

  /// Pillar slot configurations.
  final List<AgilityPillarSlot> pillarSlots;
}

/// An obstacle slot of a course: the levels building in it needs.
@immutable
class AgilityObstacleSlot {
  const AgilityObstacleSlot({required this.level, this.abyssalLevel = 0});

  factory AgilityObstacleSlot.fromJson(Map<String, dynamic> json) =>
      AgilityObstacleSlot(
        level: json['level'] as int,
        abyssalLevel: json['abyssalLevel'] as int? ?? 0,
      );

  /// Agility level required to build in this slot.
  final int level;

  /// Agility abyssal level required to build in this slot, or 0.
  final int abyssalLevel;
}

/// A pillar slot configuration.
@immutable
class AgilityPillarSlot {
  const AgilityPillarSlot({
    required this.level,
    required this.name,
    required this.obstacleCount,
    this.abyssalLevel = 0,
  });

  factory AgilityPillarSlot.fromJson(Map<String, dynamic> json) {
    return AgilityPillarSlot(
      level: json['level'] as int,
      abyssalLevel: json['abyssalLevel'] as int? ?? 0,
      name: json['name'] as String,
      obstacleCount: json['obstacleCount'] as int,
    );
  }

  /// Level required to unlock this pillar slot.
  final int level;

  /// Abyssal level required to unlock this pillar slot, or 0.
  final int abyssalLevel;

  /// Display name of the pillar slot.
  final String name;

  /// Number of obstacles required to use this pillar.
  final int obstacleCount;
}

/// An agility pillar that provides passive bonuses.
@immutable
class AgilityPillar {
  const AgilityPillar({
    required this.id,
    required this.name,
    required this.slot,
    required this.itemCosts,
    this.currencyCosts = CurrencyCosts.empty,
    this.modifiers = const ModifierDataSet([]),
    this.realm = Realm.melvor,
  });

  factory AgilityPillar.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    // Parse item costs
    final itemCostsJson = json['itemCosts'] as List<dynamic>? ?? [];
    final itemCosts = <MelvorId, int>{};
    for (final cost in itemCostsJson) {
      final costMap = cost as Map<String, dynamic>;
      final itemId = MelvorId.fromJsonWithNamespace(
        costMap['id'] as String,
        defaultNamespace: namespace,
      );
      final quantity = costMap['quantity'] as int;
      itemCosts[itemId] = quantity;
    }

    // Parse currency costs
    final currencyCosts = CurrencyCosts.fromJson(
      json['currencyCosts'] as List<dynamic>?,
    );

    return AgilityPillar(
      id: MelvorId.fromJsonWithNamespace(
        json['id'] as String,
        defaultNamespace: namespace,
      ),
      name: json['name'] as String,
      slot: json['slot'] as int,
      itemCosts: itemCosts,
      currencyCosts: currencyCosts,
      modifiers: ModifierDataSet.fromJson(
        json['modifiers'] as Map<String, dynamic>? ?? const {},
        namespace: namespace,
      ),
      realm: Realm.fromJsonField(json['realm'], namespace: namespace),
    );
  }

  /// The unique ID for this pillar.
  final MelvorId id;

  /// Display name of the pillar.
  final String name;

  /// Which pillar slot this pillar can be placed in.
  final int slot;

  /// Item costs to build this pillar.
  final Map<MelvorId, int> itemCosts;

  /// Currency costs to build this pillar.
  final CurrencyCosts currencyCosts;

  /// Passive modifiers while this pillar is active.
  final ModifierDataSet modifiers;

  /// The realm whose course this pillar is built in.
  final Realm realm;
}

/// Unified registry for all agility-related data.
@immutable
class AgilityRegistry {
  AgilityRegistry({
    required List<AgilityObstacle> obstacles,
    required List<AgilityCourse> courses,
    required List<AgilityPillar> pillars,
  }) : _obstacles = obstacles,
       _courses = courses,
       _pillars = pillars {
    _byId = {for (final o in _obstacles) o.id.localId: o};
  }

  final List<AgilityObstacle> _obstacles;
  final List<AgilityCourse> _courses;
  final List<AgilityPillar> _pillars;
  late final Map<MelvorId, AgilityObstacle> _byId;

  /// All agility obstacle actions.
  List<AgilityObstacle> get obstacles => _obstacles;

  /// All agility courses.
  List<AgilityCourse> get courses => _courses;

  /// All agility pillars.
  List<AgilityPillar> get pillars => _pillars;

  /// Look up an agility obstacle by its local ID.
  AgilityObstacle? byId(MelvorId localId) => _byId[localId];

  /// Returns the course for a given realm, or null if not found.
  AgilityCourse? courseForRealm(Realm realm) {
    for (final course in _courses) {
      if (course.realm == realm) {
        return course;
      }
    }
    return null;
  }

  /// The obstacles that can be built in [slot] of [realm]'s course.
  List<AgilityObstacle> obstaclesForSlot(int slot, Realm realm) => [
    for (final obstacle in _obstacles)
      if (obstacle.category == slot && obstacle.placement.realm == realm)
        obstacle,
  ];

  /// The pillars that can be built in [slot] of [realm]'s course.
  List<AgilityPillar> pillarsForSlot(int slot, Realm realm) => [
    for (final pillar in _pillars)
      if (pillar.slot == slot && pillar.realm == realm) pillar,
  ];

  /// Pillar slot [slot] of [realm]'s course, or null if it has none.
  AgilityPillarSlot? pillarSlot(int slot, Realm realm) {
    final slots = courseForRealm(realm)?.pillarSlots;
    return slots != null && slot < slots.length ? slots[slot] : null;
  }

  /// Looks up a pillar by its ID.
  AgilityPillar? pillarById(MelvorId id) {
    for (final pillar in _pillars) {
      if (pillar.id == id) return pillar;
    }
    return null;
  }
}
