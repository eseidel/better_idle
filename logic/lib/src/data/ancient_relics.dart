import 'dart:math';

import 'package:logic/src/data/actions.dart' show Skill;
import 'package:logic/src/data/combat_effects/combat_effect.dart'
    show EffectApplicator;
import 'package:logic/src/data/display_order.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/realm.dart';
import 'package:logic/src/data/shop.dart';
import 'package:logic/src/json.dart';
import 'package:logic/src/types/conditional_modifier.dart';
import 'package:logic/src/types/drop.dart';
import 'package:logic/src/types/modifier.dart';
import 'package:meta/meta.dart';

/// A permanent bonus found by training a skill in Ancient Relics mode
/// (`AncientRelic` in ancientRelics.js).
///
/// Each skill has a set of five relics per realm and a master relic that
/// the set grants once all five are found.
@immutable
class AncientRelic {
  const AncientRelic({
    required this.id,
    required this.name,
    required this.skillId,
    required this.number,
    this.modifiers = const ModifierDataSet([]),
    this.conditionalModifiers = const [],
    this.enemyModifiers = const ModifierDataSet([]),
    this.combatEffects = const [],
  });

  factory AncientRelic.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    ModifierDataSet modifierSet(String key) => ModifierDataSet.fromJson(
      json[key] as Map<String, dynamic>? ?? const {},
      namespace: namespace,
    );
    return AncientRelic(
      id: MelvorId.fromJsonWithNamespace(
        json['id'] as String,
        defaultNamespace: namespace,
      ),
      name: json['name'] as String,
      skillId: MelvorId.fromJsonWithNamespace(
        json['skillID'] as String,
        defaultNamespace: namespace,
      ),
      number: json['number'] as int,
      modifiers: modifierSet('modifiers'),
      conditionalModifiers:
          maybeList<ConditionalModifier>(
            json['conditionalModifiers'],
            (e) => ConditionalModifier.fromJson(e, namespace: namespace),
          ) ??
          const [],
      enemyModifiers: modifierSet('enemyModifiers'),
      combatEffects: EffectApplicator.listFromJson(
        json['combatEffects'],
        namespace: namespace,
      ),
    );
  }

  final MelvorId id;
  final String name;

  /// The skill whose relic set holds this relic.
  final MelvorId skillId;

  /// 1 to 5 for the findable relics, 6 for the master relic.
  final int number;

  /// Modifiers the relic grants once found.
  final ModifierDataSet modifiers;

  /// Modifiers the relic grants while a condition holds.
  final List<ConditionalModifier> conditionalModifiers;

  /// Modifiers the relic gives the enemy the player fights.
  final ModifierDataSet enemyModifiers;

  /// Effects the player applies in combat once the relic is found.
  final List<EffectApplicator> combatEffects;

  /// Whether this is a set's master relic, granted for finding the rest
  /// (Melvor names relics past number 5 "Master Relic").
  bool get isMaster => number > 5;

  @override
  String toString() => 'AncientRelic($id)';
}

/// One relic a set can be found by rolling for (`AncientRelicDrop`).
@immutable
class AncientRelicDrop {
  const AncientRelicDrop({
    required this.relicId,
    required this.chance,
    this.requirements = const [],
  });

  factory AncientRelicDrop.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) => AncientRelicDrop(
    relicId: MelvorId.fromJsonWithNamespace(
      json['relicID'] as String,
      defaultNamespace: namespace,
    ),
    chance: DropChanceCalculator.fromJson(
      json['chance'] as Map<String, dynamic>,
    ),
    requirements: [
      for (final req
          in (json['requirements'] as List<dynamic>? ?? const [])
              .cast<Map<String, dynamic>>())
        ShopRequirement.fromJson(req, namespace: namespace),
    ],
  );

  final MelvorId relicId;

  /// The chance, as a probability, that one action finds this relic.
  final DropChanceCalculator chance;

  /// What must hold for the relic to be rolled for at all.
  final List<ShopRequirement> requirements;
}

