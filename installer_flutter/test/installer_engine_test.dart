import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:obhodfot_setup/installer_engine.dart';
import 'package:obhodfot_setup/l10n.dart';
import 'package:path/path.dart' as p;

void main() {
  test('cleanZipName отбрасывает опасные и мусорные пути', () {
    expect(
      InstallerEngine.cleanZipName(r'data\flutter_assets\packages\'),
      'data/flutter_assets/packages',
    );
    expect(InstallerEngine.cleanZipName('../evil'), '');
    expect(InstallerEngine.cleanZipName(r'C:\evil'), '');
    expect(InstallerEngine.cleanZipName('/absolute'), '');
    expect(InstallerEngine.cleanZipName('__MACOSX/x'), '');
    expect(InstallerEngine.cleanZipName('.DS_Store'), '');
    expect(InstallerEngine.cleanZipName('a/../b'), '');
  });

  test('formatMegabytes зависит от языка установщика', () {
    addTearDown(() => installerLanguage = InstallerLanguage.en);
    installerLanguage = InstallerLanguage.en;
    expect(InstallerEngine.formatMegabytes(21 * 1024 * 1024), '21.0');
    expect(InstallerEngine.formatMegabytes(0), '0.0');
    installerLanguage = InstallerLanguage.ru;
    expect(InstallerEngine.formatMegabytes(21 * 1024 * 1024), '21,0');
    expect(InstallerEngine.formatMegabytes(0), '0,0');
  });

  test('язык установщика по умолчанию английский', () {
    expect(installerLanguage, InstallerLanguage.en);
    expect(tr('Привет', 'Hello'), 'Hello');
    installerLanguage = InstallerLanguage.ru;
    addTearDown(() => installerLanguage = InstallerLanguage.en);
    expect(tr('Привет', 'Hello'), 'Привет');
  });

  test('mirrorCandidates добавляет зеркала для GitHub', () {
    final direct = InstallerEngine.mirrorCandidates(
      'https://github.com/hlepnik/obhodfot/releases/download/1.2/'
      'obhodfot-1.2-windows-x64.zip',
    );
    expect(direct.first, startsWith('https://github.com/'));
    expect(
      direct.any(
        (url) => url.startsWith('https://gh-proxy.com/https://github.com/'),
      ),
      isTrue,
    );
    final api = InstallerEngine.mirrorCandidates(kApiLatest);
    expect(api.length, 2);
    expect(
      api.last,
      startsWith('https://gh-proxy.com/https://api.github.com/'),
    );
  });

  test('sha256File проверяет контрольную сумму архива', () async {
    final dir = Directory.systemTemp.createTempSync('obhodfot-sha-test-');
    addTearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });
    final file = File(p.join(dir.path, 'abc.bin'))
      ..writeAsBytesSync([0x61, 0x62, 0x63]);
    expect(
      await InstallerEngine.sha256File(file),
      'ba7816bf8f01cfea414140de5dae2223'
      'b00361a396177a9cb410ff61f20015ad',
    );
  });

  test('распаковка релиза и поиск obhodfot.exe', () async {
    final zip = File(p.join(Directory.systemTemp.path, 'obhodfot-rel.zip'));
    if (!zip.existsSync()) {
      // Тест требует заранее скачанный архив релиза.
      return;
    }

    final dest = Directory.systemTemp.createTempSync('obhodfot-extract-test-');
    addTearDown(() {
      try {
        dest.deleteSync(recursive: true);
      } catch (_) {}
    });

    final engine = InstallerEngine(logPath: p.join(dest.path, 'test.log'));
    final files = await engine.extractZip(zip, dest.path);

    expect(
      files.any((name) => p.basename(name).toLowerCase() == 'obhodfot.exe'),
      isTrue,
    );
    expect(File(p.join(dest.path, 'obhodfot.exe')).existsSync(), isTrue);
    expect(
      Directory(p.join(dest.path, 'data', 'flutter_assets', 'packages'))
          .existsSync(),
      isTrue,
    );
  });
}
