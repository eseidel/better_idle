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
  });
}
