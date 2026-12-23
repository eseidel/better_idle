import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart' hide Action;
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/screens/cartography.dart';
import 'package:ui/src/services/ui_preferences.dart';
import 'package:ui/src/widgets/action_grid.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/cost_row.dart';
import 'package:ui/src/widgets/disabled_button_tooltip.dart';
import 'package:ui/src/widgets/duration_badge_cell.dart';
import 'package:ui/src/widgets/game_scaffold.dart';
import 'package:ui/src/widgets/item_image.dart';
import 'package:ui/src/widgets/labeled_section.dart';
import 'package:ui/src/widgets/mastery_pool.dart';
import 'package:ui/src/widgets/remembered_tab_controller.dart';
import 'package:ui/src/widgets/remembered_view.dart';
import 'package:ui/src/widgets/selected_action.dart';
import 'package:ui/src/widgets/skill_fab.dart';
import 'package:ui/src/widgets/skill_image.dart';
import 'package:ui/src/widgets/skill_overflow_menu.dart';
import 'package:ui/src/widgets/skill_progress.dart';
import 'package:ui/src/widgets/style.dart';
import 'package:ui/src/widgets/xp_badges_row.dart';

/// Archaeology: excavating dig sites with maps and tools, and the museum.
class ArchaeologyPage extends StatefulWidget {
  const ArchaeologyPage({super.key});

  @override
  State<ArchaeologyPage> createState() => _ArchaeologyPageState();
}

class _ArchaeologyPageState extends State<ArchaeologyPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController = createRememberedTabController(
    vsync: this,
    length: 2,
    preferenceKey: 'archaeologyTab',
  );

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const skill = Skill.archaeology;
    return GameScaffold(
      title: const Text('Archaeology'),
      actions: const [SkillOverflowMenu(skill: skill)],
      floatingActionButton: const SkillFab(skill: skill),
      bottom: TabBar(
        controller: _tabController,
        tabs: const [
          Tab(text: 'Dig Sites'),
          Tab(text: 'Museum'),
        ],
      ),
      body: Column(
        children: [
          SkillProgress(skillState: context.state.skillState(skill)),
          const MasteryPoolProgress(skill: skill),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: const [_DigSitesTab(), _MuseumTab()],
            ),
          ),
        ],
      ),
    );
  }
}

class _DigSitesTab extends StatefulWidget {
  const _DigSitesTab();

  @override
  State<_DigSitesTab> createState() => _DigSitesTabState();
}

class _DigSitesTabState extends State<_DigSitesTab> {
  final _scrollController = RememberedScrollController(
    preferenceKey: 'archaeologyDigSitesScroll',
  );

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final sites = [
      for (final site in state.registries.archaeology.digSites)
        if (state.isDigSiteDiscovered(site)) site,
    ];
    final undiscovered =
        state.registries.archaeology.digSites.length - sites.length;
    final level = state.skillState(Skill.archaeology).skillLevel;
    final selected = resolveSelectedAction(state, Skill.archaeology, sites);
    if (selected == null) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'No dig sites discovered yet. Survey and travel on the '
            'Cartography world map to find them.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    // Every site the player can dig, then the next one to unlock.
    final unlocked = sites.where((s) => s.unlockLevel <= level).toList();
    final locked = sites.where((s) => s.unlockLevel > level);
    final nextLocked = locked.isEmpty
        ? null
        : locked.reduce((a, b) => a.unlockLevel <= b.unlockLevel ? a : b);

    return SingleChildScrollView(
      controller: _scrollController,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (selected.unlockLevel <= level)
            _DigSiteDetail(site: selected)
          else
            _LockedSite(site: selected),
          const SizedBox(height: 24),
          const Text(
            'Dig Sites',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          for (final site in unlocked)
            _DigSiteTile(
              site: site,
              selected: site.id == selected.id,
              onTap: () {
                context.dispatch(
                  SetSelectedSkillAction(
                    skill: Skill.archaeology,
                    actionId: site.id.localId,
                  ),
                );
                _scrollController.animateTo(
                  0,
                  duration: const Duration(milliseconds: 300),
                  curve: Curves.easeOut,
                );
              },
            ),
          if (nextLocked != null) _LockedSiteTile(site: nextLocked),
          if (undiscovered > 0)
            Card(
              margin: const EdgeInsets.symmetric(vertical: 4),
              child: ListTile(
                leading: const Icon(Icons.map),
                title: Text('$undiscovered more to discover'),
                subtitle: const Text('Find them on the world map'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => CartographyPage.goToWorldMap(context),
              ),
            ),
        ],
      ),
    );
  }
}

