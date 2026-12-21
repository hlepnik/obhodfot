import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'l10n.dart';

// ---------------------------------------------------------------------------
// Константы проекта
// ---------------------------------------------------------------------------
const String kRepo = 'hlepnik/obhodfot';
const String kRepoUrl = 'https://github.com/$kRepo';
const String kApiLatest = 'https://api.github.com/repos/$kRepo/releases/latest';
const String kReleasesLatestUrl = 'https://github.com/$kRepo/releases/latest';
const String kMainArchive =
    'https://codeload.github.com/$kRepo/zip/refs/heads/main';
const String kDefaultInstallDir = r'C:\Program Files\obhodfot';
const String kUninstallRegKey =
    r'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\obhodfot';
const String kInstallMarker = '.obhodfot_install';
const String kPortableMarker = 'portable.flag';
const String kPortableDataDir = 'userdata';
const String kInstallerVersion = '1.7.0';

/// Папка установки портативной версии по умолчанию (не требует прав
/// администратора и не пишет в Program Files).
String get kDefaultPortableInstallDir {
  final base =
      Platform.environment['LOCALAPPDATA'] ??
      Platform.environment['APPDATA'] ??
      Platform.environment['USERPROFILE'] ??
      Directory.current.path;
  return p.join(base, 'Programs', 'obhodfot');
}

// Зеркала GitHub для случаев, когда прямой доступ к release-assets
// недоступен (например, без VPN). Метаданные релиза запрашиваются только
// напрямую с GitHub (api.github.com, а при rate-limit — страница релиза
// github.com). Зеркало допустимо только для загрузки файла, SHA-256
// которого получен из доверенного ответа GitHub.
const List<String> kGitHubMirrors = [
  'https://gh-proxy.com/',
  'https://ghfast.top/',
  'https://ghproxy.net/',
];

// ---------------------------------------------------------------------------
// Модели
// ---------------------------------------------------------------------------
class InstallerOptions {
  const InstallerOptions({
    required this.installDir,
    this.desktopShortcut = true,
    this.defenderExclusion = true,
    this.portable = false,
  });

  final String installDir;
  final bool desktopShortcut;
  final bool defenderExclusion;

  /// Портативный режим: распаковать приложение и маркер portable.flag без
  /// установки в систему (реестр, автозапуск, ярлыки, деинсталлятор).
  final bool portable;

  Map<String, Object?> toJson() => {
    'installDir': installDir,
    'desktopShortcut': desktopShortcut,
    'defenderExclusion': defenderExclusion,
    'portable': portable,
  };

  factory InstallerOptions.fromJson(Map<String, dynamic> json) {
    return InstallerOptions(
      installDir: (json['installDir'] ?? kDefaultInstallDir).toString(),
      desktopShortcut: json['desktopShortcut'] != false,
      defenderExclusion: json['defenderExclusion'] != false,
      portable: json['portable'] == true,
    );
  }
}

/// Разобранные аргументы командной строки установщика.
///
/// Поддерживаются:
///   --silent, /S            тихая установка без окна (код возврата 0/1)
///   --portable, /P          портативный режим без установки в систему
///   --dir=PATH, /D=PATH     папка установки (также --dir PATH)
///   --no-shortcut           не создавать ярлык на рабочем столе
///   --no-defender           не добавлять исключение Windows Defender
///   --launch                запустить приложение после установки
///   --elevated, --request=… внутренние флаги перезапуска с правами админа
class InstallerArgs {
  const InstallerArgs({
    this.silent = false,
    this.portable = false,
    this.elevated = false,
    this.launchAfter = false,
    this.noShortcut = false,
    this.noDefender = false,
    this.dir,
    this.requestPath,
  });

  final bool silent;
  final bool portable;
  final bool elevated;
  final bool launchAfter;
  final bool noShortcut;
  final bool noDefender;
  final String? dir;
  final String? requestPath;

  static String _unquote(String value) {
    var v = value.trim();
    if (v.length >= 2 &&
        ((v.startsWith('"') && v.endsWith('"')) ||
            (v.startsWith("'") && v.endsWith("'")))) {
      v = v.substring(1, v.length - 1).trim();
    }
    return v;
  }

  static InstallerArgs parse(List<String> args) {
    var silent = false;
    var portable = false;
    var elevated = false;
    var launchAfter = false;
    var noShortcut = false;
    var noDefender = false;
    String? dir;
    String? requestPath;

    for (var i = 0; i < args.length; i++) {
      final raw = args[i].trim();
      final arg = raw.toLowerCase();
      if (arg == '--silent' || arg == '/s' || arg == '/silent') {
        silent = true;
      } else if (arg == '--portable' || arg == '/p' || arg == '/portable') {
        portable = true;
      } else if (arg == '--elevated') {
        elevated = true;
      } else if (arg == '--launch') {
        launchAfter = true;
      } else if (arg == '--no-shortcut') {
        noShortcut = true;
      } else if (arg == '--no-defender') {
        noDefender = true;
      } else if (arg.startsWith('--dir=')) {
        dir = _unquote(raw.substring('--dir='.length));
      } else if (arg.startsWith('/d=')) {
        dir = _unquote(raw.substring('/d='.length));
      } else if (arg.startsWith('--request=')) {
        requestPath = _unquote(raw.substring('--request='.length));
      } else if (arg == '--dir' || arg == '/d') {
        if (i + 1 < args.length) {
          i++;
          dir = _unquote(args[i]);
        }
      } else if (arg == '--request') {
        if (i + 1 < args.length) {
          i++;
          requestPath = _unquote(args[i]);
        }
      }
    }

    return InstallerArgs(
      silent: silent,
      portable: portable,
      elevated: elevated,
      launchAfter: launchAfter,
      noShortcut: noShortcut,
      noDefender: noDefender,
      dir: dir,
      requestPath: requestPath,
    );
  }

  String get installDir {
    final custom = (dir ?? '').trim();
    if (custom.isNotEmpty) return _unquote(custom);
    return portable ? kDefaultPortableInstallDir : kDefaultInstallDir;
  }

  InstallerOptions toOptions() => InstallerOptions(
    installDir: installDir,
    desktopShortcut: !noShortcut,
    defenderExclusion: !noDefender,
    portable: portable,
  );
}

/// Результат тихой установки (передаётся от elevated-процесса родителю).
class InstallerResult {
  const InstallerResult({required this.ok, this.error});

  final bool ok;
  final String? error;
}

class AppRelease {
  const AppRelease({
    required this.version,
    required this.source,
    this.tag = '',
    this.url,
    this.size,
    this.sha256,
    this.htmlUrl = kRepoUrl,
  });

  final String version;
  final String source; // latest | main | local
  final String tag;
  final String? url;
  final int? size;
  final String? sha256;
  final String htmlUrl;

  bool get isFallback => source != 'latest';
}

class InstallOutcome {
  const InstallOutcome({
    required this.exePath,
    required this.installDir,
    this.warning,
  });

  final String exePath;
  final String installDir;
  final String? warning;
}

class InstallerException implements Exception {
  const InstallerException(this.message);

  final String message;

  @override
  String toString() => message;
}

class ElevationResult {
  const ElevationResult({this.pid, this.error});

  final int? pid;
  final String? error;

  bool get started => pid != null;
}

// ---------------------------------------------------------------------------
// Движок установки
// ---------------------------------------------------------------------------
class InstallerEngine {
  InstallerEngine({String? logPath, this.loadUninstaller})
    : logFile = File(
        logPath ?? p.join(Directory.systemTemp.path, 'obhodfot-setup.log'),
      );

  final File logFile;
  final Future<Uint8List> Function()? loadUninstaller;

  void log(String message) {
    try {
      logFile.writeAsStringSync(
        '${DateTime.now().toIso8601String()} $message\n',
        mode: FileMode.append,
        flush: true,
      );
    } catch (_) {
      // Логирование не должно ломать установку.
    }
  }

