import 'dart:async';

import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/services/display_settings.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/game_scaffold.dart';
import 'package:ui/src/widgets/skill_image.dart';
import 'package:ui/src/widgets/style.dart';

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
    final (current, skill, media, log) = context.select(
      (state) => (
        state.activityLabel,
        state.activityIconSkill,
        state.activityMedia,
        state.activityLog,
      ),
    );
    final now = DateTime.timestamp();
    final entries = log.newestFirst.toList();
    return GameScaffold(
      title: const Text('Activity Log'),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                _Images(
                  icon: Icon(
                    current == null ? Icons.pause_circle : Icons.play_circle,
                    color: current == null ? null : Style.successColor,
                  ),
                  skill: skill,
                  media: media,
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Currently'),
                      Text(
                        current ?? 'Idle',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: entries.isEmpty
                ? const Center(child: Text('No activity yet'))
                : ListView.builder(
                    itemCount: entries.length,
                    itemBuilder: (context, index) =>
                        _EntryRow(entry: entries[index], now: now),
                  ),
          ),
        ],
      ),
    );
  }
}

/// One thing that happened. The images line up down the page, so it can be
/// scanned without reading.
class _EntryRow extends StatelessWidget {
  const _EntryRow({required this.entry, required this.now});

  final ActivityLogEntry entry;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final reason = entry.reason;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(
        children: [
          _Images(
            icon: _kindIcon(entry.kind),
            skill: entry.skill,
            media: entry.media,
          ),
          Expanded(
            // What it cost and why it stopped follow the text, or go under
            // it on a phone.
            child: Wrap(
              spacing: 12,
              runSpacing: 2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(entry.message),
                for (final amount in entry.amounts) _Amount(amount: amount),
                if (reason != null) _Reason(reason: reason),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            timeAgo(entry.time, now: now),
            style: const TextStyle(
              fontSize: 12,
              color: Style.textColorSecondary,
            ),
          ),
        ],
      ),
    );
  }

  static Widget _kindIcon(ActivityLogKind? kind) {
    final (icon, color) = switch (kind) {
      ActivityLogKind.started => (Icons.play_arrow, Style.successColor),
      ActivityLogKind.stopped => (Icons.stop, Style.textColorSecondary),
      ActivityLogKind.fled => (Icons.directions_run, Style.warningColor),
      ActivityLogKind.equipped => (Icons.shield, Style.selectedColor),
      ActivityLogKind.unequipped => (
        Icons.shield_outlined,
        Style.textColorSecondary,
      ),
      ActivityLogKind.bought => (Icons.shopping_cart, Style.selectedColor),
      ActivityLogKind.sold => (Icons.sell, Style.successColor),
      ActivityLogKind.equipmentSet => (Icons.swap_horiz, Style.selectedColor),
      ActivityLogKind.potion => (Icons.local_drink, Style.selectedColor),
      ActivityLogKind.slayerTask => (Icons.assignment, Style.selectedColor),
      ActivityLogKind.exploring => (Icons.explore, Style.selectedColor),
      ActivityLogKind.discovered => (Icons.place, Style.successColor),
      null => (Icons.info_outline, Style.textColorSecondary),
    };
    return Icon(icon, color: color, size: 20);
  }
}

/// What happened, the skill and the thing it was about, each in its own
/// column whether or not there is an image.
class _Images extends StatelessWidget {
  const _Images({required this.icon, required this.skill, required this.media});

  final Widget icon;
  final Skill? skill;
  final String? media;

  @override
  Widget build(BuildContext context) {
    final skill = this.skill;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(width: 32, child: Center(child: icon)),
        SizedBox(
          width: 32,
          child: skill == null
              ? null
              : Center(child: SkillImage(skill: skill, size: 24)),
        ),
        SizedBox(
          width: 36,
          child: media == null
              ? null
              : Center(child: CachedImage(assetPath: media, size: 28)),
        ),
        const SizedBox(width: 8),
      ],
    );
  }
}

class _Amount extends StatelessWidget {
  const _Amount({required this.amount});

  final ActivityLogAmount amount;

  @override
  Widget build(BuildContext context) {
    final gained = amount.count > 0;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        CachedImage(assetPath: amount.media, size: 16),
        Text(
          '${gained ? '+' : ''}${formatCount(amount.count)}',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: gained ? Style.successColor : Style.errorColor,
          ),
        ),
      ],
    );
  }
}

/// Why the game stopped.
class _Reason extends StatelessWidget {
  const _Reason({required this.reason});

  final ActionStopReason reason;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = switch (reason) {
      ActionStopReason.stillRunning => (Icons.play_arrow, Style.successColor),
      ActionStopReason.outOfInputs => (
        Icons.production_quantity_limits,
        Style.warningColor,
      ),
      ActionStopReason.inventoryFull => (Icons.inventory_2, Style.warningColor),
      ActionStopReason.playerDied => (Icons.dangerous, Style.errorColor),
      ActionStopReason.slayerTaskComplete ||
      ActionStopReason.sequenceComplete ||
      ActionStopReason.combatEventAreaComplete => (
        Icons.check_circle,
        Style.successColor,
      ),
      ActionStopReason.outOfRunes => (Icons.auto_fix_off, Style.warningColor),
      ActionStopReason.outOfAmmo => (Icons.remove_circle, Style.warningColor),
      ActionStopReason.stunned => (Icons.flash_on, Style.warningColor),
      ActionStopReason.wrongDamageType => (Icons.block, Style.errorColor),
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        Icon(icon, size: 18, color: color),
        Text(stopReasonLabel(reason), style: TextStyle(color: color)),
      ],
    );
  }
}
