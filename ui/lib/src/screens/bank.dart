import 'package:collection/collection.dart';
import 'package:flutter/services.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/services/display_settings.dart';
import 'package:ui/src/services/toast_service.dart';
import 'package:ui/src/services/ui_preferences.dart';
import 'package:ui/src/widgets/bank_filter.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/count_badge_cell.dart';
import 'package:ui/src/widgets/currency_display.dart';
import 'package:ui/src/widgets/equipment_stats_dialog.dart';
import 'package:ui/src/widgets/game_app_bar.dart';
import 'package:ui/src/widgets/game_scaffold.dart';
import 'package:ui/src/widgets/item_image.dart';
import 'package:ui/src/widgets/item_sources_section.dart';
import 'package:ui/src/widgets/navigation_drawer.dart';
import 'package:ui/src/widgets/onboarding.dart';
import 'package:ui/src/widgets/open_result_dialog.dart';
import 'package:ui/src/widgets/openable_contents_dialog.dart';
import 'package:ui/src/widgets/readable_dialog.dart';
import 'package:ui/src/widgets/remembered_view.dart';
import 'package:ui/src/widgets/requirements.dart';
import 'package:ui/src/widgets/style.dart';

class BankPage extends StatefulWidget {
  const BankPage({super.key});

  @override
  State<BankPage> createState() => _BankPageState();
}

/// Selling a stack worth at least this much GP asks to confirm; cheaper
/// sales happen at once with an Undo. 100k is well above what a stack of
/// gathering or processing output sells for, and around a single piece of
/// high-tier gear or a big pile of gems.
const confirmSaleAtGp = 100000;

/// Shows [values], one amount per currency, side by side.
class _SaleValueDisplay extends StatelessWidget {
  const _SaleValueDisplay(this.values);

  final List<CurrencyStack> values;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      children: [for (final v in values) CurrencyDisplay.fromStack(v)],
    );
  }
}

/// What can be done to the bank's selected items: the item details' place
/// while several items are selected.
class _SelectionActions extends StatelessWidget {
  const _SelectionActions({
    required this.saleValue,
    required this.allLocked,
    required this.onSell,
    required this.onMove,
    required this.onToggleLock,
  });

  /// What selling the unlocked selected items earns.
  final List<CurrencyStack> saleValue;
  final bool allLocked;
  final VoidCallback onSell;
  final VoidCallback onMove;
  final VoidCallback onToggleLock;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        FilledButton.icon(
          onPressed: saleValue.isEmpty ? null : onSell,
          icon: const Icon(Icons.sell),
          label: const Text('Sell'),
        ),
        _SaleValueDisplay(saleValue),
        OutlinedButton.icon(
          onPressed: onMove,
          icon: const Icon(Icons.drive_file_move_outline),
          label: const Text('Move to tab'),
        ),
        OutlinedButton.icon(
          onPressed: onToggleLock,
          icon: Icon(allLocked ? Icons.lock_open : Icons.lock_outline),
          label: Text(allLocked ? 'Unlock' : 'Lock'),
        ),
      ],
    );
  }
}

