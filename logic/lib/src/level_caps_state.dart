import 'dart:math';

import 'package:logic/src/data/actions.dart' show Skill;
import 'package:logic/src/data/level_cap_increases.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/xp.dart';
import 'package:logic/src/state.dart';
import 'package:meta/meta.dart';

/// A level cap increase waiting on the player: [left] more picks, each
/// one of [options].
@immutable
class PendingLevelCapChoice {
  const PendingLevelCapChoice({required this.left, required this.options});

  factory PendingLevelCapChoice.fromJson(Map<String, dynamic> json) =>
      PendingLevelCapChoice(
        left: json['left'] as int,
        options: [
          for (final name in json['options'] as List<dynamic>)
            Skill.fromName(name as String),
        ],
      );

  final int left;

  /// The skills offered for the next pick (`randomSelection`), kept in the
  /// save so they never reroll by reloading.
  final List<Skill> options;

  Map<String, dynamic> toJson() => {
    'left': left,
    'options': [for (final skill in options) skill.name],
  };
}

/// A game mode's per-skill level caps and the progress of its
/// [SkillLevelCapIncrease]s (Ancient Relics mode).
@immutable
class LevelCapState {
  const LevelCapState({
    this.standard = const {},
    this.abyssal = const {},
    this.givenSets = const {},
    this.pending = const {},
  });

  const LevelCapState.empty() : this();

  factory LevelCapState.fromJson(Map<String, dynamic> json) {
    Map<Skill, int> caps(String key) => {
      for (final MapEntry(:key, :value)
          in (json[key] as Map<String, dynamic>? ?? const {}).entries)
        Skill.fromName(key): value as int,
    };
    return LevelCapState(
      standard: caps('standard'),
      abyssal: caps('abyssal'),
      givenSets: {
        for (final key in json['givenSets'] as List<dynamic>? ?? [])
          key as String,
      },
      pending: {
        for (final MapEntry(:key, :value)
            in (json['pending'] as Map<String, dynamic>? ?? const {}).entries)
          MelvorId(key): PendingLevelCapChoice.fromJson(
            value as Map<String, dynamic>,
          ),
      },
    );
  }

  /// Skills whose cap has been raised from the mode's starting cap.
  final Map<Skill, int> standard;

  /// Skills whose abyssal cap has been raised from the mode's starting
  /// abyssal cap by an increase.
  final Map<Skill, int> abyssal;

  /// The requirement sets already given, as [setKey]s.
  final Set<String> givenSets;

  /// Increases with picks left, in the order they were earned.
  final Map<MelvorId, PendingLevelCapChoice> pending;

  bool get isEmpty =>
      standard.isEmpty &&
      abyssal.isEmpty &&
      givenSets.isEmpty &&
      pending.isEmpty;

  /// The raised caps of [type].
  Map<Skill, int> raisedCaps(LevelCapType type) => switch (type) {
    LevelCapType.standard => standard,
    LevelCapType.abyssal => abyssal,
  };

  /// How [givenSets] names [set] of [increase].
  static String setKey(
    SkillLevelCapIncrease increase,
    LevelCapRequirementSet set,
  ) => '${increase.id.fullId}/${set.id}';

  LevelCapState copyWith({
    Map<Skill, int>? standard,
    Map<Skill, int>? abyssal,
    Set<String>? givenSets,
    Map<MelvorId, PendingLevelCapChoice>? pending,
  }) => LevelCapState(
    standard: standard ?? this.standard,
    abyssal: abyssal ?? this.abyssal,
    givenSets: givenSets ?? this.givenSets,
    pending: pending ?? this.pending,
  );

  /// This state with the raised caps of [type] replaced by [caps].
  LevelCapState withRaisedCaps(LevelCapType type, Map<Skill, int> caps) =>
      switch (type) {
        LevelCapType.standard => copyWith(standard: caps),
        LevelCapType.abyssal => copyWith(abyssal: caps),
      };

  Map<String, dynamic> toJson() => {
    if (standard.isNotEmpty)
      'standard': {for (final e in standard.entries) e.key.name: e.value},
    if (abyssal.isNotEmpty)
      'abyssal': {for (final e in abyssal.entries) e.key.name: e.value},
    if (givenSets.isNotEmpty) 'givenSets': givenSets.toList(),
    if (pending.isNotEmpty)
      'pending': {
        for (final e in pending.entries) e.key.fullId: e.value.toJson(),
      },
  };
}

