import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/style.dart';

final RegExp _tags = RegExp(
  r'<br\s*/?>|<span class="text-warning">|</span>|<[^>]*>',
  caseSensitive: false,
);

/// A description from the game data as text: `<br>` breaks the line,
/// `<span class="text-warning">` (not always closed) is highlighted, and any
/// other tag is dropped.
InlineSpan descriptionSpan(String description) {
  const warning = TextStyle(color: Style.warningColor);
  final spans = <InlineSpan>[];
  var highlighted = false;
  var end = 0;
  void add(String text) {
    if (text.isEmpty) return;
    spans.add(TextSpan(text: text, style: highlighted ? warning : null));
  }

  for (final match in _tags.allMatches(description)) {
    add(description.substring(end, match.start));
    end = match.end;
    final tag = match.group(0)!.toLowerCase();
    if (tag.startsWith('<br')) {
      add('\n');
    } else if (tag.contains('text-warning')) {
      highlighted = true;
    } else if (tag == '</span>') {
      highlighted = false;
    }
  }
  add(description.substring(end));
  return TextSpan(children: spans);
}
