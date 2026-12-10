import 'package:go_router/go_router.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/skill_image.dart';
import 'package:ui/src/widgets/skills.dart';
import 'package:ui/src/widgets/style.dart';

/// Where an item comes from and what uses it (#896), on its item sheet.
///
/// Melvor sends players to its wiki for this. Here each skill action is one
/// tap from its page, already selected, so "how do I get more of this?" and
/// "what is this for?" never leave the game.
class ItemSourcesSection extends StatelessWidget {
  const ItemSourcesSection({
    required this.item,
    required this.onClose,
    super.key,
  });

  final Item item;

  /// Closes the sheet before going to another page.
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final sources = ItemSources.of(context.state.registries);
    final id = item.id;
    final producers = sources.producersOf(id);
    final consumers = sources.consumersOf(id);
    final monsters = sources.monstersDropping(id);
    final containers = sources.containersOf(id);
    final shop = sources.shopPurchasesOf(id);
    final otherSources = [
      if (monsters.isNotEmpty)
        'Dropped by ${_list(monsters.map((m) => m.name))}',
      if (containers.isNotEmpty)
        'Found in ${_list(containers.map((i) => i.name))}',
      if (shop.isNotEmpty) 'Sold in the shop',
    ];
    if (producers.isEmpty && consumers.isEmpty && otherSources.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (producers.isNotEmpty || otherSources.isNotEmpty) ...[
            Text('Comes from', style: Theme.of(context).textTheme.titleMedium),
            _ActionList(actions: producers, onClose: onClose),
            for (final line in otherSources)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  line,
                  style: const TextStyle(color: Style.textColorSecondary),
                ),
              ),
            const SizedBox(height: 12),
          ],
          if (consumers.isNotEmpty) ...[
            Text('Used in', style: Theme.of(context).textTheme.titleMedium),
            _ActionList(actions: consumers, onClose: onClose),
          ],
        ],
      ),
    );
  }

  /// Names the first few of [names], then how many more.
  static String _list(Iterable<String> names) {
    const shown = 3;
    final all = names.toList();
    if (all.length <= shown) return all.join(', ');
    return '${all.take(shown).join(', ')} and ${all.length - shown} more';
  }
}

/// Skill actions, a few at first with the rest a tap away. Tapping one
/// opens its skill page with that action selected.
class _ActionList extends StatefulWidget {
  const _ActionList({required this.actions, required this.onClose});

  final List<SkillAction> actions;
  final VoidCallback onClose;

  @override
  State<_ActionList> createState() => _ActionListState();
}

class _ActionListState extends State<_ActionList> {
  static const _collapsedCount = 4;
  bool _expanded = false;

  void _open(SkillAction action) {
    final router = GoRouter.of(context);
    context.dispatch(
      SetSelectedSkillAction(skill: action.skill, actionId: action.id.localId),
    );
    widget.onClose();
    router.go('/${action.skill.routeName}');
  }

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final actions = widget.actions;
    final hidden = actions.length - _collapsedCount;
    final shown = _expanded || hidden <= 0
        ? actions
        : actions.take(_collapsedCount);
    return Column(
      children: [
        for (final action in shown)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: SkillImage(skill: action.skill, size: 24),
            title: Text(action.name),
            subtitle: Text('${action.skill.name} ${action.unlockLevel}'),
            textColor: state.meetsLevelRequirements(action)
                ? null
                : Style.textColorSecondary,
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _open(action),
          ),
        if (!_expanded && hidden > 0)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => setState(() => _expanded = true),
              child: Text('Show $hidden more'),
            ),
          ),
      ],
    );
  }
}
