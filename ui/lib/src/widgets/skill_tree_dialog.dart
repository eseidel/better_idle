import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/remembered_view.dart';
import 'package:ui/src/widgets/style.dart';

/// A skill's skill tree (skillTreeMenus.js): its points and nodes, with an
/// Unlock button on each node that can be bought now.
///
/// Melvor draws the tree as a graph and asks to confirm every unlock; on a
/// phone this lists the nodes tier by tier (a node after all its parents),
/// and unlocks on one tap since points are the only cost.
class SkillTreeDialog extends StatelessWidget {
  const SkillTreeDialog({required this.skill, super.key});

  final Skill skill;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final trees = state.skillTreesFor(skill);
    return AlertDialog(
      title: Text('${skill.name} Skill Tree'),
      content: SizedBox(
        width: double.maxFinite,
        // Reopens where the player left it: trees are long lists.
        child: RememberedScroll(
          preferenceKey: 'skillTreeScroll.${skill.name}',
          builder: (context, controller) => SingleChildScrollView(
            controller: controller,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [for (final tree in trees) _TreeSection(tree: tree)],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

class _TreeSection extends StatelessWidget {
  const _TreeSection({required this.tree});

  final SkillTree tree;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '${tree.name}: ${state.skillTreePoints(tree)} points to spend',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        Text(
          'One point per abyssal level past the first.',
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: Style.textColorSecondary),
        ),
        const SizedBox(height: 8),
        for (final node in nodesByTier(tree)) _NodeTile(tree: tree, node: node),
      ],
    );
  }
}

/// [tree]'s nodes ordered so each comes after all its parents, roots first,
/// keeping data order within a tier.
@visibleForTesting
List<SkillTreeNode> nodesByTier(SkillTree tree) {
  final depth = <MelvorId, int>{};
  int depthOf(SkillTreeNode node) => depth[node.id] ??= node.parents.isEmpty
      ? 0
      : 1 +
            node.parents
                .map((id) => depthOf(tree.node(id)!))
                .reduce((a, b) => a > b ? a : b);
  final order = {for (final (i, node) in tree.nodes.indexed) node.id: i};
  return [...tree.nodes]..sort((a, b) {
    final byDepth = depthOf(a).compareTo(depthOf(b));
    return byDepth != 0 ? byDepth : order[a.id]!.compareTo(order[b.id]!);
  });
}

class _NodeTile extends StatelessWidget {
  const _NodeTile({required this.tree, required this.node});

  final SkillTree tree;
  final SkillTreeNode node;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final unlocked = state.isSkillTreeNodeUnlocked(tree, node);
    final reason = unlocked
        ? null
        : state.cannotUnlockSkillTreeNodeReason(tree, node);
    final effects = state.registries.modifierMetadata.describeModifiers(
      node.modifiers,
      numberMultiplier: state.numberMultiplier,
    );
    final parents = [
      for (final id in node.parents) tree.node(id)?.name ?? id.name,
    ];
    return Card(
      color: unlocked ? Style.selectedColorLight : null,
      child: ListTile(
        leading: Icon(
          unlocked ? Icons.check_circle : Icons.lock_outline,
          color: unlocked ? Style.successColor : Style.textColorSecondary,
        ),
        title: Text('${node.name} (${node.points} pts)'),
        subtitle: Text(
          [
            ...effects,
            if (!unlocked && parents.isNotEmpty) 'After ${parents.join(', ')}',
            ?reason,
          ].join('\n'),
        ),
        trailing: !unlocked && reason == null
            ? ElevatedButton(
                onPressed: () => context.dispatch(
                  UnlockSkillTreeNodeAction(tree: tree, node: node),
                ),
                child: const Text('Unlock'),
              )
            : null,
      ),
    );
  }
}
