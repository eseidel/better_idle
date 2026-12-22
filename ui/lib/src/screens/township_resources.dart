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

/// Icon marking what opens the Township resource manager.
const IconData townshipManageIcon = Icons.tune;

/// [UiPreferences] key for the resource the manager last showed.
const String managedResourcePreferenceKey = 'townshipManagedResource';

/// Opens the manager for one Township resource: its storage cap,
/// discarding and converting bank items into it. It stays live, so the
/// numbers follow each tap. With [resourceIds], it can switch between them.
Future<void> showTownshipResourceDialog(
  BuildContext context,
  MelvorId resourceId, {
  List<MelvorId> resourceIds = const [],
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => TownshipResourceDialog(
      resourceId: resourceId,
      resourceIds: resourceIds,
    ),
  );
}

/// Opens the manager on whichever of [resourceIds] it showed last, able to
/// switch between them all.
Future<void> showTownshipStorageManager(
  BuildContext context,
  List<MelvorId> resourceIds,
) {
  final last = uiPreferences.getString(managedResourcePreferenceKey);
  final initial = resourceIds.firstWhere(
    (id) => id.toJson() == last,
    orElse: () => resourceIds.first,
  );
  return showTownshipResourceDialog(context, initial, resourceIds: resourceIds);
}

/// Manages one Township resource: how much of storage it may fill and
/// throwing some away (Melvor's cap and yeet menus, in one place).
class TownshipResourceDialog extends StatefulWidget {
  const TownshipResourceDialog({
    required this.resourceId,
    this.resourceIds = const [],
    super.key,
  });

  /// The resource shown first.
  final MelvorId resourceId;

  /// Resources the dialog can switch between; none shows no switcher.
  final List<MelvorId> resourceIds;

  @override
  State<TownshipResourceDialog> createState() => _TownshipResourceDialogState();
}

class _TownshipResourceDialogState extends State<TownshipResourceDialog> {
  late MelvorId _resourceId = widget.resourceId;

  @override
  void initState() {
    super.initState();
    _remember(_resourceId);
  }

  void _remember(MelvorId id) =>
      uiPreferences.setString(managedResourcePreferenceKey, id.toJson());

  void _select(MelvorId id) {
    _remember(id);
    setState(() => _resourceId = id);
  }

  @override
  Widget build(BuildContext context) {
    final resourceId = _resourceId;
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
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (widget.resourceIds.length > 1) ...[
                  _ResourceSwitcher(
                    township: township,
                    resourceIds: widget.resourceIds,
                    selected: resourceId,
                    onSelected: _select,
                  ),
                  const SizedBox(height: 16),
                ],
                Text('Stored: ${preciseNumberString(amount)}'),
                const SizedBox(height: 16),
                _CapControl(
                  resourceId: resourceId,
                  cap: township.resourceCap(resourceId),
                  maxAmount: township.maxResourceAmount(resourceId, storage),
                ),
                const SizedBox(height: 16),
                _DiscardButtons(
                  resourceId: resourceId,
                  name: resource.name,
                  amount: amount,
                ),
                _ConvertSection(state: state, resourceId: resourceId),
              ],
            ),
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

/// Picks which resource the manager shows.
class _ResourceSwitcher extends StatelessWidget {
  const _ResourceSwitcher({
    required this.township,
    required this.resourceIds,
    required this.selected,
    required this.onSelected,
  });

  final TownshipState township;
  final List<MelvorId> resourceIds;
  final MelvorId selected;
  final ValueChanged<MelvorId> onSelected;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        for (final id in resourceIds)
          Builder(
            builder: (context) {
              final resource = township.registry.resourceById(id);
              return ChoiceChip(
                avatar: resource.media != null
                    ? CachedImage(assetPath: resource.media, size: 16)
                    : null,
                label: Text(resource.name),
                selected: id == selected,
                onSelected: (_) => onSelected(id),
              );
            },
          ),
      ],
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

/// One tap discards a fixed amount; discarding everything asks first.
class _DiscardButtons extends StatelessWidget {
  const _DiscardButtons({
    required this.resourceId,
    required this.name,
    required this.amount,
  });

  final MelvorId resourceId;
  final String name;
  final int amount;

  void _discard(BuildContext context, int count) => context.dispatch(
    DiscardTownshipResourceAction(resourceId: resourceId, amount: count),
  );

  Future<void> _discardAll(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Discard all $name?'),
        content: Text(
          'This throws away ${preciseNumberString(amount)} $name. '
          'It cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(foregroundColor: Style.errorColor),
            child: const Text('Discard all'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    _discard(context, amount);
  }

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
              onPressed: amount > 0 ? () => _discardAll(context) : null,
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
