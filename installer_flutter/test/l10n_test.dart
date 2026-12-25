import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:obhodfot_setup/l10n.dart';

void main() {
  test('installer languages expose codes, flags and translations', () {
    for (final language in InstallerLanguage.values) {
      expect(installerLanguageFromCode(language.code), language);
      expect(language.nativeName, isNotEmpty);
      expect(File(language.flagAsset).existsSync(), isTrue);
      expect(language.isRtl, language == InstallerLanguage.ar);
    }
    expect(
      translateInstallerFor(
        InstallerLanguage.es,
        'Установка завершена',
        'Installation complete',
      ),
      isNot('Installation complete'),
    );
    expect(
      translateInstallerFor(
        InstallerLanguage.ja,
        'Установка завершена',
        'Installation complete',
      ),
      isNot('Installation complete'),
    );
  });
}
