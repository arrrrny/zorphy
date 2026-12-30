import 'package:test/test.dart';

import 'pubspec_version_helper.dart';

void main() {
  test('reads the zorphy version and SDK constraint from pubspec.yaml', () {
    expect(pubspecVersion, '3.11.8');
    expect(sdkConstraint, '>=3.13.0 <4.0.0');
  });
}
