import 'package:logic/src/data/actions.dart' show Skill;
import 'package:logic/src/data/melvor_id.dart';
import 'package:meta/meta.dart';

/// The skill tree nodes the player has unlocked, by skill and tree.
///
/// Only the unlocked node ids are saved. Points are not: each tree has one
/// per abyssal level past the first, less what its nodes cost, which also
/// makes Melvor's retroactive "missing points" fix (`Skill.onLoad`) moot.
@immutable
class SkillTreeState {
  const SkillTreeState([this._unlocked = const {}]);

  const SkillTreeState.empty() : _unlocked = const {};

  /// Reads the saved form, or null when absent.
  static SkillTreeState? maybeFromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    return SkillTreeState({
      for (final MapEntry(key: skillId, value: trees) in json.entries)
        Skill.fromId(MelvorId(skillId)): {
          for (final MapEntry(key: treeId, value: nodes)
              in (trees as Map<String, dynamic>).entries)
            MelvorId(treeId): {
              for (final node in nodes as List<dynamic>)
                MelvorId(node as String),
            },
        },
    });
  }

  final Map<Skill, Map<MelvorId, Set<MelvorId>>> _unlocked;

  bool get isEmpty => _unlocked.isEmpty;

  /// The nodes unlocked in [skill]'s tree [treeId].
  Set<MelvorId> unlockedNodes(Skill skill, MelvorId treeId) =>
      _unlocked[skill]?[treeId] ?? const {};

  /// Every unlocked node, as (skill, tree, node) ids.
  Iterable<({Skill skill, MelvorId treeId, MelvorId nodeId})> get all sync* {
    for (final MapEntry(key: skill, value: trees) in _unlocked.entries) {
      for (final MapEntry(key: treeId, value: nodes) in trees.entries) {
        for (final nodeId in nodes) {
          yield (skill: skill, treeId: treeId, nodeId: nodeId);
        }
      }
    }
  }

  /// This state with [nodeId] unlocked in [skill]'s tree [treeId].
  SkillTreeState unlocking(Skill skill, MelvorId treeId, MelvorId nodeId) {
    final trees = {...?_unlocked[skill]};
    trees[treeId] = {...unlockedNodes(skill, treeId), nodeId};
    return SkillTreeState({..._unlocked, skill: trees});
  }

  Map<String, dynamic> toJson() => {
    for (final MapEntry(key: skill, value: trees) in _unlocked.entries)
      skill.id.toJson(): {
        for (final MapEntry(key: treeId, value: nodes) in trees.entries)
          treeId.toJson(): [for (final node in nodes) node.toJson()],
      },
  };
}
