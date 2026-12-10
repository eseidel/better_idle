import 'package:go_router/go_router.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart' hide NavigationMode;
import 'package:ui/src/services/ui_preferences.dart';
import 'package:ui/src/widgets/game_scaffold.dart';
import 'package:ui/src/widgets/navigation_drawer.dart';
import 'package:ui/src/widgets/router.dart';
import 'package:ui/src/widgets/skill_image.dart';
import 'package:ui/src/widgets/skills.dart';
import 'package:ui/src/widgets/style.dart';

/// The skill pages the player visited last, most recent first, so switching
/// back to one is a single tap instead of opening the drawer and scrolling.
///
/// Combat is one page for eight skills; it is recorded as [Skill.attack].
/// Kept in [UiPreferences] so the list survives restarts.
abstract final class RecentSkills {
  static const preferenceKey = 'recentSkills';

  /// How many skills the drawer's recent row shows.
  static const maxCount = 5;

  /// The skill whose page is at [path], or null for a non-skill page.
  static Skill? forPath(String path) {
    final segments = Uri.parse(path).pathSegments;
    if (segments.isEmpty) return null;
    final route = segments.first;
    if (route == Skill.attack.routeName) return Skill.attack;
    for (final skill in Skill.values) {
      if (!skill.isCombatSkill && skill.routeName == route) return skill;
    }
    return null;
  }

  /// The saved list, most recent first.
  static List<Skill> load() {
    final ids = uiPreferences.getStringList(preferenceKey) ?? const [];
    return [for (final id in ids) ?Skill.maybeFromId(MelvorId.fromJson(id))];
  }

  /// [recent] with [current] moved to the front, capped at [maxCount].
  static List<Skill> withVisit(List<Skill> recent, Skill? current) => [
    ?current,
    ...recent.where((skill) => skill != current),
  ].take(maxCount).toList();

  /// Records a visit to the page at [path], if it is a skill page.
  static void visit(String path) {
    final skill = forPath(path);
    if (skill == null) return;
    final recent = load();
    if (recent.firstOrNull == skill) return;
    uiPreferences.setStringList(preferenceKey, [
      for (final skill in withVisit(recent, skill)) skill.id.fullId,
    ]);
  }

  /// The path of the page the router is showing now.
  static String get currentPath =>
      router.routerDelegate.currentConfiguration.uri.path;

  static String label(Skill skill) =>
      skill == Skill.attack ? 'Combat' : skill.name;
}

/// Records each skill page the player opens into [RecentSkills].
class RecentSkillRecorder extends StatefulWidget {
  const RecentSkillRecorder({
    required this.path,
    required this.child,
    super.key,
  });

  final String path;
  final Widget child;

  @override
  State<RecentSkillRecorder> createState() => _RecentSkillRecorderState();
}

class _RecentSkillRecorderState extends State<RecentSkillRecorder> {
  @override
  void initState() {
    super.initState();
    RecentSkills.visit(widget.path);
  }

  @override
  void didUpdateWidget(RecentSkillRecorder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) RecentSkills.visit(widget.path);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// A row of the recently visited skills at the top of the navigation list.
///
/// The page on screen leads the row even if the recorder has not saved it
/// yet (the sidebar builds before the page does).
class RecentSkillsRow extends StatelessWidget {
  const RecentSkillsRow({super.key});

  @override
  Widget build(BuildContext context) {
    final current = RecentSkills.forPath(GoRouterState.of(context).uri.path);
    final recent = RecentSkills.withVisit(RecentSkills.load(), current);
    if (recent.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      child: Row(
        children: [
          for (final skill in recent)
            IconButton(
              tooltip: RecentSkills.label(skill),
              isSelected: skill == current,
              style: IconButton.styleFrom(
                backgroundColor: skill == current
                    ? Style.activeColorLight
                    : null,
              ),
              icon: SkillImage(skill: skill, size: 28),
              onPressed: () =>
                  NavigationMode.navigateTo(context, skill.routeName),
            ),
        ],
      ),
    );
  }
}

/// On phones, an app bar button back to the skill visited before this page:
/// one tap to bounce between two skills.
class PreviousSkillButton extends StatelessWidget {
  const PreviousSkillButton({super.key});

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.sizeOf(context).width >= sidebarBreakpoint) {
      // The sidebar's recent row is always on screen.
      return const SizedBox.shrink();
    }
    final current = RecentSkills.forPath(RecentSkills.currentPath);
    final previous = RecentSkills.load()
        .where((skill) => skill != current)
        .firstOrNull;
    if (previous == null) return const SizedBox.shrink();
    return IconButton(
      tooltip: 'Back to ${RecentSkills.label(previous)}',
      icon: SkillImage(skill: previous, size: 24),
      onPressed: () => router.goNamed(previous.routeName),
    );
  }
}
