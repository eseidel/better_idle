import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/services/game_persist.dart';
import 'package:ui/src/services/logger.dart';
import 'package:ui/src/widgets/game_mode_widgets.dart' show NewGameChoice;

/// Metadata about all save slots.
class SaveSlotMeta {
  SaveSlotMeta({
    required this.activeSlot,
    required this.slots,
    this.newGameExpansions = const {},
  });

  factory SaveSlotMeta.fromJson(Map<String, dynamic> json) {
    final slotsJson = json['slots'] as Map<String, dynamic>? ?? {};
    final slots = <int, SlotInfo>{};
    for (final entry in slotsJson.entries) {
      final index = int.tryParse(entry.key);
      if (index != null && entry.value is Map<String, dynamic>) {
        slots[index] = SlotInfo.fromJson(entry.value as Map<String, dynamic>);
      }
    }
    return SaveSlotMeta(
      activeSlot: json['activeSlot'] as int? ?? 0,
      slots: slots,
      newGameExpansions: {
        for (final id in json['newGameExpansions'] as List<dynamic>? ?? [])
          Expansion.fromJson(id as String),
      },
    );
  }

  factory SaveSlotMeta.empty() => SaveSlotMeta(activeSlot: 0, slots: {});

  final int activeSlot;
  final Map<int, SlotInfo> slots;

  /// The expansions the player last chose for a new game, offered again
  /// next time.
  final Set<Expansion> newGameExpansions;

  Map<String, dynamic> toJson() => {
    'activeSlot': activeSlot,
    'slots': {
      for (final e in slots.entries) e.key.toString(): e.value.toJson(),
    },
    if (newGameExpansions.isNotEmpty)
      'newGameExpansions': [
        for (final expansion in Expansion.values)
          if (newGameExpansions.contains(expansion)) expansion.toJson(),
      ],
  };

  SaveSlotMeta copyWith({
    int? activeSlot,
    Map<int, SlotInfo>? slots,
    Set<Expansion>? newGameExpansions,
  }) {
    return SaveSlotMeta(
      activeSlot: activeSlot ?? this.activeSlot,
      slots: slots ?? this.slots,
      newGameExpansions: newGameExpansions ?? this.newGameExpansions,
    );
  }
}

/// Information about a single save slot.
class SlotInfo {
  SlotInfo({
    required this.isEmpty,
    this.lastPlayed,
    this.gameModeId,
    this.isGameOver = false,
    this.expansions = const {},
  });

  /// Describes a slot holding [state].
  factory SlotInfo.forState(GlobalState state) => SlotInfo(
    isEmpty: false,
    lastPlayed: DateTime.timestamp(),
    gameModeId: state.gameMode.id,
    isGameOver: state.isGameOver,
    expansions: state.registries.expansions,
  );

  factory SlotInfo.fromJson(Map<String, dynamic> json) {
    final lastPlayedStr = json['lastPlayed'] as String?;
    final gameModeStr = json['gameMode'] as String?;
    return SlotInfo(
      isEmpty: json['isEmpty'] as bool? ?? true,
      lastPlayed: lastPlayedStr != null ? DateTime.parse(lastPlayedStr) : null,
      gameModeId: gameModeStr != null ? MelvorId.fromJson(gameModeStr) : null,
      isGameOver: json['isGameOver'] as bool? ?? false,
      expansions: {
        for (final id in json['expansions'] as List<dynamic>? ?? const [])
          Expansion.fromJson(id as String),
      },
    );
  }

  final bool isEmpty;
  final DateTime? lastPlayed;

  /// The slot's game mode, or null for saves last written before modes
  /// existed (which are Standard).
  final MelvorId? gameModeId;

  /// Whether the slot's permadeath character has died.
  final bool isGameOver;

  /// The expansions the slot's save plays.
  final Set<Expansion> expansions;

