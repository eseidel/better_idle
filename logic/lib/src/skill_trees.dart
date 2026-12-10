import 'package:logic/src/data/actions.dart' show Skill;
import 'package:logic/src/data/skill_tree.dart';
import 'package:logic/src/state.dart';

/// Skill trees: their points and unlocking nodes (skillTree.js).
extension SkillTreeActions on GlobalState {
  /// [skill]'s trees, or none before Into the Abyss.
  List<SkillTree> skillTreesFor(Skill skill) =>
      registries.skillTrees.forSkill(skill);

  /// The points [tree] has earned: one per abyssal level past the first
  /// (`Skill.onAbyssalLevelUp` calls `addPoints(newLevel - oldLevel)`).
  int skillTreePointsEarned(SkillTree tree) =>
      skillState(tree.skill).abyssalLevel - 1;

  /// The points spent on [tree]'s unlocked nodes
  /// (`SkillTree.getTotalPointsSpent`).
  int skillTreePointsSpent(SkillTree tree) {
    var spent = 0;
    for (final id in skillTrees.unlockedNodes(tree.skill, tree.id)) {
      spent += tree.node(id)?.points ?? 0;
    }
    return spent;
  }

  /// The points left to spend on [tree].
  int skillTreePoints(SkillTree tree) =>
      skillTreePointsEarned(tree) - skillTreePointsSpent(tree);

  /// Whether [node] of [tree] is unlocked.
  bool isSkillTreeNodeUnlocked(SkillTree tree, SkillTreeNode node) =>
      skillTrees.unlockedNodes(tree.skill, tree.id).contains(node.id);

  /// Why [node] of [tree] can't be unlocked now, or null if it can
  /// (`SkillTree.unlockNode`, `SkillTreeNode.canUnlock`).
  String? cannotUnlockSkillTreeNodeReason(SkillTree tree, SkillTreeNode node) {
    if (isSkillTreeNodeUnlocked(tree, node)) return 'Already unlocked';
    if (!tree.unlockRequirements.every((r) => r.isMet(this))) {
      return '${tree.name} tree is locked';
    }
    final unlocked = skillTrees.unlockedNodes(tree.skill, tree.id);
    if (!node.parents.every(unlocked.contains)) {
      return 'Unlock the nodes before it first';
    }
    if (!node.requirements.every((r) => r.isMet(this))) {
      return 'Requirements not met';
    }
    final points = skillTreePoints(tree);
    if (points < node.points) {
      return 'Needs ${node.points} points (have $points)';
    }
    return null;
  }

  /// Unlocks [node] of [tree], spending its points. Throws a [StateError]
  /// naming why if it can't be unlocked.
  GlobalState unlockSkillTreeNode(SkillTree tree, SkillTreeNode node) {
    final reason = cannotUnlockSkillTreeNodeReason(tree, node);
    if (reason != null) throw StateError(reason);
    return copyWith(
      skillTrees: skillTrees.unlocking(tree.skill, tree.id, node.id),
    );
  }
}
