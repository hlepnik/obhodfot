// ignore_for_file: avoid_print

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:obhodfot_setup/installer_engine.dart';
import 'package:path/path.dart' as p;

void main() {
  test('полный цикл загрузки и распаковки релиза', () async {
    if (Platform.environment['OBHODFOT_SMOKE'] != '1') {
      return;
    }

    final dir = Directory.systemTemp.createTempSync('obhodfot-smoke-');
    addTearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });

    final engine = InstallerEngine(logPath: p.join(dir.path, 'smoke.log'));
    final updates = <double>[];
    final outcome = await engine.install(
      options: InstallerOptions(
        installDir: p.join(dir.path, 'app'),
        desktopShortcut: false,
        defenderExclusion: false,
      ),
      checkAdmin: false,
      onProgress: (value, status) {
        updates.add(value);
      },
    );

    expect(File(outcome.exePath).existsSync(), isTrue);
    expect(p.basename(outcome.exePath).toLowerCase(), 'obhodfot.exe');
    expect(
      Directory(
        p.join(outcome.installDir, 'data', 'flutter_assets', 'packages'),
      ).existsSync(),
      isTrue,
    );
    expect(updates, isNotEmpty);
    expect(updates.last, 1.0);
    final uninstaller = File(
      p.join(outcome.installDir, 'uninstall_obhodfot.exe'),
    );
    expect(uninstaller.existsSync(), isTrue);
    expect(uninstaller.lengthSync(), greaterThan(100 * 1024));
    expect(
      File(p.join(outcome.installDir, kInstallMarker)).existsSync(),
      isTrue,
    );
    expect(
      File(p.join(outcome.installDir, 'uninstall.ps1')).existsSync(),
      isFalse,
    );

    // Проверяем, что установленный деинсталлятор умеет тихо удалять папку:
    // запускаем его в режиме --silent --no-system (без реестра и системы).
    // Манифест uninstall_obhodfot.exe требует прав администратора, поэтому под
    // обычным пользователем этот шаг пропускаем (иначе появится UAC).
    if (await engine.isAdmin()) {
      final removal = await Process.run(
        uninstaller.path,
        ['--silent', '--no-system'],
        stdoutEncoding: systemEncoding,
        stderrEncoding: systemEncoding,
      );
      expect(removal.exitCode, 0, reason: '${removal.stderr}');
      var removed = false;
      for (var i = 0; i < 40; i++) {
        if (!Directory(outcome.installDir).existsSync()) {
          removed = true;
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
      expect(removed, isTrue, reason: 'папка установки не удалена');
    } else {
      print('uninstall launch skipped: запуск не от администратора');
    }
    // Без прав администратора запись в HKLM недоступна — это ожидаемое
    // предупреждение, а не ошибка установки.
    print('warning: ${outcome.warning}');
    print('exe: ${outcome.exePath}');
  }, timeout: const Timeout(Duration(minutes: 5)));
}
