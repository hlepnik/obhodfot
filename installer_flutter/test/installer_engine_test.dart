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

  test('InstallerArgs разбирает --silent, --portable и --dir', () {
    final silent = InstallerArgs.parse([
      '--silent',
      '--portable',
      '--dir="D:\\Apps\\obhodfot portable"',
      '--no-shortcut',
      '--no-defender',
      '--launch',
    ]);
    expect(silent.silent, isTrue);
    expect(silent.portable, isTrue);
    expect(silent.dir, r'D:\Apps\obhodfot portable');
    expect(silent.noShortcut, isTrue);
    expect(silent.noDefender, isTrue);
    expect(silent.launchAfter, isTrue);
    final options = silent.toOptions();
    expect(options.portable, isTrue);
    expect(options.installDir, r'D:\Apps\obhodfot portable');
    expect(options.desktopShortcut, isFalse);
    expect(options.defenderExclusion, isFalse);

    final short = InstallerArgs.parse(['/S', '/P', '/D=C:\\Temp\\obh']);
    expect(short.silent, isTrue);
    expect(short.portable, isTrue);
    expect(short.installDir, r'C:\Temp\obh');
    expect(short.toOptions().desktopShortcut, isTrue);
    expect(short.toOptions().defenderExclusion, isTrue);

    final space = InstallerArgs.parse([
      '--dir',
      r'C:\My App',
      '--request',
      r'C:\Temp\r.json',
    ]);
    expect(space.dir, r'C:\My App');
    expect(space.requestPath, r'C:\Temp\r.json');
    expect(space.silent, isFalse);
    expect(space.installDir, r'C:\My App');

    final defaults = InstallerArgs.parse(const []);
    expect(defaults.installDir, kDefaultInstallDir);
    expect(defaults.portable, isFalse);

    final portableDefault = InstallerArgs.parse(['--portable']);
    expect(portableDefault.installDir, kDefaultPortableInstallDir);
    expect(portableDefault.installDir, isNot(kDefaultInstallDir));
    expect(kInstallerVersion, '1.8.0');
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
    expect(api.length, 1);
    expect(api.single, kApiLatest);
  });

  test('parseExpandedAssetsHtml разбирает ассеты и SHA-256', () {
    const html = '''
<ul>
  <li data-view-component="true" class="Box-row d-flex">
    <a href="/hlepnik/obhodfot/releases/download/1.5/obhodfot-1.5-windows-x64.zip" rel="nofollow">
      <span class="text-bold">obhodfot-1.5-windows-x64.zip</span>
    </a>
    <span>sha256:0b94aea9367cdb562c95bc202e956693847d352213f6ff32ba13033637032788</span>
  </li>
  <li data-view-component="true" class="Box-row d-flex">
    <a href="/hlepnik/obhodfot/releases/download/1.5/obhodfot-setup.exe" rel="nofollow">
      <span class="text-bold">obhodfot-setup.exe</span>
    </a>
    <span>sha256:4fc4778c8af28997463eaad49efc96bfd1e4362cef61a28e7f7552de6e97bba6</span>
  </li>
  <li data-view-component="true" class="Box-row d-flex">
    <a href="/evil/repo/releases/download/1.5/evil.zip" rel="nofollow">evil</a>
    <span>sha256:0000000000000000000000000000000000000000000000000000000000000000</span>
  </li>
</ul>
''';
    final assets = InstallerEngine.parseExpandedAssetsHtml(html, '1.5');
    expect(assets.length, 2);
    expect(assets[0]['name'], 'obhodfot-1.5-windows-x64.zip');
    expect(
      assets[0]['browser_download_url'],
      'https://github.com/hlepnik/obhodfot/releases/download/1.5/'
      'obhodfot-1.5-windows-x64.zip',
    );
    expect(
      assets[0]['digest'],
      'sha256:0b94aea9367cdb562c95bc202e956693847d352213f6ff32ba13033637032788',
    );
    expect(assets[1]['name'], 'obhodfot-setup.exe');
    expect(
      assets[1]['digest'],
      'sha256:4fc4778c8af28997463eaad49efc96bfd1e4362cef61a28e7f7552de6e97bba6',
    );
  });

  test('parseExpandedAssetsHtml отклоняет чужой тег и чужие ссылки', () {
    const html = '''
<li class="Box-row"><a href="/hlepnik/obhodfot/releases/download/9.9/x.zip">x</a>
<span>sha256:1111111111111111111111111111111111111111111111111111111111111111</span></li>
''';
    expect(InstallerEngine.parseExpandedAssetsHtml(html, '1.5'), isEmpty);
    expect(InstallerEngine.parseExpandedAssetsHtml(html, '../1.5'), isEmpty);
  });

  test('parseSha256Sums разбирает SHA256SUMS.txt', () {
    final sums = InstallerEngine.parseSha256Sums(
      'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa  '
      'obhodfot-1.7.0-windows-x64.zip\r\n'
      'BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB *obhodfot-setup.exe\n'
      '\n'
      'not-a-hash  ignored.bin\n',
    );
    expect(sums.length, 2);
    expect(
      sums['obhodfot-1.7.0-windows-x64.zip'],
      'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
    );
    expect(
      sums['obhodfot-setup.exe'],
      'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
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
