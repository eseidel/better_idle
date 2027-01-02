import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/screens/completion_log.dart' show CompletionLogFilter;
import 'package:ui/src/services/ui_preferences.dart';
import 'package:ui/src/widgets/game_scaffold.dart';
import 'package:ui/src/widgets/remembered_view.dart';
import 'package:ui/src/widgets/style.dart';
import 'package:ui/src/widgets/wide_layout.dart';

/// [UiPreferences] key the achievements filter is remembered under.
const achievementsFilterKey = 'achievementsFilter';

/// Every achievement, with the ones this save has earned lit up.
///
/// Achievements for another game mode can't be earned in this save, so
/// they are listed last, under their own header, and left out of the count.
/// The All/Missing/Done filter is remembered across visits and restarts.
class AchievementsPage extends StatefulWidget {
  const AchievementsPage({super.key});

  @override
  State<AchievementsPage> createState() => _AchievementsPageState();
}

class _AchievementsPageState extends State<AchievementsPage> {
  CompletionLogFilter _filter =
      uiPreferences.getEnum(
        achievementsFilterKey,
        CompletionLogFilter.values,
      ) ??
      CompletionLogFilter.all;

  void _setFilter(CompletionLogFilter filter) {
    uiPreferences.setEnum(achievementsFilterKey, filter);
    setState(() => _filter = filter);
  }

  @override
  Widget build(BuildContext context) {
    return StoreConnector<GlobalState, _AchievementsViewModel>(
      converter: (store) => _AchievementsViewModel(store.state),
      distinct: true,
      builder: (context, viewModel) {
        final available = viewModel.available;
        final others = viewModel.otherModes;
        final earnedCount = available.where(viewModel.isEarned).length;
        bool shows(Achievement a) => _filter.shows(done: viewModel.isEarned(a));
        return GameScaffold(
          title: const Text('Achievements'),
          body: RememberedScroll(
            preferenceKey: 'achievementsScroll',
            builder: (context, controller) => ListView(
              controller: controller,
              children: [
                _Header(
                  earned: earnedCount,
                  total: available.length,
                  filter: _filter,
                  onFilterChanged: _setFilter,
                ),
                TileColumns(
                  children: [
                    for (final achievement in available.where(shows))
                      _AchievementTile(
                        achievement: achievement,
                        earned: viewModel.isEarned(achievement),
                      ),
                  ],
                ),

                if (others.any(shows)) ...[
                  const _SectionHeader(title: 'Other game modes'),
                  TileColumns(
                    children: [
                      for (final achievement in others.where(shows))
                        _AchievementTile(
                          achievement: achievement,
                          earned: viewModel.isEarned(achievement),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Rebuilds only when an achievement is earned, not on every tick.
@immutable
class _AchievementsViewModel {
  _AchievementsViewModel(GlobalState state)
    : earned = state.earnedAchievements,
      available = [
        for (final a in state.registries.achievements.all)
          if (a.isAvailableIn(state)) a,
      ],
      otherModes = [
        for (final a in state.registries.achievements.all)
          if (!a.isAvailableIn(state)) a,
      ];

  final Set<MelvorId> earned;
  final List<Achievement> available;
  final List<Achievement> otherModes;

  bool isEarned(Achievement achievement) => earned.contains(achievement.id);

  // Earned achievements only grow and the mode never changes, so the same
  // earned set means the same page.
  @override
  bool operator ==(Object other) =>
      other is _AchievementsViewModel &&
      identical(other.earned, earned) &&
      other.available.length == available.length;

  @override
  int get hashCode => Object.hash(earned.length, available.length);
}

class _Header extends StatelessWidget {
  const _Header({
    required this.earned,
    required this.total,
    required this.filter,
    required this.onFilterChanged,
  });

  final int earned;
  final int total;
  final CompletionLogFilter filter;
  final ValueChanged<CompletionLogFilter> onFilterChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      color: Style.categoryHeaderColor,
      child: Wrap(
        spacing: 16,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            'Earned: $earned / $total',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          SegmentedButton<CompletionLogFilter>(
            showSelectedIcon: false,
            segments: [
              for (final f in CompletionLogFilter.values)
                ButtonSegment(value: f, label: Text(f.label)),
            ],
            selected: {filter},
            onSelectionChanged: (s) => onFilterChanged(s.first),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      color: Style.categoryHeaderColor,
      child: Text(
        title,
        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
      ),
    );
  }
}

class _AchievementTile extends StatelessWidget {
  const _AchievementTile({required this.achievement, required this.earned});

  final Achievement achievement;
  final bool earned;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: earned ? 1 : 0.5,
      child: ListTile(
        leading: Icon(
          earned ? Icons.emoji_events : Icons.emoji_events_outlined,
          color: earned ? Style.achievementColor : Style.textColorSecondary,
        ),
        title: Text(achievement.name),
        subtitle: Text(achievement.description),
      ),
    );
  }
}
