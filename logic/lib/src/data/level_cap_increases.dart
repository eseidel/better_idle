import 'dart:math';

import 'package:logic/src/data/actions.dart' show Skill;
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/shop.dart';
import 'package:meta/meta.dart';

/// Which of a skill's levels a [SkillLevelCapIncrease] raises the cap of.
enum LevelCapType {
  standard,
  abyssal;

  static LevelCapType fromJson(String value) => switch (value) {
    'Standard' => standard,
    'Abyssal' => abyssal,
    _ => throw ArgumentError.value(value, 'levelType'),
  };
}

/// One skill's cap raised by [increase] levels, never past [maximum]
/// (`SkillCapIncrease` in gamemode.js).
@immutable
class SkillCapIncrease {
  const SkillCapIncrease({
    required this.skill,
    required this.increase,
    required this.maximum,
  });

  final Skill skill;
  final int increase;
  final int maximum;

  /// Whether this increase still raises a cap of [cap]
  /// (`Skill.isLevelCapBelow`).
  bool raises(int cap) => cap < maximum;

  /// [cap] after this increase (`Skill.increaseLevelCap`): it never goes
  /// down.
  int applyTo(int cap) => max(cap, min(cap + increase, maximum));
}

/// Requirements that, once all met, give a [SkillLevelCapIncrease]'s
/// increases once.
@immutable
class LevelCapRequirementSet {
  const LevelCapRequirementSet({required this.id, required this.requirements});

  final int id;
  final List<ShopRequirement> requirements;
}

/// Level cap raises a game mode hands out as the player progresses
/// (`SkillLevelCapIncrease` in gamemode.js): each requirement set met
/// raises the [fixedIncreases] skills, lifts the [setIncreases] skills to
/// at least their level, and lets the player choose [randomCount] times
/// among [choiceCount] of the [randomIncreases].
@immutable
class SkillLevelCapIncrease {
  const SkillLevelCapIncrease({
    required this.id,
    required this.levelType,
    required this.requirementSets,
    this.fixedIncreases = const [],
    this.randomIncreases = const [],
    this.randomCount = 0,
    this.setIncreases = const {},
  });

  factory SkillLevelCapIncrease.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    List<SkillCapIncrease> increases(String key) => [
      for (final entry
          in (json[key] as List<dynamic>? ?? []).cast<Map<String, dynamic>>())
        if (_skill(entry['skillID'], namespace) case final skill?)
          SkillCapIncrease(
            skill: skill,
            increase: entry['increase'] as int,
            maximum: entry['maximum'] as int,
          ),
    ];
    return SkillLevelCapIncrease(
      id: MelvorId.fromJsonWithNamespace(
        json['id'] as String,
        defaultNamespace: namespace,
      ),
      levelType: LevelCapType.fromJson(json['levelType'] as String),
      requirementSets: [
        for (final set
            in (json['requirementSets'] as List<dynamic>)
                .cast<Map<String, dynamic>>())
          LevelCapRequirementSet(
            id: set['id'] as int,
            requirements: [
              for (final req
                  in (set['requirements'] as List<dynamic>)
                      .cast<Map<String, dynamic>>())
                ShopRequirement.fromJson(req, namespace: namespace),
            ],
          ),
      ],
      fixedIncreases: increases('fixedIncreases'),
      randomIncreases: increases('randomIncreases'),
      randomCount: json['randomCount'] as int? ?? 0,
      setIncreases: {
        for (final entry
            in (json['setIncreases'] as List<dynamic>? ?? [])
                .cast<Map<String, dynamic>>())
          ?_skill(entry['skillID'], namespace): entry['value'] as int,
      },
    );
  }

  /// How many of the [randomIncreases] the player picks one from
  /// (`randomSelectionCount`).
  static const choiceCount = 2;

  final MelvorId id;
  final LevelCapType levelType;
  final List<LevelCapRequirementSet> requirementSets;
  final List<SkillCapIncrease> fixedIncreases;
  final List<SkillCapIncrease> randomIncreases;
  final int randomCount;

  /// Skills whose cap rises to at least this level.
  final Map<Skill, int> setIncreases;

  /// Whether meeting a requirement set gives the player choices to make.
  bool get hasChoices => randomCount > 0 && randomIncreases.isNotEmpty;

  /// The random increase for [skill], if any.
  SkillCapIncrease? randomIncreaseFor(Skill skill) {
    for (final increase in randomIncreases) {
      if (increase.skill == skill) return increase;
    }
    return null;
  }
}

/// Skills this game does not implement yet are dropped.
Skill? _skill(Object? id, String namespace) => Skill.maybeFromId(
  MelvorId.fromJsonWithNamespace(id! as String, defaultNamespace: namespace),
);

/// Every [SkillLevelCapIncrease] in the game data, by id.
@immutable
class SkillLevelCapIncreaseRegistry {
  SkillLevelCapIncreaseRegistry(Iterable<SkillLevelCapIncrease> increases)
    : _byId = {for (final increase in increases) increase.id: increase};

  const SkillLevelCapIncreaseRegistry.empty() : _byId = const {};

  final Map<MelvorId, SkillLevelCapIncrease> _byId;

  /// The increase with [id], or null when the data has none.
  SkillLevelCapIncrease? byId(MelvorId id) => _byId[id];
}

/// Reads `skillLevelCapIncreases` from every data file.
SkillLevelCapIncreaseRegistry parseSkillLevelCapIncreases(
  List<Map<String, dynamic>> dataFiles,
) => SkillLevelCapIncreaseRegistry([
  for (final json in dataFiles)
    for (final increase
        in ((json['data'] as Map<String, dynamic>?)?['skillLevelCapIncreases']
                    as List<dynamic>? ??
                [])
            .cast<Map<String, dynamic>>())
      SkillLevelCapIncrease.fromJson(
        increase,
        namespace: json['namespace'] as String,
      ),
]);
