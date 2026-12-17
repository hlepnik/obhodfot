// ---------------------------------------------------------------------------
// Локализация установщика. По умолчанию установщик запускается на английском;
// пользователь может переключить язык в заголовке окна.
// ---------------------------------------------------------------------------
enum InstallerLanguage { en, ru }

InstallerLanguage installerLanguage = InstallerLanguage.en;

String tr(String ru, String en) =>
    installerLanguage == InstallerLanguage.ru ? ru : en;