class _BankPageState extends State<BankPage> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  ItemStack? _selectedStack;

  /// Whether a long-press drags an item to a new place instead of
  /// selecting it.
  bool _isRearranging = false;

  // Multi-select state
  bool _isSelectionMode = false;
  final Set<Item> _selectedItems = {};

  /// Where the search text is remembered, so a search survives leaving the
  /// bank and restarting the app until the player closes it.
  static const searchPreferenceKey = 'bankSearch';

  // Search state, restored from [searchPreferenceKey].
  late String _searchQuery = uiPreferences.getString(searchPreferenceKey) ?? '';
  late bool _isSearchMode = _searchQuery.isNotEmpty;
  late final TextEditingController _searchController = TextEditingController(
    text: _searchQuery,
  );
  final FocusNode _searchFocusNode = FocusNode();

  // The kind of item shown, remembered across visits.
  late BankFilter _filter =
      uiPreferences.getEnum(BankFilter.preferenceKey, BankFilter.values) ??
      BankFilter.all;

  void _setFilter(BankFilter filter) {
    setState(() => _filter = filter);
    uiPreferences.setEnum(BankFilter.preferenceKey, filter);
  }

  // The game or expansion shown, remembered across visits; null is all.
  late BankSource? _source = uiPreferences.getEnum(
    BankSource.preferenceKey,
    BankSource.values,
  );

  void _setSource(BankSource? source) {
    setState(() => _source = source);
    uiPreferences.setString(BankSource.preferenceKey, source?.name ?? '');
  }

  // The equipment stat shown, remembered across visits; null is any.
  late BankStat? _stat = uiPreferences.getEnum(
    BankStat.preferenceKey,
    BankStat.values,
  );

  void _setStat(BankStat? stat) {
    setState(() => _stat = stat);
    uiPreferences.setString(BankStat.preferenceKey, stat?.name ?? '');
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  bool get _isWide => MediaQuery.sizeOf(context).width >= sidebarBreakpoint;

  void _enterSearchMode() {
    setState(() {
      _isSearchMode = true;
    });
    _searchFocusNode.requestFocus();
  }

  void _exitSearchMode() {
    _searchController.clear();
    setState(() => _isSearchMode = false);
    _setSearchQuery('');
  }

  void _setSearchQuery(String query) {
    setState(() => _searchQuery = query);
    uiPreferences.setString(searchPreferenceKey, query);
  }

  List<ItemStack> _filterStacks(List<ItemStack> stacks) {
    if (_searchQuery.isEmpty) return stacks;
    final query = _searchQuery.toLowerCase();
    return stacks
        .where((stack) => stack.item.name.toLowerCase().contains(query))
        .toList();
  }

  void _onItemTap(ItemStack stack) {
    // Shift-click starts multi-select on desktop, as long press does on touch.
    if (!_isSelectionMode && HardwareKeyboard.instance.isShiftPressed) {
      _onItemLongPress(stack);
    } else if (_isSelectionMode) {
      // Toggle selection
      setState(() {
        if (_selectedItems.contains(stack.item)) {
          _selectedItems.remove(stack.item);
          // Exit selection mode if no items selected
          if (_selectedItems.isEmpty) {
            _isSelectionMode = false;
          }
        } else {
          _selectedItems.add(stack.item);
        }
      });
    } else if (_isWide) {
      // Widescreen: select inline
      setState(() {
        _selectedStack = stack;
      });
    } else {
      // Narrow: open drawer
      setState(() {
        _selectedStack = stack;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _scaffoldKey.currentState?.openEndDrawer();
      });
    }
  }

  void _onItemLongPress(ItemStack stack) {
    if (!_isSelectionMode) {
      setState(() {
        _isSelectionMode = true;
        _selectedItems.add(stack.item);
      });
    }
  }

  void _exitSelectionMode() {
    setState(() {
      _isSelectionMode = false;
      _selectedItems.clear();
    });
  }

  /// The selected items' current stacks, leaving out locked items.
  List<ItemStack> _sellableSelectedStacks(GlobalState state) {
    final selectedStacks = <ItemStack>[];
    for (final item in _selectedItems) {
      final stack = state.inventory.items.firstWhereOrNull(
        (s) => s.item == item,
      );
      if (stack != null && !state.bankTabs.isLocked(item.id)) {
        selectedStacks.add(stack);
      }
    }
    return selectedStacks;
  }

  Future<void> _showSellConfirmation() async {
    final selectedStacks = _sellableSelectedStacks(context.state);

    if (selectedStacks.isEmpty) {
      _exitSelectionMode();
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) =>
          _SellConfirmationDialog(stacks: selectedStacks),
    );

    if (!mounted) return;
    if (confirmed ?? false) {
      // Perform the sale
      context.dispatch(SellMultipleItemsAction(stacks: selectedStacks));
      _exitSelectionMode();
    }
  }

  bool get _allSelectedLocked =>
      _selectedItems.isNotEmpty &&
      _selectedItems.every((i) => context.state.bankTabs.isLocked(i.id));

  void _toggleSelectedLock() {
    context.dispatch(
      SetItemsLockedAction(
        items: _selectedItems.toList(),
        locked: !_allSelectedLocked,
      ),
    );
    _exitSelectionMode();
  }

  Future<void> _moveSelectedToTab() async {
    final tab = await showModalBottomSheet<int>(
      context: context,
      builder: (_) => _TabPickerSheet(tabs: context.state.bankTabs),
    );
    if (tab == null || !mounted) return;
    context.dispatch(
      MoveItemsToBankTabAction(items: _selectedItems.toList(), tab: tab),
    );
    _exitSelectionMode();
  }

  void _clearSelection() {
    setState(() {
      _selectedStack = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final sellValue = context.state.saleValueOf(context.state.inventory.items);
    final state = context.state;
    final inventoryUsed = state.inventoryUsed;
    final inventoryCapacity = state.inventoryCapacity;
    final isWide = _isWide;

    final tabs = state.bankTabs;
    final selectedTab = tabs.selectedTab;
    // Search looks across every tab; otherwise show just the selected tab.
    final shownStacks = _searchQuery.isEmpty
        ? state.stacksInTab(selectedTab)
        : _filterStacks(state.inventory.items);
    final source = _source;
    final stat = _stat;
    final filteredStacks =
        _filter == BankFilter.all && source == null && stat == null
        ? shownStacks
        : [
            for (final stack in shownStacks)
              if (_filter.matches(stack.item) &&
                  (source?.matches(stack.item) ?? true) &&
                  (stat?.matches(stack.item) ?? true))
                stack,
          ];

    final gridColumn = Column(
      children: [
        if (!_isSelectionMode) const GettingStartedCard(),
        if (!_isSelectionMode)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Column(
              children: [
                Row(
                  children: [
                    Text(
                      'Space: $inventoryUsed/$inventoryCapacity',
                      style: inventoryUsed >= inventoryCapacity
                          ? const TextStyle(color: Style.errorColor)
                          : null,
                    ),
                    const SizedBox(width: 16),
                    _SaleValueDisplay(sellValue),
                    const Spacer(),
                    if (state.canUpgradeAllPotions)
                      IconButton(
                        icon: const Icon(Icons.science),
                        tooltip: 'Upgrade all potions',
                        onPressed: () {
                          context.dispatch(
                            UpgradeAllPotionsAction(
                              onResult: (result) {
                                final message = result.hasUpgrades
                                    ? 'Upgraded ${result.totalUpgradesMade}'
                                          ' potions'
                                    : 'No potions to upgrade';
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(message)),
                                );
                              },
                            ),
                          );
                        },
                      ),
                    _TabActionsMenu(
                      onRearrange: () => setState(() => _isRearranging = true),
                    ),
                    IconButton(
                      icon: Icon(
                        _isSearchMode ? Icons.search_off : Icons.search,
                      ),
                      tooltip: _isSearchMode ? 'Close search' : 'Search',
                      onPressed: _isSearchMode
                          ? _exitSearchMode
                          : _enterSearchMode,
                    ),
                    const _SortMenu(),
                  ],
                ),
                if (_isSearchMode)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: TextField(
                      controller: _searchController,
                      focusNode: _searchFocusNode,
                      decoration: InputDecoration(
                        hintText: 'Search items...',
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon: _searchQuery.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear),
                                onPressed: () {
                                  _searchController.clear();
                                  _setSearchQuery('');
                                  _searchFocusNode.requestFocus();
                                },
                              )
                            : null,
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: _setSearchQuery,
                    ),
                  ),
              ],
            ),
          ),
        if (_isRearranging)
          _RearrangeBanner(
            onDone: () => setState(() => _isRearranging = false),
          ),
        if (!_isSelectionMode && _searchQuery.isEmpty) const _BankTabBar(),
        if (!_isSelectionMode)
          BankFilterChips(
            stacks: shownStacks,
            selected: _filter,
            onSelected: _setFilter,
            source: _source,
            onSourceSelected: _setSource,
            stat: _stat,
            onStatSelected: _setStat,
          ),
        Expanded(
          // Each bank tab keeps its own place; search results start at the top.
          child: RememberedScroll(
            preferenceKey: _searchQuery.isEmpty
                ? 'bankScroll.${tabs.selectedTab}'
                : 'bankSearchScroll',
            builder: (context, controller) => ItemGrid(
              controller: controller,
              stacks: filteredStacks,
              lockedItems: tabs.lockedItems,
              onItemTap: _onItemTap,
              onItemLongPress: _onItemLongPress,
              onReorder: _isRearranging
                  ? (item, onto) => context.dispatch(
                      MoveBankItemAction(item: item, onto: onto),
                    )
                  : null,
              selectedItems: _isSelectionMode ? _selectedItems : null,
            ),
          ),
        ),
      ],
    );

    final selectionActions = _SelectionActions(
      saleValue: _isSelectionMode
          ? state.saleValueOf(_sellableSelectedStacks(state))
          : const [],
      allLocked: _allSelectedLocked,
      onSell: _showSellConfirmation,
      onMove: _moveSelectedToTab,
      onToggleLock: _toggleSelectedLock,
    );

    // Handle back button in selection mode
    return PopScope(
      canPop: !_isSelectionMode,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _isSelectionMode) {
          _exitSelectionMode();
        }
      },
      child: Scaffold(
        key: _scaffoldKey,
        appBar: _isSelectionMode
            ? AppBar(
                leading: IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: _exitSelectionMode,
                ),
                title: Text('${_selectedItems.length} selected'),
              )
            : GameAppBar(title: const Text('Bank')),
        drawer: !isWide && !_isSelectionMode
            ? const AppNavigationDrawer()
            : null,
        bottomNavigationBar: !isWide && _isSelectionMode
            ? SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: selectionActions,
                ),
              )
            : null,
        endDrawer: !isWide && !_isSelectionMode && _selectedStack != null
            ? ItemDetailsDrawer(stack: _selectedStack!)
            : null,
        body: isWide
            ? Row(
                children: [
                  Expanded(child: gridColumn),
                  const VerticalDivider(width: 1),
                  SizedBox(
                    width: sidebarWidth,
                    child: _isSelectionMode
                        ? Padding(
                            padding: const EdgeInsets.all(16),
                            child: selectionActions,
                          )
                        : _selectedStack != null
                        ? _ItemDetailsContent(
                            stack: _selectedStack!,
                            onClose: _clearSelection,
                          )
                        : const Center(
                            child: Text('Select an item to view details'),
                          ),
                  ),
                ],
              )
            : gridColumn,
      ),
    );
  }
}

class ItemGrid extends StatelessWidget {
  const ItemGrid({
    required this.stacks,
    required this.onItemTap,
    this.onItemLongPress,
    this.onReorder,
    this.selectedItems,
    this.lockedItems = const {},
    this.controller,
    super.key,
  });

  final ScrollController? controller;

  /// When set, a long-press picks an item up and dropping it on another
  /// calls this with both, instead of [onItemLongPress].
  final void Function(Item item, Item onto)? onReorder;

  final Set<MelvorId> lockedItems;
  final List<ItemStack> stacks;
  final void Function(ItemStack) onItemTap;
  final void Function(ItemStack)? onItemLongPress;
  final Set<Item>? selectedItems;

  // Cell dimensions: 64px square + 8px badge overlap = 64x72
  static const double _cellWidth = 64;
  static const double _cellHeight = 72;

  // A one-line snack bar's height plus its margin.
  static const double _snackBarClearance = 64;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      controller: controller,
      // Room below the last row so it can scroll clear of a snack bar
      // (a sale's Undo), which would otherwise cover it.
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12 + _snackBarClearance),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: _cellWidth,
        crossAxisSpacing: 4,
        mainAxisSpacing: 4,
        childAspectRatio: _cellWidth / _cellHeight,
      ),
      itemCount: stacks.length,
      itemBuilder: (context, index) {
        final stack = stacks[index];
        final isSelected = selectedItems?.contains(stack.item) ?? false;
        final cell = StackCell(
          stack: stack,
          onTap: () => onItemTap(stack),
          onLongPress: onItemLongPress != null && onReorder == null
              ? () => onItemLongPress!(stack)
              : null,
          isSelected: isSelected,
          isLocked: lockedItems.contains(stack.item.id),
        );
        final reorder = onReorder;
        if (reorder == null) return cell;
        return _ReorderableCell(stack: stack, onReorder: reorder, child: cell);
      },
    );
  }
}

/// Says how rearranging works, with a button to stop.
class _RearrangeBanner extends StatelessWidget {
  const _RearrangeBanner({required this.onDone});

  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Style.selectedColorLight,
      padding: const EdgeInsets.only(left: 16, right: 8),
      child: Row(
        children: [
          const Icon(Icons.open_with, size: 18),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              'Long-press an item and drop it where it should go. '
              'Sort by Custom to get this order back.',
            ),
          ),
          TextButton(onPressed: onDone, child: const Text('Done')),
        ],
      ),
    );
  }
}

