import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/style.dart';

/// Shows what a readable item says: its title, its paragraphs and, for items
/// that unlock something, what that is.
Future<void> showReadableDialog(BuildContext context, ReadableContent content) {
  return showDialog<void>(
    context: context,
    builder: (_) => ReadableDialog(content: content),
  );
}

class ReadableDialog extends StatelessWidget {
  const ReadableDialog({required this.content, super.key});

  final ReadableContent content;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return AlertDialog(
      title: Text(content.title),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final paragraph in content.paragraphs)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(paragraph, style: textTheme.bodyMedium),
                ),
              if (content.unlockNote != null)
                Text(
                  content.unlockNote!,
                  style: textTheme.bodyMedium?.copyWith(
                    color: Style.successColor,
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
