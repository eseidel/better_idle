import 'package:go_router/go_router.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/screens/achievements.dart';
import 'package:ui/src/screens/activity_log.dart';
import 'package:ui/src/screens/agility.dart';
import 'package:ui/src/screens/alt_magic.dart';
import 'package:ui/src/screens/ancient_relics.dart';
import 'package:ui/src/screens/archaeology.dart';
import 'package:ui/src/screens/astrology.dart';
import 'package:ui/src/screens/bank.dart';
import 'package:ui/src/screens/cartography.dart';
import 'package:ui/src/screens/combat.dart';
import 'package:ui/src/screens/completion_log.dart';
import 'package:ui/src/screens/constellation_detail.dart';
import 'package:ui/src/screens/cooking.dart';
import 'package:ui/src/screens/corruption.dart';
import 'package:ui/src/screens/crafting.dart';
import 'package:ui/src/screens/debug.dart';
import 'package:ui/src/screens/farming.dart';
import 'package:ui/src/screens/firemaking.dart';
import 'package:ui/src/screens/fishing.dart';
import 'package:ui/src/screens/fletching.dart';
import 'package:ui/src/screens/golbin_raid.dart';
import 'package:ui/src/screens/gravestone.dart';
import 'package:ui/src/screens/harvesting.dart';
import 'package:ui/src/screens/herblore.dart';
import 'package:ui/src/screens/lore.dart';
import 'package:ui/src/screens/mining.dart';
import 'package:ui/src/screens/runecrafting.dart';
import 'package:ui/src/screens/save_slots.dart';
import 'package:ui/src/screens/settings.dart';
import 'package:ui/src/screens/shop.dart';
import 'package:ui/src/screens/smithing.dart';
import 'package:ui/src/screens/statistics.dart';
import 'package:ui/src/screens/summoning.dart';
import 'package:ui/src/screens/thieving.dart';
import 'package:ui/src/screens/township.dart';
import 'package:ui/src/screens/woodcutting.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/game_scaffold.dart';
import 'package:ui/src/widgets/navigation_drawer.dart';
import 'package:ui/src/widgets/onboarding.dart';
import 'package:ui/src/widgets/recent_skills.dart';
import 'package:ui/src/widgets/skill_unlock.dart';
import 'package:ui/src/widgets/skills.dart';

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

/// Shorthand for a simple named route with a const page widget.
GoRoute _route(String name, Widget page) =>
    GoRoute(path: '/$name', name: name, builder: (context, _) => page);

final GoRouter router = GoRouter(
  navigatorKey: navigatorKey,
  initialLocation: '/bank',
  routes: <RouteBase>[
    GoRoute(path: '/', redirect: (context, state) => '/bank'),
    ShellRoute(
      builder: (context, state, child) {
        return _ResponsiveShell(
          child: RecentSkillRecorder(
            path: state.uri.path,
            child: PageTipHost(
              path: state.uri.path,
              child: _GameModeGate(path: state.uri.path, child: child),
            ),
          ),
        );
      },
      routes: [
        _route('bank', const BankPage()),
        _route('woodcutting', const WoodcuttingPage()),
        _route('firemaking', const FiremakingPage()),
        _route('fishing', const FishingPage()),
        _route('cooking', const CookingPage()),
        _route('mining', const MiningPage()),
        _route('harvesting', const HarvestingPage()),
        _route('smithing', const SmithingPage()),
        _route('thieving', const ThievingPage()),
        _route('fletching', const FletchingPage()),
        _route('crafting', const CraftingPage()),
        _route('herblore', const HerblorePage()),
        _route('township', const TownshipPage()),
        _route('farming', const FarmingPage()),
        _route('runecrafting', const RunecraftingPage()),
        _route('combat', const CombatPage()),
        _route('agility', const AgilityPage()),
        _route('summoning', const SummoningPage()),
        GoRoute(
          path: '/astrology',
          name: 'astrology',
          builder: (context, _) => const AstrologyPage(),
          routes: [
            GoRoute(
              path: ':constellationId',
              name: 'constellation',
              builder: (context, state) {
                final id = state.pathParameters['constellationId']!;
                final melvorId = MelvorId.fromJson(id);
                return ConstellationDetailPage(constellationId: melvorId);
              },
            ),
          ],
        ),
        _route('alt_magic', const AltMagicPage()),
        _route('archaeology', const ArchaeologyPage()),
        _route('cartography', const CartographyPage()),
        _route('corruption', const CorruptionPage()),
        GoRoute(
          path: '/shop',
          name: 'shop',
          // `?purchase=<id>` opens the shop at that purchase (item sheets
          // link here).
          builder: (context, state) {
            final purchase = state.uri.queryParameters['purchase'];
            return ShopPage(
              key: ValueKey(purchase),
              focus: purchase == null ? null : MelvorId.fromJson(purchase),
            );
          },
        ),
        _route('golbin_raid', const GolbinRaidPage()),
        _route('debug', const DebugPage()),
        _route('activity_log', const ActivityLogPage()),
        _route('statistics', const StatisticsPage()),
        _route('settings', const SettingsPage()),
        _route('completion_log', const CompletionLogPage()),
        _route('achievements', const AchievementsPage()),
        GoRoute(
          path: '/lore',
          name: 'lore',
          builder: (context, _) => const LorePage(),
          routes: [
            GoRoute(
              path: ':bookId',
              name: 'lore_book',
              builder: (context, state) {
                final id = MelvorId.fromJson(state.pathParameters['bookId']!);
                return LoreBookPage(key: ValueKey(id), bookId: id);
              },
            ),
          ],
        ),
        _route('ancient_relics', const AncientRelicsPage()),
        _route('save_slots', const SaveSlotsPage()),
      ],
    ),
  ],
);

/// Pages that stay reachable once a permadeath character has died.
const _pagesAfterDeath = {
  '/save_slots',
  '/statistics',
  '/completion_log',
  '/activity_log',
};

/// Swaps the page at [path] for what the game mode allows: the gravestone
/// once a permadeath character has died, or the unlock offer for a locked
/// skill. Gating here covers every way of reaching a page.
class _GameModeGate extends StatelessWidget {
  const _GameModeGate({required this.path, required this.child});

  final String path;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    if (state.isGameOver && !_pagesAfterDeath.contains(path)) {
      return const GravestonePage();
    }
    // Combat skills share the combat page, which is never locked.
    for (final skill in Skill.values.where((s) => !s.isCombatSkill)) {
      if ('/${skill.routeName}' == path && !state.isSkillUnlocked(skill)) {
        return LockedSkillPage(skill: skill);
      }
    }
    return child;
  }
}

/// Shell widget that shows a persistent sidebar on wide screens.
///
/// On narrow screens this is a no-op pass-through; the child pages handle
/// their own drawer via [GameScaffold] / [AppNavigationDrawer].
class _ResponsiveShell extends StatelessWidget {
  const _ResponsiveShell({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.sizeOf(context).width >= sidebarBreakpoint;
    if (!isWide) return child;

    return Row(
      children: [
        const SizedBox(
          width: sidebarWidth,
          child: Material(child: NavigationContent(isDrawer: false)),
        ),
        const VerticalDivider(width: 1),
        Expanded(child: child),
      ],
    );
  }
}