/// A bank cell that can be picked up with a long-press and dropped on
/// another, which then takes the dragged item.
class _ReorderableCell extends StatelessWidget {
  const _ReorderableCell({
    required this.stack,
    required this.onReorder,
    required this.child,
  });

  final ItemStack stack;
  final void Function(Item item, Item onto) onReorder;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DragTarget<Item>(
      onWillAcceptWithDetails: (details) => details.data != stack.item,
      onAcceptWithDetails: (details) => onReorder(details.data, stack.item),
      builder: (context, candidates, _) => LongPressDraggable<Item>(
        data: stack.item,
        delay: const Duration(milliseconds: 200),
        feedback: Material(
          color: Colors.transparent,
          child: ItemImage(item: stack.item, size: 48),
        ),
        childWhenDragging: Opacity(opacity: 0.3, child: child),
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            border: candidates.isEmpty
                ? null
                : Border.all(color: Style.selectedColor, width: 2),
          ),
          child: child,
        ),
      ),
    );
  }
}

class StackCell extends StatelessWidget {
  const StackCell({
    required this.stack,
    required this.onTap,
    this.onLongPress,
    this.isSelected = false,
    this.isLocked = false,
    super.key,
  });

  final bool isLocked;
  final ItemStack stack;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool isSelected;