/// A game mode's level caps: where they start, what raises them, and the
/// player's picks among random increases (`SkillLevelCapIncrease` in
/// gamemode.js, `Game.increaseSkillLevelCaps`).
extension LevelCapRules on GlobalState {
  /// [skill]'s cap as the mode sets it, before the game's own cap
  /// (`Skill._currentLevelCap`).
  int _rawLevelCap(Skill skill) =>
      levelCaps.standard[skill] ??
      gameMode.defaultInitialLevelCap ??
      registries.skillLevelCap;

  /// [skill]'s cap of [type] as the mode and its increases set it: the
  /// value an increase of [type] raises (`Skill._currentLevelCap`,
  /// `_currentAbyssalLevelCap`). Abyssal caps bought add on top
  /// ([GlobalState.abyssalLevelCapFor]); no mode both sells them and raises
  /// them with increases.
  int _rawCap(Skill skill, LevelCapType type) => switch (type) {
    LevelCapType.standard => _rawLevelCap(skill),
    LevelCapType.abyssal =>
      levelCaps.abyssal[skill] ??
          gameMode.initialAbyssalLevelCap(skill) ??
          registries.abyssalLevelCap,
  };

  /// The highest level [skill] can reach: the game's cap, lowered by the
  /// mode's (`Skill.currentLevelCap`).
  int levelCapFor(Skill skill) =>
      min(registries.skillLevelCap, _rawLevelCap(skill));

  /// The most XP [skill] may hold when the mode stops XP at the level cap
  /// (`Skill.capXPForGamemode`), or null when it doesn't.
  int? levelCapXpLimit(Skill skill) {
    if (gameMode.allowXPOverLevelCap) return null;
    final cap = levelCapFor(skill);
    return cap >= maxLevel ? null : startXpForLevel(cap + 1) - 1;
  }

  /// The abyssal counterpart of [levelCapXpLimit]
  /// (`Skill.capAXPForGamemode`).
  int? abyssalLevelCapXpLimit(Skill skill) {
    if (gameMode.allowXPOverLevelCap) return null;
    final cap = abyssalLevelCapFor(skill);
    return cap >= intoTheAbyssAbyssalLevelCap
        ? null
        : startXpForAbyssalLevel(cap + 1) - 1;
  }

  /// This state with every skill state carrying its current caps.
  GlobalState withLevelCapsApplied() {
    if (!gameMode.capsLevels) return this;
    return copyWith(
      skillStates: {
        for (final MapEntry(:key, :value) in skillStates.entries)
          key: value.withCaps(
            levelCap: levelCapFor(key),
            abyssalLevelCap: abyssalLevelCapFor(key),
          ),
      },
    );
  }

  /// The mode's level cap increases, standard and abyssal. With Into the
  /// Abyss, Ancient Relics raises abyssal caps as the Abyss is explored.
  Iterable<SkillLevelCapIncrease> get _levelCapIncreases => [
    for (final id in gameMode.levelCapIncreases)
      ?registries.levelCapIncreases.byId(id),
  ];

  /// This state after giving every requirement set of the mode's level cap
  /// increases that is now met and not yet given
  /// (`Game.increaseSkillLevelCaps`): fixed and set increases apply at
  /// once, random ones wait on the player's picks.
  GlobalState grantingLevelCapIncreases() {
    var caps = levelCaps;
    for (final increase in _levelCapIncreases) {
      for (final set in increase.requirementSets) {
        final key = LevelCapState.setKey(increase, set);
        if (caps.givenSets.contains(key)) continue;
        if (!set.requirements.every((r) => r.isMet(this))) continue;
        caps = _withRaised(caps, increase, [
          for (final fixed in increase.fixedIncreases)
            (fixed.skill, fixed.applyTo),
          for (final MapEntry(key: skill, :value)
              in increase.setIncreases.entries)
            (skill, (cap) => max(cap, value)),
        ]);
        caps = caps.copyWith(givenSets: {...caps.givenSets, key});
        if (increase.hasChoices) {
          final left =
              (caps.pending[increase.id]?.left ?? 0) + increase.randomCount;
          caps = caps.copyWith(
            pending: {
              ...caps.pending,
              increase.id: PendingLevelCapChoice(left: left, options: const []),
            },
          );
        }
      }
    }
    if (identical(caps, levelCaps)) return this;
    return copyWith(levelCaps: caps)._validatingChoices();
  }

