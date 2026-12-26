import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:obhodfot/l10n.dart';

void main() {
  test('language codes round-trip and flags exist', () {
    for (final language in AppLanguage.values) {
      expect(appLanguageFromCode(language.code), language);
      expect(appLanguageFromCode(language.code.toUpperCase()), language);
      expect(language.nativeName, isNotEmpty);
      expect(File(language.flagAsset).existsSync(), isTrue);
      expect(language.isRtl, language == AppLanguage.ar);
    }
    expect(appLanguageFromCode('pt_br'), AppLanguage.ptBr);
    expect(appLanguageFromCode('unknown'), isNull);
  });

  test('new languages translate simple strings and templates', () {
    for (final language in const [
      AppLanguage.es,
      AppLanguage.ar,
      AppLanguage.ja,
      AppLanguage.ko,
      AppLanguage.ptBr,
    ]) {
      expect(translateFor(language, 'Настройки', 'Settings'), isNot('Settings'));
      expect(
        translateFor(language, 'Профилей: 3', 'Profiles imported: 3'),
        contains('3'),
      );
      expect(
        translateFor(
          language,
          ' • худшая задержка 12 мс',
          ' • worst latency 12 ms',
        ),
        allOf(contains('12'), isNot(' • worst latency 12 ms')),
      );
      expect(
        translateFor(
          language,
          'Восстановление обхода',
          'Bypass recovery',
        ),
        isNot('Bypass recovery'),
      );
      expect(
        translateFor(
          language,
          'Обход восстановлен',
          'Bypass restored',
        ),
        isNot('Bypass restored'),
      );
    }
  });

  test('Russian and English keep existing behavior', () {
    expect(translateFor(AppLanguage.ru, 'Настройки', 'Settings'), 'Настройки');
    expect(translateFor(AppLanguage.en, 'Настройки', 'Settings'), 'Settings');
  });

  test('matchesTr recognizes translated status strings', () {
    expect(
      matchesTr('Comprobando red...', 'Проверка сети...', 'Checking network...'),
      isTrue,
    );
    expect(matchesTr(null, 'Проверка сети...', 'Checking network...'), isFalse);
  });
}
