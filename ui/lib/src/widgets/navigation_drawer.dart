import 'package:async_redux/async_redux.dart';
import 'package:go_router/go_router.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/services/display_settings.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/flourishes.dart';
import 'package:ui/src/widgets/game_mode_widgets.dart';
import 'package:ui/src/widgets/page_image.dart';
import 'package:ui/src/widgets/recent_skills.dart';
import 'package:ui/src/widgets/router.dart';
import 'package:ui/src/widgets/skill_image.dart';
import 'package:ui/src/widgets/skill_unlock.dart';
import 'package:ui/src/widgets/skills.dart';
import 'package:ui/src/widgets/style.dart';

/// Provides the navigation display mode to descendant widgets.
///
/// When [isDrawer] is true, navigation items call [Navigator.pop] before
/// routing (to close the drawer overlay). When false (permanent sidebar),
/// they navigate directly.
class NavigationMode extends InheritedWidget {
  const NavigationMode({
    required this.isDrawer,
    required super.child,
    super.key,
  });

  final bool isDrawer;

  static bool of(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<NavigationMode>()
            ?.isDrawer ??
        true;
  }

  /// Closes the drawer (if open) and navigates to the named route.
  static void navigateTo(BuildContext context, String routeName) {
    if (of(context)) Navigator.pop(context);
    router.goNamed(routeName);
  }

  @override
  bool updateShouldNotify(NavigationMode oldWidget) =>
      isDrawer != oldWidget.isDrawer;
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, this.trailing});

  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Row(
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: Style.textColorSecondary,
            ),
          ),
          if (trailing != null) ...[
            const Spacer(),
            Text(
              trailing!,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: Style.textColorSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A navigation tile for non-skill pages (Bank, Shop, etc.).
///
/// This must be a separate widget (not an inline ListTile) so that its
/// [build] context is below [NavigationMode] in the widget tree. Without
/// this, [NavigationMode.of] falls back to `true` and calls
/// [Navigator.pop] on the permanent sidebar, causing a nav stack underflow.
class _NavTile extends StatelessWidget {
  const _NavTile({
    required this.routeName,
    required this.title,
    this.leading,
    this.trailing,
  });

  final String routeName;
  final Widget title;
  final Widget? leading;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final currentLocation = GoRouterState.of(context).uri.path;
    return ListTile(
      dense: true,
      visualDensity: VisualDensity.compact,
      leading: leading,
      title: title,
      trailing: trailing,
      selected: currentLocation == '/$routeName',
      onTap: () => NavigationMode.navigateTo(context, routeName),
    );
  }
}

/// Marks the skill whose action is running, in the success green that
/// outlines a running action's card, so it reads at a glance even on the
/// row for the current page.
class RunningSkillMarker extends StatelessWidget {
  const RunningSkillMarker({super.key});

  @override
  Widget build(BuildContext context) {
    return const Tooltip(
      message: 'Running',
      child: Icon(
        Icons.play_circle_filled,
        size: 16,
        color: Style.successColor,
      ),
    );
  }
}

class SkillTile extends StatelessWidget {
  const SkillTile({required this.skill, super.key, this.selected = false});

  final Skill skill;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final currentLocation = GoRouterState.of(context).uri.path;
    final routeName = skill.routeName;
    final isActiveSkill = context.getSelect<GlobalState, bool>(
      (state) => state.activeSkill() == skill,
    );
    final isSelected = selected || currentLocation == '/$routeName';
    final state = context.state;
    final skillState = state.skillState(skill);

    const valueStyle = TextStyle(color: Style.currencyValueColor);
    final slayerCoins = state.currency(Currency.slayerCoins);

    // Count farming plots ready to harvest.
    var harvestReady = 0;
    if (skill == Skill.farming) {
      for (final plotId in state.unlockedPlots) {
        final ps = state.plotStates[plotId];
        if (ps != null && ps.isReadyToHarvest) harvestReady++;
      }
    }

    final titleWidget = switch (skill) {
      Skill.hitpoints => Text.rich(
        TextSpan(
          children: [
            TextSpan(text: skill.name),
            TextSpan(text: ' (${context.state.playerHp})', style: valueStyle),
          ],
        ),
      ),
      Skill.prayer => Text.rich(
        TextSpan(
          children: [
            TextSpan(text: '${skill.name} '),
            TextSpan(text: '${context.state.prayerPoints}', style: valueStyle),
          ],
        ),
      ),
      Skill.slayer => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('${skill.name} '),
          CachedImage(assetPath: Currency.slayerCoins.assetPath, size: 16),
          const SizedBox(width: 2),
          Text(formatCredits(slayerCoins), style: valueStyle),
        ],
      ),
      Skill.farming when harvestReady > 0 => Text.rich(
        TextSpan(
          children: [
            TextSpan(text: skill.name),
            TextSpan(
              text: ' ($harvestReady)',
              style: const TextStyle(color: Colors.green),
            ),
          ],
        ),
      ),
      _ => Text(skill.name),
    };

    if (!state.isSkillUnlocked(skill)) {
      return ListTile(
        dense: true,
        visualDensity: VisualDensity.compact,
        leading: Opacity(
          opacity: 0.4,
          child: SkillImage(skill: skill, size: 24),
        ),
        title: Text(skill.name, style: lockedSkillStyle),
        trailing: const Icon(Icons.lock, size: 16),
        onTap: () => showSkillUnlockDialog(context, skill),
      );
    }

    return ListTile(
      dense: true,
      visualDensity: VisualDensity.compact,
      leading: SkillImage(skill: skill, size: 24),
      title: titleWidget,
      // Harvesting and Corruption have only abyssal levels.
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isActiveSkill) ...[
            const RunningSkillMarker(),
            const SizedBox(width: 6),
          ],
          Text(skillLevelLabel(skillState, abyssal: skill.onlyAbyssalLevels)),
        ],
      ),
      selected: isSelected,
      tileColor: isActiveSkill && !isSelected ? Style.activeColorLight : null,
      onTap: () => NavigationMode.navigateTo(context, routeName),
    );
  }
}

