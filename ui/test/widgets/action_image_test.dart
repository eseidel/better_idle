import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:ui/src/widgets/action_image.dart';

import '../helpers/ui_harness.dart';

void main() {
  testScreen('every action with mastery has a picture', (t) async {
    final missing = [
      for (final skill in Skill.values)
        for (final action in t.registries.allMasteryActionsForSkill(skill))
          if ((mediaForAction(action) ?? '').isEmpty &&
              primaryItemIdForAction(action) == null)
            '${action.id}',
    ];
    expect(missing, isEmpty);
  });
}
