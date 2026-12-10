import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/game_scaffold.dart';

/// Gameplay toggles: one switch per [GameplaySetting], saved with the game.
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return GameScaffold(
      title: const Text('Settings'),
      body: ListView(
        children: [
          for (final setting in GameplaySetting.values)
            GameplaySettingSwitch(setting: setting),
        ],
      ),
    );
  }
}

/// A switch for one [GameplaySetting], with its description.
class GameplaySettingSwitch extends StatelessWidget {
  const GameplaySettingSwitch({required this.setting, super.key});

  final GameplaySetting setting;

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      title: Text(setting.label),
      subtitle: Text(setting.description),
      value: context.state.settings[setting],
      onChanged: (value) =>
          context.dispatch(SetGameplaySettingAction(setting, value: value)),
    );
  }
}