  // Grid cell is 72px. Badge overlap is 8px, so inradius = 72 - 8 = 64.
  static const double _inradius = 64;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: stack.item.name,
      preferBelow: false,
      child: GestureDetector(
        onLongPress: onLongPress,
        child: Stack(
          children: [
            CountBadgeCell(
              inradius: _inradius,
              onTap: onTap,
              backgroundColor: Style.cellBackgroundColor,
              borderColor: isSelected
                  ? Style.cellBorderColorSelected
                  : Style.cellBorderColorSuccess,
              count: stack.count,
              child: Center(
                child: ItemImage(
                  item: stack.item,
                  size: MediaQuery.sizeOf(context).width >= sidebarBreakpoint
                      ? Style.bankImageSizeDesktop
                      : Style.bankImageSizeMobile,
                ),
              ),
            ),
            if (isLocked)
              const Positioned(
                top: 2,
                left: 2,
                child: Icon(Icons.lock, size: 14, color: Colors.white70),
              ),
            // Selection checkmark overlay
            if (isSelected)
              Positioned(
                top: 2,
                right: 2,
                child: Container(
                  width: 18,
                  height: 18,
                  decoration: const BoxDecoration(
                    color: Style.selectedColor,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.check, size: 12, color: Colors.white),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class ItemDetailsDrawer extends StatelessWidget {
  const ItemDetailsDrawer({required this.stack, super.key});

  final ItemStack stack;

  @override
  Widget build(BuildContext context) {
    return Drawer(
      child: _ItemDetailsContent(
        stack: stack,
        onClose: () => Navigator.of(context).pop(),
      ),
    );
  }
}

class _ItemDetailsContent extends StatefulWidget {
  const _ItemDetailsContent({required this.stack, required this.onClose});

  final ItemStack stack;
  final VoidCallback onClose;

  @override
  State<_ItemDetailsContent> createState() => _ItemDetailsContentState();
}

class _ItemDetailsContentState extends State<_ItemDetailsContent> {
  double _sellCount = 0;
  int _lastKnownMaxCount = 0;

  @override
  void initState() {
    super.initState();
    _sellCount = widget.stack.count.toDouble();
    _lastKnownMaxCount = widget.stack.count;
  }

  /// Sells [stack] at once with an Undo on the snackbar. Only a sale worth
  /// at least [confirmSaleAtGp] asks first: one tap for the junk sold all
  /// day, and a pause before a mistake that undo might not fix (the bank
  /// could fill up, or the gold be spent, before the player notices).
  Future<void> _sell(ItemStack stack) async {
    if (stack.item.sellsForCurrency == Currency.gp &&
        stack.sellsFor >= confirmSaleAtGp) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (_) => _SellConfirmationDialog(stacks: [stack]),
      );
      if (!mounted || !(confirmed ?? false)) return;
    }
    // The details close on sale, so hold on to what the Undo needs.
    final messenger = ScaffoldMessenger.of(context);
    final store = StoreProvider.backdoorInheritedWidget<GlobalState>(context);
    store.dispatch(
      SellItemAction(
        item: stack.item,
        count: stack.count,
        onSold: (sale) => _showUndo(messenger, store, sale),
      ),
    );
    widget.onClose();
  }

  static void _showUndo(
    ScaffoldMessengerState messenger,
    Store<GlobalState> store,
    ItemSale sale,
  ) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            'Sold ${preciseNumberString(sale.stack.count)} '
            '${sale.stack.item.name} for '
            '${preciseNumberString(sale.amount)} ${sale.currency.abbreviation}',
          ),
          duration: const Duration(seconds: 6),
          persist: false,
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () => store.dispatch(
              UndoSaleAction(
                sale,
                onBlocked: (reason) => messenger.showSnackBar(
                  SnackBar(content: Text("Can't undo: $reason")),
                ),
              ),
            ),
          ),
        ),
      );
  }

  int _getCurrentMaxCount(BuildContext context) {
    final currentItem = context.state.inventory.items.firstWhereOrNull(
      (i) => i.item == widget.stack.item,
    );
    return currentItem?.count ?? 0;
  }

  @override
  void didUpdateWidget(_ItemDetailsContent oldWidget) {
    super.didUpdateWidget(oldWidget);

    // If the item prop changed, reset sell count to the new item's count
    if (oldWidget.stack.item != widget.stack.item) {
      setState(() {
        _sellCount = widget.stack.count.toDouble();
        _lastKnownMaxCount = widget.stack.count;
      });
      return;
    }

    // If the item count in the prop changed, update accordingly
    if (oldWidget.stack.count != widget.stack.count) {
      final newMaxCount = widget.stack.count;
      setState(() {
        _lastKnownMaxCount = newMaxCount;
        if (_sellCount > newMaxCount) {
          _sellCount = newMaxCount > 0 ? newMaxCount.toDouble() : 0;
        }
      });
    }

    // Clamp based on current state (may have changed from external actions)
    // Use post-frame callback since we need context which isn't available
    // in didUpdateWidget
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final currentMaxCount = _getCurrentMaxCount(context);
      if (currentMaxCount < _lastKnownMaxCount &&
          _sellCount > currentMaxCount) {
        setState(() {
          _sellCount = currentMaxCount > 0 ? currentMaxCount.toDouble() : 0;
          _lastKnownMaxCount = currentMaxCount;
        });
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    // When dependencies change (Redux state updated), check if we need to clamp
    final currentMaxCount = _getCurrentMaxCount(context);

    // Only update if the max count decreased below our sell count
    if (currentMaxCount < _lastKnownMaxCount && _sellCount > currentMaxCount) {
      setState(() {
        _sellCount = currentMaxCount > 0 ? currentMaxCount.toDouble() : 0;
        _lastKnownMaxCount = currentMaxCount;
      });
    } else if (currentMaxCount != _lastKnownMaxCount) {
      // Update tracking even if we don't need to clamp
      // (no setState needed for internal tracking)
      _lastKnownMaxCount = currentMaxCount;
    }
  }

  @override
  Widget build(BuildContext context) {
    // Get current item count from state (may have changed after selling)
    final currentItem = context.state.inventory.items.firstWhereOrNull(
      (i) => i.item == widget.stack.item,
    );

    if (currentItem == null) {
      return const SizedBox.shrink();
    }

    final maxCount = currentItem.count;

    final itemData = widget.stack.item;
    final isLocked = context.state.bankTabs.isLocked(itemData.id);
    final sellCountInt = _sellCount.round();
    final totalSaleValue = context.state.salePrice(
      ItemStack(itemData, count: sellCountInt),
    );

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Item Details',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: widget.onClose,
                ),
              ],
            ),
            const Divider(),
            const SizedBox(height: 16),
            Row(
              children: [
                ItemImage(item: widget.stack.item, size: 48),
                const SizedBox(width: 16),
                Expanded(
                  child: Text(
                    widget.stack.item.name,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                ),
              ],
            ),
            // Show item modifiers if any
            if (itemData.modifiers.modifiers.isNotEmpty) ...[
              const SizedBox(height: 8),
              _ItemModifiersDisplay(item: itemData),
            ],
            if (itemData.isEquippable) ...[
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: () => showEquipmentStatsDialog(context, itemData),
                  child: const Text('Show Item Stats'),
                ),
              ),
            ],
            const SizedBox(height: 24),
            Text('Sale Value:', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            CurrencyDisplay(
              currency: itemData.sellsForCurrency,
              amount: context.state.salePrice(ItemStack(itemData, count: 1)),
            ),
            ItemHistory(itemId: itemData.id),
            ItemSourcesSection(item: itemData, onClose: widget.onClose),
            // Show Claim button for mastery tokens
            if (itemData.masteryTokenSkillId != null) ...[
              const SizedBox(height: 32),
              const Divider(),
              const SizedBox(height: 16),
              _ClaimMasteryTokenSection(
                item: itemData,
                maxCount: maxCount,
                onClose: widget.onClose,
              ),
            ],
            // Show Open button for openable items
            if (itemData.isOpenable) ...[
              const SizedBox(height: 32),
              const Divider(),
              const SizedBox(height: 16),
              _OpenItemSection(
                item: itemData,
                maxCount: context.state.openableCount(itemData),
                onClose: widget.onClose,
              ),
            ],
            if (itemData.isToken) ...[
              const SizedBox(height: 32),
              const Divider(),
              const SizedBox(height: 16),
              _ClaimTokenSection(item: itemData, count: maxCount),
            ],
            // Show Read button for readable items
            if (itemData.isReadable) ...[
              const SizedBox(height: 32),
              const Divider(),
              const SizedBox(height: 16),
              _ReadItemSection(item: itemData),
            ],
            if (itemData.id == eightItemId) ...[
              const SizedBox(height: 32),
              const Divider(),
              const SizedBox(height: 16),
              const _UseEightSection(),
            ],
            // Show Bury buttons for bones
            if (itemData.isBone) ...[
              const SizedBox(height: 32),
              const Divider(),
              const SizedBox(height: 16),
              _SpendForPointsSection(
                verb: 'Bury',
                pointsName: 'prayer points',
                perItem: context.state.prayerPointsPerBone(itemData),
                points: context.state.prayerPoints,
                maxCount: maxCount,
                onSpend: (count) => context.dispatch(
                  BuryBonesAction(item: itemData, count: count),
                ),
              ),
            ],
            // Show Release buttons for souls
            if (itemData.isSoul) ...[
              const SizedBox(height: 32),
              const Divider(),
              const SizedBox(height: 16),
              _SpendForPointsSection(
                verb: 'Release',
                pointsName: 'soul points',
                perItem: context.state.soulPointsPerSoul(itemData),
                points: context.state.prayer.soulPoints,
                maxCount: maxCount,
                onSpend: (count) => context.dispatch(
                  ReleaseSoulsAction(item: itemData, count: count),
                ),
              ),
            ],
            // Show Equip button for consumable items
            if (itemData.isConsumable) ...[
              const SizedBox(height: 32),
              const Divider(),
              const SizedBox(height: 16),
              _EquipFoodSection(
                item: itemData,
                maxCount: maxCount,
                onClose: widget.onClose,
              ),
            ],
            // Show Equip button for summoning tablets
            if (itemData.isSummonTablet) ...[
              const SizedBox(height: 32),
              const Divider(),
              const SizedBox(height: 16),
              _EquipSummonSection(
                item: itemData,
                maxCount: maxCount,
                onClose: widget.onClose,
              ),
            ]
            // Show Equip button for other gear items
            else if (itemData.isEquippable) ...[
              const SizedBox(height: 32),
              const Divider(),
              const SizedBox(height: 16),
              _EquipGearSection(item: itemData, onClose: widget.onClose),
            ],
            // Show Upgrade button if upgrades available
            if (context.state.registries.itemUpgrades
                .upgradesForItem(itemData.id)
                .isNotEmpty) ...[
              const SizedBox(height: 32),
              const Divider(),
              const SizedBox(height: 16),
              _UpgradeSection(item: itemData, onClose: widget.onClose),
            ],
            // Sell is always last
            const SizedBox(height: 16),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: Icon(isLocked ? Icons.lock : Icons.lock_open),
              title: const Text('Lock'),
              subtitle: const Text('Locked items cannot be sold'),
              value: isLocked,
              onChanged: (value) => context.dispatch(
                SetItemsLockedAction(items: [itemData], locked: value),
              ),
            ),
            const Divider(),
            const SizedBox(height: 16),
            Text('Sell Item', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 16),
            if (maxCount > 1) ...[
              Row(
                children: [
                  Text('0', style: Theme.of(context).textTheme.bodySmall),
                  Expanded(
                    child: Slider(
                      value: _sellCount,
                      max: maxCount > 0 ? maxCount.toDouble() : 1.0,
                      divisions: maxCount > 0 ? maxCount : null,
                      label: preciseNumberString(sellCountInt),
                      onChanged: maxCount > 0
                          ? (value) {
                              setState(() {
                                _sellCount = value;
                              });
                            }
                          : null,
                    ),
                  ),
                  Text(
                    formatCount(maxCount),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
              const SizedBox(height: 16),
            ],

            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: sellCountInt > 0 && !isLocked
                    ? () => _sell(
                        ItemStack(widget.stack.item, count: sellCountInt),
                      )
                    : null,
                child: Text(isLocked ? 'Locked' : 'Sell'),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Text(
                  'Total Value: ',
                  style: Theme.of(
                    context,
                  ).textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.bold),
                ),
                CurrencyDisplay(
                  currency: itemData.sellsForCurrency,
                  amount: totalSaleValue,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _EquipFoodSection extends StatefulWidget {
  const _EquipFoodSection({
    required this.item,
    required this.maxCount,
    required this.onClose,
  });

  final Item item;
  final int maxCount;
  final VoidCallback onClose;

  @override
  State<_EquipFoodSection> createState() => _EquipFoodSectionState();
}

class _EquipFoodSectionState extends State<_EquipFoodSection> {
  double _equipCount = 1;

  @override
  void initState() {
    super.initState();
    _equipCount = widget.maxCount.toDouble();
  }

  @override
  void didUpdateWidget(_EquipFoodSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.maxCount != widget.maxCount) {
      if (_equipCount > widget.maxCount) {
        setState(() {
          _equipCount = widget.maxCount > 0 ? widget.maxCount.toDouble() : 1;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final equipment = context.state.equipment;
    final canEquip = equipment.canEquipFood(widget.item);
    final equipCountInt = _equipCount.round().clamp(1, widget.maxCount);

    // Check if item is already equipped
    final existingSlot = equipment.foodSlotWithItem(widget.item);
    final existingCount = existingSlot >= 0
        ? equipment.foodSlots[existingSlot]?.count ?? 0
        : 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Equip Food', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        if (widget.item.isConsumable)
          Text(
            'Heals ${widget.item.healsFor(context.state.numberMultiplier)} HP',
            style: TextStyle(color: Style.textColorSuccess),
          ),
        if (existingCount > 0)
          Text(
            'Currently equipped: $existingCount',
            style: TextStyle(color: Style.textColorInfo),
          ),
        const SizedBox(height: 16),
        if (widget.maxCount > 1) ...[
          Text(
            'Quantity: ${formatCount(equipCountInt)}',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 8),
          Slider(
            value: _equipCount.clamp(1, widget.maxCount.toDouble()),
            min: 1,
            max: widget.maxCount > 0 ? widget.maxCount.toDouble() : 1.0,
            divisions: widget.maxCount > 1 ? widget.maxCount - 1 : null,
            label: preciseNumberString(equipCountInt),
            onChanged: widget.maxCount > 0
                ? (value) {
                    setState(() {
                      _equipCount = value;
                    });
                  }
                : null,
          ),
        ],

        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: canEquip && equipCountInt > 0
                ? () {
                    context.dispatch(
                      EquipFoodAction(item: widget.item, count: equipCountInt),
                    );
                    widget.onClose();
                  }
                : null,
            child: Text(existingSlot >= 0 ? 'Add to Equipped' : 'Equip'),
          ),
        ),
        if (!canEquip)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'All food slots are full',
              style: TextStyle(color: Style.textColorError, fontSize: 12),
            ),
          ),
      ],
    );
  }
}

/// Claims every held token at once; there is nothing else to do with
/// them but sell.
class _ClaimTokenSection extends StatelessWidget {
  const _ClaimTokenSection({required this.item, required this.count});

  final Item item;
  final int count;

  @override
  Widget build(BuildContext context) {
    final claimed = context.state.claimedTokens[item.id] ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Claim Token', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Text(
          '${item.description ?? 'Claimed tokens keep their bonus.'} '
          'Claimed so far: ${preciseNumberString(claimed)}.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: count > 0
                ? () => context.dispatch(
                    ClaimTokensAction(item: item, count: count),
                  )
                : null,
            child: Text('Claim ${preciseNumberString(count)}'),
          ),
        ),
      ],
    );
  }
}

