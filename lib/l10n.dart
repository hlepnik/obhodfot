import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'app_paths.dart';
import 'l10n_data.dart';

// ---------------------------------------------------------------------------
// Локализация основного приложения.
//
// Язык по умолчанию — английский. Язык выбирается один раз (при первом
// запуске или в установщике) и сохраняется; позже его можно сменить в
// настройках. Выбор хранится в %LOCALAPPDATA%\obhodfot\ui.json, а в
// портативном режиме — в userdata\ui.json рядом с obhodfot.exe.
// ---------------------------------------------------------------------------

enum AppLanguage { en, ru, es, ar, ja, ko, ptBr }

extension AppLanguageMeta on AppLanguage {
  /// Код языка, который записывается в ui.json и передаётся установщику.
  String get code => switch (this) {
    AppLanguage.en => 'en',
    AppLanguage.ru => 'ru',
    AppLanguage.es => 'es',
    AppLanguage.ar => 'ar',
    AppLanguage.ja => 'ja',
    AppLanguage.ko => 'ko',
    AppLanguage.ptBr => 'pt-BR',
  };

  /// Картинка флага страны для переключателя языка.
  String get flagAsset => 'assets/flags/$code.svg';

  /// Название языка на самом языке.
  String get nativeName => switch (this) {
    AppLanguage.en => 'English',
    AppLanguage.ru => 'Русский',
    AppLanguage.es => 'Español',
    AppLanguage.ar => 'العربية',
    AppLanguage.ja => '日本語',
    AppLanguage.ko => '한국어',
    AppLanguage.ptBr => 'Português (Brasil)',
  };

  bool get isRtl => this == AppLanguage.ar;
}

AppLanguage? appLanguageFromCode(String? code) {
  switch (code?.trim().toLowerCase()) {
    case 'ru':
      return AppLanguage.ru;
    case 'es':
      return AppLanguage.es;
    case 'ar':
      return AppLanguage.ar;
    case 'ja':
      return AppLanguage.ja;
    case 'ko':
      return AppLanguage.ko;
    case 'pt-br':
    case 'pt_br':
    case 'pt':
      return AppLanguage.ptBr;
    case 'en':
      return AppLanguage.en;
  }
  return null;
}

enum AppTheme { dark, light }

final ValueNotifier<AppLanguage> appLanguage = ValueNotifier<AppLanguage>(
  AppLanguage.en,
);

/// Тема оформления интерфейса (сохраняется в ui.json).
final ValueNotifier<AppTheme> appTheme = ValueNotifier<AppTheme>(AppTheme.dark);

bool languageConfirmed = false;

/// Принято ли стартовое предупреждение (показывается один раз).
bool warningAccepted = false;

String t(String ru, String en) => translateFor(appLanguage.value, ru, en);

/// Перевод строки на конкретный язык (нужен, например, для предпросмотра
/// выбранного языка до его сохранения).
String translateFor(AppLanguage language, String ru, String en) {
  if (language == AppLanguage.ru) {
    return ru;
  }
  if (language == AppLanguage.en) {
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
      // Последний placeholder может быть пустым, предыдущие — тоже
      // (например, суффикс может отсутствовать).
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
  compiled.sort((a, b) => b.pattern.pattern.length.compareTo(a.pattern.pattern.length));
  return compiled;
}

bool matchesTr(String? value, String ru, String en) {
  if (value == null) {
    return false;
  }
  if (value == ru || value == en) {
    return true;
  }
  for (final language in AppLanguage.values) {
    if (language == AppLanguage.en || language == AppLanguage.ru) {
      continue;
    }
    if (translateFor(language, ru, en) == value) {
      return true;
    }
  }
  return false;
}

bool isErrorText(String text) {
  final lower = text.trimLeft().toLowerCase();
  return lower.startsWith('ошибка') ||
      lower.startsWith('error') ||
      lower.startsWith('erro') ||
      lower.startsWith('خطأ') ||
      lower.startsWith('エラー') ||
      lower.startsWith('오류');
}

String get appLanguageCode => appLanguage.value.code;

File? _uiPrefsFile() {
  try {
    return File('${appDataDir()}${Platform.pathSeparator}ui.json');
  } catch (_) {
    return null;
  }
}

Future<void> loadUiPrefs() async {
  try {
    final file = _uiPrefsFile();
    if (file == null || !await file.exists()) {
      return;
    }
    final decoded = jsonDecode(await file.readAsString());
    if (decoded is! Map) {
      return;
    }
    final language = decoded['language'];
    if (language is String) {
      final parsed = appLanguageFromCode(language);
      if (parsed != null) {
        appLanguage.value = parsed;
      }
    }
    final theme = decoded['theme'];
    if (theme == 'light') {
      appTheme.value = AppTheme.light;
    } else if (theme == 'dark') {
      appTheme.value = AppTheme.dark;
    }
    languageConfirmed = decoded['language_confirmed'] == true;
    warningAccepted = decoded['warning_accepted'] == true;
  } catch (_) {
    // Повреждённый ui.json — используем значения по умолчанию.
  }
}

Future<void> _uiPrefsWriteQueue = Future<void>.value();

Future<void> _writeUiPrefs() async {
  try {
    final file = _uiPrefsFile();
    if (file == null) {
      return;
    }
    // Снимок делаем в момент записи: быстрые переключения темы и языка
    // всегда сохраняют актуальное состояние и не конфликтуют за один файл.
    final data = jsonEncode(<String, dynamic>{
      'language': appLanguageCode,
      'theme': appTheme.value == AppTheme.light ? 'light' : 'dark',
      'language_confirmed': languageConfirmed,
      'warning_accepted': warningAccepted,
    });
    await file.parent.create(recursive: true);
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(data, flush: true);
    if (await file.exists()) {
      await file.delete();
    }
    await temp.rename(file.path);
  } catch (_) {
    // Настройки языка и темы не критичны для работы приложения.
  }
}

Future<void> saveUiPrefs() {
  _uiPrefsWriteQueue = _uiPrefsWriteQueue.then((_) => _writeUiPrefs());
  return _uiPrefsWriteQueue;
}

Future<void> setAppLanguage(AppLanguage language) async {
  if (appLanguage.value != language) {
    appLanguage.value = language;
  }
  await saveUiPrefs();
}

Future<void> setAppTheme(AppTheme theme) async {
  if (appTheme.value != theme) {
    appTheme.value = theme;
  }
  await saveUiPrefs();
}

Future<void> confirmAppLanguage(AppLanguage language) async {
  appLanguage.value = language;
  languageConfirmed = true;
  await saveUiPrefs();
}

/// Первый запуск: сохраняем выбранный язык и подтверждение предупреждения.
Future<void> completeFirstRun(AppLanguage language) async {
  appLanguage.value = language;
  languageConfirmed = true;
  warningAccepted = true;
  await saveUiPrefs();
}