/// The navigation list content, usable both inside a [Drawer] and as a
/// permanent sidebar.
class NavigationContent extends StatelessWidget {
  const NavigationContent({super.key, this.isDrawer = true});

  final bool isDrawer;

  @override
  Widget build(BuildContext context) {
    final gp = context.state.gp;
    final state = context.state;
    final inventoryUsed = state.inventoryUsed;
    final inventoryCapacity = state.inventoryCapacity;

    return NavigationMode(
      isDrawer: isDrawer,
      child: ListView(
        padding: EdgeInsets.zero,
        children: <Widget>[
          Container(
            width: double.infinity,
            padding: EdgeInsets.fromLTRB(16, isDrawer ? 48 : 16, 16, 16),
            color: Style.drawerHeaderColor,
            child: Row(
              children: [
                const Text(
                  'Better Idle',
                  style: TextStyle(color: Style.textColorPrimary, fontSize: 24),
                ),
                const Spacer(),
                GameModeBadge(mode: state.gameMode),
              ],
            ),
          ),
          const RecentSkillsRow(),
          _NavTile(
            routeName: 'shop',
            leading: const PageImage(
              pageId: 'shop',
              fallbackIcon: Icons.shopping_cart,
            ),
            title: const Text('Shop'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CachedImage(assetPath: Currency.gp.assetPath, size: 16),
                const SizedBox(width: 2),
                Text(
                  formatCredits(gp),
                  style: const TextStyle(color: Style.currencyValueColor),
                ),
                // Into the Abyss's shop and sales pay Abyssal Pieces.
                if (state.registries.expansions.contains(
                  Expansion.intoTheAbyss,
                )) ...[
                  const SizedBox(width: 6),
                  CachedImage(
                    assetPath: Currency.abyssalPieces.assetPath,
                    size: 16,
                  ),
                  const SizedBox(width: 2),
                  Text(
                    formatCredits(state.currency(Currency.abyssalPieces)),
                    style: const TextStyle(color: Style.currencyValueColor),
                  ),
                ],
              ],
            ),
          ),
          _NavTile(
            routeName: 'bank',
            leading: const FlightAnchor(
              tag: FlightAnchor.bank,
              child: PageImage(pageId: 'bank', fallbackIcon: Icons.inventory_2),
            ),
            title: const Text('Bank'),
            trailing: Text('$inventoryUsed / $inventoryCapacity'),
          ),
          _SectionHeader(title: 'Combat', trailing: 'Lv. ${state.combatLevel}'),
          const SkillTile(skill: Skill.attack),
          const SkillTile(skill: Skill.strength),
          const SkillTile(skill: Skill.defence),
          const SkillTile(skill: Skill.hitpoints),
          const SkillTile(skill: Skill.ranged),
          const SkillTile(skill: Skill.magic),
          const SkillTile(skill: Skill.prayer),
          const SkillTile(skill: Skill.slayer),
          if (state.registries.hasSkill(Skill.corruption))
            const SkillTile(skill: Skill.corruption),
          _NavTile(
            routeName: 'golbin_raid',
            leading: const Icon(Icons.groups),
            title: const Text('Golbin Raid'),
            trailing: state.golbinRaid.run != null
                ? Text('Wave ${state.golbinRaid.run!.wave + 1}')
                : null,
          ),
          const _SectionHeader(title: 'Passive'),
          const SkillTile(skill: Skill.farming),
          const SkillTile(skill: Skill.town),
          const _SectionHeader(title: 'Skills'),
          const SkillTile(skill: Skill.woodcutting),
          const SkillTile(skill: Skill.fishing),
          const SkillTile(skill: Skill.firemaking),
          const SkillTile(skill: Skill.cooking),
          const SkillTile(skill: Skill.mining),
          const SkillTile(skill: Skill.smithing),
          const SkillTile(skill: Skill.thieving),
          const SkillTile(skill: Skill.fletching),
          const SkillTile(skill: Skill.crafting),
          const SkillTile(skill: Skill.runecrafting),
          const SkillTile(skill: Skill.herblore),
          const SkillTile(skill: Skill.agility),
          const SkillTile(skill: Skill.summoning),
          const SkillTile(skill: Skill.astrology),
          const SkillTile(skill: Skill.altMagic),
          // Expansion skills, only in games with their expansion.
          for (final skill in const [
            Skill.archaeology,
            Skill.cartography,
            Skill.harvesting,
          ])
            if (state.registries.hasSkill(skill)) SkillTile(skill: skill),
          const _SectionHeader(title: 'Other'),
          const _NavTile(
            routeName: 'activity_log',
            leading: Icon(Icons.history),
            title: Text('Activity Log'),
          ),
          const _NavTile(
            routeName: 'statistics',
            leading: Icon(Icons.bar_chart),
            title: Text('Statistics'),
          ),
          const _NavTile(
            routeName: 'settings',
            leading: Icon(Icons.settings),
            title: Text('Settings'),
          ),
          const _NavTile(
            routeName: 'save_slots',
            leading: Icon(Icons.save),
            title: Text('Save Slots'),
          ),
          const _NavTile(
            routeName: 'completion_log',
            leading: Icon(Icons.menu_book),
            title: Text('Completion Log'),
          ),
          if (state.findsAncientRelics || state.nextLevelCapChoice != null)
            _NavTile(
              routeName: 'ancient_relics',
              leading: const Icon(Icons.auto_awesome),
              title: const Text('Ancient Relics'),
              // A level cap pick waiting outranks the relic count.
              trailing: state.nextLevelCapChoice != null
                  ? const Text(
                      'Pick a cap',
                      style: TextStyle(color: Style.successColor),
                    )
                  : Text('${state.foundRelics.length}'),
            ),
          const _NavTile(
            routeName: 'achievements',
            leading: Icon(Icons.emoji_events),
            title: Text('Achievements'),
          ),
          if (state.registries.readables.loreBooks.isNotEmpty)
            _NavTile(
              routeName: 'lore',
              leading: Badge(
                isLabelVisible: state.unreadLoreBooks.isNotEmpty,
                label: Text('${state.unreadLoreBooks.length}'),
                child: const Icon(Icons.auto_stories),
              ),
              title: const Text('Lore'),
            ),
          const Divider(),
          const _NavTile(
            routeName: 'debug',
            leading: Icon(Icons.bug_report),
            title: Text('Debug'),
          ),
        ],
      ),
    );
  }
}

/// A navigation drawer that provides navigation to different screens.
class AppNavigationDrawer extends StatelessWidget {
  /// Constructs an [AppNavigationDrawer]
  const AppNavigationDrawer({super.key});

  @override
  Widget build(BuildContext context) {
    return const Drawer(child: NavigationContent());
  }
}