  // -------------------------------------------------------------------------
  // PowerShell
  // -------------------------------------------------------------------------
  Future<ProcessResult> _powershell(
    String script, {
    Duration timeout = const Duration(seconds: 40),
  }) {
    final wrapped =
        r'''
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
$OutputEncoding = [Console]::OutputEncoding
''' +
        script;
    final encoded = base64Encode(_utf16Le(wrapped));
    return Process.run(
      'powershell.exe',
      [
        '-NoLogo',
        '-NoProfile',
        '-NonInteractive',
        '-ExecutionPolicy',
        'Bypass',
        '-STA',
        '-WindowStyle',
        'Hidden',
        '-EncodedCommand',
        encoded,
      ],
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    ).timeout(timeout);
  }

  static List<int> _utf16Le(String value) {
    final bytes = <int>[];
    for (final unit in value.codeUnits) {
      bytes.add(unit & 0xFF);
      bytes.add((unit >> 8) & 0xFF);
    }
    return bytes;
  }

  static String _psQuote(String value) => "'${value.replaceAll("'", "''")}'";

  Future<bool> isAdmin() async {
    try {
      final result = await _powershell(r'''
$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if ($principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
  Write-Output 'ADMIN'
} else {
  Write-Output 'USER'
}
''', timeout: const Duration(seconds: 20));
      final value = result.stdout.toString().toUpperCase();
      return value.contains('ADMIN');
    } catch (e) {
      log('admin check failed: $e');
      return false;
    }
  }

  // -------------------------------------------------------------------------
  // GitHub
  // -------------------------------------------------------------------------
  /// Возвращает прямой URL и резервные зеркала для ссылок GitHub.
  static List<String> mirrorCandidates(String url) {
    final result = <String>[url];
    final uri = Uri.tryParse(url);
    if (uri == null) return result;
    final host = uri.host.toLowerCase();
    if (host == 'github.com' ||
        host == 'raw.githubusercontent.com' ||
        host == 'codeload.github.com') {
      for (final mirror in kGitHubMirrors) {
        result.add('$mirror$url');
      }
    }
    return result;
  }