class _ReadItemSection extends StatelessWidget {
  const _ReadItemSection({required this.item});

  final Item item;

  @override
  Widget build(BuildContext context) {
    final alreadyRead = context.state.hasReadItem(item.id);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Read Item', style: Theme.of(context).textTheme.titleMedium),
        if (item.description != null) ...[
          const SizedBox(height: 8),
          Text(
            item.description!,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ],
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: () {
              context.dispatch(ReadItemAction(itemId: item.id));
              final content = context.state.registries.readables.contentFor(
                item.id,
              );
              if (content != null) showReadableDialog(context, content);
            },
            child: Text(alreadyRead ? 'Read again' : 'Read'),
          ),
        ),
      ],
    );
  }
}

/// Uses one "8" for a 1 in 8 chance of eight more (Melvor's "Use 8").
class _UseEightSection extends StatelessWidget {
  const _UseEightSection();

  @override
  Widget build(BuildContext context) {
    final messenger = ScaffoldMessenger.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Use 8', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Text(
          'Use one up for a 1 in 8 chance of getting eight back.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: context.state.inventory.countById(eightItemId) < 1
                ? null
                : () => context.dispatch(
                    UseEightAction(
                      onResult: ({required won}) => messenger
                        ..hideCurrentSnackBar()
                        ..showSnackBar(
                          SnackBar(
                            content: Text(won ? 'Eight more 8s!' : 'Nothing.'),
                          ),
                        ),
                    ),
                  ),
            child: const Text('Use'),
          ),
        ),
      ],
    );
  }
}

/// Spend one item, or the whole stack in one tap, for points: bury bones
/// for prayer points, or release souls for soul points.
class _SpendForPointsSection extends StatelessWidget {
  const _SpendForPointsSection({
    required this.verb,
    required this.pointsName,
    required this.perItem,
    required this.points,
    required this.maxCount,
    required this.onSpend,
  });

  /// What spending is called: 'Bury', 'Release'.
  final String verb;

  /// The points it gives, plural: 'prayer points'.
  final String pointsName;

  /// Points from one item.
  final int perItem;

  /// The points the player has now.
  final int points;

  final int maxCount;
  final void Function(int count) onSpend;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(verb, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(
          '$perItem $pointsName each. '
          'You have ${preciseNumberString(points)}.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: maxCount > 0 ? () => onSpend(1) : null,
                child: Text('$verb 1'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: ElevatedButton(
                onPressed: maxCount > 0 ? () => onSpend(maxCount) : null,
                child: Text(
                  '$verb all (+${preciseNumberString(perItem * maxCount)})',
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _OpenItemSection extends StatefulWidget {
  const _OpenItemSection({
    required this.item,
    required this.maxCount,
    required this.onClose,
  });

  final Item item;
  final int maxCount;
  final VoidCallback onClose;

  @override
  State<_OpenItemSection> createState() => _OpenItemSectionState();
}

class _OpenItemSectionState extends State<_OpenItemSection> {
  double _openCount = 1;

  @override
  void initState() {
    super.initState();
    _openCount = widget.maxCount.toDouble();
  }

  @override
  void didUpdateWidget(_OpenItemSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.maxCount != widget.maxCount) {
      if (_openCount > widget.maxCount) {
        setState(() {
          _openCount = widget.maxCount > 0 ? widget.maxCount.toDouble() : 1;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final key = widget.item.keyItem;
    final keyItem = key == null
        ? null
        : context.state.registries.items.byId(key.id);
    final contents = [
      Text('Open Item', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      TextButton(
        onPressed: () => showOpenableContentsDialog(context, widget.item),
        child: const Text('View Contents'),
      ),
      if (key != null && keyItem != null) ...[
        const SizedBox(height: 8),
        Text(
          'Each one uses ${key.quantity} ${keyItem.name}',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ],
    ];
    if (widget.maxCount < 1) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ...contents,
          const SizedBox(height: 16),
          const SizedBox(
            width: double.infinity,
            child: ElevatedButton(onPressed: null, child: Text('Open')),
          ),
        ],
      );
    }
    final openCountInt = _openCount.round().clamp(1, widget.maxCount);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ...contents,
        const SizedBox(height: 8),
        if (widget.maxCount > 1) ...[
          Text(
            'Quantity: ${formatCount(openCountInt)}',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 8),
          Slider(
            value: _openCount.clamp(1, widget.maxCount.toDouble()),
            min: 1,
            max: widget.maxCount > 0 ? widget.maxCount.toDouble() : 1.0,
            divisions: widget.maxCount > 1 ? widget.maxCount - 1 : null,
            label: preciseNumberString(openCountInt),
            onChanged: widget.maxCount > 0
                ? (value) {
                    setState(() {
                      _openCount = value;
                    });
                  }
                : null,
          ),
        ],

        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: () {
              final itemName = widget.item.name;
              context.dispatch(
                OpenItemAction(
                  item: widget.item,
                  count: openCountInt,
                  onResult: (result) {
                    widget.onClose();

                    if (result.hasDrops) {
                      // Show dialog with results
                      showDialog<void>(
                        context: context,
                        builder: (context) => OpenResultDialog(
                          itemName: itemName,
                          result: result,
                        ),
                      );
                    } else if (result.error != null) {
                      // No items opened, show error toast
                      toastService.showError(result.error!);
                    }
                  },
                ),
              );
            },
            child: const Text('Open'),
          ),
        ),
      ],
    );
  }
}

class _EquipGearSection extends StatelessWidget {
  const _EquipGearSection({required this.item, required this.onClose});

  final Item item;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final equipment = state.equipment;

    // Get valid slots from the item, excluding locked slots.
    final validSlots = item.validSlots.where(state.isSlotUnlocked).toList();

    // Find which slot this item is currently equipped in (if any)
    EquipmentSlot? currentlyEquippedSlot;
    for (final slot in validSlots) {
      if (equipment.gearInSlot(slot) == item) {
        currentlyEquippedSlot = slot;
        break;
      }
    }

    // Get unmet equipment requirements
    final unmetRequirements = state.unmetEquipRequirements(item);
    final canEquip = unmetRequirements.isEmpty;

    final slots = state.registries.equipmentSlots;
    String slotName(EquipmentSlot s) => slots[s]?.emptyName ?? s.jsonName;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Equip Gear', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Text(
          'Valid slots: ${validSlots.map(slotName).join(', ')}',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        if (currentlyEquippedSlot != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Currently equipped in: ${slotName(currentlyEquippedSlot)}',
              style: TextStyle(color: Style.textColorInfo),
            ),
          ),
        // Show unmet requirements if any
        if (unmetRequirements.isNotEmpty) ...[
          const SizedBox(height: 8),
          _EquipRequirementsDisplay(requirements: unmetRequirements),
        ],
        const SizedBox(height: 16),
        // Show an equip button for each valid slot
        for (final slot in validSlots) ...[
          _EquipSlotButton(
            item: item,
            slot: slot,
            equipment: equipment,
            canEquip: canEquip,
            onClose: onClose,
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}

class _EquipSlotButton extends StatelessWidget {
  const _EquipSlotButton({
    required this.item,
    required this.slot,
    required this.equipment,
    required this.canEquip,
    required this.onClose,
  });

  final Item item;
  final EquipmentSlot slot;
  final Equipment equipment;
  final bool canEquip;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final slotDef = context.state.registries.equipmentSlots[slot];
    final slotName = slotDef?.emptyName ?? slot.jsonName;
    final currentItem = equipment.gearInSlot(slot);
    final isAlreadyEquipped = currentItem == item;

    String buttonText;
    if (isAlreadyEquipped) {
      buttonText = '$slotName (Already equipped)';
    } else if (currentItem != null) {
      buttonText = '$slotName (Swap with ${currentItem.name})';
    } else {
      buttonText = 'Equip in $slotName';
    }

    // Disable if already equipped OR requirements not met
    final isDisabled = isAlreadyEquipped || !canEquip;

    return SizedBox(
      width: double.infinity,
      child: ElevatedButton(
        onPressed: isDisabled
            ? null
            : () {
                context.dispatch(EquipGearAction(item: item, slot: slot));
                onClose();
              },
        child: Text(buttonText),
      ),
    );
  }
}

class _EquipSummonSection extends StatelessWidget {
  const _EquipSummonSection({
    required this.item,
    required this.maxCount,
    required this.onClose,
  });

  final Item item;
  final int maxCount;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final equipment = state.equipment;

    // Get unmet equipment requirements
    final unmetRequirements = state.unmetEquipRequirements(item);
    final canEquip = unmetRequirements.isEmpty;

    // Check what's in each summon slot
    final summon1Item = equipment.gearInSlot(EquipmentSlot.summon1);
    final summon1Count = equipment.summonCountInSlot(EquipmentSlot.summon1);
    final summon2Item = equipment.gearInSlot(EquipmentSlot.summon2);
    final summon2Count = equipment.summonCountInSlot(EquipmentSlot.summon2);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Equip Summon', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Text(
          'In inventory: ${formatCount(maxCount)}',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        // Show unmet requirements if any
        if (unmetRequirements.isNotEmpty) ...[
          const SizedBox(height: 8),
          _EquipRequirementsDisplay(requirements: unmetRequirements),
        ],
        const SizedBox(height: 16),
        // Show current summon slots
        Text('Summon Slots:', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        _SummonSlotRow(
          slotName: 'Slot 1',
          slot: EquipmentSlot.summon1,
          equippedItem: summon1Item,
          equippedCount: summon1Count,
          itemToEquip: item,
          canEquip: canEquip,
          onClose: onClose,
        ),
        const SizedBox(height: 8),
        _SummonSlotRow(
          slotName: 'Slot 2',
          slot: EquipmentSlot.summon2,
          equippedItem: summon2Item,
          equippedCount: summon2Count,
          itemToEquip: item,
          canEquip: canEquip,
          onClose: onClose,
        ),
      ],
    );
  }
}

class _SummonSlotRow extends StatelessWidget {
  const _SummonSlotRow({
    required this.slotName,
    required this.slot,
    required this.equippedItem,
    required this.equippedCount,
    required this.itemToEquip,
    required this.canEquip,
    required this.onClose,
  });

  final String slotName;
  final EquipmentSlot slot;
  final Item? equippedItem;
  final int equippedCount;
  final Item itemToEquip;
  final bool canEquip;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final isEmpty = equippedItem == null;
    final isSameItem = equippedItem == itemToEquip;

    String buttonText;
    VoidCallback? onPressed;

    if (isEmpty) {
      buttonText = 'Equip';
    } else if (isSameItem) {
      buttonText = 'Add More';
    } else {
      buttonText = 'Replace';
    }

    onPressed = canEquip
        ? () {
            context.dispatch(EquipGearAction(item: itemToEquip, slot: slot));
            onClose();
          }
        : null;

    return Row(
      children: [
        // Slot icon/status
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: Style.cellBackgroundColor,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: Style.cellBorderColor),
          ),
          child: isEmpty
              ? const Center(
                  child: Icon(Icons.add, color: Colors.grey, size: 24),
                )
              : Center(child: ItemImage(item: equippedItem!, size: 36)),
        ),
        const SizedBox(width: 12),
        // Slot info
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                slotName,
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.bold),
              ),
              if (isEmpty)
                Text(
                  'Empty',
                  style: TextStyle(color: Style.textColorMuted, fontSize: 12),
                )
              else
                Text(
                  '${equippedItem!.name} x$equippedCount',
                  style: TextStyle(color: Style.textColorInfo, fontSize: 12),
                  overflow: TextOverflow.ellipsis,
                ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        // Action button
        ElevatedButton(onPressed: onPressed, child: Text(buttonText)),
      ],
    );
  }
}

