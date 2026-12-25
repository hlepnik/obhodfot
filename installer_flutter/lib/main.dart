import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:window_manager/window_manager.dart';

import 'installer_engine.dart';
import 'l10n.dart';
import 'installer_shell.dart';
import 'theme.dart';

Future<void> main(List<String> args) async {
  // Аргументы командной строки Flutter передаёт в main через список args
  // (windows/runner/main.cpp: set_dart_entrypoint_arguments).
  final launchArgs = InstallerArgs.parse(args);
  if (launchArgs.silent) {
    // Тихая установка без окна: --silent / /S, опционально --portable,
    // --dir=..., --no-shortcut, --no-defender, --launch.
    final code = await runSilentInstall(launchArgs);
    exit(code);
  }

  WidgetsFlutterBinding.ensureInitialized();
  await windowManager.ensureInitialized();

  const windowOptions = WindowOptions(
    size: Size(kWindowWidth, kWindowHeight),
    minimumSize: Size(kWindowWidth, kWindowHeight),
    maximumSize: Size(kWindowWidth, kWindowHeight),
    center: true,
    title: 'obhodfot setup',
    titleBarStyle: TitleBarStyle.hidden,
    backgroundColor: Colors.transparent,
  );

  await windowManager.waitUntilReadyToShow(windowOptions, () async {
    await windowManager.setAsFrameless();
    await windowManager.setResizable(false);
    await windowManager.center();
    await windowManager.show();
    await windowManager.focus();
    await windowManager.setPreventClose(true);
  });

  runApp(InstallerApp(launchArgs: launchArgs, rawArgs: args));
}

class InstallerApp extends StatelessWidget {
  const InstallerApp({
    super.key,
    this.launchArgs = const InstallerArgs(),
    this.rawArgs = const [],
  });

  final InstallerArgs launchArgs;
  final List<String> rawArgs;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'obhodfot setup',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      theme: buildInstallerTheme(),
      color: Colors.transparent,
      builder: (context, child) {
        return MediaQuery.withClampedTextScaling(
          minScaleFactor: 1,
          maxScaleFactor: 1,
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: InstallerScreen(launchArgs: launchArgs, rawArgs: rawArgs),
    );
  }
}

class InstallerScreen extends StatefulWidget {
  const InstallerScreen({
    super.key,
    this.launchArgs = const InstallerArgs(),
    this.rawArgs = const [],
  });

  final InstallerArgs launchArgs;
  final List<String> rawArgs;

  @override
  State<InstallerScreen> createState() => _InstallerScreenState();
}

class _InstallerScreenState extends State<InstallerScreen> with WindowListener {
  final InstallerEngine _engine = InstallerEngine();

  late final Future<AppRelease> _releaseFuture;
  late final Future<bool> _adminFuture;
  AppRelease? _release;

  String? _versionLabel;
  String _installDir = kDefaultInstallDir;
  bool _desktopShortcut = true;
  bool _defenderExclusion = true;

  bool _isAdmin = false;
  bool _isAdminKnown = false;
  bool _busy = false;
  bool _waitingForElevated = false;

  bool _showProgress = false;
  double _progress = 0;
  String _status = '';
  bool _done = false;
  bool _failed = false;
  String? _error;
  String? _warning;
  String? _installedExe;
  String? _installedDir;

  String? _formError;
  String? _formNote;
  InstallerLanguage _language = InstallerLanguage.en;

