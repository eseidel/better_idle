import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/services/ui_preferences.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/cost_row.dart';
import 'package:ui/src/widgets/remembered_view.dart';
import 'package:ui/src/widgets/style.dart';

/// Upgrading and refining the maps of discovered dig sites.
///
/// One dig site at a time, remembered across visits; its maps are chips,
/// the chosen one shows its upgrade progress and refinement slots.
class DigSiteMapsTab extends StatefulWidget {
  const DigSiteMapsTab({super.key});

  @override
  State<DigSiteMapsTab> createState() => _DigSiteMapsTabState();
}

/// The dig site last looked at, by id.
const _siteKey = 'cartographyMapsSite';

class _DigSiteMapsTabState extends State<DigSiteMapsTab> {
  String? _siteId = uiPreferences.getString(_siteKey);

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final sites = [
      for (final site in state.registries.archaeology.digSites)
        if (state.isDigSiteDiscovered(site) &&
            state.archaeology.digSite(site.id.localId).maps.isNotEmpty)
          site,
    ];
    if (sites.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Discover a dig site on the world map for its first map.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    final site = sites.firstWhere(
      (s) => s.id.toJson() == _siteId,
      orElse: () => sites.first,
    );
    return RememberedScroll(
      preferenceKey: 'digSiteMapsScroll',
      builder: (context, controller) => ListView(
        controller: controller,
        padding: const EdgeInsets.all(16),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: DropdownButton<DigSite>(
              value: site,
              items: [
                for (final s in sites)
                  DropdownMenuItem(value: s, child: Text(s.name)),
              ],
              onChanged: (s) {
                if (s == null) return;
                uiPreferences.setString(_siteKey, s.id.toJson());
                setState(() => _siteId = s.id.toJson());
              },
            ),
          ),
          const SizedBox(height: 12),
          _SiteMaps(site: site),
        ],
      ),
    );
  }
}

class _SiteMaps extends StatelessWidget {
  const _SiteMaps({required this.site});

  final DigSite site;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final siteState = state.archaeology.digSite(site.id.localId);
    final index = siteState.effectiveUpgradeMapIndex ?? 0;
    final map = siteState.maps[index];
    final upgrade = state.registries.cartography.mapUpgradeFor(
      site.id.localId,
    )!;
    final upgrading = state.isActionActive(upgrade);
    final upgradeReason = upgrading ? null : state.cannotStartReason(upgrade);
    final cost = state.mapUpgradeInputs(site, map);
    final next = map.tier.next;
    final tierStart = map.tier.upgradeActions;
    final tierProgress = next == null
        ? 1.0
        : (map.upgradeActions - tierStart) / (next.upgradeActions - tierStart);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (i, m) in siteState.maps.indexed)
              ChoiceChip(
                label: Text('${m.tier.label} · ${m.charges} charges'),
                selected: i == index,
                onSelected: (_) => context.dispatch(
                  SelectDigSiteUpgradeMapAction(site: site, index: i),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          next == null ? '${map.tier.label} map' : 'Upgrade to ${next.label}',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 4),
        LinearProgressIndicator(value: tierProgress),
        if (next != null)
          Text(
            '${map.upgradeActions - tierStart} / '
            '${next.upgradeActions - tierStart} upgrade actions',
          ),
        const SizedBox(height: 8),
        Row(
          children: [
            FilledButton(
              onPressed: upgrading || upgradeReason == null
                  ? () => context.dispatch(ToggleActionAction(action: upgrade))
                  : null,
              child: Text(upgrading ? 'Stop' : 'Upgrade'),
            ),
            const SizedBox(width: 12),
            if (next != null)
              Expanded(
                child: CostRow.fromItemCurrencyCosts(
                  ItemCurrencyCosts(items: cost),
                  state,
                ),
              ),
          ],
        ),
        if (upgradeReason != null)
          Text(upgradeReason, style: TextStyle(color: Style.textColorMuted)),
        const SizedBox(height: 24),
        _Refinements(site: site, mapIndex: index, map: map),
      ],
    );
  }
}

/// A map's refinement slots: those filled, and the choices for the next.
class _Refinements extends StatelessWidget {
  const _Refinements({
    required this.site,
    required this.mapIndex,
    required this.map,
  });

  final DigSite site;
  final int mapIndex;
  final DigSiteMap map;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final registries = state.registries;
    final metadata = registries.modifierMetadata;
    String describe(ModifierData choice) =>
        switch (refinedArtefactSize(choice)) {
          // The game's own words, "-5 Tiny Artefact value", don't say that this
          // finds more of them.
          final size? => 'More ${size.jsonName} artefacts',
          null =>
            metadata
                .describeModifiers(
                  ModifierDataSet([choice]),
                  numberMultiplier: state.numberMultiplier,
                )
                .join(', '),
        };
    // What the next slot's [choice] changes the chance of a find to.
    String effect(int choice, ModifierData modifier) {
      final size = refinedArtefactSize(modifier);
      if (size == null) return '';
      String chance(DigSiteMap map) =>
          formatChance(state.artefactChanceOn(map, site, size));
      return ': ${chance(map)} → '
          '${chance(state.refinedDigSiteMap(map, choice))}';
    }

    final choices = registries.cartography.refinementChoices;
    final filled = map.refinements;
    final noSlot = state.noRefinementSlotReason(map);
    final reason = state.cannotRefineMapReason(site, mapIndex);
    final slot = filled.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Refinements ${filled.length} / ${map.tier.refinementSlots}',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        for (final (i, choice) in filled.indexed)
          Text('${i + 1}. ${describe(choices[i][choice])}'),
        const SizedBox(height: 8),
        if (noSlot == null) ...[
          CostRow.fromItemCurrencyCosts(
            state.nextRefinementCost(site, map),
            state,
          ),
          const SizedBox(height: 8),
          for (final (choice, modifier) in choices[slot].indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: OutlinedButton(
                onPressed: reason == null
                    ? () => context.dispatch(
                        RefineDigSiteMapAction(
                          site: site,
                          mapIndex: mapIndex,
                          choice: choice,
                        ),
                      )
                    : null,
                child: Text(describe(modifier) + effect(choice, modifier)),
              ),
            ),
        ] else if (slot < choices.length)
          Text(noSlot, style: TextStyle(color: Style.textColorMuted)),
      ],
    );
  }
}
