import 'package:go_router/go_router.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/item_image.dart';
import 'package:ui/src/widgets/monster_drops_dialog.dart';
import 'package:ui/src/widgets/openable_contents_dialog.dart';
import 'package:ui/src/widgets/remembered_view.dart';
import 'package:ui/src/widgets/skill_image.dart';
import 'package:ui/src/widgets/skills.dart';
import 'package:ui/src/widgets/style.dart';

/// Where an item comes from and what uses it (#896), on its item sheet.
///
/// Melvor sends players to its wiki for this. Here every source is one tap
/// from where to get it: a skill action opens its page already selected, a
/// monster becomes the combat page's one-tap fight, a chest shows what else
/// it holds, and a shop purchase opens the shop at that row. So "how do I
/// get more of this?" and "what is this for?" never leave the game.
///
/// Both lists are looked up now and then, so each is one line until opened.
/// Opened ones stay open for the next item.
class ItemSourcesSection extends StatefulWidget {
  const ItemSourcesSection({
    required this.item,
    required this.onClose,
    super.key,
  });

  final Item item;

  /// Closes the sheet before going to another page.
  final VoidCallback onClose;

  @override
  State<ItemSourcesSection> createState() => _ItemSourcesSectionState();
}

class _ItemSourcesSectionState extends State<ItemSourcesSection> {
  final _sections = CollapsedSections(
    preferenceKey: 'itemSourcesOpened',
    startCollapsed: true,
  );

  Item get item => widget.item;
  VoidCallback get onClose => widget.onClose;

  @override
  void dispose() {
    _sections.dispose();
    super.dispose();
  }

  /// A line saying [title] and how many, which opens [children].
  Widget _section(String title, int count, List<Widget> children) {
    final isCollapsed = _sections.isCollapsed(title);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: () => setState(() => _sections.toggle(title)),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '$title ($count)',
                    style: const TextStyle(color: Style.textColorSecondary),
                  ),
                ),
                Icon(
                  isCollapsed ? Icons.expand_more : Icons.expand_less,
                  color: Style.textColorSecondary,
                ),
              ],
            ),
          ),
        ),
        if (!isCollapsed) ...children,
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final registries = state.registries;
    final sources = ItemSources.of(registries);
    final id = item.id;
    final known = sources.knownSourcesOf(state, id);
    final comesFrom = [
      for (final source in known.known)
        switch (source) {
          ActionItemSource(:final action) => _actionLink(context, action),
          WholeSkillItemSource(:final skill, :final realm) => _skillLink(
            context,
            skill,
            realm,
          ),
          MonsterItemSource(:final monster) => _monsterLink(context, monster),
          ContainerItemSource(:final container) => _containerLink(
            context,
            container,
          ),
          ShopItemSource(:final purchase) => _shopLink(context, purchase),
        },
    ];
    final hidden = known.hiddenCount;
    final usedIn = [
      for (final action in sources.consumersOf(id))
        _actionLink(context, action),
    ];
    if (known.isEmpty && usedIn.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Divider(),
          if (!known.isEmpty)
            _section('Comes from', comesFrom.length + hidden, [
              _LinkList(links: comesFrom),
              // Undiscovered sources (rare drops, unopened chests) are only
              // counted, so the sheet spoils nothing.
              if (hidden > 0)
                Text(
                  hidden == 1 ? '1 other source' : '$hidden other sources',
                  style: const TextStyle(color: Style.textColorSecondary),
                ),
            ]),
          if (usedIn.isNotEmpty)
            _section('Used in', usedIn.length, [_LinkList(links: usedIn)]),
        ],
      ),
    );
  }

  /// Closes the sheet and goes to [location].
  void _goTo(BuildContext context, String location) {
    final router = GoRouter.of(context);
    onClose();
    router.go(location);
  }

  /// Stands in for every action of [skill] in [realm], when each of them
  /// yields the item (Ash from Firemaking): opens the skill's page.
  _Link _skillLink(BuildContext context, Skill skill, Realm realm) => _Link(
    leading: SkillImage(skill: skill, size: 24),
    title: skill.name,
    subtitle: realm == Realm.melvor
        ? 'Every action'
        : 'Every ${realm.id.name} action',
    onTap: () => _goTo(context, '/${skill.routeName}'),
  );

  /// Opens the action's skill page with the action selected.
  _Link _actionLink(BuildContext context, SkillAction action) => _Link(
    leading: SkillImage(skill: action.skill, size: 24),
    title: action.name,
    subtitle: '${action.skill.name} ${action.unlockLevel}',
    met: context.state.meetsLevelRequirements(action),
    onTap: () {
      context.dispatch(
        SetSelectedSkillAction(
          skill: action.skill,
          actionId: action.id.localId,
        ),
      );
      _goTo(context, '/${action.skill.routeName}');
    },
  );

  /// A monster fought in an area becomes the combat page's "Fight" button;
  /// one met only in a dungeon or stronghold shows its drops instead, since
  /// it can't be fought on its own.
  _Link _monsterLink(BuildContext context, CombatAction monster) {
    final area = context.state.registries.monsterArea(monster.id.localId);
    return _Link(
      leading: CachedImage(assetPath: monster.media, size: 24),
      title: monster.name,
      subtitle: area == null
          ? 'Combat level ${monster.combatLevel}'
          : 'Combat level ${monster.combatLevel} · ${area.name}',
      onTap: area == null
          ? () => showDialog<void>(
              context: context,
              builder: (_) => MonsterDropsDialog(monster: monster),
            )
          : () {
              context.dispatch(
                SetSelectedSkillAction(
                  skill: lastMonsterSkill,
                  actionId: monster.id.localId,
                ),
              );
              _goTo(context, '/combat');
            },
    );
  }

  /// Shows everything [container] can hold.
  _Link _containerLink(BuildContext context, Item container) => _Link(
    leading: ItemImage(item: container, size: 24),
    title: container.name,
    subtitle: 'Found when opened',
    onTap: () => showDialog<void>(
      context: context,
      builder: (_) => OpenableContentsDialog(item: container),
    ),
  );

  /// Opens the shop scrolled to [purchase].
  _Link _shopLink(BuildContext context, ShopPurchase purchase) {
    final category = context.state.registries.shop.categoryFor(purchase);
    return _Link(
      leading: purchase.media != null
          ? CachedImage(assetPath: purchase.media, size: 24)
          : const Icon(Icons.shopping_cart, size: 24),
      title: purchase.name,
      subtitle: category == null ? 'Shop' : 'Shop · ${category.name}',
      onTap: () => _goTo(
        context,
        Uri(
          path: '/shop',
          queryParameters: {'purchase': purchase.id.toJson()},
        ).toString(),
      ),
    );
  }
}

/// One tappable row of [_LinkList].
class _Link {
  const _Link({
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.met = true,
  });

  final Widget leading;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  /// False dims the row: the player can't do it yet.
  final bool met;
}

/// Links, a few at first with the rest a tap away.
class _LinkList extends StatefulWidget {
  const _LinkList({required this.links});

  final List<_Link> links;

  @override
  State<_LinkList> createState() => _LinkListState();
}

class _LinkListState extends State<_LinkList> {
  static const _collapsedCount = 4;
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final links = widget.links;
    final hidden = links.length - _collapsedCount;
    final shown = _expanded || hidden <= 0
        ? links
        : links.take(_collapsedCount);
    return Column(
      children: [
        for (final link in shown)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: link.leading,
            title: Text(link.title),
            subtitle: Text(link.subtitle),
            textColor: link.met ? null : Style.textColorSecondary,
            trailing: const Icon(Icons.chevron_right),
            onTap: link.onTap,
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
