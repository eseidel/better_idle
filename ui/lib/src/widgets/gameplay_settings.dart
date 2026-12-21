import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/widgets/context_extensions.dart';

/// The [GameplaySetting]s of [settings] that do anything yet: one behind a
/// shop unlock shows only once the player has it.
List<GameplaySetting> availableGameplaySettings(
  GlobalState state,
  List<GameplaySetting> settings,
) {
  final modifiers = state.createGlobalModifierProvider(
    conditionContext: ConditionContext.empty,
  );
  bool isAvailable(GameplaySetting setting) => switch (setting) {
    GameplaySetting.autoSlayer => modifiers.autoSlayerUnlocked > 0,
    GameplaySetting.autoEquipFood => modifiers.autoEquipFoodUnlocked > 0,
    GameplaySetting.autoSwapFood => modifiers.autoSwapFoodUnlocked > 0,
    GameplaySetting.continueIfBankFull ||
    GameplaySetting.continueThievingOnStun ||
    GameplaySetting.autoRestartDungeon => true,
  };
  return [
    for (final setting in settings)
      if (isAvailable(setting)) setting,
  ];
}

/// A switch for one [GameplaySetting]. Its description is a subtitle, or
/// with [compact] a tooltip.
class GameplaySettingSwitch extends StatelessWidget {
  const GameplaySettingSwitch({
    required this.setting,
    this.compact = false,
    super.key,
  });

  final GameplaySetting setting;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final tile = SwitchListTile(
      title: Text(setting.label),
      subtitle: compact ? null : Text(setting.description),
      dense: compact,
      value: context.state.settings[setting],
      onChanged: (value) =>
          context.dispatch(SetGameplaySettingAction(setting, value: value)),
    );
    return compact ? Tooltip(message: setting.description, child: tile) : tile;
  }
}

/// An app bar button that opens a sheet of the screen's [settings], hidden
/// while none of them is available ([availableGameplaySettings]).
class GameplaySettingsButton extends StatelessWidget {
  const GameplaySettingsButton({required this.settings, super.key});

  final List<GameplaySetting> settings;

  @override
  Widget build(BuildContext context) {
    if (availableGameplaySettings(context.state, settings).isEmpty) {
      return const SizedBox.shrink();
    }
    return IconButton(
      icon: const Icon(Icons.tune),
      tooltip: 'Settings',
      onPressed: () => showModalBottomSheet<void>(
        context: context,
        builder: (_) => _GameplaySettingsSheet(settings: settings),
      ),
    );
  }
}

class _GameplaySettingsSheet extends StatelessWidget {
  const _GameplaySettingsSheet({required this.settings});

  final List<GameplaySetting> settings;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final setting in availableGameplaySettings(
            context.state,
            settings,
          ))
            GameplaySettingSwitch(setting: setting, compact: true),
        ],
      ),
    );
  }
}
