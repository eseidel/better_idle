import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/style.dart';

/// Amounts the discard buttons throw away; the last button discards all.
const List<int> discardAmounts = [1000, 10000, 100000];

/// Opens the manager for one Township resource: its storage cap and
/// discarding. It stays live, so the numbers follow each tap.
Future<void> showTownshipResourceDialog(
  BuildContext context,
  MelvorId resourceId,
) {
  return showDialog<void>(
    context: context,
    builder: (_) => TownshipResourceDialog(resourceId: resourceId),
  );
}

/// Manages one Township resource: how much of storage it may fill and
/// throwing some away (Melvor's cap and yeet menus, in one place).
class TownshipResourceDialog extends StatelessWidget {
  const TownshipResourceDialog({required this.resourceId, super.key});

  final MelvorId resourceId;

  @override
  Widget build(BuildContext context) {
    return StoreConnector<GlobalState, GlobalState>(
      converter: (store) => store.state,
      builder: (context, state) {
        final township = state.township;
        final resource = township.registry.resourceById(resourceId);
        final amount = township.resourceAmount(resourceId);
        final storage = state.townshipStats.storage;
        return AlertDialog(
          title: Row(
            children: [
              if (resource.media != null)
                CachedImage(assetPath: resource.media, size: 24),
              const SizedBox(width: 8),
              Text(resource.name),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Stored: ${preciseNumberString(amount)}'),
              const SizedBox(height: 16),
              _CapControl(
                resourceId: resourceId,
                cap: township.resourceCap(resourceId),
                maxAmount: township.maxResourceAmount(resourceId, storage),
              ),
              const SizedBox(height: 16),
              _DiscardButtons(resourceId: resourceId, amount: amount),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }
}

/// A slider for the resource's cap, in 5% steps.
class _CapControl extends StatelessWidget {
  const _CapControl({
    required this.resourceId,
    required this.cap,
    required this.maxAmount,
  });

  final MelvorId resourceId;
  final int cap;
  final int maxAmount;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Storage cap: $cap% (${preciseNumberString(maxAmount)})',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const Text(
          'Production stops at the cap; a lower cap discards the excess at '
          'the next town update.',
          style: TextStyle(fontSize: 12, color: Style.textColorSecondary),
        ),
        Slider(
          value: cap.toDouble(),
          max: TownshipState.maxResourceCap.toDouble(),
          divisions: TownshipState.maxResourceCap ~/ 5,
          label: '$cap%',
          onChanged: (value) => context.dispatch(
            SetTownshipResourceCapAction(
              resourceId: resourceId,
              cap: value.round(),
            ),
          ),
        ),
      ],
    );
  }
}

/// One tap discards a fixed amount, or everything.
class _DiscardButtons extends StatelessWidget {
  const _DiscardButtons({required this.resourceId, required this.amount});

  final MelvorId resourceId;
  final int amount;

  void _discard(BuildContext context, int count) => context.dispatch(
    DiscardTownshipResourceAction(resourceId: resourceId, amount: count),
  );

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Discard', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final count in discardAmounts)
              OutlinedButton(
                onPressed: amount > 0 ? () => _discard(context, count) : null,
                child: Text(approximateCountString(count)),
              ),
            OutlinedButton(
              onPressed: amount > 0 ? () => _discard(context, amount) : null,
              style: OutlinedButton.styleFrom(
                foregroundColor: Style.errorColor,
              ),
              child: const Text('All'),
            ),
          ],
        ),
      ],
    );
  }
}
