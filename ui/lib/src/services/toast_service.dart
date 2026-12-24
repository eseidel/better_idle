import 'dart:async';

import 'package:logic/logic.dart';
import 'package:scoped_deps/scoped_deps.dart';

class ToastService {
  final _toastController = StreamController<Changes>.broadcast();
  Stream<Changes> get toastStream => _toastController.stream;

  final _actionGainController = StreamController<Changes>.broadcast();

  /// What the running action gained, which repeats for as long as it runs.
  Stream<Changes> get actionGainStream => _actionGainController.stream;

  final _errorController = StreamController<String>.broadcast();
  Stream<String> get errorStream => _errorController.stream;

  final _messageController = StreamController<String>.broadcast();
  Stream<String> get messageStream => _messageController.stream;

  final _deathController = StreamController<Counts<MelvorId>>.broadcast();
  Stream<Counts<MelvorId>> get deathStream => _deathController.stream;

  final _petUnlockedController = StreamController<MelvorId>.broadcast();
  Stream<MelvorId> get petUnlockedStream => _petUnlockedController.stream;

  final _skillMilestoneController = StreamController<Skill>.broadcast();
  Stream<Skill> get skillMilestoneStream => _skillMilestoneController.stream;

  final _achievementController = StreamController<Achievement>.broadcast();
  Stream<Achievement> get achievementStream => _achievementController.stream;

  /// Shows what something the player just did changed.
  void showToast(Changes changes) {
    _toastController.add(changes);
  }

  /// Shows what the running action changed, staying quiet about repeats.
  void showActionGain(Changes changes) {
    _actionGainController.add(changes);
  }

  void showError(String message) {
    _errorController.add(message);
  }

  /// Shows [message] as a plain (not error) bubble.
  void showMessage(String message) {
    _messageController.add(message);
  }

  void showDeath(Counts<MelvorId> lostOnDeath) {
    _deathController.add(lostOnDeath);
  }

  void showPetUnlocked(MelvorId petId) {
    _petUnlockedController.add(petId);
  }

  void showSkillMilestone(Skill skill) {
    _skillMilestoneController.add(skill);
  }

  void showAchievement(Achievement achievement) {
    _achievementController.add(achievement);
  }
}

final ScopedRef<ToastService> toastServiceRef = create(ToastService.new);
ToastService get toastService => read(toastServiceRef);
