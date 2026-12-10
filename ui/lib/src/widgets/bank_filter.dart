import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';

/// Kinds of item the bank can be narrowed to (#895). Melvor's bank filters
/// are settings toggles; here they are one-tap chips above the grid.
enum BankFilter {
  all('All'),
  gear('Gear'),
  food('Food'),
  potions('Potions'),
  runes('Runes'),
  openable('Openable'),
  materials('Materials');

  const BankFilter(this.label);

  final String label;

  /// Where the chosen filter is remembered.
  static const preferenceKey = 'bankFilter';

  /// Whether [item] shows under this filter. Every item falls under exactly
  /// one filter besides [all]; what no other filter claims is a material.
  bool matches(Item item) => this == all || _kindOf(item) == this;

  static BankFilter _kindOf(Item item) {
    if (item.isConsumable) return food;
    if (item.isPotion) return potions;
    if (item.itemType == 'Rune') return runes;
    if (item.isOpenable) return openable;
    if (item.isEquippable) return gear;
    return materials;
  }
}

/// A row of chips, one per [BankFilter] that has items in [stacks], plus
/// All. Hidden when only one kind of item is banked.
class BankFilterChips extends StatelessWidget {
  const BankFilterChips({
    required this.stacks,
    required this.selected,
    required this.onSelected,
    super.key,
  });

  /// The stacks the filters would narrow, to hide filters with nothing in
  /// them.
  final List<ItemStack> stacks;
  final BankFilter selected;
  final ValueChanged<BankFilter> onSelected;

  @override
  Widget build(BuildContext context) {
    final present = {for (final s in stacks) BankFilter._kindOf(s.item)};
    final filters = [
      for (final filter in BankFilter.values)
        if (filter == BankFilter.all ||
            filter == selected ||
            present.contains(filter))
          filter,
    ];
    if (filters.length <= 2 && selected == BankFilter.all) {
      return const SizedBox.shrink();
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          for (final filter in filters)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(filter.label),
                selected: filter == selected,
                onSelected: (_) => onSelected(filter),
              ),
            ),
        ],
      ),
    );
  }
}
