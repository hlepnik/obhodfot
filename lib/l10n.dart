import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'app_paths.dart';

// ---------------------------------------------------------------------------
// Локализация основного приложения.
//
// Язык по умолчанию — английский. Язык выбирается один раз (при первом
// запуске или в установщике) и сохраняется; позже его можно сменить в
// настройках. Выбор хранится в %LOCALAPPDATA%\obhodfot\ui.json, а в
// портативном режиме — в userdata\ui.json рядом с obhodfot.exe.
// ---------------------------------------------------------------------------

enum AppLanguage { en, ru }

enum AppTheme { dark, light }

final ValueNotifier<AppLanguage> appLanguage = ValueNotifier<AppLanguage>(
  AppLanguage.en,
);

/// Тема оформления интерфейса (сохраняется в ui.json).
final ValueNotifier<AppTheme> appTheme = ValueNotifier<AppTheme>(AppTheme.dark);

bool languageConfirmed = false;

/// Принято ли стартовое предупреждение (показывается один раз).
bool warningAccepted = false;

String t(String ru, String en) => appLanguage.value == AppLanguage.ru ? ru : en;

bool matchesTr(String? value, String ru, String en) =>
    value == ru || value == en;

bool isErrorText(String text) {
  final lower = text.trimLeft().toLowerCase();
  return lower.startsWith('ошибка') || lower.startsWith('error');
}

String get appLanguageCode => appLanguage.value == AppLanguage.ru ? 'ru' : 'en';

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
    if (language == 'ru') {
      appLanguage.value = AppLanguage.ru;
    } else if (language == 'en') {
      appLanguage.value = AppLanguage.en;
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

Future<void> saveUiPrefs() async {
  try {
    final file = _uiPrefsFile();
    if (file == null) {
      return;
    }
    await file.parent.create(recursive: true);
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(
      jsonEncode(<String, dynamic>{
        'language': appLanguageCode,
        'theme': appTheme.value == AppTheme.light ? 'light' : 'dark',
        'language_confirmed': languageConfirmed,
        'warning_accepted': warningAccepted,
      }),
      flush: true,
    );
    if (await file.exists()) {
      await file.delete();
    }
    await temp.rename(file.path);
  } catch (_) {
    // Настройки языка не критичны для работы приложения.
  }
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
