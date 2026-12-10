import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:ui/src/widgets/requirements.dart';

void main() {
  test('a Township task requirement names its realm', () {
    final registries = Registries.test();
    expect(
      describeRequirement(const TownshipTaskRequirement(count: 5), registries),
      'Complete 5 Township tasks',
    );
    expect(
      describeRequirement(
        const TownshipTaskRequirement(count: 1, realm: Realm.abyssal),
        registries,
      ),
      'Complete 1 abyssal Township task',
    );
  });
}
