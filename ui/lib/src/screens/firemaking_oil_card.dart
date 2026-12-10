import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart' hide Action;
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/duration_badge_cell.dart';
import 'package:ui/src/widgets/item_image.dart';
import 'package:ui/src/widgets/style.dart';
import 'package:ui/src/widgets/tweened_progress_indicator.dart';

/// The Firemaking oils (Into the Abyss): the chosen oil, its effect and the
/// coating's countdown, with one-tap oiling. Tapping the oil opens a picker;
/// picking one oils the logs straight away when the bank holds enough.
class FiremakingOilCard extends StatelessWidget {
  const FiremakingOilCard({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final oilState = state.firemakingOil;
    final oil = state.selectedFiremakingOil;
    final isOiling = oilState.isOiling;
    final isBurning = state.currentActionId?.skillId == Skill.firemaking.id;
    const cost = FiremakingOilState.oilCost;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isOiling
            ? Style.activeColorLight
            : Style.containerBackgroundLight,
        border: Border.all(
          color: isOiling ? Style.activeColor : Style.iconColorDefault,
          width: isOiling ? 2 : 1,
        ),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => _pickOil(context),
            borderRadius: BorderRadius.circular(8),
            child: Row(
              children: [
                if (oil != null)
                  ItemImage(item: oil, size: Style.featuredImageSize)
                else
                  const Icon(Icons.water_drop_outlined, size: 48),
                const SizedBox(width: 16),
                Expanded(
                  child: _OilSummary(oil: oil, isOiling: isOiling),
                ),
                const Icon(Icons.expand_more),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ElevatedButton(
                onPressed: isOiling
                    ? () => context.dispatch(StopOilingLogsAction())
                    : oil == null
                    ? () => _pickOil(context)
                    : state.canOilLogs
                    ? () => context.dispatch(OilLogsAction())
                    : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: isOiling ? Style.activeColor : null,
                ),
                child: Text(
                  isOiling
                      ? 'Stop Oiling'
                      : oil == null
                      ? 'Choose Oil'
                      : 'Oil Logs ($cost)',
                ),
              ),
              if (oil != null) ...[
                const SizedBox(width: 16),
                DurationBadgeCell(
                  seconds: isOiling
                      ? durationFromTicks(oilState.ticksRemaining).inSeconds
                      : oil.oilInterval!.inSeconds,
                ),
              ],
            ],
          ),
          // The coating burns down only while logs burn.
          if (isOiling) ...[
            const SizedBox(height: 12),
            TweenedProgressIndicator(
              progress: ProgressAt(
                lastUpdateTime: state.updatedAt,
                progressTicks: oilState.totalTicks - oilState.ticksRemaining,
                totalTicks: oilState.totalTicks,
                isAdvancing: isBurning,
              ),
              animate: isBurning,
              countdown: true,
              backgroundColor: Style.containerBackgroundLight,
              color: Style.activeColor,
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _pickOil(BuildContext context) async {
    final picked = await showModalBottomSheet<Item>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _OilPickerSheet(),
    );
    if (picked == null || !context.mounted) return;
    await context.dispatch(SelectFiremakingOilAction(picked));
  }
}

class _OilSummary extends StatelessWidget {
  const _OilSummary({required this.oil, required this.isOiling});

  final Item? oil;
  final bool isOiling;

  @override
  Widget build(BuildContext context) {
    final oil = this.oil;
    final state = context.state;
    if (oil == null) {
      return const Text(
        'Oil: none chosen',
        style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Oil: ${oil.name}',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 4),
        Text(
          '${preciseNumberString(state.inventory.countOfItem(oil))} in Bank',
          style: const TextStyle(color: Style.textColorSecondary),
        ),
        const SizedBox(height: 4),
        for (final line in state.registries.modifierMetadata.describeModifiers(
          oil.modifiers,
          numberMultiplier: state.numberMultiplier,
        ))
          Text(
            line,
            style: TextStyle(
              color: isOiling ? Style.successColor : null,
              fontWeight: isOiling ? FontWeight.bold : null,
            ),
          ),
      ],
    );
  }
}

/// Lists every oil with its effect and bank count; pops the one tapped.
class _OilPickerSheet extends StatelessWidget {
  const _OilPickerSheet();

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final metadata = state.registries.modifierMetadata;
    final oils = state.registries.items.all.where((i) => i.isFiremakingOil);
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          const ListTile(
            title: Text(
              'Choose Oil',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            subtitle: Text(
              'Oiling costs ${FiremakingOilState.oilCost} oil and renews '
              'itself while logs burn.',
            ),
          ),
          for (final oil in oils)
            ListTile(
              leading: ItemImage(item: oil, size: 32),
              title: Text(oil.name),
              subtitle: Text(
                metadata
                    .describeModifiers(
                      oil.modifiers,
                      numberMultiplier: state.numberMultiplier,
                    )
                    .join(', '),
              ),
              trailing: Text(
                preciseNumberString(state.inventory.countOfItem(oil)),
              ),
              selected: oil == state.selectedFiremakingOil,
              onTap: () => Navigator.of(context).pop(oil),
            ),
        ],
      ),
    );
  }
}
