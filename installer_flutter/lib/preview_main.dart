import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import 'installer_shell.dart';
import 'l10n.dart';
import 'theme.dart';

// Этот файл нужен только для дизайн-проверки: он рисует состояние окна
// и сохраняет PNG через RepaintBoundary. В релизный установщик не входит.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    _PreviewApp(
      state: Platform.environment['OBHODFOT_PREVIEW'] ?? 'settings',
      outPath: Platform.environment['OBHODFOT_SHOT'],
    ),
  );
}

class _PreviewApp extends StatefulWidget {
  const _PreviewApp({required this.state, required this.outPath});

  final String state;
  final String? outPath;

  @override
  State<_PreviewApp> createState() => _PreviewAppState();
}

class _PreviewAppState extends State<_PreviewApp> {
  final GlobalKey _key = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Future<void>.delayed(const Duration(milliseconds: 900));
      final boundary =
          _key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      final out = widget.outPath;
      if (boundary != null && out != null) {
        final image = await boundary.toImage(pixelRatio: 2);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        if (data != null) {
          await File(out).writeAsBytes(data.buffer.asUint8List(), flush: true);
        }
      }
      exit(0);
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildInstallerTheme(),
      color: Colors.black,
      home: Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: RepaintBoundary(
            key: _key,
            child: SizedBox(
              width: kWindowWidth,
              height: kWindowHeight,
              child: _buildState(),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildState() {
    final progress = widget.state != 'settings';
    return InstallerShell(
      language: InstallerLanguage.en,
      onLanguageChanged: (_) {},
      versionLabel: 'v1.0',
      showProgress: progress,
      installDir: r'C:\Program Files\obhodfot',
      desktopShortcut: true,
      defenderExclusion: true,
      onDesktopChanged: (_) {},
      onDefenderChanged: (_) {},
      onBrowse: () {},
      onInstall: () {},
      onMinimize: () {},
      onClose: () {},
      onGithub: () {},
      progress: switch (widget.state) {
        'download' => 0.42,
        'extract' => 0.80,
        'done' => 1.0,
        'error' => 0.34,
        _ => 0,
      },
      status: switch (widget.state) {
        'download' => 'Скачивание с GitHub (12,4 / 20,6 МБ)...',
        'extract' => 'Распаковка файлов...',
        'done' => 'Установка завершена',
        'error' => 'Ошибка установки',
        _ => '',
      },
      done: widget.state == 'done',
      failed: widget.state == 'error',
      error: widget.state == 'error'
          ? 'Не удалось скачать сборку: проверьте подключение к GitHub и повторите попытку.'
          : null,
      warning: widget.state == 'done'
          ? 'Windows Defender: исключение не добавлено'
          : null,
      onLaunch: () {},
      onRetry: () {},
      onOpenFolder: widget.state == 'error' ? () {} : null,
    );
  }
}
