# obhodfot setup

Установщик obhodfot на Flutter Desktop. Дизайн повторяет основное приложение:
тёмное окно 560×400 без системной рамки, белые пружинные кнопки, SVG-иконки
из `../assets/icons`.

## Что делает установщик

1. Проверяет права администратора. Без прав перезапускает себя через
   `Start-Process -Verb RunAs`, передавая настройки через
   `%TEMP%\obhodfot-setup-handoff.json`.
2. Завершает запущенные `obhodfot.exe`, `core.exe`, `winws2.exe`.
3. Запрашивает последний релиз через GitHub API, а при rate-limit (403) —
   через официальную страницу релиза `github.com` (с SHA-256 из неё), и
   скачивает `.zip`-ассет (фолбэк — архив ветки `main` или локальный
   `payload.zip` рядом с exe).
4. Распаковывает архив в выбранную папку (по умолчанию
   `C:\Program Files\obhodfot`), убирая единственный корневой каталог.
5. Добавляет исключение Windows Defender (если включено).
6. Создаёт ярлык на рабочем столе (если включено).
7. Кладёт в папку установки быстрый деинсталлятор
   `uninstall_obhodfot.exe` (Go, `uninstaller\main.go`) с иконкой и
   манифестом администратора.
8. Регистрирует приложение в «Установленных приложениях» (`UninstallString`
   и `QuietUninstallString` ведут на `uninstall_obhodfot.exe`).
9. Предлагает запустить установленный `obhodfot.exe`.

### Портативный режим и тихая установка

Установщик поддерживает аргументы командной строки:

- `--silent`, `/S` — тихая установка без окна (код возврата `0`/`1`);
- `--portable`, `/P` — распаковать приложение с маркером `portable.flag` и
  `userdata\ui.json` без установки в систему (без прав администратора, ярлыков,
  автозапуска и реестра);
- `--dir=PATH`, `/D=PATH`, `--dir PATH` — папка установки;
- `--no-shortcut`, `--no-defender`, `--launch`.

В портативном режиме приложение и ядро хранят настройки, логи, токен и кэш в
папке `userdata` рядом с `obhodfot.exe`, а не в `%LOCALAPPDATA%\obhodfot`.

При обычной установке/обновлении установщик сохраняет существующие поля
`ui.json` (язык, тема, принятые предупреждения), меняя только язык и флаг его
подтверждения. Ассеты релиза без SHA-256 отклоняются.

`uninstall_obhodfot.exe` перезапускается из `%TEMP%`, завершает процессы
`obhodfot.exe`/`core.exe`/`winws2.exe`, удаляет ярлыки, автозапуск,
исключение Defender, кэш `%LOCALAPPDATA%\obhodfot`, запись в реестре и папку
установки, затем удаляет свой временный файл. Поддерживает `--silent`
(без подтверждения) и `--no-system` (только удалить папку).

Лог: `%TEMP%\obhodfot-setup.log`.

## Сборка

```bat
build_installer.bat
```

Скрипт собирает деинсталлятор (`assets\uninstall_obhodfot.exe`), собирает
Flutter-приложение, упаковывает его в `launcher\payload.zip` и вшивает в
Go-обёртку (`launcher\main.go`, `//go:embed`). Результат — один
самодостаточный файл:

```
release\obhodfot-setup.exe
```

Обёртка при запуске распаковывает установщик во временную папку
`%TEMP%\obhodfot_setup_*`, запускает GUI и удаляет временные файлы после
закрытия.

Требования: Flutter SDK в `PATH`, Go в `PATH` (или переносимый Go в
`%LOCALAPPDATA%\Temp\opencode\go1.27.5\go\bin`) и `rsrc` для встраивания
иконки в exe (`go install github.com/akavel/rsrc@latest`). Если `rsrc`
не установлен, используется уже собранный `launcher\rsrc.syso`.

## Проверки

```bat
flutter analyze
flutter test
set OBHODFOT_SMOKE=1 && flutter test test\install_smoke_test.dart
```

`install_smoke_test.dart` скачивает реальный релиз и проверяет распаковку;
без переменной `OBHODFOT_SMOKE` тест пропускается.

`lib\preview_main.dart` — отладочный рендер состояний окна в PNG:

```bat
flutter build windows --debug -t lib\preview_main.dart
set OBHODFOT_PREVIEW=done
set OBHODFOT_SHOT=%TEMP%\obhodfot-done.png
build\windows\x64\runner\Debug\obhodfot_setup.exe
```
