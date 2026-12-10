import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/style.dart';

/// The color that marks a game mode in the UI: red for permadeath, blue for
/// modes with locked skills, none for Standard.
Color? gameModeColor(GameMode mode) {
  if (mode.isPermadeath) return Style.errorColor;
  if (mode.hasSkillLocks) return Style.selectedColor;
  return null;
}

/// A small chip naming a non-Standard game mode. Shows nothing for modes
/// without a color (Standard), so it can be dropped in anywhere.
class GameModeBadge extends StatelessWidget {
  const GameModeBadge({required this.mode, super.key});

  final GameMode mode;

  @override
  Widget build(BuildContext context) {
    final color = gameModeColor(mode);
    if (color == null) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.2),
        border: Border.all(color: color),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (mode.isPermadeath) ...[
            Icon(Icons.dangerous, size: 14, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            _shortName(mode),
            style: Theme.of(
              context,
            ).textTheme.labelSmall?.copyWith(color: color),
          ),
        ],
      ),
    );
  }
}

/// "Hardcore Mode" reads as "Hardcore" on a chip.
String _shortName(GameMode mode) => mode.name.replaceAll(' Mode', '');

/// A one-line warning shown where a permadeath character can die. Shows
/// nothing in other modes.
class PermadeathBanner extends StatelessWidget {
  const PermadeathBanner({required this.mode, super.key});

  final GameMode mode;

  @override
  Widget build(BuildContext context) {
    if (!mode.isPermadeath) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      color: Style.errorColorLight,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: const Row(
        children: [
          Icon(Icons.dangerous, size: 16, color: Style.errorColor),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'Permadeath: if you die, this character is gone for good.',
              style: TextStyle(color: Style.errorColor),
            ),
          ),
        ],
      ),
    );
  }
}

/// What the player picked for a new save.
@immutable
class NewGameChoice {
  const NewGameChoice(this.mode, {this.expansions = const {}});

  final GameMode mode;

  /// The expansions the save plays from the start.
  final Set<Expansion> expansions;
}

/// Asks which game mode and expansions a new save should play, starting
/// from [expansions] (the player's last choice). Returns null if dismissed.
Future<NewGameChoice?> showNewGameSheet(
  BuildContext context,
  GameModeRegistry modes, {
  Set<Expansion> expansions = const {},
}) {
  return showModalBottomSheet<NewGameChoice>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) =>
        NewGameSheet(modes: modes.selectable, expansions: expansions),
  );
}

/// What [expansion] adds, in a sentence or two for the player.
String expansionSummary(Expansion expansion) => switch (expansion) {
  Expansion.throneOfTheHerald =>
    'Skill levels go up to 120, with new trees, ores, fish, recipes and '
        'superior skillcapes past level 99, and new dungeons, slayer areas '
        'and gear.',
  Expansion.atlasOfDiscovery =>
    'Adds Cartography and Archaeology: map the world, dig up artefacts and '
        'fill the museum.',
  Expansion.intoTheAbyss =>
    'Adds Harvesting and Corruption, abyssal levels for every skill, and '
        'the Abyss beyond the Throne of the Herald.',
};

/// Lets the player pick a mode for a new save, and which expansions it
/// plays: one tap to pick, one to start. Standard is picked to begin with,
/// and the expansions start as the player last chose them.
class NewGameSheet extends StatefulWidget {
  const NewGameSheet({
    required this.modes,
    this.expansions = const {},
    super.key,
  });

  final List<GameMode> modes;

  /// Expansions switched on to begin with.
  final Set<Expansion> expansions;

  @override
  State<NewGameSheet> createState() => _NewGameSheetState();
}

class _NewGameSheetState extends State<NewGameSheet> {
  late GameMode _selected = widget.modes.first;
  late final Set<Expansion> _expansions = {
    for (final expansion in widget.expansions)
      if (Expansion.playable.contains(expansion)) expansion,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text('New Game', style: theme.textTheme.titleLarge),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.all(16),
                children: [
                  for (final mode in widget.modes)
                    _GameModeCard(
                      mode: mode,
                      selected: mode == _selected,
                      onTap: () => setState(() => _selected = mode),
                    ),
                  if (Expansion.playable.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 4, bottom: 4),
                      child: Text(
                        'Expansions',
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    for (final expansion in Expansion.playable)
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(expansion.displayName),
                        subtitle: Text(expansionSummary(expansion)),
                        value: _expansions.contains(expansion),
                        onChanged: (on) => setState(
                          () => on
                              ? _expansions.add(expansion)
                              : _expansions.remove(expansion),
                        ),
                      ),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: FilledButton(
                style: _selected.isPermadeath
                    ? FilledButton.styleFrom(backgroundColor: Style.errorColor)
                    : null,
                onPressed: () => Navigator.of(
                  context,
                ).pop(NewGameChoice(_selected, expansions: {..._expansions})),
                child: Text('Start ${_shortName(_selected)}'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GameModeCard extends StatelessWidget {
  const _GameModeCard({
    required this.mode,
    required this.selected,
    required this.onTap,
  });

  final GameMode mode;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = gameModeColor(mode) ?? theme.colorScheme.primary;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: selected ? BorderSide(color: color, width: 2) : BorderSide.none,
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      mode.name,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: gameModeColor(mode),
                      ),
                    ),
                  ),
                  if (selected) Icon(Icons.check_circle, color: color),
                ],
              ),
              if (mode.description.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(mode.description, style: theme.textTheme.bodyMedium),
              ],
              if (mode.isPermadeath) ...[
                const SizedBox(height: 8),
                PermadeathBanner(mode: mode),
              ],
              const SizedBox(height: 8),
              for (final rule in mode.rules)
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Text(
                    '• $rule',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: Style.textColorSecondary,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
