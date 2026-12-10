import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/services/ui_preferences.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/item_image.dart';
import 'package:ui/src/widgets/remembered_view.dart';
import 'package:ui/src/widgets/style.dart';
import 'package:ui/src/widgets/summon_equip_dialog.dart';

/// Which synergies the browser lists.
enum SynergyFilter {
  all('All'),
  unlocked('Unlocked'),
  locked('Locked');

  const SynergyFilter(this.label);

  final String label;

  /// [UiPreferences] key the chosen filter is remembered under.
  static const preferenceKey = 'summoningSynergyFilter';
}

/// [UiPreferences] key of the familiar the browser is narrowed to.
const synergyFamiliarPreferenceKey = 'summoningSynergyFamiliar';

/// A synergy with the two familiars that form it.
@immutable
class _SynergyPair {
  const _SynergyPair(this.synergy, this.first, this.second);

  final SummoningSynergy synergy;
  final SummoningAction first;
  final SummoningAction second;

  bool involves(MelvorId familiarId) =>
      first.productId == familiarId || second.productId == familiarId;
}

/// Every summoning synergy, unlocked or not, with the marks each still needs
/// (Melvor's `SynergySearchMenuElement`: show all, show unlocked, filter by
/// familiar). Tap one to see what it does and equip it.
///
/// The filter, familiar and scroll position are remembered.
class SynergiesTab extends StatefulWidget {
  const SynergiesTab({super.key});

  @override
  State<SynergiesTab> createState() => _SynergiesTabState();
}

class _SynergiesTabState extends State<SynergiesTab> {
  SynergyFilter _filter =
      uiPreferences.getEnum(
        SynergyFilter.preferenceKey,
        SynergyFilter.values,
      ) ??
      SynergyFilter.all;
  String? _familiar = uiPreferences.getString(synergyFamiliarPreferenceKey);

  void _setFilter(SynergyFilter filter) {
    uiPreferences.setEnum(SynergyFilter.preferenceKey, filter);
    setState(() => _filter = filter);
  }

  void _setFamiliar(String? familiar) {
    // An empty string remembers "any familiar".
    uiPreferences.setString(synergyFamiliarPreferenceKey, familiar ?? '');
    setState(() => _familiar = familiar);
  }

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final summoning = state.registries.summoning;
    final pairs = [
      for (final synergy in state.registries.summoningSynergies.all)
        if (synergy.summonIds.length == 2)
          if (summoning.byId(synergy.summonIds[0]) case final first?)
            if (summoning.byId(synergy.summonIds[1]) case final second?)
              _SynergyPair(synergy, first, second),
    ];
    final familiars = {
      for (final pair in pairs) ...[pair.first, pair.second],
    }.toList()..sort((a, b) => a.name.compareTo(b.name));
    final familiar = familiars
        .where((f) => f.productId.toJson() == _familiar)
        .firstOrNull;

    final shown = [
      for (final pair in pairs)
        if (familiar == null || pair.involves(familiar.productId))
          if (switch (_filter) {
            SynergyFilter.all => true,
            SynergyFilter.unlocked => state.isSynergyUnlocked(
              pair.first,
              pair.second,
            ),
            SynergyFilter.locked => !state.isSynergyUnlocked(
              pair.first,
              pair.second,
            ),
          })
            pair,
    ];

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
          child: Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final filter in SynergyFilter.values)
                ChoiceChip(
                  label: Text(filter.label),
                  selected: filter == _filter,
                  onSelected: (_) => _setFilter(filter),
                ),
              DropdownButton<String?>(
                value: familiar?.productId.toJson(),
                hint: const Text('Any familiar'),
                onChanged: _setFamiliar,
                items: [
                  const DropdownMenuItem(child: Text('Any familiar')),
                  for (final f in familiars)
                    DropdownMenuItem(
                      value: f.productId.toJson(),
                      child: Text(f.name),
                    ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: shown.isEmpty
              ? const Center(
                  child: Text(
                    'No synergies match.',
                    style: TextStyle(color: Style.textColorSecondary),
                  ),
                )
              : RememberedScroll(
                  preferenceKey: 'summoningSynergiesScroll',
                  builder: (context, controller) => ListView.builder(
                    controller: controller,
                    itemCount: shown.length,
                    itemBuilder: (context, index) =>
                        _SynergyRow(pair: shown[index]),
                  ),
                ),
        ),
      ],
    );
  }
}

