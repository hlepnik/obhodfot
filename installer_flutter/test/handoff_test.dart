import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:obhodfot_setup/installer_engine.dart';
import 'package:path/path.dart' as p;

void main() {
  final handoff = File(
    p.join(Directory.systemTemp.path, 'obhodfot-setup-handoff.json'),
  );

  tearDown(() {
    try {
      if (handoff.existsSync()) handoff.deleteSync();
    } catch (_) {}
  });

  test('handoff передаёт настройки установки', () async {
    final engine = InstallerEngine(
      logPath: p.join(Directory.systemTemp.path, 'obhodfot-handoff-test.log'),
    );
    const options = InstallerOptions(
      installDir: r'D:\Apps\obhodfot',
      desktopShortcut: false,
      defenderExclusion: true,
      portable: true,
    );

    await engine.writeHandoff(options);
    expect(handoff.existsSync(), isTrue);
    expect(
      handoff.readAsStringSync(),
      contains('"installDir":"D:\\\\Apps\\\\obhodfot"'),
    );

    final restored = await engine.consumeHandoff();
    expect(restored, isNotNull);
    expect(restored!.installDir, r'D:\Apps\obhodfot');
    expect(restored.desktopShortcut, isFalse);
    expect(restored.defenderExclusion, isTrue);
    expect(restored.portable, isTrue);
    expect(handoff.existsSync(), isFalse);
  });

  test('устаревший handoff игнорируется', () async {
    final engine = InstallerEngine(
      logPath: p.join(Directory.systemTemp.path, 'obhodfot-handoff-test.log'),
    );
    final old = DateTime.now()
        .toUtc()
        .subtract(const Duration(minutes: 10))
        .toIso8601String();
    handoff.writeAsStringSync(
      jsonEncode({
        'createdAt': old,
        'options': const InstallerOptions(installDir: kDefaultInstallDir)
            .toJson(),
      }),
      flush: true,
    );

    expect(await engine.consumeHandoff(), isNull);
    expect(handoff.existsSync(), isFalse);
  });
}
