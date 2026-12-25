// ---------------------------------------------------------------------------
// Локализация установщика. По умолчанию установщик запускается на английском;
// пользователь может переключить язык в заголовке окна.
// ---------------------------------------------------------------------------
import 'l10n_data.dart';

enum InstallerLanguage { en, ru, es, ar, ja, ko, ptBr }

extension InstallerLanguageMeta on InstallerLanguage {
  /// Код языка, который записывается в ui.json и передаётся приложению.
  String get code => switch (this) {
    InstallerLanguage.en => 'en',
    InstallerLanguage.ru => 'ru',
    InstallerLanguage.es => 'es',
    InstallerLanguage.ar => 'ar',
    InstallerLanguage.ja => 'ja',
    InstallerLanguage.ko => 'ko',
    InstallerLanguage.ptBr => 'pt-BR',
  };

  /// Картинка флага страны для переключателя языка.
  String get flagAsset => 'assets/flags/$code.svg';

  /// Название языка на самом языке.
  String get nativeName => switch (this) {
    InstallerLanguage.en => 'English',
    InstallerLanguage.ru => 'Русский',
    InstallerLanguage.es => 'Español',
    InstallerLanguage.ar => 'العربية',
    InstallerLanguage.ja => '日本語',
    InstallerLanguage.ko => '한국어',
    InstallerLanguage.ptBr => 'Português (Brasil)',
  };

  bool get isRtl => this == InstallerLanguage.ar;
}

InstallerLanguage? installerLanguageFromCode(String? code) {
  switch (code?.trim().toLowerCase()) {
    case 'ru':
      return InstallerLanguage.ru;
    case 'es':
      return InstallerLanguage.es;
    case 'ar':
      return InstallerLanguage.ar;
    case 'ja':
      return InstallerLanguage.ja;
    case 'ko':
      return InstallerLanguage.ko;
    case 'pt-br':
    case 'pt_br':
    case 'pt':
      return InstallerLanguage.ptBr;
    case 'en':
      return InstallerLanguage.en;
  }
  return null;
}

InstallerLanguage installerLanguage = InstallerLanguage.en;

String tr(String ru, String en) => translateInstallerFor(installerLanguage, ru, en);

/// Перевод строки на конкретный язык (нужен, например, для предпросмотра
/// выбранного языка до его сохранения).
String translateInstallerFor(
  InstallerLanguage language,
  String ru,
  String en,
) {
  if (language == InstallerLanguage.ru) {
    return ru;
  }
  if (language == InstallerLanguage.en) {
    return en;
  }
  final code = language.code;
  final exact = kL10nSimple[code]?[en];
  if (exact != null) {
    return exact;
  }
  var templates = _compiledTemplates[code];
  if (templates == null) {
    templates = _compileTemplates(
      kL10nTemplates[code] ?? const <List<String>>[],
    );
    _compiledTemplates[code] = templates;
  }
  for (final entry in templates) {
    final match = entry.pattern.firstMatch(en);
    if (match == null) {
      continue;
    }
    var result = entry.translation;
    for (var i = 0; i < entry.count; i++) {
      result = result.replaceAll('{$i}', match.group(i + 1) ?? '');
    }
    return result;
  }
  return en;
}

class _CompiledTemplate {
  const _CompiledTemplate(this.pattern, this.translation, this.count);

  final RegExp pattern;
  final String translation;
  final int count;
}

final Map<String, List<_CompiledTemplate>> _compiledTemplates =
    <String, List<_CompiledTemplate>>{};

List<_CompiledTemplate> _compileTemplates(List<List<String>> raw) {
  final sorted = raw.where((pair) => pair.length >= 2).toList()
    ..sort((a, b) => b[0].length.compareTo(a[0].length));
  final compiled = <_CompiledTemplate>[];
  for (final pair in sorted) {
    final source = pair[0];
    final translation = pair[1];
    final placeholder = RegExp(r'\{(\d+)\}');
    final matches = placeholder.allMatches(source).toList();
    if (matches.isEmpty) {
      continue;
    }
    final buffer = StringBuffer('^');
    var cursor = 0;
    var maxIndex = -1;
    for (var i = 0; i < matches.length; i++) {
      final m = matches[i];
      buffer.write(RegExp.escape(source.substring(cursor, m.start)));
      final index = int.parse(m.group(1)!);
      if (index > maxIndex) {
        maxIndex = index;
      }
      if (i == matches.length - 1) {
        buffer.write('(.*)');
      } else {
        buffer.write('(.*?)');
      }
      cursor = m.end;
    }
    buffer.write(RegExp.escape(source.substring(cursor)));
    buffer.write(r'$');
    compiled.add(
      _CompiledTemplate(RegExp(buffer.toString()), translation, maxIndex + 1),
    );
  }
  compiled.sort(
    (a, b) => b.pattern.pattern.length.compareTo(a.pattern.pattern.length),
  );
  return compiled;
}