/// Displays unmet equipment requirements with a similar style to shop
/// requirements.
class _EquipRequirementsDisplay extends StatelessWidget {
  const _EquipRequirementsDisplay({required this.requirements});

  final List<ShopRequirement> requirements;

  @override
  Widget build(BuildContext context) {
    final color = Style.unmetRequirementColor;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Requirements not met:',
          style: TextStyle(color: color, fontSize: 12),
        ),
        const SizedBox(height: 4),
        Padding(
          padding: const EdgeInsets.only(left: 8),
          child: UnmetRequirements(
            requirements: requirements,
            registries: context.state.registries,
          ),
        ),
      ],
    );
  }
}

class _SellConfirmationDialog extends StatelessWidget {
  const _SellConfirmationDialog({required this.stacks});

  final List<ItemStack> stacks;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final grandTotal = state.saleValueOf(stacks);

    return AlertDialog(
      title: const Text('Confirm Sale'),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Selling ${stacks.length} '
              'item${stacks.length == 1 ? '' : ' types'}:',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 300),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: stacks.length,
                itemBuilder: (context, index) {
                  final stack = stacks[index];
                  final unitPrice = state.salePrice(
                    ItemStack(stack.item, count: 1),
                  );
                  final lineTotal = state.salePrice(stack);
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        ItemImage(item: stack.item, size: 24),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            stack.item.name,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'x${formatCount(stack.count)}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '@${formatCount(unitPrice)}',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: Style.textColorMuted),
                        ),
                        const SizedBox(width: 8),
                        CurrencyDisplay(
                          currency: stack.item.sellsForCurrency,
                          amount: lineTotal,
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            const Divider(),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text('Total: ', style: Theme.of(context).textTheme.titleMedium),
                _SaleValueDisplay(grandTotal),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Confirm Sell'),
        ),
      ],
    );
  }
}

class _ClaimMasteryTokenSection extends StatefulWidget {
  const _ClaimMasteryTokenSection({
    required this.item,
    required this.maxCount,
    required this.onClose,
  });

  final Item item;
  final int maxCount;
  final VoidCallback onClose;

  @override
  State<_ClaimMasteryTokenSection> createState() =>
      _ClaimMasteryTokenSectionState();
}

class _ClaimMasteryTokenSectionState extends State<_ClaimMasteryTokenSection> {
  double _claimCount = 1;

  @override
  void initState() {
    super.initState();
    _claimCount = widget.maxCount.toDouble();
  }

  @override
  void didUpdateWidget(_ClaimMasteryTokenSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.maxCount != widget.maxCount) {
      if (_claimCount > widget.maxCount) {
        setState(() {
          _claimCount = widget.maxCount > 0 ? widget.maxCount.toDouble() : 1;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final skill = Skill.fromId(widget.item.masteryTokenSkillId!);

    final state = context.state;
    final maxPoolXp = state.masteryPoolCap(skill);
    final currentPoolXp = state.skillState(skill).masteryPoolXp;
    final xpPerToken = state.masteryTokenXpPerClaim(skill);
    final claimable = state.claimableMasteryTokenCount(skill);
    final poolFull = currentPoolXp >= maxPoolXp;
    final maxClaim = claimable.clamp(0, widget.maxCount);
    final claimCountInt = _claimCount.round().clamp(0, maxClaim);
    final totalXp = xpPerToken * claimCountInt;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Claim Mastery Token',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        Text(
          'Adds ${preciseNumberString(xpPerToken)} XP per token to '
          '${skill.name} mastery pool '
          '(${preciseNumberString(currentPoolXp.floor())}'
          ' / ${preciseNumberString(maxPoolXp)})',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        if (poolFull)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Mastery pool is full',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ),
        const SizedBox(height: 16),
        if (widget.maxCount > 1) ...[
          Text(
            'Quantity: ${formatCount(claimCountInt)}',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 8),
          Slider(
            value: _claimCount,
            max: widget.maxCount > 0 ? widget.maxCount.toDouble() : 1.0,
            divisions: widget.maxCount > 0 ? widget.maxCount : null,
            label: preciseNumberString(claimCountInt),
            onChanged: widget.maxCount > 0
                ? (value) {
                    setState(() {
                      _claimCount = value;
                    });
                  }
                : null,
          ),
        ],

        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: claimable > 0 && claimCountInt > 0
                ? () {
                    context.dispatch(
                      ClaimMasteryTokensAction(
                        skill: skill,
                        count: claimCountInt,
                      ),
                    );
                    widget.onClose();
                  }
                : null,
            child: const Text('Claim'),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Total XP: ${preciseNumberString(totalXp)}',
          style: Theme.of(
            context,
          ).textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.bold),
        ),
      ],
    );
  }
}

class _UpgradeSection extends StatefulWidget {
  const _UpgradeSection({required this.item, required this.onClose});

  final Item item;
  final VoidCallback onClose;

  @override
  State<_UpgradeSection> createState() => _UpgradeSectionState();
}

class _UpgradeSectionState extends State<_UpgradeSection> {
  /// The quantity picked on the slider; null until the player moves it,
  /// meaning as many as they can afford.
  double? _upgradeCount;

  /// Where the upgrade last picked for this item is remembered, so an item
  /// with several upgrades reopens on the player's usual one.
  String get _upgradeKey => 'bankUpgrade.${widget.item.id.toJson()}';

