// ignore_for_file: deprecated_member_use

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:tray_manager/legacy.dart' as tray;
import 'package:window_manager/window_manager.dart';

import 'app_paths.dart';
import 'l10n.dart';

// ---------------------------------------------------------------------------
// Палитра
// ---------------------------------------------------------------------------
// Семантическая палитра: значения зависят от выбранной темы.
// Виджеты читают эти геттеры при каждой перерисовке, а _ThemeScope
// подписывает их на смену темы, чтобы цвета обновлялись сразу и целиком.
class _AppPalette {
  const _AppPalette({
    required this.brightness,
    required this.bg,
    required this.card,
    required this.line,
    required this.lineHover,
    required this.white,
    required this.muted,
    required this.mutedDim,
    required this.statusGrey,
    required this.track,
    required this.ghost,
    required this.hoverBg,
    required this.hoverBgStrong,
    required this.primaryHover,
    required this.textBody,
    required this.textSoft,
    required this.success,
    required this.successBg,
    required this.successSoft,
    required this.warning,
    required this.warningBg,
    required this.danger,
    required this.dangerBg,
    required this.dangerSoft,
    required this.dangerBgSolid,
    required this.info,
    required this.iconMuted,
    required this.frameBorder,
    required this.selectionColor,
    required this.barrierColor,
    required this.barLineBright,
    required this.barLineDim,
    required this.barLineEdge,
    required this.shadow,
    required this.brandText,
    required this.inputFill,
  });

  final Brightness brightness;
  final Color bg;
  final Color card;
  final Color line;
  final Color lineHover;
  final Color white;
  final Color muted;
  final Color mutedDim;
  final Color statusGrey;
  final Color track;
  final Color ghost;
  final Color hoverBg;
  final Color hoverBgStrong;
  final Color primaryHover;
  final Color textBody;
  final Color textSoft;
  final Color success;
  final Color successBg;
  final Color successSoft;
  final Color warning;
  final Color warningBg;
  final Color danger;
  final Color dangerBg;
  final Color dangerSoft;
  final Color dangerBgSolid;
  final Color info;
  final Color iconMuted;
  final Color frameBorder;
  final Color selectionColor;
  final Color barrierColor;
  final Color barLineBright;
  final Color barLineDim;
  final Color barLineEdge;
  final Color shadow;
  final Color brandText;
  final Color inputFill;

  static Color _mix(Color a, Color b, double t) => Color.lerp(a, b, t) ?? b;

  /// Плавно переводит все цвета палитры между темами. Используется для
  /// анимации смены темы в духе Material 3.
  static _AppPalette lerp(_AppPalette a, _AppPalette b, double t) {
    if (t <= 0) {
      return a;
    }
    if (t >= 1) {
      return b;
    }
    return _AppPalette(
      brightness: t < 0.5 ? a.brightness : b.brightness,
      bg: _mix(a.bg, b.bg, t),
      card: _mix(a.card, b.card, t),
      line: _mix(a.line, b.line, t),
      lineHover: _mix(a.lineHover, b.lineHover, t),
      white: _mix(a.white, b.white, t),
      muted: _mix(a.muted, b.muted, t),
      mutedDim: _mix(a.mutedDim, b.mutedDim, t),
      statusGrey: _mix(a.statusGrey, b.statusGrey, t),
      track: _mix(a.track, b.track, t),
      ghost: _mix(a.ghost, b.ghost, t),
      hoverBg: _mix(a.hoverBg, b.hoverBg, t),
      hoverBgStrong: _mix(a.hoverBgStrong, b.hoverBgStrong, t),
      primaryHover: _mix(a.primaryHover, b.primaryHover, t),
      textBody: _mix(a.textBody, b.textBody, t),
      textSoft: _mix(a.textSoft, b.textSoft, t),
      success: _mix(a.success, b.success, t),
      successBg: _mix(a.successBg, b.successBg, t),
      successSoft: _mix(a.successSoft, b.successSoft, t),
      warning: _mix(a.warning, b.warning, t),
      warningBg: _mix(a.warningBg, b.warningBg, t),
      danger: _mix(a.danger, b.danger, t),
      dangerBg: _mix(a.dangerBg, b.dangerBg, t),
      dangerSoft: _mix(a.dangerSoft, b.dangerSoft, t),
      dangerBgSolid: _mix(a.dangerBgSolid, b.dangerBgSolid, t),
      info: _mix(a.info, b.info, t),
      iconMuted: _mix(a.iconMuted, b.iconMuted, t),
      frameBorder: _mix(a.frameBorder, b.frameBorder, t),
      selectionColor: _mix(a.selectionColor, b.selectionColor, t),
      barrierColor: _mix(a.barrierColor, b.barrierColor, t),
      barLineBright: _mix(a.barLineBright, b.barLineBright, t),
      barLineDim: _mix(a.barLineDim, b.barLineDim, t),
      barLineEdge: _mix(a.barLineEdge, b.barLineEdge, t),
      shadow: _mix(a.shadow, b.shadow, t),
      brandText: _mix(a.brandText, b.brandText, t),
      inputFill: _mix(a.inputFill, b.inputFill, t),
    );
  }
}

/// Тёмная тема — исходная палитра приложения.
const _AppPalette _darkPalette = _AppPalette(
  brightness: Brightness.dark,
  bg: Color(0xFF0D0D0D),
  card: Color(0xFF161616),
  line: Color(0xFF262626),
  lineHover: Color(0xFF3D3D3D),
  white: Color(0xFFFFFFFF),
  muted: Color(0xFF888888),
  mutedDim: Color(0xFF5C5C5C),
  statusGrey: Color(0xFF777777),
  track: Color(0xFF1E1E1E),
  ghost: Color(0xFF666666),
  hoverBg: Color(0xFF1C1C1C),
  hoverBgStrong: Color(0xFF1F1F1F),
  primaryHover: Color(0xFFEDEDED),
  textBody: Color(0xFFEDEDED),
  textSoft: Color(0xFFBDBDBD),
  success: Color(0xFF22C55E),
  successBg: Color(0x2622C55E),
  successSoft: Color(0xFF9AC7A0),
  warning: Color(0xFFEAB308),
  warningBg: Color(0x26EAB308),
  danger: Color(0xFFEF4444),
  dangerBg: Color(0x26EF4444),
  dangerSoft: Color(0xFFFF7A7A),
  dangerBgSolid: Color(0xFF3A2020),
  info: Color(0xFF60A5FA),
  iconMuted: Color(0xFF8A8A8A),
  frameBorder: Color(0x1FFFFFFF),
  selectionColor: Color(0x33FFFFFF),
  barrierColor: Color(0xAA000000),
  barLineBright: Color(0x2EFFFFFF),
  barLineDim: Color(0x0FFFFFFF),
  barLineEdge: Color(0x00FFFFFF),
  shadow: Color(0x66000000),
  brandText: Color(0xFF666666),
  inputFill: Color(0xFF0D0D0D),
);

/// Светлая тема — тёплая «Alabaster» (#FAF9F6) с бумажными карточками
/// и мягкими тёплыми границами. Все текстовые пары проверены на контраст.
const _AppPalette _lightPalette = _AppPalette(
  brightness: Brightness.light,
  bg: Color(0xFFFAF9F6), // Alabaster
  card: Color(0xFFFFFFFF),
  line: Color(0xFFDCD5C9),
  lineHover: Color(0xFFC4BCAE),
  white: Color(0xFF1B1A17), // основной текст и акцент
  muted: Color(0xFF645E54),
  mutedDim: Color(0xFF746D61),
  statusGrey: Color(0xFF665F55),
  track: Color(0xFFEAE5DC),
  ghost: Color(0xFF756E62),
  hoverBg: Color(0xFFF1EDE5),
  hoverBgStrong: Color(0xFFE8E2D7),
  primaryHover: Color(0xFF32302B),
  textBody: Color(0xFF2C2924),
  textSoft: Color(0xFF4B463E),
  success: Color(0xFF15803D),
  successBg: Color(0x2616A34A),
  successSoft: Color(0xFF166534),
  warning: Color(0xFFB45309),
  warningBg: Color(0x26D97706),
  danger: Color(0xFFDC2626),
  dangerBg: Color(0x26DC2626),
  dangerSoft: Color(0xFFB91C1C),
  dangerBgSolid: Color(0xFFF9E3DE),
  info: Color(0xFF2563EB),
  iconMuted: Color(0xFF665F55),
  frameBorder: Color(0x241B1A17),
  selectionColor: Color(0x331B1A17),
  barrierColor: Color(0x801B1A17),
  barLineBright: Color(0x381B1A17),
  barLineDim: Color(0x141B1A17),
  barLineEdge: Color(0x001B1A17),
  shadow: Color(0x24251F14),
  brandText: Color(0xFF6F685C),
  inputFill: Color(0xFFFFFFFF),
);

_AppPalette _activePalette = _darkPalette;

_AppPalette get _palette => _activePalette;

Color get _bg => _palette.bg;
Color get _card => _palette.card;
Color get _line => _palette.line;
Color get _lineHover => _palette.lineHover;
Color get _white => _palette.white;
Color get _muted => _palette.muted;
Color get _mutedDim => _palette.mutedDim;
Color get _statusGrey => _palette.statusGrey;
Color get _track => _palette.track;
Color get _ghost => _palette.ghost;
Color get _hoverBg => _palette.hoverBg;
Color get _hoverBgStrong => _palette.hoverBgStrong;
Color get _primaryHover => _palette.primaryHover;
Color get _textBody => _palette.textBody;
Color get _textSoft => _palette.textSoft;
Color get _success => _palette.success;
Color get _successBg => _palette.successBg;
Color get _successSoft => _palette.successSoft;
Color get _warning => _palette.warning;
Color get _warningBg => _palette.warningBg;
Color get _danger => _palette.danger;
Color get _dangerBg => _palette.dangerBg;
Color get _dangerSoft => _palette.dangerSoft;
Color get _dangerBgSolid => _palette.dangerBgSolid;
Color get _info => _palette.info;
Color get _iconMuted => _palette.iconMuted;
Color get _frameBorder => _palette.frameBorder;
Color get _barrierColor => _palette.barrierColor;
Color get _barLineBright => _palette.barLineBright;
Color get _barLineDim => _palette.barLineDim;
Color get _barLineEdge => _palette.barLineEdge;
Color get _shadow => _palette.shadow;
Color get _brandText => _palette.brandText;

/// Сообщает виджетам о смене темы. Виджеты вызывают [_ThemeScope.of]
/// в build(), чтобы перерисоваться с новой палитрой без потери состояния.
class _ThemeScope extends InheritedWidget {
  const _ThemeScope({
    required this.theme,
    required this.palette,
    required super.child,
  });

  final AppTheme theme;
  final _AppPalette palette;

  static AppTheme of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<_ThemeScope>();
    return scope?.theme ?? appTheme.value;
  }

  @override
  bool updateShouldNotify(_ThemeScope oldWidget) =>
      oldWidget.theme != theme || !identical(oldWidget.palette, palette);
}

const String _githubMark =
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 16 16">'
    '<path fill="#FFFFFF" fill-rule="evenodd" clip-rule="evenodd" d="M8 0C3.58 0 0 3.58 0 8c0 3.54 2.29 6.53 5.47 7.59.4.07.55-.17.55-.38 0-.19-.01-.82-.01-1.49-2.01.37-2.53-.49-2.69-.94-.09-.23-.48-.94-.82-1.13-.28-.15-.68-.52-.01-.53.63-.01 1.08.58 1.23.82.72 1.21 1.87.87 2.33.66.07-.52.28-.87.51-1.07-1.78-.2-3.64-.89-3.64-3.95 0-.87.31-1.59.82-2.15-.08-.2-.36-1.02.08-2.12 0 0 .67-.21 2.2.82.64-.18 1.32-.27 2-.27s1.36.09 2 .27c1.53-1.04 2.2-.82 2.2-.82.44 1.1.16 1.92.08 2.12.51.56.82 1.27.82 2.15 0 3.07-1.87 3.75-3.65 3.95.29.25.54.73.54 1.48 0 1.07-.01 1.93-.01 2.2 0 .21.15.46.55.38A8.01 8.01 0 0 0 16 8c0-4.42-3.58-8-8-8Z"/>'
    '</svg>';

const String _fontFamily = 'Segoe UI';
const String _monoFamily = 'Consolas';
const String _appVersion = '1.9.0';
const String _appRepo = 'hlepnik/obhodfot';
const String _licenseUrl =
    'https://github.com/hlepnik/obhodfot/blob/main/LICENSE';

const String _mitLicenseText = '''MIT License

Copyright (c) 2026 hlepnik

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.''';

const List<int> _singleInstancePorts = <int>[17891, 17892, 17893, 17894, 17895];
ServerSocket? _singleInstanceServer;
Future<void> Function()? _singleInstanceShow;
bool _pendingShowRequest = false;

String _encodePowerShellCommand(String script) {
  final bytes = <int>[];
  for (final unit in script.codeUnits) {
    bytes.add(unit & 0xff);
    bytes.add((unit >> 8) & 0xff);
  }
  return base64Encode(bytes);
}

/// Показывает системное уведомление в области уведомлений Windows.
/// Использует NotifyIcon balloon: работает без WinUI/AppRuntime и не требует
/// нативных зависимостей, а внешне выглядит как обычный тост Windows.
Future<void> _showTrayNotification(String title, String body) async {
  if (!Platform.isWindows) {
    return;
  }
  try {
    final exePath = Platform.resolvedExecutable.replaceAll("'", "''");
    final safeTitle = title.replaceAll("'", "''");
    final safeBody = body.replaceAll("'", "''");
    final script =
        '''
\$ErrorActionPreference = 'SilentlyContinue'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
\$n = New-Object System.Windows.Forms.NotifyIcon
try { \$n.Icon = [System.Drawing.Icon]::ExtractAssociatedIcon('$exePath') } catch {}
if (\$null -eq \$n.Icon) { \$n.Icon = [System.Drawing.SystemIcons]::Application }
\$n.BalloonTipTitle = '$safeTitle'
\$n.BalloonTipText = '$safeBody'
\$n.BalloonTipIcon = [System.Windows.Forms.ToolTipIcon]::Info
\$n.Visible = \$true
\$n.ShowBalloonTip(6000)
Start-Sleep -Milliseconds 7000
\$n.Visible = \$false
\$n.Dispose()
''';
    await Process.start('powershell.exe', <String>[
      '-NoProfile',
      '-WindowStyle',
      'Hidden',
      '-EncodedCommand',
      _encodePowerShellCommand(script),
    ], mode: ProcessStartMode.detached);
  } catch (_) {
    // Уведомления не критичны для работы обхода.
  }
}

/// Захватывает единственный экземпляр приложения.
///
/// Первый экземпляр слушает loopback-порт и показывает окно по команде
/// `show`. Второй экземпляр находит занятый порт, просит первый показать
/// окно и завершается, не создавая второе окно и второй трей.
Future<bool> _acquireSingleInstance() async {
  for (final port in _singleInstancePorts) {
    try {
      final server = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        port,
      );
      _singleInstanceServer = server;
      server.listen((socket) {
        final buffer = StringBuffer();
        Timer? timeout;
        void closeSocket() {
          timeout?.cancel();
          try {
            socket.destroy();
          } catch (_) {}
        }

        timeout = Timer(const Duration(seconds: 2), closeSocket);
        socket.listen(
          (data) {
            buffer.write(utf8.decode(data, allowMalformed: true));
            if (!buffer.toString().contains('\n')) {
              return;
            }
            timeout?.cancel();
            final show = _singleInstanceShow;
            if (show == null) {
              _pendingShowRequest = true;
            } else {
              unawaited(show());
            }
            try {
              socket.write('ok\n');
            } catch (_) {}
            Future<void>.microtask(() async {
              try {
                await socket.flush();
                await socket.close();
              } catch (_) {}
            });
          },
          onError: (_) => closeSocket(),
          onDone: closeSocket,
        );
      }, onError: (_) {});
      return true;
    } on SocketException {
      try {
        final socket = await Socket.connect(
          InternetAddress.loopbackIPv4,
          port,
          timeout: const Duration(milliseconds: 700),
        );
        socket.write('show\n');
        await socket.flush();
        final reply = await socket
            .cast<List<int>>()
            .timeout(const Duration(milliseconds: 900))
            .transform(utf8.decoder)
            .join();
        socket.destroy();
        if (reply.contains('ok')) {
          return false;
        }
      } catch (_) {
        // Порт занят не obhodfot — пробуем следующий.
      }
    } catch (_) {
      // ignore
    }
  }
  // Не нашли свободный порт и не нашли живой экземпляр — работаем как обычно.
  return true;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!await _acquireSingleInstance()) {
    exit(0);
  }
  await loadUiPrefs();
  await windowManager.ensureInitialized();

  const windowOptions = WindowOptions(
    size: Size(760, 490),
    minimumSize: Size(760, 490),
    maximumSize: Size(760, 490),
    center: true,
    title: 'obhodfot',
    titleBarStyle: TitleBarStyle.hidden,
    backgroundColor: Colors.transparent,
  );

  await windowManager.waitUntilReadyToShow(windowOptions, () async {
    await windowManager.setAsFrameless();
    await windowManager.setResizable(false);
    await windowManager.center();
    await windowManager.show();
    await windowManager.focus();
    // Закрытие перехватываем, чтобы успеть погасить winws2.exe.
    await windowManager.setPreventClose(true);
  });

  runApp(const ObhodApp());
}

// ---------------------------------------------------------------------------
// Приложение
// ---------------------------------------------------------------------------
class ObhodApp extends StatefulWidget {
  const ObhodApp({super.key});

  @override
  State<ObhodApp> createState() => _ObhodAppState();
}

class _ObhodAppState extends State<ObhodApp>
    with SingleTickerProviderStateMixin {
  /// Длительность и кривая смены темы в духе Material 3 (emphasized motion).
  static const Duration _themeTransitionDuration = Duration(milliseconds: 520);
  static const Curve _themeTransitionCurve = Curves.easeInOutCubicEmphasized;

  late final AnimationController _themeController;
  late AppTheme _theme;
  late _AppPalette _fromPalette;
  late _AppPalette _toPalette;

  static _AppPalette _paletteFor(AppTheme theme) =>
      theme == AppTheme.light ? _lightPalette : _darkPalette;

  @override
  void initState() {
    super.initState();
    _theme = appTheme.value;
    _fromPalette = _paletteFor(_theme);
    _toPalette = _fromPalette;
    _activePalette = _toPalette;
    _themeController = AnimationController(
      vsync: this,
      duration: _themeTransitionDuration,
      value: 1,
    );
    appTheme.addListener(_onThemeChanged);
  }

  @override
  void dispose() {
    appTheme.removeListener(_onThemeChanged);
    _themeController.dispose();
    super.dispose();
  }

  _AppPalette _resolvePalette() {
    final t = _themeController.value;
    if (t <= 0) {
      return _fromPalette;
    }
    if (t >= 1) {
      return _toPalette;
    }
    return _AppPalette.lerp(
      _fromPalette,
      _toPalette,
      _themeTransitionCurve.transform(t),
    );
  }

  void _onThemeChanged() {
    final next = appTheme.value;
    if (next == _theme) {
      return;
    }
    // Если тему переключили посреди анимации — продолжаем с текущих цветов,
    // чтобы не было резкого скачка.
    final current = _resolvePalette();
    setState(() {
      _fromPalette = current;
      _toPalette = _paletteFor(next);
      _theme = next;
    });
    _themeController.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    return AnimatedBuilder(
      animation: _themeController,
      builder: (context, _) {
        final palette = _resolvePalette();
        _activePalette = palette;
        final progress = _themeController.value;
        final transitioning = progress > 0 && progress < 1;
        // Мягкое размытие фона на пике смены темы: плавно нарастает и
        // растворяется к завершению перехода, не оставляя резких скачков.
        final blurSigma = transitioning
            ? 7.0 * math.sin(math.pi * progress)
            : 0.0;
        return ValueListenableBuilder<AppLanguage>(
          valueListenable: appLanguage,
          builder: (context, language, child) {
            final light = _theme == AppTheme.light;
            return MaterialApp(
              title: 'obhodfot',
              debugShowCheckedModeBanner: false,
              themeMode: light ? ThemeMode.light : ThemeMode.dark,
              theme: _buildTheme(palette),
              // Палитра и ThemeData обновляются каждый кадр анимации
              // синхронно, поэтому встроенная анимация Material не нужна.
              themeAnimationDuration: Duration.zero,
              scrollBehavior: const SpringScrollBehavior(),
              builder: (context, child) => _ThemeScope(
                theme: _theme,
                palette: palette,
                child: Directionality(
                  textDirection: language.isRtl
                      ? TextDirection.rtl
                      : TextDirection.ltr,
                  child: MediaQuery.withClampedTextScaling(
                    minScaleFactor: 1,
                    maxScaleFactor: 1,
                    child: _WindowFrame(
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          child ?? const SizedBox.shrink(),
                          if (blurSigma > 0.01)
                            Positioned.fill(
                              child: IgnorePointer(
                                child: BackdropFilter(
                                  filter: ImageFilter.blur(
                                    sigmaX: blurSigma,
                                    sigmaY: blurSigma,
                                  ),
                                  child: const SizedBox.expand(),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              home: const _HomeScreen(),
            );
          },
        );
      },
    );
  }
}

ThemeData _buildTheme(_AppPalette palette) {
  final light = palette.brightness == Brightness.light;
  final scheme = ColorScheme(
    brightness: palette.brightness,
    primary: palette.white,
    onPrimary: palette.bg,
    secondary: palette.white,
    onSecondary: palette.bg,
    error: palette.danger,
    onError: light ? Colors.white : palette.bg,
    surface: palette.bg,
    onSurface: palette.white,
    onSurfaceVariant: palette.muted,
    outline: palette.line,
    outlineVariant: palette.line,
    surfaceContainerLowest: palette.card,
    surfaceContainerLow: palette.bg,
    surfaceContainer: palette.bg,
    surfaceContainerHigh: palette.card,
    surfaceContainerHighest: palette.card,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: palette.brightness,
    colorScheme: scheme,
    fontFamily: _fontFamily,
    scaffoldBackgroundColor: palette.bg,
    canvasColor: palette.bg,
    cardColor: palette.card,
    primaryColor: palette.white,
    iconTheme: IconThemeData(color: palette.white),
    splashFactory: NoSplash.splashFactory,
    splashColor: Colors.transparent,
    highlightColor: Colors.transparent,
    hoverColor: Colors.transparent,
    focusColor: Colors.transparent,
    dividerColor: palette.line,
    disabledColor: palette.mutedDim,
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.windows: _InstantPageTransitionsBuilder(),
        TargetPlatform.linux: _InstantPageTransitionsBuilder(),
        TargetPlatform.macOS: _InstantPageTransitionsBuilder(),
      },
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: palette.white,
      selectionColor: palette.selectionColor,
      selectionHandleColor: palette.white,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: palette.inputFill,
      hintStyle: TextStyle(color: palette.muted, fontSize: 12.5),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: _outline(palette.line),
      enabledBorder: _outline(palette.line),
      focusedBorder: _outline(palette.white),
      disabledBorder: _outline(palette.line),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: palette.bg,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: palette.hoverBgStrong,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: palette.lineHover),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      margin: const EdgeInsets.only(top: 12),
      textStyle: TextStyle(
        color: palette.white,
        fontSize: 12,
        fontFamily: _fontFamily,
        fontWeight: FontWeight.w500,
      ),
    ),
    textTheme: TextTheme(
      bodyMedium: TextStyle(color: palette.textBody, fontSize: 13.5),
    ),
  );
}

OutlineInputBorder _outline(Color color, [double width = 1]) {
  return OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: BorderSide(color: color, width: width),
  );
}

class _InstantPageTransitionsBuilder extends PageTransitionsBuilder {
  const _InstantPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return child;
  }
}

/// iOS-подобное поведение прокрутки для всего приложения.
///
/// * [BouncingScrollPhysics] — резиновый overscroll и пружинная инерция.
/// * [RawScrollbar] — тонкий полупрозрачный скроллбар у каждой области.
/// * Мышиное колесо обрабатывается [SpringScrollController]: вместо
///   мгновенного прыжка прокрутка плавно «доезжает» с мягким замедлением.
class SpringScrollBehavior extends MaterialScrollBehavior {
  const SpringScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    return const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());
  }

  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    _ThemeScope.of(context);
    final controller = details.controller;
    if (controller == null) {
      return child;
    }
    return RawScrollbar(
      controller: controller,
      thickness: 3,
      radius: const Radius.circular(3),
      thumbColor: _mutedDim,
      crossAxisMargin: 2,
      mainAxisMargin: 4,
      timeToFade: const Duration(milliseconds: 650),
      child: child,
    );
  }

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    return child;
  }
}

/// Контроллер прокрутки с плавной пружинной реакцией на колесо мыши
/// и тачпад. Обычная прокрутка в Flutter «телепортирует» контент на дельту
/// колеса; здесь вместо этого запускается короткая анимация с доводчиком,
/// поэтому колесо прокручивает контент мягко и с замедлением.
class SpringScrollController extends ScrollController {
  SpringScrollController({
    super.initialScrollOffset,
    super.keepScrollOffset,
    super.debugLabel,
    super.onAttach,
    super.onDetach,
  });

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) {
    return _SpringScrollPosition(
      physics: physics,
      context: context,
      initialPixels: initialScrollOffset,
      keepScrollOffset: keepScrollOffset,
      oldPosition: oldPosition,
      debugLabel: debugLabel,
    );
  }
}

class _SpringScrollPosition extends ScrollPositionWithSingleContext {
  _SpringScrollPosition({
    required super.physics,
    required super.context,
    super.initialPixels,
    super.keepScrollOffset,
    super.oldPosition,
    super.debugLabel,
  });

  /// Минимальная и максимальная длительность доводчика колеса мыши.
  static const int _minWheelDurationMs = 90;
  static const int _maxWheelDurationMs = 320;

  /// Кривая доводчика: быстрый старт и мягкое затухание, как у пружины.
  static const Curve _wheelCurve = Curves.easeOutCubic;

  /// Накопленная цель прокрутки колесом. Позволяет нескольким тикам подряд
  /// складываться в одну плавную траекторию, а не дёргаться на каждый тик.
  double? _wheelTarget;

  @override
  void beginActivity(ScrollActivity? newActivity) {
    // Любая активность, кроме нашей анимации колеса, отменяет накопленную цель.
    if (newActivity is! DrivenScrollActivity) {
      _wheelTarget = null;
    }
    super.beginActivity(newActivity);
  }

  @override
  void pointerScroll(double delta) {
    // Нулевая дельта — это сигнал отмены инерции (например, тачпад).
    if (delta == 0) {
      _wheelTarget = null;
      goBallistic(0);
      return;
    }
    if (!hasContentDimensions || !hasPixels || !hasViewportDimension) {
      super.pointerScroll(delta);
      return;
    }

    final double min = minScrollExtent;
    final double max = maxScrollExtent;
    if (min.isNaN || max.isNaN || min.isInfinite || max.isInfinite) {
      super.pointerScroll(delta);
      return;
    }
    // Контент целиком помещается в область — прокручивать нечего.
    if (max - min < 0.5) {
      return;
    }
    // Если в этот момент пружина возвращает контент из-за края, сначала
    // аккуратно ставим его в границы: [DrivenScrollActivity] не умеет
    // анимировать позицию за пределами списка.
    if (pixels < min || pixels > max) {
      jumpTo(pixels.clamp(min, max).toDouble());
    }

    final double base = (_wheelTarget ?? pixels).clamp(min, max);
    final double target = (base + delta).clamp(min, max);
    // Упёрлись в край в направлении прокрутки — плавно останавливаемся.
    if ((target - base).abs() < 0.5) {
      return;
    }
    _wheelTarget = target;

    // Плавно доезжаем до накопленной цели. Повторные тики колеса
    // продолжают анимацию с текущей позиции, поэтому быстрая прокрутка
    // ощущается как один плавный «полёт» с инерцией.
    final double distance = (target - pixels).abs();
    final int millis = (_minWheelDurationMs + distance * 0.55).round().clamp(
      _minWheelDurationMs,
      _maxWheelDurationMs,
    );
    unawaited(
      animateTo(
        target,
        duration: Duration(milliseconds: millis),
        curve: _wheelCurve,
      ).whenComplete(() {
        // Если, пока анимация доезжала, колесо не накрутило новую цель —
        // сбрасываем накопление, иначе следующие тики начнутся со старой.
        if (_wheelTarget == target) {
          _wheelTarget = null;
        }
      }),
    );
  }
}

/// Готовая обёртка над [SingleChildScrollView] с [SpringScrollController].
/// Используется во всех прокручиваемых областях, чтобы колесо мыши везде
/// работало с пружинным доводчиком.
class SpringScrollView extends StatefulWidget {
  const SpringScrollView({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  State<SpringScrollView> createState() => _SpringScrollViewState();
}

class _SpringScrollViewState extends State<SpringScrollView> {
  final SpringScrollController _controller = SpringScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    return SingleChildScrollView(
      controller: _controller,
      padding: widget.padding,
      child: widget.child,
    );
  }
}

// ---------------------------------------------------------------------------
// Модель
// ---------------------------------------------------------------------------
class _Profile {
  const _Profile({required this.file, this.content = '', this.pinned = false});

  final String file;
  final String content;
  final bool pinned;
}

// ---------------------------------------------------------------------------
// Клиент core.exe (только dart:io, таймаут 2 секунды)
// ---------------------------------------------------------------------------
class _CoreApi {
  static const String _host = '127.0.0.1';
  static const int _port = 17890;
  static const Duration _timeout = Duration(seconds: 2);

  final HttpClient _client = HttpClient()
    ..connectionTimeout = _timeout
    ..idleTimeout = const Duration(seconds: 15)
    ..maxConnectionsPerHost = 4;

  String? _cachedToken;

  Future<String?> _readToken({bool force = false}) async {
    if (!force && _cachedToken != null) {
      return _cachedToken;
    }
    try {
      final separator = Platform.pathSeparator;
      final file = File('${appDataDir()}${separator}core.token');
      if (!await file.exists()) {
        return null;
      }
      final token = (await file.readAsString()).trim();
      if (token.isEmpty) {
        return null;
      }
      _cachedToken = token;
      return token;
    } catch (_) {
      return null;
    }
  }

  void _invalidateToken() {
    _cachedToken = null;
  }

  Future<Map<String, dynamic>?> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Duration timeout = _timeout,
  }) async {
    // Идемпотентные GET-запросы повторяем один раз при обрыве соединения
    // (core.exe мог перезапуститься или keep-alive соединение устарело).
    // POST не повторяем вслепую, чтобы не выполнить действие дважды —
    // для них повторяем только отклонённый по токену запрос (401).
    final retryOnNetworkError = method == 'GET';
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final token = await _readToken(force: attempt > 0);
        final request = await _client
            .openUrl(method, Uri.parse('http://$_host:$_port$path'))
            .timeout(timeout);
        if (token != null) {
          request.headers.set('X-Obhodfot-Token', token);
        }
        if (body != null) {
          request.headers.contentType = ContentType.json;
          request.write(jsonEncode(body));
        }
        final response = await request.close().timeout(timeout);
        final text = await response
            .transform(const Utf8Decoder(allowMalformed: true))
            .join()
            .timeout(timeout);

        // core.exe мог перезапуститься с новым токеном — перечитываем
        // файл и повторяем запрос один раз.
        if (response.statusCode == 401 && attempt == 0) {
          _invalidateToken();
          continue;
        }
        // Токен всё ещё не принят — это не «ответ ядра», а недоступность:
        // возвращаем null, чтобы UI не применял пустой статус как валидный.
        if (response.statusCode == 401) {
          _invalidateToken();
          return null;
        }

        Map<String, dynamic> data;
        if (text.trim().isEmpty) {
          data = <String, dynamic>{};
        } else {
          final decoded = jsonDecode(text);
          data = decoded is Map<String, dynamic>
              ? decoded
              : <String, dynamic>{'data': decoded};
        }
        data['_status'] = response.statusCode;
        return data;
      } catch (_) {
        if (attempt == 0 && retryOnNetworkError) {
          _invalidateToken();
          await Future<void>.delayed(const Duration(milliseconds: 120));
          continue;
        }
        return null;
      }
    }
    return null;
  }

  Future<Map<String, dynamic>?> status() async {
    final response = await _request('GET', '/status');
    if (response == null || response['_status'] != 200) {
      return null;
    }
    return response;
  }

  Future<Map<String, dynamic>?> version() async {
    final response = await _request('GET', '/version');
    if (response == null || response['_status'] != 200) {
      return null;
    }
    return response;
  }

  Future<List<_Profile>?> profiles() async {
    final response = await _request('GET', '/profiles');
    if (response == null || response['_status'] != 200) {
      return null;
    }
    final raw = response['profiles'];
    if (raw is! List) {
      return null;
    }
    final result = <_Profile>[];
    for (final item in raw) {
      if (item is! Map) {
        continue;
      }
      final name = item['name'];
      if (name is String && name.isNotEmpty) {
        final content = item['content'];
        result.add(
          _Profile(
            file: name,
            content: content is String ? content : '',
            pinned: item['pinned'] == true,
          ),
        );
      }
    }
    return result;
  }

  Future<String?> start(String profile) async {
    final response = await _request(
      'POST',
      '/start',
      body: <String, dynamic>{'profile': profile},
    );
    return _errorOf(
      response,
      t('core.exe не отвечает', 'core.exe is not responding'),
    );
  }

  Future<String?> stop({Duration timeout = _timeout}) async {
    final response = await _request(
      'POST',
      '/stop',
      body: const <String, dynamic>{},
      timeout: timeout,
    );
    return _errorOf(
      response,
      t('core.exe не отвечает', 'core.exe is not responding'),
    );
  }

  Future<void> shutdown() async {
    try {
      await _request(
        'POST',
        '/shutdown',
        body: const <String, dynamic>{},
        timeout: const Duration(seconds: 2),
      );
    } catch (_) {
      // core.exe мог уже завершиться — это нормально.
    }
  }

  Future<String?> saveProfile(String name, String content) async {
    final response = await _request(
      'POST',
      '/profiles/save',
      body: <String, dynamic>{'name': name, 'content': content},
    );
    return _errorOf(
      response,
      t('core.exe не отвечает', 'core.exe is not responding'),
    );
  }

  Future<String?> deleteProfile(String name) async {
    final response = await _request(
      'POST',
      '/profiles/delete',
      body: <String, dynamic>{'name': name},
    );
    return _errorOf(
      response,
      t('core.exe не отвечает', 'core.exe is not responding'),
    );
  }

  Future<Map<String, dynamic>?> createCustomProfile({
    required String name,
    required String exe,
    required List<String> services,
    required String customDomains,
    required String customPorts,
    required bool pin,
    required bool startNow,
  }) {
    return _request(
      'POST',
      '/profiles/create-custom',
      body: <String, dynamic>{
        'name': name,
        'exe': exe,
        'services': services,
        'custom_domains': customDomains,
        'custom_ports': customPorts,
        'pin': pin,
        'start_now': startNow,
      },
      timeout: const Duration(seconds: 20),
    );
  }

  Future<String?> togglePin(String name) async {
    final response = await _request(
      'POST',
      '/profiles/toggle-pin',
      body: <String, dynamic>{'name': name},
    );
    return _errorOf(
      response,
      t('core.exe не отвечает', 'core.exe is not responding'),
    );
  }

  Future<Map<String, dynamic>?> settings() {
    return _request('GET', '/settings', timeout: const Duration(seconds: 10));
  }

  Future<Map<String, dynamic>?> saveSettings(Map<String, dynamic> body) {
    return _request(
      'POST',
      '/settings',
      body: body,
      timeout: const Duration(seconds: 25),
    );
  }

  Future<Map<String, dynamic>?> updateLists() {
    return _request(
      'POST',
      '/update-lists',
      body: const <String, dynamic>{},
      timeout: const Duration(seconds: 20),
    );
  }

  Future<Map<String, dynamic>?> optimizePresets() {
    return _request(
      'POST',
      '/optimize-presets',
      body: const <String, dynamic>{},
      timeout: const Duration(seconds: 25),
    );
  }

  Future<Map<String, dynamic>?> autotestStart() {
    return _request(
      'POST',
      '/autotest',
      body: const <String, dynamic>{},
      timeout: const Duration(seconds: 10),
    );
  }

  Future<Map<String, dynamic>?> autotestStatus() {
    return _request(
      'GET',
      '/autotest/status',
      timeout: const Duration(seconds: 4),
    );
  }

  Future<Map<String, dynamic>?> autotestCancel() {
    return _request(
      'POST',
      '/autotest/cancel',
      body: const <String, dynamic>{},
      timeout: const Duration(seconds: 4),
    );
  }

  Future<Map<String, dynamic>?> autotestSkip() {
    return _request(
      'POST',
      '/autotest/skip',
      body: const <String, dynamic>{},
      timeout: const Duration(seconds: 4),
    );
  }

  Future<Map<String, dynamic>?> systemStatus() {
    return _request(
      'GET',
      '/system/status',
      timeout: const Duration(seconds: 8),
    );
  }

  Future<Map<String, dynamic>?> integrity() {
    return _request('GET', '/integrity', timeout: const Duration(seconds: 15));
  }

  Future<Map<String, dynamic>?> repairInstall() {
    return _request(
      'POST',
      '/install/repair',
      body: const <String, dynamic>{},
      timeout: const Duration(seconds: 40),
    );
  }

  Future<Map<String, dynamic>?> backupExport(String path) {
    return _request(
      'POST',
      '/backup/export',
      body: <String, dynamic>{'path': path},
      timeout: const Duration(seconds: 25),
    );
  }

  Future<Map<String, dynamic>?> backupImport(String path) {
    return _request(
      'POST',
      '/backup/import',
      body: <String, dynamic>{'path': path},
      timeout: const Duration(seconds: 35),
    );
  }

  String? errorOf(Map<String, dynamic>? response, String fallback) {
    return _errorOf(response, fallback);
  }

  String? _errorOf(Map<String, dynamic>? response, String fallback) {
    if (response == null) {
      return fallback;
    }
    final status = response['_status'];
    if (status == 200) {
      return null;
    }
    final error = response['error'];
    if (error is String && error.trim().isNotEmpty) {
      return error;
    }
    return '$fallback (HTTP $status)';
  }

  void close() {
    _client.close(force: true);
  }
}

// ---------------------------------------------------------------------------
// Экран
// ---------------------------------------------------------------------------
class _HomeScreen extends StatefulWidget {
  const _HomeScreen();

  @override
  State<_HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<_HomeScreen>
    with WindowListener, tray.TrayListener {
  static const String _systemProfile = 'maintroll.bat';

  final _CoreApi _api = _CoreApi();
  final List<_Profile> _profiles = [const _Profile(file: _systemProfile)];

  bool _active = false;
  int _selected = 0;

  // Настройки (troll_obhodfot\settings.json).
  bool _autoStart = false;
  bool _runOnOpen = false;
  bool _minimizeToTray = false;
  bool _dnsProtection = false;
  String _dnsProvider = 'cloudflare';
  String _dnsCustomPrimary = '';
  String _dnsCustomSecondary = '';
  String _dnsCustomDoH = '';
  bool _autoRestartNetwork = true;
  bool _telegramFix = true;
  bool _autoApplyAutotest = false;
  bool _settingsLoaded = false;
  bool _autoBypassStarted = false;
  String? _lastProfile;
  String? _settingsNote;
  Map<String, dynamic>? _dnsState;
  Map<String, dynamic>? _autostartState;
  Map<String, dynamic>? _serviceState;
  Map<String, dynamic>? _telegramHostsState;

  // Защита от спама модальных окон и повторных запусков процессов.
  bool _isDialogOpen = false;
  bool _languageDialogOpen = false;
  bool _isEditorOpen = false;
  bool _importing = false;
  bool _settingsSaving = false;
  StateSetter? _profilesDialogSetState;
  StateSetter? _settingsDialogSetState;

  // Автоподбор профилей.
  bool _isAutoTesting = false;
  bool _autoTestStarting = false;
  String? _autoTestCurrent;
  int _autoTestDone = 0;
  int _autoTestTotal = 0;
  Map<String, Map<String, dynamic>> _autoTestResults = {};
  String? _autoTestBest;
  int? _autoTestBestLatency;
  bool _autoTestApplied = false;
  bool _autoTestCached = false;
  String? _autoTestMessage;
  String? _autoTestError;
  Timer? _autoTestTimer;
  int _autoTestMisses = 0;

  // Автовосстановление после сбоя сервисов.
  bool _autoRecoveryRunning = false;
  bool _autoRecoveryOutageHandled = false;

  // Трей.
  bool _trayReady = false;
  bool _exiting = false;

  bool _diagVisible = true;
  bool _booting = true;
  bool _diagFailed = false;
  double _progress = 0.08;
  String _status = t(
    'Проверка системы: Windows...',
    'Checking system: Windows...',
  );
  int? _ping;
  bool _networkOk = true;
  bool _pingBusy = false;
  String _osVersion = '';

  // Автообновление: проверяем релиз при запуске и сразу скачиваем установщик.
  _UpdateInfo? _startupUpdate;
  File? _updateFile;
  bool _updateDownloading = false;
  bool _updateInstalling = false;
  int _updateReceived = 0;
  int? _updateTotal;
  String? _updateError;

  // Состояние core.exe
  String? _activeProfile;
  String? _backendError;
  String? _operationStatus;
  bool _backendReady = false;
  bool _isAdmin = false;
  bool _busy = false;
  bool _startingBackend = false;
  bool _polling = false;
  bool _shutdownStarted = false;
  bool _apiClosed = false;
  Future<bool>? _ensureBackendFuture;
  Future<void>? _recoveringBackend;
  DateTime? _lastRecoveryAt;
  Timer? _statusTimer;
  Timer? _pingTimer;
  Timer? _availabilityTimer;
  Timer? _availabilityWarmupTimer;
  int _statusFailures = 0;

  // Реальная доступность ключевых сервисов и события движка/трея.
  static const List<String> _watchedServiceSlugs = <String>[
    'youtube',
    'discord',
    'telegram',
  ];
  static const Duration _availabilityCheckInterval = Duration(seconds: 60);
  static const Duration _availabilityWarmup = Duration(seconds: 6);
  static const Duration _availabilityRetryDelay = Duration(seconds: 1);
  static const int _availabilityAttempts = 3;
  Map<String, _ServiceCheckResult> _availability =
      <String, _ServiceCheckResult>{};
  bool _availabilityBusy = false;
  DateTime? _availabilityAt;
  final Map<String, int> _availabilityBrokenStreak = <String, int>{};
  final Set<String> _availabilityNotifiedBroken = <String>{};
  int _availabilityGeneration = 0;
  int _watchdogRestarts = 0;
  bool _watchdogSeen = false;
  bool _engineFound = false;

  @override
  void initState() {
    super.initState();
    _singleInstanceShow = _showFromTray;
    if (_pendingShowRequest) {
      _pendingShowRequest = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          unawaited(_showFromTray());
        }
      });
    }
    _osVersion = Platform.operatingSystemVersion;
    windowManager.addListener(this);
    appLanguage.addListener(_onLanguageChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _maybeShowLanguageConfirm();
      }
    });
    _runDiagnostics();
    unawaited(_bootstrapBackend());
    unawaited(_initTray());
    unawaited(_autoUpdateOnStartup());
    _statusTimer = Timer.periodic(
      const Duration(seconds: 2),
      (_) => unawaited(_pollStatus()),
    );
    _pingTimer = Timer.periodic(const Duration(seconds: 25), (_) {
      if (!_booting && !_diagVisible) {
        unawaited(_refreshPing(silent: true));
      }
    });
    _availabilityTimer = Timer.periodic(_availabilityCheckInterval, (_) {
      if (!_booting && !_diagVisible && _active && !_busy && !_isAutoTesting) {
        unawaited(_refreshAvailability());
      }
    });
  }

  @override
  void dispose() {
    _statusTimer?.cancel();
    _pingTimer?.cancel();
    _availabilityTimer?.cancel();
    _availabilityWarmupTimer?.cancel();
    _autoTestTimer?.cancel();
    appLanguage.removeListener(_onLanguageChanged);
    if (_singleInstanceShow == _showFromTray) {
      _singleInstanceShow = null;
    }
    try {
      _singleInstanceServer?.close();
    } catch (_) {}
    _singleInstanceServer = null;
    windowManager.removeListener(this);
    if (_trayReady) {
      tray.trayManager.removeListener(this);
      unawaited(tray.trayManager.destroy());
    }
    _closeApi();
    super.dispose();
  }

  void _onLanguageChanged() {
    if (!mounted) {
      return;
    }
    setState(() {
      _operationStatus = null;
      _settingsNote = null;
      _autoTestMessage = null;
      _autoTestError = null;
      _updateError = null;
      _status = _relocalizeStatus(_status);
      _backendError = _relocalizeKnownError(_backendError);
    });
    _profilesDialogSetState?.call(() {});
    unawaited(_updateTrayMenu());
  }

  String _relocalizeStatus(String value) {
    final sysRu = 'Проверка системы: $_osLabel...';
    final sysEn = 'Checking system: $_osLabel...';
    if (value.startsWith('Проверка системы:') ||
        value.startsWith('Checking system:')) {
      return t(sysRu, sysEn);
    }
    const netRu = 'Проверка сети...';
    const netEn = 'Checking network...';
    if (matchesTr(value, netRu, netEn)) {
      return t(netRu, netEn);
    }
    final ping = _ping;
    final pingRu = 'Сеть доступна • Задержка: $ping мс';
    final pingEn = 'Network available • Latency: $ping ms';
    if (ping != null &&
        (value == 'Сеть доступна • Задержка: $ping мс' ||
            value == 'Network available • Latency: $ping ms' ||
            value == 'Сеть доступна • Пинг: $ping мс' ||
            value == 'Network available • Ping: $ping ms')) {
      return t(pingRu, pingEn);
    }
    const offRu = 'Нет подключения к сети';
    const offEn = 'No network connection';
    if (matchesTr(value, offRu, offEn)) {
      return t(offRu, offEn);
    }
    return value;
  }

  String? _localizeAutotestMessage(String? message) {
    if (message == null) {
      return null;
    }
    final text = message.trim();
    if (text.isEmpty) {
      return message;
    }
    final test = RegExp(r'^Тест: (.+) \((\d+)/(\d+)\)$').firstMatch(text);
    if (test != null) {
      final name = test.group(1);
      final step = test.group(2);
      final total = test.group(3);
      return t('Тест: $name ($step/$total)', 'Testing: $name ($step/$total)');
    }
    final skip = RegExp(r'^Пропуск: (.+)$').firstMatch(text);
    if (skip != null) {
      final name = skip.group(1);
      return t('Пропуск: $name', 'Skipping: $name');
    }
    if (text == 'Автоподбор запущен') {
      return t('Автоподбор запущен', 'Auto-selection started');
    }
    if (text == 'Остановка автоподбора...') {
      return t('Остановка автоподбора...', 'Stopping auto-selection...');
    }
    if (text == 'Автоподбор отменён') {
      return t('Автоподбор отменён', 'Auto-selection cancelled');
    }
    if (text == 'Все профили пропущены') {
      return t('Все профили пропущены', 'All profiles skipped');
    }
    if (text == 'Автоподбор профилей...') {
      return t('Автоподбор профилей...', 'Auto-selecting profiles...');
    }
    return message;
  }

  String? _relocalizeKnownError(String? value) {
    if (value == null) {
      return null;
    }
    const engineRu = 'Движок troll_obhodfot не найден';
    const engineEn = 'troll_obhodfot engine not found';
    if (matchesTr(value, engineRu, engineEn)) {
      return t(engineRu, engineEn);
    }
    const missingRu =
        'core.exe не найден. Запустите core.exe от имени администратора';
    const missingEn = 'core.exe not found. Run core.exe as administrator';
    if (matchesTr(value, missingRu, missingEn)) {
      return t(missingRu, missingEn);
    }
    const noReplyRu =
        'core.exe не отвечает. Запустите core.exe от имени администратора';
    const noReplyEn =
        'core.exe is not responding. Run core.exe as administrator';
    if (matchesTr(value, noReplyRu, noReplyEn)) {
      return t(noReplyRu, noReplyEn);
    }
    const adminRu = 'Запустите core.exe от имени администратора';
    const adminEn = 'Run core.exe as administrator';
    if (matchesTr(value, adminRu, adminEn)) {
      return t(adminRu, adminEn);
    }
    const noProfileRu = 'Профиль не выбран';
    const noProfileEn = 'No profile selected';
    if (matchesTr(value, noProfileRu, noProfileEn)) {
      return t(noProfileRu, noProfileEn);
    }
    const readBatRu = 'Не удалось прочитать выбранный .bat';
    const readBatEn = 'Could not read the selected .bat';
    if (matchesTr(value, readBatRu, readBatEn)) {
      return t(readBatRu, readBatEn);
    }
    return value;
  }

  void _maybeShowLanguageConfirm() {
    if (!mounted) {
      return;
    }
    // Язык и предупреждение показываем только один раз: после подтверждения
    // выбор сохраняется в ui.json и больше не спрашивается.
    if (languageConfirmed && warningAccepted) {
      return;
    }
    unawaited(_showLanguageConfirmDialog());
  }

  Future<void> _showLanguageConfirmDialog() async {
    if (_languageDialogOpen) {
      return;
    }
    _languageDialogOpen = true;
    _isDialogOpen = true;
    try {
      await showDialog<void>(
        context: context,
        barrierColor: _barrierColor,
        barrierDismissible: false,
        builder: (_) => PopScope(
          canPop: false,
          child: _FirstRunDialog(askLanguage: !languageConfirmed),
        ),
      );
    } finally {
      _languageDialogOpen = false;
      _isDialogOpen = false;
    }
  }

  // -------------------------------------------------------------------------
  // Связь с core.exe
  // -------------------------------------------------------------------------

  String get _selectedFile {
    if (_profiles.isEmpty) {
      return '';
    }
    if (_selected < 0 || _selected >= _profiles.length) {
      return _profiles.first.file;
    }
    return _profiles[_selected].file;
  }

  String get _statusLine {
    if (_isAutoTesting) {
      if (_autoTestCurrent != null) {
        return t(
          'Тест: $_autoTestCurrent ($_autoTestDone/$_autoTestTotal)...',
          'Testing: $_autoTestCurrent ($_autoTestDone/$_autoTestTotal)...',
        );
      }
      return _autoTestMessage ??
          t('Автоподбор профилей...', 'Auto-selecting profiles...');
    }
    if (_operationStatus != null) {
      return _operationStatus!;
    }
    if (_busy) {
      return t('Подключение к core.exe...', 'Connecting to core.exe...');
    }
    if (_backendError != null) {
      return _backendError!;
    }
    if (!_backendReady) {
      return t(
        'Запустите core.exe от имени администратора',
        'Run core.exe as administrator',
      );
    }
    if (!_isAdmin) {
      return t(
        'Запустите core.exe от имени администратора',
        'Run core.exe as administrator',
      );
    }
    final activeProfile = _active
        ? (_activeProfile ?? _selectedFile)
        : _selectedFile;
    if (_active) {
      final overall = _availabilityOverall;
      if (overall == 'working') {
        return t(
          'Включено • $activeProfile • сервисы доступны',
          'Enabled • $activeProfile • services are available',
        );
      }
      if (overall == 'broken' || overall == 'partial') {
        final names = _availabilityProblemNames().join(', ');
        if (overall == 'broken') {
          return t(
            'Фильтр запущен, но сервисы недоступны: $names',
            'Bypass is running, but services are unavailable: $names',
          );
        }
        return t(
          'Фильтр запущен, но сервисы работают с ограничениями: $names',
          'Bypass is running, but services are limited: $names',
        );
      }
      if (_availabilityBusy) {
        return t(
          'Включено • $activeProfile • проверка сервисов...',
          'Enabled • $activeProfile • checking services...',
        );
      }
    }
    final stateLabel = _active
        ? t('Включено', 'Enabled')
        : t('Отключено', 'Disabled');
    return '$stateLabel • $activeProfile';
  }

  String? get _availabilityOverall {
    if (!_watchedServiceSlugs.every(_availability.containsKey)) {
      return null;
    }
    var working = 0;
    var partial = 0;
    var broken = 0;
    for (final slug in _watchedServiceSlugs) {
      final status = _availability[slug]?.status ?? 'broken';
      if (status == 'working') {
        working++;
      } else if (status == 'partial') {
        partial++;
      } else {
        broken++;
      }
    }
    if (working == _watchedServiceSlugs.length) {
      return 'working';
    }
    if (broken > 0) {
      return 'broken';
    }
    if (partial > 0) {
      return 'partial';
    }
    return null;
  }

  String _serviceName(String slug) {
    switch (slug) {
      case 'youtube':
        return 'YouTube';
      case 'discord':
        return 'Discord';
      case 'telegram':
        return 'Telegram';
      default:
        return slug;
    }
  }

  List<String> _availabilityProblemNames() {
    return <String>[
      for (final slug in _watchedServiceSlugs)
        if (_availability[slug]?.status != 'working') _serviceName(slug),
    ];
  }

  String _availabilityMark(String slug) {
    final status = _availability[slug]?.status;
    switch (status) {
      case 'working':
        return '✓';
      case 'partial':
        return '!';
      case 'broken':
        return '×';
      default:
        return '…';
    }
  }

  String get _availabilityCompact =>
      'YT ${_availabilityMark('youtube')}  DC ${_availabilityMark('discord')}  TG ${_availabilityMark('telegram')}';

  String _availabilityLatencySuffix(String slug) {
    final latency = _availability[slug]?.latencyMs;
    return latency == null ? '' : ' $latency ${t('мс', 'ms')}';
  }

  String get _serviceTrayLabel {
    if (!_active) {
      return t('Сервисы: обход выключен', 'Services: bypass is off');
    }
    if (_availabilityOverall == null) {
      return _availabilityBusy
          ? t('Сервисы: проверка...', 'Services: checking...')
          : t('Сервисы: нет данных', 'Services: no data');
    }
    final prefix = _availabilityOverall == 'working'
        ? t('Сервисы', 'Services')
        : t('Сервисы (есть проблемы)', 'Services (issues)');
    return '$prefix: $_availabilityCompact';
  }

  Future<void> _notifyBypassStopped(String? profile) async {
    if (_exiting) {
      return;
    }
    _autoRecoveryOutageHandled = false;
    final name = profile ?? _selectedFile;
    await _showTrayNotification(
      t('Обход остановлен', 'Bypass stopped'),
      t(
        'Фильтр winws2.exe остановлен. Профиль: $name',
        'The winws2.exe filter has stopped. Profile: $name',
      ),
    );
  }

  Future<void> _notifyEngineRestarted(String? reason) async {
    if (_exiting) {
      return;
    }
    final profile = _activeProfile ?? _selectedFile;
    final detail = switch (reason) {
      'engine process exited' => t(
        'процесс winws2.exe завершился',
        'winws2.exe process exited',
      ),
      'engine hangs / parent process exited' => t(
        'зависание движка',
        'engine hang',
      ),
      _ => null,
    };
    final message = detail == null
        ? t(
            'Профиль $profile перезапущен автоматически.',
            'Profile $profile was restarted automatically.',
          )
        : t(
            'Профиль $profile перезапущен автоматически: $detail.',
            'Profile $profile was restarted automatically: $detail.',
          );
    await _showTrayNotification(
      t('Движок перезапущен', 'Engine restarted'),
      message,
    );
  }

  void _notifyAvailabilityChanges(Map<String, _ServiceCheckResult> results) {
    final newlyBroken = <String>[];
    var allWorking = true;
    for (final slug in _watchedServiceSlugs) {
      final status = results[slug]?.status ?? 'broken';
      if (status != 'working') {
        allWorking = false;
      }
      if (status == 'broken') {
        final streak = (_availabilityBrokenStreak[slug] ?? 0) + 1;
        _availabilityBrokenStreak[slug] = streak;
        // Уведомляем только после двух неудачных проверок подряд, чтобы
        // одиночный таймаут не пугал пользователя.
        if (streak >= 2 && !_availabilityNotifiedBroken.contains(slug)) {
          _availabilityNotifiedBroken.add(slug);
          newlyBroken.add(_serviceName(slug));
        }
      } else {
        _availabilityBrokenStreak[slug] = 0;
        _availabilityNotifiedBroken.remove(slug);
      }
    }
    if (allWorking) {
      _autoRecoveryOutageHandled = false;
    }
    if (newlyBroken.isEmpty) {
      return;
    }
    unawaited(
      _showTrayNotification(
        t('Сервис недоступен', 'Service unavailable'),
        t(
          'При включённом обходе не отвечает: ${newlyBroken.join(', ')}.',
          'Unavailable while bypass is enabled: ${newlyBroken.join(', ')}.',
        ),
      ),
    );
    _maybeAutoRecoverFromOutage();
  }

  /// При подтверждённой недоступности сервисов запускает автоподбор и
  /// включает лучший рабочий профиль — один раз на сбой.
  void _maybeAutoRecoverFromOutage() {
    if (!mounted || !_active || _exiting) {
      return;
    }
    if (_autoRecoveryOutageHandled ||
        _autoRecoveryRunning ||
        _isAutoTesting ||
        _autoTestStarting ||
        _busy) {
      return;
    }
    if (!_backendReady || _backendError != null || _profiles.isEmpty) {
      return;
    }
    _autoRecoveryOutageHandled = true;
    unawaited(_startAutoRecovery());
  }

  Future<void> _startAutoRecovery() async {
    if (!mounted || !_active || _exiting) {
      return;
    }
    unawaited(
      _showTrayNotification(
        t('Восстановление обхода', 'Bypass recovery'),
        t(
          'Сервисы недоступны — запускаю автоподбор профиля.',
          'Services are unavailable — starting profile auto-selection.',
        ),
      ),
    );
    _autoRecoveryRunning = true;
    await _startAutotest();
    if (!_isAutoTesting && _autoRecoveryRunning) {
      _autoRecoveryRunning = false;
    }
  }

  void _resetAvailability() {
    _availabilityWarmupTimer?.cancel();
    _availabilityWarmupTimer = null;
    _availabilityGeneration++;
    _availability = <String, _ServiceCheckResult>{};
    _availabilityAt = null;
    _availabilityBusy = false;
    _availabilityBrokenStreak.clear();
    _availabilityNotifiedBroken.clear();
  }

  String _availabilityText(String slug) {
    switch (_availability[slug]?.status) {
      case 'working':
        return t('доступен', 'available');
      case 'partial':
        return t('ограниченно', 'limited');
      case 'broken':
        return t('недоступен', 'unavailable');
      default:
        return _availabilityBusy
            ? t('проверка...', 'checking...')
            : t('нет данных', 'no data');
    }
  }

  Future<void> _refreshAvailability({bool force = false}) async {
    if (_availabilityBusy || !mounted) {
      return;
    }
    if (force) {
      _availabilityWarmupTimer?.cancel();
      _availabilityWarmupTimer = null;
    }
    final now = DateTime.now();
    if (!force &&
        _availabilityAt != null &&
        now.difference(_availabilityAt!) < _availabilityCheckInterval) {
      return;
    }
    final generation = _availabilityGeneration;
    _availabilityBusy = true;
    if (mounted) {
      setState(() {});
      unawaited(_updateTrayMenu());
    }
    try {
      final entries = <_ServiceEntry>[
        for (final entry in _serviceCatalog)
          if (_watchedServiceSlugs.contains(entry.slug)) entry,
      ];
      Map<String, _ServiceCheckResult>? lastResults;
      for (var attempt = 0; attempt < _availabilityAttempts; attempt++) {
        final results = await _ServiceChecker.checkAll(entries);
        if (!mounted || generation != _availabilityGeneration) {
          return;
        }
        lastResults = results;
        final allWorking = _watchedServiceSlugs.every(
          (slug) => results[slug]?.status == 'working',
        );
        if (allWorking || attempt == _availabilityAttempts - 1) {
          break;
        }
        await Future<void>.delayed(_availabilityRetryDelay);
        if (!mounted || generation != _availabilityGeneration) {
          return;
        }
      }
      if (lastResults == null ||
          !mounted ||
          generation != _availabilityGeneration) {
        return;
      }
      setState(() {
        _availability = lastResults!;
        _availabilityAt = DateTime.now();
      });
      if (_active) {
        _notifyAvailabilityChanges(lastResults);
      }
    } catch (_) {
      // Проверка недоступности не должна ломать интерфейс.
    } finally {
      if (generation == _availabilityGeneration) {
        _availabilityBusy = false;
        if (mounted) {
          setState(() {});
          unawaited(_updateTrayMenu());
        }
      }
    }
  }

  void _scheduleAvailabilityCheck({bool force = true}) {
    _availabilityWarmupTimer?.cancel();
    // Даём winws2 время применить правила и прогреться, прежде чем судить
    // о недоступности сервисов.
    _availabilityWarmupTimer = Timer(_availabilityWarmup, () {
      _availabilityWarmupTimer = null;
      if (!mounted || !_active || _exiting) {
        return;
      }
      unawaited(_refreshAvailability(force: force));
    });
  }

  String _friendlyError(String error) {
    final lower = error.toLowerCase();
    if (lower.contains('администратор') ||
        lower.contains('access is denied') ||
        lower.contains('отказано в доступе') ||
        lower.contains('elevat')) {
      return t(
        'Запустите core.exe от имени администратора',
        'Run core.exe as administrator',
      );
    }
    if (lower.contains('ни один профиль не открыл')) {
      return t(
        'Ни один профиль не открыл все проверяемые сервисы '
            '(YouTube, Discord, Telegram)',
        'No profile opened all checked services '
            '(YouTube, Discord, Telegram)',
      );
    }
    if (lower.contains('все профили пропущены')) {
      return t('Все профили пропущены', 'All profiles skipped');
    }
    return error;
  }

  /// Снимок полей статуса, которые видны в интерфейсе. Нужен, чтобы
  /// двухсекундный опрос не перестраивал всё окно, когда ничего не изменилось.
  String _statusSnapshot() => jsonEncode(<Object?>[
    _backendReady,
    _isAdmin,
    _engineFound,
    _active,
    _activeProfile,
    _lastProfile,
    _selected,
    _backendError,
    _watchdogRestarts,
  ]);

  /// Подпись карты состояния без изменчивого timestamp проверки DNS.
  String _statusMapSignature(Map<String, dynamic>? map) {
    if (map == null) {
      return '';
    }
    if (!map.containsKey('checked_at')) {
      return jsonEncode(map);
    }
    final copy = Map<String, dynamic>.from(map)..remove('checked_at');
    return jsonEncode(copy);
  }

  void _applyStatus(Map<String, dynamic> status) {
    final running = status['running'] == true;
    final admin = status['is_admin'] == true;
    final engine = status['engine_found'] == true;
    final rawProfile = status['active_profile'];
    final active = rawProfile is String ? rawProfile.trim() : '';
    final restartsRaw = status['watchdog_restarts'];
    final restarts = restartsRaw is num ? restartsRaw.toInt() : 0;
    final reasonRaw = status['watchdog_last_reason'];
    final reason = reasonRaw is String ? reasonRaw : null;
    final wasActive = _active;
    final wasActiveProfile = _activeProfile;

    _isAdmin = admin;
    _engineFound = engine;
    _active = running;

    if (running && active.isNotEmpty) {
      _activeProfile = active;
      _lastProfile = active;
      if (!_busy) {
        final index = _profiles.indexWhere((profile) => profile.file == active);
        if (index >= 0) {
          _selected = index;
        }
      }
    } else if (!running) {
      _activeProfile = null;
    }

    if (!engine) {
      _backendError = t(
        'Движок troll_obhodfot не найден',
        'troll_obhodfot engine not found',
      );
    } else if (matchesTr(
      _backendError,
      'Движок troll_obhodfot не найден',
      'troll_obhodfot engine not found',
    )) {
      _backendError = null;
    }

    var restarted = false;
    if (!_watchdogSeen) {
      _watchdogSeen = true;
      _watchdogRestarts = restarts;
    } else if (restarts > _watchdogRestarts) {
      _watchdogRestarts = restarts;
      restarted = true;
      unawaited(_notifyEngineRestarted(reason));
    }

    final activeChanged =
        wasActive && _active && wasActiveProfile != _activeProfile;
    if (_active && (!wasActive || activeChanged || restarted)) {
      _resetAvailability();
      _scheduleAvailabilityCheck();
    } else if (!_active && wasActive) {
      _resetAvailability();
      unawaited(_notifyBypassStopped(wasActiveProfile ?? _selectedFile));
    }

    if (wasActive != _active ||
        wasActiveProfile != _activeProfile ||
        restarted) {
      unawaited(_updateTrayMenu());
    }
  }

  Future<void> _bootstrapBackend() async {
    final ready = await _ensureBackend();
    if (!ready || !mounted) {
      return;
    }
    await _reloadProfiles();
    await _refreshStatusQuiet();
    await _loadSettings();
    await _loadAutotestCache();
  }

  Future<bool> _ensureBackend({
    bool allowLaunch = true,
    bool allowElevated = true,
  }) {
    if (!allowLaunch) {
      return _ensureBackendNow(allowLaunch: false, allowElevated: false);
    }
    final pending = _ensureBackendFuture;
    if (pending != null) {
      return pending;
    }
    final future = _ensureBackendNow(
      allowLaunch: true,
      allowElevated: allowElevated,
    );
    _ensureBackendFuture = future;
    unawaited(
      future.whenComplete(() {
        if (identical(_ensureBackendFuture, future)) {
          _ensureBackendFuture = null;
        }
      }),
    );
    return future;
  }

  Future<bool> _ensureBackendNow({
    required bool allowLaunch,
    required bool allowElevated,
  }) async {
    // 1. Быстрый опрос уже запущенного сервиса.
    var status = await _api.status();
    if (status != null) {
      if (status['is_admin'] != true && allowElevated) {
        final corePath = _findCoreExe();
        if (corePath != null) {
          await _restartCoreWithAdmin(corePath);
          status = await _api.status();
        }
      }
      if (status != null) {
        final readyStatus = status;
        if (mounted) {
          setState(() {
            _backendReady = true;
            _backendError = null;
            _applyStatus(readyStatus);
          });
        }
        return true;
      }
    }

    if (!allowLaunch) {
      return false;
    }

    // 2. Автоподъём core.exe с правами администратора.
    _startingBackend = true;
    if (!_busy && mounted) {
      setState(() {
        _backendError = null;
        _operationStatus = t('Запуск core.exe...', 'Starting core.exe...');
      });
    }

    try {
      final corePath = _findCoreExe();
      if (corePath == null) {
        if (mounted) {
          setState(() {
            _backendReady = false;
            _backendError = t(
              'core.exe не найден. Запустите core.exe от имени администратора',
              'core.exe not found. Run core.exe as administrator',
            );
          });
        }
        return false;
      }

      // Сначала пробуем поднять core.exe фоновой задачей планировщика —
      // это запуск с правами администратора без запроса UAC.
      var launched = await _launchCoreViaTask();
      if (!launched && allowElevated) {
        launched = await _launchCoreElevated(corePath);
      }
      if (!launched) {
        if (mounted) {
          setState(() {
            _backendReady = false;
            _backendError = t(
              'Запустите core.exe от имени администратора',
              'Run core.exe as administrator',
            );
          });
        }
        return false;
      }

      await Future<void>.delayed(const Duration(milliseconds: 500));
      for (var i = 0; i < 12; i++) {
        final status = await _api.status();
        if (status != null) {
          if (status['is_admin'] != true && allowElevated) {
            await _restartCoreWithAdmin(corePath);
            final elevatedStatus = await _api.status();
            if (elevatedStatus != null) {
              if (mounted) {
                setState(() {
                  _backendReady = true;
                  _backendError = null;
                  _applyStatus(elevatedStatus);
                });
              }
              return true;
            }
          }
          if (mounted) {
            setState(() {
              _backendReady = true;
              _backendError = null;
              _applyStatus(status);
            });
          }
          return true;
        }
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }

      // Задача могла не сработать (например, её нет) — пробуем обычный
      // запуск с UAC.
      if (allowElevated && await _launchCoreElevated(corePath)) {
        await Future<void>.delayed(const Duration(milliseconds: 600));
        for (var i = 0; i < 8; i++) {
          final status = await _api.status();
          if (status != null) {
            if (mounted) {
              setState(() {
                _backendReady = true;
                _backendError = null;
                _applyStatus(status);
              });
            }
            return true;
          }
          await Future<void>.delayed(const Duration(milliseconds: 350));
        }
      }

      if (mounted) {
        setState(() {
          _backendReady = false;
          _backendError = t(
            'Запустите core.exe от имени администратора',
            'Run core.exe as administrator',
          );
        });
      }
      return false;
    } finally {
      _startingBackend = false;
      if (!_busy && mounted) {
        setState(() => _operationStatus = null);
      }
    }
  }

  // Перезапускает core.exe с повышенными правами: сначала штатно гасит
  // текущий экземпляр, затем пробует задачу планировщика (без UAC), а при
  // её отсутствии или нехватке прав — обычный запуск с запросом UAC.
  Future<bool> _restartCoreWithAdmin(String corePath) async {
    final wasStarting = _startingBackend;
    _startingBackend = true;
    final previousOperation = _operationStatus;
    if (!_busy && mounted) {
      setState(() {
        _backendError = null;
        _operationStatus = t(
          'Перезапуск core.exe с правами администратора...',
          'Restarting core.exe as administrator...',
        );
      });
    }
    try {
      await _api.shutdown();
      await _waitCoreStopped();

      if (await _launchCoreViaTask()) {
        final status = await _waitCoreStatus(
          12,
          const Duration(milliseconds: 300),
        );
        if (status != null && status['is_admin'] == true) {
          return true;
        }
        if (status != null) {
          // Задача подняла core.exe без прав администратора — останавливаем
          // его и пробуем UAC-запуск.
          await _api.shutdown();
          await _waitCoreStopped();
        }
      }

      if (await _launchCoreElevated(corePath)) {
        final status = await _waitCoreStatus(
          16,
          const Duration(milliseconds: 350),
        );
        if (status != null && status['is_admin'] == true) {
          return true;
        }
      }
      return false;
    } finally {
      _startingBackend = wasStarting;
      if (!wasStarting && !_busy && mounted) {
        setState(() => _operationStatus = previousOperation);
      }
    }
  }

  Future<void> _waitCoreStopped() async {
    for (var i = 0; i < 12; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 150));
      if (await _api.status() == null) {
        return;
      }
    }
    // core.exe не ответил на /shutdown — принудительно освобождаем порт.
    try {
      await Process.run(
        'taskkill.exe',
        <String>['/F', '/IM', 'core.exe'],
        stdoutEncoding: systemEncoding,
        stderrEncoding: systemEncoding,
      ).timeout(const Duration(seconds: 5));
    } catch (_) {
      // ignore
    }
    for (var i = 0; i < 8; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 150));
      if (await _api.status() == null) {
        return;
      }
    }
  }

  Future<Map<String, dynamic>?> _waitCoreStatus(
    int attempts,
    Duration interval,
  ) async {
    for (var i = 0; i < attempts; i++) {
      await Future<void>.delayed(interval);
      if (!mounted || _exiting) {
        return null;
      }
      final status = await _api.status();
      if (status != null) {
        return status;
      }
    }
    return null;
  }

  String? _findCoreExe() {
    final candidates = <String>[];
    final separator = Platform.pathSeparator;

    try {
      final appDir = File(Platform.resolvedExecutable).parent;
      candidates.add('${appDir.path}${separator}core.exe');
      // В отладочной сборке core.exe лежит в backend_go проекта.
      if (kDebugMode) {
        candidates.add(
          '${appDir.parent.parent.parent.parent.parent.path}'
          '${separator}backend_go${separator}core.exe',
        );
        candidates.add(
          '${Directory.current.path}${separator}backend_go${separator}core.exe',
        );
      }
    } catch (_) {
      // ignore
    }

    for (final candidate in candidates) {
      try {
        if (File(candidate).existsSync()) {
          return candidate;
        }
      } catch (_) {
        // ignore
      }
    }
    return null;
  }

  Future<bool> _launchCoreViaTask() async {
    try {
      final result = await Process.run(
        'powershell.exe',
        <String>[
          '-NoProfile',
          '-WindowStyle',
          'Hidden',
          '-Command',
          "& schtasks.exe /Run /TN 'obhodfot-core' *> \$null; exit \$LASTEXITCODE",
        ],
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      ).timeout(const Duration(seconds: 12));
      return result.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _launchCoreElevated(String path) async {
    try {
      final escaped = path.replaceAll("'", "''");
      final result = await Process.run(
        'powershell',
        <String>[
          '-NoProfile',
          '-WindowStyle',
          'Hidden',
          '-Command',
          "try { Start-Process -FilePath '$escaped' -Verb RunAs -WindowStyle Hidden -ErrorAction Stop; exit 0 } catch { exit 1 }",
        ],
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      ).timeout(const Duration(seconds: 30));
      return result.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  Future<void> _reloadProfiles({String? preferFile}) async {
    final loaded = await _api.profiles();
    if (!mounted || loaded == null || loaded.isEmpty) {
      return;
    }
    setState(() {
      final keep = preferFile ?? _selectedFile;
      _profiles
        ..clear()
        ..addAll(loaded);

      var index = _profiles.indexWhere((profile) => profile.file == keep);
      if (index < 0 && _activeProfile != null) {
        index = _profiles.indexWhere(
          (profile) => profile.file == _activeProfile,
        );
      }
      if (index < 0) {
        index = 0;
      }
      _selected = index;
    });
    unawaited(_updateTrayMenu());
  }

  Future<void> _pollStatus() async {
    if (_polling || _busy || _startingBackend) {
      return;
    }
    _polling = true;
    try {
      final status = await _api.status();
      if (!mounted) {
        return;
      }
      if (status == null) {
        _statusFailures++;
        if (_backendReady && _statusFailures >= 3) {
          setState(() {
            _backendReady = false;
            _active = false;
            _activeProfile = null;
            _backendError = t(
              'core.exe не отвечает. Запустите core.exe от имени администратора',
              'core.exe is not responding. Run core.exe as administrator',
            );
          });
          _scheduleBackendRecovery();
        }
        return;
      }
      _statusFailures = 0;
      _lastRecoveryAt = null;
      final before = _statusSnapshot();
      _backendReady = true;
      _applyStatus(status);
      if (matchesTr(
        _backendError,
        'core.exe не отвечает. Запустите core.exe от имени администратора',
        'core.exe is not responding. Run core.exe as administrator',
      )) {
        _backendError = null;
      }
      if (before != _statusSnapshot()) {
        setState(() {});
      }
      if (!_settingsLoaded) {
        unawaited(_loadSettings());
      }
      // Ядро сбросило кэш (например, после смены сети) — убираем устаревший
      // результат из окна, не запуская новый перебор.
      if (_autoTestCached &&
          status['autotest_cached'] != true &&
          status['autotest'] != true) {
        setState(() {
          _autoTestCached = false;
          _autoTestResults = {};
          _autoTestBest = null;
          _autoTestBestLatency = null;
          _autoTestApplied = false;
          _autoTestMessage = null;
          _autoTestError = null;
          _autoTestDone = 0;
          _autoTestTotal = 0;
        });
        _profilesDialogSetState?.call(() {});
      }
      if (status['autotest'] == true &&
          !_isAutoTesting &&
          _autoTestTimer == null) {
        unawaited(_attachToBackendAutotest());
      }
    } finally {
      _polling = false;
    }
  }

  // Если core.exe неожиданно завершился, пробуем тихо поднять его фоновой
  // задачей планировщика (без UAC-запроса). Не чаще раза в 20 секунд.
  void _scheduleBackendRecovery() {
    if (_recoveringBackend != null || _exiting || !mounted) {
      return;
    }
    final now = DateTime.now();
    final last = _lastRecoveryAt;
    if (last != null && now.difference(last) < const Duration(seconds: 20)) {
      return;
    }
    _lastRecoveryAt = now;
    final future = () async {
      if (_findCoreExe() == null) {
        return;
      }
      final launched = await _launchCoreViaTask();
      if (!launched) {
        return;
      }
      for (var i = 0; i < 10; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 350));
        if (!mounted || _exiting) {
          return;
        }
        final status = await _api.status();
        if (status != null) {
          _statusFailures = 0;
          _lastRecoveryAt = null;
          if (mounted) {
            setState(() {
              _backendReady = true;
              _backendError = null;
              _applyStatus(status);
            });
          }
          return;
        }
      }
    }();
    _recoveringBackend = future;
    unawaited(
      future.whenComplete(() {
        if (identical(_recoveringBackend, future)) {
          _recoveringBackend = null;
        }
      }),
    );
  }

  Future<void> _refreshStatusQuiet() async {
    final status = await _api.status();
    if (!mounted || status == null) {
      return;
    }
    _statusFailures = 0;
    _lastRecoveryAt = null;
    final before = _statusSnapshot();
    _backendReady = true;
    _applyStatus(status);
    if (matchesTr(
      _backendError,
      'core.exe не отвечает. Запустите core.exe от имени администратора',
      'core.exe is not responding. Run core.exe as administrator',
    )) {
      _backendError = null;
    }
    if (before != _statusSnapshot()) {
      setState(() {});
    }
  }

  // -------------------------------------------------------------------------
  // Настройки
  // -------------------------------------------------------------------------

  void _applySettingsSnapshot(Map<dynamic, dynamic> raw) {
    _autoStart = raw['autostart_windows'] == true;
    _runOnOpen = raw['autostart_bypass'] == true;
    _minimizeToTray = raw['minimize_to_tray'] == true;
    _dnsProtection = raw['dns_protection'] == true;
    final provider = raw['dns_provider'];
    _dnsProvider = provider is String && provider.trim().isNotEmpty
        ? provider.trim().toLowerCase()
        : 'cloudflare';
    final primary = raw['dns_custom_primary'];
    _dnsCustomPrimary = primary is String ? primary : '';
    final secondary = raw['dns_custom_secondary'];
    _dnsCustomSecondary = secondary is String ? secondary : '';
    final doh = raw['dns_custom_doh'];
    _dnsCustomDoH = doh is String ? doh : '';
    // Поле появилось в 1.3.0: для старых settings.json считаем включённым.
    _autoRestartNetwork = raw['auto_restart_network'] != false;
    // Исправление Telegram (hosts + MTProto) включено по умолчанию.
    _telegramFix = raw['telegram_fix'] != false;
    // Автоприменение лучшего профиля по умолчанию выключено: только предлагаем.
    _autoApplyAutotest = raw['auto_apply_autotest'] == true;
    final last = raw['last_profile'];
    _lastProfile = last is String && last.trim().isNotEmpty
        ? last.trim()
        : _lastProfile;
  }

  Future<void> _loadSettings() async {
    final response = await _api.settings();
    if (!mounted || response == null || response['_status'] != 200) {
      return;
    }
    final raw = response['settings'];
    if (raw is! Map) {
      return;
    }
    setState(() {
      _settingsLoaded = true;
      _applySettingsSnapshot(raw);
      final dnsState = response['dns_state'];
      if (dnsState is Map) {
        _dnsState = Map<String, dynamic>.from(dnsState);
      }
      final telegramHosts = response['telegram_hosts'];
      if (telegramHosts is Map) {
        _telegramHostsState = Map<String, dynamic>.from(telegramHosts);
      }
    });
    unawaited(_updateTrayMenu());
    unawaited(_refreshSystemStatus());
    await _maybeAutoStartBypass();
  }

  Future<void> _refreshSystemStatus() async {
    final response = await _api.systemStatus();
    if (!mounted) {
      return;
    }
    if (response == null || response['_status'] != 200) {
      return;
    }
    final raw = response['status'];
    if (raw is! Map) {
      return;
    }
    final dns = raw['dns'];
    final autostart = raw['autostart'];
    final service = raw['service'];
    final telegram = raw['telegram'];
    final nextDns = dns is Map
        ? Map<String, dynamic>.from(dns)
        : _dnsState;
    final nextAutostart = autostart is Map
        ? Map<String, dynamic>.from(autostart)
        : _autostartState;
    final nextService = service is Map
        ? Map<String, dynamic>.from(service)
        : _serviceState;
    final nextTelegram = telegram is Map
        ? Map<String, dynamic>.from(telegram)
        : _telegramHostsState;
    final changed =
        _statusMapSignature(_dnsState) != _statusMapSignature(nextDns) ||
        _statusMapSignature(_autostartState) !=
            _statusMapSignature(nextAutostart) ||
        _statusMapSignature(_serviceState) != _statusMapSignature(nextService) ||
        _statusMapSignature(_telegramHostsState) !=
            _statusMapSignature(nextTelegram);
    _dnsState = nextDns;
    _autostartState = nextAutostart;
    _serviceState = nextService;
    _telegramHostsState = nextTelegram;
    if (!changed) {
      return;
    }
    setState(() {});
    _settingsDialogSetState?.call(() {});
  }

  Future<bool> _pushSettings({String? okNote}) async {
    final response = await _api.saveSettings(<String, dynamic>{
      'autostart_windows': _autoStart,
      'autostart_bypass': _runOnOpen,
      'minimize_to_tray': _minimizeToTray,
      'dns_protection': _dnsProtection,
      'dns_provider': _dnsProvider,
      'dns_custom_primary': _dnsCustomPrimary,
      'dns_custom_secondary': _dnsCustomSecondary,
      'dns_custom_doh': _dnsCustomDoH,
      'auto_restart_network': _autoRestartNetwork,
      'telegram_fix': _telegramFix,
      'auto_apply_autotest': _autoApplyAutotest,
      'last_profile': _lastProfile ?? '',
      'app_path': Platform.resolvedExecutable,
    });
    if (!mounted) {
      return false;
    }
    final error = _api.errorOf(
      response,
      t('core.exe не отвечает', 'core.exe is not responding'),
    );
    if (error != null) {
      setState(() => _settingsNote = _friendlyError(error));
      return false;
    }

    final raw = response?['settings'];
    if (raw is Map) {
      setState(() => _applySettingsSnapshot(raw));
    }
    final dnsState = response?['dns_state'];
    if (dnsState is Map) {
      setState(() => _dnsState = Map<String, dynamic>.from(dnsState));
    }
    final telegramHosts = response?['telegram_hosts'];
    if (telegramHosts is Map) {
      setState(
        () => _telegramHostsState = Map<String, dynamic>.from(telegramHosts),
      );
    }
    final warnings = response?['warnings'];
    final warningText = warnings is List
        ? warnings
              .whereType<String>()
              .where((item) => item.trim().isNotEmpty)
              .join(' • ')
        : '';
    setState(() {
      _settingsNote = warningText.isNotEmpty
          ? warningText
          : (okNote ?? t('Настройки сохранены', 'Settings saved'));
    });
    unawaited(_updateTrayMenu());
    unawaited(_refreshSystemStatus());
    return true;
  }

  Future<bool> _applyDnsSettings({
    required String provider,
    required String primary,
    required String secondary,
    required String doh,
  }) async {
    if (_settingsSaving) {
      return false;
    }
    _settingsSaving = true;
    final previous = (
      _dnsProvider,
      _dnsCustomPrimary,
      _dnsCustomSecondary,
      _dnsCustomDoH,
    );
    try {
      setState(() {
        _dnsProvider = provider;
        _dnsCustomPrimary = primary;
        _dnsCustomSecondary = secondary;
        _dnsCustomDoH = doh;
      });
      _settingsDialogSetState?.call(() {});
      final ready = await _ensureBackend();
      if (!ready) {
        if (mounted) {
          setState(() {
            _dnsProvider = previous.$1;
            _dnsCustomPrimary = previous.$2;
            _dnsCustomSecondary = previous.$3;
            _dnsCustomDoH = previous.$4;
            _settingsNote = t(
              'core.exe не отвечает — настройка не сохранена',
              'core.exe is not responding — setting was not saved',
            );
          });
        }
        _settingsDialogSetState?.call(() {});
        return false;
      }
      final ok = await _pushSettings(
        okNote: t('Параметры DNS сохранены', 'DNS settings saved'),
      );
      if (!ok) {
        if (mounted) {
          setState(() {
            _dnsProvider = previous.$1;
            _dnsCustomPrimary = previous.$2;
            _dnsCustomSecondary = previous.$3;
            _dnsCustomDoH = previous.$4;
          });
        }
        await _loadSettings();
        _settingsDialogSetState?.call(() {});
      }
      return ok;
    } finally {
      _settingsSaving = false;
    }
  }

  Future<void> _changeSetting(String key, bool value) async {
    if (_settingsSaving) {
      return;
    }
    _settingsSaving = true;
    try {
      final previous = <String, bool>{
        'autostart': _autoStart,
        'bypass': _runOnOpen,
        'tray': _minimizeToTray,
        'dns': _dnsProtection,
        'network': _autoRestartNetwork,
        'telegram': _telegramFix,
        'autoapply': _autoApplyAutotest,
      }[key];

      setState(() => _setSettingValue(key, value));
      _settingsDialogSetState?.call(() {});

      void revert() {
        if (!mounted || previous == null) {
          return;
        }
        setState(() => _setSettingValue(key, previous));
        _settingsDialogSetState?.call(() {});
      }

      final ready = await _ensureBackend();
      if (!ready) {
        revert();
        if (mounted) {
          setState(() {
            _settingsNote = t(
              'core.exe не отвечает — настройка не сохранена',
              'core.exe is not responding — setting was not saved',
            );
          });
        }
        _settingsDialogSetState?.call(() {});
        return;
      }

      final labels = <String, String>{
        'autostart': t('Автозапуск с Windows', 'Launch with Windows'),
        'bypass': t('Запуск обхода при входе', 'Start bypass on sign-in'),
        'tray': t('Сворачивание в трей', 'Minimize to tray'),
        'dns': t(
          'Защита DNS (1.1.1.1 / DoH)',
          'DNS protection (1.1.1.1 / DoH)',
        ),
        'network': t(
          'Перезапуск обхода при смене сети',
          'Restart bypass on network change',
        ),
        'telegram': t(
          'Исправление Telegram (hosts + MTProto)',
          'Telegram fix (hosts + MTProto)',
        ),
        'autoapply': t(
          'Автоматически применять лучший профиль',
          'Automatically apply the best profile',
        ),
      };
      final label = labels[key] ?? t('Настройка', 'Setting');
      final stateLabel = value
          ? t('включено', 'enabled')
          : t('выключено', 'disabled');
      final ok = await _pushSettings(
        okNote: '$label: $stateLabel',
      );
      if (!ok) {
        revert();
        await _loadSettings();
        _settingsDialogSetState?.call(() {});
      }
    } finally {
      _settingsSaving = false;
    }
  }

  void _setSettingValue(String key, bool value) {
    if (key == 'autostart') {
      _autoStart = value;
    } else if (key == 'bypass') {
      _runOnOpen = value;
    } else if (key == 'tray') {
      _minimizeToTray = value;
    } else if (key == 'dns') {
      _dnsProtection = value;
    } else if (key == 'network') {
      _autoRestartNetwork = value;
    } else if (key == 'telegram') {
      _telegramFix = value;
    } else if (key == 'autoapply') {
      _autoApplyAutotest = value;
    }
  }

  Future<void> _maybeAutoStartBypass() async {
    if (_autoBypassStarted || !_runOnOpen || _active || _busy) {
      return;
    }
    // Список профилей мог ещё не загрузиться — подтягиваем его.
    if (_profiles.length <= 1) {
      await _reloadProfiles();
      if (!mounted) {
        return;
      }
    }
    final preferred = _lastProfile;
    String? profile;
    if (preferred != null && _profiles.any((item) => item.file == preferred)) {
      profile = preferred;
    } else if (_profiles.isNotEmpty) {
      profile = _profiles.first.file;
    }
    if (profile == null || profile.isEmpty) {
      return;
    }

    _autoBypassStarted = true;
    if (mounted) {
      setState(() {
        _busy = true;
        _operationStatus = t('Автозапуск обхода...', 'Auto-starting bypass...');
      });
    }
    try {
      await _startProfile(profile);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _operationStatus = null;
        });
      }
    }
  }

  // -------------------------------------------------------------------------
  // Системный трей
  // -------------------------------------------------------------------------

  Future<void> _initTray() async {
    try {
      tray.trayManager.addListener(this);
      await tray.trayManager.setIcon('assets/app_icon_32.png', iconSize: 18);
      await tray.trayManager.setToolTip('obhodfot');
      _trayReady = true;
      await _updateTrayMenu();
    } catch (_) {
      _trayReady = false;
    }
  }

  Future<void> _updateTrayMenu() async {
    if (!_trayReady) {
      return;
    }
    try {
      final profileItems = <tray.MenuItem>[
        for (final profile in _profiles)
          if (profile.file.isNotEmpty)
            tray.MenuItem.checkbox(
              key: 'profile:${profile.file}',
              label: profile.file,
              checked:
                  _active &&
                  (_activeProfile == null
                      ? profile.file == _selectedFile
                      : _activeProfile == profile.file),
              onClick: (_) => unawaited(_switchProfileFromTray(profile.file)),
            ),
      ];
      if (profileItems.isEmpty) {
        profileItems.add(
          tray.MenuItem(
            key: 'profile:none',
            label: t('Профили не найдены', 'No profiles found'),
            disabled: true,
          ),
        );
      }
      final serviceItems = <tray.MenuItem>[
        for (final slug in _watchedServiceSlugs)
          tray.MenuItem(
            key: 'service:$slug',
            label:
                '${_serviceName(slug)}: ${_availabilityMark(slug)} ${_availabilityText(slug)}${_availabilityLatencySuffix(slug)}',
            disabled: true,
          ),
        tray.MenuItem.separator(),
        tray.MenuItem(
          key: 'service:recheck',
          label: _availabilityBusy
              ? t('Проверка сервисов...', 'Checking services...')
              : t('Проверить сервисы сейчас', 'Check services now'),
          disabled: !_active || _availabilityBusy,
          onClick: (_) => unawaited(_refreshAvailability(force: true)),
        ),
      ];
      final tooltip = 'obhodfot $_appVersion • $_statusLine';
      await tray.trayManager.setToolTip(
        tooltip.length > 120 ? '${tooltip.substring(0, 117)}...' : tooltip,
      );
      await tray.trayManager.setContextMenu(
        tray.Menu(
          items: <tray.MenuItem>[
            tray.MenuItem(
              key: 'open',
              label: t('Открыть obhodfot', 'Open obhodfot'),
              onClick: (_) => unawaited(_showFromTray()),
            ),
            tray.MenuItem.separator(),
            tray.MenuItem.submenu(
              key: 'profiles',
              label: _active
                  ? t(
                      'Профиль (${_activeProfile ?? _selectedFile})',
                      'Profile (${_activeProfile ?? _selectedFile})',
                    )
                  : t('Профиль ($_selectedFile)', 'Profile ($_selectedFile)'),
              submenu: tray.Menu(items: profileItems),
            ),
            tray.MenuItem(
              key: 'toggle',
              label: _active
                  ? t('Выключить обход', 'Disable bypass')
                  : t('Включить обход', 'Enable bypass'),
              onClick: (_) => unawaited(_toggleRunning()),
            ),
            tray.MenuItem.submenu(
              key: 'services',
              label: _serviceTrayLabel,
              submenu: tray.Menu(items: serviceItems),
            ),
            tray.MenuItem.separator(),
            tray.MenuItem(
              key: 'exit',
              label: t('Выход', 'Exit'),
              onClick: (_) => unawaited(_exitApp()),
            ),
          ],
        ),
      );
    } catch (_) {
      // Трей недоступен — приложение продолжает работать как обычно.
    }
  }

  Future<void> _switchProfileFromTray(String file) async {
    if (_busy || _isAutoTesting || file.isEmpty) {
      return;
    }
    final index = _profiles.indexWhere((profile) => profile.file == file);
    if (index < 0) {
      return;
    }
    setState(() {
      _selected = index;
      _backendError = null;
    });
    if (_active && _activeProfile == file) {
      unawaited(_updateTrayMenu());
      return;
    }
    setState(() {
      _busy = true;
      _operationStatus = t('Переключение на $file...', 'Switching to $file...');
    });
    try {
      final ok = await _startProfile(file);
      if (ok && mounted) {
        setState(
          () => _operationStatus = t('Профиль: $file', 'Profile: $file'),
        );
        unawaited(
          Future<void>.delayed(const Duration(seconds: 2), () {
            if (mounted &&
                _operationStatus == t('Профиль: $file', 'Profile: $file')) {
              setState(() => _operationStatus = null);
            }
          }),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
      unawaited(_updateTrayMenu());
    }
  }

  Future<void> _showFromTray() async {
    try {
      await windowManager.setSkipTaskbar(false);
      if (await windowManager.isMinimized()) {
        await windowManager.restore();
      }
      await windowManager.show();
      await windowManager.focus();
    } catch (_) {
      // ignore
    }
  }

  Future<void> _hideToTray() async {
    try {
      await windowManager
          .setSkipTaskbar(true)
          .timeout(const Duration(seconds: 2));
      await windowManager.hide().timeout(const Duration(seconds: 2));
    } catch (_) {
      // Если свернуть в трей не удалось — закрываем приложение, чтобы
      // крестик всегда срабатывал.
      await _exitApp();
    }
  }

  @override
  void onTrayIconMouseDown() {
    unawaited(_showFromTray());
  }

  @override
  void onTrayIconRightMouseDown() {
    unawaited(tray.trayManager.popUpContextMenu());
  }

  Future<void> _forceDestroyWindow() async {
    try {
      await windowManager.destroy().timeout(const Duration(seconds: 2));
    } catch (_) {
      // Окно могло уже закрыться или плагин завис — выходим принудительно.
    }
    // Если destroy() не завершил процесс, выходим жёстко, чтобы крестик
    // работал даже при зависшем core.exe или плагине окна.
    await Future<void>.delayed(const Duration(milliseconds: 400));
    exit(0);
  }

  Future<void> _exitApp() async {
    if (_exiting) {
      await _forceDestroyWindow();
      return;
    }
    _exiting = true;
    // Страховка: даже если что-то ниже зависнет, приложение закроется.
    Timer(const Duration(seconds: 6), () => exit(0));
    try {
      await _api.autotestCancel().timeout(const Duration(seconds: 1));
    } catch (_) {
      // ignore
    }
    try {
      await _shutdownBackend().timeout(const Duration(seconds: 3));
    } catch (_) {
      // core.exe мог не отвечать — всё равно закрываемся.
    }
    try {
      await tray.trayManager.destroy().timeout(const Duration(seconds: 1));
    } catch (_) {
      // ignore
    }
    _trayReady = false;
    await _forceDestroyWindow();
  }

  Future<bool> _startProfile(String file) async {
    if (file.isEmpty) {
      if (mounted) {
        setState(
          () => _backendError = t('Профиль не выбран', 'No profile selected'),
        );
      }
      return false;
    }

    final ready = await _ensureBackend();
    if (!ready) {
      if (mounted) {
        setState(() {
          _backendError ??= t(
            'Запустите core.exe от имени администратора',
            'Run core.exe as administrator',
          );
        });
      }
      return false;
    }

    _resetAvailability();
    final error = await _api.start(file);
    if (error != null) {
      // core.exe мог не успеть ответить за 2 секунды, но фактически
      // поднять фильтр. Проверяем реальное состояние ещё раз.
      for (var attempt = 0; attempt < 4; attempt++) {
        await Future<void>.delayed(const Duration(milliseconds: 300));
        final status = await _api.status();
        if (status != null &&
            status['running'] == true &&
            status['active_profile'] == file) {
          if (mounted) {
            setState(() {
              _active = true;
              _activeProfile = file;
              _backendError = null;
            });
          }
          await _reloadProfiles(preferFile: file);
          _scheduleAvailabilityCheck();
          unawaited(_updateTrayMenu());
          return true;
        }
      }

      if (mounted) {
        setState(() => _backendError = _friendlyError(error));
      }
      await _refreshStatusQuiet();
      return false;
    }

    if (mounted) {
      setState(() {
        _active = true;
        _activeProfile = file;
        _backendError = null;
      });
    }
    await _reloadProfiles(preferFile: file);
    // Даём winws2 применить правила, затем честно проверяем сервисы.
    _scheduleAvailabilityCheck();
    unawaited(_updateTrayMenu());
    return true;
  }

  Future<void> _stopProfile() async {
    final stoppedProfile = _activeProfile ?? _selectedFile;
    final error = await _api.stop();
    if (error != null) {
      if (mounted) {
        setState(() => _backendError = _friendlyError(error));
      }
      await _refreshStatusQuiet();
      return;
    }
    _resetAvailability();
    if (mounted) {
      setState(() {
        _active = false;
        _activeProfile = null;
        _backendError = null;
      });
    }
    unawaited(_notifyBypassStopped(stoppedProfile));
    unawaited(_updateTrayMenu());
  }

  Future<void> _selectProfile(String file) async {
    final index = _profiles.indexWhere((profile) => profile.file == file);
    if (index < 0) {
      return;
    }

    final previousActive = _activeProfile;
    setState(() {
      _selected = index;
      _backendError = null;
    });

    if (!_active || previousActive == file) {
      return;
    }
    if (_busy) {
      return;
    }

    setState(() {
      _busy = true;
      _operationStatus = t('Переключение профиля...', 'Switching profile...');
    });
    try {
      await _startProfile(file);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _operationStatus = null;
        });
      }
    }
  }

  Future<void> _refreshAfterProfilesChanged() async {
    await _refreshStatusQuiet();
  }

  /// Запускает выбранный профиль и сразу проверяет доступность сервисов.
  Future<void> _openProfileServiceCheck(String file) async {
    if (_busy || _isAutoTesting || file.isEmpty) {
      return;
    }
    final ready = await _ensureBackend();
    if (!ready) {
      if (mounted) {
        setState(() {
          _backendError ??= t(
            'Запустите core.exe от имени администратора',
            'Run core.exe as administrator',
          );
        });
      }
      return;
    }

    if (!_active || _activeProfile != file) {
      setState(() {
        _busy = true;
        _operationStatus = t('Запуск $file...', 'Starting $file...');
      });
      bool ok = false;
      try {
        ok = await _startProfile(file);
      } finally {
        if (mounted) {
          setState(() {
            _busy = false;
            _operationStatus = null;
          });
        }
      }
      if (!ok) {
        return;
      }
      // Даём winws2 время применить правила и поднять фильтр.
      await Future<void>.delayed(const Duration(milliseconds: 900));
    }
    if (!mounted) {
      return;
    }
    await _showSpringDialog<void>(
      (dialogContext) => _ProfileServiceCheckDialog(profile: file),
    );
  }

  // -------------------------------------------------------------------------
  // Автоподбор лучшего .bat
  // -------------------------------------------------------------------------

  Future<void> _startAutotest() async {
    if (_isAutoTesting || _autoTestStarting) {
      return;
    }
    _autoTestStarting = true;
    try {
      final ready = await _ensureBackend();
      if (!ready) {
        if (mounted) {
          setState(() {
            _backendError ??= t(
              'Запустите core.exe от имени администратора',
              'Run core.exe as administrator',
            );
          });
        }
        return;
      }

      setState(() {
        _isAutoTesting = true;
        _autoTestCurrent = null;
        _autoTestDone = 0;
        _autoTestTotal = 0;
        _autoTestResults = {};
        _autoTestBest = null;
        _autoTestBestLatency = null;
        _autoTestApplied = false;
        _autoTestCached = false;
        _autoTestMessage = t(
          'Запуск автоподбора...',
          'Starting auto-selection...',
        );
        _autoTestError = null;
      });
      _profilesDialogSetState?.call(() {});

      final response = await _api.autotestStart();
      final error = _api.errorOf(
        response,
        t('core.exe не отвечает', 'core.exe is not responding'),
      );
      if (error != null) {
        if (!mounted) {
          return;
        }
        setState(() {
          _isAutoTesting = false;
          _autoTestMessage = null;
          _backendError = _friendlyError(error);
        });
        _profilesDialogSetState?.call(() {});
        return;
      }
      _startAutotestPolling();
    } finally {
      _autoTestStarting = false;
    }
  }

  void _startAutotestPolling() {
    _autoTestTimer?.cancel();
    _autoTestTimer = Timer.periodic(
      const Duration(milliseconds: 700),
      (_) => unawaited(_pollAutotest()),
    );
    unawaited(_pollAutotest());
  }

  Map<String, Map<String, dynamic>> _parseAutotestResults(dynamic raw) {
    final results = <String, Map<String, dynamic>>{};
    if (raw is List) {
      for (final item in raw) {
        if (item is Map) {
          final name = item['profile'];
          if (name is String && name.isNotEmpty) {
            results[name] = Map<String, dynamic>.from(item);
          }
        }
      }
    }
    return results;
  }

  // Показывает последний сохранённый результат автоподбора без повторного
  // перебора профилей. Если ядро уже запустило автоподбор (например, после
  // смены сети), подключаемся к его прогрессу.
  Future<void> _loadAutotestCache() async {
    if (!mounted || _isAutoTesting) {
      return;
    }
    final response = await _api.autotestStatus();
    if (!mounted || response == null || response['_status'] != 200) {
      return;
    }
    final running = response['running'] == true;
    final results = _parseAutotestResults(response['results']);
    final bestRaw = response['best'];
    final best = bestRaw is String && bestRaw.trim().isNotEmpty
        ? bestRaw
        : null;
    final messageRaw = response['message'];
    final message = messageRaw is String && messageRaw.trim().isNotEmpty
        ? messageRaw
        : null;
    final errorRaw = response['error'];
    final error = errorRaw is String && errorRaw.trim().isNotEmpty
        ? errorRaw
        : null;
    if (running) {
      setState(() {
        _isAutoTesting = true;
        _autoTestCurrent = null;
        _autoTestResults = results;
        _autoTestDone = results.length;
        _autoTestTotal = (response['total_profiles'] as num?)?.toInt() ?? 0;
        _autoTestBest = best;
        _autoTestBestLatency = (response['best_latency'] as num?)?.toInt();
        _autoTestApplied = response['applied'] == true;
        _autoTestCached = false;
        _autoTestMessage =
            _localizeAutotestMessage(message) ??
            t('Автоподбор профилей...', 'Auto-selecting profiles...');
        _autoTestError = error;
      });
      _profilesDialogSetState?.call(() {});
      _startAutotestPolling();
      return;
    }
    if (results.isEmpty && best == null && message == null && error == null) {
      return;
    }
    setState(() {
      _autoTestResults = results;
      _autoTestDone = results.length;
      _autoTestTotal = (response['total_profiles'] as num?)?.toInt() ?? 0;
      _autoTestCurrent = null;
      _autoTestBest = best;
      _autoTestBestLatency = (response['best_latency'] as num?)?.toInt();
      _autoTestApplied = response['applied'] == true;
      _autoTestCached = response['cached'] == true;
      _autoTestMessage = _localizeAutotestMessage(message);
      _autoTestError = error;
    });
    _profilesDialogSetState?.call(() {});
  }

  Future<void> _attachToBackendAutotest() async {
    if (!mounted || _isAutoTesting || _autoTestTimer != null) {
      return;
    }
    setState(() {
      _isAutoTesting = true;
      _autoTestCurrent = null;
      _autoTestDone = 0;
      _autoTestTotal = 0;
      _autoTestResults = {};
      _autoTestBest = null;
      _autoTestBestLatency = null;
      _autoTestApplied = false;
      _autoTestCached = false;
      _autoTestMessage = t(
        'Автоподбор после смены сети...',
        'Auto-selecting after network change...',
      );
      _autoTestError = null;
    });
    _profilesDialogSetState?.call(() {});
    _startAutotestPolling();
  }

  Future<void> _pollAutotest() async {
    final response = await _api.autotestStatus();
    if (!mounted) {
      return;
    }
    if (response == null) {
      _autoTestMisses++;
      if (_autoTestMisses >= 10 && _isAutoTesting) {
        _autoTestTimer?.cancel();
        _autoTestTimer = null;
        setState(() {
          _isAutoTesting = false;
          _autoTestError = t(
            'core.exe не отвечает',
            'core.exe is not responding',
          );
          _autoTestMessage = null;
        });
        _profilesDialogSetState?.call(() {});
      }
      return;
    }
    _autoTestMisses = 0;
    final running = response['running'] == true;
    final results = _parseAutotestResults(response['results']);
    final current = response['current'];
    final best = response['best'];
    final message = response['message'];
    final error = response['error'];

    setState(() {
      _autoTestResults = results;
      _autoTestDone = results.length;
      _autoTestTotal =
          (response['total_profiles'] as num?)?.toInt() ?? _autoTestTotal;
      _autoTestCurrent = current is String && current.isNotEmpty
          ? current
          : null;
      _autoTestBest = best is String && best.isNotEmpty ? best : null;
      _autoTestBestLatency = (response['best_latency'] as num?)?.toInt();
      _autoTestApplied = response['applied'] == true;
      _autoTestCached = response['cached'] == true;
      _autoTestMessage = message is String && message.isNotEmpty
          ? _localizeAutotestMessage(message)
          : _autoTestMessage;
      _autoTestError = error is String && error.isNotEmpty ? error : null;
      if (running) {
        _isAutoTesting = true;
      }
    });
    _profilesDialogSetState?.call(() {});

    if (!running && _isAutoTesting) {
      _autoTestTimer?.cancel();
      _autoTestTimer = null;
      await _finishAutotest();
    }
  }

  Future<void> _finishAutotest() async {
    final recovery = _autoRecoveryRunning;
    _autoRecoveryRunning = false;
    if (mounted) {
      setState(() => _isAutoTesting = false);
    }
    if (_autoTestError != null && mounted) {
      setState(() => _backendError = _friendlyError(_autoTestError!));
    }
    await _refreshStatusQuiet();
    await _reloadProfiles(preferFile: _autoTestBest);
    if (!mounted) {
      return;
    }
    if (_autoTestBest != null) {
      final index = _profiles.indexWhere((item) => item.file == _autoTestBest);
      if (index >= 0) {
        setState(() => _selected = index);
      }
    }
    final suffix = _autoTestBestLatency != null
        ? t(
            ' (худшая задержка $_autoTestBestLatency мс)',
            ' (worst latency $_autoTestBestLatency ms)',
          )
        : '';
    var recovered = false;
    if (recovery && _autoTestBest != null && !_autoTestApplied) {
      recovered = await _startProfile(_autoTestBest!);
      if (!mounted) {
        return;
      }
    }
    final restored = _autoTestBest != null && (_autoTestApplied || recovered);
    if (recovery) {
      unawaited(
        _showTrayNotification(
          restored
              ? t('Обход восстановлен', 'Bypass restored')
              : t(
                  'Не удалось восстановить обход',
                  'Bypass recovery failed',
                ),
          restored
              ? t(
                  'Рабочий профиль выбран и включён автоматически.',
                  'A working profile was selected and enabled automatically.',
                )
              : t(
                  'Не удалось включить рабочий профиль. Обновите списки или выберите профиль вручную.',
                  'A working profile could not be enabled. Try updating lists or choose a profile manually.',
                ),
        ),
      );
    }
    final note = recovery
        ? (restored
              ? t(
                  'Лучший профиль применён: $_autoTestBest$suffix',
                  'Best profile applied: $_autoTestBest$suffix',
                )
              : t(
                  'Не удалось восстановить обход',
                  'Bypass recovery failed',
                ))
        : (_autoTestBest != null
              ? (_autoTestApplied
                    ? t(
                        'Лучший профиль применён: $_autoTestBest$suffix',
                        'Best profile applied: $_autoTestBest$suffix',
                      )
                    : t(
                        'Предлагаем профиль: $_autoTestBest$suffix (не применён)',
                        'Suggested profile: $_autoTestBest$suffix (not applied)',
                      ))
              : (_autoTestMessage ??
                    t('Автоподбор завершён', 'Auto-selection complete')));
    setState(() => _operationStatus = note);
    _profilesDialogSetState?.call(() {});
    unawaited(
      Future<void>.delayed(const Duration(seconds: 4), () {
        if (mounted && _operationStatus == note) {
          setState(() => _operationStatus = null);
        }
      }),
    );
  }

  Future<void> _cancelAutotest() async {
    if (!_isAutoTesting) {
      return;
    }
    setState(
      () => _autoTestMessage = t(
        'Остановка автоподбора...',
        'Stopping auto-selection...',
      ),
    );
    _profilesDialogSetState?.call(() {});
    await _api.autotestCancel();
  }

  Future<void> _skipAutotestProfile() async {
    if (!_isAutoTesting) {
      return;
    }
    final current = _autoTestCurrent;
    setState(
      () => _autoTestMessage = current == null
          ? t('Пропуск профиля...', 'Skipping profile...')
          : t('Пропуск: $current', 'Skipping: $current'),
    );
    _profilesDialogSetState?.call(() {});
    await _api.autotestSkip();
  }

  // -------------------------------------------------------------------------
  // Обновление баз и пресеты
  // -------------------------------------------------------------------------

  Future<String> _updateLists() async {
    final ready = await _ensureBackend();
    if (!ready) {
      return t('core.exe не отвечает', 'core.exe is not responding');
    }
    final response = await _api.updateLists();
    final error = _api.errorOf(
      response,
      t('core.exe не отвечает', 'core.exe is not responding'),
    );
    if (error != null) {
      final text = t(
        'Ошибка: ${_friendlyError(error)}',
        'Error: ${_friendlyError(error)}',
      );
      if (mounted) {
        setState(() => _settingsNote = text);
      }
      return text;
    }
    final checked = (response?['checked'] as num?)?.toInt() ?? 0;
    final added = (response?['added'] as num?)?.toInt() ?? 0;
    final total = (response?['total'] as num?)?.toInt() ?? 0;
    final excluded = (response?['excluded_added'] as num?)?.toInt() ?? 0;
    final text = t(
      'Проверено $checked • добавлено $added • всего $total • исключений +$excluded',
      'Checked $checked • added $added • total $total • exclusions +$excluded',
    );
    if (mounted) {
      setState(() => _settingsNote = text);
    }
    return text;
  }

  Future<String> _optimizePresets() async {
    final ready = await _ensureBackend();
    if (!ready) {
      return t('core.exe не отвечает', 'core.exe is not responding');
    }
    final response = await _api.optimizePresets();
    final error = _api.errorOf(
      response,
      t('core.exe не отвечает', 'core.exe is not responding'),
    );
    if (error != null) {
      final text = t(
        'Ошибка: ${_friendlyError(error)}',
        'Error: ${_friendlyError(error)}',
      );
      if (mounted) {
        setState(() => _settingsNote = text);
      }
      return text;
    }
    final profiles = (response?['profiles'] as num?)?.toInt() ?? 0;
    final patchedRaw = response?['patched_profiles'];
    final patched = patchedRaw is List ? patchedRaw.length : 0;
    final added = (response?['general_added'] as num?)?.toInt() ?? 0;
    final text = t(
      'Пресеты: ИИ-домены +$added • проверено $profiles .bat • исправлено $patched',
      'Presets: AI domains +$added • checked $profiles .bat • patched $patched',
    );
    if (mounted) {
      setState(() => _settingsNote = text);
    }
    await _reloadProfiles();
    _profilesDialogSetState?.call(() {});
    return text;
  }

  Future<bool> _openCodeEditor(
    _Profile profile, {
    bool fromProfiles = false,
  }) async {
    if (_isEditorOpen) {
      return false;
    }
    if (_isDialogOpen && !fromProfiles) {
      return false;
    }
    _isEditorOpen = true;
    final wasDialogOpen = _isDialogOpen;
    _isDialogOpen = true;

    final saved =
        await _showSpringDialog<bool>(
          (dialogContext) => _CodeDialog(
            fileName: profile.file,
            initialContent: profile.content,
            onSave: (content) => _api.saveProfile(profile.file, content),
          ),
        ).whenComplete(() {
          _isDialogOpen = wasDialogOpen;
          _isEditorOpen = false;
        });

    if (saved != true) {
      return false;
    }
    await _reloadProfiles(preferFile: profile.file);
    return true;
  }

  String _uniqueFileName(String source) {
    var base = source
        .trim()
        .replaceAll(RegExp(r'[\\/:*?"<>|]+'), '')
        .replaceAll(RegExp(r'\s+'), '_');
    if (base.isEmpty) {
      base = 'imported_profile';
    }
    if (!base.toLowerCase().endsWith('.bat')) {
      base = '$base.bat';
    }

    var file = base;
    var counter = 2;
    while (_profiles.any(
      (profile) => profile.file.toLowerCase() == file.toLowerCase(),
    )) {
      final dot = base.lastIndexOf('.');
      final stem = dot > 0 ? base.substring(0, dot) : base;
      final extension = dot > 0 ? base.substring(dot) : '';
      file = '${stem}_$counter$extension';
      counter++;
    }
    return file;
  }

  Future<void> _importProfile() async {
    if (_importing) {
      return;
    }
    _importing = true;
    try {
      final ready = await _ensureBackend();
      if (!ready) {
        return;
      }

      final path = await _pickBatFile();
      if (path == null) {
        return;
      }

      String content;
      try {
        final bytes = await File(path).readAsBytes();
        content = utf8.decode(bytes, allowMalformed: true);
      } catch (_) {
        if (mounted) {
          setState(
            () => _backendError = t(
              'Не удалось прочитать выбранный .bat',
              'Could not read the selected .bat',
            ),
          );
        }
        return;
      }

      final sourceName = path.split(RegExp(r'[\\/]')).last;
      final name = _uniqueFileName(sourceName);
      final error = await _api.saveProfile(name, content);
      if (error != null) {
        if (mounted) {
          setState(() => _backendError = _friendlyError(error));
        }
        return;
      }

      await _reloadProfiles(preferFile: name);
      await _selectProfile(name);
    } finally {
      _importing = false;
    }
  }

  Future<String?> _pickBatFile() async {
    const script = r'''
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Add-Type -AssemblyName System.Windows.Forms
$dialog = New-Object System.Windows.Forms.OpenFileDialog
$dialog.Filter = 'Batch files (*.bat)|*.bat|All files (*.*)|*.*'
$dialog.Multiselect = $false
if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
  [Console]::Out.Write($dialog.FileName)
}
''';
    try {
      final result = await Process.run(
        'powershell',
        <String>[
          '-NoProfile',
          '-STA',
          '-WindowStyle',
          'Hidden',
          '-Command',
          script,
        ],
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      ).timeout(const Duration(seconds: 60));
      final output = result.stdout.toString().trim();
      return output.isEmpty ? null : output;
    } catch (_) {
      return null;
    }
  }

  Future<String?> _pickFileDialog({
    required bool save,
    required String title,
    required String filter,
    String? defaultName,
  }) async {
    String psQuote(String value) => value.replaceAll("'", "''");
    final dialogClass = save ? 'SaveFileDialog' : 'OpenFileDialog';
    final defaultLine = save && defaultName != null && defaultName.isNotEmpty
        ? "\$dialog.FileName = '${psQuote(defaultName)}'\n"
        : '';
    final overwriteLine = save ? '\$dialog.OverwritePrompt = \$true\n' : '';
    final script =
        '''
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Add-Type -AssemblyName System.Windows.Forms
\$dialog = New-Object System.Windows.Forms.$dialogClass
\$dialog.Title = '${psQuote(title)}'
\$dialog.Filter = '${psQuote(filter)}'
$defaultLine$overwriteLine\$dialog.Multiselect = \$false
if (\$dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
  [Console]::Out.Write(\$dialog.FileName)
}
''';
    try {
      final result = await Process.run(
        'powershell',
        <String>[
          '-NoProfile',
          '-STA',
          '-WindowStyle',
          'Hidden',
          '-Command',
          script,
        ],
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      ).timeout(const Duration(seconds: 120));
      final output = result.stdout.toString().trim();
      return output.isEmpty ? null : output;
    } catch (_) {
      return null;
    }
  }

  Future<String> _exportBackup() async {
    final ready = await _ensureBackend();
    if (!ready) {
      return t('core.exe не отвечает', 'core.exe is not responding');
    }
    final now = DateTime.now();
    final stamp =
        '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
    final path = await _pickFileDialog(
      save: true,
      title: t('Сохранить резервную копию', 'Save backup'),
      filter: 'obhodfot backup (*.zip)|*.zip',
      defaultName: 'obhodfot-backup-$stamp.zip',
    );
    if (path == null) {
      return t('Экспорт отменён', 'Export cancelled');
    }
    final response = await _api.backupExport(path);
    final error = _api.errorOf(
      response,
      t('core.exe не отвечает', 'core.exe is not responding'),
    );
    if (error != null) {
      final text = t('Ошибка экспорта: $error', 'Export error: $error');
      if (mounted) {
        setState(() => _settingsNote = _friendlyError(error));
      }
      return text;
    }
    final savedPath = response?['path'];
    final count = (response?['profiles'] as num?)?.toInt() ?? 0;
    final text = t(
      'Резервная копия сохранена: ${savedPath ?? path} • профилей: $count',
      'Backup saved: ${savedPath ?? path} • profiles: $count',
    );
    if (mounted) {
      setState(() => _settingsNote = text);
    }
    return text;
  }

  Future<String> _importBackup() async {
    final ready = await _ensureBackend();
    if (!ready) {
      return t('core.exe не отвечает', 'core.exe is not responding');
    }
    final path = await _pickFileDialog(
      save: false,
      title: t('Выбрать резервную копию', 'Choose backup'),
      filter: 'obhodfot backup (*.zip)|*.zip',
    );
    if (path == null) {
      return t('Импорт отменён', 'Import cancelled');
    }
    if (!mounted) {
      return t('Импорт отменён', 'Import cancelled');
    }
    final confirmed =
        await _showSpringDialogOn<bool>(
          context,
          (dialogContext) => _ConfirmDialog(
            title: t('Импортировать резервную копию?', 'Import backup?'),
            message: t(
              'Профили и настройки из архива заменят текущие. '
                  'Продолжить?',
              'Profiles and settings from the archive will replace the '
                  'current ones. Continue?',
            ),
            confirmLabel: t('Импортировать', 'Import'),
          ),
        ) ??
        false;
    if (!confirmed) {
      return t('Импорт отменён', 'Import cancelled');
    }
    final response = await _api.backupImport(path);
    final error = _api.errorOf(
      response,
      t('core.exe не отвечает', 'core.exe is not responding'),
    );
    if (error != null) {
      final text = t('Ошибка импорта: $error', 'Import error: $error');
      if (mounted) {
        setState(() => _settingsNote = _friendlyError(error));
      }
      return text;
    }
    await _loadSettings();
    await _reloadProfiles();
    await _refreshStatusQuiet();
    unawaited(_refreshSystemStatus());
    final count = (response?['profiles_imported'] as num?)?.toInt() ?? 0;
    final warnings = response?['warnings'];
    final warningText = warnings is List
        ? warnings
              .whereType<String>()
              .where((item) => item.trim().isNotEmpty)
              .join(' • ')
        : '';
    var text = t(
      'Импортировано профилей: $count',
      'Profiles imported: $count',
    );
    if (warningText.isNotEmpty) {
      text = '$text • $warningText';
    }
    if (mounted) {
      setState(() => _settingsNote = text);
    }
    return text;
  }

  Future<Map<String, dynamic>?> _checkIntegrity() async {
    final ready = await _ensureBackend();
    if (!ready) {
      if (mounted) {
        setState(
          () => _settingsNote = t(
            'core.exe не отвечает',
            'core.exe is not responding',
          ),
        );
      }
      return null;
    }
    final response = await _api.integrity();
    final error = _api.errorOf(
      response,
      t('core.exe не отвечает', 'core.exe is not responding'),
    );
    if (error != null) {
      if (mounted) {
        setState(() => _settingsNote = _friendlyError(error));
      }
      return null;
    }
    final report = response?['report'];
    return report is Map ? Map<String, dynamic>.from(report) : null;
  }

  Future<Map<String, dynamic>?> _repairInstallation() async {
    final ready = await _ensureBackend();
    if (!ready) {
      if (mounted) {
        setState(
          () => _settingsNote = t(
            'core.exe не отвечает',
            'core.exe is not responding',
          ),
        );
      }
      return null;
    }
    final response = await _api.repairInstall();
    final error = _api.errorOf(
      response,
      t('core.exe не отвечает', 'core.exe is not responding'),
    );
    if (error != null) {
      if (mounted) {
        setState(() => _settingsNote = _friendlyError(error));
      }
      return null;
    }
    final repaired = response?['repaired'];
    final warnings = response?['warnings'];
    final remaining = response?['remaining'];
    String joinList(Object? raw) => raw is List
        ? raw
              .whereType<String>()
              .where((item) => item.trim().isNotEmpty)
              .join(', ')
        : '';
    final repairedText = joinList(repaired);
    final warningsText = joinList(warnings);
    final remainingText = joinList(remaining);
    final parts = <String>[];
    if (repairedText.isNotEmpty) {
      parts.add(t('Исправлено: $repairedText', 'Repaired: $repairedText'));
    }
    if (warningsText.isNotEmpty) {
      parts.add(t('Предупреждения: $warningsText', 'Warnings: $warningsText'));
    }
    if (remainingText.isNotEmpty) {
      parts.add(
        t(
          'Требуется переустановка: $remainingText',
          'Reinstall required: $remainingText',
        ),
      );
    }
    if (parts.isEmpty) {
      parts.add(t('Всё уже в порядке', 'Everything is already in order'));
    }
    final text = parts.join(' • ');
    if (mounted) {
      setState(() => _settingsNote = text);
    }
    await _refreshSystemStatus();
    await _loadSettings();
    await _reloadProfiles();
    await _refreshStatusQuiet();
    final report = response?['integrity'];
    return report is Map ? Map<String, dynamic>.from(report) : null;
  }

  Future<void> _shutdownBackend() async {
    if (_shutdownStarted) {
      return;
    }
    _shutdownStarted = true;
    // Полное завершение: core.exe сам гасит winws2.exe и выходит.
    await _api.shutdown();
    _closeApi();
  }

  void _closeApi() {
    if (_apiClosed) {
      return;
    }
    _apiClosed = true;
    _api.close();
  }

  Future<void> _handleCloseButton() async {
    if (_exiting) {
      await _forceDestroyWindow();
      return;
    }
    if (_minimizeToTray && _trayReady) {
      await _hideToTray();
      return;
    }
    await _exitApp();
  }

  @override
  void onWindowClose() async {
    if (_minimizeToTray && _trayReady && !_exiting) {
      await _hideToTray();
      return;
    }
    await _exitApp();
  }

  String get _osLabel {
    if (Platform.isWindows) return 'Windows';
    if (Platform.isMacOS) return 'macOS';
    if (Platform.isLinux) return 'Linux';
    return Platform.operatingSystem;
  }

  /// Настоящий замер сети по нескольким независимым узлам: TCP-коннект
  /// к DNS/HTTPS. Один заблокированный порт не должен ломать весь замер.
  static const List<(String, int)> _pingTargets = <(String, int)>[
    ('1.1.1.1', 53),
    ('1.1.1.1', 443),
    ('8.8.8.8', 53),
    ('8.8.8.8', 443),
    ('9.9.9.9', 443),
  ];

  Future<int?> _probeSocket() async {
    final results = await Future.wait(
      _pingTargets.map((target) => _probeTcp(target.$1, target.$2)),
    );
    int? best;
    for (final value in results) {
      if (value != null && (best == null || value < best)) {
        best = value;
      }
    }
    return best;
  }

  Future<int?> _probeTcp(String host, int port) async {
    final stopwatch = Stopwatch()..start();
    Socket? socket;
    try {
      socket = await Socket.connect(
        host,
        port,
        timeout: const Duration(milliseconds: 1500),
      );
      stopwatch.stop();
      return stopwatch.elapsedMilliseconds;
    } catch (_) {
      stopwatch.stop();
      return null;
    } finally {
      socket?.destroy();
    }
  }

  Future<void> _runDiagnostics() async {
    if (!mounted) {
      return;
    }
    setState(() {
      _diagVisible = true;
      _booting = true;
      _diagFailed = false;
      _progress = 0.08;
      _status = t(
        'Проверка системы: $_osLabel...',
        'Checking system: $_osLabel...',
      );
    });

    // Шаг 1 — совместимость ОС.
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!mounted) {
      return;
    }

    // Шаг 2 — реальный тест сети и замер задержки.
    setState(() {
      _progress = 0.45;
      _status = t('Проверка сети...', 'Checking network...');
    });
    final ping = await _probeSocket();
    if (!mounted) {
      return;
    }

    if (ping != null) {
      setState(() {
        _ping = ping;
        _networkOk = true;
        _progress = 1;
        _status = t(
          'Сеть доступна • Задержка: $ping мс',
          'Network available • Latency: $ping ms',
        );
      });
      await Future<void>.delayed(const Duration(milliseconds: 300));
      if (!mounted) {
        return;
      }
      setState(() => _booting = false);
      await Future<void>.delayed(const Duration(milliseconds: 350));
      if (!mounted) {
        return;
      }
      setState(() => _diagVisible = false);
    } else {
      setState(() {
        _networkOk = false;
        _progress = 0.7;
        _diagFailed = true;
        _status = t('Нет подключения к сети', 'No network connection');
      });
    }
  }

  Future<void> _enterOffline() async {
    setState(() => _booting = false);
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!mounted) {
      return;
    }
    setState(() => _diagVisible = false);
  }

  Future<void> _refreshPing({bool silent = false}) async {
    if (_pingBusy) {
      return;
    }
    _pingBusy = true;
    if (!silent && mounted) {
      setState(() {});
    }
    final ping = await _probeSocket();
    _pingBusy = false;
    if (!mounted) {
      return;
    }
    final nextNetworkOk = ping != null;
    if (silent && _ping == ping && _networkOk == nextNetworkOk) {
      return;
    }
    setState(() {
      _ping = ping;
      _networkOk = nextNetworkOk;
    });
  }

  Future<void> _openGithub() async {
    await _openExternalUrl('https://github.com/hlepnik/obhodfot');
  }

  // -------------------------------------------------------------------------
  // Автообновление
  // -------------------------------------------------------------------------

  Future<void> _autoUpdateOnStartup() async {
    // Не мешаем старту: даём приложению и ядру подняться.
    await Future<void>.delayed(const Duration(seconds: 2));
    if (!mounted) {
      return;
    }
    final info = await _UpdateChecker.check();
    if (!mounted || !info.available) {
      return;
    }
    setState(() => _startupUpdate = info);
    if (info.canAutoDownload) {
      await _downloadUpdate(info);
    }
  }

  Future<void> _downloadUpdate([_UpdateInfo? info]) async {
    final target = info ?? _startupUpdate;
    if (target == null || !target.canAutoDownload || _updateDownloading) {
      return;
    }
    setState(() {
      _startupUpdate = target;
      _updateDownloading = true;
      _updateInstalling = false;
      _updateError = null;
      _updateReceived = 0;
      _updateTotal = target.archiveSize ?? target.setupSize;
    });
    try {
      final file = await _UpdateChecker.downloadUpdate(
        target,
        onProgress: (received, total) {
          if (!mounted) {
            return;
          }
          setState(() {
            _updateReceived = received;
            _updateTotal = total;
          });
        },
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _updateFile = file;
        _updateDownloading = false;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _updateDownloading = false;
        _updateError = error is FormatException
            ? t(
                'В релизе нет файла обновления — скачайте вручную',
                'This release has no update file — download it manually',
              )
            : t(
                'Не удалось скачать обновление',
                'Could not download the update',
              );
      });
    }
  }

  Future<void> _installUpdate() async {
    final file = _updateFile;
    final info = _startupUpdate;
    if (file == null || !await file.exists()) {
      if (mounted) {
        setState(() {
          _updateError = t(
            'Файл обновления не найден — скачайте заново',
            'Update file not found — download it again',
          );
        });
      }
      return;
    }
    if (mounted) {
      setState(() {
        _updateInstalling = true;
        _updateError = null;
      });
    }
    try {
      final isArchive =
          info?.archiveUrl != null && file.path.toLowerCase().endsWith('.zip');
      final launched = isArchive
          ? await _applyArchiveUpdate(file)
          : await _launchUpdateInstaller(file);
      if (!launched) {
        if (mounted) {
          setState(() {
            _updateInstalling = false;
            _updateError = t(
              'Не удалось запустить установку обновления',
              'Could not start the update',
            );
          });
        }
        return;
      }
      // Освобождаем файлы для замены — дальше обновление продолжит
      // отдельный процесс.
      await Future<void>.delayed(const Duration(milliseconds: 350));
      exit(0);
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _updateInstalling = false;
        _updateError = error is FormatException
            ? t(
                'Повреждённый архив обновления — скачайте заново',
                'The update archive is damaged — download it again',
              )
            : t(
                'Не удалось установить обновление',
                'Could not install the update',
              );
      });
    }
  }

  /// Обновление без установщика: распаковывает ZIP релиза и запускает
  /// служебный PowerShell-скрипт, который заменит файлы и перезапустит app.
  Future<bool> _applyArchiveUpdate(File archiveFile) async {
    final separator = Platform.pathSeparator;
    final updatesDir = archiveFile.parent;
    final staging = Directory('${updatesDir.path}${separator}staging');
    if (await staging.exists()) {
      await staging.delete(recursive: true);
    }
    await staging.create(recursive: true);

    final bytes = await archiveFile.readAsBytes();
    if (bytes.length < 1024 * 1024) {
      throw const FormatException('архив слишком маленький');
    }
    final archive = ZipDecoder().decodeBytes(bytes, verify: true);

    String? cleanName(String name) {
      final normalized = name.replaceAll('\\', '/');
      if (normalized.isEmpty || normalized.startsWith('/')) {
        return null;
      }
      final parts = <String>[];
      for (final part in normalized.split('/')) {
        if (part.isEmpty || part == '.') {
          continue;
        }
        if (part == '..' || part.contains(':') || part.contains('\u0000')) {
          return null;
        }
        parts.add(part);
      }
      if (parts.isEmpty) {
        return null;
      }
      final clean = parts.join('/');
      final lower = clean.toLowerCase();
      if (lower == '__macosx' ||
          lower.startsWith('__macosx/') ||
          lower == '.ds_store' ||
          lower.endsWith('/.ds_store')) {
        return null;
      }
      return clean;
    }

    final files = <ArchiveFile, String>{};
    for (final entry in archive) {
      if (entry.isDirectory || entry.isSymbolicLink) {
        continue;
      }
      final clean = cleanName(entry.name);
      if (clean != null) {
        files[entry] = clean;
      }
    }
    if (files.isEmpty) {
      throw const FormatException('пустой архив');
    }

    // Защита от zip-бомб: ограничиваем число файлов и суммарный
    // распакованный размер как по заголовкам, так и по факту.
    const int maxFiles = 4000;
    const int maxFileBytes = 300 * 1024 * 1024;
    const int maxTotalBytes = 512 * 1024 * 1024;
    if (files.length > maxFiles) {
      throw const FormatException('слишком много файлов в архиве');
    }
    var declaredTotal = 0;
    for (final entry in files.keys) {
      if (entry.size < 0 || entry.size > maxFileBytes) {
        throw const FormatException('слишком большой файл в архиве');
      }
      declaredTotal += entry.size;
      if (declaredTotal > maxTotalBytes) {
        throw const FormatException('архив слишком большой');
      }
    }

    var prefix = '';
    final values = files.values.toList(growable: false);
    final hasRootExe = values.any(
      (name) => name.toLowerCase() == 'obhodfot.exe',
    );
    if (!hasRootExe) {
      final nested = values.where(
        (name) => name.toLowerCase().endsWith('/obhodfot.exe'),
      );
      if (nested.isNotEmpty) {
        final name = nested.first;
        prefix = name.substring(0, name.length - 'obhodfot.exe'.length);
      }
    }

    var extractedTotal = 0;
    for (final entry in files.entries) {
      var relative = entry.value;
      if (prefix.isNotEmpty) {
        if (!relative.startsWith(prefix)) {
          continue;
        }
        relative = relative.substring(prefix.length);
      }
      if (relative.isEmpty) {
        continue;
      }
      // Портативный маркер из portable-архива не должен превращать
      // обычную установку в портативную.
      if (relative.toLowerCase() == kPortableMarker && !isPortableMode) {
        continue;
      }
      final segments = relative.split('/');
      final target = File(<String>[staging.path, ...segments].join(separator));
      await target.parent.create(recursive: true);
      final data = entry.key.readBytes();
      if (data != null) {
        if (data.length > maxFileBytes) {
          throw const FormatException('слишком большой файл в архиве');
        }
        extractedTotal += data.length;
        if (extractedTotal > maxTotalBytes) {
          throw const FormatException('архив слишком большой');
        }
        await target.writeAsBytes(data, flush: true);
      }
      entry.key.clear();
    }

    final stagedExe = File('${staging.path}${separator}obhodfot.exe');
    final stagedCore = File('${staging.path}${separator}core.exe');
    if (!await stagedExe.exists() || !await stagedCore.exists()) {
      throw const FormatException('в архиве нет obhodfot.exe или core.exe');
    }

    final installDir = File(Platform.resolvedExecutable).parent.path;
    String ps(String value) => value.replaceAll("'", "''");
    final scriptPath = '${updatesDir.path}${separator}apply_update.ps1';
    final logPath = '${updatesDir.path}${separator}apply_update.log';

    final script =
        r'''
$ErrorActionPreference = 'SilentlyContinue'
$log = '__LOG__'
function Write-Log($message) {
  try { Add-Content -LiteralPath $log -Value ((Get-Date -Format o) + ' ' + $message) } catch {}
}
$src = '__STAGING__'
$dst = '__INSTALL__'
$exe = Join-Path $dst 'obhodfot.exe'
$core = Join-Path $dst 'core.exe'
try {
  Write-Log 'update start'
  Start-Sleep -Milliseconds 900
  Get-Process -Name 'obhodfot','core','winws2','winws' -ErrorAction SilentlyContinue |
    Stop-Process -Force -ErrorAction SilentlyContinue
  Start-Sleep -Milliseconds 800
  foreach ($n in @('WinDivert','WinDivert1.4','WinDivert1.3','WinDivert1.2')) {
    & sc.exe stop $n 2>$null | Out-Null
  }
  for ($i = 0; $i -lt 20; $i++) {
    $running = @(Get-CimInstance Win32_SystemDriver -ErrorAction SilentlyContinue |
      Where-Object { $_.Name -like 'WinDivert*' -and $_.State -ne 'Stopped' })
    if ($running.Count -eq 0) { break }
    foreach ($d in $running) { & sc.exe stop $d.Name 2>$null | Out-Null }
    Start-Sleep -Milliseconds 150
  }

  $copied = $false
  for ($attempt = 0; $attempt -lt 5; $attempt++) {
    & robocopy.exe $src $dst /E /R:4 /W:1 /NFL /NDL /NJH /NJS /NP /XF settings.json /XD profiles | Out-Null
    $rc = $LASTEXITCODE
    Write-Log ("robocopy attempt=$attempt rc=$rc")
    if ($rc -lt 8) { $copied = $true; break }
    Start-Sleep -Milliseconds 700
  }
  if (-not $copied) { throw 'robocopy failed' }

  Get-Process -Name 'obhodfot','core' -ErrorAction SilentlyContinue |
    Stop-Process -Force -ErrorAction SilentlyContinue

  $startedCore = $false
  try {
    Start-ScheduledTask -TaskName 'obhodfot-core' -ErrorAction Stop
    $startedCore = $true
  } catch {
    & schtasks.exe /Run /TN 'obhodfot-core' 2>$null | Out-Null
    if ($LASTEXITCODE -eq 0) { $startedCore = $true }
  }
  if (-not $startedCore) {
    Start-Process -FilePath $core -WorkingDirectory $dst -WindowStyle Hidden
  }
  Start-Sleep -Milliseconds 700
  $launched = $false
  try {
    Start-Process -FilePath 'explorer.exe' -ArgumentList ('"' + $exe + '"')
    Start-Sleep -Milliseconds 900
    if (Get-Process -Name 'obhodfot' -ErrorAction SilentlyContinue) { $launched = $true }
  } catch {}
  if (-not $launched) {
    Start-Process -FilePath $exe -WorkingDirectory $dst
  }
  Remove-Item -LiteralPath $src -Recurse -Force -ErrorAction SilentlyContinue
  Write-Log 'update ok'
} catch {
  Write-Log ('update failed: ' + $_.Exception.Message)
  if (Test-Path -LiteralPath $exe) {
    Start-Process -FilePath $exe -WorkingDirectory $dst
  }
}
'''
            .replaceAll('__LOG__', ps(logPath))
            .replaceAll('__STAGING__', ps(staging.path))
            .replaceAll('__INSTALL__', ps(installDir));

    final scriptFile = File(scriptPath);
    await scriptFile.writeAsString(script, flush: true);

    final command =
        "\$ErrorActionPreference='Stop'; try { "
        "Start-Process -FilePath 'powershell.exe' -ArgumentList "
        "@('-NoProfile','-ExecutionPolicy','Bypass','-WindowStyle','Hidden','-File','${ps(scriptPath)}') "
        "-Verb RunAs -WindowStyle Hidden; exit 0 "
        '} catch { [Console]::Error.WriteLine(\$_.Exception.Message); exit 1 }';
    final result = await Process.run(
      'powershell.exe',
      <String>[
        '-NoProfile',
        '-ExecutionPolicy',
        'Bypass',
        '-WindowStyle',
        'Hidden',
        '-Command',
        command,
      ],
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    ).timeout(const Duration(seconds: 40));
    return result.exitCode == 0;
  }

  Future<bool> _launchUpdateInstaller(File setupFile) async {
    final escaped = setupFile.path.replaceAll("'", "''");
    final command =
        "\$ErrorActionPreference='Stop'; try { "
        "Start-Process -FilePath '$escaped' -ArgumentList '--auto-update' "
        "-Verb RunAs; exit 0 "
        '} catch { [Console]::Error.WriteLine(\$_.Exception.Message); exit 1 }';
    final result = await Process.run(
      'powershell.exe',
      <String>[
        '-NoProfile',
        '-ExecutionPolicy',
        'Bypass',
        '-WindowStyle',
        'Hidden',
        '-Command',
        command,
      ],
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    ).timeout(const Duration(seconds: 40));
    return result.exitCode == 0;
  }

  void _dismissUpdate() {
    setState(() => _startupUpdate = null);
  }

  String _formatMegabytes(int bytes) {
    final mb = bytes / (1024 * 1024);
    return t(
      '${mb.toStringAsFixed(1).replaceAll('.', ',')} МБ',
      '${mb.toStringAsFixed(1)} MB',
    );
  }

  Widget _buildUpdateStrip() {
    final info = _startupUpdate;
    if (info == null) {
      return const SizedBox.shrink();
    }
    final downloading = _updateDownloading;
    final ready = !downloading && _updateFile != null;
    final failed = !downloading && !ready && _updateError != null;

    final String title;
    final String subtitle;
    final Color accent;
    if (downloading) {
      final total = _updateTotal;
      final percent = total != null && total > 0
          ? (_updateReceived * 100 / total).clamp(0, 100).toDouble()
          : null;
      title = t(
        'Скачивается обновление ${info.latest}…',
        'Downloading update ${info.latest}…',
      );
      if (total != null && total > 0) {
        final baseSubtitle = t(
          '${_formatMegabytes(_updateReceived)} из ${_formatMegabytes(total)}',
          '${_formatMegabytes(_updateReceived)} of ${_formatMegabytes(total)}',
        );
        subtitle = percent != null
            ? '$baseSubtitle • ${percent.toStringAsFixed(0)}%'
            : baseSubtitle;
      } else {
        subtitle = _formatMegabytes(_updateReceived);
      }
      accent = _info;
    } else if (ready) {
      title = t(
        'Обновление ${info.latest} готово',
        'Update ${info.latest} is ready',
      );
      subtitle = t(
        'Установите сейчас — приложение закроется автоматически',
        'Install now — the app will close automatically',
      );
      accent = _success;
    } else if (failed) {
      title = _updateError!;
      subtitle = t(
        'Можно повторить или скачать вручную с GitHub',
        'Retry or download manually from GitHub',
      );
      accent = _warning;
    } else {
      return const SizedBox.shrink();
    }

    final double? progress;
    if (downloading) {
      final total = _updateTotal;
      progress = total != null && total > 0
          ? (_updateReceived / total).clamp(0, 1).toDouble()
          : null;
    } else {
      progress = null;
    }

    return Container(
      width: 560,
      padding: const EdgeInsetsDirectional.fromSTEB(14, 11, 12, 11),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _lineHover),
        boxShadow: [
          BoxShadow(
            color: _shadow,
            blurRadius: 24,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              SizedBox(
                width: 18,
                height: 18,
                child: downloading
                    ? CircularProgressIndicator(
                        strokeWidth: 2,
                        value: progress,
                        valueColor: AlwaysStoppedAnimation<Color>(accent),
                        backgroundColor: _line,
                      )
                    : Icon(
                        ready
                            ? Icons.new_releases_outlined
                            : Icons.wifi_off_rounded,
                        size: 18,
                        color: accent,
                      ),
              ),
              SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: accent,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: _muted, fontSize: 9.8),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (ready) ...[
                SpringButton(
                  label: _updateInstalling
                      ? t('Запуск...', 'Starting...')
                      : t('Установить', 'Install'),
                  height: 30,
                  width: 102,
                  radius: 9,
                  hoverRadius: 11,
                  background: _white,
                  hoverBackground: _primaryHover,
                  borderColor: _white,
                  hoverBorderColor: _white,
                  onTap: _updateInstalling
                      ? null
                      : () => unawaited(_installUpdate()),
                  textStyle: TextStyle(
                    color: _bg,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 6),
              ] else if (failed) ...[
                SpringButton(
                  label: t('Повторить', 'Retry'),
                  height: 30,
                  width: 96,
                  radius: 9,
                  hoverRadius: 11,
                  background: _white,
                  hoverBackground: _primaryHover,
                  borderColor: _white,
                  hoverBorderColor: _white,
                  onTap: () => unawaited(_downloadUpdate()),
                  textStyle: TextStyle(
                    color: _bg,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 6),
              ],
              SpringButton(
                label: t('Позже', 'Later'),
                height: 30,
                width: 68,
                radius: 9,
                hoverRadius: 11,
                background: Colors.transparent,
                hoverBackground: _line,
                borderColor: Colors.transparent,
                hoverBorderColor: Colors.transparent,
                onTap: _dismissUpdate,
                textStyle: TextStyle(
                  color: _muted,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
                hoverTextColor: _white,
              ),
            ],
          ),
          if (downloading && progress != null) ...[
            const SizedBox(height: 9),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 4,
                backgroundColor: _line,
                valueColor: AlwaysStoppedAnimation<Color>(accent),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _toggleRunning() async {
    if (_busy || _isAutoTesting) {
      return;
    }

    setState(() {
      _busy = true;
      _backendError = null;
      _operationStatus = _active
          ? t('Остановка обхода...', 'Stopping bypass...')
          : t('Запуск обхода...', 'Starting bypass...');
    });

    try {
      if (_active) {
        await _stopProfile();
      } else {
        await _startProfile(_selectedFile);
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _operationStatus = null;
        });
      }
      unawaited(_updateTrayMenu());
    }
  }

  Future<T?> _showSpringDialog<T>(WidgetBuilder builder) {
    return _showSpringDialogOn<T>(context, builder);
  }

  Future<void> _openInfoDialog() async {
    if (_isDialogOpen) {
      return;
    }
    _isDialogOpen = true;
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => _AboutScreen(
            backendReady: _backendReady,
            isAdmin: _isAdmin,
            engineFound: _engineFound,
            active: _active,
            activeProfile: _activeProfile,
            watchdogRestarts: _watchdogRestarts,
            osLabel: _osLabel,
            osVersion: _osVersion,
          ),
        ),
      );
    } finally {
      _isDialogOpen = false;
    }
  }

  Future<void> _openLogsDialog() async {
    if (_isDialogOpen) {
      return;
    }
    _isDialogOpen = true;
    try {
      await _showSpringDialog<void>(
        (dialogContext) => _LogsDialog(
          active: _active,
          profile: _active ? (_activeProfile ?? _selectedFile) : _selectedFile,
          isAdmin: _isAdmin,
          backendReady: _backendReady,
        ),
      );
    } finally {
      _isDialogOpen = false;
    }
  }

  Future<void> _openProfilesModal() async {
    if (_isDialogOpen || _busy) {
      return;
    }
    _isDialogOpen = true;
    var dialogShown = false;
    try {
      final ready = await _ensureBackend();
      if (!ready) {
        if (mounted) {
          setState(() {
            _backendError ??= t(
              'Запустите core.exe от имени администратора',
              'Run core.exe as administrator',
            );
          });
        }
        return;
      }

      await _reloadProfiles();
      await _loadAutotestCache();
      if (!mounted) {
        return;
      }

      dialogShown = true;
      await _showSpringDialog<void>((dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            _profilesDialogSetState = setDialogState;
            return _ProfilesDialog(
              profiles: List<_Profile>.unmodifiable(_profiles),
              selectedFile: _selectedFile,
              activeFile: _activeProfile,
              autoTesting: _isAutoTesting,
              autoCurrent: _autoTestCurrent,
              autoDone: _autoTestDone,
              autoTotal: _autoTestTotal,
              autoResults: _autoTestResults,
              autoBest: _autoTestBest,
              autoBestLatency: _autoTestBestLatency,
              autoCached: _autoTestCached,
              autoMessage: _autoTestMessage,
              autoError: _autoTestError,
              onAutotest: _isAutoTesting
                  ? null
                  : () => unawaited(_startAutotest()),
              onCancelAutotest: _isAutoTesting
                  ? () => unawaited(_cancelAutotest())
                  : null,
              onSkipAutotest: _isAutoTesting
                  ? () => unawaited(_skipAutotestProfile())
                  : null,
              onCheckServices: _isAutoTesting
                  ? null
                  : (profile) async {
                      if (profile.file.isEmpty) {
                        return;
                      }
                      unawaited(_openProfileServiceCheck(profile.file));
                    },
              onSelect: (file) {
                Navigator.of(dialogContext).pop();
                unawaited(_selectProfile(file));
              },
              onEdit: (profile) async {
                final saved = await _openCodeEditor(
                  profile,
                  fromProfiles: true,
                );
                if (saved && mounted && dialogContext.mounted) {
                  setDialogState(() {});
                }
              },
              onUpload: () async {
                await _importProfile();
                if (mounted && dialogContext.mounted) {
                  setDialogState(() {});
                }
              },
              onDelete: (profile) async {
                if (profile.file.toLowerCase() == _systemProfile) {
                  return;
                }
                final error = await _api.deleteProfile(profile.file);
                if (error != null) {
                  if (mounted) {
                    setState(() => _backendError = _friendlyError(error));
                  }
                } else {
                  await _reloadProfiles(
                    preferFile: profile.file == _selectedFile
                        ? null
                        : _selectedFile,
                  );
                  await _refreshAfterProfilesChanged();
                }
                if (mounted && dialogContext.mounted) {
                  setDialogState(() {});
                }
              },
              onTogglePin: (profile) async {
                final error = await _api.togglePin(profile.file);
                if (error != null) {
                  if (mounted) {
                    setState(() => _backendError = _friendlyError(error));
                  }
                } else {
                  await _reloadProfiles(preferFile: _selectedFile);
                }
                if (mounted && dialogContext.mounted) {
                  setDialogState(() {});
                }
              },
            );
          },
        );
      }).whenComplete(() {
        _isDialogOpen = false;
        _profilesDialogSetState = null;
      });
    } finally {
      if (!dialogShown) {
        _isDialogOpen = false;
        _profilesDialogSetState = null;
      }
    }
  }

  Future<void> _openCreateModal() async {
    if (_isDialogOpen || _busy) {
      return;
    }
    _isDialogOpen = true;
    var dialogShown = false;
    try {
      final ready = await _ensureBackend();
      if (!ready) {
        if (mounted) {
          setState(() {
            _backendError ??= t(
              'Запустите core.exe от имени администратора',
              'Run core.exe as administrator',
            );
          });
        }
        return;
      }
      dialogShown = true;
      await _showSpringDialog<void>(
        (dialogContext) => _CreateDialog(onCreate: _createCustomProfile),
      ).whenComplete(() => _isDialogOpen = false);
    } finally {
      if (!dialogShown) {
        _isDialogOpen = false;
      }
    }
  }

  Future<void> _openSettingsModal() async {
    if (_isDialogOpen) {
      return;
    }
    _isDialogOpen = true;
    var dialogShown = false;
    Timer? statusTimer;
    try {
      dialogShown = true;
      unawaited(_refreshSystemStatus());
      statusTimer = Timer.periodic(
        const Duration(seconds: 4),
        (_) => unawaited(_refreshSystemStatus()),
      );
      await _showSpringDialog<void>((dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            _settingsDialogSetState = setDialogState;
            void refresh() {
              if (dialogContext.mounted) {
                setDialogState(() {});
              }
            }

            return _SettingsDialog(
              autoStart: _autoStart,
              runOnOpen: _runOnOpen,
              minimizeToTray: _minimizeToTray,
              dnsProtection: _dnsProtection,
              dnsProvider: _dnsProvider,
              dnsCustomPrimary: _dnsCustomPrimary,
              dnsCustomSecondary: _dnsCustomSecondary,
              dnsCustomDoH: _dnsCustomDoH,
              dnsState: _dnsState,
              autostartState: _autostartState,
              serviceState: _serviceState,
              telegramHostsState: _telegramHostsState,
              autoRestartNetwork: _autoRestartNetwork,
              telegramFix: _telegramFix,
              autoApplyAutotest: _autoApplyAutotest,
              note: _settingsNote,
              onAutoStartChanged: (value) {
                setDialogState(() {});
                unawaited(
                  _changeSetting('autostart', value).then((_) => refresh()),
                );
              },
              onRunOnOpenChanged: (value) {
                setDialogState(() {});
                unawaited(
                  _changeSetting('bypass', value).then((_) => refresh()),
                );
              },
              onMinimizeToTrayChanged: (value) {
                setDialogState(() {});
                unawaited(_changeSetting('tray', value).then((_) => refresh()));
              },
              onDnsProtectionChanged: (value) {
                setDialogState(() {});
                unawaited(_changeSetting('dns', value).then((_) => refresh()));
              },
              onDnsConfigChanged: (provider, primary, secondary, doh) async {
                final ok = await _applyDnsSettings(
                  provider: provider,
                  primary: primary,
                  secondary: secondary,
                  doh: doh,
                );
                refresh();
                return ok;
              },
              onAutoRestartNetworkChanged: (value) {
                setDialogState(() {});
                unawaited(
                  _changeSetting('network', value).then((_) => refresh()),
                );
              },
              onTelegramFixChanged: (value) {
                setDialogState(() {});
                unawaited(
                  _changeSetting('telegram', value).then((_) => refresh()),
                );
              },
              onAutoApplyAutotestChanged: (value) {
                setDialogState(() {});
                unawaited(
                  _changeSetting('autoapply', value).then((_) => refresh()),
                );
              },
              onUpdateLists: _updateLists,
              onOptimize: _optimizePresets,
              onExportBackup: _exportBackup,
              onImportBackup: _importBackup,
              onIntegrityCheck: _checkIntegrity,
              onRepair: _repairInstallation,
            );
          },
        );
      }).whenComplete(() {
        _isDialogOpen = false;
        _settingsDialogSetState = null;
        statusTimer?.cancel();
        statusTimer = null;
      });
    } finally {
      if (!dialogShown) {
        _isDialogOpen = false;
        _settingsDialogSetState = null;
        statusTimer?.cancel();
        statusTimer = null;
      }
    }
  }

  Future<String?> _createCustomProfile(_CreateRequest request) async {
    final ready = await _ensureBackend();
    if (!ready) {
      return t('core.exe не отвечает', 'core.exe is not responding');
    }

    final response = await _api.createCustomProfile(
      name: request.name,
      exe: request.exe,
      services: request.services,
      customDomains: request.customDomains,
      customPorts: request.customPorts,
      pin: request.pin,
      startNow: request.startNow,
    );
    final error = _api.errorOf(
      response,
      t('core.exe не отвечает', 'core.exe is not responding'),
    );
    if (error != null) {
      final text = _friendlyError(error);
      if (mounted) {
        setState(() => _backendError = text);
      }
      return text;
    }

    final file = response?['profile'];
    final started = response?['started'] == true;
    final warning = response?['message'];
    if (file is String && file.isNotEmpty) {
      await _reloadProfiles(preferFile: file);
      if (started) {
        if (mounted) {
          setState(() {
            _active = true;
            _activeProfile = file;
            _backendError = null;
          });
        }
      } else if (warning is String && warning.trim().isNotEmpty) {
        if (mounted) {
          setState(() => _backendError = warning.trim());
        }
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    return Scaffold(
      body: Stack(
        children: [
          Column(
            children: [
              _TitleBar(
                active: _active,
                onLogs: _openLogsDialog,
                onSettings: _openSettingsModal,
                onClose: _handleCloseButton,
              ),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 680),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const IgnorePointer(child: _AppLogo(size: 46)),
                        const SizedBox(height: 24),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            SpringButton(
                              label: t('ПРОФИЛИ', 'PROFILES'),
                              iconBuilder: (color) =>
                                  AppSvgIcon('folder', size: 19, color: color),
                              iconGap: 9,
                              width: 170,
                              height: 56,
                              radius: 20,
                              hoverRadius: 24,
                              onTap: _openProfilesModal,
                              textStyle: TextStyle(
                                color: _white,
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.4,
                              ),
                            ),
                            const SizedBox(width: 20),
                            SpringButton(
                              label: _active
                                  ? t('ОСТАНОВИТЬ', 'STOP')
                                  : t('ЗАПУСТИТЬ', 'START'),
                              iconBuilder: (color) => AppSvgIcon(
                                _active ? 'stop' : 'play',
                                size: 22,
                                color: color,
                              ),
                              iconGap: 10,
                              width: 240,
                              height: 72,
                              radius: 26,
                              hoverRadius: 30,
                              background: _active ? _bg : _white,
                              hoverBackground: _active
                                  ? _hoverBgStrong
                                  : _primaryHover,
                              borderColor: _white,
                              hoverBorderColor: _white,
                              borderWidth: _active ? 2 : 1,
                              decorationDuration: const Duration(
                                milliseconds: 250,
                              ),
                              decorationCurve: Curves.easeOutCubic,
                              onTap: _toggleRunning,
                              textStyle: TextStyle(
                                color: _active ? _white : _bg,
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 2,
                              ),
                            ),
                            const SizedBox(width: 20),
                            SpringButton(
                              label: t('СОЗДАТЬ', 'CREATE'),
                              iconBuilder: (color) =>
                                  AppSvgIcon('add', size: 19, color: color),
                              iconGap: 9,
                              width: 170,
                              height: 56,
                              radius: 20,
                              hoverRadius: 24,
                              onTap: _openCreateModal,
                              textStyle: TextStyle(
                                color: _white,
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.4,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: 380,
                          child: Text(
                            _statusLine,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: _backendError != null ? _mutedDim : _muted,
                              fontSize: 13,
                              letterSpacing: 0.3,
                            ),
                          ),
                        ),
                        if (_active && _availability.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (
                                var i = 0;
                                i < _watchedServiceSlugs.length;
                                i++
                              ) ...[
                                if (i > 0) const SizedBox(width: 8),
                                _AvailabilityChip(
                                  label: _serviceName(_watchedServiceSlugs[i]),
                                  status:
                                      _availability[_watchedServiceSlugs[i]]
                                          ?.status ??
                                      'broken',
                                  latencyMs:
                                      _availability[_watchedServiceSlugs[i]]
                                          ?.latencyMs,
                                ),
                              ],
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          Positioned(
            left: 24,
            bottom: 20,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                _InfoButton(onTap: _openInfoDialog),
                const SizedBox(width: 14),
                _SystemBadge(label: _osLabel, version: _osVersion),
              ],
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 20,
            child: Center(
              child: _PingIndicator(
                ping: _ping,
                busy: _pingBusy,
                online: _networkOk,
                onTap: () => unawaited(_refreshPing()),
              ),
            ),
          ),
          Positioned(
            right: 24,
            bottom: 20,
            child: _GithubBadge(onTap: _openGithub),
          ),
          if (_startupUpdate != null)
            Positioned(
              left: 16,
              right: 16,
              top: 68,
              child: Center(child: _buildUpdateStrip()),
            ),
          if (_diagVisible)
            Positioned.fill(
              child: AnimatedOpacity(
                opacity: _booting ? 1 : 0,
                duration: const Duration(milliseconds: 350),
                curve: Curves.easeOutCubic,
                child: _DiagnosticsScreen(
                  progress: _progress,
                  status: _status,
                  failed: _diagFailed,
                  onRetry: _runDiagnostics,
                  onOffline: _enterOffline,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

Future<T?> _showSpringDialogOn<T>(
  BuildContext context,
  WidgetBuilder builder,
) async {
  FocusManager.instance.primaryFocus?.unfocus();
  try {
    return await showGeneralDialog<T>(
      context: context,
      barrierDismissible: true,
      barrierLabel: t('Закрыть', 'Close'),
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (dialogContext, animation, secondaryAnimation) {
        return builder(dialogContext);
      },
      transitionBuilder: (dialogContext, animation, secondaryAnimation, child) {
        final fade = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        final scale = Tween<double>(begin: 0.92, end: 1.0).animate(
          CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutBack,
            reverseCurve: Curves.easeInCubic,
          ),
        );

        return Stack(
          fit: StackFit.expand,
          children: [
            FadeTransition(
              opacity: fade,
              child: _DialogBarrier(
                onTap: () {
                  if (animation.status == AnimationStatus.completed) {
                    Navigator.of(dialogContext).maybePop();
                  }
                },
              ),
            ),
            FadeTransition(
              opacity: fade,
              child: ScaleTransition(scale: scale, child: child),
            ),
          ],
        );
      },
    );
  } finally {
    FocusManager.instance.primaryFocus?.unfocus();
  }
}

// ---------------------------------------------------------------------------
// Окно профилей
// ---------------------------------------------------------------------------
class _DialogBarrier extends StatelessWidget {
  const _DialogBarrier({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: ColoredBox(color: _barrierColor),
    );
  }
}

class _ProfilesDialog extends StatefulWidget {
  const _ProfilesDialog({
    required this.profiles,
    required this.selectedFile,
    required this.onSelect,
    required this.onEdit,
    required this.onUpload,
    required this.onDelete,
    required this.onTogglePin,
    this.onCheckServices,
    this.activeFile,
    this.autoTesting = false,
    this.autoCurrent,
    this.autoDone = 0,
    this.autoTotal = 0,
    this.autoResults = const {},
    this.autoBest,
    this.autoBestLatency,
    this.autoCached = false,
    this.autoMessage,
    this.autoError,
    this.onAutotest,
    this.onCancelAutotest,
    this.onSkipAutotest,
  });

  final List<_Profile> profiles;
  final String selectedFile;
  final String? activeFile;
  final ValueChanged<String> onSelect;
  final Future<void> Function(_Profile profile) onEdit;
  final Future<void> Function() onUpload;
  final Future<void> Function(_Profile profile) onDelete;
  final Future<void> Function(_Profile profile) onTogglePin;
  final Future<void> Function(_Profile profile)? onCheckServices;

  final bool autoTesting;
  final String? autoCurrent;
  final int autoDone;
  final int autoTotal;
  final Map<String, Map<String, dynamic>> autoResults;
  final String? autoBest;
  final int? autoBestLatency;
  final bool autoCached;
  final String? autoMessage;
  final String? autoError;
  final VoidCallback? onAutotest;
  final VoidCallback? onCancelAutotest;
  final VoidCallback? onSkipAutotest;

  @override
  State<_ProfilesDialog> createState() => _ProfilesDialogState();
}

class _ProfilesDialogState extends State<_ProfilesDialog> {
  final SpringScrollController _scrollController = SpringScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  String? _resultLine(String file) {
    final result = widget.autoResults[file];
    if (result == null) {
      return null;
    }
    if (result['skipped'] == true) {
      return t('↷ пропущен', '↷ skipped');
    }
    final passed = (result['passed'] as num?)?.toInt() ?? 0;
    final total = (result['total'] as num?)?.toInt() ?? 0;
    final latency = (result['latency_ms'] as num?)?.toInt() ?? 0;
    final error = result['error'];
    if (error is String && error.trim().isNotEmpty) {
      return t('✕ нет связи', '✕ no connection');
    }
    if (passed == 0) {
      return '✕ 0/$total';
    }
    if (passed < total) {
      return t(
        '⚠ $passed/$total • $latency мс',
        '⚠ $passed/$total • $latency ms',
      );
    }
    return t(
      '✓ $passed/$total • $latency мс',
      '✓ $passed/$total • $latency ms',
    );
  }

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    final profiles = widget.profiles;
    final showAutoBox =
        widget.autoTesting ||
        widget.autoResults.isNotEmpty ||
        widget.autoBest != null ||
        widget.autoCached ||
        widget.autoError != null;
    final skippedCount = widget.autoResults.values
        .where((result) => result['skipped'] == true)
        .length;
    final progressValue = widget.autoTotal > 0
        ? (widget.autoDone / widget.autoTotal).clamp(0.0, 1.0)
        : null;
    final percent = progressValue == null
        ? null
        : (progressValue * 100).round();

    return Dialog(
      backgroundColor: _bg,
      surfaceTintColor: Colors.transparent,
      insetPadding: EdgeInsets.all(20),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: _line),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400, maxHeight: 440),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      t('ПРОФИЛИ', 'PROFILES'),
                      style: TextStyle(
                        color: _muted,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.6,
                      ),
                    ),
                  ),
                  Text(
                    '${profiles.length}',
                    style: TextStyle(
                      color: _mutedDim,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.4,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Flexible(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 210),
                  child: profiles.isEmpty
                      ? Padding(
                          padding: EdgeInsets.symmetric(vertical: 24),
                          child: Text(
                            t('Профили не найдены', 'No profiles found'),
                            textAlign: TextAlign.center,
                            style: TextStyle(color: _muted, fontSize: 12),
                          ),
                        )
                      : ListView.separated(
                          controller: _scrollController,
                          shrinkWrap: true,
                          padding: const EdgeInsetsDirectional.only(end: 6),
                          itemCount: profiles.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (context, index) {
                            final profile = profiles[index];
                            final isSystem =
                                profile.file.toLowerCase() == 'maintroll.bat';
                            return _ProfileRow(
                              file: profile.file,
                              pinned: profile.pinned,
                              selected: profile.file == widget.selectedFile,
                              isActive: profile.file == widget.activeFile,
                              isBest: profile.file == widget.autoBest,
                              isTesting:
                                  widget.autoTesting &&
                                  profile.file == widget.autoCurrent,
                              resultLine: _resultLine(profile.file),
                              onTap: widget.autoTesting
                                  ? () {}
                                  : () => widget.onSelect(profile.file),
                              onCheckServices: widget.onCheckServices == null
                                  ? null
                                  : () {
                                      unawaited(
                                        widget.onCheckServices!(profile),
                                      );
                                    },
                              onTogglePin: () {
                                unawaited(widget.onTogglePin(profile));
                              },
                              onEdit: () {
                                unawaited(widget.onEdit(profile));
                              },
                              onDelete: isSystem
                                  ? null
                                  : () {
                                      unawaited(widget.onDelete(profile));
                                    },
                            );
                          },
                        ),
                ),
              ),
              if (showAutoBox) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: _card,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: _line),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.autoError != null
                            ? t(
                                'Ошибка: ${widget.autoError}',
                                'Error: ${widget.autoError}',
                              )
                            : (widget.autoBest != null
                                  ? () {
                                      final cached = widget.autoCached
                                          ? t('Из кэша • ', 'Cached • ')
                                          : '';
                                      final worst =
                                          widget.autoBestLatency != null
                                          ? t(
                                              ' • худшая задержка ${widget.autoBestLatency} мс',
                                              ' • worst latency ${widget.autoBestLatency} ms',
                                            )
                                          : '';
                                      return '$cached${widget.autoBest}$worst';
                                    }()
                                  : (widget.autoMessage ??
                                        t(
                                          'Автоподбор...',
                                          'Auto-selecting...',
                                        ))),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: widget.autoError != null
                              ? _dangerSoft
                              : _white,
                          fontSize: 11.5,
                          height: 1.35,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (widget.autoBest != null &&
                          widget.autoError == null) ...[
                        const SizedBox(height: 5),
                        Text(
                          t(
                            'Задержка измерена до YouTube, Discord и Telegram. '
                                'Автоподбор выбирает профиль с лучшим откликом, '
                                'но не уменьшает задержку провайдера.',
                            'Latency is measured to YouTube, Discord and Telegram. '
                                'Auto-selection picks the profile with the best '
                                'response; it does not reduce ISP latency.',
                          ),
                          style: TextStyle(
                            color: _muted,
                            fontSize: 10,
                            height: 1.35,
                          ),
                        ),
                      ],
                      if (widget.autoTesting) ...[
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: progressValue,
                            minHeight: 5,
                            backgroundColor: _line,
                            valueColor: AlwaysStoppedAnimation<Color>(_white),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                widget.autoCurrent != null
                                    ? '${widget.autoCurrent}'
                                    : t('Подготовка...', 'Preparing...'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: _muted,
                                  fontSize: 10.5,
                                  fontFamily: _monoFamily,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '${widget.autoDone} / ${widget.autoTotal}'
                              '${percent != null ? ' • $percent%' : ''}'
                              '${skippedCount > 0 ? ' • ${t('пропущено', 'skipped')}: $skippedCount' : ''}',
                              style: TextStyle(color: _muted, fontSize: 10.5),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),
              if (widget.autoTesting)
                Row(
                  children: [
                    Expanded(
                      child: SpringButton(
                        label: t('Пропустить', 'Skip'),
                        height: 44,
                        radius: 14,
                        hoverRadius: 18,
                        onTap: widget.onSkipAutotest ?? () {},
                        textStyle: TextStyle(
                          color: _white,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SpringButton(
                        label: t('Остановить тест', 'Stop test'),
                        iconBuilder: (color) =>
                            AppSvgIcon('stop', size: 16, color: color),
                        iconGap: 8,
                        height: 44,
                        radius: 14,
                        hoverRadius: 18,
                        onTap: widget.onCancelAutotest ?? () {},
                        textStyle: TextStyle(
                          color: _white,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ),
                  ],
                )
              else
                Row(
                  children: [
                    Expanded(
                      child: SpringButton(
                        label: t('Автоподбор', 'Auto-select'),
                        iconBuilder: (color) =>
                            AppSvgIcon('refresh', size: 16, color: color),
                        iconGap: 8,
                        height: 44,
                        radius: 14,
                        hoverRadius: 18,
                        onTap: widget.onAutotest ?? () {},
                        textStyle: TextStyle(
                          color: _white,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SpringButton(
                        label: t('Загрузить .bat', 'Upload .bat'),
                        iconBuilder: (color) =>
                            AppSvgIcon('folder', size: 16, color: color),
                        iconGap: 8,
                        height: 44,
                        radius: 14,
                        hoverRadius: 18,
                        onTap: widget.onUpload,
                        textStyle: TextStyle(
                          color: _white,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 8),
              SpringButton(
                label: t('Закрыть', 'Close'),
                height: 44,
                radius: 14,
                hoverRadius: 18,
                background: Colors.transparent,
                hoverBackground: _hoverBg,
                onTap: () => Navigator.of(context).pop(),
                textStyle: TextStyle(
                  color: _muted,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.3,
                ),
                hoverTextColor: _white,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileRow extends StatelessWidget {
  const _ProfileRow({
    required this.file,
    required this.selected,
    required this.onTap,
    this.onEdit,
    this.onDelete,
    this.onTogglePin,
    this.onCheckServices,
    this.pinned = false,
    this.isActive = false,
    this.isBest = false,
    this.isTesting = false,
    this.resultLine,
  });

  final String file;
  final bool selected;
  final bool pinned;
  final bool isActive;
  final bool isBest;
  final bool isTesting;
  final String? resultLine;
  final VoidCallback onTap;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final VoidCallback? onTogglePin;
  final VoidCallback? onCheckServices;

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    return SpringButton(
      onTap: onTap,
      height: 46,
      radius: 14,
      hoverRadius: 16,
      background: _card,
      hoverBackground: _hoverBg,
      borderColor: selected ? _white : _line,
      hoverBorderColor: selected ? _white : _lineHover,
      borderWidth: selected ? 1.4 : 1,
      hoverScale: 1.02,
      tapScale: 0.97,
      padding: const EdgeInsetsDirectional.only(start: 16, end: 8),
      alignment: AlignmentDirectional.centerStart,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  file,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: _white,
                    fontSize: 12.5,
                    fontFamily: _monoFamily,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.2,
                  ),
                ),
                if (isTesting || resultLine != null) ...[
                  SizedBox(height: 2),
                  Text(
                    isTesting
                        ? t('Тест: $file...', 'Testing: $file...')
                        : (resultLine ?? ''),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: isTesting ? _muted : _successSoft,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ] else if (isActive || isBest) ...[
                  SizedBox(height: 2),
                  Text(
                    isBest
                        ? t('ЛУЧШИЙ ОТКЛИК', 'BEST RESPONSE')
                        : t('АКТИВЕН', 'ACTIVE'),
                    style: TextStyle(
                      color: isBest ? _white : _muted,
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (onCheckServices != null) ...[
            SizedBox(width: 8),
            SpringButton(
              iconBuilder: (color) =>
                  AppSvgIcon('shield_check', size: 15, color: color),
              onTap: onCheckServices,
              width: 26,
              height: 26,
              radius: 8,
              hoverRadius: 9,
              background: Colors.transparent,
              hoverBackground: _line,
              borderColor: Colors.transparent,
              hoverBorderColor: Colors.transparent,
              hoverScale: 1.1,
              tapScale: 0.9,
              textStyle: TextStyle(color: _muted),
              hoverTextColor: _white,
            ),
          ],
          if (onTogglePin != null) ...[
            const SizedBox(width: 8),
            SpringButton(
              label: pinned ? '★' : '☆',
              onTap: onTogglePin,
              width: 26,
              height: 26,
              radius: 8,
              hoverRadius: 9,
              background: Colors.transparent,
              hoverBackground: _line,
              borderColor: Colors.transparent,
              hoverBorderColor: Colors.transparent,
              hoverScale: 1.1,
              tapScale: 0.9,
              textStyle: TextStyle(
                color: pinned ? _white : _muted,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
              hoverTextColor: _white,
            ),
          ],
          if (onEdit != null) ...[
            SizedBox(width: 8),
            SpringButton(
              label: t('Код', 'Code'),
              onTap: onEdit,
              width: 44,
              height: 26,
              radius: 8,
              hoverRadius: 9,
              background: Colors.transparent,
              hoverBackground: _line,
              borderColor: Colors.transparent,
              hoverBorderColor: Colors.transparent,
              hoverScale: 1.06,
              tapScale: 0.94,
              textStyle: TextStyle(
                color: _muted,
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.2,
              ),
              hoverTextColor: _white,
            ),
          ],
          if (onDelete != null) ...[
            SizedBox(width: 8),
            SpringButton(
              iconBuilder: (color) =>
                  AppSvgIcon('delete', size: 16, color: color),
              onTap: onDelete,
              width: 26,
              height: 26,
              radius: 8,
              hoverRadius: 9,
              background: Colors.transparent,
              hoverBackground: _line,
              borderColor: Colors.transparent,
              hoverBorderColor: Colors.transparent,
              hoverScale: 1.1,
              tapScale: 0.9,
              textStyle: TextStyle(color: _muted),
              hoverTextColor: _white,
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Редактор кода профиля
// ---------------------------------------------------------------------------
class _CodeDialog extends StatefulWidget {
  const _CodeDialog({
    required this.fileName,
    required this.initialContent,
    required this.onSave,
  });

  final String fileName;
  final String initialContent;
  final Future<String?> Function(String content) onSave;

  @override
  State<_CodeDialog> createState() => _CodeDialogState();
}

class _CodeDialogState extends State<_CodeDialog> {
  late final TextEditingController _controller;
  final SpringScrollController _scrollController = SpringScrollController();
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialContent);
  }

  @override
  void dispose() {
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) {
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });

    final error = await widget.onSave(_controller.text);
    if (!mounted) {
      return;
    }
    if (error == null) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _saving = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    return Dialog(
      backgroundColor: _bg,
      surfaceTintColor: Colors.transparent,
      insetPadding: EdgeInsets.all(20),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: _line),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600, maxHeight: 430),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: SingleChildScrollView(
            controller: _scrollController,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.fileName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: _white,
                          fontSize: 13,
                          fontFamily: _monoFamily,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.2,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: _card,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: _line),
                      ),
                      child: Text(
                        'BAT',
                        style: TextStyle(
                          color: _muted,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 260,
                  child: Container(
                    decoration: BoxDecoration(
                      color: _card,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: _line),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: TextField(
                      controller: _controller,
                      expands: true,
                      maxLines: null,
                      minLines: null,
                      textAlignVertical: TextAlignVertical.top,
                      keyboardType: TextInputType.multiline,
                      cursorColor: _white,
                      cursorWidth: 1,
                      style: TextStyle(
                        color: _textBody,
                        fontSize: 12,
                        height: 1.45,
                        fontFamily: _monoFamily,
                      ),
                      decoration: const InputDecoration(
                        isDense: true,
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _error!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: _muted,
                      fontSize: 11.5,
                      letterSpacing: 0.2,
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: SpringButton(
                        label: t('Отмена', 'Cancel'),
                        height: 44,
                        radius: 14,
                        hoverRadius: 18,
                        background: Colors.transparent,
                        hoverBackground: _hoverBg,
                        onTap: _saving
                            ? null
                            : () => Navigator.of(context).pop(false),
                        textStyle: TextStyle(
                          color: _muted,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.5,
                        ),
                        hoverTextColor: _white,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: SpringButton(
                        label: _saving
                            ? t('Сохранение...', 'Saving...')
                            : t('Сохранить', 'Save'),
                        height: 44,
                        radius: 14,
                        hoverRadius: 18,
                        background: _white,
                        hoverBackground: _primaryHover,
                        borderColor: _white,
                        hoverBorderColor: _white,
                        onTap: _saving ? null : _save,
                        textStyle: TextStyle(
                          color: _bg,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.7,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Окно настроек
// ---------------------------------------------------------------------------
class _SettingsDialog extends StatefulWidget {
  const _SettingsDialog({
    required this.autoStart,
    required this.runOnOpen,
    required this.minimizeToTray,
    required this.dnsProtection,
    required this.dnsProvider,
    required this.dnsCustomPrimary,
    required this.dnsCustomSecondary,
    required this.dnsCustomDoH,
    required this.autoRestartNetwork,
    required this.telegramFix,
    this.autoApplyAutotest = false,
    required this.onAutoStartChanged,
    required this.onRunOnOpenChanged,
    required this.onMinimizeToTrayChanged,
    required this.onDnsProtectionChanged,
    required this.onDnsConfigChanged,
    required this.onAutoRestartNetworkChanged,
    required this.onTelegramFixChanged,
    this.onAutoApplyAutotestChanged,
    required this.onUpdateLists,
    required this.onOptimize,
    required this.onExportBackup,
    required this.onImportBackup,
    required this.onIntegrityCheck,
    required this.onRepair,
    this.dnsState,
    this.autostartState,
    this.serviceState,
    this.telegramHostsState,
    this.note,
  });

  final bool autoStart;
  final bool runOnOpen;
  final bool minimizeToTray;
  final bool dnsProtection;
  final String dnsProvider;
  final String dnsCustomPrimary;
  final String dnsCustomSecondary;
  final String dnsCustomDoH;
  final bool autoRestartNetwork;
  final bool telegramFix;
  final bool autoApplyAutotest;
  final Map<String, dynamic>? dnsState;
  final Map<String, dynamic>? autostartState;
  final Map<String, dynamic>? serviceState;
  final Map<String, dynamic>? telegramHostsState;
  final ValueChanged<bool> onAutoStartChanged;
  final ValueChanged<bool> onRunOnOpenChanged;
  final ValueChanged<bool> onMinimizeToTrayChanged;
  final ValueChanged<bool> onDnsProtectionChanged;
  final Future<bool> Function(
    String provider,
    String primary,
    String secondary,
    String doh,
  )
  onDnsConfigChanged;
  final ValueChanged<bool> onAutoRestartNetworkChanged;
  final ValueChanged<bool> onTelegramFixChanged;
  final ValueChanged<bool>? onAutoApplyAutotestChanged;
  final Future<String> Function() onUpdateLists;
  final Future<String> Function() onOptimize;
  final Future<String> Function() onExportBackup;
  final Future<String> Function() onImportBackup;
  final Future<Map<String, dynamic>?> Function() onIntegrityCheck;
  final Future<Map<String, dynamic>?> Function() onRepair;
  final String? note;

  @override
  State<_SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends State<_SettingsDialog> {
  final SpringScrollController _scrollController = SpringScrollController();
  final TextEditingController _primaryController = TextEditingController();
  final TextEditingController _secondaryController = TextEditingController();
  final TextEditingController _dohController = TextEditingController();
  String? _note;
  late String _selectedProvider;
  bool _basesUpdated = false;
  bool _listsBusy = false;
  bool _optimizeBusy = false;
  bool _dnsBusy = false;
  bool _backupBusy = false;
  bool _integrityBusy = false;
  bool _repairBusy = false;
  Map<String, dynamic>? _integrityReport;

  @override
  void initState() {
    super.initState();
    _note = widget.note;
    _selectedProvider = widget.dnsProvider;
    _primaryController.text = widget.dnsCustomPrimary;
    _secondaryController.text = widget.dnsCustomSecondary;
    _dohController.text = widget.dnsCustomDoH;
  }

  @override
  void didUpdateWidget(covariant _SettingsDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Родитель присылает свежий статус после сохранения настройки.
    // Локальный результат «Обновить базы» / «Оптимизировать» при этом
    // не должен затираться старым значением.
    if (widget.note != oldWidget.note) {
      _note = widget.note;
    }
    if (widget.dnsProvider != oldWidget.dnsProvider) {
      _selectedProvider = widget.dnsProvider;
    }
    if (widget.dnsCustomPrimary != oldWidget.dnsCustomPrimary) {
      _primaryController.text = widget.dnsCustomPrimary;
    }
    if (widget.dnsCustomSecondary != oldWidget.dnsCustomSecondary) {
      _secondaryController.text = widget.dnsCustomSecondary;
    }
    if (widget.dnsCustomDoH != oldWidget.dnsCustomDoH) {
      _dohController.text = widget.dnsCustomDoH;
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _primaryController.dispose();
    _secondaryController.dispose();
    _dohController.dispose();
    super.dispose();
  }

  Future<void> _runUpdateLists() async {
    if (_listsBusy) {
      return;
    }
    setState(() {
      _listsBusy = true;
    });
    final text = await widget.onUpdateLists();
    if (!mounted) {
      return;
    }
    final failed = isErrorText(text);
    setState(() {
      _listsBusy = false;
      _basesUpdated = !failed;
      _note = text;
    });
  }

  Future<void> _runOptimize() async {
    if (_optimizeBusy) {
      return;
    }
    setState(() {
      _optimizeBusy = true;
      _note = t('Оптимизация пресетов...', 'Optimizing presets...');
    });
    final text = await widget.onOptimize();
    if (!mounted) {
      return;
    }
    final failed = isErrorText(text);
    setState(() {
      _optimizeBusy = false;
      _note = text;
      if (failed) {
        _basesUpdated = false;
      }
    });
  }

  Future<void> _setLanguage(AppLanguage language) async {
    if (appLanguage.value == language) {
      return;
    }
    setState(() => _note = null);
    await setAppLanguage(language);
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _setTheme(AppTheme theme) async {
    if (appTheme.value == theme) {
      return;
    }
    await setAppTheme(theme);
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _selectProvider(String? value) async {
    if (value == null || _dnsBusy) {
      return;
    }
    final previous = _selectedProvider;
    setState(() {
      _selectedProvider = value;
      if (value == 'custom') {
        _note = t(
          'Укажите DNS-серверы и нажмите «Применить»',
          'Enter DNS servers and press "Apply"',
        );
      }
    });
    if (value == 'custom') {
      return;
    }
    setState(() => _dnsBusy = true);
    final ok = await widget.onDnsConfigChanged(
      value,
      _primaryController.text.trim(),
      _secondaryController.text.trim(),
      _dohController.text.trim(),
    );
    if (!mounted) {
      return;
    }
    setState(() {
      _dnsBusy = false;
      if (!ok) {
        _selectedProvider = widget.dnsProvider == value
            ? previous
            : widget.dnsProvider;
      }
    });
  }

  Future<void> _applyCustomDns() async {
    if (_dnsBusy) {
      return;
    }
    setState(() => _dnsBusy = true);
    final ok = await widget.onDnsConfigChanged(
      'custom',
      _primaryController.text.trim(),
      _secondaryController.text.trim(),
      _dohController.text.trim(),
    );
    if (!mounted) {
      return;
    }
    setState(() {
      _dnsBusy = false;
      if (!ok) {
        _selectedProvider = widget.dnsProvider;
      }
    });
  }

  Future<void> _exportBackup() async {
    if (_backupBusy) {
      return;
    }
    setState(() => _backupBusy = true);
    final text = await widget.onExportBackup();
    if (!mounted) {
      return;
    }
    setState(() {
      _backupBusy = false;
      _note = text;
    });
  }

  Future<void> _importBackup() async {
    if (_backupBusy) {
      return;
    }
    setState(() => _backupBusy = true);
    final text = await widget.onImportBackup();
    if (!mounted) {
      return;
    }
    setState(() {
      _backupBusy = false;
      _note = text;
    });
  }

  Future<void> _checkIntegrity() async {
    if (_integrityBusy || _repairBusy) {
      return;
    }
    setState(() {
      _integrityBusy = true;
      _note = t('Проверка целостности...', 'Checking integrity...');
    });
    final report = await widget.onIntegrityCheck();
    if (!mounted) {
      return;
    }
    setState(() {
      _integrityBusy = false;
      if (report != null) {
        _integrityReport = report;
        final issues = (report['issues'] as num?)?.toInt() ?? 0;
        _note = issues == 0
            ? t(
                'Проверка пройдена: все компоненты на месте',
                'Check passed: all components are in place',
              )
            : t('Найдено проблем: $issues', 'Issues found: $issues');
      }
    });
  }

  Future<void> _repair() async {
    if (_integrityBusy || _repairBusy) {
      return;
    }
    setState(() {
      _repairBusy = true;
      _note = t('Починка установки...', 'Repairing installation...');
    });
    final report = await widget.onRepair();
    if (!mounted) {
      return;
    }
    setState(() {
      _repairBusy = false;
      if (report != null) {
        _integrityReport = report;
      }
    });
  }

  String _providerLabel(String id) {
    switch (id) {
      case 'google':
        return 'Google (8.8.8.8)';
      case 'quad9':
        return 'Quad9 (9.9.9.9)';
      case 'adguard':
        return 'AdGuard (94.140.14.14)';
      case 'custom':
        return t('Свой сервер', 'Custom server');
      default:
        return 'Cloudflare (1.1.1.1)';
    }
  }

  (Color, String) _dnsStatus() {
    if (!widget.dnsProtection) {
      return (_mutedDim, t('Защита DNS выключена', 'DNS protection is off'));
    }
    final state = widget.dnsState;
    if (state == null) {
      return (_muted, t('Проверка состояния...', 'Checking state...'));
    }
    final kind = (state['state'] ?? '').toString();
    final protectedCount = (state['protected_adapters'] as num?)?.toInt() ?? 0;
    final total = (state['total_adapters'] as num?)?.toInt() ?? 0;
    switch (kind) {
      case 'active':
        return (
          _success,
          t(
            'DNS активен на всех адаптерах ($protectedCount/$total)',
            'DNS active on all adapters ($protectedCount/$total)',
          ),
        );
      case 'partial':
        return (
          _warning,
          t(
            'DNS активен частично ($protectedCount/$total)',
            'DNS partially active ($protectedCount/$total)',
          ),
        );
      case 'inactive':
        return (
          _warning,
          t('DNS не применён к сети', 'DNS is not applied to network'),
        );
      default:
        final error = (state['error'] ?? '').toString().trim();
        return (
          _warning,
          error.isNotEmpty
              ? t(
                  'Не удалось проверить DNS: $error',
                  'Could not check DNS: $error',
                )
              : t('Состояние DNS неизвестно', 'DNS state is unknown'),
        );
    }
  }

  (Color, String) _telegramStatus() {
    if (!widget.telegramFix) {
      return (
        _mutedDim,
        t('Исправление Telegram выключено', 'Telegram fix is disabled'),
      );
    }
    final state = widget.telegramHostsState;
    if (state == null) {
      return (_muted, t('Проверка состояния...', 'Checking state...'));
    }
    final active = state['active'] == true;
    final admin = state['admin'] == true;
    final error = (state['error'] ?? '').toString().trim();
    final ip = (state['ip'] ?? '149.154.167.220').toString();
    if (active) {
      return (
        _success,
        t(
          'Telegram Web/API исправлен: hosts → $ip, правило MTProto добавлено',
          'Telegram Web/API fixed: hosts → $ip, MTProto rule added',
        ),
      );
    }
    if (!admin) {
      return (
        _warning,
        t(
          'Нужны права администратора для записи hosts',
          'Administrator rights are required to update hosts',
        ),
      );
    }
    return (
      _warning,
      error.isNotEmpty
          ? t(
              'Hosts для Telegram не применён: $error',
              'Telegram hosts not applied: $error',
            )
          : t(
              'Hosts для Telegram не применён — нажмите «Починить»',
              'Telegram hosts not applied — click "Repair"',
            ),
    );
  }

  (Color, String) _autostartStatus() {
    if (!widget.autoStart) {
      return (_mutedDim, t('Автозапуск выключен', 'Autostart is off'));
    }
    final state = widget.autostartState;
    if (state == null) {
      return (_muted, t('Проверка состояния...', 'Checking state...'));
    }
    final registered = state['registered'] == true;
    final coreRegistered = state['core_registered'] == true;
    if (registered && coreRegistered) {
      return (
        _success,
        t(
          'Зарегистрирован в системе (обход + core.exe)',
          'Registered in the system (bypass + core.exe)',
        ),
      );
    }
    if (registered || coreRegistered) {
      return (_warning, t('Зарегистрирован частично', 'Partially registered'));
    }
    return (
      _warning,
      t('Не зарегистрирован в системе', 'Not registered in the system'),
    );
  }

  (Color, String) _serviceStatus() {
    final state = widget.serviceState;
    if (state == null) {
      return (_muted, t('Проверка службы...', 'Checking service...'));
    }
    final version = (state['version'] ?? _appVersion).toString();
    final admin = state['is_admin'] == true;
    final engineFound = state['engine_found'] == true;
    final engineRunning = state['engine_running'] == true;
    final taskRegistered = state['task_registered'] == true;
    final parts = <String>[
      'core.exe v$version',
      admin
          ? t('права администратора', 'administrator')
          : t('без прав администратора', 'not administrator'),
      engineRunning
          ? t('процесс движка запущен', 'engine process running')
          : (engineFound
                ? t('движок не запущен', 'engine stopped')
                : t('движок не найден', 'engine missing')),
      taskRegistered
          ? t('задача автозапуска есть', 'autostart task present')
          : t('нет задачи автозапуска', 'no autostart task'),
    ];
    final healthy = admin && engineFound;
    return (healthy ? _success : _warning, parts.join(' • '));
  }

  List<Map<String, dynamic>> _failedIntegrityItems() {
    final report = _integrityReport;
    if (report == null) {
      return <Map<String, dynamic>>[];
    }
    final raw = report['items'];
    if (raw is! List) {
      return <Map<String, dynamic>>[];
    }
    final failed = <Map<String, dynamic>>[];
    for (final item in raw) {
      if (item is Map && item['ok'] != true) {
        failed.add(Map<String, dynamic>.from(item));
      }
    }
    return failed;
  }

  Widget _statusLine(Color color, String text, {bool loading = false}) {
    return Padding(
      padding: EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.only(top: 3),
            child: Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
          ),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: loading ? _muted : _textSoft,
                fontSize: 10.5,
                height: 1.3,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _dnsProviderDropdown() {
    const providers = <String>[
      'cloudflare',
      'google',
      'quad9',
      'adguard',
      'custom',
    ];
    return Container(
      height: 42,
      padding: EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _line),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: _selectedProvider,
          isExpanded: true,
          dropdownColor: _card,
          iconEnabledColor: _muted,
          style: TextStyle(color: _white, fontSize: 12),
          items: providers
              .map(
                (id) => DropdownMenuItem<String>(
                  value: id,
                  child: Text(_providerLabel(id)),
                ),
              )
              .toList(),
          onChanged: _dnsBusy
              ? null
              : (value) => unawaited(_selectProvider(value)),
        ),
      ),
    );
  }

  Widget _customDnsFields() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        _AppTextField(
          controller: _primaryController,
          hint: t(
            'Основной DNS (например 1.1.1.1)',
            'Primary DNS (e.g. 1.1.1.1)',
          ),
          mono: true,
        ),
        const SizedBox(height: 8),
        _AppTextField(
          controller: _secondaryController,
          hint: t('Резервный DNS (необязательно)', 'Secondary DNS (optional)'),
          mono: true,
        ),
        const SizedBox(height: 8),
        _AppTextField(
          controller: _dohController,
          hint: t(
            'DoH URL (необязательно, https://...)',
            'DoH URL (optional, https://...)',
          ),
          mono: true,
        ),
        const SizedBox(height: 8),
        SpringButton(
          label: _dnsBusy
              ? t('Применение...', 'Applying...')
              : t('Применить DNS', 'Apply DNS'),
          height: 40,
          radius: 12,
          hoverRadius: 16,
          onTap: _dnsBusy ? () {} : () => unawaited(_applyCustomDns()),
          textStyle: TextStyle(
            color: _white,
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.3,
          ),
        ),
      ],
    );
  }

  Widget _integritySection() {
    final failed = _failedIntegrityItems();
    final report = _integrityReport;
    final issues = (report?['issues'] as num?)?.toInt();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: SpringButton(
                label: _integrityBusy
                    ? t('Проверка...', 'Checking...')
                    : t('Проверить целостность', 'Check integrity'),
                height: 40,
                radius: 12,
                hoverRadius: 16,
                background: Colors.transparent,
                hoverBackground: _hoverBg,
                borderColor: _lineHover,
                hoverBorderColor: _lineHover,
                onTap: _integrityBusy
                    ? () {}
                    : () => unawaited(_checkIntegrity()),
                textStyle: TextStyle(
                  color: _white,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
                hoverTextColor: _white,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: SpringButton(
                label: _repairBusy
                    ? t('Починка...', 'Repairing...')
                    : t('Починить', 'Repair'),
                height: 40,
                radius: 12,
                hoverRadius: 16,
                onTap: (_integrityBusy || _repairBusy)
                    ? () {}
                    : () => unawaited(_repair()),
                textStyle: TextStyle(
                  color: _white,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        if (failed.isNotEmpty) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: _card,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t('Проблемы ($issues):', 'Problems ($issues):'),
                  style: TextStyle(
                    color: _warning,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                SizedBox(height: 4),
                ...failed.map((item) {
                  final title = (item['title'] ?? item['id'] ?? '').toString();
                  final detail = (item['detail'] ?? '').toString();
                  final fixable = item['fixable'] == true;
                  return Padding(
                    padding: EdgeInsets.only(top: 2),
                    child: Text(
                      '• $title: $detail'
                      '${fixable ? '' : t(' (нужна переустановка)', ' (reinstall required)')}',
                      style: TextStyle(
                        color: _textSoft,
                        fontSize: 10.5,
                        height: 1.3,
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),
        ] else if (report != null) ...[
          SizedBox(height: 8),
          _statusLine(
            _success,
            t('Все компоненты на месте', 'All components are in place'),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    final note = _note;
    final (autostartColor, autostartText) = _autostartStatus();
    final (dnsColor, dnsText) = _dnsStatus();
    final (telegramColor, telegramText) = _telegramStatus();
    final (serviceColor, serviceText) = _serviceStatus();
    return Dialog(
      backgroundColor: _bg,
      surfaceTintColor: Colors.transparent,
      insetPadding: EdgeInsets.all(24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: _line),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420, maxHeight: 640),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: SingleChildScrollView(
            controller: _scrollController,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  t('НАСТРОЙКИ', 'SETTINGS'),
                  style: TextStyle(
                    color: _muted,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.6,
                  ),
                ),
                const SizedBox(height: 10),
                SpringButton(
                  label: t('Лицензия приложения', 'Application license'),
                  iconBuilder: (color) =>
                      AppSvgIcon('shield_check', size: 17, color: color),
                  iconGap: 8,
                  height: 48,
                  radius: 14,
                  hoverRadius: 18,
                  background: _white,
                  hoverBackground: _primaryHover,
                  borderColor: _white,
                  hoverBorderColor: _white,
                  onTap: () => unawaited(_showLicenseDialog(context)),
                  textStyle: TextStyle(
                    color: _bg,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 50,
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          t('Язык интерфейса', 'Interface language'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: _textBody,
                            fontSize: 12.5,
                            letterSpacing: 0.2,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      _LanguageSwitch(
                        language: appLanguage.value,
                        onChanged: (value) => unawaited(_setLanguage(value)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 46,
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          t('Оформление', 'Theme'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: _textBody,
                            fontSize: 12.5,
                            letterSpacing: 0.2,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      _ThemeSwitch(
                        theme: appTheme.value,
                        onChanged: (value) => unawaited(_setTheme(value)),
                      ),
                    ],
                  ),
                ),
                Container(height: 1, color: _line),
                _SettingsToggle(
                  label: t('Автозапуск с Windows', 'Launch with Windows'),
                  value: widget.autoStart,
                  onChanged: widget.onAutoStartChanged,
                ),
                _statusLine(autostartColor, autostartText),
                Container(height: 1, color: _line),
                _SettingsToggle(
                  label: t(
                    'Сразу запускать обход при открытии',
                    'Start bypass immediately on launch',
                  ),
                  value: widget.runOnOpen,
                  onChanged: widget.onRunOnOpenChanged,
                ),
                Container(height: 1, color: _line),
                _SettingsToggle(
                  label: t(
                    'Сворачивать в трей вместо закрытия',
                    'Minimize to tray instead of closing',
                  ),
                  value: widget.minimizeToTray,
                  onChanged: widget.onMinimizeToTrayChanged,
                ),
                Container(height: 1, color: _line),
                _SettingsToggle(
                  label: t('Защита DNS (DoH)', 'DNS protection (DoH)'),
                  value: widget.dnsProtection,
                  onChanged: widget.onDnsProtectionChanged,
                ),
                _statusLine(dnsColor, dnsText),
                _dnsProviderDropdown(),
                if (_selectedProvider == 'custom') _customDnsFields(),
                const SizedBox(height: 10),
                Container(height: 1, color: _line),
                _SettingsToggle(
                  label: t(
                    'Перезапуск при смене сети / выходе из сна',
                    'Restart on network change / wake from sleep',
                  ),
                  value: widget.autoRestartNetwork,
                  onChanged: widget.onAutoRestartNetworkChanged,
                ),
                const SizedBox(height: 10),
                _SettingsToggle(
                  label: t(
                    'Автоматически применять профиль с лучшим откликом',
                    'Automatically apply the best-response profile',
                  ),
                  value: widget.autoApplyAutotest,
                  onChanged: widget.onAutoApplyAutotestChanged ?? (_) {},
                ),
                const SizedBox(height: 10),
                Container(height: 1, color: _line),
                _SettingsToggle(
                  label: t(
                    'Исправление Telegram (hosts + MTProto)',
                    'Telegram fix (hosts + MTProto)',
                  ),
                  value: widget.telegramFix,
                  onChanged: widget.onTelegramFixChanged,
                ),
                _statusLine(telegramColor, telegramText),
                const SizedBox(height: 6),
                _statusLine(serviceColor, serviceText),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: SpringButton(
                        label: t('Экспорт настроек', 'Export settings'),
                        height: 40,
                        radius: 12,
                        hoverRadius: 16,
                        background: Colors.transparent,
                        hoverBackground: _hoverBg,
                        borderColor: _lineHover,
                        hoverBorderColor: _lineHover,
                        onTap: _backupBusy
                            ? () {}
                            : () => unawaited(_exportBackup()),
                        textStyle: TextStyle(
                          color: _white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                        hoverTextColor: _white,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SpringButton(
                        label: t('Импорт настроек', 'Import settings'),
                        height: 40,
                        radius: 12,
                        hoverRadius: 16,
                        background: Colors.transparent,
                        hoverBackground: _hoverBg,
                        borderColor: _lineHover,
                        hoverBorderColor: _lineHover,
                        onTap: _backupBusy
                            ? () {}
                            : () => unawaited(_importBackup()),
                        textStyle: TextStyle(
                          color: _white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                        hoverTextColor: _white,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                _integritySection(),
                const SizedBox(height: 14),
                SpringButton(
                  label: _listsBusy
                      ? t('Обновление...', 'Updating...')
                      : (_basesUpdated
                            ? t('Базы обновлены', 'Lists updated')
                            : t('Обновить базы', 'Update lists')),
                  iconBuilder: (color) => AppSvgIcon(
                    _basesUpdated ? 'shield_check' : 'refresh',
                    size: 16,
                    color: color,
                  ),
                  iconGap: 8,
                  height: 44,
                  radius: 14,
                  hoverRadius: 18,
                  onTap: _listsBusy
                      ? () {}
                      : () => unawaited(_runUpdateLists()),
                  textStyle: TextStyle(
                    color: _white,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.3,
                  ),
                ),
                const SizedBox(height: 8),
                SpringButton(
                  label: _optimizeBusy
                      ? t('Оптимизация...', 'Optimizing...')
                      : t('Оптимизировать ИИ и игры', 'Optimize AI and games'),
                  iconBuilder: (color) =>
                      AppSvgIcon('shield_check', size: 16, color: color),
                  iconGap: 8,
                  height: 44,
                  radius: 14,
                  hoverRadius: 18,
                  onTap: _optimizeBusy
                      ? () {}
                      : () => unawaited(_runOptimize()),
                  textStyle: TextStyle(
                    color: _white,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.3,
                  ),
                ),
                if (note != null && note.trim().isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: _card,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: _line),
                    ),
                    child: Text(
                      note,
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: _textSoft,
                        fontSize: 11,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
                SizedBox(height: 8),
                SpringButton(
                  label: t('Закрыть', 'Close'),
                  height: 44,
                  radius: 14,
                  hoverRadius: 18,
                  background: Colors.transparent,
                  hoverBackground: _hoverBg,
                  onTap: () => Navigator.of(context).pop(),
                  textStyle: TextStyle(
                    color: _muted,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.3,
                  ),
                  hoverTextColor: _white,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> _openExternalUrl(String url) async {
  final raw = url.trim();
  if (raw.isEmpty || RegExp(r'[\x00-\x1F\x7F]').hasMatch(raw)) {
    return;
  }
  final uri = Uri.tryParse(raw);
  // Открываем только обычные https-ссылки: исключает file:, javascript:,
  // UNC-пути и прочие схемы, которые может подсунуть внешний ответ.
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) {
    return;
  }
  try {
    final escaped = uri.toString().replaceAll("'", "''");
    await Process.run('powershell.exe', <String>[
      '-NoProfile',
      '-NonInteractive',
      '-WindowStyle',
      'Hidden',
      '-Command',
      "Start-Process -FilePath '$escaped'",
    ]).timeout(const Duration(seconds: 15));
  } catch (_) {
    // Ссылка не открылась — молча игнорируем.
  }
}

Future<void> _showLicenseDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    barrierColor: _barrierColor,
    barrierDismissible: true,
    builder: (_) => const _LicenseDialog(),
  );
}

class _LicenseDialog extends StatelessWidget {
  const _LicenseDialog();

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    return Dialog(
      backgroundColor: _bg,
      surfaceTintColor: Colors.transparent,
      insetPadding: EdgeInsets.all(24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: _line),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 460, maxHeight: 540),
        child: Padding(
          padding: EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                t('ЛИЦЕНЗИЯ ПРИЛОЖЕНИЯ', 'APPLICATION LICENSE'),
                style: TextStyle(
                  color: _muted,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.6,
                ),
              ),
              SizedBox(height: 10),
              Text(
                'MIT License',
                style: TextStyle(
                  color: _white,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              SizedBox(height: 4),
              Text(
                t(
                  'Copyright (c) 2026 hlepnik • бесплатное ПО с открытым кодом',
                  'Copyright (c) 2026 hlepnik • free and open-source software',
                ),
                style: TextStyle(color: _muted, fontSize: 11),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: _card,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: _line),
                  ),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      _mitLicenseText,
                      style: TextStyle(
                        color: _textSoft,
                        fontSize: 10.5,
                        height: 1.45,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: SpringButton(
                      label: t('Открыть на GitHub', 'Open on GitHub'),
                      height: 42,
                      radius: 12,
                      hoverRadius: 16,
                      background: Colors.transparent,
                      hoverBackground: _hoverBg,
                      borderColor: _lineHover,
                      hoverBorderColor: _lineHover,
                      onTap: () => unawaited(_openExternalUrl(_licenseUrl)),
                      textStyle: TextStyle(
                        color: _white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                      hoverTextColor: _white,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SpringButton(
                      label: t('Закрыть', 'Close'),
                      height: 42,
                      radius: 12,
                      hoverRadius: 16,
                      onTap: () => Navigator.of(context).pop(),
                      textStyle: TextStyle(
                        color: _white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LanguageSwitch extends StatelessWidget {
  const _LanguageSwitch({required this.language, required this.onChanged});

  final AppLanguage language;
  final ValueChanged<AppLanguage> onChanged;

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    return PopupMenuButton<AppLanguage>(
      tooltip: t('Язык интерфейса', 'Interface language'),
      color: _card,
      surfaceTintColor: Colors.transparent,
      elevation: 12,
      offset: const Offset(0, 34),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: _line),
      ),
      padding: EdgeInsets.zero,
      onSelected: onChanged,
      itemBuilder: (context) => [
        for (final option in AppLanguage.values)
          PopupMenuItem<AppLanguage>(
            value: option,
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(2.5),
                  child: SvgPicture.asset(
                    option.flagAsset,
                    width: 20,
                    height: 13.5,
                  ),
                ),
                const SizedBox(width: 9),
                Text(
                  option.nativeName,
                  style: TextStyle(
                    color: option == language ? _white : _textBody,
                    fontSize: 12,
                    fontWeight: option == language
                        ? FontWeight.w700
                        : FontWeight.w500,
                  ),
                ),
                if (option == language) ...[
                  const SizedBox(width: 12),
                  Icon(Icons.check_rounded, size: 15, color: _white),
                ],
              ],
            ),
          ),
      ],
      child: Container(
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: _card,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: _line),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(2.5),
              child: SvgPicture.asset(
                language.flagAsset,
                width: 20,
                height: 13.5,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              language.code.toUpperCase(),
              style: TextStyle(
                color: _white,
                fontSize: 10,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.4,
              ),
            ),
            const SizedBox(width: 3),
            Icon(Icons.keyboard_arrow_down_rounded, size: 15, color: _muted),
          ],
        ),
      ),
    );
  }
}

class _ThemeSwitch extends StatelessWidget {
  const _ThemeSwitch({required this.theme, required this.onChanged});

  final AppTheme theme;
  final ValueChanged<AppTheme> onChanged;

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    return Container(
      height: 28,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _LanguageOption(
            label: t('Тёмная', 'Dark'),
            width: 58,
            selected: theme == AppTheme.dark,
            onTap: () => onChanged(AppTheme.dark),
          ),
          const SizedBox(width: 2),
          _LanguageOption(
            label: t('Светлая', 'Light'),
            width: 58,
            selected: theme == AppTheme.light,
            onTap: () => onChanged(AppTheme.light),
          ),
        ],
      ),
    );
  }
}

class _LanguageOption extends StatelessWidget {
  const _LanguageOption({
    required this.label,
    required this.selected,
    required this.onTap,
    this.width = 34,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final double width;

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          width: width,
          height: 20,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? _white : Colors.transparent,
            borderRadius: BorderRadius.circular(7),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? _bg : _muted,
              fontSize: 9.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.5,
            ),
          ),
        ),
      ),
    );
  }
}

class _FirstRunDialog extends StatefulWidget {
  const _FirstRunDialog({required this.askLanguage});

  final bool askLanguage;

  @override
  State<_FirstRunDialog> createState() => _FirstRunDialogState();
}

class _FirstRunDialogState extends State<_FirstRunDialog> {
  static const int _unlockSeconds = 5;

  AppLanguage _selected = appLanguage.value;
  Timer? _timer;
  int _secondsLeft = _unlockSeconds;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_secondsLeft <= 1) {
        timer.cancel();
        setState(() => _secondsLeft = 0);
      } else {
        setState(() => _secondsLeft -= 1);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _l(String ru, String en) => translateFor(_selected, ru, en);

  Future<void> _accept() async {
    if (_saving || _secondsLeft > 0) {
      return;
    }
    setState(() => _saving = true);
    await completeFirstRun(_selected);
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    final locked = _secondsLeft > 0;
    return Directionality(
      textDirection: _selected.isRtl
          ? TextDirection.rtl
          : TextDirection.ltr,
      child: Dialog(
      backgroundColor: _bg,
      surfaceTintColor: Colors.transparent,
      insetPadding: EdgeInsets.all(24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: _line),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.warning_amber_rounded, color: _warning, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _l('Предупреждение безопасности', 'Security notice'),
                      style: TextStyle(
                        color: _white,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                _l(
                  'obhodfot — абсолютно бесплатное приложение. Автор: hlepnik.',
                  'obhodfot is completely free. Author: hlepnik.',
                ),
                style: TextStyle(color: _textSoft, fontSize: 11.5, height: 1.4),
              ),
              const SizedBox(height: 8),
              Text(
                _l(
                  'Приложение находится на стадии разработки, поэтому некоторые сервисы могут не работать.',
                  'The app is in development, so some services may not work.',
                ),
                style: TextStyle(color: _muted, fontSize: 11.5, height: 1.4),
              ),
              const SizedBox(height: 8),
              Text(
                _l(
                  'Я не даю никаких гарантий и не несу ответственности за использование приложения — пользуйтесь на свой страх и риск.',
                  'I provide no warranties and accept no liability for the use of the app — use it at your own risk.',
                ),
                style: TextStyle(color: _muted, fontSize: 11.5, height: 1.4),
              ),
              if (widget.askLanguage) ...[
                const SizedBox(height: 14),
                Text(
                  _l('Язык интерфейса', 'Interface language'),
                  style: TextStyle(
                    color: _muted,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final option in AppLanguage.values)
                      SizedBox(
                        width: 154,
                        child: SpringButton(
                          label: option.nativeName,
                          iconBuilder: (_) => ClipRRect(
                            borderRadius: BorderRadius.circular(2.5),
                            child: SvgPicture.asset(
                              option.flagAsset,
                              width: 19,
                              height: 13,
                            ),
                          ),
                          iconGap: 7,
                          height: 34,
                          radius: 11,
                          hoverRadius: 13,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          background: _selected == option ? _white : _card,
                          hoverBackground: _selected == option
                              ? _primaryHover
                              : _hoverBg,
                          borderColor: _selected == option ? _white : _line,
                          hoverBorderColor: _selected == option
                              ? _white
                              : _lineHover,
                          onTap: () => setState(() => _selected = option),
                          textStyle: TextStyle(
                            color: _selected == option ? _bg : _white,
                            fontSize: 11,
                            fontWeight: _selected == option
                                ? FontWeight.w800
                                : FontWeight.w600,
                            letterSpacing: 0.1,
                          ),
                          hoverTextColor: _selected == option ? _bg : _white,
                        ),
                      ),
                  ],
                ),
              ],
              SizedBox(height: 16),
              SpringButton(
                label: locked
                    ? _l('Окей ($_secondsLeft)', 'OK ($_secondsLeft)')
                    : _l('Окей', 'OK'),
                height: 44,
                radius: 14,
                hoverRadius: 18,
                background: _white,
                hoverBackground: _primaryHover,
                borderColor: _white,
                hoverBorderColor: _white,
                onTap: (locked || _saving) ? null : () => unawaited(_accept()),
                textStyle: TextStyle(
                  color: _bg,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.5,
                ),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }
}

class _ConfirmDialog extends StatelessWidget {
  const _ConfirmDialog({
    required this.title,
    required this.message,
    required this.confirmLabel,
  });

  final String title;
  final String message;
  final String confirmLabel;

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    return Dialog(
      backgroundColor: _bg,
      surfaceTintColor: Colors.transparent,
      insetPadding: EdgeInsets.all(24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: _line),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: _white,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                message,
                style: TextStyle(color: _muted, fontSize: 11.5, height: 1.4),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: SpringButton(
                      label: t('Отмена', 'Cancel'),
                      height: 44,
                      radius: 14,
                      hoverRadius: 18,
                      background: Colors.transparent,
                      hoverBackground: _hoverBg,
                      borderColor: _lineHover,
                      hoverBorderColor: _lineHover,
                      onTap: () => Navigator.of(context).pop(false),
                      textStyle: TextStyle(
                        color: _muted,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                      hoverTextColor: _white,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SpringButton(
                      label: confirmLabel,
                      height: 44,
                      radius: 14,
                      hoverRadius: 18,
                      background: _white,
                      hoverBackground: _primaryHover,
                      borderColor: _white,
                      hoverBorderColor: _white,
                      onTap: () => Navigator.of(context).pop(true),
                      textStyle: TextStyle(
                        color: _bg,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SettingsToggle extends StatelessWidget {
  const _SettingsToggle({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    return SizedBox(
      height: 50,
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: _textBody,
                fontSize: 12.5,
                letterSpacing: 0.2,
              ),
            ),
          ),
          const SizedBox(width: 12),
          _SpringSwitch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

class _SpringSwitch extends StatelessWidget {
  const _SpringSwitch({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onChanged(!value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          width: 48,
          height: 28,
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: value ? _white : _card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: value ? _white : _lineHover),
          ),
          child: AnimatedAlign(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            alignment: value
                ? AlignmentDirectional.centerEnd
                : AlignmentDirectional.centerStart,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                color: value ? _bg : _muted,
                shape: BoxShape.circle,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Окно создания
// ---------------------------------------------------------------------------
class ServiceBrandIcon extends StatelessWidget {
  const ServiceBrandIcon(
    this.slug,
    this.fallbackLetter, {
    super.key,
    this.size = 16,
  });

  final String slug;
  final String fallbackLetter;
  final double size;

  /// Локальные иконки: работают без интернета и без VPN.
  static const Set<String> _bundled = <String>{
    'anthropic',
    'battledotnet',
    'deepseek',
    'discord',
    'ea',
    'figma',
    'fortnite',
    'gnubash',
    'googlegemini',
    'instagram',
    'patreon',
    'roblox',
    'rockstargames',
    'rust',
    'soundcloud',
    'spotify',
    'supercell',
    'telegram',
    'ubisoft',
    'vrchat',
    'x',
    'youtube',
  };

  Widget _fallback() {
    final trimmed = fallbackLetter.trim();
    final letter = trimmed.isEmpty
        ? '?'
        : trimmed.substring(0, 1).toUpperCase();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: _line,
        shape: BoxShape.circle,
        border: Border.all(color: _lineHover, width: 0.5),
      ),
      child: Text(
        letter,
        style: TextStyle(
          color: _white,
          fontSize: size * 0.55,
          fontWeight: FontWeight.w800,
          height: 1,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    if (!_bundled.contains(slug)) {
      return _fallback();
    }
    return SizedBox(
      width: size,
      height: size,
      child: SvgPicture.asset(
        'assets/brands/$slug.svg',
        width: size,
        height: size,
        fit: BoxFit.contain,
        colorFilter: ColorFilter.mode(_white, BlendMode.srcIn),
        placeholderBuilder: (context) => _fallback(),
        errorBuilder: (context, error, stackTrace) => _fallback(),
      ),
    );
  }
}

class ServiceStatusBadge extends StatelessWidget {
  const ServiceStatusBadge(this.status, {super.key});

  final String status;

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    final (Color color, Color background, String symbol) = switch (status) {
      'working' => (_success, _successBg, '✓'),
      'partial' => (_warning, _warningBg, '?'),
      _ => (_danger, _dangerBg, '×'),
    };

    return Container(
      width: 16,
      height: 16,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: background,
        shape: BoxShape.circle,
        border: Border.all(color: color, width: 1),
      ),
      child: Text(
        symbol,
        style: TextStyle(
          color: color,
          fontSize: 10,
          fontWeight: FontWeight.w900,
          height: 1,
        ),
      ),
    );
  }
}

class _AvailabilityChip extends StatelessWidget {
  const _AvailabilityChip({
    required this.label,
    required this.status,
    this.latencyMs,
  });

  final String label;
  final String status;
  final int? latencyMs;

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    final text = latencyMs == null
        ? label
        : '$label $latencyMs ${t('мс', 'ms')}';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ServiceStatusBadge(status),
          const SizedBox(width: 6),
          Text(
            text,
            style: TextStyle(
              color: _textSoft,
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _ServiceEntry {
  const _ServiceEntry({
    required this.name,
    required this.slug,
    required this.status,
    required this.group,
    required this.domains,
    this.checks = const <String>[],
    this.ports = '',
  });

  final String name;
  final String slug;
  final String status;
  final int group; // 0 — Популярное, 1 — Игры, 2 — Соцсети и ИИ
  final List<String> domains;

  /// Конкретные адреса для проверки. Если пусто — используются [domains].
  final List<String> checks;
  final String ports;

  /// Отображаемое имя с учётом выбранного языка интерфейса.
  String get displayName {
    switch (slug) {
      case 'roblox':
        return t(name, 'Roblox (Voice)');
      case 'fortnite':
        return t(name, 'Fortnite (EOS and EAC)');
      case 'rust':
        return t(name, 'Rust (Servers and EAC)');
      default:
        return name;
    }
  }

  /// Проверяем все ключевые узлы сервиса, а не только главную страницу:
  /// так сразу видно, что, например, сайт открывается, а CDN или API — нет.
  List<String> get probes {
    final source = checks.isNotEmpty
        ? checks
        : domains.map((domain) => 'https://$domain').toList(growable: false);
    return List<String>.unmodifiable(source);
  }
}

const List<_ServiceEntry> _serviceCatalog = <_ServiceEntry>[
  _ServiceEntry(
    name: 'YouTube',
    slug: 'youtube',
    status: 'working',
    group: 0,
    domains: <String>[
      'youtube.com',
      'googlevideo.com',
      'ytimg.com',
      'youtu.be',
    ],
    checks: <String>[
      'https://www.youtube.com/generate_204',
      'https://www.youtube.com/',
    ],
  ),
  _ServiceEntry(
    name: 'Discord',
    slug: 'discord',
    status: 'working',
    group: 0,
    domains: <String>[
      'discord.com',
      'discord.gg',
      'discordapp.com',
      'discord.media',
    ],
    checks: <String>[
      'https://discord.com/',
      'https://discord.com/api/v9/gateway',
    ],
    ports: 'UDP 50000-65535',
  ),
  _ServiceEntry(
    name: 'Telegram',
    slug: 'telegram',
    status: 'partial',
    group: 0,
    domains: <String>[
      'telegram.org',
      'www.telegram.org',
      'web.telegram.org',
      'api.telegram.org',
      'desktop.telegram.org',
      'macos.telegram.org',
      'my.telegram.org',
      'core.telegram.org',
      'oauth.telegram.org',
      'td.telegram.org',
      't.me',
      'www.t.me',
      'telegram.me',
      'www.telegram.me',
      'telegram.dog',
      'www.telegram.dog',
      'telegram.space',
      'www.telegram.space',
      'telesco.pe',
      'www.telesco.pe',
      'cdn.telesco.pe',
      'cdn1.telesco.pe',
      'cdn2.telesco.pe',
      'cdn3.telesco.pe',
      'cdn4.telesco.pe',
      'cdn5.telesco.pe',
      'cdn6.telesco.pe',
      'tg.dev',
      'www.tg.dev',
      'oauth.tg.dev',
      'venus.web.telegram.org',
      'venus-1.web.telegram.org',
      'vesta.web.telegram.org',
      'vesta-1.web.telegram.org',
      'kws2.web.telegram.org',
      'kws2-1.web.telegram.org',
      'kws4.web.telegram.org',
      'kws4-1.web.telegram.org',
      'zws2.web.telegram.org',
      'zws2-1.web.telegram.org',
      'zws4.web.telegram.org',
      'zws4-1.web.telegram.org',
      'tdesktop.com',
    ],
    checks: <String>['https://telegram.org/', 'https://web.telegram.org/k/'],
  ),
  _ServiceEntry(
    name: 'SoundCloud',
    slug: 'soundcloud',
    status: 'working',
    group: 0,
    domains: <String>['soundcloud.com', 'sndcdn.com'],
  ),
  _ServiceEntry(
    name: 'Spotify',
    slug: 'spotify',
    status: 'partial',
    group: 0,
    domains: <String>['spotify.com', 'scdn.co', 'spotifycdn.com'],
    checks: <String>['https://open.spotify.com/', 'https://i.scdn.co/'],
  ),
  _ServiceEntry(
    name: 'Roblox (Войс)',
    slug: 'roblox',
    status: 'working',
    group: 0,
    domains: <String>['roblox.com', 'rbxcdn.com', 'rbxinfra.net'],
    checks: <String>[
      'https://www.roblox.com/',
      'https://thumbnails.roblox.com/',
    ],
    ports: 'UDP 49152-65535',
  ),
  _ServiceEntry(
    name: 'Fortnite (EOS и EAC)',
    slug: 'fortnite',
    status: 'working',
    group: 1,
    domains: <String>[
      'fortnite.com',
      'epicgames.com',
      'epicgames.dev',
      'easyanticheat.net',
      'eac-cdn.com',
    ],
    checks: <String>['https://www.fortnite.com/', 'https://www.epicgames.com/'],
  ),
  _ServiceEntry(
    name: 'Rust (Серверы и EAC)',
    slug: 'rust',
    status: 'working',
    group: 1,
    domains: <String>[
      'facepunch.com',
      'rust.facepunch.com',
      'easyanticheat.net',
      'eac-cdn.com',
      'epicgames.dev',
    ],
  ),
  _ServiceEntry(
    name: 'Brawl Stars / Supercell',
    slug: 'supercell',
    status: 'working',
    group: 1,
    domains: <String>[
      'supercell.com',
      'brawlstarsgame.com',
      'clashroyaleapp.com',
      'clashofclans.com',
    ],
  ),
  _ServiceEntry(
    name: 'Dead by Daylight',
    slug: 'deadbydaylight',
    status: 'working',
    group: 1,
    domains: <String>['deadbydaylight.com', 'bhvrdbd.com', 'easyanticheat.net'],
  ),
  _ServiceEntry(
    name: 'EA App / Apex',
    slug: 'ea',
    status: 'working',
    group: 1,
    domains: <String>['ea.com', 'origin.com', 'respawn.com'],
  ),
  _ServiceEntry(
    name: 'Ubisoft Connect',
    slug: 'ubisoft',
    status: 'working',
    group: 1,
    domains: <String>['ubisoft.com', 'ubi.com'],
  ),
  _ServiceEntry(
    name: 'Battle.net',
    slug: 'battledotnet',
    status: 'partial',
    group: 1,
    domains: <String>['battle.net', 'blizzard.com', 'blz-contentstack.com'],
  ),
  _ServiceEntry(
    name: 'GTA Online',
    slug: 'rockstargames',
    status: 'partial',
    group: 1,
    domains: <String>['rockstargames.com', 'rsg.sc'],
  ),
  _ServiceEntry(
    name: 'Minecraft',
    slug: 'minecraft',
    status: 'working',
    group: 1,
    domains: <String>[
      'minecraft.net',
      'mojang.com',
      'modrinth.com',
      'curseforge.com',
    ],
    checks: <String>[
      'https://www.minecraft.net/',
      'https://api.minecraftservices.com/',
    ],
  ),
  _ServiceEntry(
    name: 'VRChat',
    slug: 'vrchat',
    status: 'working',
    group: 1,
    domains: <String>['vrchat.com', 'vrchat.cloud'],
  ),
  _ServiceEntry(
    name: 'Instagram / Threads',
    slug: 'instagram',
    status: 'working',
    group: 2,
    domains: <String>['instagram.com', 'cdninstagram.com', 'threads.net'],
  ),
  _ServiceEntry(
    name: 'X (Twitter)',
    slug: 'x',
    status: 'working',
    group: 2,
    domains: <String>['x.com', 'twitter.com', 'twimg.com', 't.co'],
  ),
  _ServiceEntry(
    name: 'Patreon',
    slug: 'patreon',
    status: 'working',
    group: 2,
    domains: <String>['patreon.com', 'patreonusercontent.com'],
  ),
  _ServiceEntry(
    name: 'DeepSeek',
    slug: 'deepseek',
    status: 'working',
    group: 2,
    domains: <String>['deepseek.com', 'chat.deepseek.com', 'api.deepseek.com'],
    checks: <String>['https://chat.deepseek.com/', 'https://api.deepseek.com/'],
  ),
  _ServiceEntry(
    name: 'OpenCode',
    slug: 'gnubash',
    status: 'working',
    group: 2,
    domains: <String>['opencode.ai', 'api.opencode.ai'],
    checks: <String>['https://opencode.ai/'],
  ),
  _ServiceEntry(
    name: 'Figma / Canva / Notion',
    slug: 'figma',
    status: 'partial',
    group: 2,
    domains: <String>['figma.com', 'canva.com', 'notion.so', 'miro.com'],
    checks: <String>[
      'https://www.figma.com/',
      'https://www.canva.com/',
      'https://www.notion.so/',
    ],
  ),
  _ServiceEntry(
    name: 'ChatGPT',
    slug: 'openai',
    status: 'partial',
    group: 2,
    domains: <String>[
      'chatgpt.com',
      'openai.com',
      'oaistatic.com',
      'oaiusercontent.com',
      'auth.openai.com',
    ],
    checks: <String>['https://chatgpt.com/', 'https://api.openai.com/'],
  ),
  _ServiceEntry(
    name: 'Gemini',
    slug: 'googlegemini',
    status: 'partial',
    group: 2,
    domains: <String>[
      'gemini.google.com',
      'aistudio.google.com',
      'generativelanguage.googleapis.com',
    ],
    checks: <String>[
      'https://gemini.google.com/',
      'https://aistudio.google.com/',
    ],
  ),
  _ServiceEntry(
    name: 'Claude',
    slug: 'anthropic',
    status: 'partial',
    group: 2,
    domains: <String>['claude.ai', 'anthropic.com', 'claudeusercontent.com'],
    checks: <String>['https://claude.ai/', 'https://api.anthropic.com/'],
  ),
  _ServiceEntry(
    name: 'Perplexity',
    slug: 'perplexity',
    status: 'partial',
    group: 2,
    domains: <String>['perplexity.ai', 'www.perplexity.ai'],
    checks: <String>['https://www.perplexity.ai/'],
  ),
  _ServiceEntry(
    name: 'Grok / xAI',
    slug: 'grok',
    status: 'partial',
    group: 2,
    domains: <String>['grok.com', 'x.ai', 'api.x.ai'],
    checks: <String>['https://grok.com/', 'https://x.ai/'],
  ),
];

// ---------------------------------------------------------------------------
// Реальная проверка сервисов (без core.exe и без системного прокси)
// ---------------------------------------------------------------------------

class _ServiceProbe {
  const _ServiceProbe({
    required this.url,
    required this.status,
    required this.latencyMs,
    this.code,
    this.error,
  });

  final String url;
  final String status; // working | partial | broken
  final int latencyMs;
  final int? code;
  final String? error;

  String get host {
    final parsed = Uri.tryParse(url);
    return parsed?.host.isNotEmpty == true ? parsed!.host : url;
  }
}

class _ServiceCheckResult {
  const _ServiceCheckResult({
    required this.probes,
    required this.status,
    this.latencyMs,
  });

  final List<_ServiceProbe> probes;
  final String status;

  /// Медиана (для двух узлов — минимальная) задержка успешных проверок.
  final int? latencyMs;
}

class _ProbeJob {
  const _ProbeJob(this.slug, this.uri);

  final String slug;
  final Uri uri;
}

class _ServiceChecker {
  static const Duration _timeout = Duration(seconds: 3);
  static const String _userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/126.0 Safari/537.36';

  /// Проверяет все узлы всех сервисов параллельно (до 12 соединений).
  ///
  /// Важно: используется прямое соединение, без системного прокси. Иначе
  /// VPN/прокси-клиент может отвечать за заблокированный сервис, и проверка
  /// ошибочно показывала «работает».
  static Future<Map<String, _ServiceCheckResult>> checkAll(
    List<_ServiceEntry> entries, {
    void Function(int done, int total)? onProgress,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = _timeout
      ..idleTimeout = const Duration(seconds: 2)
      ..maxConnectionsPerHost = 4
      ..findProxy = ((_) => 'DIRECT');

    final jobs = <_ProbeJob>[
      for (final entry in entries)
        for (final url in entry.probes) _ProbeJob(entry.slug, Uri.parse(url)),
    ];
    final raw = <String, List<_ServiceProbe>>{
      for (final entry in entries) entry.slug: <_ServiceProbe>[],
    };
    final total = jobs.length;
    var done = 0;
    var cursor = 0;
    var lastProgress = 0;

    void reportProgress() {
      if (done == total || done - lastProgress >= 4) {
        lastProgress = done;
        onProgress?.call(done, total);
      }
    }

    Future<void> worker() async {
      while (cursor < jobs.length) {
        final job = jobs[cursor++];
        final probe = await _probe(client, job.uri);
        raw[job.slug]!.add(probe);
        done++;
        reportProgress();
      }
    }

    try {
      await Future.wait(<Future<void>>[for (var i = 0; i < 12; i++) worker()]);
    } finally {
      client.close(force: true);
    }

    return <String, _ServiceCheckResult>{
      for (final entry in entries)
        entry.slug: _aggregate(raw[entry.slug] ?? const <_ServiceProbe>[]),
    };
  }

  static Future<_ServiceProbe> _probe(HttpClient client, Uri uri) async {
    final watch = Stopwatch()..start();
    try {
      final request = await client.getUrl(uri).timeout(_timeout);
      request.followRedirects = true;
      request.maxRedirects = 4;
      request.headers.set(HttpHeaders.userAgentHeader, _userAgent);
      request.headers.set(
        HttpHeaders.acceptHeader,
        'text/html,application/xhtml+xml,application/json;q=0.9,*/*;q=0.8',
      );
      request.headers.set(
        HttpHeaders.acceptLanguageHeader,
        'ru-RU,ru;q=0.9,en-US;q=0.8,en;q=0.7',
      );
      request.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');

      final response = await request.close().timeout(_timeout);
      final code = response.statusCode;
      try {
        final socket = await response.detachSocket().timeout(
          const Duration(seconds: 1),
        );
        socket.destroy();
      } catch (_) {
        // Тело ответа не нужно — достаточно заголовков.
      }
      watch.stop();
      return _ServiceProbe(
        url: uri.toString(),
        status: _classify(code),
        latencyMs: watch.elapsedMilliseconds,
        code: code,
      );
    } catch (error) {
      watch.stop();
      return _ServiceProbe(
        url: uri.toString(),
        status: 'broken',
        latencyMs: watch.elapsedMilliseconds,
        error: _shortError(error),
      );
    }
  }

  static String _classify(int code) {
    if (code >= 200 && code < 400) {
      return 'working';
    }
    if (code >= 400 && code < 600) {
      // Сервер ответил (403, 429, 503) — узел доступен, но с ограничениями.
      return 'partial';
    }
    return 'broken';
  }

  static _ServiceCheckResult _aggregate(List<_ServiceProbe> probes) {
    final sorted = <_ServiceProbe>[...probes]
      ..sort((a, b) => a.url.compareTo(b.url));
    if (sorted.isEmpty) {
      return const _ServiceCheckResult(
        probes: <_ServiceProbe>[],
        status: 'broken',
      );
    }
    final workingProbes = sorted
        .where((probe) => probe.status == 'working')
        .toList(growable: false);
    final answered = sorted
        .where(
          (probe) => probe.status == 'working' || probe.status == 'partial',
        )
        .length;
    final String status;
    if (workingProbes.length == sorted.length) {
      status = 'working';
    } else if (answered > 0) {
      status = 'partial';
    } else {
      status = 'broken';
    }
    int? latencyMs;
    if (workingProbes.isNotEmpty) {
      final latencies = workingProbes.map((probe) => probe.latencyMs).toList()
        ..sort();
      // Нижняя медиана: для одного узла — он сам, для двух — минимум.
      latencyMs = latencies[(latencies.length - 1) ~/ 2];
    }
    return _ServiceCheckResult(
      probes: sorted,
      status: status,
      latencyMs: latencyMs,
    );
  }

  static String _shortError(Object error) {
    if (error is TimeoutException) {
      return t('таймаут', 'timeout');
    }
    if (error is SocketException) {
      final detailed = error.osError?.message ?? error.message;
      return _trim(detailed);
    }
    return _trim(error.toString());
  }

  static String _trim(String value) {
    var text = value.trim();
    text = text.replaceFirst(RegExp(r'^[A-Za-z]+Exception:\s*'), '');
    if (text.length > 90) {
      text = '${text.substring(0, 90)}…';
    }
    return text;
  }
}

class _CreateRequest {
  const _CreateRequest({
    required this.name,
    required this.exe,
    required this.services,
    required this.customDomains,
    required this.customPorts,
    required this.pin,
    required this.startNow,
  });

  final String name;
  final String exe;
  final List<String> services;
  final String customDomains;
  final String customPorts;
  final bool pin;
  final bool startNow;
}

class _CreateDialog extends StatefulWidget {
  const _CreateDialog({required this.onCreate});

  final Future<String?> Function(_CreateRequest request) onCreate;

  @override
  State<_CreateDialog> createState() => _CreateDialogState();
}

class _CreateDialogState extends State<_CreateDialog> {
  static const String _portsGames = '27015, 7777';
  static const String _portsWeb = '80, 443';
  static const String _portsAll = '27015, 7777, 80, 443';

  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _pathController = TextEditingController();
  final TextEditingController _portsController = TextEditingController();
  final SpringScrollController _scrollController = SpringScrollController();

  int _mode = 0;
  bool _aiGamesPreset = false;
  bool _overviewOpen = false;
  int _tab = 0;
  bool _pin = false;
  bool _saving = false;
  String? _error;
  final Set<String> _selected = <String>{};

  @override
  void initState() {
    super.initState();
    _nameController.addListener(_refresh);
    _portsController.text = _portsGames;
  }

  @override
  void dispose() {
    _nameController.removeListener(_refresh);
    _nameController.dispose();
    _pathController.dispose();
    _portsController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) {
      setState(() {});
    }
  }

  bool get _canSave =>
      _nameController.text.trim().isNotEmpty || _selected.isNotEmpty;

  List<_ServiceEntry> get _selectedServices => _serviceCatalog
      .where((entry) => _selected.contains(entry.slug))
      .toList(growable: false);

  List<_ServiceEntry> get _visibleServices =>
      _serviceCatalog.where((entry) => entry.group == _tab).toList();

  Future<void> _openOverview() async {
    if (_overviewOpen) {
      return;
    }
    _overviewOpen = true;
    try {
      final selected = await _showSpringDialogOn<_AppChoice>(
        context,
        (dialogContext) => const _OverviewDialog(),
      );
      if (!mounted || selected == null) {
        return;
      }
      setState(() {
        _pathController.text = selected.exe;
        _pathController.selection = TextSelection.collapsed(
          offset: selected.exe.length,
        );
        if (_nameController.text.trim().isEmpty) {
          _nameController.text = selected.title;
          _nameController.selection = TextSelection.collapsed(
            offset: selected.title.length,
          );
        }
      });
    } finally {
      _overviewOpen = false;
    }
  }

  void _selectMode(int mode) {
    if (_mode == mode) {
      return;
    }
    setState(() {
      _mode = mode;
      _portsController.text = switch (mode) {
        1 => _portsWeb,
        2 => _portsAll,
        _ => _portsGames,
      };
      _portsController.selection = TextSelection.collapsed(
        offset: _portsController.text.length,
      );
    });
  }

  void _toggleAiGamesPreset() {
    setState(() {
      _aiGamesPreset = !_aiGamesPreset;
      if (_aiGamesPreset) {
        if (_nameController.text.trim().isEmpty) {
          _nameController.text = 'ai_games_ru';
          _nameController.selection = TextSelection.collapsed(
            offset: _nameController.text.length,
          );
        }
        _mode = 2;
        _portsController.text = '$_portsAll, 9000-9100, 5222';
        _portsController.selection = TextSelection.collapsed(
          offset: _portsController.text.length,
        );
      }
    });
  }

  void _toggleService(_ServiceEntry entry) {
    if (_saving) {
      return;
    }
    setState(() {
      if (!_selected.remove(entry.slug)) {
        _selected.add(entry.slug);
      }
      if (_nameController.text.trim().isEmpty && _selected.isNotEmpty) {
        final first = _serviceCatalog.firstWhere(
          (item) => _selected.contains(item.slug),
        );
        _nameController.text = first.name;
        _nameController.selection = TextSelection.collapsed(
          offset: first.name.length,
        );
      }
      _error = null;
    });
  }

  Future<void> _save(bool startNow) async {
    if (_saving || !_canSave) {
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    final services = _selectedServices;
    final domains = <String>{for (final service in services) ...service.domains}
        .join(', ');
    final fallbackName = services.isNotEmpty ? services.first.name : 'custom';
    final name = _nameController.text.trim().isEmpty
        ? fallbackName
        : _nameController.text.trim();

    setState(() {
      _saving = true;
      _error = null;
    });
    final error = await widget.onCreate(
      _CreateRequest(
        name: name,
        exe: _pathController.text.trim(),
        services: services.map((entry) => entry.slug).toList(growable: false),
        customDomains: domains,
        customPorts: _portsController.text.trim(),
        pin: _pin,
        startNow: startNow,
      ),
    );
    if (!mounted) {
      return;
    }
    if (error == null) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _saving = false;
      _error = error;
    });
  }

  Widget _serviceCard(_ServiceEntry entry) {
    final selected = _selected.contains(entry.slug);
    return _ServiceSelectCard(
      entry: entry,
      selected: selected,
      onTap: () => _toggleService(entry),
    );
  }

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    final services = _visibleServices;
    return Dialog(
      backgroundColor: _bg,
      surfaceTintColor: Colors.transparent,
      insetPadding: EdgeInsets.all(24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: _line),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 470),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      t('СОЗДАТЬ ПРОФИЛЬ', 'CREATE PROFILE'),
                      style: TextStyle(
                        color: _muted,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.6,
                      ),
                    ),
                  ),
                  if (_selected.isNotEmpty)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: Text(
                        t(
                          '${_selected.length} выбрано',
                          '${_selected.length} selected',
                        ),
                        style: TextStyle(
                          color: _mutedDim,
                          fontSize: 10,
                          letterSpacing: 0.2,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Flexible(
                child: SingleChildScrollView(
                  controller: _scrollController,
                  padding: const EdgeInsetsDirectional.only(end: 6, bottom: 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _DialogLabel(t('Быстрый пресет', 'Quick preset')),
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: SpringButton(
                          label: _aiGamesPreset
                              ? t('✓ ИИ + Игры (РФ)', '✓ AI + Games (RU)')
                              : t('ИИ + Игры (РФ)', 'AI + Games (RU)'),
                          iconBuilder: (color) => AppSvgIcon(
                            'shield_check',
                            size: 15,
                            color: color,
                          ),
                          iconGap: 6,
                          height: 40,
                          radius: 20,
                          hoverRadius: 22,
                          background: _aiGamesPreset ? _white : _card,
                          hoverBackground: _aiGamesPreset
                              ? _primaryHover
                              : _hoverBg,
                          borderColor: _aiGamesPreset ? _white : _line,
                          hoverBorderColor: _aiGamesPreset
                              ? _white
                              : _lineHover,
                          onTap: _saving ? null : _toggleAiGamesPreset,
                          textStyle: TextStyle(
                            color: _aiGamesPreset ? _bg : _white,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      _DialogLabel(t('Название', 'Name')),
                      _AppTextField(
                        controller: _nameController,
                        hint: t(
                          'например, Rust + Discord',
                          'e.g. Rust + Discord',
                        ),
                      ),
                      const SizedBox(height: 10),
                      _DialogLabel(
                        t('Приложение (.exe)', 'Application (.exe)'),
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: _AppTextField(
                              controller: _pathController,
                              hint: 'game.exe',
                              mono: true,
                            ),
                          ),
                          const SizedBox(width: 8),
                          SpringButton(
                            label: t('Обзор', 'Browse'),
                            iconBuilder: (color) =>
                                AppSvgIcon('folder', size: 16, color: color),
                            iconGap: 6,
                            width: 92,
                            height: 46,
                            radius: 12,
                            hoverRadius: 16,
                            onTap: _saving
                                ? null
                                : () => unawaited(_openOverview()),
                            textStyle: TextStyle(
                              color: _white,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.3,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Text(
                            t('Режим:', 'Mode:'),
                            style: TextStyle(
                              color: _muted,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.4,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _ModeSelector(
                              mode: _mode,
                              onChanged: _selectMode,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      _DialogLabel(t('Порты / Домены', 'Ports / Domains')),
                      _AppTextField(
                        controller: _portsController,
                        hint: _portsWeb,
                        mono: true,
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              t('СЕРВИСЫ И ИГРЫ', 'SERVICES AND GAMES'),
                              style: TextStyle(
                                color: _muted,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.4,
                              ),
                            ),
                          ),
                          Text(
                            '${_serviceCatalog.length}',
                            style: TextStyle(
                              color: _mutedDim,
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: _OverviewFilterButton(
                              label: t('Популярное', 'Popular'),
                              selected: _tab == 0,
                              onTap: () {
                                if (_tab != 0) {
                                  setState(() => _tab = 0);
                                }
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _OverviewFilterButton(
                              label: t('Игры', 'Games'),
                              selected: _tab == 1,
                              onTap: () {
                                if (_tab != 1) {
                                  setState(() => _tab = 1);
                                }
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            flex: 2,
                            child: _OverviewFilterButton(
                              label: t('Соцсети и ИИ', 'Social & AI'),
                              selected: _tab == 2,
                              onTap: () {
                                if (_tab != 2) {
                                  setState(() => _tab = 2);
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final cardWidth = (constraints.maxWidth - 8) / 2;
                          return Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final entry in services)
                                SizedBox(
                                  width: cardWidth,
                                  child: _serviceCard(entry),
                                ),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      t('Закрепить вверху списка', 'Pin to top of list'),
                      style: TextStyle(
                        color: _textBody,
                        fontSize: 12,
                        letterSpacing: 0.2,
                      ),
                    ),
                  ),
                  _SpringSwitch(
                    value: _pin,
                    onChanged: _saving
                        ? (_) {}
                        : (value) => setState(() => _pin = value),
                  ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: _dangerSoft,
                    fontSize: 11,
                    height: 1.3,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: SpringButton(
                      label: t('Сохранить', 'Save'),
                      height: 46,
                      radius: 14,
                      hoverRadius: 18,
                      background: _card,
                      hoverBackground: _hoverBg,
                      borderColor: _line,
                      hoverBorderColor: _lineHover,
                      onTap: _canSave && !_saving
                          ? () => unawaited(_save(false))
                          : null,
                      textStyle: TextStyle(
                        color: _white,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: SpringButton(
                      label: _saving
                          ? t('Создание...', 'Creating...')
                          : t('Создать и запустить', 'Create and start'),
                      height: 46,
                      radius: 14,
                      hoverRadius: 18,
                      background: _white,
                      hoverBackground: _primaryHover,
                      borderColor: _white,
                      hoverBorderColor: _white,
                      onTap: _canSave && !_saving
                          ? () => unawaited(_save(true))
                          : null,
                      textStyle: TextStyle(
                        color: _bg,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SpringButton(
                label: t('Закрыть', 'Close'),
                height: 44,
                radius: 14,
                hoverRadius: 18,
                background: Colors.transparent,
                hoverBackground: _hoverBg,
                onTap: _saving ? null : () => Navigator.of(context).pop(),
                textStyle: TextStyle(
                  color: _muted,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.3,
                ),
                hoverTextColor: _white,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ServiceSelectCard extends StatelessWidget {
  const _ServiceSelectCard({
    required this.entry,
    required this.selected,
    required this.onTap,
  });

  final _ServiceEntry entry;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    return SpringButton(
      onTap: onTap,
      height: 52,
      radius: 12,
      hoverRadius: 14,
      background: _card,
      hoverBackground: _hoverBg,
      borderColor: selected ? _white : _line,
      hoverBorderColor: selected ? _white : _lineHover,
      borderWidth: selected ? 1.5 : 1,
      hoverScale: 1.01,
      tapScale: 0.98,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        children: [
          ServiceBrandIcon(entry.slug, entry.displayName),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: _white,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  entry.domains.take(2).join(', '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: _muted,
                    fontSize: 9,
                    fontFamily: _monoFamily,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          ServiceStatusBadge(entry.status),
        ],
      ),
    );
  }
}

class _AppChoice {
  const _AppChoice(this.exe, this.title, {this.isGame = false});

  final String exe;
  final String title;
  final bool isGame;
}

const List<_AppChoice> _popularApps = <_AppChoice>[
  _AppChoice('RustClient.exe', 'Rust', isGame: true),
  _AppChoice('Discord.exe', 'Discord'),
  _AppChoice('RobloxPlayerBeta.exe', 'Roblox', isGame: true),
  _AppChoice(
    'DeadByDaylight-Win64-Shipping.exe',
    'Dead by Daylight',
    isGame: true,
  ),
  _AppChoice('r5apex.exe', 'Apex Legends', isGame: true),
  _AppChoice('EADesktop.exe', 'EA app'),
  _AppChoice('upc.exe', 'Ubisoft Connect'),
  _AppChoice('Battle.net.exe', 'Battle.net'),
  _AppChoice('GTA5.exe', 'GTA V', isGame: true),
  _AppChoice('javaw.exe', 'Minecraft (Java)', isGame: true),
  _AppChoice('VRChat.exe', 'VRChat', isGame: true),
  _AppChoice('Telegram.exe', 'Telegram'),
  _AppChoice('Spotify.exe', 'Spotify'),
  _AppChoice('chrome.exe', 'Google Chrome'),
];

String _titleFromExe(String exe) {
  final stem = exe.toLowerCase().endsWith('.exe')
      ? exe.substring(0, exe.length - 4)
      : exe;
  final cleaned = stem.replaceAll(RegExp(r'[_-]+'), ' ').trim();
  return cleaned.isEmpty ? exe : cleaned;
}

Future<Map<String, String>> _queryRunningProcesses() async {
  try {
    final result = await Process.run(
      'tasklist',
      const <String>['/FO', 'CSV', '/NH'],
      stdoutEncoding: systemEncoding,
      stderrEncoding: systemEncoding,
    ).timeout(const Duration(seconds: 4));
    if (result.exitCode != 0) {
      return <String, String>{};
    }
    final processes = <String, String>{};
    for (final line in result.stdout.toString().split(RegExp(r'\r?\n'))) {
      final match = RegExp(
        r'^"([^"]+\.exe)"',
        caseSensitive: false,
      ).firstMatch(line.trim());
      if (match == null) {
        continue;
      }
      final name = match.group(1);
      if (name == null || name.isEmpty) {
        continue;
      }
      processes[name.toLowerCase()] = name;
    }
    return processes;
  } catch (_) {
    return <String, String>{};
  }
}

class _OverviewDialog extends StatefulWidget {
  const _OverviewDialog();

  @override
  State<_OverviewDialog> createState() => _OverviewDialogState();
}

class _OverviewDialogState extends State<_OverviewDialog> {
  final TextEditingController _searchController = TextEditingController();
  final SpringScrollController _scrollController = SpringScrollController();
  Map<String, String> _running = <String, String>{};
  bool _loadingRunning = true;
  bool _gamesOnly = false;

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_refresh);
    unawaited(_loadRunning());
  }

  @override
  void dispose() {
    _searchController.removeListener(_refresh);
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _loadRunning() async {
    final running = await _queryRunningProcesses();
    if (!mounted) {
      return;
    }
    setState(() {
      _running = running;
      _loadingRunning = false;
    });
  }

  String get _query => _searchController.text.trim().toLowerCase();

  List<_AppChoice> get _visiblePopular {
    final query = _query;
    return _popularApps
        .where((app) {
          if (_gamesOnly && !app.isGame) {
            return false;
          }
          if (query.isEmpty) {
            return true;
          }
          return app.title.toLowerCase().contains(query) ||
              app.exe.toLowerCase().contains(query);
        })
        .toList(growable: false);
  }

  List<_AppChoice> get _visibleRunning {
    if (_gamesOnly) {
      return <_AppChoice>[];
    }
    final query = _query;
    final popular = _popularApps.map((app) => app.exe.toLowerCase()).toSet();
    final result = <_AppChoice>[];
    for (final entry in _running.entries) {
      if (popular.contains(entry.key)) {
        continue;
      }
      final title = _titleFromExe(entry.value);
      if (query.isNotEmpty &&
          !title.toLowerCase().contains(query) &&
          !entry.value.toLowerCase().contains(query)) {
        continue;
      }
      result.add(_AppChoice(entry.value, title));
    }
    result.sort(
      (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
    );
    return result;
  }

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    final popular = _visiblePopular;
    final running = _visibleRunning;
    final total = popular.length + running.length;

    return Dialog(
      backgroundColor: _bg,
      surfaceTintColor: Colors.transparent,
      insetPadding: EdgeInsets.all(24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: _line),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 430, maxHeight: 430),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      t('ВЫБОР ПРОГРАММЫ', 'CHOOSE APPLICATION'),
                      style: TextStyle(
                        color: _muted,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.6,
                      ),
                    ),
                  ),
                  if (_loadingRunning)
                    SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.5,
                        color: _muted,
                      ),
                    )
                  else
                    Text(
                      t(
                        '${_running.length} процессов',
                        '${_running.length} processes',
                      ),
                      style: TextStyle(
                        color: _mutedDim,
                        fontSize: 10,
                        letterSpacing: 0.2,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              _AppTextField(
                controller: _searchController,
                hint: t(
                  'Поиск по названию или .exe...',
                  'Search by name or .exe...',
                ),
                autofocus: true,
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _OverviewFilterButton(
                      label: t('Все', 'All'),
                      selected: !_gamesOnly,
                      onTap: () {
                        if (_gamesOnly) {
                          setState(() => _gamesOnly = false);
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: _OverviewFilterButton(
                      label: t('Популярные игры', 'Popular games'),
                      selected: _gamesOnly,
                      onTap: () {
                        if (!_gamesOnly) {
                          setState(() => _gamesOnly = true);
                        }
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Container(height: 1, color: _line),
              const SizedBox(height: 8),
              Flexible(
                child: total == 0
                    ? Padding(
                        padding: EdgeInsets.symmetric(vertical: 28),
                        child: Text(
                          t('Ничего не найдено', 'Nothing found'),
                          textAlign: TextAlign.center,
                          style: TextStyle(color: _muted, fontSize: 12),
                        ),
                      )
                    : ListView(
                        controller: _scrollController,
                        shrinkWrap: true,
                        padding: const EdgeInsetsDirectional.only(end: 4),
                        children: [
                          if (popular.isNotEmpty) ...[
                            _OverviewSectionLabel(t('ПОПУЛЯРНЫЕ', 'POPULAR')),
                            const SizedBox(height: 6),
                            for (final app in popular)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: _OverviewRow(
                                  title: app.title,
                                  exe: app.exe,
                                  running: _running.containsKey(
                                    app.exe.toLowerCase(),
                                  ),
                                  onTap: () => Navigator.of(context).pop(app),
                                ),
                              ),
                          ],
                          if (running.isNotEmpty) ...[
                            if (popular.isNotEmpty) const SizedBox(height: 6),
                            _OverviewSectionLabel(t('ЗАПУЩЕННЫЕ', 'RUNNING')),
                            const SizedBox(height: 6),
                            for (final app in running)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: _OverviewRow(
                                  title: app.title,
                                  exe: app.exe,
                                  running: true,
                                  onTap: () => Navigator.of(context).pop(app),
                                ),
                              ),
                          ],
                        ],
                      ),
              ),
              const SizedBox(height: 10),
              SpringButton(
                label: t('Закрыть', 'Close'),
                height: 42,
                radius: 14,
                hoverRadius: 18,
                background: Colors.transparent,
                hoverBackground: _hoverBg,
                onTap: () => Navigator.of(context).pop(),
                textStyle: TextStyle(
                  color: _muted,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.3,
                ),
                hoverTextColor: _white,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OverviewFilterButton extends StatelessWidget {
  const _OverviewFilterButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    return SpringButton(
      label: label,
      height: 38,
      radius: 12,
      hoverRadius: 14,
      background: selected ? _white : _card,
      hoverBackground: selected ? _primaryHover : _hoverBg,
      borderColor: selected ? _white : _line,
      hoverBorderColor: selected ? _white : _lineHover,
      hoverScale: 1.02,
      tapScale: 0.97,
      onTap: onTap,
      textStyle: TextStyle(
        color: selected ? _bg : _white,
        fontSize: 11.5,
        fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
        letterSpacing: 0.2,
      ),
      hoverTextColor: selected ? _bg : _white,
    );
  }
}

class _OverviewSectionLabel extends StatelessWidget {
  const _OverviewSectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    return Text(
      text,
      style: TextStyle(
        color: _mutedDim,
        fontSize: 9,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.2,
      ),
    );
  }
}

class _OverviewRow extends StatelessWidget {
  const _OverviewRow({
    required this.title,
    required this.exe,
    required this.onTap,
    this.running = false,
  });

  final String title;
  final String exe;
  final VoidCallback onTap;
  final bool running;

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    return SpringButton(
      onTap: onTap,
      height: 46,
      radius: 12,
      hoverRadius: 14,
      background: _card,
      hoverBackground: _hoverBg,
      borderColor: _line,
      hoverBorderColor: _lineHover,
      hoverScale: 1.01,
      tapScale: 0.98,
      padding: EdgeInsets.symmetric(horizontal: 12),
      alignment: AlignmentDirectional.centerStart,
      child: Row(
        children: [
          AppSvgIcon('app', size: 16, color: _muted),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: _white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  exe,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: _muted,
                    fontSize: 10.5,
                    fontFamily: _monoFamily,
                  ),
                ),
              ],
            ),
          ),
          if (running) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: _bg,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: _line),
              ),
              child: Text(
                t('В ПРОЦЕССАХ', 'RUNNING'),
                style: TextStyle(
                  color: _muted,
                  fontSize: 8,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ModeSelector extends StatelessWidget {
  const _ModeSelector({required this.mode, required this.onChanged});

  final int mode;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    return SizedBox(
      height: 42,
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: _card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _line),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            AnimatedAlign(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              alignment: switch (mode) {
                0 => AlignmentDirectional.centerStart,
                1 => AlignmentDirectional.center,
                _ => AlignmentDirectional.centerEnd,
              },
              child: FractionallySizedBox(
                widthFactor: 1 / 3,
                heightFactor: 1,
                child: Container(
                  decoration: BoxDecoration(
                    color: _white,
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: _ModeButton(
                    icon: 'gamepad',
                    label: t('Игры', 'Games'),
                    selected: mode == 0,
                    onTap: () => onChanged(0),
                  ),
                ),
                Expanded(
                  child: _ModeButton(
                    icon: 'globe',
                    label: t('Сайты', 'Websites'),
                    selected: mode == 1,
                    onTap: () => onChanged(1),
                  ),
                ),
                Expanded(
                  child: _ModeButton(
                    icon: 'shield',
                    label: t('Всё сразу', 'Everything'),
                    selected: mode == 2,
                    onTap: () => onChanged(2),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ModeButton extends StatelessWidget {
  const _ModeButton({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    final color = selected ? _bg : _muted;
    return SpringButton(
      onTap: onTap,
      height: 34,
      radius: 10,
      hoverRadius: 10,
      background: Colors.transparent,
      hoverBackground: Colors.transparent,
      borderColor: Colors.transparent,
      hoverBorderColor: Colors.transparent,
      hoverScale: 1.03,
      tapScale: 0.95,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            child: AppSvgIcon(
              icon,
              key: ValueKey(color),
              size: 14,
              color: color,
            ),
          ),
          const SizedBox(width: 5),
          AnimatedDefaultTextStyle(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            style: TextStyle(
              color: color,
              fontFamily: _fontFamily,
              fontSize: 11.5,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              letterSpacing: 0.2,
            ),
            child: Text(label, maxLines: 1, textAlign: TextAlign.center),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Виджеты
// ---------------------------------------------------------------------------
class AppSvgIcon extends StatelessWidget {
  const AppSvgIcon(this.name, {super.key, this.size = 16, this.color});

  static const Map<String, String> _inline = {
    'stop':
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">'
        '<rect x="5.5" y="5.5" width="13" height="13" rx="3.5" fill="#FFFFFF"/>'
        '</svg>',
    'refresh':
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" '
        'stroke="#FFFFFF" stroke-width="2.2" stroke-linecap="round" '
        'stroke-linejoin="round">'
        '<polyline points="23 4 23 10 17 10"/>'
        '<polyline points="1 20 1 14 7 14"/>'
        '<path d="M3.51 9a9 9 0 0 1 14.85-3.36L23 10M1 14l4.64 4.36A9 9 0 0 0 20.49 15"/>'
        '</svg>',
    'github': _githubMark,
  };

  final String name;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    final colorFilter = ColorFilter.mode(color ?? _white, BlendMode.srcIn);
    final raw = _inline[name];
    if (raw != null) {
      return SvgPicture.string(
        raw,
        width: size,
        height: size,
        fit: BoxFit.contain,
        colorFilter: colorFilter,
      );
    }
    return SvgPicture.asset(
      'assets/icons/$name.svg',
      width: size,
      height: size,
      fit: BoxFit.contain,
      colorFilter: colorFilter,
    );
  }
}

// ---------------------------------------------------------------------------
// Скруглённая рамка окна
// ---------------------------------------------------------------------------
const double _windowRadius = 24;

class _WindowFrame extends StatelessWidget {
  const _WindowFrame({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(_windowRadius),
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: _bg, child: child),
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(_windowRadius),
                border: Border.all(color: _frameBorder),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Кастомный заголовок окна
// ---------------------------------------------------------------------------
class _TitleBar extends StatefulWidget {
  const _TitleBar({
    required this.active,
    required this.onLogs,
    required this.onSettings,
    required this.onClose,
  });

  final bool active;
  final VoidCallback onLogs;
  final VoidCallback onSettings;
  final VoidCallback onClose;

  @override
  State<_TitleBar> createState() => _TitleBarState();
}

class _TitleBarState extends State<_TitleBar> {
  bool _hover = false;

  void _setHover(bool value) {
    if (_hover == value) {
      return;
    }
    setState(() => _hover = value);
  }

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    return MouseRegion(
      onEnter: (_) => _setHover(true),
      onExit: (_) => _setHover(false),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 54,
            child: Stack(
              children: [
                const Positioned.fill(
                  child: DragToMoveArea(child: SizedBox.expand()),
                ),
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(18, 7, 12, 7),
                  child: Row(
                    children: [
                      IgnorePointer(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AppSvgIcon(
                              widget.active ? 'shield_check' : 'shield',
                              size: 18,
                              color: widget.active ? _white : _iconMuted,
                            ),
                            const SizedBox(width: 10),
                            Text(
                              'obhodfot',
                              style: TextStyle(
                                color: _brandText,
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 0.8,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Spacer(),
                      _WindowButtonGroup(
                        highlighted: _hover,
                        children: [
                          _WindowButton(
                            icon: 'logs',
                            tooltip: t(
                              'Журнал и диагностика',
                              'Logs & diagnostics',
                            ),
                            onTap: widget.onLogs,
                          ),
                          const SizedBox(width: 2),
                          _WindowButton(
                            icon: 'settings',
                            tooltip: t('Настройки', 'Settings'),
                            onTap: widget.onSettings,
                          ),
                          const SizedBox(width: 2),
                          _WindowButton(
                            icon: 'minus',
                            tooltip: t('Свернуть', 'Minimize'),
                            onTap: () => windowManager.minimize(),
                          ),
                          const SizedBox(width: 2),
                          _WindowButton(
                            icon: 'close',
                            tooltip: t('Закрыть', 'Close'),
                            isClose: true,
                            onTap: widget.onClose,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          _BarLine(highlighted: _hover),
        ],
      ),
    );
  }
}

class _WindowButtonGroup extends StatelessWidget {
  const _WindowButtonGroup({required this.highlighted, required this.children});

  final bool highlighted;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      padding: EdgeInsets.symmetric(
        horizontal: highlighted ? 6 : 5,
        vertical: highlighted ? 5 : 4,
      ),
      decoration: BoxDecoration(
        color: highlighted ? _hoverBgStrong : _card,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: children),
    );
  }
}

class _BarLine extends StatelessWidget {
  const _BarLine({required this.highlighted});

  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      height: highlighted ? 2 : 1,
      margin: const EdgeInsets.symmetric(horizontal: 28),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(2),
        gradient: LinearGradient(
          colors: [
            _barLineEdge,
            (highlighted ? _barLineBright : _barLineDim),
            _barLineEdge,
          ],
          stops: const [0.0, 0.5, 1.0],
        ),
      ),
    );
  }
}

class _WindowButton extends StatefulWidget {
  const _WindowButton({
    required this.icon,
    required this.onTap,
    this.tooltip,
    this.isClose = false,
  });

  final String icon;
  final VoidCallback onTap;
  final String? tooltip;
  final bool isClose;

  @override
  State<_WindowButton> createState() => _WindowButtonState();
}

class _WindowButtonState extends State<_WindowButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    final hoverColor = widget.isClose ? _dangerBgSolid : _hoverBgStrong;

    final button = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _hover ? 1.08 : 1.0,
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            curve: Curves.easeOutCubic,
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _hover ? hoverColor : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 150),
              curve: Curves.easeOutCubic,
              opacity: _hover ? 1 : 0.85,
              child: AppSvgIcon(widget.icon, size: 18, color: _white),
            ),
          ),
        ),
      ),
    );

    if (widget.tooltip == null) {
      return button;
    }
    return Tooltip(
      message: widget.tooltip!,
      waitDuration: const Duration(milliseconds: 450),
      child: button,
    );
  }
}

class _AppLogo extends StatelessWidget {
  const _AppLogo({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    return SvgPicture.asset(
      'icon_openapp.svg',
      width: size,
      height: size,
      fit: BoxFit.contain,
      colorFilter: ColorFilter.mode(_white, BlendMode.srcIn),
    );
  }
}

// ---------------------------------------------------------------------------
// Стартовая диагностика
// ---------------------------------------------------------------------------
class _DiagnosticsScreen extends StatelessWidget {
  const _DiagnosticsScreen({
    required this.progress,
    required this.status,
    required this.failed,
    required this.onRetry,
    required this.onOffline,
  });

  final double progress;
  final String status;
  final bool failed;
  final VoidCallback onRetry;
  final VoidCallback onOffline;

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    final clamped = progress.clamp(0.0, 1.0).toDouble();
    return ColoredBox(
      color: _bg,
      child: Align(
        alignment: const Alignment(0, -0.22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const _AppLogo(size: 54),
            const SizedBox(height: 30),
            SizedBox(
              width: 180,
              height: 3,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: ColoredBox(
                  color: _track,
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 320),
                      curve: Curves.easeOutCubic,
                      width: 180 * clamped,
                      height: 3,
                      decoration: BoxDecoration(
                        color: _white,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: Text(
                status,
                key: ValueKey(status),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: _statusGrey,
                  fontSize: 12,
                  letterSpacing: 0.4,
                ),
              ),
            ),
            if (failed) ...[
              const SizedBox(height: 22),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SpringButton(
                    label: t('Повторить', 'Retry'),
                    width: 120,
                    height: 38,
                    radius: 12,
                    hoverRadius: 14,
                    background: _white,
                    hoverBackground: _primaryHover,
                    borderColor: _white,
                    hoverBorderColor: _white,
                    onTap: onRetry,
                    textStyle: TextStyle(
                      color: _bg,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.7,
                    ),
                  ),
                  SizedBox(width: 10),
                  SpringButton(
                    label: t('Войти офлайн', 'Continue offline'),
                    width: 132,
                    height: 38,
                    radius: 12,
                    hoverRadius: 14,
                    background: Colors.transparent,
                    hoverBackground: _card,
                    borderColor: _line,
                    hoverBorderColor: _lineHover,
                    onTap: onOffline,
                    textStyle: TextStyle(
                      color: _muted,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.3,
                    ),
                    hoverTextColor: _white,
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Нижняя панель
// ---------------------------------------------------------------------------
class _SystemBadge extends StatelessWidget {
  const _SystemBadge({required this.label, required this.version});

  final String label;
  final String version;

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    return Tooltip(
      message: version,
      waitDuration: Duration(milliseconds: 450),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppSvgIcon('shield_check', size: 12, color: _lineHover),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              color: _mutedDim,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.4,
            ),
          ),
        ],
      ),
    );
  }
}

class _PingIndicator extends StatelessWidget {
  const _PingIndicator({
    required this.ping,
    required this.busy,
    required this.online,
    required this.onTap,
  });

  final int? ping;
  final bool busy;
  final bool online;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    final label = busy
        ? t('Задержка: ...', 'Latency: ...')
        : ping != null
        ? t('Задержка: $ping мс', 'Latency: $ping ms')
        : online
        ? t('Задержка: —', 'Latency: —')
        : t('Задержка: нет сети', 'Latency: offline');
    return SpringButton(
      label: label,
      iconBuilder: (color) => AppSvgIcon('globe', size: 12, color: color),
      iconGap: 6,
      width: 168,
      height: 30,
      radius: 10,
      hoverRadius: 10,
      background: Colors.transparent,
      hoverBackground: _card,
      borderColor: Colors.transparent,
      hoverBorderColor: Colors.transparent,
      hoverScale: 1.03,
      tapScale: 0.96,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      onTap: onTap,
      textStyle: TextStyle(
        color: online ? _muted : _mutedDim,
        fontSize: 11.5,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.4,
      ),
      hoverTextColor: _white,
    );
  }
}

class _InfoButton extends StatefulWidget {
  const _InfoButton({required this.onTap});

  final VoidCallback onTap;

  @override
  State<_InfoButton> createState() => _InfoButtonState();
}

class _InfoButtonState extends State<_InfoButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    final color = _hover ? _white : _ghost;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: SpringButton(
        onTap: widget.onTap,
        height: 32,
        radius: 10,
        hoverRadius: 12,
        background: Colors.transparent,
        hoverBackground: _card,
        borderColor: Colors.transparent,
        hoverBorderColor: Colors.transparent,
        hoverScale: 1.04,
        tapScale: 0.95,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: AnimatedDefaultTextStyle(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          style: TextStyle(
            color: color,
            fontFamily: _fontFamily,
            fontSize: 12,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.2,
          ),
          child: const Text('INFO', maxLines: 1),
        ),
      ),
    );
  }
}

class _UpdateInfo {
  const _UpdateInfo({
    required this.current,
    this.latest,
    this.url,
    this.notes = '',
    this.error,
    this.setupUrl,
    this.setupName,
    this.setupSize,
    this.setupSha256,
    this.archiveUrl,
    this.archiveName,
    this.archiveSize,
    this.archiveSha256,
  });

  final String current;
  final String? latest;
  final String? url;
  final String notes;
  final String? error;

  /// Прямая ссылка на установщик из релиза (если он там есть).
  final String? setupUrl;
  final String? setupName;
  final int? setupSize;
  final String? setupSha256;

  /// ZIP-архив приложения для обновления без установщика.
  final String? archiveUrl;
  final String? archiveName;
  final int? archiveSize;
  final String? archiveSha256;

  bool get hasArchiveSha256 =>
      archiveSha256 != null && archiveSha256!.isNotEmpty;
  bool get hasSetupSha256 => setupSha256 != null && setupSha256!.isNotEmpty;

  bool get available =>
      latest != null && _UpdateChecker.compare(latest!, current) > 0;
  bool get canDirectUpdate =>
      available && archiveUrl != null && hasArchiveSha256;
  bool get canAutoDownload =>
      available &&
      ((archiveUrl != null && hasArchiveSha256) ||
          (setupUrl != null && hasSetupSha256));
}

class _UpdateChecker {
  static const Duration _timeout = Duration(seconds: 8);
  static const String _releasesUrl = 'https://github.com/$_appRepo/releases';

  // Зеркала GitHub используются ТОЛЬКО как альтернативный канал загрузки
  // файла, уже описанного в доверенном ответе api.github.com, и только при
  // наличии SHA-256 из этого ответа. Метаданные релиза через сторонние
  // прокси не запрашиваются.
  static const List<String> _gitHubMirrors = [
    'https://gh-proxy.com/',
    'https://ghfast.top/',
    'https://ghproxy.net/',
  ];

  static List<String> _mirrorCandidates(String url) {
    final result = <String>[url];
    final uri = Uri.tryParse(url);
    if (uri == null) {
      return result;
    }
    final host = uri.host.toLowerCase();
    if (host == 'github.com' ||
        host == 'raw.githubusercontent.com' ||
        host == 'codeload.github.com') {
      for (final mirror in _gitHubMirrors) {
        result.add('$mirror$url');
      }
    }
    return result;
  }

  static Future<_UpdateInfo> check() async {
    // Метаданные релиза берём только напрямую с api.github.com: ответ
    // стороннего зеркала не может считаться доверенным источником.
    final endpoints = <String>[
      'https://api.github.com/repos/$_appRepo/releases/latest',
    ];
    String? lastError;
    for (final endpoint in endpoints) {
      final client = HttpClient()
        ..connectionTimeout = _timeout
        ..findProxy = ((_) => 'DIRECT');
      try {
        final request = await client
            .getUrl(Uri.parse(endpoint))
            .timeout(_timeout);
        request.headers.set(
          HttpHeaders.userAgentHeader,
          'obhodfot/$_appVersion',
        );
        request.headers.set(
          HttpHeaders.acceptHeader,
          'application/vnd.github+json',
        );
        final response = await request.close().timeout(_timeout);
        final body = await response
            .transform(utf8.decoder)
            .join()
            .timeout(_timeout);
        if (response.statusCode == 404) {
          return const _UpdateInfo(current: _appVersion, url: _releasesUrl);
        }
        if (response.statusCode != 200) {
          lastError = t(
            'GitHub ответил HTTP ${response.statusCode}',
            'GitHub responded with HTTP ${response.statusCode}',
          );
          continue;
        }
        final decoded = jsonDecode(body);
        if (decoded is! Map) {
          lastError = t('некорректный ответ GitHub', 'invalid GitHub response');
          continue;
        }
        return _infoFromData(decoded);
      } catch (error) {
        lastError = error is TimeoutException
            ? t('таймаут соединения с GitHub', 'GitHub connection timed out')
            : t('нет связи с GitHub', 'no connection to GitHub');
      } finally {
        client.close(force: true);
      }
    }
    // Анонимный api.github.com ограничен 60 запросами в час на IP и часто
    // отвечает 403. Тогда берём те же метаданные с официальной страницы
    // релиза github.com (тег из редиректа /releases/latest + SHA-256 из
    // expanded_assets) — без сторонних прокси.
    final htmlInfo = await _checkFromReleasePage();
    if (htmlInfo != null) {
      return htmlInfo;
    }
    return _UpdateInfo(
      current: _appVersion,
      url: _releasesUrl,
      error: lastError ?? t('нет связи с GitHub', 'no connection to GitHub'),
    );
  }

  static _UpdateInfo _infoFromData(Map<dynamic, dynamic> decoded) {
    final tag = decoded['tag_name'];
    final htmlUrl = decoded['html_url'];
    final notes = decoded['body'];
    final latest = tag is String
        ? tag.trim().replaceFirst(RegExp(r'^[vV]'), '')
        : null;

    // Ищем ZIP-архив приложения (обновление без установщика) и
    // установщик .exe как резервный вариант.
    String? archiveUrl;
    String? archiveName;
    int? archiveSize;
    String? archiveSha256;
    String? setupUrl;
    String? setupName;
    int? setupSize;
    String? setupSha256;
    final rawAssets = decoded['assets'];
    if (rawAssets is List) {
      final zips = <Map<dynamic, dynamic>>[];
      final exes = <Map<dynamic, dynamic>>[];
      for (final asset in rawAssets) {
        if (asset is! Map) {
          continue;
        }
        final name = (asset['name'] ?? '').toString().toLowerCase();
        if (name.endsWith('.zip')) {
          zips.add(asset);
        } else if (name.endsWith('.exe')) {
          exes.add(asset);
        }
      }
      int zipScore(Map<dynamic, dynamic> asset) {
        final name = (asset['name'] ?? '').toString().toLowerCase();
        var score = 0;
        if (name.contains('windows')) score += 20;
        if (name.contains('x64') || name.contains('win64')) score += 10;
        if (name.contains('obhodfot')) score += 5;
        if (name.contains('setup') || name.contains('portable')) score -= 5;
        return score;
      }

      zips.sort((a, b) => zipScore(b).compareTo(zipScore(a)));
      for (final asset in zips) {
        final link = (asset['browser_download_url'] ?? '').toString().trim();
        final name = (asset['name'] ?? '').toString().trim();
        final size = (asset['size'] as num?)?.toInt();
        if (!_validAssetUrl(link) || name.isEmpty) {
          continue;
        }
        if (size != null && (size < 1024 * 1024 || size > 300 * 1024 * 1024)) {
          continue;
        }
        // Без SHA-256 из доверенного ответа GitHub ассет не принимаем.
        final sha = _parseSha256(asset['digest']);
        if (sha == null) {
          continue;
        }
        archiveUrl = link;
        archiveName = name;
        archiveSize = size;
        archiveSha256 = sha;
        break;
      }

      exes.sort((a, b) {
        final an = (a['name'] ?? '').toString().toLowerCase();
        final bn = (b['name'] ?? '').toString().toLowerCase();
        final aSetup = an.contains('setup') ? 0 : 1;
        final bSetup = bn.contains('setup') ? 0 : 1;
        return aSetup.compareTo(bSetup);
      });
      for (final asset in exes) {
        final link = (asset['browser_download_url'] ?? '').toString().trim();
        if (!_validAssetUrl(link)) {
          continue;
        }
        final sha = _parseSha256(asset['digest']);
        if (sha == null) {
          continue;
        }
        setupUrl = link;
        setupName = (asset['name'] ?? '').toString().trim();
        setupSize = (asset['size'] as num?)?.toInt();
        setupSha256 = sha;
        break;
      }
    }

    final pageUrl = (htmlUrl is String && _validReleasePage(htmlUrl.trim()))
        ? htmlUrl.trim()
        : _releasesUrl;
    return _UpdateInfo(
      current: _appVersion,
      latest: latest,
      url: pageUrl,
      notes: notes is String ? notes.trim() : '',
      setupUrl: setupUrl,
      setupName: setupName,
      setupSize: setupSize,
      setupSha256: setupSha256,
      archiveUrl: archiveUrl,
      archiveName: archiveName,
      archiveSize: archiveSize,
      archiveSha256: archiveSha256,
    );
  }

  static String? _tagFromRedirects(List<RedirectInfo> redirects) {
    final parts = _appRepo.split('/');
    for (final redirect in redirects.reversed) {
      final uri = Uri.tryParse(redirect.location.toString().trim());
      if (uri == null || uri.host.toLowerCase() != 'github.com') continue;
      final segments = uri.pathSegments
          .where((segment) => segment.isNotEmpty)
          .toList();
      if (segments.length < 5) continue;
      if (segments[0] != parts[0] || segments[1] != parts[1]) continue;
      if (segments[2] != 'releases' || segments[3] != 'tag') continue;
      final tag = segments[4];
      if (RegExp(r'^[A-Za-z0-9][A-Za-z0-9._+-]{0,63}$').hasMatch(tag)) {
        return tag;
      }
    }
    return null;
  }

  static List<Map<String, dynamic>> _parseExpandedAssetsHtml(
    String html,
    String tag,
  ) {
    if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9._+-]{0,63}$').hasMatch(tag)) {
      return const [];
    }
    final assets = <Map<String, dynamic>>[];
    final itemPattern = RegExp(
      r'<li\b[^>]*class="[^"]*\bBox-row\b[^"]*"[^>]*>([\s\S]*?)</li>',
      caseSensitive: false,
    );
    final hrefPattern = RegExp(
      r'href="(/[^"]+/releases/download/[^"]+)"',
      caseSensitive: false,
    );
    final digestPattern = RegExp(
      r'sha256:([0-9a-fA-F]{64})',
      caseSensitive: false,
    );
    final seen = <String>{};
    for (final item in itemPattern.allMatches(html)) {
      final block = item.group(1) ?? '';
      final hrefMatch = hrefPattern.firstMatch(block);
      if (hrefMatch == null) continue;
      final href = hrefMatch.group(1)!.replaceAll('&amp;', '&');
      final uri = Uri.tryParse('https://github.com$href');
      if (uri == null || !_validAssetUrl(uri.toString())) continue;
      final segments = uri.pathSegments
          .where((segment) => segment.isNotEmpty)
          .toList();
      if (segments.length < 6 || segments[4] != tag) continue;
      final name = segments.sublist(5).join('/');
      if (name.isEmpty || !seen.add(name)) continue;
      final digestMatch = digestPattern.firstMatch(block);
      final hash = digestMatch?.group(1)?.toLowerCase();
      assets.add(<String, dynamic>{
        'name': name,
        'browser_download_url': uri.toString(),
        'size': null,
        'digest': hash == null ? null : 'sha256:$hash',
      });
    }
    return assets;
  }

  static Future<_UpdateInfo?> _checkFromReleasePage() async {
    final client = HttpClient()
      ..connectionTimeout = _timeout
      ..findProxy = ((_) => 'DIRECT');
    try {
      final latestUri = Uri.parse(
        'https://github.com/$_appRepo/releases/latest',
      );
      final request = await client.getUrl(latestUri).timeout(_timeout);
      request.headers.set(HttpHeaders.userAgentHeader, 'obhodfot/$_appVersion');
      request.headers.set(HttpHeaders.acceptHeader, 'text/html');
      final response = await request.close().timeout(_timeout);
      await response.drain<void>().timeout(_timeout);
      if (response.statusCode != 200) {
        return null;
      }
      final tag = _tagFromRedirects(response.redirects);
      if (tag == null) {
        return null;
      }
      final assetsUri = Uri.parse(
        'https://github.com/$_appRepo/releases/expanded_assets/'
        '${Uri.encodeComponent(tag)}',
      );
      final assetsRequest = await client.getUrl(assetsUri).timeout(_timeout);
      assetsRequest.headers.set(
        HttpHeaders.userAgentHeader,
        'obhodfot/$_appVersion',
      );
      assetsRequest.headers.set(HttpHeaders.acceptHeader, 'text/html');
      final assetsResponse = await assetsRequest.close().timeout(_timeout);
      final body = await assetsResponse
          .transform(utf8.decoder)
          .join()
          .timeout(_timeout);
      if (assetsResponse.statusCode != 200) {
        return null;
      }
      final assets = _parseExpandedAssetsHtml(body, tag);
      if (assets.any((asset) => _parseSha256(asset['digest']) == null)) {
        final sums = await _fetchSha256Sums(
          client,
          tag,
          'obhodfot/$_appVersion',
        );
        for (final asset in assets) {
          if (_parseSha256(asset['digest']) != null) continue;
          final hash = sums[(asset['name'] ?? '').toString()];
          if (hash != null) {
            asset['digest'] = 'sha256:$hash';
          }
        }
      }
      return _infoFromData(<String, dynamic>{
        'tag_name': tag,
        'html_url': 'https://github.com/$_appRepo/releases/tag/$tag',
        'body': '',
        'assets': assets,
      });
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static Map<String, String> _parseSha256Sums(String text) {
    final result = <String, String>{};
    final linePattern = RegExp(r'^([0-9a-fA-F]{64})\s+\*?(.+)$');
    for (final raw in text.split(RegExp(r'\r?\n'))) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      final match = linePattern.firstMatch(line);
      if (match == null) continue;
      final name = match.group(2)!.trim().replaceAll('\\', '/');
      if (name.isEmpty) continue;
      result[name] = match.group(1)!.toLowerCase();
    }
    return result;
  }

  static Future<Map<String, String>> _fetchSha256Sums(
    HttpClient client,
    String tag,
    String userAgent,
  ) async {
    try {
      final uri = Uri.parse(
        'https://github.com/$_appRepo/releases/download/'
        '${Uri.encodeComponent(tag)}/SHA256SUMS.txt',
      );
      final request = await client.getUrl(uri).timeout(_timeout);
      request.headers.set(HttpHeaders.userAgentHeader, userAgent);
      request.headers.set(HttpHeaders.acceptHeader, '*/*');
      final response = await request.close().timeout(_timeout);
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(_timeout);
      if (response.statusCode != 200) {
        return const {};
      }
      return _parseSha256Sums(body);
    } catch (_) {
      return const {};
    }
  }

  static String? _parseSha256(Object? digest) {
    final value = (digest ?? '').toString().trim();
    const prefix = 'sha256:';
    if (value.toLowerCase().startsWith(prefix)) {
      final hash = value.substring(prefix.length).trim().toLowerCase();
      if (RegExp(r'^[0-9a-f]{64}$').hasMatch(hash)) {
        return hash;
      }
    }
    return null;
  }

  /// Скачивает архив обновления (ZIP для обновления без установщика,
  /// либо установщик .exe как резервный вариант).
  static Future<File> downloadUpdate(
    _UpdateInfo info, {
    void Function(int received, int? total)? onProgress,
  }) async {
    final archive =
        info.archiveUrl != null &&
        info.archiveUrl!.isNotEmpty &&
        info.hasArchiveSha256;
    final url = archive ? info.archiveUrl! : info.setupUrl;
    if (url == null || url.isEmpty) {
      throw FormatException(
        t('в релизе нет файла обновления', 'the release has no update file'),
      );
    }
    if (!_validAssetUrl(url)) {
      throw FormatException(
        t('недопустимая ссылка на обновление', 'invalid update link'),
      );
    }
    final expectedSize = archive ? info.archiveSize : info.setupSize;
    final expectedSha256 = archive ? info.archiveSha256 : info.setupSha256;
    if (expectedSha256 == null || expectedSha256.trim().isEmpty) {
      throw FormatException(
        t(
          'у файла обновления нет SHA-256 — загрузка запрещена',
          'the update file has no SHA-256 — download is blocked',
        ),
      );
    }
    final separator = Platform.pathSeparator;
    final dir = Directory('${appDataDir()}${separator}updates');
    await dir.create(recursive: true);

    final rawName = ((archive ? info.archiveName : info.setupName) ?? '')
        .trim();
    final fallbackName = archive ? 'obhodfot-update.zip' : 'obhodfot-setup.exe';
    final safeName = rawName.isEmpty
        ? fallbackName
        : rawName.replaceAll(RegExp(r'[^\w.\-]'), '_');
    final target = File('${dir.path}$separator$safeName');
    final part = File('${target.path}.part');

    Future<bool> matchesDigest(File file) async {
      if (expectedSha256.isEmpty) {
        return false;
      }
      if (!await file.exists()) {
        return false;
      }
      final digest = await sha256.bind(file.openRead()).first;
      return digest.toString().toLowerCase() == expectedSha256.toLowerCase();
    }

    // Уже скачанный файл переиспользуем только при точном совпадении размера
    // и контрольной суммы, если GitHub её сообщает.
    if (await target.exists()) {
      final length = await target.length();
      final sizeOk =
          length > 1024 * 1024 &&
          length <= 300 * 1024 * 1024 &&
          (expectedSize == null || length == expectedSize);
      if (sizeOk && await matchesDigest(target)) {
        return target;
      }
    }

    final hasDigest = expectedSha256.isNotEmpty;
    const maxBytes = 300 * 1024 * 1024;
    Object? lastError;
    var skippedMirrorsWithoutDigest = false;
    final candidates = _mirrorCandidates(url);
    for (var index = 0; index < candidates.length; index++) {
      final candidate = candidates[index];
      // Зеркало допустимо только для файла, контрольная сумма которого
      // получена из доверенного ответа GitHub.
      if (index > 0 && !hasDigest) {
        skippedMirrorsWithoutDigest = true;
        continue;
      }
      final client = HttpClient()
        ..connectionTimeout = _timeout
        ..findProxy = ((_) => 'DIRECT');
      try {
        final request = await client
            .getUrl(Uri.parse(candidate))
            .timeout(_timeout);
        request.followRedirects = true;
        request.maxRedirects = 8;
        request.headers.set(
          HttpHeaders.userAgentHeader,
          'obhodfot/$_appVersion',
        );
        final response = await request.close().timeout(_timeout);
        for (final redirect in response.redirects) {
          final location = redirect.location;
          if (location.hasScheme &&
              (location.scheme != 'https' ||
                  !_allowedDownloadHost(location.host))) {
            throw HttpException(
              t('недопустимый адрес загрузки', 'invalid download host'),
              uri: Uri.parse(candidate),
            );
          }
        }
        if (response.statusCode < 200 || response.statusCode >= 300) {
          throw HttpException(
            t(
              'GitHub ответил HTTP ${response.statusCode}',
              'GitHub responded with HTTP ${response.statusCode}',
            ),
            uri: Uri.parse(candidate),
          );
        }
        final headerLength = response.contentLength > 0
            ? response.contentLength
            : null;
        if (expectedSize != null &&
            headerLength != null &&
            headerLength != expectedSize) {
          throw HttpException(
            t('неполный ответ GitHub', 'incomplete GitHub response'),
            uri: Uri.parse(candidate),
          );
        }
        final total = headerLength ?? expectedSize;
        final sink = part.openWrite();
        var received = 0;
        try {
          await for (final chunk in response) {
            received += chunk.length;
            if (received > maxBytes) {
              throw HttpException(
                t(
                  'файл обновления слишком большой',
                  'update file is too large',
                ),
                uri: Uri.parse(candidate),
              );
            }
            sink.add(chunk);
            onProgress?.call(received, total);
          }
        } finally {
          await sink.close();
        }
        if (received < 1024 * 1024 ||
            (expectedSize != null && received != expectedSize)) {
          throw HttpException(
            t('загрузка обновления не завершена', 'update download incomplete'),
            uri: Uri.parse(candidate),
          );
        }
        if (!await matchesDigest(part)) {
          throw FormatException(
            t(
              'контрольная сумма обновления не совпала',
              'update checksum mismatch',
            ),
          );
        }
        if (await target.exists()) {
          await target.delete();
        }
        return await part.rename(target.path);
      } catch (error) {
        lastError = error;
        if (await part.exists()) {
          await part.delete();
        }
      } finally {
        client.close(force: true);
      }
    }
    if (skippedMirrorsWithoutDigest && lastError == null) {
      throw FormatException(
        t(
          'GitHub не сообщил контрольную сумму — загрузка через зеркало запрещена',
          'GitHub did not provide a checksum — download via mirror is not allowed',
        ),
      );
    }
    if (lastError is FormatException) {
      throw lastError;
    }
    if (lastError is HttpException) {
      throw lastError;
    }
    throw HttpException(
      lastError == null
          ? t('не удалось скачать обновление', 'could not download update')
          : '${t('ошибка загрузки: ', 'download failed: ')}$lastError',
      uri: Uri.parse(url),
    );
  }

  static bool _validAssetUrl(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null || uri.scheme != 'https') {
      return false;
    }
    if (uri.host.toLowerCase() != 'github.com') {
      return false;
    }
    return uri.path.startsWith('/$_appRepo/releases/download/');
  }

  static bool _allowedDownloadHost(String host) {
    final lower = host.toLowerCase();
    return lower == 'github.com' ||
        lower == 'objects.githubusercontent.com' ||
        lower == 'release-assets.githubusercontent.com' ||
        lower == 'gh-proxy.com' ||
        lower == 'ghfast.top' ||
        lower == 'ghproxy.net' ||
        lower.endsWith('.githubusercontent.com') ||
        lower.endsWith('.github.com');
  }

  static bool _validReleasePage(String value) {
    final uri = Uri.tryParse(value);
    if (uri == null || uri.scheme != 'https') {
      return false;
    }
    if (uri.host.toLowerCase() != 'github.com') {
      return false;
    }
    final path = uri.path.toLowerCase();
    final base = '/$_appRepo/releases';
    return path == base || path.startsWith('$base/');
  }

  static int compare(String left, String right) {
    List<int> parts(String value) {
      final clean = value.trim().replaceFirst(RegExp(r'^[vV]'), '');
      return clean
          .split(RegExp(r'[.+\-]'))
          .map((part) => int.tryParse(part) ?? 0)
          .toList(growable: false);
    }

    final a = parts(left);
    final b = parts(right);
    final length = a.length > b.length ? a.length : b.length;
    for (var i = 0; i < length; i++) {
      final av = i < a.length ? a[i] : 0;
      final bv = i < b.length ? b[i] : 0;
      if (av != bv) {
        return av > bv ? 1 : -1;
      }
    }
    return 0;
  }
}

class _AboutScreen extends StatefulWidget {
  const _AboutScreen({
    required this.backendReady,
    required this.isAdmin,
    required this.engineFound,
    required this.active,
    required this.activeProfile,
    required this.watchdogRestarts,
    required this.osLabel,
    required this.osVersion,
  });

  final bool backendReady;
  final bool isAdmin;
  final bool engineFound;
  final bool active;
  final String? activeProfile;
  final int watchdogRestarts;
  final String osLabel;
  final String osVersion;

  @override
  State<_AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends State<_AboutScreen> {
  final Map<String, String> _statuses = <String, String>{
    for (final entry in _serviceCatalog) entry.slug: entry.status,
  };
  final Map<String, _ServiceCheckResult> _results =
      <String, _ServiceCheckResult>{};

  bool _checking = false;
  int _progressDone = 0;
  int _progressTotal = 0;
  String? _note;

  bool _updateChecking = false;
  _UpdateInfo? _update;

  @override
  void initState() {
    super.initState();
    unawaited(_checkUpdates());
  }

  Future<void> _openUrl(String url) async {
    await _openExternalUrl(url);
  }

  Future<void> _openLicense() async {
    await _showSpringDialogOn<void>(
      context,
      (dialogContext) => const _LicenseDialog(),
    );
  }

  Future<void> _checkUpdates() async {
    if (_updateChecking) {
      return;
    }
    setState(() => _updateChecking = true);
    final info = await _UpdateChecker.check();
    if (!mounted) {
      return;
    }
    setState(() {
      _updateChecking = false;
      _update = info;
    });
  }

  Future<void> _openRelease() async {
    final url = _update?.url ?? 'https://github.com/$_appRepo/releases';
    await _openUrl(url);
  }

  Future<void> _check() async {
    if (_checking) {
      return;
    }
    setState(() {
      _checking = true;
      _note = null;
      _progressDone = 0;
      _progressTotal = 0;
    });

    try {
      final results = await _ServiceChecker.checkAll(
        _serviceCatalog,
        onProgress: (done, total) {
          if (!mounted) {
            return;
          }
          setState(() {
            _progressDone = done;
            _progressTotal = total;
          });
        },
      );
      if (!mounted) {
        return;
      }
      final checkedAt = TimeOfDay.now().format(context);
      setState(() {
        _checking = false;
        _results
          ..clear()
          ..addAll(results);
        for (final entry in _serviceCatalog) {
          _statuses[entry.slug] = results[entry.slug]?.status ?? entry.status;
        }
        _note = t(
          'Проверено доменов: $_progressDone • $checkedAt',
          'Domains checked: $_progressDone • $checkedAt',
        );
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _checking = false;
        _note = t(
          'Не удалось выполнить проверку: $error',
          'Could not run the check: $error',
        );
      });
    }
  }

  Future<void> _openDetails(_ServiceEntry entry) async {
    final result = _results[entry.slug];
    if (result == null) {
      return;
    }
    await _showSpringDialogOn<void>(
      context,
      (dialogContext) => _ServiceDetailsDialog(entry: entry, result: result),
    );
  }

  Widget _buildUpdateBanner() {
    final update = _update;
    final checking = _updateChecking;
    final available = update?.available == true;
    final failed = update?.error != null;

    final String text;
    final Color color;
    final String? actionLabel;
    final VoidCallback? action;
    if (checking) {
      text = t('Проверка обновлений...', 'Checking for updates...');
      color = _muted;
      actionLabel = null;
      action = null;
    } else if (available) {
      text = t(
        'Доступна версия ${update!.latest}',
        'Version ${update.latest} is available',
      );
      color = _success;
      actionLabel = t('Скачать', 'Download');
      action = () => unawaited(_openRelease());
    } else if (failed) {
      text = t(
        'Не удалось проверить обновления',
        'Could not check for updates',
      );
      color = _warning;
      actionLabel = t('Повторить', 'Retry');
      action = () => unawaited(_checkUpdates());
    } else {
      text = t('Установлена последняя версия', 'You have the latest version');
      color = _muted;
      actionLabel = t('Проверить', 'Check');
      action = () => unawaited(_checkUpdates());
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: _line),
      ),
      child: Row(
        children: [
          Icon(
            available
                ? Icons.new_releases_outlined
                : (failed ? Icons.wifi_off_rounded : Icons.verified_outlined),
            size: 15,
            color: color,
          ),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (actionLabel != null) ...[
            SizedBox(width: 8),
            SpringButton(
              label: actionLabel,
              height: 28,
              width: 86,
              radius: 9,
              hoverRadius: 11,
              background: Colors.transparent,
              hoverBackground: _line,
              borderColor: _lineHover,
              hoverBorderColor: _lineHover,
              onTap: action,
              textStyle: TextStyle(
                color: _white,
                fontSize: 10,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _sectionTitle(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        text,
        style: TextStyle(
          color: _muted,
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.4,
        ),
      ),
    );
  }

  Widget _aboutCard({required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _line),
      ),
      child: child,
    );
  }

  Widget _componentRow(String label, String value, bool ok) {
    final color = ok ? _success : _danger;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              label,
              style: TextStyle(color: _textSoft, fontSize: 11.5),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: ok ? _white : _dangerSoft,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopBar() {
    return SizedBox(
      height: 54,
      child: Stack(
        children: [
          const Positioned.fill(
            child: DragToMoveArea(child: SizedBox.expand()),
          ),
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 7, 12, 7),
            child: Row(
              children: [
                SpringButton(
                  label: t('Назад', 'Back'),
                  iconBuilder: (color) =>
                      Icon(Icons.arrow_back_rounded, size: 16, color: color),
                  iconGap: 5,
                  width: 96,
                  height: 36,
                  radius: 12,
                  hoverRadius: 14,
                  background: Colors.transparent,
                  hoverBackground: _hoverBg,
                  borderColor: _line,
                  hoverBorderColor: _lineHover,
                  onTap: () => Navigator.of(context).maybePop(),
                  textStyle: TextStyle(
                    color: _muted,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                  hoverTextColor: _white,
                ),
                const SizedBox(width: 12),
                Text(
                  t('О приложении', 'About'),
                  style: TextStyle(
                    color: _white,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                  ),
                ),
                const Spacer(),
                _WindowButtonGroup(
                  highlighted: false,
                  children: [
                    _WindowButton(
                      icon: 'minus',
                      tooltip: t('Свернуть', 'Minimize'),
                      onTap: () => windowManager.minimize(),
                    ),
                    const SizedBox(width: 2),
                    _WindowButton(
                      icon: 'close',
                      tooltip: t('Закрыть', 'Close'),
                      isClose: true,
                      onTap: () => unawaited(windowManager.close()),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _linkButton(
    String label,
    VoidCallback? onTap, {
    bool primary = false,
  }) {
    final width = (label.length * 7.2 + 38).clamp(92.0, 230.0).toDouble();
    return SpringButton(
      label: label,
      width: width,
      height: 36,
      radius: 12,
      hoverRadius: 14,
      background: primary ? _white : Colors.transparent,
      hoverBackground: primary ? _primaryHover : _hoverBg,
      borderColor: primary ? _white : _lineHover,
      hoverBorderColor: primary ? _white : _lineHover,
      onTap: onTap,
      textStyle: TextStyle(
        color: primary ? _bg : _muted,
        fontSize: 11,
        fontWeight: FontWeight.w700,
      ),
      hoverTextColor: primary ? _bg : _white,
    );
  }

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    final statusLabel = widget.active
        ? (widget.activeProfile ?? t('запущен', 'running'))
        : t('выключен', 'off');
    return Scaffold(
      backgroundColor: _bg,
      body: Column(
        children: [
          _buildTopBar(),
          Expanded(
            child: SpringScrollView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const _AppLogo(size: 44),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'obhodfot v$_appVersion',
                                  style: TextStyle(
                                    color: _white,
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.4,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  t(
                                    'автор hlepnik • бесплатно • MIT License',
                                    'by hlepnik • free • MIT License',
                                  ),
                                  style: TextStyle(
                                    color: _muted,
                                    fontSize: 11.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          _linkButton(
                            'GitHub',
                            () => unawaited(
                              _openUrl('https://github.com/$_appRepo'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      _buildUpdateBanner(),
                      const SizedBox(height: 16),
                      _sectionTitle(t('СОСТОЯНИЕ КОМПОНЕНТОВ', 'COMPONENTS')),
                      _aboutCard(
                        child: Column(
                          children: [
                            _componentRow(
                              'core.exe',
                              widget.backendReady
                                  ? t('работает', 'running')
                                  : t('не запущен', 'not running'),
                              widget.backendReady,
                            ),
                            _componentRow(
                              'winws2.exe',
                              widget.engineFound
                                  ? (widget.active
                                        ? t('активен', 'active')
                                        : t('найден', 'found'))
                                  : t('не найден', 'not found'),
                              widget.engineFound,
                            ),
                            _componentRow(
                              t('Права администратора', 'Administrator'),
                              widget.isAdmin
                                  ? t('есть', 'yes')
                                  : t('нет', 'no'),
                              widget.isAdmin,
                            ),
                            _componentRow(
                              t('Обход', 'Bypass'),
                              statusLabel,
                              widget.active,
                            ),
                            _componentRow(
                              t('Автоперезапуск движка', 'Engine auto-restart'),
                              widget.watchdogRestarts > 0
                                  ? t(
                                      'перезапусков: ${widget.watchdogRestarts}',
                                      'restarts: ${widget.watchdogRestarts}',
                                    )
                                  : t('ожидает', 'standby'),
                              true,
                            ),
                            _componentRow(
                              t('Система', 'System'),
                              '${widget.osLabel} • ${widget.osVersion}',
                              true,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      _sectionTitle(t('СЕРВИСЫ И ИГРЫ', 'SERVICES AND GAMES')),
                      Row(
                        children: [
                          Expanded(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: AlignmentDirectional.centerStart,
                              child: Text(
                                t(
                                  '[✓] Все узлы доступны  •  [?] Часть узлов  •  [×] Нет доступа',
                                  '[✓] All nodes available  •  [?] Some nodes  •  [×] No access',
                                ),
                                maxLines: 1,
                                style: TextStyle(
                                  color: _muted.withValues(alpha: 0.95),
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          _linkButton(
                            _checking
                                ? (_progressTotal > 0
                                      ? '$_progressDone/$_progressTotal'
                                      : '...')
                                : (_results.isEmpty
                                      ? t('Проверить', 'Check')
                                      : t('Ещё раз', 'Again')),
                            _checking ? null : () => unawaited(_check()),
                            primary: true,
                          ),
                        ],
                      ),
                      if (_note != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          _note!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: _muted,
                            fontSize: 10.5,
                            height: 1.3,
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final columns = constraints.maxWidth >= 560 ? 3 : 2;
                          const spacing = 8.0;
                          final tileWidth =
                              (constraints.maxWidth - spacing * (columns - 1)) /
                              columns;
                          return Wrap(
                            spacing: spacing,
                            runSpacing: 6,
                            children: [
                              for (final entry in _serviceCatalog)
                                SizedBox(
                                  width: tileWidth,
                                  child: _InfoServiceTile(
                                    entry: entry,
                                    status:
                                        _statuses[entry.slug] ?? entry.status,
                                    onTap: _results[entry.slug] == null
                                        ? null
                                        : () => unawaited(_openDetails(entry)),
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 16),
                      _sectionTitle(
                        t('ЛИЦЕНЗИЯ И ССЫЛКИ', 'LICENSE AND LINKS'),
                      ),
                      _aboutCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              t(
                                'obhodfot распространяется бесплатно по лицензии MIT. Исходный код открыт на GitHub.',
                                'obhodfot is free software under the MIT License. The source code is open on GitHub.',
                              ),
                              style: TextStyle(
                                color: _textSoft,
                                fontSize: 11.5,
                                height: 1.4,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                _linkButton(
                                  t('Лицензия MIT', 'MIT License'),
                                  () => unawaited(_openLicense()),
                                ),
                                _linkButton(
                                  t('Репозиторий', 'Repository'),
                                  () => unawaited(
                                    _openUrl('https://github.com/$_appRepo'),
                                  ),
                                ),
                                _linkButton(
                                  t('Релизы', 'Releases'),
                                  () => unawaited(_openRelease()),
                                ),
                                _linkButton(
                                  t('Сообщить о проблеме', 'Report an issue'),
                                  () => unawaited(
                                    _openUrl(
                                      'https://github.com/$_appRepo/issues',
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      SpringButton(
                        label: t('Закрыть', 'Close'),
                        height: 44,
                        radius: 14,
                        hoverRadius: 18,
                        background: Colors.transparent,
                        hoverBackground: _hoverBg,
                        onTap: () => Navigator.of(context).maybePop(),
                        textStyle: TextStyle(
                          color: _muted,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.3,
                        ),
                        hoverTextColor: _white,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfileServiceCheckDialog extends StatefulWidget {
  const _ProfileServiceCheckDialog({required this.profile});

  final String profile;

  @override
  State<_ProfileServiceCheckDialog> createState() =>
      _ProfileServiceCheckDialogState();
}

class _ProfileServiceCheckDialogState
    extends State<_ProfileServiceCheckDialog> {
  final Map<String, _ServiceCheckResult> _results =
      <String, _ServiceCheckResult>{};
  bool _checking = false;
  int _done = 0;
  int _total = 0;
  String? _note;

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  Future<void> _run() async {
    if (_checking) {
      return;
    }
    setState(() {
      _checking = true;
      _note = null;
      _done = 0;
      _total = 0;
    });
    try {
      final results = await _ServiceChecker.checkAll(
        _serviceCatalog,
        onProgress: (done, total) {
          if (!mounted) {
            return;
          }
          setState(() {
            _done = done;
            _total = total;
          });
        },
      );
      if (!mounted) {
        return;
      }
      var working = 0;
      var partial = 0;
      var broken = 0;
      for (final entry in _serviceCatalog) {
        final status = results[entry.slug]?.status ?? 'broken';
        if (status == 'working') {
          working++;
        } else if (status == 'partial') {
          partial++;
        } else {
          broken++;
        }
      }
      setState(() {
        _checking = false;
        _results
          ..clear()
          ..addAll(results);
        _note = t(
          'Работает: $working • частично: $partial • недоступно: $broken',
          'Working: $working • partial: $partial • unavailable: $broken',
        );
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _checking = false;
        _note = t(
          'Не удалось выполнить проверку: $error',
          'Could not run the check: $error',
        );
      });
    }
  }

  Future<void> _openDetails(_ServiceEntry entry) async {
    final result = _results[entry.slug];
    if (result == null) {
      return;
    }
    await _showSpringDialogOn<void>(
      context,
      (dialogContext) => _ServiceDetailsDialog(entry: entry, result: result),
    );
  }

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    return Dialog(
      backgroundColor: _bg,
      surfaceTintColor: Colors.transparent,
      insetPadding: EdgeInsets.all(24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: _line),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 470, maxHeight: 500),
        child: SpringScrollView(
          padding: EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.shield_outlined, size: 24, color: _white),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          t('Проверка профиля', 'Profile check'),
                          style: TextStyle(
                            color: _white,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.profile,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: _muted,
                            fontSize: 11,
                            fontFamily: _monoFamily,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SpringButton(
                label: _checking
                    ? (_total > 0
                          ? t(
                              'Проверка $_done/$_total...',
                              'Checking $_done/$_total...',
                            )
                          : t('Проверка...', 'Checking...'))
                    : t('Проверить ещё раз', 'Check again'),
                iconBuilder: (color) =>
                    AppSvgIcon('shield_check', size: 16, color: color),
                iconGap: 8,
                height: 44,
                radius: 14,
                hoverRadius: 18,
                background: _white,
                hoverBackground: _primaryHover,
                borderColor: _white,
                hoverBorderColor: _white,
                onTap: _checking ? null : () => unawaited(_run()),
                textStyle: TextStyle(
                  color: _bg,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.5,
                ),
              ),
              if (_note != null) ...[
                const SizedBox(height: 8),
                Text(
                  _note!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: _muted, fontSize: 10.5, height: 1.3),
                ),
              ],
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (context, constraints) {
                  final tileWidth = (constraints.maxWidth - 8) / 2;
                  return Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final entry in _serviceCatalog)
                        SizedBox(
                          width: tileWidth,
                          child: _InfoServiceTile(
                            entry: entry,
                            status:
                                _results[entry.slug]?.status ?? entry.status,
                            onTap: _results[entry.slug] == null
                                ? null
                                : () => unawaited(_openDetails(entry)),
                          ),
                        ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 14),
              SpringButton(
                label: t('Закрыть', 'Close'),
                height: 44,
                radius: 14,
                hoverRadius: 18,
                background: Colors.transparent,
                hoverBackground: _hoverBg,
                onTap: () => Navigator.of(context).pop(),
                textStyle: TextStyle(
                  color: _muted,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.3,
                ),
                hoverTextColor: _white,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoServiceTile extends StatelessWidget {
  const _InfoServiceTile({
    required this.entry,
    required this.status,
    this.onTap,
  });

  final _ServiceEntry entry;
  final String status;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    final tile = Container(
      height: 34,
      padding: EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _line),
      ),
      child: Row(
        children: [
          ServiceBrandIcon(entry.slug, entry.displayName),
          SizedBox(width: 7),
          Expanded(
            child: Text(
              entry.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: _white,
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          SizedBox(width: 5),
          ServiceStatusBadge(status),
          if (onTap != null) ...[
            SizedBox(width: 3),
            Icon(Icons.chevron_right, size: 12, color: _mutedDim),
          ],
        ],
      ),
    );

    if (onTap == null) {
      return tile;
    }
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(onTap: onTap, child: tile),
    );
  }
}

class _ServiceDetailsDialog extends StatelessWidget {
  const _ServiceDetailsDialog({required this.entry, required this.result});

  final _ServiceEntry entry;
  final _ServiceCheckResult result;

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    return Dialog(
      backgroundColor: _bg,
      surfaceTintColor: Colors.transparent,
      insetPadding: EdgeInsets.all(24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: _line),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 470, maxHeight: 470),
        child: Padding(
          padding: EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  ServiceBrandIcon(entry.slug, entry.displayName, size: 24),
                  SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          entry.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: _white,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          '${t('Проверено узлов: ${result.probes.length}', 'Nodes checked: ${result.probes.length}')}'
                              '${result.latencyMs != null ? ' • ${t('${result.latencyMs} мс', '${result.latencyMs} ms')}' : ''}',
                          style: TextStyle(color: _muted, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  ServiceStatusBadge(result.status),
                ],
              ),
              const SizedBox(height: 14),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      for (final probe in result.probes) ...[
                        _ServiceProbeRow(probe: probe),
                        const SizedBox(height: 6),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              SpringButton(
                label: t('Закрыть', 'Close'),
                height: 42,
                radius: 14,
                hoverRadius: 18,
                background: Colors.transparent,
                hoverBackground: _hoverBg,
                onTap: () => Navigator.of(context).pop(),
                textStyle: TextStyle(
                  color: _muted,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
                hoverTextColor: _white,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ServiceProbeRow extends StatelessWidget {
  const _ServiceProbeRow({required this.probe});

  final _ServiceProbe probe;

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    final (Color color, String label) = switch (probe.status) {
      'working' => (_success, t('доступен', 'available')),
      'partial' => (_warning, t('с ограничениями', 'limited')),
      _ => (_danger, t('недоступен', 'unavailable')),
    };
    final details = <String>[
      if (probe.code != null) 'HTTP ${probe.code}',
      t('${probe.latencyMs} мс', '${probe.latencyMs} ms'),
      if (probe.error != null && probe.error!.trim().isNotEmpty) probe.error!,
    ].join(' • ');

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: _line),
      ),
      child: Row(
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  probe.host,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: _white,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '$label • $details',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: probe.status == 'broken' ? _dangerSoft : _muted,
                    fontSize: 10,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Журнал и диагностика
// ---------------------------------------------------------------------------

enum _LogLevel { info, success, warning, error }

class _LogEntry {
  const _LogEntry({
    required this.time,
    required this.title,
    this.detail,
    this.level = _LogLevel.info,
  });

  final DateTime? time;
  final String title;
  final String? detail;
  final _LogLevel level;
}

class _LogParser {
  static final RegExp _line = RegExp(
    r'^(\d{4}-\d{2}-\d{2})[ T](\d{2}:\d{2}:\d{2})\s*(.*)$',
  );

  static List<_LogEntry> parseCore(String text) {
    final lines = text
        .split(RegExp(r'\r?\n'))
        .where((line) => line.trim().isNotEmpty)
        .toList(growable: false);

    final entries = <_LogEntry>[];
    for (final line in lines.reversed) {
      final match = _line.firstMatch(line.trim());
      DateTime? time;
      var message = line.trim();
      if (match != null) {
        time = DateTime.tryParse('${match.group(1)} ${match.group(2)}');
        message = (match.group(3) ?? '').trim();
      }
      if (message.isEmpty) {
        continue;
      }
      entries.add(_humanize(message, time));
      if (entries.length >= 180) {
        break;
      }
    }
    return entries;
  }

  static _LogEntry _entry(
    DateTime? time,
    String title, {
    String? detail,
    _LogLevel level = _LogLevel.info,
  }) {
    return _LogEntry(time: time, title: title, detail: detail, level: level);
  }

  static _LogEntry _humanize(String message, DateTime? time) {
    final lower = message.toLowerCase();

    if (lower.startsWith('core starting')) {
      return _entry(
        time,
        t('Запуск сетевого ядра', 'Starting network core'),
        level: _LogLevel.success,
      );
    }
    if (lower.startsWith('admin:')) {
      final raw = _after(message, 'admin:');
      final admin = raw.contains('true');
      final engine = raw.contains('engine found: true');
      final good = admin && engine;
      final adminText = admin ? t('да', 'yes') : t('нет', 'no');
      final engineText = engine
          ? t('найден', 'found')
          : t('не найден', 'not found');
      return _entry(
        time,
        t('Проверка окружения', 'Checking environment'),
        detail: t(
          'Администратор: $adminText • движок: $engineText',
          'Administrator: $adminText • engine: $engineText',
        ),
        level: good ? _LogLevel.success : _LogLevel.warning,
      );
    }
    if (lower.startsWith('listening on')) {
      return _entry(
        time,
        t('Локальный API готов', 'Local API ready'),
        detail: _after(message, 'listening on'),
        level: _LogLevel.success,
      );
    }
    if (lower.startsWith('start requested (custom):')) {
      return _entry(
        time,
        t('Запуск пользовательского профиля', 'Starting custom profile'),
        detail: _after(message, 'start requested (custom):'),
      );
    }
    if (lower.startsWith('start requested:')) {
      return _entry(
        time,
        t('Запуск профиля', 'Starting profile'),
        detail: _after(message, 'start requested:'),
      );
    }
    if (lower.startsWith('profile applied:')) {
      return _entry(
        time,
        t('Профиль применён', 'Profile applied'),
        detail: _after(message, 'profile applied:'),
        level: _LogLevel.success,
      );
    }
    if (lower.startsWith('started custom:')) {
      return _entry(
        time,
        t('Пользовательский профиль запущен', 'Custom profile started'),
        detail: _after(message, 'started custom:'),
        level: _LogLevel.success,
      );
    }
    if (lower.startsWith('started:')) {
      return _entry(
        time,
        t('Обход запущен', 'Bypass started'),
        detail: _after(message, 'started:'),
        level: _LogLevel.success,
      );
    }
    if (lower.startsWith('start failed:') ||
        lower.startsWith('custom start failed:')) {
      return _entry(
        time,
        t('Не удалось запустить профиль', 'Could not start the profile'),
        detail: message,
        level: _LogLevel.error,
      );
    }
    if (lower.startsWith('stop requested')) {
      return _entry(
        time,
        t('Остановка обхода', 'Stopping bypass'),
        level: _LogLevel.warning,
      );
    }
    if (lower.startsWith('engine process finished')) {
      final failed = lower.contains('error') || lower.contains('exit');
      return _entry(
        time,
        t('Движок остановлен', 'Engine stopped'),
        detail: failed ? _after(message, 'engine process finished:') : null,
        level: failed ? _LogLevel.warning : _LogLevel.info,
      );
    }
    if (lower.startsWith('settings saved:')) {
      return _entry(
        time,
        t('Настройки сохранены', 'Settings saved'),
        detail: _settingsDetail(_after(message, 'settings saved:')),
        level: _LogLevel.success,
      );
    }
    if (lower.startsWith('settings:')) {
      return _entry(
        time,
        t('Текущие настройки', 'Current settings'),
        detail: _settingsDetail(_after(message, 'settings:')),
      );
    }
    if (lower.startsWith('lists updated:') ||
        lower.startsWith('startup lists:')) {
      final prefix = lower.startsWith('lists updated:')
          ? 'lists updated:'
          : 'startup lists:';
      return _entry(
        time,
        t('Списки доменов обновлены', 'Domain lists updated'),
        detail: _listsDetail(_after(message, prefix)),
        level: _LogLevel.success,
      );
    }
    if (lower.startsWith('autotest: testing')) {
      return _entry(
        time,
        t('Автоподбор: проверка профиля', 'Auto-select: checking profile'),
        detail: _after(message, 'autotest: testing'),
      );
    }
    if (lower.startsWith('autotest finished:')) {
      return _entry(
        time,
        t('Автоподбор завершён', 'Auto-selection complete'),
        detail: _autotestDetail(_after(message, 'autotest finished:')),
        level: _LogLevel.success,
      );
    }
    if (lower.startsWith('profile saved:')) {
      return _entry(
        time,
        t('Профиль сохранён', 'Profile saved'),
        detail: _after(message, 'profile saved:'),
        level: _LogLevel.success,
      );
    }
    if (lower.startsWith('profile deleted:')) {
      return _entry(
        time,
        t('Профиль удалён', 'Profile deleted'),
        detail: _after(message, 'profile deleted:'),
      );
    }
    if (lower.startsWith('profile pin toggled:')) {
      return _entry(
        time,
        t('Закрепление профиля изменено', 'Profile pin changed'),
        detail: _after(message, 'profile pin toggled:'),
      );
    }
    if (lower.startsWith('custom profile created:')) {
      return _entry(
        time,
        t('Создан пользовательский профиль', 'Custom profile created'),
        detail: _after(message, 'custom profile created:'),
        level: _LogLevel.success,
      );
    }
    if (lower.startsWith('dns backup saved')) {
      return _entry(
        time,
        t('Резервная копия DNS сохранена', 'DNS backup saved'),
        level: _LogLevel.success,
      );
    }
    if (lower.startsWith('shutdown requested')) {
      return _entry(
        time,
        t('Завершение работы', 'Shutting down'),
        level: _LogLevel.warning,
      );
    }
    if (lower.startsWith('termination signal')) {
      return _entry(
        time,
        t('Получен сигнал завершения', 'Shutdown signal received'),
        level: _LogLevel.warning,
      );
    }
    if (lower.startsWith('server stopped')) {
      return _entry(
        time,
        t('Локальный API остановлен', 'Local API stopped'),
        level: _LogLevel.warning,
      );
    }
    if (lower.startsWith('startup autostart repair skipped')) {
      return _entry(
        time,
        t('Автозапуск не изменён', 'Autostart unchanged'),
        detail: t(
          'obhodfot.exe не найден — запись в реестре оставлена как есть',
          'obhodfot.exe not found — registry entry left unchanged',
        ),
        level: _LogLevel.warning,
      );
    }
    if (lower.startsWith('startup autostart repair failed') ||
        lower.startsWith('startup lists update failed')) {
      return _entry(
        time,
        t('Ошибка при запуске', 'Startup error'),
        detail: message,
        level: _LogLevel.error,
      );
    }

    final bad =
        lower.contains('failed') ||
        lower.contains('error') ||
        lower.contains('ошиб') ||
        lower.contains('не удалось') ||
        lower.contains('denied') ||
        lower.contains('некоррект');
    final warning =
        lower.contains('skipped') ||
        lower.contains('warning') ||
        lower.contains('restore');
    return _entry(
      time,
      message,
      level: bad
          ? _LogLevel.error
          : (warning ? _LogLevel.warning : _LogLevel.info),
    );
  }

  static String _after(String message, String prefix) {
    if (message.length <= prefix.length) {
      return '';
    }
    return message.substring(prefix.length).trim();
  }

  static String _onOff(String? value) {
    return value?.toLowerCase() == 'true' ? t('вкл', 'on') : t('выкл', 'off');
  }

  static String _settingsDetail(String raw) {
    final values = <String, String>{};
    for (final match in RegExp(r'(\w+)=(\w+)').allMatches(raw)) {
      values[match.group(1)!] = match.group(2)!;
    }
    final parts = <String>[];
    if (values.containsKey('autostart')) {
      parts.add(
        t(
          'автозапуск ${_onOff(values['autostart'])}',
          'autostart ${_onOff(values['autostart'])}',
        ),
      );
    }
    if (values.containsKey('bypass')) {
      parts.add(
        t(
          'обход при входе ${_onOff(values['bypass'])}',
          'bypass on sign-in ${_onOff(values['bypass'])}',
        ),
      );
    }
    if (values.containsKey('tray')) {
      parts.add(
        t('трей ${_onOff(values['tray'])}', 'tray ${_onOff(values['tray'])}'),
      );
    }
    if (values.containsKey('dns')) {
      parts.add('DNS ${_onOff(values['dns'])}');
    }
    return parts.isEmpty ? raw : parts.join(' • ');
  }

  static String _listsDetail(String raw) {
    String? value(String key) {
      return RegExp('$key=(\\d+)').firstMatch(raw)?.group(1);
    }

    final checked = value('checked');
    final added = value('added');
    final total = value('total');
    final excluded = value('exclude_added');
    final parts = <String>[
      if (checked != null) t('проверено $checked', 'checked $checked'),
      if (added != null) t('добавлено $added', 'added $added'),
      if (total != null) t('всего $total', 'total $total'),
      if (excluded != null) t('исключений +$excluded', 'exclusions +$excluded'),
    ];
    return parts.isEmpty ? raw : parts.join(' • ');
  }

  static String _autotestDetail(String raw) {
    final best = RegExp('best="([^"]*)"').firstMatch(raw)?.group(1) ?? '';
    final latency = RegExp(r'latency=(\d+)').firstMatch(raw)?.group(1);
    if (best.isEmpty) {
      return t('подходящий профиль не найден', 'no suitable profile found');
    }
    return latency == null
        ? best
        : t('$best • $latency мс', '$best • $latency ms');
  }
}

class _LogsDialog extends StatefulWidget {
  const _LogsDialog({
    required this.active,
    required this.profile,
    required this.isAdmin,
    required this.backendReady,
  });

  final bool active;
  final String profile;
  final bool isAdmin;
  final bool backendReady;

  @override
  State<_LogsDialog> createState() => _LogsDialogState();
}

class _LogsDialogState extends State<_LogsDialog> {
  static const int _tailLimit = 64 * 1024;

  int _tab = 0;
  bool _loading = true;
  bool _copied = false;
  String? _error;
  String _coreRaw = '';
  String _engineRaw = '';
  List<_LogEntry> _entries = const <_LogEntry>[];
  DateTime? _updatedAt;

  String get _logDir => appDataDir();

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<String> _tail(File file) async {
    if (!await file.exists()) {
      return '';
    }
    final length = await file.length();
    final start = length > _tailLimit ? length - _tailLimit : 0;
    final handle = await file.open();
    try {
      await handle.setPosition(start);
      final bytes = await handle.read(length - start);
      return utf8.decode(bytes, allowMalformed: true);
    } finally {
      await handle.close();
    }
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
        _copied = false;
      });
    }
    try {
      final separator = Platform.pathSeparator;
      final core = await _tail(File('$_logDir${separator}core.log'));
      final engine = await _tail(File('$_logDir${separator}engine.log'));
      final entries = _LogParser.parseCore(core);
      if (!mounted) {
        return;
      }
      setState(() {
        _coreRaw = core;
        _engineRaw = engine;
        _entries = entries;
        _loading = false;
        _updatedAt = DateTime.now();
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
        _error = t(
          'Не удалось прочитать журнал: $error',
          'Could not read the log: $error',
        );
      });
    }
  }

  Future<void> _copyReport() async {
    final report = StringBuffer()
      ..writeln('obhodfot v$_appVersion')
      ..writeln(
        t(
          'Обход: ${widget.active ? t('включён', 'enabled') : t('выключен', 'disabled')}',
          'Bypass: ${widget.active ? t('включён', 'enabled') : t('выключен', 'disabled')}',
        ),
      )
      ..writeln(
        t(
          'Профиль: ${widget.profile.isEmpty ? t('не выбран', 'not selected') : widget.profile}',
          'Profile: ${widget.profile.isEmpty ? t('не выбран', 'not selected') : widget.profile}',
        ),
      )
      ..writeln(
        t(
          'Права: ${widget.isAdmin ? t('администратор', 'administrator') : t('пользователь', 'user')}',
          'Privileges: ${widget.isAdmin ? t('администратор', 'administrator') : t('пользователь', 'user')}',
        ),
      )
      ..writeln(
        t(
          'Ядро: ${widget.backendReady ? t('на связи', 'online') : t('не отвечает', 'not responding')}',
          'Core: ${widget.backendReady ? t('на связи', 'online') : t('не отвечает', 'not responding')}',
        ),
      )
      ..writeln(t('Журнал: $_logDir', 'Logs: $_logDir'))
      ..writeln()
      ..writeln('=== core.log ===')
      ..writeln(_coreRaw)
      ..writeln()
      ..writeln('=== engine.log ===')
      ..writeln(_engineRaw);

    await Clipboard.setData(ClipboardData(text: report.toString()));
    if (!mounted) {
      return;
    }
    setState(() => _copied = true);
  }

  Future<void> _openFolder() async {
    try {
      final directory = Directory(_logDir);
      if (!await directory.exists()) {
        await directory.create(recursive: true);
      }
      await Process.run('explorer.exe', <String>[directory.path]);
    } catch (_) {
      // Проводник недоступен — не мешаем работе журнала.
    }
  }

  String _timeLabel(DateTime? time) {
    if (time == null) {
      return '—';
    }
    String two(int value) => value.toString().padLeft(2, '0');
    final now = DateTime.now();
    final sameDay =
        time.year == now.year && time.month == now.month && time.day == now.day;
    if (sameDay) {
      return '${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
    }
    return '${two(time.day)}.${two(time.month)} '
        '${two(time.hour)}:${two(time.minute)}';
  }

  Widget _pill(String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: _line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$label: ',
            style: TextStyle(
              color: _mutedDim,
              fontSize: 9.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 190),
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontSize: 9.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tabButton(String label, int index) {
    final selected = _tab == index;
    return SpringButton(
      label: label,
      height: 28,
      width: 106,
      radius: 9,
      hoverRadius: 11,
      background: selected ? _white : Colors.transparent,
      hoverBackground: selected ? _primaryHover : _line,
      borderColor: selected ? _white : _line,
      hoverBorderColor: selected ? _white : _lineHover,
      onTap: () => setState(() => _tab = index),
      textStyle: TextStyle(
        color: selected ? _bg : _muted,
        fontSize: 10.5,
        fontWeight: FontWeight.w700,
      ),
      hoverTextColor: selected ? _bg : _white,
    );
  }

  Widget _empty(String text) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(20),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(color: _muted, fontSize: 11.5, height: 1.4),
        ),
      ),
    );
  }

  Widget _eventsView() {
    if (_loading) {
      return Center(
        child: SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            valueColor: AlwaysStoppedAnimation<Color>(_muted),
          ),
        ),
      );
    }
    if (_error != null) {
      return _empty(_error!);
    }
    if (_entries.isEmpty) {
      return _empty(
        t(
          'Пока нет событий. Запустите обход — здесь появятся понятные записи.',
          'No events yet. Start bypass and clear, readable entries will appear here.',
        ),
      );
    }
    return Container(
      decoration: BoxDecoration(
        color: _card.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _line),
      ),
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        itemCount: _entries.length,
        separatorBuilder: (context, index) =>
            Container(height: 1, color: _line.withValues(alpha: 0.55)),
        itemBuilder: (context, index) => _LogRow(
          entry: _entries[index],
          time: _timeLabel(_entries[index].time),
        ),
      ),
    );
  }

  Widget _engineView() {
    if (_loading) {
      return Center(
        child: SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            valueColor: AlwaysStoppedAnimation<Color>(_muted),
          ),
        ),
      );
    }
    if (_engineRaw.trim().isEmpty) {
      return _empty(
        t(
          'Журнал движка пуст. Он заполняется после запуска обхода.',
          'The engine log is empty. It fills up after bypass starts.',
        ),
      );
    }
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: _card.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _line),
      ),
      child: SingleChildScrollView(
        padding: EdgeInsets.all(10),
        child: SelectableText(
          _engineRaw,
          style: TextStyle(
            color: _textSoft,
            fontFamily: _monoFamily,
            fontSize: 10,
            height: 1.35,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    return Dialog(
      backgroundColor: _bg,
      surfaceTintColor: Colors.transparent,
      insetPadding: EdgeInsets.all(20),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: _line),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 680, maxHeight: 480),
        child: SizedBox(
          width: 640,
          height: 450,
          child: Padding(
            padding: EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: _card,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: _line),
                      ),
                      child: AppSvgIcon('logs', size: 16, color: _white),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            t('ЖУРНАЛ И ДИАГНОСТИКА', 'LOGS AND DIAGNOSTICS'),
                            style: TextStyle(
                              color: _white,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.4,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            t(
                              'Понятные события и технические детали',
                              'Readable events and technical details',
                            ),
                            style: TextStyle(color: _muted, fontSize: 10.5),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _pill(
                      t('Обход', 'Bypass'),
                      widget.active
                          ? t('включён', 'enabled')
                          : t('выключен', 'disabled'),
                      widget.active ? _success : _muted,
                    ),
                    _pill(
                      t('Профиль', 'Profile'),
                      widget.profile.isEmpty
                          ? t('не выбран', 'not selected')
                          : widget.profile,
                      _white,
                    ),
                    _pill(
                      t('Права', 'Privileges'),
                      widget.isAdmin
                          ? t('админ', 'admin')
                          : t('пользователь', 'user'),
                      widget.isAdmin ? _success : _muted,
                    ),
                    _pill(
                      t('Ядро', 'Core'),
                      widget.backendReady
                          ? t('на связи', 'online')
                          : t('не отвечает', 'not responding'),
                      widget.backendReady ? _success : _danger,
                    ),
                    _pill(
                      t('Обновлено', 'Updated'),
                      _updatedAt == null ? '—' : _timeLabel(_updatedAt),
                      _muted,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    _tabButton(t('События', 'Events'), 0),
                    const SizedBox(width: 6),
                    _tabButton(t('Движок', 'Engine'), 1),
                    const Spacer(),
                    if (_copied)
                      Text(
                        t('Отчёт скопирован', 'Report copied'),
                        style: TextStyle(
                          color: _success,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(child: _tab == 0 ? _eventsView() : _engineView()),
                const SizedBox(height: 8),
                Row(
                  children: [
                    SpringButton(
                      label: t('Обновить', 'Refresh'),
                      iconBuilder: (color) =>
                          AppSvgIcon('refresh', size: 14, color: color),
                      iconGap: 6,
                      height: 32,
                      width: 104,
                      radius: 10,
                      hoverRadius: 12,
                      onTap: _loading ? null : () => unawaited(_load()),
                      textStyle: TextStyle(
                        color: _white,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 6),
                    SpringButton(
                      label: t('Копировать', 'Copy'),
                      iconBuilder: (color) =>
                          AppSvgIcon('logs', size: 14, color: color),
                      iconGap: 6,
                      height: 32,
                      width: 124,
                      radius: 10,
                      hoverRadius: 12,
                      onTap: () => unawaited(_copyReport()),
                      textStyle: TextStyle(
                        color: _white,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 6),
                    SpringButton(
                      label: t('Папка', 'Folder'),
                      iconBuilder: (color) =>
                          AppSvgIcon('folder', size: 14, color: color),
                      iconGap: 6,
                      height: 32,
                      width: 92,
                      radius: 10,
                      hoverRadius: 12,
                      onTap: () => unawaited(_openFolder()),
                      textStyle: TextStyle(
                        color: _white,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                  ],
                ),
                const SizedBox(height: 8),
                SpringButton(
                  label: t('Закрыть', 'Close'),
                  height: 44,
                  radius: 14,
                  hoverRadius: 18,
                  background: Colors.transparent,
                  hoverBackground: _hoverBg,
                  onTap: () => Navigator.of(context).pop(),
                  textStyle: TextStyle(
                    color: _muted,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.3,
                  ),
                  hoverTextColor: _white,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LogRow extends StatelessWidget {
  const _LogRow({required this.entry, required this.time});

  final _LogEntry entry;
  final String time;

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    final color = switch (entry.level) {
      _LogLevel.success => _success,
      _LogLevel.warning => _warning,
      _LogLevel.error => _danger,
      _LogLevel.info => _muted,
    };

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 62,
            child: Text(
              time,
              style: TextStyle(
                color: _mutedDim,
                fontFamily: _monoFamily,
                fontSize: 9.5,
                height: 1.4,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color:
                        entry.level == _LogLevel.error ||
                            entry.level == _LogLevel.warning
                        ? color
                        : _white,
                    fontSize: 10.8,
                    fontWeight: FontWeight.w600,
                    height: 1.35,
                  ),
                ),
                if (entry.detail != null &&
                    entry.detail!.trim().isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    entry.detail!,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: _muted,
                      fontSize: 9.8,
                      height: 1.35,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _GithubBadge extends StatefulWidget {
  const _GithubBadge({required this.onTap});

  final VoidCallback onTap;

  @override
  State<_GithubBadge> createState() => _GithubBadgeState();
}

class _GithubBadgeState extends State<_GithubBadge> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    final color = _hover ? _white : _ghost;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: SpringButton(
        onTap: widget.onTap,
        height: 32,
        radius: 10,
        hoverRadius: 12,
        background: Colors.transparent,
        hoverBackground: _card,
        borderColor: Colors.transparent,
        hoverBorderColor: Colors.transparent,
        hoverScale: 1.04,
        tapScale: 0.95,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            TweenAnimationBuilder<Color?>(
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOutCubic,
              tween: ColorTween(end: color),
              builder: (context, value, child) {
                return SvgPicture.string(
                  _githubMark,
                  width: 15,
                  height: 15,
                  fit: BoxFit.contain,
                  colorFilter: ColorFilter.mode(
                    value ?? color,
                    BlendMode.srcIn,
                  ),
                );
              },
            ),
            const SizedBox(width: 7),
            AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOutCubic,
              style: TextStyle(
                color: color,
                fontFamily: _fontFamily,
                fontSize: 12,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.2,
              ),
              child: const Text('github obhodfot', maxLines: 1),
            ),
          ],
        ),
      ),
    );
  }
}

class SpringButton extends StatefulWidget {
  SpringButton({
    super.key,
    this.label,
    this.child,
    required this.onTap,
    this.width,
    this.height = 48,
    this.radius = 16,
    this.hoverRadius = 20,
    Color? background,
    Color? hoverBackground,
    Color? borderColor,
    Color? hoverBorderColor,
    this.borderWidth = 1,
    this.hoverScale = 1.03,
    this.tapScale = 0.94,
    this.hoverTextColor,
    this.iconBuilder,
    this.iconGap = 8,
    TextStyle? textStyle,
    this.padding = EdgeInsets.zero,
    this.alignment = Alignment.center,
    this.decorationDuration = const Duration(milliseconds: 220),
    this.decorationCurve = Curves.easeOutCubic,
  }) : background = background ?? _card,
       hoverBackground = hoverBackground ?? _hoverBg,
       borderColor = borderColor ?? _line,
       hoverBorderColor = hoverBorderColor ?? _lineHover,
       textStyle =
           textStyle ??
           TextStyle(
             color: _white,
             fontSize: 12,
             fontWeight: FontWeight.w600,
             letterSpacing: 1.2,
           );

  final String? label;
  final Widget? child;
  final VoidCallback? onTap;
  final double? width;
  final double height;
  final double radius;
  final double hoverRadius;
  final Color background;
  final Color hoverBackground;
  final Color borderColor;
  final Color hoverBorderColor;
  final double borderWidth;
  final double hoverScale;
  final double tapScale;
  final Color? hoverTextColor;
  final Widget Function(Color color)? iconBuilder;
  final double iconGap;
  final TextStyle textStyle;
  final EdgeInsetsGeometry padding;
  final AlignmentGeometry alignment;
  final Duration decorationDuration;
  final Curve decorationCurve;

  @override
  State<SpringButton> createState() => _SpringButtonState();
}

class _SpringButtonState extends State<SpringButton> {
  bool _hover = false;
  bool _pressed = false;
  Duration _scaleDuration = const Duration(milliseconds: 220);
  Curve _scaleCurve = Curves.easeOutBack;

  void _setHover(bool value) {
    setState(() {
      _hover = value;
      if (value) {
        _scaleDuration = const Duration(milliseconds: 220);
        _scaleCurve = Curves.easeOutBack;
      } else {
        _pressed = false;
        _scaleDuration = const Duration(milliseconds: 260);
        _scaleCurve = Curves.easeOutCubic;
      }
    });
  }

  void _setPressed(bool value) {
    setState(() {
      _pressed = value;
      if (value) {
        _scaleDuration = const Duration(milliseconds: 100);
        _scaleCurve = Curves.easeOutCubic;
      } else {
        _scaleDuration = const Duration(milliseconds: 350);
        _scaleCurve = Curves.elasticOut;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    final enabled = widget.onTap != null;
    final hovered = _hover && enabled;
    final pressed = _pressed && enabled;
    final scale = pressed
        ? widget.tapScale
        : (hovered ? widget.hoverScale : 1.0);
    final baseTextColor = widget.textStyle.color ?? _white;
    final textColor = !enabled
        ? _mutedDim
        : (hovered ? (widget.hoverTextColor ?? baseTextColor) : baseTextColor);

    final Widget content;
    if (widget.child != null) {
      content = widget.child!;
    } else if (widget.iconBuilder == null) {
      content = AnimatedDefaultTextStyle(
        duration: widget.decorationDuration,
        curve: widget.decorationCurve,
        style: widget.textStyle.copyWith(color: textColor),
        child: Text(
          widget.label ?? '',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
        ),
      );
    } else {
      final label = widget.label;
      content = AnimatedDefaultTextStyle(
        duration: widget.decorationDuration,
        curve: widget.decorationCurve,
        style: widget.textStyle.copyWith(color: textColor),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            widget.iconBuilder!(textColor),
            if (label != null && label.isNotEmpty) ...[
              SizedBox(width: widget.iconGap),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
              ),
            ],
          ],
        ),
      );
    }

    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: enabled ? (_) => _setHover(true) : null,
      onExit: enabled ? (_) => _setHover(false) : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => _setPressed(true) : null,
        onTapUp: enabled ? (_) => _setPressed(false) : null,
        onTapCancel: enabled ? () => _setPressed(false) : null,
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: scale,
          duration: _scaleDuration,
          curve: _scaleCurve,
          child: AnimatedContainer(
            duration: widget.decorationDuration,
            curve: widget.decorationCurve,
            width: widget.width,
            height: widget.height,
            padding: widget.padding,
            alignment: widget.alignment,
            decoration: BoxDecoration(
              color: !enabled
                  ? Colors.transparent
                  : (hovered || pressed
                        ? widget.hoverBackground
                        : widget.background),
              borderRadius: BorderRadius.circular(
                hovered ? widget.hoverRadius : widget.radius,
              ),
              border: Border.all(
                color: !enabled
                    ? _line
                    : (hovered ? widget.hoverBorderColor : widget.borderColor),
                width: widget.borderWidth,
              ),
            ),
            child: content,
          ),
        ),
      ),
    );
  }
}

class _AppTextField extends StatelessWidget {
  const _AppTextField({
    required this.controller,
    required this.hint,
    this.mono = false,
    this.autofocus = false,
  });

  final TextEditingController controller;
  final String hint;
  final bool mono;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    return SizedBox(
      height: 46,
      child: TextField(
        controller: controller,
        autofocus: autofocus,
        cursorColor: _white,
        cursorWidth: 1,
        textAlignVertical: TextAlignVertical.center,
        style: TextStyle(
          color: _white,
          fontSize: 13,
          fontFamily: mono ? _monoFamily : _fontFamily,
        ),
        decoration: InputDecoration(
          isDense: true,
          hintText: hint,
          hintStyle: TextStyle(
            color: _muted,
            fontSize: 12,
            fontFamily: mono ? _monoFamily : _fontFamily,
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 12,
          ),
          border: _outline(_line),
          enabledBorder: _outline(_line),
          focusedBorder: _outline(_white),
        ),
      ),
    );
  }
}

class _DialogLabel extends StatelessWidget {
  const _DialogLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    _ThemeScope.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          color: _muted,
          fontSize: 11,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}
