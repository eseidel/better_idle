import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/services/display_settings.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/game_scaffold.dart';
import 'package:ui/src/widgets/onboarding.dart';

/// Gameplay toggles (one switch per [GameplaySetting], saved with the game),
/// then display toggles (per [DisplaySetting], shared by every save).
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
          const Divider(),
          for (final setting in DisplaySetting.values)
            DisplaySettingSwitch(setting: setting),
          const _TipsSwitch(),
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

/// A switch for one [DisplaySetting], with its description.
class DisplaySettingSwitch extends StatefulWidget {
  const DisplaySettingSwitch({required this.setting, super.key});

  final DisplaySetting setting;

  @override
  State<DisplaySettingSwitch> createState() => _DisplaySettingSwitchState();
}

class _DisplaySettingSwitchState extends State<DisplaySettingSwitch> {
  @override
  Widget build(BuildContext context) {
    final setting = widget.setting;
    return SwitchListTile(
      title: Text(setting.label),
      subtitle: Text(setting.description),
      value: setting.isOn,
      onChanged: (value) => setState(() => setting.set(value: value)),
    );
  }
}

/// Turns onboarding tips and the Getting started path on or off. Turning
/// them on shows the dismissed ones again.
class _TipsSwitch extends StatefulWidget {
  const _TipsSwitch();

  @override
  State<_TipsSwitch> createState() => _TipsSwitchState();
}

class _TipsSwitchState extends State<_TipsSwitch> {
  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      title: const Text('Show tips'),
      subtitle: const Text(
        'A short tip the first time you open each screen, and the Getting '
        'started steps on the bank. Turning this on shows dismissed tips '
        'again.',
      ),
      value: OnboardingPreferences.tipsEnabled,
      onChanged: (value) =>
          setState(() => OnboardingPreferences.setTipsEnabled(enabled: value)),
    );
  }
}
