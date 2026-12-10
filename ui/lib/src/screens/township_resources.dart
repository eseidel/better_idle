import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/services/display_settings.dart';
import 'package:ui/src/services/ui_preferences.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/item_image.dart';
import 'package:ui/src/widgets/style.dart';

/// Amounts the discard buttons throw away; the last button discards all.
const List<int> discardAmounts = [1000, 10000, 100000];

/// How many items one tap converts into a Township resource (Melvor's
/// number and all-but-one modes).
enum ConvertQuantity {
  ten('10'),
  hundred('100'),
  thousand('1K'),
  allButOne('All but 1');

  const ConvertQuantity(this.label);

  final String label;

  /// [UiPreferences] key the chosen quantity is remembered under.
  static const preferenceKey = 'townshipConvertQuantity';

  /// Items to convert from [held] in the bank.
  int countFor(int held) => switch (this) {
    ten => 10,
    hundred => 100,
    thousand => 1000,
    allButOne => held - 1,
  };
}

/// Opens the manager for one Township resource: its storage cap,
/// discarding and converting bank items into it. It stays live, so the
/// numbers follow each tap.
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
        final storage = state.townshipStats.capacity(resource.storage);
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
              _ConvertSection(state: state, resourceId: resourceId),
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
                child: Text(formatCount(count)),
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

/// Bank items that convert into the resource, each one tap with a
/// remembered quantity. Shown only for items the player holds.
class _ConvertSection extends StatefulWidget {
  const _ConvertSection({required this.state, required this.resourceId});

  final GlobalState state;
  final MelvorId resourceId;

  @override
  State<_ConvertSection> createState() => _ConvertSectionState();
}

class _ConvertSectionState extends State<_ConvertSection> {
  ConvertQuantity _quantity =
      uiPreferences.getEnum(
        ConvertQuantity.preferenceKey,
        ConvertQuantity.values,
      ) ??
      ConvertQuantity.hundred;

  void _setQuantity(ConvertQuantity quantity) {
    uiPreferences.setEnum(ConvertQuantity.preferenceKey, quantity);
    setState(() => _quantity = quantity);
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final items = state.registries.items;
    final conversions = state.registries.township
        .conversionsForResource(widget.resourceId)
        .where(state.isTownshipConversionUnlocked)
        .where((c) => state.inventory.countOfItem(items.byId(c.itemId)) > 0)
        .toList();
    if (conversions.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 16),
        Text(
          'Convert from bank',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        Wrap(
          spacing: 4,
          children: [
            for (final quantity in ConvertQuantity.values)
              ChoiceChip(
                label: Text(quantity.label),
                selected: quantity == _quantity,
                onSelected: (_) => _setQuantity(quantity),
              ),
          ],
        ),
        for (final conversion in conversions)
          _ConvertRow(
            state: state,
            conversion: conversion,
            quantity: _quantity,
          ),
      ],
    );
  }
}

class _ConvertRow extends StatelessWidget {
  const _ConvertRow({
    required this.state,
    required this.conversion,
    required this.quantity,
  });

  final GlobalState state;
  final TownshipConversion conversion;
  final ConvertQuantity quantity;

  @override
  Widget build(BuildContext context) {
    final item = state.registries.items.byId(conversion.itemId);
    final held = state.inventory.countOfItem(item);
    final rate = state.townshipConversionRate(conversion);
    final count = quantity
        .countFor(held)
        .clamp(0, state.maxTownshipConversionQuantity(conversion));
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: ItemImage(item: item),
      title: Text(item.name),
      subtitle: Text(
        '${formatCount(held)} held, $rate each',
        style: const TextStyle(fontSize: 12),
      ),
      trailing: OutlinedButton(
        onPressed: count > 0
            ? () => context.dispatch(
                ConvertToTownshipAction(
                  itemId: conversion.itemId,
                  resourceId: conversion.resourceId,
                  quantity: count,
                ),
              )
            : null,
        child: Text('+${formatCount(count * rate)}'),
      ),
    );
  }
}
