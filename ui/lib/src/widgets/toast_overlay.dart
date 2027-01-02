import 'dart:async';

import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/services/toast_service.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/flourishes.dart';
import 'package:ui/src/widgets/gain_popup.dart';
import 'package:ui/src/widgets/game_scaffold.dart';
import 'package:ui/src/widgets/pet_found_dialog.dart';
import 'package:ui/src/widgets/router.dart' show navigatorKey;
import 'package:ui/src/widgets/skill_milestone_dialog.dart';
import 'package:ui/src/widgets/style.dart';
import 'package:ui/src/widgets/you_died_dialog.dart';

/// Shows the [ToastService]'s news over the app: gains in a [GainPopup] in the
/// corner, and messages, errors and achievements as bubbles in the middle.
class ToastOverlay extends StatefulWidget {
  const ToastOverlay({required this.child, required this.service, super.key});

  final Widget child;
  final ToastService service;

  @override
  State<ToastOverlay> createState() => _ToastOverlayState();
}

class _ToastOverlayState extends State<ToastOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;
  String? _errorMessage;
  Timer? _hideTimer;
  StreamSubscription<Changes>? _toastSubscription;
  StreamSubscription<Changes>? _actionGainSubscription;
  StreamSubscription<String>? _errorSubscription;
  StreamSubscription<String>? _messageSubscription;
  StreamSubscription<Counts<MelvorId>>? _deathSubscription;
  StreamSubscription<MelvorId>? _petSubscription;
  StreamSubscription<Skill>? _skillMilestoneSubscription;
  StreamSubscription<Achievement>? _achievementSubscription;

  /// Achievements earned while the toast is up, newest last.
  final _achievements = <Achievement>[];

  /// Plain messages shown while the toast is up, without repeats.
  final _messages = <String>{};
  bool _isDeathDialogShowing = false;
  bool _isPetDialogShowing = false;
  final _petQueue = <MelvorId>[];
  bool _isSkillMilestoneDialogShowing = false;
  final _skillMilestoneQueue = <Skill>[];

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
    _opacity = CurvedAnimation(parent: _controller, curve: Curves.easeOut);

    _toastSubscription = widget.service.toastStream.listen(_showFinds);
    _actionGainSubscription = widget.service.actionGainStream.listen(
      _showFinds,
    );
    _errorSubscription = widget.service.errorStream.listen(_showError);
    _messageSubscription = widget.service.messageStream.listen(_showMessage);
    _deathSubscription = widget.service.deathStream.listen(_showDeathDialog);
    _petSubscription = widget.service.petUnlockedStream.listen(
      _showPetFoundDialog,
    );
    _skillMilestoneSubscription = widget.service.skillMilestoneStream.listen(
      _showSkillMilestoneDialog,
    );
    _achievementSubscription = widget.service.achievementStream.listen(
      _showAchievement,
    );
  }

  @override
  void dispose() {
    _toastSubscription?.cancel();
    _actionGainSubscription?.cancel();
    _errorSubscription?.cancel();
    _messageSubscription?.cancel();
    _deathSubscription?.cancel();
    _petSubscription?.cancel();
    _skillMilestoneSubscription?.cancel();
    _achievementSubscription?.cancel();
    _controller.dispose();
    _hideTimer?.cancel();
    super.dispose();
  }

  void _showDeathDialog(Counts<MelvorId> lostOnDeath) {
    if (_isDeathDialogShowing) return;
    // ToastOverlay sits above the Navigator (in MaterialApp.builder),
    // so we must use navigatorKey to get a context below the Navigator.
    final navContext = navigatorKey.currentContext;
    if (navContext == null) return;
    _isDeathDialogShowing = true;

    showDialog<void>(
      context: navContext,
      builder: (context) => YouDiedDialog(
        lostOnDeath: lostOnDeath,
        registries: navContext.state.registries,
      ),
    ).then((_) {
      if (mounted) {
        _isDeathDialogShowing = false;
      }
    });
  }

  void _showPetFoundDialog(MelvorId petId) {
    _petQueue.add(petId);
    _showNextPetDialog();
  }

  void _showNextPetDialog() {
    if (_isPetDialogShowing || _petQueue.isEmpty) return;
    final navContext = navigatorKey.currentContext;
    if (navContext == null) return;
    _isPetDialogShowing = true;

    final petId = _petQueue.removeAt(0);
    final registries = navContext.state.registries;
    final pet = registries.pets.byId(petId);

    showDialog<void>(
      context: navContext,
      builder: (context) => PetFoundDialog(
        pet: pet,
        modifierMetadata: registries.modifierMetadata,
        numberMultiplier: navContext.state.numberMultiplier,
      ),
    ).then((_) {
      if (mounted) {
        _isPetDialogShowing = false;
        _showNextPetDialog();
      }
    });
  }

  void _showSkillMilestoneDialog(Skill skill) {
    _skillMilestoneQueue.add(skill);
    _showNextSkillMilestoneDialog();
  }

  void _showNextSkillMilestoneDialog() {
    if (_isSkillMilestoneDialogShowing || _skillMilestoneQueue.isEmpty) return;
    final navContext = navigatorKey.currentContext;
    if (navContext == null) return;
    _isSkillMilestoneDialogShowing = true;

    final skill = _skillMilestoneQueue.removeAt(0);

    showDialog<void>(
      context: navContext,
      builder: (context) => SkillMilestoneDialog(skill: skill),
    ).then((_) {
      if (mounted) {
        _isSkillMilestoneDialogShowing = false;
        _showNextSkillMilestoneDialog();
      }
    });
  }

  /// Announces the rare finds in [changes].
  void _showFinds(Changes changes) {
    final registries = context.read().registries;
    // Veins located (gem veins, meteorites, starfalls), as Melvor's
    // MENU_TEXT_GEM_VEIN_LOCATED notification.
    for (final MapEntry(key: id, value: hp) in changes.veinHpFound.entries) {
      final rock = registries.mining.byId(id);
      if (rock != null) _showMessage('Vein located: ${rock.name} (+$hp HP)');
    }
    // Ancient Relics (Skill.rollForAncientRelics and level-up unlocks notify
    // in Melvor too).
    for (final id in changes.relicsFound) {
      final relic = registries.ancientRelics.byId(id);
      _showMessage('Ancient Relic found: ${relic.name}');
    }
    // Places discovered while exploring.
    for (final id in changes.placesFound) {
      final poi = registries.cartography.poiById(id);
      if (poi != null) _showMessage('Discovered ${poi.name}');
    }
    // Gear that used its last charge (ItemCharges.removeCharges).
    for (final id in changes.outOfCharges) {
      _showMessage('${registries.items.byId(id).name} ran out of charges');
    }
  }

  void _showAchievement(Achievement achievement) {
    setState(() => _achievements.add(achievement));
    _resetHideTimer();
  }

  void _showMessage(String message) {
    setState(() => _messages.add(message));
    _resetHideTimer();
  }

  void _showError(String message) {
    setState(() {
      _errorMessage = message;
    });
    _resetHideTimer();
  }

  void _resetHideTimer() {
    _controller.forward();
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 2), () {
      _controller.reverse().then((_) {
        if (mounted) {
          setState(() {
            _errorMessage = null;
            _achievements.clear();
            _messages.clear();
          });
        }
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final errorMessage = _errorMessage;
    final media = MediaQuery.of(context);
    final isWide = media.size.width >= sidebarBreakpoint;
    return Stack(
      children: [
        FlightLayer(child: widget.child),
        Positioned(
          left: 0,
          right: 0,
          bottom: 50,
          child: IgnorePointer(
            child: Center(
              child: FadeTransition(
                opacity: _opacity,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final achievement in _achievements.take(
                      _maxAchievementBubbles,
                    ))
                      _buildAchievementBubble(achievement.name),
                    if (_achievements.length > _maxAchievementBubbles)
                      _buildAchievementBubble(
                        '${_achievements.length - _maxAchievementBubbles} more',
                      ),
                    ..._messages.map(_buildBubble),
                    if (errorMessage != null)
                      _buildBubble(errorMessage, isError: true),
                  ],
                ),
              ),
            ),
          ),
        ),
        // In the corner beside the sidebar, short of the floating button.
        Positioned(
          left: (isWide ? sidebarWidth : 0) + 8,
          right: 88,
          bottom: media.padding.bottom + 8,
          child: Align(
            alignment: Alignment.bottomLeft,
            heightFactor: 1,
            child: GainPopup(service: widget.service),
          ),
        ),
      ],
    );
  }

  /// Achievements shown by name before the rest collapse into "N more".
  static const _maxAchievementBubbles = 3;

  Widget _buildAchievementBubble(String text) {
    return Material(
      color: Style.transparentColor,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(25),
          color: Style.toastBackgroundDefault,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.emoji_events,
              size: 20,
              color: Style.achievementColor,
            ),
            const SizedBox(width: 8),
            Text(
              'Achievement: $text',
              style: const TextStyle(color: Style.textColorPrimary),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBubble(String text, {bool isError = false}) {
    return Material(
      color: Style.transparentColor,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(25),
          color: isError
              ? Style.toastBackgroundError
              : Style.toastBackgroundDefault,
        ),
        child: Text(
          text,
          style: const TextStyle(color: Style.textColorPrimary),
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}
