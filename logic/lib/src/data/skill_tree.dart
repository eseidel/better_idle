import 'package:logic/src/data/actions.dart' show Skill;
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/shop.dart';
import 'package:logic/src/json.dart';
import 'package:logic/src/types/conditional_modifier.dart';
import 'package:logic/src/types/modifier.dart';
import 'package:meta/meta.dart';

/// One node of a [SkillTree] (`SkillTreeNode` in skillTree.js): bought with
/// the tree's points once its parents are, it grants its modifiers for good.
@immutable
class SkillTreeNode {
  const SkillTreeNode({
    required this.id,
    required this.name,
    required this.points,
    this.parents = const [],
    this.requirements = const [],
    this.modifiers = const ModifierDataSet([]),
    this.conditionalModifiers = const [],
    this.hasUnappliedEffects = false,
  });

  factory SkillTreeNode.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    final costs = json['costs'] as Map<String, dynamic>;
    final unknownCosts = costs.keys.where((k) => k != 'points');
    if (unknownCosts.isNotEmpty) {
      throw ArgumentError('Unsupported skill tree node costs: $unknownCosts');
    }
    final modifiersJson = json['modifiers'] as Map<String, dynamic>?;
    return SkillTreeNode(
      id: MelvorId.fromJsonWithNamespace(
        json['id'] as String,
        defaultNamespace: namespace,
      ),
      name: json['name'] as String,
      points: costs['points'] as int? ?? 0,
      parents: [
        for (final parent in json['parents'] as List<dynamic>? ?? const [])
          MelvorId.fromJsonWithNamespace(
            parent as String,
            defaultNamespace: namespace,
          ),
      ],
      requirements: [
        for (final req
            in (json['requirements'] as List<dynamic>? ?? const [])
                .cast<Map<String, dynamic>>())
          ShopRequirement.fromJson(req, namespace: namespace) ??
              UnsupportedRequirement('${req['type']}'),
      ],
      modifiers: modifiersJson == null
          ? const ModifierDataSet([])
          : ModifierDataSet.fromJson(modifiersJson, namespace: namespace),
      conditionalModifiers:
          maybeList<ConditionalModifier>(
            json['conditionalModifiers'],
            (e) => ConditionalModifier.fromJson(e, namespace: namespace),
          ) ??
          const [],
      hasUnappliedEffects:
          json.containsKey('enemyModifiers') ||
          json.containsKey('combatEffects'),
    );
  }

  final MelvorId id;

  /// The short name shown on the node, such as "A1".
  final String name;

  /// The skill tree points the node costs.
  final int points;

  /// Nodes that must all be unlocked first; none for a root node.
  final List<MelvorId> parents;

  /// Other requirements for unlocking the node (none in the shipped data).
  final List<ShopRequirement> requirements;

  /// What the node grants once unlocked.
  final ModifierDataSet modifiers;

  /// Modifiers the node grants while their condition holds.
  final List<ConditionalModifier> conditionalModifiers;

  /// Whether the node also grants enemy modifiers or combat effects, which
  /// are not applied yet.
  // TODO(eseidel): Apply them (#524).
  final bool hasUnappliedEffects;

  bool get isRoot => parents.isEmpty;
}

/// A skill's tree of [SkillTreeNode]s (`SkillTree` in skillTree.js). Into the
/// Abyss gives every skill with abyssal levels one, named "Abyssal".
///
/// A tree earns one point per abyssal level past the first
/// (`Skill.onAbyssalLevelUp` adds `newLevel - oldLevel`), so the points left
/// follow from the abyssal level and the nodes bought; they are not saved.
@immutable
class SkillTree {
  SkillTree({
    required this.id,
    required this.skill,
    required this.name,
    required this.nodes,
    this.media,
    this.unlockRequirements = const [],
  }) : _byId = {for (final node in nodes) node.id: node};

  factory SkillTree.fromJson(
    Map<String, dynamic> json, {
    required Skill skill,
    required String namespace,
  }) {
    return SkillTree(
      id: MelvorId.fromJsonWithNamespace(
        json['id'] as String,
        defaultNamespace: namespace,
      ),
      skill: skill,
      name: json['name'] as String,
      media: json['media'] as String?,
      unlockRequirements: [
        for (final req
            in (json['unlockRequirements'] as List<dynamic>? ?? const [])
                .cast<Map<String, dynamic>>())
          ShopRequirement.fromJson(req, namespace: namespace) ??
              UnsupportedRequirement('${req['type']}'),
      ],
      nodes: [
        for (final node
            in (json['nodes'] as List<dynamic>).cast<Map<String, dynamic>>())
          SkillTreeNode.fromJson(node, namespace: namespace),
      ],
    );
  }

  final MelvorId id;
  final Skill skill;
  final String name;
  final String? media;
  final List<ShopRequirement> unlockRequirements;

  /// The nodes in data order.
  final List<SkillTreeNode> nodes;

  final Map<MelvorId, SkillTreeNode> _byId;

  /// The node with [id], or null if the tree has none.
  SkillTreeNode? node(MelvorId id) => _byId[id];
}

/// Every skill's skill trees.
@immutable
class SkillTreeRegistry {
  SkillTreeRegistry(List<SkillTree> trees)
    : _bySkill = {
        for (final skill in {for (final tree in trees) tree.skill})
          skill: List.unmodifiable(trees.where((t) => t.skill == skill)),
      };

  const SkillTreeRegistry.empty() : _bySkill = const {};

  final Map<Skill, List<SkillTree>> _bySkill;

  /// [skill]'s trees, in data order; empty for a skill without one.
  List<SkillTree> forSkill(Skill skill) => _bySkill[skill] ?? const [];

  /// [skill]'s tree with [id], or null.
  SkillTree? tree(Skill skill, MelvorId id) {
    for (final tree in forSkill(skill)) {
      if (tree.id == id) return tree;
    }
    return null;
  }

  /// Whether any skill has a tree.
  bool get isEmpty => _bySkill.isEmpty;
}

/// Reads the `skillTrees` of every skill's data entries.
SkillTreeRegistry parseSkillTrees(
  Iterable<({Skill skill, String namespace, Map<String, dynamic> data})>
  entries,
) {
  return SkillTreeRegistry([
    for (final entry in entries)
      for (final json
          in (entry.data['skillTrees'] as List<dynamic>? ?? const [])
              .cast<Map<String, dynamic>>())
        SkillTree.fromJson(
          json,
          skill: entry.skill,
          namespace: entry.namespace,
        ),
  ]);
}
