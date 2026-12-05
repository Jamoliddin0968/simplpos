import 'package:flutter_test/flutter_test.dart';
import 'package:simplpos_cashier/data/windows_update.dart';

void main() {
  final feed = Uri.parse('https://updates.example.com/kassa/windows-x64.json');

  WindowsUpdate? parse(String version, {String? file, String? hash}) =>
      WindowsUpdate.fromManifest(
        {
          'version': version,
          'installer': file ?? 'SimplPOS-Kassa-API-$version-Setup-x64.exe',
          'sha256': hash ?? 'a' * 64,
        },
        feed: feed,
        currentVersion: '1.9.0',
      );

  test(
    'compares release components numerically and resolves the installer',
    () {
      final update = parse('1.10.0')!;
      expect(update.version, '1.10.0');
      expect(
        update.installer,
        feed.resolve('SimplPOS-Kassa-API-1.10.0-Setup-x64.exe'),
      );
    },
  );

  test('ignores identical and older releases', () {
    expect(parse('1.9.0'), isNull);
    expect(parse('1.8.99'), isNull);
  });

  test('rejects invalid versions, foreign URLs and invalid hashes', () {
    expect(() => parse('2.0.0+1'), throwsFormatException);
    expect(() => parse('70000.0.0'), throwsFormatException);
    expect(
      () => parse('2.0.0', file: 'https://other.example/setup.exe'),
      throwsFormatException,
    );
    expect(() => parse('2.0.0', hash: 'a' * 63), throwsFormatException);
  });
}
