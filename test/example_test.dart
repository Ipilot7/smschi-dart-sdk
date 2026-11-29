import 'dart:io';
import 'package:test/test.dart';

void main() {
  test('example refuses missing explicit send and placeholders without network',
      () async {
    for (final args in [
      <String>[],
      ['--send']
    ]) {
      final result = await Process.run(
          Platform.resolvedExecutable, ['example/send.dart', ...args],
          environment: {
            'SMSCHI_API_KEY': 'smk_PLACEHOLDER',
            'SMSCHI_TO': 'PRIVATE_PHONE_PLACEHOLDER',
            'SMSCHI_BODY': 'PRIVATE_BODY_PLACEHOLDER'
          },
          includeParentEnvironment: false);
      expect(result.exitCode, 64);
      expect(result.stdout, isEmpty);
      expect(result.stderr, contains('Отправка запрещена'));
      expect(result.stderr, isNot(contains('smk_PLACEHOLDER')));
    }
  });
}