  ItemUpgrade? _pickedFrom(List<ItemUpgrade> upgrades) {
    final picked = uiPreferences.getString(_upgradeKey);
    return upgrades.firstWhereOrNull(
      (u) => u.upgradedItemId.toJson() == picked,
    );
  }

  void _pick(ItemUpgrade? upgrade) => setState(() {
    uiPreferences.setString(
      _upgradeKey,
      upgrade?.upgradedItemId.toJson() ?? '',
    );
    _upgradeCount = null;
  });

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final upgrades = state.registries.itemUpgrades.upgradesForItem(
      widget.item.id,
    );

    if (upgrades.isEmpty) return const SizedBox.shrink();

    // If only one upgrade, auto-select it
    final upgrade =
        _pickedFrom(upgrades) ?? (upgrades.length == 1 ? upgrades.first : null);

    // Show upgrade picker if multiple upgrades available and none selected
    if (upgrade == null && upgrades.length > 1) {
      return _buildUpgradePicker(context, upgrades);
    }

    if (upgrade == null) return const SizedBox.shrink();

    final maxAffordable = state.maxAffordableUpgrades(upgrade);
    final upgradeCountInt = (_upgradeCount?.round() ?? maxAffordable).clamp(
      0,
      maxAffordable,
    );
    final outputItem = state.registries.items.byId(upgrade.upgradedItemId);
    final fits =
        maxAffordable == 0 || state.upgradeFitsInBank(upgrade, upgradeCountInt);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Upgrade Item', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        // Show what we're upgrading to
        Row(
          children: [
            ItemImage(item: outputItem),
            const SizedBox(width: 8),
            Expanded(child: Text(outputItem.name)),
          ],
        ),
        const SizedBox(height: 8),
        // Show costs
        _buildCostDisplay(context, upgrade, upgradeCountInt),
        if (state.unmetUpgradeMasteryLevel(upgrade) case final level?) ...[
          const SizedBox(height: 8),
          Text(
            'Needs Herblore mastery $level',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
        if (!fits) ...[
          const SizedBox(height: 8),
          Text(
            'Your bank is full',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
        const SizedBox(height: 16),
        // Quantity slider (only if max > 1)
        if (maxAffordable > 1) ...[
          Text(
            'Quantity: ${formatCount(upgradeCountInt)}',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 8),
          Slider(
            value: upgradeCountInt.clamp(1, maxAffordable).toDouble(),
            min: 1,
            max: maxAffordable.toDouble(),
            divisions: maxAffordable > 1 ? maxAffordable - 1 : null,
            label: preciseNumberString(upgradeCountInt),
            onChanged: (v) => setState(() => _upgradeCount = v),
          ),
          const SizedBox(height: 16),
        ],
        // Upgrade button
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: maxAffordable > 0 && fits
                ? () {
                    context.dispatch(
                      UpgradeItemAction(
                        upgrade: upgrade,
                        count: upgradeCountInt,
                      ),
                    );
                    widget.onClose();
                  }
                : null,
            child: Text(
              upgradeCountInt > 1
                  ? 'Upgrade x${formatCount(upgradeCountInt)}'
                  : 'Upgrade',
            ),
          ),
        ),
        // Show if multiple upgrades available
        if (upgrades.length > 1) ...[
          const SizedBox(height: 8),
          TextButton(
            onPressed: () => _pick(null),
            child: const Text('Choose different upgrade'),
          ),
        ],
      ],
    );
  }

  Widget _buildUpgradePicker(BuildContext context, List<ItemUpgrade> upgrades) {
    final state = context.state;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Upgrade Item', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Text(
          'Choose an upgrade:',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 8),
        ...upgrades.map((upgrade) {
          final outputItem = state.registries.items.byId(
            upgrade.upgradedItemId,
          );
          final maxAffordable = state.maxAffordableUpgrades(upgrade);
          final masteryNeeded = state.unmetUpgradeMasteryLevel(upgrade);
          return ListTile(
            leading: ItemImage(item: outputItem),
            title: Text(outputItem.name),
            subtitle: Text(
              masteryNeeded != null
                  ? 'Needs Herblore mastery $masteryNeeded'
                  : maxAffordable > 0
                  ? 'Can make: ${formatCount(maxAffordable)}'
                  : 'Cannot afford',
            ),
            enabled: maxAffordable > 0,
            onTap: () => _pick(upgrade),
          );
        }),
      ],
    );
  }

  Widget _buildCostDisplay(
    BuildContext context,
    ItemUpgrade upgrade,
    int count,
  ) {
    final state = context.state;
    final costs = <Widget>[];

    // Item costs
    for (final cost in upgrade.itemCosts) {
      final item = state.registries.items.byId(cost.itemId);
      final required = cost.quantity * count;
      final available = state.inventory.countById(cost.itemId);
      final canAfford = available >= required;

      costs.add(
        Row(
          children: [
            ItemImage(item: item, size: 24),
            const SizedBox(width: 8),
            Text(
              '${formatCount(required)} ${item.name}',
              style: TextStyle(
                color: canAfford ? null : Theme.of(context).colorScheme.error,
              ),
            ),
            const SizedBox(width: 4),
            Text(
              '(have ${formatCount(available)})',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: Style.textColorMuted),
            ),
          ],
        ),
      );
    }

    // Currency costs
    final gpCost = upgrade.currencyCosts.gpCost * count;
    if (gpCost > 0) {
      final canAfford = state.gp >= gpCost;
      costs.add(
        Row(
          children: [
            CurrencyDisplay(
              currency: Currency.gp,
              amount: gpCost,
              canAfford: canAfford,
              size: 24,
            ),
            const SizedBox(width: 4),
            Text(
              '(have ${formatCredits(state.gp)})',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: Style.textColorMuted),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Cost:', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 4),
        ...costs,
      ],
    );
  }
}

/// Displays an item's modifiers as formatted text.
class _ItemModifiersDisplay extends StatelessWidget {
  const _ItemModifiersDisplay({required this.item});

  final Item item;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final descriptions = state.registries.modifierMetadata.describeModifiers(
      item.modifiers,
      numberMultiplier: state.numberMultiplier,
    );

    if (descriptions.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final desc in descriptions)
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Text(
              desc,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: Style.textColorSuccess),
            ),
          ),
      ],
    );
  }
}

/// What a tab is called: its name, else its number.
String _tabTitle(BankTabs tabs, int index) =>
    tabs.nameOf(index) ?? '${index + 1}';

/// Horizontally scrolling tab chips. The selected tab is persisted in state, so
/// the bank reopens where the player left it.
class _BankTabBar extends StatelessWidget {
  const _BankTabBar();

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final tabs = state.bankTabs;
    // A single tab needs no bar; "Add tab" lives in the tab menu.
    if (tabs.tabCount == 1) return const SizedBox.shrink();
    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        children: [
          for (var i = 0; i < tabs.tabCount; i++)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                avatar: switch (state.bankTabIcon(i)) {
                  final item? => ItemImage(item: item, size: 20),
                  null => null,
                },
                label: Text(
                  '${_tabTitle(tabs, i)} (${state.stacksInTab(i).length})',
                ),
                selected: i == tabs.selectedTab,
                onSelected: (_) => context.dispatch(SelectBankTabAction(i)),
              ),
            ),
        ],
      ),
    );
  }
}

/// Bank tab actions: add and remove tabs, lock and bulk-sell the current tab.
class _TabActionsMenu extends StatelessWidget {
  const _TabActionsMenu({required this.onRearrange});