/// A one-line summary of a map: its tier and charges.
String _mapLabel(DigSiteMap map) =>
    '${map.tier.label} · ${preciseNumberString(map.charges)} charges';

class _DigSiteTile extends StatelessWidget {
  const _DigSiteTile({
    required this.site,
    required this.selected,
    required this.onTap,
  });

  final DigSite site;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final map = state.archaeology.digSite(site.id.localId).selectedMap;
    final isActive = state.isActionActive(site);
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      color: isActive ? Style.activeColorLight : null,
      shape: selected
          ? RoundedRectangleBorder(
              side: const BorderSide(color: Style.selectedColor, width: 2),
              borderRadius: BorderRadius.circular(8),
            )
          : null,
      child: ListTile(
        leading: CachedImage(assetPath: site.media, size: 40),
        title: Text(site.name),
        subtitle: Text(map == null ? 'No map' : _mapLabel(map)),
        trailing: Text('Lv. ${site.unlockLevel}'),
        onTap: onTap,
      ),
    );
  }
}

class _LockedSiteTile extends StatelessWidget {
  const _LockedSiteTile({required this.site});

  final DigSite site;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      color: Style.cellBackgroundColorLocked,
      child: ListTile(
        leading: const Icon(Icons.lock, color: Style.textColorSecondary),
        title: Row(
          children: [
            const Text(
              'Unlocked at ',
              style: TextStyle(color: Style.textColorSecondary),
            ),
            const SkillImage(skill: Skill.archaeology, size: 14),
            Text(
              ' Level ${site.unlockLevel}',
              style: const TextStyle(color: Style.textColorSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

class _LockedSite extends StatelessWidget {
  const _LockedSite({required this.site});

  final DigSite site;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Style.cellBackgroundColorLocked,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        children: [
          const Icon(Icons.lock, size: 48, color: Style.textColorSecondary),
          Text(site.name, style: const TextStyle(fontSize: 20)),
          Text('Unlocked at Level ${site.unlockLevel}'),
        ],
      ),
    );
  }
}

/// The chosen dig site: its maps, tools and the excavate button.
class _DigSiteDetail extends StatelessWidget {
  const _DigSiteDetail({required this.site});

  final DigSite site;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final siteState = state.archaeology.digSite(site.id.localId);
    final isActive = state.isActionActive(site);
    // A site with no tools starts with all of them (ToggleExcavationAction).
    final startReason = withDefaultArchaeologyTools(
      state,
      site,
    ).cannotStartReason(site);
    final canStart = startReason == null && !state.isStunned;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isActive
            ? Style.activeColorLight
            : Style.containerBackgroundLight,
        border: Border.all(
          color: isActive ? Style.activeColor : Style.iconColorDefault,
          width: isActive ? 2 : 1,
        ),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CachedImage(assetPath: site.media, size: 48),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Dig Site',
                      style: TextStyle(color: Style.textColorSecondary),
                    ),
                    Text(
                      site.name,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          MasteryProgressCell(masteryXp: state.actionState(site.id).masteryXp),
          const SizedBox(height: 12),
          _MapPicker(site: site, siteState: siteState),
          const SizedBox(height: 12),
          _ToolPicker(site: site, siteState: siteState),
          const SizedBox(height: 12),
          LabeledSection(
            label: 'On a find',
            child: Center(child: XpBadgesRow(action: site)),
          ),
          const SizedBox(height: 12),
          if (isActive) ...[
            ActionProgressBar(action: site),
            const SizedBox(height: 12),
          ],
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              DisabledButtonTooltip(
                message: canStart || isActive ? null : startReason,
                child: ElevatedButton(
                  onPressed: canStart || isActive
                      ? () =>
                            context.dispatch(ToggleExcavationAction(site: site))
                      : null,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: isActive ? Style.activeColor : null,
                  ),
                  child: Text(isActive ? 'Stop' : 'Excavate'),
                ),
              ),
              const SizedBox(width: 16),
              DurationBadgeCell(
                seconds: state.displayDurationSeconds(site).round(),
              ),
            ],
          ),
          // Below the button, which it would push away when open.
          _Finds(site: site),
        ],
      ),
    );
  }
}