  Future<Map<String, dynamic>?> _fetchReleaseJson() async {
    // Метаданные релиза — только напрямую с api.github.com.
    for (final endpoint in <String>[kApiLatest]) {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 8)
        ..userAgent = 'obhodfot-setup/1.7'
        ..findProxy = ((_) => 'DIRECT');
      try {
        final request = await client
            .getUrl(Uri.parse(endpoint))
            .timeout(const Duration(seconds: 10));
        request.headers.set(
          HttpHeaders.acceptHeader,
          'application/vnd.github+json',
        );
        final response = await request.close().timeout(
          const Duration(seconds: 12),
        );
        final body = await response
            .transform(utf8.decoder)
            .join()
            .timeout(const Duration(seconds: 12));

        if (response.statusCode == 200) {
          final decoded = jsonDecode(body);
          if (decoded is Map) {
            log('release API: $endpoint');
            return Map<String, dynamic>.from(decoded);
          }
          log('release API invalid JSON from $endpoint');
        } else {
          log('release API $endpoint: HTTP ${response.statusCode}');
        }
      } catch (e) {
        log('release API $endpoint error: $e');
      } finally {
        client.close(force: true);
      }
    }
    return null;
  }

  /// Резервный источник метаданных релиза: страница GitHub без API.
  /// Нужен, потому что анонимный api.github.com ограничен 60 запросами в
  /// час на IP и часто отвечает 403 (особенно при общем NAT). Страница
  /// релиза github.com отдаёт те же данные: тег из редиректа
  /// /releases/latest и список ассетов с SHA-256 на expanded_assets.
  Future<Map<String, dynamic>?> _fetchReleaseHtml() async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8)
      ..userAgent = 'obhodfot-setup/1.7'
      ..findProxy = ((_) => 'DIRECT');
    try {
      final request = await client
          .getUrl(Uri.parse(kReleasesLatestUrl))
          .timeout(const Duration(seconds: 10));
      request.headers.set(HttpHeaders.acceptHeader, 'text/html');
      final response = await request.close().timeout(
        const Duration(seconds: 12),
      );
      await response.drain<void>().timeout(const Duration(seconds: 12));
      if (response.statusCode != 200) {
        log('release page: HTTP ${response.statusCode}');
        return null;
      }

      final tag = _extractTagFromRedirects(response.redirects);
      if (tag == null) {
        log('release page: no release tag in redirects');
        return null;
      }

      final assetsUri = Uri.parse(
        'https://github.com/$kRepo/releases/expanded_assets/'
        '${Uri.encodeComponent(tag)}',
      );
      final assetsRequest = await client
          .getUrl(assetsUri)
          .timeout(const Duration(seconds: 10));
      assetsRequest.headers.set(HttpHeaders.acceptHeader, 'text/html');
      final assetsResponse = await assetsRequest.close().timeout(
        const Duration(seconds: 12),
      );
      final body = await assetsResponse
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 12));
      if (assetsResponse.statusCode != 200) {
        log('release assets page: HTTP ${assetsResponse.statusCode}');
        return null;
      }
      final assets = parseExpandedAssetsHtml(body, tag);
      if (assets.any((asset) => _parseSha256(asset['digest']) == null)) {
        final sums = await _fetchSha256Sums(client, tag);
        for (final asset in assets) {
          if (_parseSha256(asset['digest']) != null) continue;
          final hash = sums[(asset['name'] ?? '').toString()];
          if (hash != null) {
            asset['digest'] = 'sha256:$hash';
          }
        }
      }
      log('release page: $tag, assets=${assets.length}');
      return <String, dynamic>{
        'tag_name': tag,
        'html_url': 'https://github.com/$kRepo/releases/tag/$tag',
        'assets': assets,
      };
    } catch (e) {
      log('release page error: $e');
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static String? _extractTagFromRedirects(List<RedirectInfo> redirects) {
    for (final redirect in redirects.reversed) {
      final uri = Uri.tryParse(redirect.location.toString().trim());
      if (uri == null || uri.host.toLowerCase() != 'github.com') continue;
      final segments = uri.pathSegments
          .where((segment) => segment.isNotEmpty)
          .toList();
      final repoParts = kRepo.split('/');
      if (segments.length < 5) continue;
      if (segments[0] != repoParts[0] || segments[1] != repoParts[1]) continue;
      if (segments[2] != 'releases' || segments[3] != 'tag') continue;
      final tag = segments[4];
      if (_validReleaseTag(tag)) return tag;
    }
    return null;
  }

  static Map<String, String> parseSha256Sums(String text) {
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

  Future<Map<String, String>> _fetchSha256Sums(
    HttpClient client,
    String tag,
  ) async {
    try {
      final uri = Uri.parse(
        'https://github.com/$kRepo/releases/download/'
        '${Uri.encodeComponent(tag)}/SHA256SUMS.txt',
      );
      final request = await client
          .getUrl(uri)
          .timeout(const Duration(seconds: 10));
      request.headers.set(HttpHeaders.acceptHeader, '*/*');
      final response = await request.close().timeout(
        const Duration(seconds: 12),
      );
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 12));
      if (response.statusCode != 200) {
        log('SHA256SUMS.txt: HTTP ${response.statusCode}');
        return const {};
      }
      final sums = parseSha256Sums(body);
      log('SHA256SUMS.txt: ${sums.length} entries');
      return sums;
    } catch (e) {
      log('SHA256SUMS.txt error: $e');
      return const {};
    }
  }

  static bool _validReleaseTag(String tag) {
    return RegExp(r'^[A-Za-z0-9][A-Za-z0-9._+-]{0,63}$').hasMatch(tag);
  }

  /// Разбирает HTML страницы `expanded_assets/<tag>` в список ассетов с
  /// полями name / browser_download_url / size / digest (как у GitHub API).
  static List<Map<String, dynamic>> parseExpandedAssetsHtml(
    String html,
    String tag,
  ) {
    if (!_validReleaseTag(tag)) return const [];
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
      if (uri == null || !_validReleaseAssetUrl(uri.toString())) continue;
      final segments = uri.pathSegments
          .where((segment) => segment.isNotEmpty)
          .toList();
      // /<owner>/<repo>/releases/download/<tag>/<name>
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

  Future<AppRelease> resolveRelease() async {
    // 1) api.github.com, 2) при 403/rate-limit — страница релиза github.com.
    // Оба источника — официальный GitHub, сторонние прокси для метаданных
    // не используются.
    final data = await _fetchReleaseJson() ?? await _fetchReleaseHtml();
    if (data != null) {
      final tag = (data['tag_name'] ?? '').toString().trim();
      final htmlUrl = (data['html_url'] ?? kRepoUrl).toString();
      final assets = (data['assets'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();

      final zips = assets.where((asset) {
        return (asset['name'] ?? '').toString().toLowerCase().endsWith('.zip');
      }).toList();

      zips.sort((a, b) => _assetScore(b).compareTo(_assetScore(a)));

      if (zips.isNotEmpty) {
        for (final asset in zips) {
          final url = (asset['browser_download_url'] ?? '').toString().trim();
          final name = (asset['name'] ?? '').toString().trim();
          final size = (asset['size'] as num?)?.toInt();
          if (name.isEmpty || !_validReleaseAssetUrl(url)) {
            continue;
          }
          if (size != null &&
              (size < 1024 * 1024 || size > 300 * 1024 * 1024)) {
            continue;
          }
          // Без SHA-256 из доверенного ответа GitHub ассет не принимаем.
          final sha256 = _parseSha256(asset['digest']);
          if (sha256 == null) {
            log('skip asset without sha256: $name');
            continue;
          }
          final release = AppRelease(
            version: _versionLabel(tag),
            tag: tag,
            source: 'latest',
            url: url,
            size: size,
            sha256: sha256,
            htmlUrl: htmlUrl,
          );
          log(
            'release: ${release.version} $name '
            '${release.size} bytes sha256=${release.sha256 ?? '-'}',
          );
          return release;
        }
      }
      log('release has no valid .zip asset, falling back to main');
    }

    final local = _findLocalPayload();
    if (local != null) {
      log('local payload: ${local.path}');
      return AppRelease(
        version: tr('Актуальная сборка', 'Latest build'),
        source: 'local',
        url: local.uri.toString(),
        size: local.lengthSync(),
      );
    }

    log('fallback archive: $kMainArchive');
    return AppRelease(
      version: tr('Актуальная сборка', 'Latest build'),
      source: 'main',
      url: kMainArchive,
    );
  }

  static String? _parseSha256(Object? digest) {
    final value = (digest ?? '').toString().trim();
    const prefix = 'sha256:';
    if (value.toLowerCase().startsWith(prefix)) {
      final hash = value.substring(prefix.length).trim().toLowerCase();
      if (RegExp(r'^[0-9a-f]{64}$').hasMatch(hash)) return hash;
    }
    return null;
  }

  static int _assetScore(Map<String, dynamic> asset) {
    final name = (asset['name'] ?? '').toString().toLowerCase();
    var score = 0;
    if (name.contains('windows')) score += 20;
    if (name.contains('win64') || name.contains('x64')) score += 10;
    if (name.contains('setup') ||
        name.contains('installer') ||
        name.contains('portable')) {
      score -= 5;
    }
    return score;
  }

  static String _versionLabel(String tag) {
    final value = tag.trim();
    if (value.isEmpty) return tr('Актуальная сборка', 'Latest build');
    return value.toLowerCase().startsWith('v') ? value : 'v$value';
  }

  static bool _validReleaseAssetUrl(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null || uri.scheme != 'https') return false;
    if (uri.host.toLowerCase() != 'github.com') return false;
    return uri.path.startsWith('/$kRepo/releases/download/');
  }

  static bool _allowedDownloadHost(String host) {
    final lower = host.toLowerCase();
    return lower == 'github.com' ||
        lower == 'codeload.github.com' ||
        lower == 'objects.githubusercontent.com' ||
        lower == 'release-assets.githubusercontent.com' ||
        lower == 'gh-proxy.com' ||
        lower == 'ghfast.top' ||
        lower == 'ghproxy.net' ||
        lower.endsWith('.githubusercontent.com') ||
        lower.endsWith('.github.com');
  }

  File? _findLocalPayload() {
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final candidates = [
      p.join(exeDir, 'payload.zip'),
      p.join(exeDir, 'obhodfot.zip'),
      p.join(Directory.current.path, 'payload.zip'),
      p.join(Directory.current.path, 'obhodfot.zip'),
    ];
    for (final path in candidates) {
      final file = File(path);
      if (file.existsSync() && file.lengthSync() > 1024) {
        return file;
      }
    }
    return null;
  }

  // -------------------------------------------------------------------------
  // Выбор папки
  // -------------------------------------------------------------------------
  Future<String?> pickFolder(String initialPath) async {
    final escaped = _psQuote(initialPath);
    final script =
        r'''
Add-Type -AssemblyName System.Windows.Forms
[System.Windows.Forms.Application]::EnableVisualStyles()
$dialog = New-Object System.Windows.Forms.FolderBrowserDialog
$dialog.Description = __DESCRIPTION__
$dialog.ShowNewFolderButton = $true
$initial = __INITIAL__
if ($initial -and (Test-Path -LiteralPath $initial)) {
  $dialog.SelectedPath = $initial
}
if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
  [Console]::Out.Write($dialog.SelectedPath)
}
'''
            .replaceAll('__INITIAL__', escaped)
            .replaceAll(
              '__DESCRIPTION__',
              _psQuote(
                tr(
                  'Выберите папку для установки obhodfot',
                  'Select the obhodfot installation folder',
                ),
              ),
            );

    try {
      final result = await _powershell(
        script,
        timeout: const Duration(minutes: 10),
      );
      final value = result.stdout.toString().trim();
      return value.isEmpty ? null : value;
    } catch (e) {
      log('folder picker failed: $e');
      throw InstallerException(
        tr(
          'Не удалось открыть выбор папки',
          'Could not open the folder picker',
        ),
      );
    }
  }

  // -------------------------------------------------------------------------
  // Установка
  // -------------------------------------------------------------------------
  Future<InstallOutcome> install({
    required InstallerOptions options,
    required void Function(double value, String status) onProgress,
    AppRelease? release,
    bool checkAdmin = true,
  }) async {
    final installDir = _normalizeInstallDir(options.installDir);
    if (installDir == null) {
      throw InstallerException(
        tr(
          'Укажите корректный абсолютный путь для установки',
          'Enter a valid absolute installation path',
        ),
      );
    }

    if (checkAdmin && !options.portable && !await isAdmin()) {
      throw InstallerException(
        tr(
          'Для установки нужны права администратора',
          'Administrator rights are required for installation',
        ),
      );
    }

    onProgress(
      0.02,
      tr('Завершение старых процессов...', 'Stopping running processes...'),
    );
    await _killOldProcesses();
    onProgress(
      0.05,
      tr('Проверка обновлений GitHub...', 'Checking GitHub releases...'),
    );

    final rel = release ?? await resolveRelease();
    final tempDir = await Directory.systemTemp.createTemp('obhodfot-setup-dl-');

    try {
      final expectedTotal = rel.size;
      File archiveFile;

      if (rel.source == 'local') {
        final uri = Uri.tryParse(rel.url ?? '');
        if (uri == null) {
          throw InstallerException(
            tr('Локальная сборка не найдена', 'Local build not found'),
          );
        }
        archiveFile = File(uri.toFilePath());
        if (!await archiveFile.exists()) {
          throw InstallerException(
            tr('Локальная сборка не найдена', 'Local build not found'),
          );
        }
        onProgress(
          0.16,
          tr('Подготовка локальной сборки...', 'Preparing local build...'),
        );
      } else {
        onProgress(
          0.08,
          tr('Скачивание с GitHub...', 'Downloading from GitHub...'),
        );
        archiveFile = await _download(
          Uri.parse(rel.url!),
          tempDir,
          expectedTotal: expectedTotal,
          expectedSha256: rel.sha256,
          onProgress: (received, total) {
            final knownTotal = total;
            final fraction = (knownTotal != null && knownTotal > 0)
                ? (received / knownTotal).clamp(0.0, 1.0)
                : (received / (12 * 1024 * 1024)).clamp(0.0, 0.94);
            onProgress(
              0.08 + 0.64 * fraction,
              _downloadStatus(received, knownTotal),
            );
          },
        );
      }

      onProgress(0.74, tr('Распаковка файлов...', 'Extracting files...'));
      final directory = Directory(installDir);
      try {
        await directory.create(recursive: true);
      } catch (e) {
        throw InstallerException(
          tr(
            'Не удалось создать папку установки: $e',
            'Could not create the install folder: $e',
          ),
        );
      }

      final extracted = await extractZip(
        archiveFile,
        installDir,
        onProgress: (done, total) {
          final fraction = total > 0 ? done / total : 1.0;
          onProgress(
            0.74 + 0.12 * fraction.clamp(0.0, 1.0),
            tr('Распаковка файлов...', 'Extracting files...'),
          );
        },
      );

      String? exeRelative;
      for (final relative in extracted) {
        if (p.basename(relative).toLowerCase() == 'obhodfot.exe') {
          exeRelative = relative;
          break;
        }
      }
      if (exeRelative == null) {
        if (rel.source == 'main') {
          throw InstallerException(
            tr(
              'В архиве ветки main пока нет obhodfot.exe. '
                  'Опубликуйте релиз со сборкой приложения.',
              'The main branch archive does not contain obhodfot.exe yet. '
                  'Publish a release with the app build.',
            ),
          );
        }
        throw InstallerException(
          tr(
            'В загруженном архиве не найден obhodfot.exe',
            'obhodfot.exe was not found in the downloaded archive',
          ),
        );
      }

      final exePath = p.joinAll([installDir, ...exeRelative.split('/')]);
      if (!await File(exePath).exists()) {
        throw InstallerException(
          tr(
            'Не удалось распаковать obhodfot.exe',
            'Could not extract obhodfot.exe',
          ),
        );
      }

      final warnings = <String>[];
      final exeDir = File(exePath).parent.path;
      final portableMarker = File(p.join(exeDir, kPortableMarker));

      if (options.portable) {
        // Портативный режим: только файлы приложения, маркер portable.flag
        // и userdata\ui.json. Никаких реестров, автозапуска и ярлыков.
        try {
          await portableMarker.writeAsString(
            'obhodfot portable\n',
            flush: true,
          );
        } catch (e) {
          throw InstallerException(
            tr(
              'Не удалось включить портативный режим: $e',
              'Could not enable portable mode: $e',
            ),
          );
        }
        await _saveUiLanguage(portableDir: exeDir);
        onProgress(0.96, tr('Портативный режим...', 'Portable mode...'));
        onProgress(1.0, tr('Установка завершена', 'Installation complete'));
        log('installed portable: $exePath');
        return InstallOutcome(
          exePath: exePath,
          installDir: installDir,
          warning: warnings.isEmpty ? null : warnings.join('\n'),
        );
      }

      // Обычная установка: если в архиве был маркер портативного режима,
      // убираем его, чтобы приложение писало данные в %LOCALAPPDATA%.
      try {
        if (await portableMarker.exists()) {
          await portableMarker.delete();
        }
      } catch (e) {
        log('portable marker cleanup failed: $e');
      }

      try {
        await File(p.join(installDir, kInstallMarker))
            .writeAsString('obhodfot\n', flush: true);
      } catch (e) {
        log('marker write failed: $e');
      }

      await _saveUiLanguage();
      onProgress(
        0.86,
        tr('Установка деинсталлятора...', 'Installing uninstaller...'),
      );
      final uninstallerOk = await _installUninstaller(installDir);
      if (!uninstallerOk) {
        warnings.add(
          tr('Деинсталлятор не установлен', 'Uninstaller was not installed'),
        );
      }

      if (options.defenderExclusion) {
        onProgress(
          0.88,
          tr(
            'Исключение Windows Defender...',
            'Adding Windows Defender exclusion...',
          ),
        );
        final ok = await _addDefenderExclusion(installDir);
        if (!ok) {
          warnings.add(
            tr(
              'Windows Defender: исключение не добавлено',
              'Windows Defender: exclusion was not added',
            ),
          );
        }
      } else {
        onProgress(0.90, tr('Подготовка...', 'Preparing...'));
      }

      if (options.desktopShortcut) {
        onProgress(0.93, tr('Настройка ярлыков...', 'Creating shortcuts...'));
        final ok = await _createDesktopShortcut(exePath, installDir);
        if (!ok) {
          warnings.add(
            tr(
              'Ярлык на рабочем столе не создан',
              'Desktop shortcut was not created',
            ),
          );
        }
      } else {
        onProgress(0.94, tr('Подготовка...', 'Preparing...'));
      }

      onProgress(
        0.97,
        tr('Регистрация приложения...', 'Registering the app...'),
      );
      final registered = await _registerUninstall(
        installDir,
        exePath,
        rel.version,
      );
      if (!registered) {
        warnings.add(
          tr('Запись в реестр не добавлена', 'Registry entry was not added'),
        );
      }

      onProgress(
        0.98,
        tr('Настройка автозапуска...', 'Setting up autostart...'),
      );
      final autostartReady = await _registerAutostart(installDir, exePath);
      if (!autostartReady) {
        warnings.add(
          tr(
            'Автозапуск ядра не настроен',
            'Core autostart was not configured',
          ),
        );
      }

      onProgress(1.0, tr('Установка завершена', 'Installation complete'));
      log('installed: $exePath');

      return InstallOutcome(
        exePath: exePath,
        installDir: installDir,
        warning: warnings.isEmpty ? null : warnings.join('\n'),
      );
    } finally {
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {}
    }
  }

  Future<void> _killOldProcesses() async {
    for (final name in const [
      'obhodfot.exe',
      'core.exe',
      'winws2.exe',
      'winws.exe',
    ]) {
      try {
        final result = await Process.run(
          'taskkill.exe',
          ['/F', '/T', '/IM', name],
          stdoutEncoding: systemEncoding,
          stderrEncoding: systemEncoding,
        );
        log('taskkill $name: ${result.exitCode}');
      } catch (e) {
        log('taskkill $name failed: $e');
      }
    }

    // Ждём фактического выхода процессов: иначе файлы ещё заняты.
    for (var attempt = 0; attempt < 20; attempt++) {
      if (!await _anyProcessRunning(const [
        'obhodfot.exe',
        'core.exe',
        'winws2.exe',
        'winws.exe',
      ])) {
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }

    // WinDivert — kernel-драйвер. После завершения winws2.exe служба может
    // остаться запущенной и держать WinDivert64.sys, из-за чего установка
    // падает с PathAccessException (errno 32). Останавливаем её принудительно.
    await _stopWinDivertDriver();
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }

  Future<bool> _anyProcessRunning(List<String> names) async {
    try {
      final result = await Process.run(
        'tasklist.exe',
        ['/NH', '/FO', 'CSV'],
        stdoutEncoding: systemEncoding,
        stderrEncoding: systemEncoding,
      );
      final output = result.stdout.toString().toLowerCase();
      for (final name in names) {
        if (output.contains('"${name.toLowerCase()}"')) {
          log('still running: $name');
          return true;
        }
      }
      return false;
    } catch (e) {
      log('tasklist check failed: $e');
      return false;
    }
  }

  Future<void> _stopWinDivertDriver() async {
    const script = r'''
$ErrorActionPreference = 'SilentlyContinue'
# WinDivert — kernel-драйвер, Get-Service его не показывает.
foreach ($n in @('WinDivert', 'WinDivert1.4', 'WinDivert1.3', 'WinDivert1.2')) {
  & sc.exe stop $n 2>$null | Out-Null
}
for ($i = 0; $i -lt 25; $i++) {
  $running = @(Get-CimInstance Win32_SystemDriver -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -like 'WinDivert*' -and $_.State -ne 'Stopped' })
  if ($running.Count -eq 0) { break }
  foreach ($d in $running) {
    & sc.exe stop $d.Name 2>$null | Out-Null
  }
  Start-Sleep -Milliseconds 200
}
foreach ($d in @(Get-CimInstance Win32_SystemDriver -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -like 'WinDivert*' })) {
  if ($d.State -eq 'Stopped') {
    # Возвращаем обычный запуск по требованию, чтобы приложение снова
    # могло поднять драйвер при следующем старте.
    & sc.exe config $d.Name start= demand 2>$null | Out-Null
  }
  Write-Output ($d.Name + '=' + $d.State)
}
''';
    try {
      final result = await _powershell(
        script,
        timeout: const Duration(seconds: 20),
      );
      final output = result.stdout.toString().trim();
      if (output.isNotEmpty) {
        log('windivert: $output');
      } else {
        log('windivert: not installed');
      }
    } catch (e) {
      log('windivert stop failed: $e');
    }
  }

  Future<File> _download(
    Uri uri,
    Directory tempDir, {
    int? expectedTotal,
    String? expectedSha256,
    required void Function(int received, int? total) onProgress,
  }) async {
    // Скачивать и запускать неподписанный/непроверенный файл без SHA-256
    // запрещено: контрольная сумма обязательна для любого сетевого ассета.
    if (expectedSha256 == null || expectedSha256.trim().isEmpty) {
      throw InstallerException(
        tr(
          'У файла обновления нет SHA-256 — загрузка запрещена',
          'The update file has no SHA-256 — download is blocked',
        ),
      );
    }
    final expectedHash = expectedSha256.trim().toLowerCase();
    final candidates = mirrorCandidates(uri.toString());
    Object? lastError;

    for (var index = 0; index < candidates.length; index++) {
      final candidate = candidates[index];
      final file = File(p.join(tempDir.path, 'obhodfot-latest-$index.zip'));
      try {
        await _downloadOnce(
          Uri.parse(candidate),
          file,
          expectedTotal: expectedTotal,
          onProgress: onProgress,
        );

        final actual = await sha256File(file);
        if (actual.toLowerCase() != expectedHash) {
          throw InstallerException(
            tr(
              'Контрольная сумма архива не совпала',
              'Archive checksum mismatch',
            ),
          );
        }
        log('sha256 ok: $actual');
        log('downloaded from: $candidate');
        return file;
      } catch (e) {
        lastError = e;
        log('download $candidate failed: $e');
        try {
          if (await file.exists()) await file.delete();
        } catch (_) {}
      }
    }
    if (lastError is InstallerException) throw lastError;
    throw InstallerException(
      tr(
        'Не удалось скачать сборку: $lastError',
        'Could not download the build: $lastError',
      ),
    );
  }

  static Future<String> sha256File(File file) async {
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString();
  }

  Future<void> _downloadOnce(
    Uri uri,
    File file, {
    int? expectedTotal,
    required void Function(int received, int? total) onProgress,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12)
      ..userAgent = 'obhodfot-setup/1.7'
      ..autoUncompress = false
      // Не зависим от системного прокси/VPN: прямое подключение, а при
      // недоступности сработают зеркала из kGitHubMirrors.
      ..findProxy = ((_) => 'DIRECT');
    IOSink? sink;

    try {
      if (await file.exists()) await file.delete();
      final request = await client
          .getUrl(uri)
          .timeout(const Duration(seconds: 15));
      request.headers.set(HttpHeaders.acceptHeader, '*/*');
      request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
      final response = await request.close().timeout(
        const Duration(seconds: 20),
      );
      for (final redirect in response.redirects) {
        final location = redirect.location;
        if (location.hasScheme &&
            (location.scheme != 'https' ||
                !_allowedDownloadHost(location.host))) {
          throw InstallerException(
            tr('Недопустимый адрес загрузки', 'Invalid download host'),
          );
        }
      }
      if (response.statusCode != HttpStatus.ok) {
        throw InstallerException(
          tr(
            'Сервер загрузки ответил ${response.statusCode}',
            'Download server returned ${response.statusCode}',
          ),
        );
      }

      const maxBytes = 300 * 1024 * 1024;
      final reportedLength = response.contentLength;
      if (reportedLength > maxBytes) {
        throw InstallerException(
          tr('Файл загрузки слишком большой', 'Download file is too large'),
        );
      }
      final total = reportedLength > 0 ? reportedLength : expectedTotal;

      sink = file.openWrite();
      var received = 0;
      var lastUpdate = DateTime.now();

      await for (final chunk in response.timeout(const Duration(seconds: 45))) {
        received += chunk.length;
        if (received > maxBytes) {
          throw InstallerException(
            tr('Файл загрузки слишком большой', 'Download file is too large'),
          );
        }
        sink.add(chunk);
        final now = DateTime.now();
        if (now.difference(lastUpdate).inMilliseconds >= 90) {
          lastUpdate = now;
          onProgress(received, total);
        }
      }

      await sink.flush();
      await sink.close();
      sink = null;

      if (received == 0) {
        throw InstallerException(
          tr('GitHub вернул пустой архив', 'GitHub returned an empty archive'),
        );
      }
      if ((reportedLength > 0 && received < reportedLength) ||
          (expectedTotal != null &&
              expectedTotal > 0 &&
              received != expectedTotal)) {
        throw InstallerException(
          tr('Загрузка архива прервалась', 'Archive download was interrupted'),
        );
      }

      onProgress(received, total);
      log('downloaded $received bytes to ${file.path}');
    } catch (e) {
      try {
        await sink?.close();
      } catch (_) {}
      try {
        if (await file.exists()) await file.delete();
      } catch (_) {}
      if (e is InstallerException) rethrow;
      throw InstallerException(
        tr('Не удалось скачать сборку: $e', 'Could not download the build: $e'),
      );
    } finally {
      client.close(force: true);
    }
  }

  static String formatMegabytes(int bytes) {
    final text = (bytes / (1024 * 1024)).toStringAsFixed(1);
    return installerLanguage == InstallerLanguage.ru
        ? text.replaceAll('.', ',')
        : text;
  }

  static String _downloadStatus(int received, int? total) {
    if (total != null && total > 0) {
      return tr(
        'Скачивание с GitHub '
            '(${formatMegabytes(received)} / ${formatMegabytes(total)} МБ)...',
        'Downloading from GitHub '
            '(${formatMegabytes(received)} / ${formatMegabytes(total)} MB)...',
      );
    }
    return tr(
      'Скачивание с GitHub (${formatMegabytes(received)} МБ)...',
      'Downloading from GitHub (${formatMegabytes(received)} MB)...',
    );
  }

  static String? _normalizeInstallDir(String input) {
    var value = input.trim();
    if (value.length >= 2 &&
        ((value.startsWith('"') && value.endsWith('"')) ||
            (value.startsWith("'") && value.endsWith("'")))) {
      value = value.substring(1, value.length - 1).trim();
    }
    value = value.replaceAll(RegExp(r'[\\/]+$'), '');
    if (value.isEmpty || !p.isAbsolute(value)) return null;
    if (RegExp(r'^[a-zA-Z]:$').hasMatch(value)) return null;
    if (value.contains('"')) return null;
    return p.normalize(value);
  }

  // -------------------------------------------------------------------------
  // Распаковка zip
  // -------------------------------------------------------------------------
  Future<List<String>> extractZip(
    File zipFile,
    String destination, {
    void Function(int done, int total)? onProgress,
  }) async {
    final bytes = await zipFile.readAsBytes();
    final archive = ZipDecoder().decodeBytes(bytes, verify: true);

    final fileNames = <ArchiveFile, String>{};
    for (final entry in archive) {
      if (entry.isDirectory || entry.isSymbolicLink) continue;
      final clean = cleanZipName(entry.name);
      if (clean.isNotEmpty) fileNames[entry] = clean;
    }

    // Защита от zip-бомб: ограничиваем число файлов и распакованный объём.
    const int maxFiles = 4000;
    const int maxFileBytes = 300 * 1024 * 1024;
    const int maxTotalBytes = 512 * 1024 * 1024;
    if (fileNames.length > maxFiles) {
      throw InstallerException(
        tr(
          'В архиве слишком много файлов',
          'The archive contains too many files',
        ),
      );
    }
    var declaredTotal = 0;
    for (final entry in fileNames.keys) {
      if (entry.size < 0 || entry.size > maxFileBytes) {
        throw InstallerException(
          tr(
            'Файл в архиве слишком большой',
            'A file in the archive is too large',
          ),
        );
      }
      declaredTotal += entry.size;
      if (declaredTotal > maxTotalBytes) {
        throw InstallerException(
          tr('Архив слишком большой', 'The archive is too large'),
        );
      }
    }

    var prefix = '';
    if (fileNames.isNotEmpty) {
      final values = fileNames.values.toList();
      final first = values.first.split('/').first;
      if (first.isNotEmpty &&
          values.every(
            (name) => name.contains('/') && name.split('/').first == first,
          )) {
        prefix = '$first/';
      }
    }

    final extracted = <String>[];
    var done = 0;
    var extractedTotal = 0;
    final total = fileNames.length;

    for (final entry in archive) {
      if (entry.isSymbolicLink) continue;
      final clean = cleanZipName(entry.name);
      if (clean.isEmpty) continue;

      var relative = clean;
      if (prefix.isNotEmpty) {
        if (!relative.startsWith(prefix)) continue;
        relative = relative.substring(prefix.length);
      }
      if (relative.isEmpty) continue;

      final segments = relative.split('/');
      final target = p.joinAll([destination, ...segments]);

      if (entry.isDirectory) {
        await Directory(target).create(recursive: true);
        continue;
      }

      await File(target).parent.create(recursive: true);
      final data = entry.readBytes() ?? Uint8List(0);
      if (data.length > maxFileBytes) {
        throw InstallerException(
          tr(
            'Файл в архиве слишком большой',
            'A file in the archive is too large',
          ),
        );
      }
      extractedTotal += data.length;
      if (extractedTotal > maxTotalBytes) {
        throw InstallerException(
          tr('Архив слишком большой', 'The archive is too large'),
        );
      }
      try {
        await _writeExtractedFile(File(target), data, relative);
      } on FileSystemException catch (e) {
        log('extract failed $relative: $e');
        throw InstallerException(
          tr(
            'Файл занят другим процессом: $relative. '
                'Закройте obhodfot и повторите установку.',
            'The file is in use by another process: $relative. '
                'Close obhodfot and retry the installation.',
          ),
        );
      }
      entry.clear();
      extracted.add(relative);
      done++;
      if (done % 3 == 0) {
        onProgress?.call(done, total);
        await Future<void>.delayed(Duration.zero);
      }
    }

    onProgress?.call(total, total);
    return extracted;
  }

  Future<void> _writeExtractedFile(
    File target,
    Uint8List data,
    String relative,
  ) async {
    // Не перезаписываем идентичные файлы. Это важно для WinDivert64.sys и
    // других файлов, которые могут быть залочены драйвером или антивирусом:
    // если содержимое не изменилось, файл можно оставить как есть.
    if (await target.exists()) {
      try {
        if (await target.length() == data.length) {
          final existing = await target.readAsBytes();
          if (_sameBytes(existing, data)) {
            log('unchanged: $relative');
            return;
          }
        }
      } catch (e) {
        log('compare failed $relative: $e');
      }
    }

    final temp = File(
      p.join(
        target.parent.path,
        '.${p.basename(target.path)}.obhodfot-new-$pid-'
        '${DateTime.now().microsecondsSinceEpoch}',
      ),
    );
    FileSystemException? lastError;
    for (var attempt = 0; attempt < 15; attempt++) {
      try {
        await temp.writeAsBytes(data, flush: true);
        if (await target.exists()) {
          try {
            await target.delete();
          } on FileSystemException {
            if (await target.exists()) rethrow;
          }
        }
        await temp.rename(target.path);
        if (attempt > 0) {
          log('replaced after ${attempt + 1} attempts: $relative');
        }
        return;
      } on FileSystemException catch (e) {
        lastError = e;
        log('write $relative attempt ${attempt + 1}: $e');
        try {
          if (await temp.exists()) await temp.delete();
        } catch (_) {}
        await Future<void>.delayed(Duration(milliseconds: 150 + attempt * 100));
      }
    }
    try {
      if (await temp.exists()) await temp.delete();
    } catch (_) {}
    throw lastError ??
        FileSystemException(
          tr('Не удалось записать файл', 'Could not write the file'),
          target.path,
        );
  }

  static bool _sameBytes(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static String cleanZipName(String name) {
    final normalized = name.replaceAll('\\', '/');
    if (normalized.isEmpty || normalized.startsWith('/')) return '';
    final parts = <String>[];
    for (final part in normalized.split('/')) {
      if (part.isEmpty || part == '.') continue;
      if (part == '..' || part.contains(':') || part.contains('\u0000')) {
        return '';
      }
      parts.add(part);
    }
    if (parts.isEmpty) return '';
    final clean = parts.join('/');
    final lower = clean.toLowerCase();
    if (lower == '__macosx' ||
        lower.startsWith('__macosx/') ||
        lower == '.ds_store' ||
        lower.endsWith('/.ds_store')) {
      return '';
    }
    return clean;
  }

  // -------------------------------------------------------------------------
  // Windows-интеграция
  // -------------------------------------------------------------------------
  Future<bool> _addDefenderExclusion(String installDir) async {
    final script =
        r'''
try {
  Add-MpPreference -ExclusionPath __DIR__ -ErrorAction Stop
  Write-Output 'OK'
} catch {
  Write-Output ('ERR ' + $_.Exception.Message)
  exit 1
}
'''
            .replaceAll('__DIR__', _psQuote(installDir));

    try {
      final result = await _powershell(script);
      log('defender: ${result.exitCode} ${result.stdout}');
      return result.exitCode == 0;
    } catch (e) {
      log('defender error: $e');
      return false;
    }
  }

  Future<bool> _createDesktopShortcut(String exePath, String installDir) async {
    final script =
        r'''
$ErrorActionPreference = 'Stop'
try {
  $desktop = [Environment]::GetFolderPath('Desktop')
  $lnk = Join-Path $desktop 'obhodfot.lnk'
  $shell = New-Object -ComObject WScript.Shell
  $shortcut = $shell.CreateShortcut($lnk)
  $shortcut.TargetPath = __EXE__
  $shortcut.WorkingDirectory = __DIR__
  $shortcut.IconLocation = __ICON__
  $shortcut.Description = 'obhodfot'
  $shortcut.Save()
  Write-Output 'OK'
} catch {
  Write-Output ('ERR ' + $_.Exception.Message)
  exit 1
}
'''
            .replaceAll('__EXE__', _psQuote(exePath))
            .replaceAll('__DIR__', _psQuote(installDir))
            .replaceAll('__ICON__', _psQuote('$exePath,0'));

    try {
      final result = await _powershell(script);
      log('shortcut: ${result.exitCode} ${result.stdout}');
      return result.exitCode == 0;
    } catch (e) {
      log('shortcut error: $e');
      return false;
    }
  }

  Future<bool> _installUninstaller(String installDir) async {
    try {
      final bytes = await _readUninstallerBytes();
      if (bytes == null || bytes.isEmpty) {
        log('uninstaller source not found');
        return false;
      }
      final target = p.join(installDir, 'uninstall_obhodfot.exe');
      await File(target).writeAsBytes(bytes, flush: true);
      log('uninstaller installed: $target (${bytes.length} bytes)');

      // Подчищаем файлы от прошлых версий установщика.
      for (final legacyName in const ['uninstall.exe', 'uninstall.ps1']) {
        final legacy = File(p.join(installDir, legacyName));
        if (await legacy.exists()) {
          try {
            await legacy.delete();
          } catch (_) {}
        }
      }
      return true;
    } catch (e) {
      log('uninstaller install error: $e');
      return false;
    }
  }

  Future<Uint8List?> _readUninstallerBytes() async {
    final loader = loadUninstaller;
    if (loader != null) {
      return loader();
    }
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final candidates = [
      p.join(
        exeDir,
        'data',
        'flutter_assets',
        'assets',
        'uninstall_obhodfot.exe',
      ),
      p.join(exeDir, 'uninstall_obhodfot.exe'),
      p.join(Directory.current.path, 'assets', 'uninstall_obhodfot.exe'),
      p.join(Directory.current.path, 'uninstaller', 'uninstall_obhodfot.exe'),
    ];
    for (final path in candidates) {
      final file = File(path);
      if (file.existsSync() && file.lengthSync() > 1024) {
        log('uninstaller source: $path');
        return file.readAsBytes();
      }
    }
    return null;
  }

  Future<bool> _registerUninstall(
    String installDir,
    String exePath,
    String versionLabel,
  ) async {
    try {
      final uninstallerExe = p.join(installDir, 'uninstall_obhodfot.exe');
      String uninstallCommand;
      String quietUninstallCommand;

      if (await File(uninstallerExe).exists()) {
        uninstallCommand = '"$uninstallerExe"';
        quietUninstallCommand = '"$uninstallerExe" --silent';
      } else {
        // Фолбэк для отладочных запусков без собранного
        // uninstall_obhodfot.exe.
        final uninstallScriptPath = p.join(installDir, 'uninstall.ps1');
        final uninstallBody =
            r'''
$ErrorActionPreference = 'SilentlyContinue'
Get-Process -Name 'obhodfot','core','winws2' | Stop-Process -Force
$desktop = [Environment]::GetFolderPath('Desktop')
Remove-Item -LiteralPath (Join-Path $desktop 'obhodfot.lnk') -Force
$publicDesktop = [Environment]::GetFolderPath('CommonDesktopDirectory')
Remove-Item -LiteralPath (Join-Path $publicDesktop 'obhodfot.lnk') -Force
Remove-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -Name 'obhodfot' -Force
& schtasks.exe /Delete /TN 'obhodfot-core' /F 2>$null | Out-Null
Unregister-ScheduledTask -TaskName 'obhodfot-core' -Confirm:$false -ErrorAction SilentlyContinue
Remove-Item -LiteralPath 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\obhodfot' -Recurse -Force
$dir = __DIR__
Remove-MpPreference -ExclusionPath $dir
if ($env:LOCALAPPDATA) { Remove-Item -LiteralPath (Join-Path $env:LOCALAPPDATA 'obhodfot') -Recurse -Force }
Start-Process -WindowStyle Hidden -FilePath 'cmd.exe' -ArgumentList '/c', ('ping 127.0.0.1 -n 3 >nul & rmdir /s /q "' + $dir + '"')
'''
                .replaceAll('__DIR__', _psQuote(installDir));

        await File(uninstallScriptPath).writeAsBytes([
          0xEF,
          0xBB,
          0xBF,
          ...utf8.encode(uninstallBody),
        ], flush: true);
        uninstallCommand =
            'powershell.exe -NoProfile -ExecutionPolicy Bypass -File '
            '"$uninstallScriptPath"';
        quietUninstallCommand = uninstallCommand;
      }

      var displayVersion = versionLabel.trim();
      if (displayVersion.toLowerCase().startsWith('v')) {
        displayVersion = displayVersion.substring(1);
      }
      if (!RegExp(r'^\d').hasMatch(displayVersion)) {
        displayVersion = kInstallerVersion;
      }

      final script =
          r'''
$ErrorActionPreference = 'Stop'
try {
  $key = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\obhodfot'
  New-Item -Path $key -Force | Out-Null
  New-ItemProperty -Path $key -Name 'DisplayName' -Value 'obhodfot' -PropertyType String -Force | Out-Null
  New-ItemProperty -Path $key -Name 'DisplayVersion' -Value __VERSION__ -PropertyType String -Force | Out-Null
  New-ItemProperty -Path $key -Name 'Publisher' -Value 'hlepnik' -PropertyType String -Force | Out-Null
  New-ItemProperty -Path $key -Name 'InstallLocation' -Value __DIR__ -PropertyType String -Force | Out-Null
  New-ItemProperty -Path $key -Name 'DisplayIcon' -Value __ICON__ -PropertyType String -Force | Out-Null
  New-ItemProperty -Path $key -Name 'UninstallString' -Value __UNINSTALL__ -PropertyType String -Force | Out-Null
  New-ItemProperty -Path $key -Name 'QuietUninstallString' -Value __QUIET__ -PropertyType String -Force | Out-Null
  New-ItemProperty -Path $key -Name 'URLInfoAbout' -Value 'https://github.com/hlepnik/obhodfot' -PropertyType String -Force | Out-Null
  New-ItemProperty -Path $key -Name 'NoModify' -Value 1 -PropertyType DWord -Force | Out-Null
  New-ItemProperty -Path $key -Name 'NoRepair' -Value 1 -PropertyType DWord -Force | Out-Null
  Write-Output 'OK'
} catch {
  Write-Output ('ERR ' + $_.Exception.Message)
  exit 1
}
'''
              .replaceAll('__VERSION__', _psQuote(displayVersion))
              .replaceAll('__DIR__', _psQuote(installDir))
              .replaceAll('__ICON__', _psQuote('$exePath,0'))
              .replaceAll('__UNINSTALL__', _psQuote(uninstallCommand))
              .replaceAll('__QUIET__', _psQuote(quietUninstallCommand));

      final result = await _powershell(script);
      log('registry: ${result.exitCode} ${result.stdout}');
      return result.exitCode == 0;
    } catch (e) {
      log('registry error: $e');
      return false;
    }
  }

  // -------------------------------------------------------------------------
  // Запуск / ссылки
  // -------------------------------------------------------------------------
  Future<bool> _registerAutostart(String installDir, String exePath) async {
    final corePath = p.join(installDir, 'core.exe');
    final script =
        r'''
$ErrorActionPreference = 'Stop'
try {
  $run = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
  New-Item -Path $run -Force | Out-Null
  New-ItemProperty -Path $run -Name 'obhodfot' -Value __EXE_VALUE__ -PropertyType String -Force | Out-Null
  $core = __CORE__
  if (-not (Test-Path -LiteralPath $core)) {
    Write-Output 'ERR core.exe not found'
    exit 1
  }
  $user = "$env:USERDOMAIN\$env:USERNAME"
  $action = New-ScheduledTaskAction -Execute $core -WorkingDirectory __DIR__
  $trigger = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERNAME"
  $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Highest
  $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit ([TimeSpan]::Zero)
  Register-ScheduledTask -TaskName 'obhodfot-core' -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
  Start-ScheduledTask -TaskName 'obhodfot-core' -ErrorAction SilentlyContinue
  Write-Output 'OK'
} catch {
  Write-Output ('ERR ' + $_.Exception.Message)
  exit 1
}
'''
            .replaceAll('__EXE_VALUE__', _psQuote('"$exePath"'))
            .replaceAll('__CORE__', _psQuote(corePath))
            .replaceAll('__DIR__', _psQuote(installDir));

    try {
      final result = await _powershell(script);
      log('autostart: ${result.exitCode} ${result.stdout}');
      return result.exitCode == 0;
    } catch (e) {
      log('autostart error: $e');
      return false;
    }
  }

  Future<void> launchInstalled(String exePath) async {
    final dir = File(exePath).parent.path;
    await Process.start(
      exePath,
      const [],
      workingDirectory: dir,
      mode: ProcessStartMode.detached,
    );
  }

  Future<void> openFolder(String path) async {
    await Process.start('explorer.exe', [
      path,
    ], mode: ProcessStartMode.detached);
  }

  Future<void> openRepo() async {
    await Process.start('rundll32.exe', [
      'url.dll,FileProtocolHandler',
      kRepoUrl,
    ], mode: ProcessStartMode.detached);
  }

  // -------------------------------------------------------------------------
  // UAC / handoff
  // -------------------------------------------------------------------------
  Future<String> _handoffPath() async {
    return p.join(Directory.systemTemp.path, 'obhodfot-setup-handoff.json');
  }

  Future<String> _resultPath() async {
    return p.join(Directory.systemTemp.path, 'obhodfot-setup-result.json');
  }

  Future<void> writeResult({required bool ok, String? error}) async {
    try {
      final path = await _resultPath();
      await File(path).writeAsString(
        jsonEncode({
          'createdAt': DateTime.now().toUtc().toIso8601String(),
          'ok': ok,
          'error': error,
        }),
        flush: true,
      );
      log(
        'silent result written: ok=$ok${error == null ? '' : ' error=$error'}',
      );
    } catch (e) {
      log('silent result write failed: $e');
    }
  }

  Future<void> clearResult() async {
    try {
      final file = File(await _resultPath());
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  Future<InstallerResult?> consumeResult() async {
    final path = await _resultPath();
    final file = File(path);
    if (!await file.exists()) return null;
    try {
      final text = await file.readAsString();
      try {
        await file.delete();
      } catch (_) {}
      final data = jsonDecode(text) as Map<String, dynamic>;
      final created = DateTime.tryParse((data['createdAt'] ?? '').toString());
      if (created == null ||
          DateTime.now().toUtc().difference(created).inMinutes.abs() > 15) {
        return null;
      }
      return InstallerResult(
        ok: data['ok'] == true,
        error: data['error']?.toString(),
      );
    } catch (e) {
      log('silent result parse error: $e');
      return null;
    }
  }

  Future<String> writeHandoff(InstallerOptions options) async {
    final path = await _handoffPath();
    final payload = {
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      'options': options.toJson(),
    };
    await File(path).writeAsString(jsonEncode(payload), flush: true);
    log('handoff written: $path');
    return path;
  }

  Future<InstallerOptions?> consumeHandoff() async {
    final path = await _handoffPath();
    final file = File(path);
    if (!await file.exists()) return null;

    try {
      final text = await file.readAsString();
      try {
        await file.delete();
      } catch (_) {}
      final data = jsonDecode(text) as Map<String, dynamic>;
      final created = DateTime.tryParse((data['createdAt'] ?? '').toString());
      if (created == null ||
          DateTime.now().toUtc().difference(created).inSeconds > 180) {
        log('stale handoff ignored');
        return null;
      }
      final options = data['options'];
      if (options is Map) {
        final parsed = InstallerOptions.fromJson(
          Map<String, dynamic>.from(options),
        );
        log('handoff consumed: ${parsed.installDir}');
        return parsed;
      }
    } catch (e) {
      log('handoff parse error: $e');
    }
    return null;
  }

  Future<ElevationResult> launchElevated(
    InstallerOptions options, {
    bool silent = false,
  }) async {
    final requestPath = await writeHandoff(options);
    final exePath = Platform.resolvedExecutable;
    final workDir = File(exePath).parent.path;
    final arguments =
        '--elevated${silent ? ' --silent' : ''} --request="$requestPath"';

    final script =
        r'''
$ErrorActionPreference = 'Stop'
try {
  $process = Start-Process -FilePath __EXE__ -ArgumentList __ARGS__ -WorkingDirectory __DIR__ -Verb RunAs -PassThru
  Write-Output $process.Id
} catch {
  [Console]::Error.WriteLine($_.Exception.Message)
  exit 1
}
'''
            .replaceAll('__EXE__', _psQuote(exePath))
            .replaceAll('__ARGS__', _psQuote(arguments))
            .replaceAll('__DIR__', _psQuote(workDir));

    try {
      final result = await _powershell(
        script,
        timeout: const Duration(minutes: 10),
      );
      if (result.exitCode != 0) {
        log('elevation failed: ${result.stderr}');
        try {
          await File(requestPath).delete();
        } catch (_) {}
        final error = result.stderr.toString().trim();
        return ElevationResult(
          error: error.isEmpty
              ? tr('Запрос UAC отклонён', 'UAC prompt was declined')
              : tr(
                  'Не удалось запустить установщик с правами администратора',
                  'Could not start the installer as administrator',
                ),
        );
      }

      for (final line in result.stdout.toString().split(RegExp(r'\r?\n'))) {
        final pid = int.tryParse(line.trim());
        if (pid != null) {
          log('elevated pid: $pid');
          return ElevationResult(pid: pid);
        }
      }

      try {
        await File(requestPath).delete();
      } catch (_) {}
      return ElevationResult(
        error: tr(
          'Не удалось получить PID установщика',
          'Could not get the installer PID',
        ),
      );
    } on TimeoutException {
      try {
        await File(requestPath).delete();
      } catch (_) {}
      return ElevationResult(
        error: tr('Время ожидания UAC истекло', 'UAC prompt timed out'),
      );
    } catch (e) {
      log('elevation error: $e');
      try {
        await File(requestPath).delete();
      } catch (_) {}
      return ElevationResult(
        error: tr(
          'Не удалось запросить права администратора',
          'Could not request administrator rights',
        ),
      );
    }
  }

  Future<void> _saveUiLanguage({String? portableDir}) async {
    try {
      Directory dir;
      if (portableDir != null && portableDir.isNotEmpty) {
        dir = Directory(p.join(portableDir, kPortableDataDir));
      } else {
        final base =
            Platform.environment['LOCALAPPDATA'] ??
            Platform.environment['APPDATA'];
        if (base == null || base.isEmpty) {
          return;
        }
        dir = Directory(p.join(base, 'obhodfot'));
      }
      final file = File(p.join(dir.path, 'ui.json'));
      final code = installerLanguage == InstallerLanguage.ru ? 'ru' : 'en';
      var data = <String, dynamic>{};
      if (await file.exists()) {
        try {
          final decoded = jsonDecode(await file.readAsString());
          if (decoded is Map) {
            data = Map<String, dynamic>.from(decoded);
          }
        } catch (_) {}
      }
      // Сохраняем остальные поля (язык интерфейса, тема, предупреждение и
      // другие флаги), чтобы установщик не сбрасывал выбор пользователя.
      data['language'] = code;
      data['language_confirmed'] = true;
      await dir.create(recursive: true);
      final temp = File('${file.path}.tmp');
      await temp.writeAsString(jsonEncode(data), flush: true);
      if (await file.exists()) {
        await file.delete();
      }
      await temp.rename(file.path);
      log('ui language saved: $code (${file.path})');
    } catch (e) {
      log('ui language save failed: $e');
    }
  }

  Future<void> waitForProcessExit(int pid) async {
    log('waiting for elevated pid $pid');
    var failures = 0;
    while (true) {
      try {
        final result = await Process.run(
          'tasklist.exe',
          ['/FI', 'PID eq $pid', '/NH', '/FO', 'CSV'],
          stdoutEncoding: systemEncoding,
          stderrEncoding: systemEncoding,
        );
        final output = result.stdout.toString();
        if (!output.contains('"$pid"')) {
          log('elevated pid exited');
          return;
        }
        failures = 0;
      } catch (e) {
        failures++;
        log('tasklist wait error: $e');
        if (failures >= 5) return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 650));
    }
  }
}

/// Тихая установка без окна (--silent / /S). Возвращает код возврата
/// процесса: 0 — успех, 1 — ошибка. Портативный режим не требует прав
/// администратора; обычная установка при необходимости перезапускается
/// через UAC и получает результат из %TEMP%\obhodfot-setup-result.json.
Future<int> runSilentInstall(
  InstallerArgs args, {
  InstallerEngine? engine,
}) async {
  final eng = engine ?? InstallerEngine();
  eng.log(
    'silent install start: portable=${args.portable} '
    'elevated=${args.elevated} dir=${args.installDir}',
  );

  InstallerOptions options;
  if (args.elevated) {
    final handoff = await eng.consumeHandoff();
    if (handoff == null) {
      eng.log('silent install: handoff not found');
      await eng.writeResult(ok: false, error: 'handoff not found');
      return 1;
    }
    options = handoff;
  } else {
    options = args.toOptions();
  }

  try {
    final admin = await eng.isAdmin();
    if (!options.portable && !admin) {
      if (args.elevated) {
        throw InstallerException(
          tr(
            'Для установки нужны права администратора',
            'Administrator rights are required for installation',
          ),
        );
      }
      await eng.clearResult();
      final elevation = await eng.launchElevated(options, silent: true);
      if (!elevation.started) {
        eng.log('silent elevation failed: ${elevation.error}');
        return 1;
      }
      await eng.waitForProcessExit(elevation.pid!);
      final result = await eng.consumeResult();
      if (result == null) {
        eng.log('silent install: no result from elevated process');
        return 1;
      }
      eng.log('silent install finished: ok=${result.ok}');
      return result.ok ? 0 : 1;
    }

    final release = await eng.resolveRelease();
    final outcome = await eng.install(
      options: options,
      release: release,
      checkAdmin: !options.portable,
      onProgress: (value, status) {
        eng.log('silent $value ${status.replaceAll('\n', ' ')}');
      },
    );
    if (args.launchAfter && !args.elevated) {
      await eng.launchInstalled(outcome.exePath);
    }
    await eng.writeResult(ok: true);
    eng.log('silent install ok: ${outcome.exePath}');
    return 0;
  } catch (e) {
    eng.log('silent install failed: $e');
    await eng.writeResult(ok: false, error: e.toString());
    return 1;
  }
}
