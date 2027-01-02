import 'package:go_router/go_router.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/game_scaffold.dart';
import 'package:ui/src/widgets/remembered_view.dart';
import 'package:ui/src/widgets/requirements.dart';
import 'package:ui/src/widgets/style.dart';
import 'package:ui/src/widgets/wide_layout.dart';

/// The Lore page: every lore book, grouped by where it comes from. Unlocked
/// books open in one tap; locked ones say what unlocks them; books not yet
/// opened are marked New.
class LorePage extends StatelessWidget {
  const LorePage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final books = state.registries.readables.loreBooks;
    final base = [
      for (final book in books)
        if (!book.isThroneOfTheHerald) book,
    ];
    final throne = [
      for (final book in books)
        if (book.isThroneOfTheHerald) book,
    ];
    return GameScaffold(
      title: const Text('Lore'),
      body: books.isEmpty
          ? const Center(child: Text('No lore books.'))
          : RememberedScroll(
              preferenceKey: 'loreScroll',
              builder: (context, controller) => ListView(
                controller: controller,
                children: [
                  if (base.isNotEmpty) ...[
                    const _SectionHeader(title: 'Melvor Idle'),
                    TileColumns(
                      children: [
                        for (final book in base) _LoreBookTile(book: book),
                      ],
                    ),
                  ],
                  if (throne.isNotEmpty) ...[
                    const _SectionHeader(title: 'Throne of the Herald'),
                    TileColumns(
                      children: [
                        for (final book in throne) _LoreBookTile(book: book),
                      ],
                    ),
                  ],
                ],
              ),
            ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(title, style: Theme.of(context).textTheme.titleMedium),
    );
  }
}

class _LoreBookTile extends StatelessWidget {
  const _LoreBookTile({required this.book});

  final LoreBook book;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final unlocked = book.isUnlockedIn(state);
    final isNew = unlocked && !state.readLoreBooks.contains(book.id);
    final unmet = book
        .unmetIn(state)
        .map((r) => describeRequirement(r, state.registries))
        .join(', ');
    final subtitle = unlocked ? null : Text('Unlock: $unmet');
    return ListTile(
      leading: Opacity(
        opacity: unlocked ? 1 : 0.4,
        child: CachedImage(assetPath: book.media, size: 40),
      ),
      title: Text(book.title),
      subtitle: subtitle,
      trailing: unlocked
          ? (isNew
                ? const Text(
                    'New',
                    style: TextStyle(
                      color: Style.successColor,
                      fontWeight: FontWeight.bold,
                    ),
                  )
                : const Icon(Icons.chevron_right))
          : const Icon(Icons.lock),
      enabled: unlocked,
      onTap: unlocked ? () => context.go(_bookPath(book)) : null,
    );
  }
}

String _bookPath(LoreBook book) =>
    '/lore/${Uri.encodeComponent(book.id.fullId)}';

/// One lore book, full screen for comfortable reading on a phone. Opening it
/// marks it read, and the reading position is remembered per book.
class LoreBookPage extends StatefulWidget {
  const LoreBookPage({required this.bookId, super.key});

  final MelvorId bookId;

  @override
  State<LoreBookPage> createState() => _LoreBookPageState();
}

class _LoreBookPageState extends State<LoreBookPage> {
  @override
  void initState() {
    super.initState();
    // After the first frame: dispatching rebuilds listeners, which can't
    // happen mid-build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final state = context.state;
      final book = state.registries.readables.loreBook(widget.bookId);
      if (book != null &&
          book.isUnlockedIn(state) &&
          !state.readLoreBooks.contains(book.id)) {
        context.dispatch(ReadLoreBookAction(bookId: book.id));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final book = state.registries.readables.loreBook(widget.bookId);
    if (book == null || !book.isUnlockedIn(state)) {
      return const GameScaffold(
        title: Text('Lore'),
        body: Center(child: Text('This book is locked.')),
      );
    }
    final textTheme = Theme.of(context).textTheme;
    final books = state.registries.readables.loreBooks;
    final index = books.indexOf(book);
    LoreBook? next;
    for (final candidate in books.skip(index + 1)) {
      if (candidate.isUnlockedIn(state)) {
        next = candidate;
        break;
      }
    }
    return GameScaffold(
      title: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            onTap: () => context.go('/lore'),
            child: Text(
              'Lore',
              style: TextStyle(color: Theme.of(context).colorScheme.primary),
            ),
          ),
          const Text(' > '),
          Flexible(child: Text(book.title, overflow: TextOverflow.ellipsis)),
        ],
      ),
      body: RememberedScroll(
        preferenceKey: 'loreScroll:${book.id.fullId}',
        builder: (context, controller) => ListView(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          children: [
            Center(child: CachedImage(assetPath: book.media, size: 64)),
            const SizedBox(height: 12),
            Text(
              book.title,
              style: textTheme.headlineSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            for (final paragraph in book.content.paragraphs)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(
                  paragraph,
                  style: textTheme.bodyLarge?.copyWith(height: 1.5),
                ),
              ),
            if (next case final next?)
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  onPressed: () => context.go(_bookPath(next)),
                  icon: const Icon(Icons.arrow_forward),
                  label: Text('Next: ${next.title}'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