  Map<String, dynamic> toJson() => {
    'isEmpty': isEmpty,
    if (lastPlayed != null) 'lastPlayed': lastPlayed!.toIso8601String(),
    if (gameModeId != null) 'gameMode': gameModeId!.toJson(),
    if (isGameOver) 'isGameOver': true,
    if (expansions.isNotEmpty)
      'expansions': [
        for (final expansion in Expansion.values)
          if (expansions.contains(expansion)) expansion.toJson(),
      ],
  };
}

/// Number of available save slots.
const int saveSlotCount = 3;

/// Service for managing save slot metadata.
class SaveSlotService {
  SaveSlotService._();

  static final GamePersist _metaPersist = createGamePersist('melvor_meta');

  /// Load save slot metadata.
  static Future<SaveSlotMeta> loadMeta() async {
    try {
      final json = await _metaPersist.loadJson() as Map<String, dynamic>?;
      if (json == null) {
        return SaveSlotMeta.empty();
      }
      return SaveSlotMeta.fromJson(json);
    } on Object catch (e, stackTrace) {
      logger.err('Failed to load meta: $e, stackTrace: $stackTrace');
      return SaveSlotMeta.empty();
    }
  }

  /// Save slot metadata.
  static Future<void> saveMeta(SaveSlotMeta meta) async {
    await _metaPersist.saveJson(meta.toJson());
  }

  /// Migrate old single-save format to slot 0 if needed.
  static Future<void> migrateIfNeeded() async {
    // Check if meta already exists (already migrated)
    final metaJson = await _metaPersist.loadJson();
    if (metaJson != null) {
      return; // Already migrated
    }

    // Check for old-style save
    final oldPersist = createGamePersist('better_idle');
    final oldData = await oldPersist.loadJson();

    if (oldData != null) {
      // Migrate to slot 0
      final slot0Persist = createGamePersist('melvor_slot_0');
      await slot0Persist.saveJson(oldData);

      // Create meta with slot 0 active
      final meta = SaveSlotMeta(
        activeSlot: 0,
        slots: {0: SlotInfo(isEmpty: false, lastPlayed: DateTime.timestamp())},
      );
      await saveMeta(meta);

      // Delete old storage
      await oldPersist.delete();
      logger.info('Migrated existing save to slot 0');
    } else {
      // No existing save - create empty meta
      await saveMeta(SaveSlotMeta.empty());
    }
  }

  /// Delete a specific slot's data.
  static Future<void> deleteSlot(int slot) async {
    final slotPersist = createGamePersist('melvor_slot_$slot');
    await slotPersist.delete();

    // Update meta
    final meta = await loadMeta();
    final newSlots = Map<int, SlotInfo>.from(meta.slots);
    newSlots[slot] = SlotInfo(isEmpty: true);
    await saveMeta(meta.copyWith(slots: newSlots));
  }
}

/// Provides access to save slot management functions.
class SaveSlotManager extends InheritedWidget {
  const SaveSlotManager({
    required this.activeSlot,
    required this.switchSlot,
    required this.deleteSlot,
    required this.startNewGame,
    required this.enableExpansion,
    required super.child,
    super.key,
  });

  final int activeSlot;
  final Future<void> Function(int slot) switchSlot;
  final Future<void> Function(int slot) deleteSlot;

  /// Erases a slot (if it held a save), makes it active, and starts a new
  /// game there with the chosen mode and expansions.
  final Future<void> Function(int slot, NewGameChoice choice) startNewGame;

  /// Turns an expansion on for the save in a slot, for good.
  final Future<void> Function(int slot, Expansion expansion) enableExpansion;

  static SaveSlotManager? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<SaveSlotManager>();
  }

  static SaveSlotManager of(BuildContext context) {
    final manager = maybeOf(context);
    assert(manager != null, 'No SaveSlotManager found in context');
    return manager!;
  }

  @override
  bool updateShouldNotify(SaveSlotManager oldWidget) {
    return activeSlot != oldWidget.activeSlot;
  }
}
