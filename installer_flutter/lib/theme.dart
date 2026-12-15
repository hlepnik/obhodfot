import 'package:material_ui/material_ui.dart';

// ---------------------------------------------------------------------------
// Палитра (совпадает с основным приложением obhodfot)
// ---------------------------------------------------------------------------
const Color kBg = Color(0xFF0D0D0D);
const Color kCard = Color(0xFF161616);
const Color kLine = Color(0xFF262626);
const Color kLineHover = Color(0xFF3D3D3D);
const Color kWhite = Color(0xFFFFFFFF);
const Color kMuted = Color(0xFF888888);
const Color kMutedDim = Color(0xFF5C5C5C);
const Color kStatusGrey = Color(0xFF777777);
const Color kTrack = Color(0xFF1E1E1E);
const Color kGhost = Color(0xFF666666);
const Color kFooterName = Color(0xFF555555);

const String kFontFamily = 'Segoe UI';

const String kGithubMark =
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 16 16">'
    '<path fill="#FFFFFF" fill-rule="evenodd" clip-rule="evenodd" d="M8 0C3.58 0 0 3.58 0 8c0 3.54 2.29 6.53 5.47 7.59.4.07.55-.17.55-.38 0-.19-.01-.82-.01-1.49-2.01.37-2.53-.49-2.69-.94-.09-.23-.48-.94-.82-1.13-.28-.15-.68-.52-.01-.53.63-.01 1.08.58 1.23.82.72 1.21 1.87.87 2.33.66.07-.52.28-.87.51-1.07-1.78-.2-3.64-.89-3.64-3.95 0-.87.31-1.59.82-2.15-.08-.2-.36-1.02.08-2.12 0 0 .67-.21 2.2.82.64-.18 1.32-.27 2-.27s1.36.09 2 .27c1.53-1.04 2.2-.82 2.2-.82.44 1.1.16 1.92.08 2.12.51.56.82 1.27.82 2.15 0 3.07-1.87 3.75-3.65 3.95.29.25.54.73.54 1.48 0 1.07-.01 1.93-.01 2.2 0 .21.15.46.55.38A8.01 8.01 0 0 0 16 8c0-4.42-3.58-8-8-8Z"/>'
    '</svg>';

const double kWindowWidth = 560;
const double kWindowHeight = 400;
const double kWindowRadius = 24;

ThemeData buildInstallerTheme() {
  const scheme = ColorScheme.dark(
    primary: kWhite,
    onPrimary: Colors.black,
    secondary: kWhite,
    onSecondary: Colors.black,
    surface: kBg,
    onSurface: kWhite,
    error: kWhite,
    onError: Colors.black,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    fontFamily: kFontFamily,
    scaffoldBackgroundColor: kBg,
    canvasColor: kBg,
    splashFactory: NoSplash.splashFactory,
    splashColor: Colors.transparent,
    highlightColor: Colors.transparent,
    hoverColor: Colors.transparent,
    focusColor: Colors.transparent,
    dividerColor: kLine,
    disabledColor: kMutedDim,
    textTheme: const TextTheme(
      bodyMedium: TextStyle(color: Color(0xFFEDEDED), fontSize: 13.5),
    ),
  );
}
