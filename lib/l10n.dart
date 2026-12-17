import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

// ---------------------------------------------------------------------------
// Локализация основного приложения.
//
// Язык по умолчанию — английский. При каждом запуске приложение просит
// подтвердить язык (выбранный ранее уже подставлен); позже язык можно сменить
// в настройках. Выбор хранится в %LOCALAPPDATA%\obhodfot\ui.json (тот же файл
// использует установщик).
// ---------------------------------------------------------------------------

enum AppLanguage { en, ru }

final ValueNotifier<AppLanguage> appLanguage = ValueNotifier<AppLanguage>(
  AppLanguage.en,
);

bool languageConfirmed = false;

String t(String ru, String en) => appLanguage.value == AppLanguage.ru ? ru : en;

bool matchesTr(String? value, String ru, String en) =>
    value == ru || value == en;

bool isErrorText(String text) {
  final lower = text.trimLeft().toLowerCase();
  return lower.startsWith('ошибка') || lower.startsWith('error');
}

String get appLanguageCode => appLanguage.value == AppLanguage.ru ? 'ru' : 'en';

File? _uiPrefsFile() {
  final base =
      Platform.environment['LOCALAPPDATA'] ?? Platform.environment['APPDATA'];
  if (base == null || base.isEmpty) {
    return null;
  }
  return File(
    '$base${Platform.pathSeparator}obhodfot${Platform.pathSeparator}ui.json',
  );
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
    languageConfirmed = decoded['language_confirmed'] == true;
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
        'language_confirmed': languageConfirmed,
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

Future<void> confirmAppLanguage(AppLanguage language) async {
  appLanguage.value = language;
  languageConfirmed = true;
  await saveUiPrefs();
}