  /// Starts dragging items into a new order.
  final VoidCallback onRearrange;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final tabs = state.bankTabs;
    final tab = tabs.selectedTab;
    final sellable = state.unlockedStacksInTab(tab);
    final stacks = state.stacksInTab(tab);
    final allLocked = stacks.isNotEmpty && sellable.isEmpty;
    return PopupMenuButton<VoidCallback>(
      icon: const Icon(Icons.tab),
      tooltip: 'Tab actions',
      onSelected: (action) => action(),
      itemBuilder: (_) => [
        if (state.canAddBankTab)
          PopupMenuItem(
            value: () => context.dispatch(AddBankTabAction()),
            child: const Text('Add tab'),
          ),
        PopupMenuItem(
          value: () => _rename(context, tab),
          child: const Text('Rename tab'),
        ),
        PopupMenuItem(
          enabled: stacks.isNotEmpty || tabs.iconOf(tab) != null,
          value: () => _pickIcon(context, tab),
          child: const Text('Set tab icon'),
        ),
        PopupMenuItem(
          enabled: stacks.length > 1,
          value: onRearrange,
          child: const Text('Rearrange items'),
        ),
        PopupMenuItem(
          enabled: sellable.isNotEmpty,
          value: () => _confirmSellUnlocked(context, sellable, tab),
          child: Text('Sell all unlocked (${sellable.length})'),
        ),
        PopupMenuItem(
          enabled: sellable.any((stack) => stack.item.type != null),
          value: () => _sellByType(context, tab),
          child: const Text('Sell by type'),
        ),
        PopupMenuItem(
          enabled: stacks.isNotEmpty,
          value: () => context.dispatch(
            SetBankTabLockedAction(tab: tab, locked: !allLocked),
          ),
          child: Text(allLocked ? 'Unlock all in tab' : 'Lock all in tab'),
        ),
        if (tab > 0 && tab < tabs.tabCount - 1)
          PopupMenuItem(
            value: () =>
                context.dispatch(MoveBankTabAction(from: tab, to: tab + 1)),
            child: const Text('Move tab right'),
          ),
        if (tab > 1)
          PopupMenuItem(
            value: () =>
                context.dispatch(MoveBankTabAction(from: tab, to: tab - 1)),
            child: const Text('Move tab left'),
          ),
        if (tab > 0)
          PopupMenuItem(
            value: () => context.dispatch(RemoveBankTabAction(tab)),
            child: const Text('Remove tab (items go to tab 1)'),
          ),
      ],
    );
  }

  Future<void> _rename(BuildContext context, int tab) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) =>
          _RenameTabDialog(initialName: context.state.bankTabs.nameOf(tab)),
    );
    if (name == null || !context.mounted) return;
    context.dispatch(RenameBankTabAction(tab: tab, name: name));
  }

  Future<void> _pickIcon(BuildContext context, int tab) async {
    final state = context.state;
    // The sheet pops a record so "first item" (null) differs from dismissal.
    final picked = await showModalBottomSheet<({Item? item})>(
      context: context,
      builder: (_) => _TabIconSheet(
        items: [for (final stack in state.stacksInTab(tab)) stack.item],
        current: state.bankTabs.iconOf(tab),
      ),
    );
    if (picked == null || !context.mounted) return;
    context.dispatch(SetBankTabIconAction(tab: tab, item: picked.item));
  }

  Future<void> _confirmSellUnlocked(
    BuildContext context,
    List<ItemStack> stacks,
    int tab, {
    String? type,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => _SellConfirmationDialog(stacks: stacks),
    );
    if (!context.mounted) return;
    if (confirmed ?? false) {
      context.dispatch(SellUnlockedInTabAction(tab, type: type));
    }
  }

  Future<void> _sellByType(BuildContext context, int tab) async {
    final type = await showModalBottomSheet<String>(
      context: context,
      builder: (_) =>
          _ItemTypeSheet(stacks: context.state.unlockedStacksInTab(tab)),
    );
    if (type == null || !context.mounted) return;
    final stacks = context.state.unlockedStacksInTab(tab, type: type);
    if (stacks.isEmpty) return;
    await _confirmSellUnlocked(context, stacks, tab, type: type);
  }
}

/// Picks one of the item types among [stacks], to sell all of it.
class _ItemTypeSheet extends StatelessWidget {
  const _ItemTypeSheet({required this.stacks});

  final List<ItemStack> stacks;

  @override
  Widget build(BuildContext context) {
    final byType = <String, List<ItemStack>>{};
    for (final stack in stacks) {
      if (stack.item.type case final type?) {
        byType.putIfAbsent(type, () => []).add(stack);
      }
    }
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          for (final type in byType.keys.sorted((a, b) => a.compareTo(b)))
            ListTile(
              leading: ItemImage(item: byType[type]!.first.item, size: 24),
              title: Text('$type (${byType[type]!.length})'),
              trailing: _SaleValueDisplay(
                context.state.saleValueOf(byType[type]!),
              ),
              onTap: () => Navigator.of(context).pop(type),
            ),
        ],
      ),
    );
  }
}

/// Sorts the bank in the chosen order. The order last used is ticked and
/// remembered, so the menu opens on the player's usual choice.
class _SortMenu extends StatefulWidget {
  const _SortMenu();

  /// Where the last sort order is remembered.
  static const preferenceKey = 'bankSortOrder';

  @override
  State<_SortMenu> createState() => _SortMenuState();
}

class _SortMenuState extends State<_SortMenu> {
  late BankSortOrder _order =
      uiPreferences.getEnum(_SortMenu.preferenceKey, BankSortOrder.values) ??
      BankSortOrder.standard;

  void _sort(BankSortOrder order) {
    setState(() => _order = order);
    uiPreferences.setEnum(_SortMenu.preferenceKey, order);
    context.dispatch(SortInventoryAction(order));
  }

  @override
  Widget build(BuildContext context) {
    // One tap sorts by the remembered order; the arrow picks another.
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          icon: const Icon(Icons.sort),
          tooltip: 'Sort: ${_order.label}',
          onPressed: () => _sort(_order),
        ),
        PopupMenuButton<BankSortOrder>(
          icon: const Icon(Icons.arrow_drop_down),
          tooltip: 'Sort order',
          initialValue: _order,
          onSelected: _sort,
          itemBuilder: (_) => [
            for (final order in BankSortOrder.values)
              CheckedPopupMenuItem(
                value: order,
                checked: order == _order,
                child: Text(order.label),
              ),
          ],
        ),
      ],
    );
  }
}

/// Asks for a tab's name, starting from its current one. Pops the text
/// entered; a blank name clears it.
class _RenameTabDialog extends StatefulWidget {
  const _RenameTabDialog({required this.initialName});

  final String? initialName;

  @override
  State<_RenameTabDialog> createState() => _RenameTabDialogState();
}

class _RenameTabDialogState extends State<_RenameTabDialog> {
  late final _controller = TextEditingController(text: widget.initialName);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() => Navigator.of(context).pop(_controller.text);

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Rename tab'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: BankTabs.maxNameLength,
        decoration: const InputDecoration(
          hintText: 'Blank shows the tab number',
        ),
        onSubmitted: (_) => _save(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}

/// Picks a tab's icon from the items in it, or goes back to showing its
/// first item (Melvor's tab icon dropdown).
class _TabIconSheet extends StatelessWidget {
  const _TabIconSheet({required this.items, required this.current});

  final List<Item> items;
  final MelvorId? current;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Tab icon', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.restart_alt),
              title: const Text('First item in the tab'),
              selected: current == null,
              onTap: () => Navigator.of(context).pop((item: null)),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final item in items)
                  IconButton(
                    tooltip: item.name,
                    isSelected: item.id == current,
                    style: IconButton.styleFrom(
                      backgroundColor: item.id == current
                          ? Style.selectedColor
                          : null,
                    ),
                    icon: ItemImage(item: item),
                    onPressed: () => Navigator.of(context).pop((item: item)),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TabPickerSheet extends StatelessWidget {
  const _TabPickerSheet({required this.tabs});

  final BankTabs tabs;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          const ListTile(title: Text('Move to tab')),
          for (var i = 0; i < tabs.tabCount; i++)
            ListTile(
              leading: switch (context.state.bankTabIcon(i)) {
                final item? => ItemImage(item: item, size: 24),
                null => null,
              },
              title: Text(tabs.nameOf(i) ?? 'Tab ${i + 1}'),
              enabled: i != tabs.selectedTab,
              onTap: () => Navigator.of(context).pop(i),
            ),
        ],
      ),
    );
  }
}

/// What the player has done with an item over the whole save (Melvor's
/// item stats): only the counters above zero, so an item never sold or
/// eaten shows nothing.
class ItemHistory extends StatelessWidget {
  const ItemHistory({required this.itemId, super.key});

  final MelvorId itemId;

  static String _label(ItemStat stat) => switch (stat) {
    ItemStat.timesSold => 'Sold',
    ItemStat.gpFromSale => 'GP from sales',
    ItemStat.timesEaten => 'Eaten',
    ItemStat.healedFor => 'HP healed',
    ItemStat.timesOpened => 'Opened',
    ItemStat.timesBuried => 'Buried',
    ItemStat.lostToDeath => 'Lost to death',
  };

  @override
  Widget build(BuildContext context) {
    final stats = context.state.statistics;
    final lines = [
      for (final stat in ItemStat.values)
        if (stats.itemStat(itemId, stat) case final value when value > 0)
          (stat, value),
    ];
    if (lines.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('History', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          for (final (stat, value) in lines)
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(_label(stat)),
                Text(
                  preciseNumberString(value),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
