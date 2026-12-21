import 'dart:io';

// ---------------------------------------------------------------------------
// Пути данных приложения.
//
// Обычная установка хранит настройки и кэш в %LOCALAPPDATA%\obhodfot.
// Портативный режим (маркер portable.flag рядом с obhodfot.exe) хранит всё
// рядом с программой, в папке userdata, и не зависит от реестра и установки.
// ---------------------------------------------------------------------------

/// Файл-маркер портативного режима рядом с obhodfot.exe.
const String kPortableMarker = 'portable.flag';

/// Имя папки с данными портативного режима рядом с exe.
const String kPortableDataDirName = 'userdata';

/// Папка, в которой лежит исполняемый файл приложения.
String appExecutableDir() {
  try {
    return File(Platform.resolvedExecutable).parent.path;
  } catch (_) {
    return Directory.current.path;
  }
}

/// Есть ли маркер портативного режима в указанной папке.
bool hasPortableMarker(String dir) {
  try {
    return File('$dir${Platform.pathSeparator}$kPortableMarker').existsSync();
  } catch (_) {
    return false;
  }
}

/// Включён ли портативный режим (рядом с exe лежит portable.flag).
bool get isPortableMode => hasPortableMarker(appExecutableDir());

/// Каталог данных приложения (ui.json, core.token, кэш ядра, обновления).
String appDataDir() {
  if (isPortableMode) {
    return '${appExecutableDir()}${Platform.pathSeparator}$kPortableDataDirName';
  }
  final base =
      Platform.environment['LOCALAPPDATA'] ??
      Platform.environment['APPDATA'] ??
      Platform.environment['TEMP'] ??
      Directory.systemTemp.path;
  return '$base${Platform.pathSeparator}obhodfot';
}