/// A skill's relics in one realm (`AncientRelicSet`): five to find and a
/// master relic for finding them all.
@immutable
class AncientRelicSet {
  const AncientRelicSet({
    required this.skill,
    required this.realm,
    required this.drops,
    required this.masterRelicId,
    this.levelUpUnlocks = const [],
    this.abyssalLevelUpUnlocks = const [],
  });

  factory AncientRelicSet.fromJson(
    Map<String, dynamic> json, {
    required Skill skill,
    required String namespace,
  }) {
    List<int> levels(String key) =>
        (json[key] as List<dynamic>? ?? const []).cast<int>();
    return AncientRelicSet(
      skill: skill,
      realm: Realm.fromJsonField(json['realmID'], namespace: namespace),
      drops: [
        for (final drop
            in (json['relicDrops'] as List<dynamic>)
                .cast<Map<String, dynamic>>())
          AncientRelicDrop.fromJson(drop, namespace: namespace),
      ],
      masterRelicId: MelvorId.fromJsonWithNamespace(
        json['completedRelicID'] as String,
        defaultNamespace: namespace,
      ),
      levelUpUnlocks: levels('levelUpUnlocks'),
      abyssalLevelUpUnlocks: levels('abyssalLevelUpUnlocks'),
    );
  }

  final Skill skill;
  final Realm realm;

  /// The relics that can be found, in the order they are rolled for.
  final List<AncientRelicDrop> drops;

  /// The relic granted once every relic in [drops] is found.
  final MelvorId masterRelicId;

  /// Skill levels that each hand over one random missing relic on being
  /// reached.
  final List<int> levelUpUnlocks;

  /// Abyssal levels that each hand over one random missing relic.
  final List<int> abyssalLevelUpUnlocks;

  /// Whether every relic of the set is among [found].
  bool isComplete(Set<MelvorId> found) =>
      drops.every((drop) => found.contains(drop.relicId));

  /// The relics of the set not yet among [found], in roll order.
  List<MelvorId> missing(Set<MelvorId> found) => [
    for (final drop in drops)
      if (!found.contains(drop.relicId)) drop.relicId,
  ];

  /// The relic, if any, one completed action finds
  /// (`Skill.rollForAncientRelics`): each missing relic whose
  /// [AncientRelicDrop.requirements] [meetsRequirements] is rolled in
  /// order, and the first hit is the only one found.
  ///
  /// [level] is the skill level the action rolls at, for level-scaled
  /// chances; [chancePercent] is `ancientRelicLocationChance`.
  MelvorId? roll({
    required Set<MelvorId> found,
    required int level,
    required num chancePercent,
    required bool Function(ShopRequirement requirement) meetsRequirements,
    required Random random,
  }) {
    for (final drop in drops) {
      if (found.contains(drop.relicId)) continue;
      if (!drop.requirements.every(meetsRequirements)) continue;
      final chance =
          drop.chance.calculate(actionLevel: level) * (1 + chancePercent / 100);
      if (random.nextDouble() < chance) return drop.relicId;
    }
    return null;
  }

  /// The relics handed over for levelling from [oldLevel] to [newLevel]
  /// (`Skill.unlockAncientRelicsOnLevelUp`): one random missing relic per
  /// [levelUpUnlocks] entry crossed, or per [abyssalLevelUpUnlocks] entry
  /// when [abyssal].
  List<MelvorId> unlockedByLevelUp({
    required Set<MelvorId> found,
    required int oldLevel,
    required int newLevel,
    required Random random,
    bool abyssal = false,
  }) {
    final unlocks = abyssal ? abyssalLevelUpUnlocks : levelUpUnlocks;
    final crossed = unlocks
        .where((level) => oldLevel < level && newLevel >= level)
        .length;
    if (crossed == 0) return const [];
    final candidates = missing(found)..shuffle(random);
    return candidates.take(crossed).toList();
  }
}

