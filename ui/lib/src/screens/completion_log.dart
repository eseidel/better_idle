import 'package:flutter/material.dart';
import 'package:logic/logic.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/services/ui_preferences.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/game_scaffold.dart';
import 'package:ui/src/widgets/pet_found_dialog.dart';
import 'package:ui/src/widgets/style.dart';

/// A tab of the Completion Log.
enum CompletionLogTab {
  skills('Skills'),
  mastery('Mastery'),
  items('Items'),
  monsters('Monsters'),
  pets('Pets');

  const CompletionLogTab(this.label);

  final String label;

  /// [UiPreferences] key the open tab is remembered under.
  static const preferenceKey = 'completionLogTab';

  /// The tab label with this category's progress, e.g. "Items 12.50%".
  String labelWithPercent(Completion completion) =>
      '$label ${formatCompletionPercent(progressIn(completion).percent)}';

  CompletionProgress progressIn(Completion completion) => switch (this) {
    skills => completion.skills,
    mastery => completion.mastery,
    items => completion.items,
    monsters => completion.monsters,
    pets => completion.pets,
  };
}

/// Which entries the Completion Log lists.
enum CompletionLogFilter {
  all('All'),
  missing('Missing'),
  done('Done');

  const CompletionLogFilter(this.label);

  final String label;

  /// [UiPreferences] key the filter is remembered under.
  static const preferenceKey = 'completionLogFilter';

  bool shows({required bool done}) => switch (this) {
    all => true,
    missing => !done,
    CompletionLogFilter.done => done,
  };
}

/// Formats a completion percent the way Melvor does (two decimals).
String formatCompletionPercent(double percent) =>
    '${percent.toStringAsFixed(2)}%';

/// The Completion Log: overall completion and, per category, what is done
/// and what is missing.
///
/// With expansion data loaded, a picker switches between the base game, each
/// expansion and true completion (Melvor's visible-completion buttons).
///
/// Unlike Melvor, the open tab, filter and scope survive restarts, each tab
/// keeps its scroll position for the session, and missing items and
/// monsters are shown (dimmed, with their names) so the player knows what
/// to look for.
class CompletionLogPage extends StatefulWidget {
  const CompletionLogPage({super.key});

  @override
  State<CompletionLogPage> createState() => _CompletionLogPageState();
}