  @override
  void initState() {
    super.initState();
    final args = widget.launchArgs;
    if (args.portable) {
      _installDir = kDefaultPortableInstallDir;
    } else if (args.dir != null && args.dir!.trim().isNotEmpty) {
      _installDir = args.dir!.trim();
    }
    if (args.noShortcut) _desktopShortcut = false;
    if (args.noDefender) _defenderExclusion = false;
    windowManager.addListener(this);
    _engine.log('startup args: ${widget.rawArgs.join(' ')}');
    _releaseFuture = _loadRelease();
    _adminFuture = _loadAdmin();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_bootstrap());
    });
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    super.dispose();
  }

  @override
  void onWindowClose() async {
    if (_waitingForElevated) {
      return;
    }
    await windowManager.destroy();
  }

  Future<AppRelease> _loadRelease() async {
    try {
      final release = await _engine.resolveRelease();
      if (mounted) {
        setState(() {
          _release = release;
          _versionLabel = release.version;
        });
      }
      return release;
    } catch (e) {
      _engine.log('release load failed: $e');
      final fallback = AppRelease(
        version: tr('Актуальная сборка', 'Latest build'),
        source: 'main',
        url: kMainArchive,
      );
      if (mounted) {
        setState(() {
          _release = fallback;
          _versionLabel = fallback.version;
        });
      }
      return fallback;
    }
  }

  Future<bool> _loadAdmin() async {
    final value = await _engine.isAdmin();
    if (mounted) {
      setState(() {
        _isAdmin = value;
        _isAdminKnown = true;
      });
    }
    return value;
  }

  Future<void> _bootstrap() async {
    final admin = await _adminFuture;
    if (!mounted) return;

    if (admin) {
      final handoff = await _engine.consumeHandoff();
      if (handoff != null && mounted) {
        setState(() {
          _installDir = handoff.installDir;
          _desktopShortcut = handoff.desktopShortcut;
          _defenderExclusion = handoff.defenderExclusion;
          _busy = true;
          _showProgress = true;
          _progress = 0.01;
          _status = tr('Подготовка...', 'Preparing...');
          _formError = null;
          _formNote = null;
        });
        unawaited(_runInstall(handoff));
      }
    }
  }

  InstallerOptions get _options => InstallerOptions(
    installDir: _installDir.trim(),
    desktopShortcut: _desktopShortcut,
    defenderExclusion: _defenderExclusion,
    portable: widget.launchArgs.portable,
  );

  bool _validateOptions() {
    final dir = _installDir.trim().replaceAll(RegExp(r'[\\/]+$'), '');
    if (dir.isEmpty) {
      setState(
        () => _formError = tr(
          'Укажите папку установки',
          'Choose an install folder',
        ),
      );
      return false;
    }
    if (!p.isAbsolute(dir) || RegExp(r'^[a-zA-Z]:$').hasMatch(dir)) {
      setState(
        () => _formError = tr(
          'Нужен абсолютный путь, например C:\\Program Files\\obhodfot',
          'Enter an absolute path, e.g. C:\\Program Files\\obhodfot',
        ),
      );
      return false;
    }
    return true;
  }

  Future<void> _handleInstall() async {
    if (_busy) return;
    setState(() {
      _formError = null;
      _formNote = null;
    });
    if (!_validateOptions()) return;

    final options = _options;
    final admin = _isAdminKnown ? _isAdmin : await _adminFuture;
    if (!mounted) return;

    if (admin || options.portable) {
      await _runInstall(options);
    } else {
      await _requestElevation(options);
    }
  }

  Future<void> _requestElevation(InstallerOptions options) async {
    setState(() {
      _busy = true;
      _waitingForElevated = true;
      _formNote = tr(
        'Подтвердите запрос UAC в Windows',
        'Confirm the UAC prompt in Windows',
      );
    });

    ElevationResult result;
    try {
      result = await _engine.launchElevated(options);
    } catch (e) {
      _engine.log('launchElevated failed: $e');
      result = ElevationResult(
        error: tr(
          'Не удалось запросить права администратора',
          'Could not request administrator rights',
        ),
      );
    }
    if (!mounted) return;

    if (!result.started) {
      setState(() {
        _busy = false;
        _waitingForElevated = false;
        _formNote = null;
        _formError =
            result.error ??
            tr(
              'Не удалось получить права администратора',
              'Administrator rights were not granted',
            );
      });
      return;
    }

    setState(() {
      _formNote = tr(
        'Установщик запущен с правами администратора',
        'Installer restarted as administrator',
      );
    });

    try {
      await windowManager.hide();
    } catch (e) {
      _engine.log('hide failed: $e');
    }

    await _engine.waitForProcessExit(result.pid!);
    await windowManager.destroy();
  }

  Future<void> _runInstall(InstallerOptions options) async {
    setState(() {
      _busy = true;
      _showProgress = true;
      _progress = 0.01;
      _status = tr('Подготовка...', 'Preparing...');
      _done = false;
      _failed = false;
      _error = null;
      _warning = null;
      _installedExe = null;
      _installedDir = null;
      _formError = null;
      _formNote = null;
    });

    try {
      final release = _release ?? await _releaseFuture;
      final outcome = await _engine.install(
        options: options,
        release: release,
        onProgress: (value, status) {
          if (!mounted) return;
          setState(() {
            _progress = value.clamp(0.0, 1.0);
            _status = status;
          });
        },
      );

      if (!mounted) return;
      setState(() {
        _progress = 1;
        _status = tr('Установка завершена', 'Installation complete');
        _done = true;
        _failed = false;
        _busy = false;
        _installedExe = outcome.exePath;
        _installedDir = outcome.installDir;
        _warning = outcome.warning;
      });
    } catch (e) {
      _engine.log('install failed: $e');
      if (!mounted) return;
      setState(() {
        _progress = _progress.clamp(0.0, 0.98);
        _done = false;
        _failed = true;
        _busy = false;
        _installedDir = options.installDir;
        _error = e is InstallerException
            ? e.message
            : tr(
                'Не удалось установить obhodfot: $e',
                'Could not install obhodfot: $e',
              );
      });
    }
  }

  Future<void> _retry() async {
    if (_busy) return;
    await _runInstall(_options);
  }

  Future<void> _launch() async {
    final exe = _installedExe;
    if (exe == null || _busy) return;
    setState(() => _busy = true);
    try {
      await _engine.launchInstalled(exe);
      await Future<void>.delayed(const Duration(milliseconds: 250));
      await windowManager.destroy();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = tr(
          'Не удалось запустить obhodfot: $e',
          'Could not launch obhodfot: $e',
        );
        _failed = true;
        _done = false;
      });
    }
  }

  Future<void> _browse() async {
    if (_busy) return;
    setState(() {
      _formError = null;
      _formNote = null;
    });
    try {
      final selected = await _engine.pickFolder(_installDir);
      if (selected != null && selected.isNotEmpty && mounted) {
        setState(() => _installDir = selected);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _formError = e is InstallerException
            ? e.message
            : tr(
                'Не удалось открыть выбор папки',
                'Could not open the folder picker',
              );
      });
    }
  }

  Future<void> _openFolder() async {
    final dir = _installedDir ?? _installDir;
    try {
      await _engine.openFolder(dir);
    } catch (e) {
      _engine.log('open folder failed: $e');
    }
  }

  Future<void> _openGithub() async {
    try {
      await _engine.openRepo();
    } catch (e) {
      _engine.log('open repo failed: $e');
    }
  }

  Future<void> _close() async {
    if (_waitingForElevated) return;
    await windowManager.destroy();
  }

  void _setLanguage(InstallerLanguage language) {
    if (_language == language) return;
    installerLanguage = language;
    setState(() => _language = language);
  }

  @override
  Widget build(BuildContext context) {
    final canOpenFolder =
        _installedDir != null && Directory(_installedDir!).existsSync();

    return Directionality(
      textDirection: _language.isRtl
          ? TextDirection.rtl
          : TextDirection.ltr,
      child: Material(
      color: Colors.transparent,
      child: InstallerShell(
        language: _language,
        onLanguageChanged: _setLanguage,
        versionLabel:
            _versionLabel ?? tr('Проверка версии...', 'Checking version...'),
        showProgress: _showProgress,
        installDir: _installDir,
        desktopShortcut: _desktopShortcut,
        defenderExclusion: _defenderExclusion,
        onDesktopChanged: (value) => setState(() => _desktopShortcut = value),
        onDefenderChanged: (value) =>
            setState(() => _defenderExclusion = value),
        onBrowse: _browse,
        onInstall: _handleInstall,
        onMinimize: () => windowManager.minimize(),
        onClose: _close,
        onGithub: _openGithub,
        formError: _formError,
        formNote: _formNote,
        busy: _busy,
        progress: _progress,
        status: _status,
        done: _done,
        failed: _failed,
        error: _error,
        warning: _warning,
        onLaunch: _launch,
        onRetry: _retry,
        onOpenFolder: canOpenFolder ? _openFolder : null,
      ),
      ),
    );
  }
}