  /// The next pick the player has to make, if any: the earliest increase
  /// with picks left.
  ({SkillLevelCapIncrease increase, PendingLevelCapChoice choice})?
  get nextLevelCapChoice {
    for (final MapEntry(:key, :value) in levelCaps.pending.entries) {
      final increase = registries.levelCapIncreases.byId(key);
      if (increase != null) return (increase: increase, choice: value);
    }
    return null;
  }

  /// [skill]'s cap of [increase]'s type and what picking its random
  /// increase would raise it to, for display.
  ({int current, int next}) levelCapChoicePreview(
    SkillLevelCapIncrease increase,
    Skill skill,
  ) {
    final current = _rawCap(skill, increase.levelType);
    final random = increase.randomIncreaseFor(skill);
    return (current: current, next: random?.applyTo(current) ?? current);
  }

  /// This state after the player picks [skill] for the next pick of
  /// [increaseId] (`Game.selectRandomLevelCapIncrease`).
  GlobalState choosingLevelCapIncrease(MelvorId increaseId, Skill skill) {
    final increase = registries.levelCapIncreases.byId(increaseId);
    final choice = levelCaps.pending[increaseId];
    if (increase == null || choice == null) {
      throw StateError('No level cap choice pending for $increaseId');
    }
    final random = increase.randomIncreaseFor(skill);
    if (random == null || !choice.options.contains(skill)) {
      throw StateError('${skill.name} is not an option for $increaseId');
    }
    var caps = _withRaised(levelCaps, increase, [(skill, random.applyTo)]);
    final pending = {...caps.pending};
    if (choice.left > 1) {
      pending[increaseId] = PendingLevelCapChoice(
        left: choice.left - 1,
        options: const [],
      );
    } else {
      pending.remove(increaseId);
    }
    caps = caps.copyWith(pending: pending);
    return copyWith(levelCaps: caps)._validatingChoices();
  }

  /// [caps] with each skill's cap of [increase]'s type raised by its rule.
  LevelCapState _withRaised(
    LevelCapState caps,
    SkillLevelCapIncrease increase,
    List<(Skill, int Function(int))> raises,
  ) {
    final type = increase.levelType;
    final updated = {...caps.raisedCaps(type)};
    for (final (skill, raise) in raises) {
      updated[skill] = raise(updated[skill] ?? _rawCap(skill, type));
    }
    return caps.withRaisedCaps(type, updated);
  }

  /// This state with caps applied to skill states and every pending
  /// choice offering options that still raise a cap
  /// (`SkillLevelCapIncrease.validateRandomSelection`): stale options are
  /// rerolled, and a choice with nothing left to raise is dropped.
  GlobalState _validatingChoices() {
    final pending = <MelvorId, PendingLevelCapChoice>{};
    for (final MapEntry(:key, :value) in levelCaps.pending.entries) {
      final increase = registries.levelCapIncreases.byId(key);
      if (increase == null) continue;
      bool raises(SkillCapIncrease random) =>
          random.raises(_rawCap(random.skill, increase.levelType));
      final stillValid =
          value.options.isNotEmpty &&
          value.options.every((skill) {
            final random = increase.randomIncreaseFor(skill);
            return random != null && raises(random);
          });
      if (stillValid) {
        pending[key] = value;
        continue;
      }
      final candidates = increase.randomIncreases.where(raises).toList();
      if (candidates.isEmpty) continue;
      // The pick's options are drawn from a seed fixed by the save's
      // progress, so they are the same however often the state is rebuilt.
      final seed = _stableHash(
        '${key.fullId}/${levelCaps.givenSets.length}/${value.left}',
      );
      candidates.shuffle(Random(seed));
      pending[key] = PendingLevelCapChoice(
        left: value.left,
        options: [
          for (final random in candidates.take(
            SkillLevelCapIncrease.choiceCount,
          ))
            random.skill,
        ],
      );
    }
    return copyWith(
      levelCaps: levelCaps.copyWith(pending: pending),
    ).withLevelCapsApplied();
  }
}

/// A hash of [text] that is the same on every run and platform, unlike
/// [String.hashCode].
int _stableHash(String text) {
  var hash = 17;
  for (final unit in text.codeUnits) {
    hash = (hash * 31 + unit) & 0x3fffffff;
  }
  return hash;
}