class _CompletionLogPageState extends State<CompletionLogPage>
    with SingleTickerProviderStateMixin {
  /// Scroll offsets per tab, kept for the session so leaving the page and
  /// coming back returns to the same place.
  static final Map<CompletionLogTab, double> _scrollOffsets = {};

  late final TabController _tabController;
  CompletionLogFilter _filter =
      uiPreferences.getEnum(
        CompletionLogFilter.preferenceKey,
        CompletionLogFilter.values,
      ) ??
      CompletionLogFilter.all;

  /// [UiPreferences] key the completion scope is remembered under.
  static const scopePreferenceKey = 'completionScope';

  CompletionScope _scope =
      uiPreferences.getEnum(scopePreferenceKey, CompletionScope.values) ??
      CompletionScope.baseGame;

  @override
  void initState() {
    super.initState();
    final tab =
        uiPreferences.getEnum(
          CompletionLogTab.preferenceKey,
          CompletionLogTab.values,
        ) ??
        CompletionLogTab.skills;
    _tabController = TabController(
      length: CompletionLogTab.values.length,
      initialIndex: tab.index,
      vsync: this,
    )..addListener(_onTabChanged);
  }

  void _onTabChanged() {
    if (_tabController.indexIsChanging) return;
    uiPreferences.setEnum(
      CompletionLogTab.preferenceKey,
      CompletionLogTab.values[_tabController.index],
    );
  }

  void _setFilter(CompletionLogFilter filter) {
    uiPreferences.setEnum(CompletionLogFilter.preferenceKey, filter);
    setState(() => _filter = filter);
  }

  void _setScope(CompletionScope scope) {
    uiPreferences.setEnum(scopePreferenceKey, scope);
    setState(() => _scope = scope);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return StoreConnector<GlobalState, _CompletionLogViewModel>(
      converter: (store) {
        final scopes = CompletionScope.available(store.state.registries);
        // A remembered expansion that is no longer loaded falls back to the
        // base game.
        final scope = scopes.contains(_scope)
            ? _scope
            : CompletionScope.baseGame;
        return _CompletionLogViewModel(store.state, scope, scopes);
      },
      distinct: true,
      builder: (context, viewModel) {
        final completion = viewModel.completion;
        final scope = viewModel.scope;
        return GameScaffold(
          title: const Text('Completion Log'),
          bottom: TabBar(
            controller: _tabController,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              for (final tab in CompletionLogTab.values)
                Tab(text: tab.labelWithPercent(completion)),
            ],
          ),
          body: Column(
            children: [
              _OverallHeader(
                completion: completion,
                filter: _filter,
                onFilterChanged: _setFilter,
                scope: scope,
                scopes: viewModel.scopes,
                onScopeChanged: _setScope,
              ),
              Expanded(
                child: TabBarView(
                  controller: _tabController,
                  children: [
                    for (final tab in CompletionLogTab.values)
                      _RememberedScroll(
                        offsets: _scrollOffsets,
                        tab: tab,
                        builder: (controller) =>
                            _buildTab(tab, viewModel.state, scope, controller),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildTab(
    CompletionLogTab tab,
    GlobalState state,
    CompletionScope scope,
    ScrollController controller,
  ) {
    final registries = state.registries;
    return switch (tab) {
      CompletionLogTab.skills => _ProgressList(
        controller: controller,
        rows: [
<<<<<<< HEAD
          for (final skill in Skill.leveled)
            (skill, Completion.skillProgress(state, skill, scope: scope)),
        ].where(_showsRow).toList(),
=======
          for (final skill in registries.leveledSkills)
            (skill, Completion.skillProgress(state, skill)),
        ].where((row) => _filter.shows(done: row.$2.isComplete)).toList(),
>>>>>>> 3391c29 (feat: Archaeology and Cartography skills exist behind Atlas of Discovery (#295))
        detail: (progress) => 'Level ${progress.current} / ${progress.maximum}',
      ),
      CompletionLogTab.mastery => _ProgressList(
        controller: controller,
        rows: [
<<<<<<< HEAD
          for (final skill in Skill.withMastery)
            (skill, Completion.masteryProgress(state, skill, scope: scope)),
        ].where(_showsRow).toList(),
=======
          for (final skill in registries.masterySkills)
            (skill, Completion.masteryProgress(state, skill)),
        ].where((row) => _filter.shows(done: row.$2.isComplete)).toList(),
>>>>>>> 3391c29 (feat: Archaeology and Cartography skills exist behind Atlas of Discovery (#295))
        detail: (progress) =>
            'Mastery ${progress.current} / ${progress.maximum}',
      ),
      CompletionLogTab.items => _IconGrid(
        controller: controller,
        cells: [
          for (final item in registries.completionItems)
            if (scope.includes(item.id.namespace) &&
                _filter.shows(done: state.hasFoundItem(item.id)))
              _LogCell(
                name: item.name,
                media: item.media,
                done: state.hasFoundItem(item.id),
              ),
        ],
      ),
      CompletionLogTab.monsters => _IconGrid(
        controller: controller,
        cells: [
          for (final monster in registries.completionMonsters)
            if (scope.includes(monster.id.localId.namespace) &&
                _filter.shows(done: state.hasKilledMonster(monster.id.localId)))
              _LogCell(
                name: monster.name,
                media: monster.media,
                done: state.hasKilledMonster(monster.id.localId),
                detail: _killText(
                  state.statistics.monsterKillCount(monster.id.localId),
                ),
              ),
        ],
      ),
      CompletionLogTab.pets => _IconGrid(
        controller: controller,
        cells: [
          for (final pet in registries.pets.completionPets)
            if (scope.includes(pet.id.namespace) &&
                _filter.shows(done: state.unlockedPets.contains(pet.id)))
              _LogCell(
                name: pet.name,
                media: pet.media,
                done: state.unlockedPets.contains(pet.id),
                // Pets stay secret until found, as in Melvor: their names
                // and art are the reward.
                hideUntilDone: true,
                onTap: () => showDialog<void>(
                  context: context,
                  builder: (_) => PetFoundDialog(
                    pet: pet,
                    modifierMetadata: registries.modifierMetadata,
                  ),
                ),
              ),
        ],
      ),
    };
  }

  /// Whether the filter shows a progress row. Rows with nothing to do in
  /// this scope (a skill with no expansion levels) are left out.
  bool _showsRow((Skill, CompletionProgress) row) =>
      row.$2.maximum > 0 && _filter.shows(done: row.$2.isComplete);

  static String _killText(int kills) => kills == 1 ? '1 kill' : '$kills kills';
}

/// Rebuilds only when something the log shows changes, not on every tick.
@immutable
class _CompletionLogViewModel {
  _CompletionLogViewModel(this.state, this.scope, this.scopes)
    : completion = Completion.of(state, scope: scope);

  final GlobalState state;
  final CompletionScope scope;
  final List<CompletionScope> scopes;
  final Completion completion;

  // Every category only grows, so equal progress means an equal log. Kill
  // counts are shown too, so a new kill (a new Statistics) also counts.
  @override
  bool operator ==(Object other) =>
      other is _CompletionLogViewModel &&
      other.scope == scope &&
      identical(other.state.statistics, state.statistics) &&
      other.completion.skills == completion.skills &&
      other.completion.mastery == completion.mastery &&
      other.completion.items == completion.items &&
      other.completion.monsters == completion.monsters &&
      other.completion.pets == completion.pets;

  @override
  int get hashCode => Object.hash(
    scope,
    completion.skills,
    completion.mastery,
    completion.items,
    completion.monsters,
    completion.pets,
  );
}

class _OverallHeader extends StatelessWidget {
  const _OverallHeader({
    required this.completion,
    required this.filter,
    required this.onFilterChanged,
    required this.scope,
    required this.scopes,
    required this.onScopeChanged,
  });

  final Completion completion;
  final CompletionLogFilter filter;
  final ValueChanged<CompletionLogFilter> onFilterChanged;
  final CompletionScope scope;
  final List<CompletionScope> scopes;
  final ValueChanged<CompletionScope> onScopeChanged;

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
            'Completion: ${formatCompletionPercent(completion.percent)}',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          if (scopes.length > 1)
            DropdownButton<CompletionScope>(
              value: scope,
              items: [
                for (final s in scopes)
                  DropdownMenuItem(value: s, child: Text(s.label)),
              ],
              onChanged: (s) {
                if (s != null) onScopeChanged(s);
              },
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

/// Gives [builder] a scroll controller that starts at, and records into,
/// the session's saved offset for [tab].
class _RememberedScroll extends StatefulWidget {
  const _RememberedScroll({
    required this.offsets,
    required this.tab,
    required this.builder,
  });

  final Map<CompletionLogTab, double> offsets;
  final CompletionLogTab tab;
  final Widget Function(ScrollController controller) builder;

  @override
  State<_RememberedScroll> createState() => _RememberedScrollState();
}

class _RememberedScrollState extends State<_RememberedScroll> {
  late final ScrollController _controller = ScrollController(
    initialScrollOffset: widget.offsets[widget.tab] ?? 0,
  )..addListener(_record);

  void _record() => widget.offsets[widget.tab] = _controller.offset;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_controller);
}

class _ProgressList extends StatelessWidget {
  const _ProgressList({
    required this.controller,
    required this.rows,
    required this.detail,
  });

  final ScrollController controller;
  final List<(Skill, CompletionProgress)> rows;
  final String Function(CompletionProgress progress) detail;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return const _EmptyFilter();
    return ListView.builder(
      controller: controller,
      itemCount: rows.length,
      itemBuilder: (context, index) {
        final (skill, progress) = rows[index];
        return ListTile(
          dense: true,
          leading: CachedImage(assetPath: skill.assetPath, size: 28),
          title: Text(skill.name),
          subtitle: LinearProgressIndicator(value: progress.percent / 100),
          trailing: Text(
            '${detail(progress)}\n${formatCompletionPercent(progress.percent)}',
            textAlign: TextAlign.end,
            style: TextStyle(
              color: progress.isComplete
                  ? Style.successColor
                  : Style.textColorSecondary,
            ),
          ),
        );
      },
    );
  }
}

class _IconGrid extends StatelessWidget {
  const _IconGrid({required this.controller, required this.cells});

  final ScrollController controller;
  final List<_LogCell> cells;

  @override
  Widget build(BuildContext context) {
    if (cells.isEmpty) return const _EmptyFilter();
    return GridView.builder(
      controller: controller,
      padding: const EdgeInsets.all(12),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: _LogCell.size + 4,
        mainAxisSpacing: 4,
        crossAxisSpacing: 4,
      ),
      itemCount: cells.length,
      itemBuilder: (context, index) => cells[index],
    );
  }
}

class _EmptyFilter extends StatelessWidget {
  const _EmptyFilter();

  @override
  Widget build(BuildContext context) =>
      const Center(child: Text('Nothing to show for this filter.'));
}

class _LogCell extends StatelessWidget {
  const _LogCell({
    required this.name,
    required this.media,
    required this.done,
    this.detail,
    this.hideUntilDone = false,
    this.onTap,
  });

  static const double size = 48;

  final String name;
  final String? media;
  final bool done;
  final String? detail;
  final bool hideUntilDone;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final hidden = hideUntilDone && !done;
    final message = hidden
        ? '???'
        : [name, if (detail != null && done) detail].join('\n');
    return Tooltip(
      message: message,
      child: GestureDetector(
        onTap: done ? onTap : null,
        child: Container(
          decoration: BoxDecoration(
            color: Style.cellBackgroundColor,
            borderRadius: BorderRadius.circular(4),
            border: done ? Border.all(color: Style.successColor) : null,
          ),
          child: hidden
              ? const Center(
                  child: Icon(
                    Icons.help_outline,
                    size: size * 0.6,
                    color: Style.iconColorDefault,
                  ),
                )
              : Opacity(
                  opacity: done ? 1 : 0.3,
                  child: CachedImage(assetPath: media, size: size),
                ),
        ),
      ),
    );
  }
}
