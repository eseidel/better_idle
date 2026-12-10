import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:ui/src/widgets/bank_filter.dart';

import '../helpers/ui_harness.dart';

/// Bank filter chips narrow the grid in one tap and are remembered (#895).
void main() {
  GlobalState mixedBank(UiTester t) {
    final items = t.registries.items;
    return t.state(
      inventory: Inventory.fromItems(items, [
        ItemStack(items.byName('Bronze Sword'), count: 1),
        ItemStack(items.byName('Lobster'), count: 3),
        ItemStack(items.byName('Normal Logs'), count: 10),
      ]),
    );
  }

  testScreen('a chip narrows the bank and is remembered', (t) async {
    await t.pumpRoute('/bank', mixedBank(t));
    // Only kinds that are banked get a chip.
    expect(find.text('Potions'), findsNothing);

    await t.tap(find.text('Food'));
    expect(find.byTooltip('Lobster'), findsOneWidget);
    expect(find.byTooltip('Bronze Sword'), findsNothing);
    expect(find.byTooltip('Normal Logs'), findsNothing);

    await t.goTo('/woodcutting');
    await t.goTo('/bank');
    expect(find.byTooltip('Lobster'), findsOneWidget);
    expect(find.byTooltip('Normal Logs'), findsNothing);

    await t.tap(find.text('All'));
    expect(find.byTooltip('Normal Logs'), findsOneWidget);
    expect(find.byTooltip('Bronze Sword'), findsOneWidget);
  });

  testScreen('every item falls under one filter', (t) async {
    final items = t.registries.items;
    for (final item in items.all) {
      final kinds = BankFilter.values
          .where((f) => f != BankFilter.all && f.matches(item))
          .toList();
      expect(kinds, hasLength(1), reason: item.name);
    }
    expect(BankFilter.gear.matches(items.byName('Bronze Sword')), isTrue);
    expect(BankFilter.runes.matches(items.byName('Air Rune')), isTrue);
    expect(BankFilter.materials.matches(items.byName('Normal Logs')), isTrue);
  });

  testScreen('an expansion chip narrows the bank, and a second tap clears '
      'it', (t) async {
    final items = t.registries.items;
    final logs = items.byName('Normal Logs');
    final herald = items.all.firstWhere(
      (i) => i.id.namespace == Expansion.throneOfTheHerald.namespace,
    );
    expect(BankSource.of(herald), BankSource.throneOfTheHerald);
    expect(BankSource.of(logs), BankSource.baseGame);
    final state = t.state(
      inventory: Inventory.fromItems(items, [
        ItemStack(logs, count: 10),
        ItemStack(herald, count: 1),
      ]),
    );
    await t.pumpRoute('/bank', state);
    // Only sources with banked items get a chip.
    expect(find.text('Into the Abyss'), findsNothing);

    await t.tap(find.text('Throne of the Herald'));
    expect(find.byTooltip(herald.name), findsOneWidget);
    expect(find.byTooltip(logs.name), findsNothing);

    await t.goTo('/woodcutting');
    await t.goTo('/bank');
    expect(find.byTooltip(logs.name), findsNothing);

    await t.tap(find.text('Throne of the Herald'));
    expect(find.byTooltip(logs.name), findsOneWidget);
    expect(find.byTooltip(herald.name), findsOneWidget);
  }, expansions: {Expansion.throneOfTheHerald});

  testScreen('no expansion chips for a base-game bank', (t) async {
    await t.pumpRoute('/bank', mixedBank(t));
    expect(find.text('Base game'), findsNothing);
  });

  // Melvor Bank.shouldShowBasedOnFilter's stat checks, inverted: a chip
  // shows the items that have the stat.
  testScreen('stat chips find gear by what it gives, and are remembered', (
    t,
  ) async {
    final items = t.registries.items;
    final sword = items.byName('Bronze Sword');
    final platebody = items.byName('(G) Steel Platebody');
    final ring = items.byName('Pirates Lost Ring');
    final lobster = items.byName('Lobster');
    expect(BankStat.normalDamage.matches(sword), isTrue);
    expect(BankStat.normalDamage.matches(platebody), isFalse);
    expect(BankStat.damageReduction.matches(platebody), isTrue);
    expect(BankStat.skillXp.matches(ring), isTrue);
    expect(BankStat.skillXp.matches(lobster), isFalse);
    final state = t.state(
      inventory: Inventory.fromItems(items, [
        ItemStack(sword, count: 1),
        ItemStack(platebody, count: 1),
        ItemStack(ring, count: 1),
        ItemStack(lobster, count: 1),
      ]),
    );
    await t.pumpRoute('/bank', state);
    // Only stats some banked item has get a chip.
    expect(find.text('Abyssal XP'), findsNothing);

    await t.tap(find.text('Skill XP'));
    expect(find.byTooltip(ring.name), findsOneWidget);
    expect(find.byTooltip(sword.name), findsNothing);
    expect(find.byTooltip(lobster.name), findsNothing);

    await t.goTo('/woodcutting');
    await t.goTo('/bank');
    expect(find.byTooltip(sword.name), findsNothing);

    await t.tap(find.text('Damage reduction'));
    expect(find.byTooltip(platebody.name), findsOneWidget);
    expect(find.byTooltip(ring.name), findsNothing);

    await t.tap(find.text('Damage reduction'));
    expect(find.byTooltip(lobster.name), findsOneWidget);
    expect(find.byTooltip(sword.name), findsOneWidget);
  });
}