class _MapPicker extends StatelessWidget {
  const _MapPicker({required this.site, required this.siteState});

  final DigSite site;
  final DigSiteState siteState;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final maxMaps = state.maxDigSiteMaps(site);
    final createReason = state.cannotCreateDigSiteMapReason(site);
    final cost = site.mapCreationCost;
    final atLimit = siteState.maps.length >= maxMaps;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Maps (${siteState.maps.length} / $maxMaps)',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final (index, map) in siteState.maps.indexed)
              ChoiceChip(
                label: Text(_mapLabel(map)),
                selected: siteState.selectedMapIndex == index,
                onSelected: (_) => context.dispatch(
                  SelectDigSiteMapAction(site: site, index: index),
                ),
              ),
          ],
        ),
        if (!atLimit) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              DisabledButtonTooltip(
                message: createReason,
                child: OutlinedButton(
                  onPressed: createReason == null
                      ? () =>
                            context.dispatch(CreateDigSiteMapAction(site: site))
                      : null,
                  child: const Text('Make Map'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(child: CostRow.fromItemCurrencyCosts(cost, state)),
            ],
          ),
        ],
      ],
    );
  }
}

class _ToolPicker extends StatelessWidget {
  const _ToolPicker({required this.site, required this.siteState});

  final DigSite site;
  final DigSiteState siteState;

  String _chance(GlobalState state, ArtefactSize size) =>
      formatChance(state.artefactChance(site, size));

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final hasMap = siteState.selectedMap != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Tools', style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final size in ArtefactSize.values)
              if (state.registries.archaeology.toolFor(size) case final tool?)
                FilterChip(
                  avatar: CachedImage(assetPath: tool.media, size: 20),
                  label: Text(
                    hasMap ? '${tool.name} ${_chance(state, size)}' : tool.name,
                  ),
                  selected: siteState.selectedTools.contains(size),
                  onSelected: (_) => context.dispatch(
                    ToggleArchaeologyToolAction(site: site, size: size),
                  ),
                ),
          ],
        ),
      ],
    );
  }
}

/// What each tool can find at a dig site, how rare it is, and what the
/// museum still lacks.
class _Finds extends StatefulWidget {
  const _Finds({required this.site});

  final DigSite site;

  @override
  State<_Finds> createState() => _FindsState();
}

class _FindsState extends State<_Finds> {
  static const _openKey = 'archaeologyFindsOpen';

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final site = widget.site;
    final data = state.registries.archaeology;
    final donated = state.archaeology.donatedArtefacts;
    final artefacts = site.artefactIds.toSet();
    final tools = state.archaeology.digSite(site.id.localId).selectedTools;
    return Material(
      type: MaterialType.transparency,
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        shape: const Border(),
        initiallyExpanded: uiPreferences.getBool(_openKey) ?? false,
        onExpansionChanged: (open) =>
            uiPreferences.setBool(_openKey, value: open),
        title: const Text(
          'Finds',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Text(
          'Museum ${artefacts.where(donated.contains).length} / '
          '${artefacts.length}',
        ),
        children: [
          for (final size in ArtefactSize.values) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                (data.toolFor(size)?.name ?? size.jsonName) +
                    (tools.isEmpty || tools.contains(size) ? '' : ' (off)'),
                style: const TextStyle(color: Style.textColorSecondary),
              ),
            ),
            for (final MapEntry(key: id, value: chance)
                in state.artefactFindChances(site, size).entries)
              _FindRow(
                item: state.registries.items.byId(id),
                chance: chance,
                donated: donated.contains(id),
              ),
          ],
        ],
      ),
    );
  }
}

class _FindRow extends StatelessWidget {
  const _FindRow({
    required this.item,
    required this.chance,
    required this.donated,
  });

