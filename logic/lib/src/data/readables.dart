import 'package:logic/src/data/items.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:meta/meta.dart';

/// What the player sees on reading an item such as a lore book or a message in
/// a bottle.
@immutable
class ReadableContent {
  const ReadableContent({
    required this.title,
    required this.paragraphs,
    this.unlockNote,
  });

  final String title;

  /// The text, one entry per paragraph.
  final List<String> paragraphs;

  /// What reading the item unlocks ("Secret Fishing Area Unlocked").
  final String? unlockNote;
}

/// The text of every readable item.
///
/// The words themselves are not in the game data files: they live in Melvor's
/// language file, keyed by strings that its JS assembles (see lore.js,
/// constants.js `LORE` and the `Swal` templates). [parseReadables] does that
/// assembly once, at load.
@immutable
class ReadableRegistry {
  const ReadableRegistry(this._content);

  const ReadableRegistry.empty() : _content = const {};

  final Map<MelvorId, ReadableContent> _content;

  /// The text of [itemId], or null if the item has none (or is not readable).
  ReadableContent? contentFor(MelvorId itemId) => _content[itemId];

  /// Items that have text.
  Iterable<MelvorId> get itemIds => _content.keys;
}

/// Index of each lore book's paragraphs in the `LORE_PARAGRAPH_<index>_<n>`
/// language keys. This is the book's position in `Lore.LORE` in Melvor's
/// constants.js; entries 1 to 4 are old god tales that have no item.
const Map<String, int> _loreParagraphIndex = {
  'Futures_Prophecy': 0,
  'Unknown_Evil': 5,
  'New_Dawn': 6,
  'Beginning_Of_The_End': 7,
  'Impending_Darkness': 8,
  'Book1': 9,
  'Book2': 10,
  'Book3': 11,
  'Book4': 12,
  'Book5': 13,
  'Book6': 14,
  'Book7a': 15,
  'Book7b': 16,
  'Book8': 17,
  'Book9': 18,
  'Book10': 19,
};

final RegExp _clueScroll = RegExp(r'^Clue_Scroll_(\d+)$');

final RegExp _melantisClue = RegExp(r'^Melantis_Clue_(\d+)$');

/// The paragraphs of a language string written as HTML: one per `<p>`,
/// `<br>` as a line break, other tags dropped.
List<String> _htmlParagraphs(String html) => [
  for (final paragraph in html.split('</p>'))
    if (paragraph
            .replaceAll(RegExp('<br ?/?>'), '\n')
            .replaceAll(RegExp('<[^>]*>'), '')
            .trim()
        case final text when text.isNotEmpty)
      text,
];

/// Builds the readable text for every readable item in [items] from the
/// language file strings [strings].
ReadableRegistry parseReadables(
  Iterable<Item> items,
  Map<String, String> strings,
) {
  String? lookup(String key) => strings[key];

  List<String> paragraphsWithPrefix(String prefix) {
    final paragraphs = <String>[];
    for (var i = 0; ; i++) {
      final text = lookup('$prefix$i');
      if (text == null) return paragraphs;
      paragraphs.add(text);
    }
  }

  ReadableContent? contentFor(Item item) {
    final localId = item.id.localId;
    final loreIndex = _loreParagraphIndex[localId];
    if (loreIndex != null) {
      final title = lookup('LORE_TITLE_$localId');
      final paragraphs = paragraphsWithPrefix('LORE_PARAGRAPH_${loreIndex}_');
      if (title == null || paragraphs.isEmpty) return null;
      return ReadableContent(title: title, paragraphs: paragraphs);
    }
    switch (localId) {
      case 'Message_In_A_Bottle':
        final text = lookup('MISC_STRING_MESSAGE_IN_BOTTLE_TEXT');
        if (text == null) return null;
        return ReadableContent(
          title: lookup('MISC_STRING_MESSAGE_IN_BOTTLE_TITLE') ?? item.name,
          paragraphs: [text],
          unlockNote: lookup('MISC_STRING_MESSAGE_IN_BOTTLE_UNLOCK'),
        );
      case 'Merchants_Permit':
        final paragraphs = paragraphsWithPrefix(
          'MISC_STRING_MERCHANTS_PERMIT_TEXT_',
        );
        if (paragraphs.isEmpty) return null;
        return ReadableContent(
          title: item.name,
          paragraphs: paragraphs,
          unlockNote: lookup('MISC_STRING_MERCHANTS_PERMIT_UNLOCK'),
        );
    }
    final clue = _clueScroll.firstMatch(localId);
    if (clue != null) {
      final text = lookup('BIRTHDAY_EVENT_2023_CLUE_SCROLL_${clue.group(1)}');
      if (text == null) return null;
      return ReadableContent(title: item.name, paragraphs: [text]);
    }
    // Atlas of Discovery's clues show the `Melantis_Clue_N_Swal_Content`
    // template: a letter or poem, or a sketch with its caption and alt
    // text, which stands in for the picture here.
    final melantis = _melantisClue.firstMatch(localId);
    if (melantis != null) {
      final key = 'MELANTIS_CLUE_${melantis.group(1)}';
      final text = lookup('${key}_TEXT');
      if (text == null) return null;
      final sketch = lookup('${key}_ALT_TEXT');
      return ReadableContent(
        title: item.name,
        paragraphs: [..._htmlParagraphs(text), ?sketch],
      );
    }
    return null;
  }

  final content = <MelvorId, ReadableContent>{};
  for (final item in items) {
    if (!item.isReadable) continue;
    final readable = contentFor(item);
    if (readable != null) content[item.id] = readable;
  }
  return ReadableRegistry(content);
}
