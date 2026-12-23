import 'dart:async';

import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/game_scaffold.dart';

/// What the game is doing now, and the player's recent choices and the
/// game's stops (with why), newest first.
///
/// The list always opens at the top, the newest entry, rather than
/// remembering its scroll position: coming back to see what changed is the
/// point of the page.
class ActivityLogPage extends StatefulWidget {
  const ActivityLogPage({super.key});

  @override
  State<ActivityLogPage> createState() => _ActivityLogPageState();
}

class _ActivityLogPageState extends State<ActivityLogPage> {
  /// Rebuilds now and then so the relative times stay current.
  late final Timer _refresh;

  @override
  void initState() {
    super.initState();
    _refresh = Timer.periodic(
      const Duration(seconds: 30),
      (_) => setState(() {}),
    );
  }

  @override
  void dispose() {
    _refresh.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final (current, log) = context.select(
      (state) => (state.activityLabel, state.activityLog),
    );
    final now = DateTime.timestamp();
    final entries = log.newestFirst.toList();
    return GameScaffold(
      title: const Text('Activity Log'),
      body: Column(
        children: [
          ListTile(
            leading: Icon(
              current == null ? Icons.pause_circle : Icons.play_circle,
            ),
            title: const Text('Currently'),
            subtitle: Text(
              current ?? 'Idle',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: entries.isEmpty
                ? const Center(child: Text('No activity yet'))
                : ListView.builder(
                    itemCount: entries.length,
                    itemBuilder: (context, index) {
                      final entry = entries[index];
                      return ListTile(
                        dense: true,
                        title: Text(entry.message),
                        trailing: Text(timeAgo(entry.time, now: now)),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
