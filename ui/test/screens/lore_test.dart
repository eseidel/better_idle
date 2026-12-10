import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/ui_harness.dart';

const _book1 = MelvorId('melvorTotH:Book1');
const _book2 = MelvorId('melvorTotH:Book2');
const _impendingDarkness = MelvorId('melvorF:Impending_Darkness');

void main() {
  const throne = {Expansion.throneOfTheHerald};

  testScreen('lists the books, locked ones with what unlocks them', (t) async {
    await t.pumpRoute('/lore', GlobalState.test(t.registries));

    expect(find.text('Melvor Idle'), findsOneWidget);
    expect(find.text('Throne of the Herald'), findsOneWidget);
    // Nothing is cleared, so every book is locked.
    expect(find.byIcon(Icons.lock), findsWidgets);
    expect(find.text('New'), findsNothing);
    await t.tester.scrollUntilVisible(find.text('Book I'), 300);
    expect(
      find.textContaining('Unlock: Complete Impending Darkness'),
      findsWidgets,
    );
  }, expansions: throne);

  testScreen('an unlocked book opens in one tap and is marked read', (t) async {
    final state = GlobalState.test(
      t.registries,
      dungeonCompletions: {_impendingDarkness: 1},
    );
    expect(state.unreadLoreBooks.map((b) => b.id), contains(_book1));
    await t.pumpRoute('/lore', state);
    expect(find.text('New'), findsWidgets);

    await t.tester.scrollUntilVisible(find.text('Book I'), 300);
    await t.tap(find.text('Book I'));

    final book = t.registries.readables.loreBook(_book1)!;
    expect(find.text(book.content.paragraphs.first), findsOneWidget);
    expect(t.store.state.readLoreBooks, contains(_book1));
    // Book II is still locked, so there is no next book to offer.
    expect(t.store.state.readLoreBooks, isNot(contains(_book2)));
    expect(find.textContaining('Next: Book II'), findsNothing);
  }, expansions: throne);

  testScreen('a locked book does not open by its address', (t) async {
    await t.pumpRoute(
      '/lore/${Uri.encodeComponent(_book1.fullId)}',
      GlobalState.test(t.registries),
    );
    expect(find.text('This book is locked.'), findsOneWidget);
    expect(t.store.state.readLoreBooks, isEmpty);
  }, expansions: throne);
}
