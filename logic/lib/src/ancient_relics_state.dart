import 'dart:math';

import 'package:logic/src/data/actions.dart' show Skill;
import 'package:logic/src/data/ancient_relics.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/realm.dart';
import 'package:logic/src/state.dart';
import 'package:logic/src/types/modifier_names.dart';
import 'package:logic/src/types/modifier_provider.dart' show ConditionContext;

/// Finding Ancient Relics (Ancient Relics mode): by rolling on each
/// completed action, and by reaching a set's unlock levels.
extension AncientRelicFinding on GlobalState {
  /// Whether this save finds relics at all: its mode allows relic drops
  /// (`Skill.rollForAncientRelics` checks `allowAncientRelicDrops`).
  bool get findsAncientRelics =>
      gameMode.allowAncientRelicDrops && !registries.ancientRelics.isEmpty;

  /// The relic sets of [skill] and how many of each set's relics are found,
  /// for display.
  List<({AncientRelicSet set, int found, bool complete})> relicProgress(
    Skill skill,
  ) => [
    for (final set in registries.ancientRelics.setsFor(skill))
      (
        set: set,
        found: set.drops.where((d) => foundRelics.contains(d.relicId)).length,
        complete: set.isComplete(foundRelics),
      ),
  ];

  /// The relic one completed action of [skill] in [realm] finds, if any
  /// (`Skill.rollForAncientRelics`). [level] is the level the action rolls
  /// at; [modifiers] supplies `ancientRelicLocationChance`.
  MelvorId? rollAncientRelic(
    Skill skill,
    Realm realm, {
    required int level,
    required ModifierAccessors modifiers,
    required Random random,
  }) {
    if (!findsAncientRelics) return null;
    final set = registries.ancientRelics.setFor(skill, realm);
    if (set == null || set.isComplete(foundRelics)) return null;
    return set.roll(
      found: foundRelics,
      level: level,
      chancePercent: modifiers.ancientRelicLocationChance,
      meetsRequirements: (requirement) => requirement.isMet(this),
      random: random,
    );
  }

  /// [rolls] rolls for Township's relics in [realm] at the Township level
  /// (`Township.rollForAncientRelics` on each building built or repaired,
  /// and on an abyssal wave), with the relics found added.
  GlobalState rollTownshipRelics(
    int rolls, {
    required Random random,
    Realm realm = Realm.melvor,
  }) {
    if (rolls <= 0 || !findsAncientRelics) return this;
    final modifiers = createGlobalModifierProvider(
      conditionContext: ConditionContext.empty,
    );
    var state = this;
    for (var i = 0; i < rolls; i++) {
      final relic = state.rollAncientRelic(
        Skill.town,
        realm,
        level: state.skillState(Skill.town).skillLevel,
        modifiers: modifiers,
        random: random,
      );
      if (relic != null) {
        state = state.copyWith(foundRelics: {...state.foundRelics, relic});
      }
    }
    return state;
  }

  /// The relics handed over for [skill] levelling from [oldLevel] to
  /// [newLevel] (abyssal levels when [abyssal]), across its relic sets
  /// (`Skill.unlockAncientRelicsOnLevelUp`,
  /// `unlockAncientRelicsOnAbyssalLevelUp`).
  ///
  /// Which missing relics are handed over is random in Melvor. XP can be
  /// earned where no [Random] is at hand, so the pick is seeded from the
  /// skill and the levels instead: as unpredictable to the player, and
  /// the same on every replay of the same save.
  List<MelvorId> relicsUnlockedByLevelUp(
    Skill skill, {
    required int oldLevel,
    required int newLevel,
    bool abyssal = false,
  }) {
    if (newLevel <= oldLevel || !findsAncientRelics) return const [];
    // Object.hash isn't stable across runs, so the seed is spelled out.
    final random = Random(
      ((skill.index * 1009 + oldLevel) * 1013 + newLevel) * 2 +
          (abyssal ? 1 : 0),
    );
    return [
      for (final set in registries.ancientRelics.setsFor(skill))
        if (!set.isComplete(foundRelics))
          ...set.unlockedByLevelUp(
            found: foundRelics,
            oldLevel: oldLevel,
            newLevel: newLevel,
            abyssal: abyssal,
            random: random,
          ),
    ];
  }
}
