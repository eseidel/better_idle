import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/services/display_settings.dart';
import 'package:ui/src/services/ui_preferences.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/item_image.dart';
import 'package:ui/src/widgets/remembered_view.dart';
import 'package:ui/src/widgets/style.dart';

/// How many items a tap on a trade's buy button purchases.
enum TradeQuantity {
  one('1'),
  ten('10'),
  max('Max');

  const TradeQuantity(this.label);

  final String label;

  /// [UiPreferences] key the chosen quantity is remembered under.
  static const preferenceKey = 'townshipTradeQuantity';

  /// The number of items to buy given the [affordable] maximum.
  int quantityFor(int affordable) => switch (this) {
    one => affordable < 1 ? 0 : 1,
    ten => affordable < 10 ? affordable : 10,
    max => affordable,
  };
}

/// Whether the trade list hides trades the player cannot pay for yet.
enum TradeFilter {
  all('All'),
  affordable('Affordable');

  const TradeFilter(this.label);

  final String label;

  /// [UiPreferences] key the chosen filter is remembered under.
  static const preferenceKey = 'townshipTradeFilter';
}

/// The Trading Post: buy items with township resources.
///
/// The buy quantity and filter are remembered between visits, and each trade
/// is bought with a single tap.
class TownshipTradeView extends StatefulWidget {
  const TownshipTradeView({required this.state, super.key});

  final GlobalState state;

  @override
  State<TownshipTradeView> createState() => _TownshipTradeViewState();
}

class _TownshipTradeViewState extends State<TownshipTradeView> {
  TradeQuantity _quantity =
      uiPreferences.getEnum(
        TradeQuantity.preferenceKey,
        TradeQuantity.values,
      ) ??
      TradeQuantity.one;
  TradeFilter _filter =
      uiPreferences.getEnum(TradeFilter.preferenceKey, TradeFilter.values) ??
      TradeFilter.all;

  void _setQuantity(TradeQuantity quantity) {
    uiPreferences.setEnum(TradeQuantity.preferenceKey, quantity);
    setState(() => _quantity = quantity);
  }

  void _setFilter(TradeFilter filter) {
    uiPreferences.setEnum(TradeFilter.preferenceKey, filter);
    setState(() => _filter = filter);
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    if (!state.hasTownshipTradingPost) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Build a Trading Post to buy items with township resources.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    final registry = state.registries.township;
    final sections = <Widget>[];
    for (final resource in registry.resources) {
      final trades = registry
          .tradesForResource(resource.id)
          .where(state.isTownshipTradeUnlocked)
          .where(
            (trade) =>
                _filter == TradeFilter.all ||
                state.maxTownshipTradeQuantity(trade) > 0,
          )
          .toList();
      if (trades.isEmpty) continue;
      sections
        ..add(
          _ResourceHeader(
            resource: resource,
            amount: state.township.resourceAmount(resource.id),
          ),
        )
        ..addAll(
          trades.map(
            (trade) =>
                _TradeRow(state: state, trade: trade, quantity: _quantity),
          ),
        );
    }

    return RememberedScroll(
      preferenceKey: 'townshipTradeScroll',
      builder: (context, controller) => ListView(
        controller: controller,
        children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: Wrap(
              spacing: 16,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SegmentedButton<TradeQuantity>(
                  showSelectedIcon: false,
                  segments: [
                    for (final q in TradeQuantity.values)
                      ButtonSegment(value: q, label: Text(q.label)),
                  ],
                  selected: {_quantity},
                  onSelectionChanged: (s) => _setQuantity(s.first),
                ),
                SegmentedButton<TradeFilter>(
                  showSelectedIcon: false,
                  segments: [
                    for (final f in TradeFilter.values)
                      ButtonSegment(value: f, label: Text(f.label)),
                  ],
                  selected: {_filter},
                  onSelectionChanged: (s) => _setFilter(s.first),
                ),
              ],
            ),
          ),
          if (sections.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text('Nothing to buy yet.')),
            )
          else
            ...sections,
        ],
      ),
    );
  }
}

class _ResourceHeader extends StatelessWidget {
  const _ResourceHeader({required this.resource, required this.amount});

  final TownshipResource resource;
  final int amount;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Style.containerBackgroundLight,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Row(
        children: [
          if (resource.media != null)
            CachedImage(assetPath: resource.media, size: 20),
          const SizedBox(width: 8),
          Expanded(child: Text(resource.name)),
          Text(formatCount(amount)),
        ],
      ),
    );
  }
}

class _TradeRow extends StatelessWidget {
  const _TradeRow({
    required this.state,
    required this.trade,
    required this.quantity,
  });

  final GlobalState state;
  final TownshipTrade trade;
  final TradeQuantity quantity;

  @override
  Widget build(BuildContext context) {
    final item = state.registries.items.byId(trade.itemId);
    final cost = state.townshipTradeCost(trade);
    final count = quantity.quantityFor(state.maxTownshipTradeQuantity(trade));
    final owned = state.inventory.countOfItem(item);
    return ListTile(
      leading: ItemImage(item: item),
      title: Text(item.name),
      subtitle: Text('$cost each - you have ${formatCount(owned)}'),
      trailing: FilledButton(
        onPressed: count < 1
            ? null
            : () => context.dispatch(
                BuyTownshipTradeAction(tradeId: trade.id, quantity: count),
              ),
        child: Text(count < 1 ? 'Buy' : 'Buy $count'),
      ),
    );
  }
}