/// Every Ancient Relic and relic set in the loaded data.
@immutable
class AncientRelicRegistry {
  AncientRelicRegistry({
    required List<AncientRelic> relics,
    required List<AncientRelicSet> sets,
    List<Skill> skillOrder = const [],
  }) : _relics = {for (final relic in relics) relic.id: relic},
       _sets = {for (final set in sets) (set.skill, set.realm): set},
       skills = List.unmodifiable([
         ...skillOrder.where((s) => sets.any((set) => set.skill == s)),
         for (final skill in Skill.values)
           if (!skillOrder.contains(skill) &&
               sets.any((set) => set.skill == skill))
             skill,
       ]);

  const AncientRelicRegistry.empty()
    : _relics = const {},
      _sets = const {},
      skills = const [];

  final Map<MelvorId, AncientRelic> _relics;
  final Map<(Skill, Realm), AncientRelicSet> _sets;

  /// The skills with relics, in Melvor's relic menu order.
  final List<Skill> skills;

  bool get isEmpty => _sets.isEmpty;

  /// The relic with [id]; throws if there is none.
  AncientRelic byId(MelvorId id) =>
      _relics[id] ?? (throw StateError('Missing ancient relic: $id'));

  /// [skill]'s relic set in [realm], or null if it has none there.
  AncientRelicSet? setFor(Skill skill, Realm realm) => _sets[(skill, realm)];

  /// [skill]'s relic sets, one per realm, Melvor's first.
  List<AncientRelicSet> setsFor(Skill skill) => [
    for (final realm in Realm.values) ?_sets[(skill, realm)],
  ];

  /// The relics in effect given the [found] ones: each found relic, and
  /// the master relic of every complete set (`Skill.addProvidedStats`).
  List<AncientRelic> activeRelics(Set<MelvorId> found) {
    if (found.isEmpty) return const [];
    return [
      for (final id in found) ?_relics[id],
      for (final set in _sets.values)
        if (set.isComplete(found)) ?_relics[set.masterRelicId],
    ];
  }
}

/// Parses relics (top-level `ancientRelics`), each skill's
/// `ancientRelicSets` and the `ancientRelicsDisplayOrder`.
AncientRelicRegistry parseAncientRelics(List<Map<String, dynamic>> dataFiles) {
  final relics = <AncientRelic>[];
  final sets = <AncientRelicSet>[];
  final order = <DisplayOrderEntry>[];
  for (final json in dataFiles) {
    final namespace = json['namespace'] as String;
    final data = json['data'] as Map<String, dynamic>?;
    if (data == null) continue;
    for (final relic
        in (data['ancientRelics'] as List<dynamic>? ?? const [])
            .cast<Map<String, dynamic>>()) {
      relics.add(AncientRelic.fromJson(relic, namespace: namespace));
    }
    for (final entry
        in (data['ancientRelicsDisplayOrder'] as List<dynamic>? ?? const [])
            .cast<Map<String, dynamic>>()) {
      order.add(DisplayOrderEntry.fromJson(entry, namespace: namespace));
    }
    for (final skillJson
        in (data['skillData'] as List<dynamic>? ?? const [])
            .cast<Map<String, dynamic>>()) {
      final setsJson =
          (skillJson['data'] as Map<String, dynamic>)['ancientRelicSets'];
      if (setsJson is! List<dynamic>) continue;
      final skill = Skill.maybeFromId(
        MelvorId.fromJsonWithNamespace(
          skillJson['skillID'] as String,
          defaultNamespace: namespace,
        ),
      );
      // Skills this game does not implement have no relics yet.
      if (skill == null) continue;
      for (final setJson in setsJson.cast<Map<String, dynamic>>()) {
        sets.add(
          AncientRelicSet.fromJson(setJson, skill: skill, namespace: namespace),
        );
      }
    }
  }
  return AncientRelicRegistry(
    relics: relics,
    sets: sets,
    skillOrder: computeDisplayOrder(
      order,
    ).map(Skill.maybeFromId).nonNulls.toList(),
  );
}