  final Item item;
  final double chance;
  final bool donated;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          ItemImage(item: item, size: 28),
          const SizedBox(width: 8),
          Expanded(child: Text(item.name)),
          if (chance > 0)
            Text(
              '1 in ${preciseNumberString((1 / chance).round())} digs',
              style: const TextStyle(color: Style.textColorSecondary),
            ),
          const SizedBox(width: 8),
          SizedBox(
            width: 20,
            child: donated
                ? const Icon(
                    Icons.check,
                    size: 18,
                    color: Style.successColor,
                    semanticLabel: 'In the museum',
                  )
                : null,
          ),
        ],
      ),
    );
  }
}

class _MuseumTab extends StatefulWidget {
  const _MuseumTab();

  @override
  State<_MuseumTab> createState() => _MuseumTabState();
}

class _MuseumTabState extends State<_MuseumTab> {
  static const _keepOneKey = 'archaeologyKeepOneGeneric';

  bool _keepOne = uiPreferences.getBool(_keepOneKey) ?? false;

  final _collapsed = CollapsedSections(
    preferenceKey: 'archaeologyMuseumCollapsed',
    startCollapsed: true,
  );

  @override
  void dispose() {
    _collapsed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final data = state.registries.archaeology;
    final donated = state.archaeology.donationCount;
    final next = data.nextRewardAfter(donated);
    final toDonate = state.artefactsToDonate;
    final generic = state.genericArtefactsToDonate(keepOne: _keepOne);
    final genericCount = generic.values.fold(0, (a, b) => a + b);
    final tokens = state.museumTokensFor(generic);
    final items = state.registries.items;

    return RememberedScroll(
      preferenceKey: 'archaeologyMuseumScroll',
      builder: (context, controller) => ListView(
        controller: controller,
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Donated $donated / ${data.artefactIds.length}',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          Text(
            next == null
                ? 'Every museum reward earned'
                : 'Next reward at ${next.museumCount} donations',
            style: const TextStyle(color: Style.textColorSecondary),
          ),
          const SizedBox(height: 16),
          const Text(
            'Ready to donate',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          if (toDonate.isEmpty)
            const Text(
              'No new artefacts in the bank',
              style: TextStyle(color: Style.textColorSecondary),
            )
          else ...[
            Align(
              alignment: Alignment.centerLeft,
              child: ElevatedButton(
                onPressed: () =>
                    context.dispatch(DonateArtefactsAction(toDonate)),
                child: Text('Donate all ${toDonate.length}'),
              ),
            ),
            for (final id in toDonate)
              ListTile(
                dense: true,
                leading: ItemImage(item: items.byId(id)),
                title: Text(items.byId(id).name),
                trailing: TextButton(
                  onPressed: () =>
                      context.dispatch(DonateArtefactsAction([id])),
                  child: const Text('Donate'),
                ),
              ),
          ],
          const SizedBox(height: 16),
          const Text(
            'Generic artefacts',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Keep one of each'),
            value: _keepOne,
            onChanged: (value) {
              uiPreferences.setBool(_keepOneKey, value: value);
              setState(() => _keepOne = value);
            },
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: ElevatedButton(
              onPressed: genericCount == 0
                  ? null
                  : () => context.dispatch(
                      DonateGenericArtefactsAction(keepOne: _keepOne),
                    ),
              child: Text(
                genericCount == 0
                    ? 'No generic artefacts to donate'
                    : 'Donate $genericCount for $tokens Museum Tokens',
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Collection',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          for (final site in data.digSites)
            _SiteCollection(site: site, collapsed: _collapsed),
        ],
      ),
    );
  }
}

/// One dig site's artefacts, the donated ones shown in full color.
class _SiteCollection extends StatelessWidget {
  const _SiteCollection({required this.site, required this.collapsed});

  final DigSite site;
  final CollapsedSections collapsed;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final donatedIds = state.archaeology.donatedArtefacts;
    final ids = site.artefactIds.toSet();
    final have = ids.where(donatedIds.contains).length;
    final id = site.id.toJson();
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      initiallyExpanded: !collapsed.isCollapsed(id),
      onExpansionChanged: (_) => collapsed.toggle(id),
      leading: CachedImage(assetPath: site.media, size: 32),
      title: Text(site.name),
      trailing: Text('$have / ${ids.length}'),
      children: [
        Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (final id in ids)
              Tooltip(
                message: state.registries.items.byId(id).name,
                child: Opacity(
                  opacity: donatedIds.contains(id) ? 1 : 0.3,
                  child: ItemImage(item: state.registries.items.byId(id)),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
