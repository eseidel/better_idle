import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

// The text comes from Melvor's language file, keyed the way lore.js and
// constants.js (`Lore.LORE`) assemble it.

void main() {
  setUpAll(loadTestRegistries);

  ReadableContent? content(String id) =>
      testRegistries.readables.contentFor(MelvorId(id));

  test('lore books carry their title and every paragraph', () {
    final book = content('melvorF:Unknown_Evil')!;
    expect(book.title, 'The First Hero and an Unknown Evil');
    expect(book.paragraphs, hasLength(17));
    expect(book.paragraphs.every((p) => p.isNotEmpty), isTrue);
  });

  test('every lore book readable item has text', () {
    for (final id in [
      'melvorD:Futures_Prophecy',
      'melvorF:New_Dawn',
      'melvorF:Beginning_Of_The_End',
      'melvorF:Impending_Darkness',
    ]) {
      expect(content(id), isNotNull, reason: id);
    }
  });

  test('a lore book title matches the item name', () {
    for (final id in testRegistries.readables.itemIds) {
      final item = testRegistries.items.byId(id);
      // Only lore books are named after their text; the others reuse
      // the item name or a bespoke title.
      if (item.type == 'Special' && item.category == 'Misc') {
        expect(content(id.fullId)!.title, item.name, reason: id.fullId);
      }
    }
  });

  test('the message in a bottle says what it unlocks', () {
    final message = content('melvorD:Message_In_A_Bottle')!;
    expect(message.title, 'A Forgotten Past');
    expect(message.paragraphs.single, contains('Jealousy'));
    expect(message.unlockNote, 'Secret Fishing Area Unlocked');
  });

  test("the merchant's permit has both lines and its unlock", () {
    final permit = content('melvorF:Merchants_Permit')!;
    expect(permit.paragraphs, hasLength(2));
    expect(permit.unlockNote, contains('Skilling Gloves'));
  });

  test('clue scrolls map to their numbered text', () {
    final clue = content('melvorF:Clue_Scroll_6')!;
    expect(clue.title, 'Clue Scroll #6');
    expect(clue.paragraphs.single, contains('observant'));
  });

  test('Melantis clues carry their letter, poem or sketch', () async {
    // Each clue's swalData shows Melantis_Clue_N_Swal_Content, built from
    // MELANTIS_CLUE_N_TEXT (and _ALT_TEXT for a sketch).
    final aod = await loadCachedRegistries(
      expansions: {Expansion.atlasOfDiscovery},
    );
    ReadableContent clue(int n) =>
        aod.readables.contentFor(MelvorId('melvorAoD:Melantis_Clue_$n'))!;
    final letter = clue(1);
    expect(
      letter.title,
      aod.items.byId(const MelvorId('melvorAoD:Melantis_Clue_1')).name,
    );
    expect(letter.paragraphs.first, 'My Dearest Colleague,');
    expect(letter.paragraphs.join(), isNot(contains('<')));
    expect(clue(2).paragraphs, hasLength(2));
    expect(clue(3).paragraphs.last, contains('1, 15'));
    expect(clue(4).paragraphs.first, startsWith('Beneath the swirling abyss'));
    expect(clue(4).paragraphs.first, contains('\n'));
  });

  test('items that are not readable have no text', () {
    expect(content('melvorD:Normal_Logs'), isNull);
  });

  test('without the language file nothing has text', () {
    final registry = parseReadables(testItems.all, const {});
    expect(registry.itemIds, isEmpty);
    expect(registry.loreBooks, isEmpty);
  });

  // lore.js Lore.registerLore and LoreBook: each data file's `lore` books,
  // unlocked by their unlockRequirements.
  group('lore books', () {
    late Registries throne;
    setUpAll(() async {
      throne = await loadCachedRegistries(
        expansions: {Expansion.throneOfTheHerald},
      );
    });

    test('the base game has its five, Throne of the Herald adds eleven', () {
      expect(testRegistries.readables.loreBooks.map((b) => b.id.localId), [
        'Futures_Prophecy',
        'Unknown_Evil',
        'New_Dawn',
        'Beginning_Of_The_End',
        'Impending_Darkness',
      ]);
      final books = throne.readables.loreBooks;
      expect(books, hasLength(16));
      expect(books.where((b) => b.isThroneOfTheHerald), hasLength(11));
      final book1 = throne.readables.loreBook(
        const MelvorId('melvorTotH:Book1'),
      )!;
      expect(book1.title, 'Book I');
      expect(book1.content.paragraphs, isNotEmpty);
      expect(book1.media, 'assets/media/main/Book1.png');
    });

    test('a book unlocks with its dungeon completion', () {
      const id = MelvorId('melvorTotH:Book1');
      final book = throne.readables.loreBook(id)!;
      final fresh = GlobalState.test(throne);
      expect(book.isUnlockedIn(fresh), isFalse);
      expect(book.unmetIn(fresh), hasLength(1));
      expect(() => fresh.readLoreBook(id), throwsStateError);

      final cleared = GlobalState.test(
        throne,
        dungeonCompletions: {const MelvorId('melvorF:Impending_Darkness'): 1},
      );
      expect(book.isUnlockedIn(cleared), isTrue);
      expect(cleared.unreadLoreBooks.map((b) => b.id), contains(id));

      final read = cleared.readLoreBook(id);
      expect(read.readLoreBooks, {id});
      expect(read.unreadLoreBooks.map((b) => b.id), isNot(contains(id)));
      // Read books survive a save.
      final reloaded = GlobalState.fromJson(throne, read.toJson());
      expect(reloaded.readLoreBooks, {id});
    });

    test('Book II unlocks with the Labyrinth Solution purchase', () {
      final book = throne.readables.loreBook(
        const MelvorId('melvorTotH:Book2'),
      )!;
      expect(book.unlockRequirements.single, isA<ShopPurchaseRequirement>());
    });
  });
}