String _plural(int count, String word) => count == 1 ? word : '${word}s';

String _count(int count, String word) => '$count ${_plural(count, word)}';

/// What still stands between the player and [pair]: one line per familiar
/// that needs more marks.
List<String> _marksNeeded(GlobalState state, _SynergyPair pair) => [
  for (final (familiar, partner) in [
    (pair.first, pair.second),
    (pair.second, pair.first),
  ])
    if (state.synergyMarksNeeded(familiar, partner) case final needed
        when needed > 0)
      '${familiar.name}: $needed more ${_plural(needed, 'mark')}',
];

class _SynergyRow extends StatelessWidget {
  const _SynergyRow({required this.pair});

  final _SynergyPair pair;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final items = state.registries.items;
    final unlocked = state.isSynergyUnlocked(pair.first, pair.second);
    final needed = _marksNeeded(state, pair);
    return ListTile(
      leading: SizedBox(
        width: 56,
        child: Row(
          children: [
            ItemImage(item: items.byId(pair.first.productId), size: 28),
            ItemImage(item: items.byId(pair.second.productId), size: 28),
          ],
        ),
      ),
      title: Text('${pair.first.name} + ${pair.second.name}'),
      subtitle: unlocked
          ? const Text('Unlocked', style: TextStyle(color: Style.successColor))
          : Text(
              needed.join(', '),
              style: TextStyle(color: Style.unmetRequirementColor),
            ),
      onTap: () => showDialog<void>(
        context: context,
        builder: (_) => _SynergyDetails(pair: pair),
      ),
    );
  }
}

class _SynergyDetails extends StatelessWidget {
  const _SynergyDetails({required this.pair});

  final _SynergyPair pair;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final registries = state.registries;
    final metadata = registries.modifierMetadata;
    final synergy = pair.synergy;
    final unlocked = state.isSynergyUnlocked(pair.first, pair.second);
    final tablet1 = registries.items.byId(pair.first.productId);
    final tablet2 = registries.items.byId(pair.second.productId);
    final active =
        state.getActiveSynergy()?.matches(
          pair.first.summonId,
          pair.second.summonId,
        ) ??
        false;
    final canEquip =
        unlocked &&
        !active &&
        hasTablet(state, tablet1) &&
        hasTablet(state, tablet2);

    final effects = [
      ...metadata.describeModifiers(
        synergy.modifiers,
        numberMultiplier: state.numberMultiplier,
      ),
      for (final line in metadata.describeModifiers(
        synergy.enemyModifiers,
        numberMultiplier: state.numberMultiplier,
      ))
        'Enemy: $line',
      if (synergy.conditionalModifiers.isNotEmpty)
        _count(synergy.conditionalModifiers.length, 'conditional effect'),
      if (synergy.combatEffects.isNotEmpty)
        _count(synergy.combatEffects.length, 'combat effect'),
    ];
    final triggers = {
      for (final c in synergy.consumesOn)
        if (c.type case final type?) type.label,
    };

    return AlertDialog(
      title: Text('${pair.first.name} + ${pair.second.name}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final effect in effects)
              Text(effect, style: const TextStyle(color: Style.successColor)),
            if (triggers.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Uses charges on: ${triggers.join(', ')}',
                style: const TextStyle(
                  fontSize: 12,
                  color: Style.textColorSecondary,
                ),
              ),
            ],
            const SizedBox(height: 8),
            if (unlocked)
              Text(active ? 'Equipped' : 'Unlocked')
            else
              for (final line in _marksNeeded(state, pair))
                Text(
                  line,
                  style: TextStyle(color: Style.unmetRequirementColor),
                ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
        if (canEquip)
          ElevatedButton(
            onPressed: () {
              equipSynergyPair(context, tablet1, tablet2);
              Navigator.of(context).pop();
            },
            child: const Text('Equip'),
          ),
      ],
    );
  }
}
