import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

import 'l10n.dart';
import 'theme.dart';
import 'widgets.dart';

// ---------------------------------------------------------------------------
// Содержимое окна установщика.
// ---------------------------------------------------------------------------
class InstallerShell extends StatelessWidget {
  const InstallerShell({
    super.key,
    required this.language,
    required this.onLanguageChanged,
    required this.versionLabel,
    required this.showProgress,
    required this.installDir,
    required this.desktopShortcut,
    required this.defenderExclusion,
    required this.onDesktopChanged,
    required this.onDefenderChanged,
    required this.onBrowse,
    required this.onInstall,
    required this.onMinimize,
    required this.onClose,
    required this.onGithub,
    this.formError,
    this.formNote,
    this.busy = false,
    this.progress = 0,
    this.status = '',
    this.done = false,
    this.failed = false,
    this.error,
    this.warning,
    this.launchLabel,
    this.onLaunch,
    this.onRetry,
    this.onOpenFolder,
  });

  final InstallerLanguage language;
  final ValueChanged<InstallerLanguage> onLanguageChanged;
  final String versionLabel;
  final bool showProgress;

  final String installDir;
  final bool desktopShortcut;
  final bool defenderExclusion;
  final ValueChanged<bool> onDesktopChanged;
  final ValueChanged<bool> onDefenderChanged;
  final VoidCallback onBrowse;
  final VoidCallback onInstall;
  final VoidCallback onMinimize;
  final VoidCallback onClose;
  final VoidCallback onGithub;
  final String? formError;
  final String? formNote;
  final bool busy;

  final double progress;
  final String status;
  final bool done;
  final bool failed;
  final String? error;
  final String? warning;
  final String? launchLabel;
  final VoidCallback? onLaunch;
  final VoidCallback? onRetry;
  final VoidCallback? onOpenFolder;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(kWindowRadius),
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(
            color: kBg,
            child: Column(
              children: [
                _TitleBar(
                  language: language,
                  onLanguageChanged: onLanguageChanged,
                  onMinimize: onMinimize,
                  onClose: onClose,
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Column(
                      children: [
                        const SizedBox(height: 4),
                        const AppLogo(size: 44),
                        const SizedBox(height: 5),
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 220),
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeInCubic,
                          child: Text(
                            versionLabel,
                            key: ValueKey(versionLabel),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: kMutedDim,
                              fontFamily: kFontFamily,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w500,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Expanded(
                          child: Center(
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 260),
                              switchInCurve: Curves.easeOutCubic,
                              switchOutCurve: Curves.easeInCubic,
                              transitionBuilder: (child, animation) {
                                return FadeTransition(
                                  opacity: animation,
                                  child: SlideTransition(
                                    position: Tween<Offset>(
                                      begin: const Offset(0, 0.025),
                                      end: Offset.zero,
                                    ).animate(animation),
                                    child: child,
                                  ),
                                );
                              },
                              child: showProgress
                                  ? KeyedSubtree(
                                      key: const ValueKey('progress'),
                                      child: _ProgressView(
                                        progress: progress,
                                        status: status,
                                        done: done,
                                        failed: failed,
                                        error: error,
                                        warning: warning,
                                        launchLabel:
                                            launchLabel ??
                                            tr(
                                              'ЗАПУСТИТЬ OBHODFOT',
                                              'LAUNCH OBHODFOT',
                                            ),
                                        onLaunch: onLaunch,
                                        onRetry: onRetry,
                                        onOpenFolder: onOpenFolder,
                                      ),
                                    )
                                  : KeyedSubtree(
                                      key: const ValueKey('settings'),
                                      child: _SettingsView(
                                        installDir: installDir,
                                        desktopShortcut: desktopShortcut,
                                        defenderExclusion: defenderExclusion,
                                        onDesktopChanged: onDesktopChanged,
                                        onDefenderChanged: onDefenderChanged,
                                        onBrowse: onBrowse,
                                        onInstall: onInstall,
                                        busy: busy,
                                        formError: formError,
                                        formNote: formNote,
                                      ),
                                    ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                _Footer(onGithub: onGithub),
              ],
            ),
          ),
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(kWindowRadius),
                border: Border.all(color: const Color(0x1FFFFFFF)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Заголовок окна
// ---------------------------------------------------------------------------
class _TitleBar extends StatelessWidget {
  const _TitleBar({
    required this.language,
    required this.onLanguageChanged,
    required this.onMinimize,
    required this.onClose,
  });

  final InstallerLanguage language;
  final ValueChanged<InstallerLanguage> onLanguageChanged;
  final VoidCallback onMinimize;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: Stack(
        children: [
          const Positioned.fill(
            child: DragToMoveArea(child: SizedBox.expand()),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 7, 8, 7),
            child: Row(
              children: [
                const IgnorePointer(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppLogo(size: 18),
                      SizedBox(width: 9),
                      Text(
                        'obhodfot setup',
                        style: TextStyle(
                          color: Color(0xFF666666),
                          fontFamily: kFontFamily,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                _LanguageSwitch(
                  language: language,
                  onChanged: onLanguageChanged,
                ),
                const SizedBox(width: 8),
                WindowButton(
                  icon: 'minus',
                  tooltip: tr('Свернуть', 'Minimize'),
                  onTap: onMinimize,
                ),
                const SizedBox(width: 2),
                WindowButton(
                  icon: 'close',
                  tooltip: tr('Закрыть', 'Close'),
                  onTap: onClose,
                  isClose: true,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LanguageSwitch extends StatelessWidget {
  const _LanguageSwitch({required this.language, required this.onChanged});

  final InstallerLanguage language;
  final ValueChanged<InstallerLanguage> onChanged;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<InstallerLanguage>(
      tooltip: tr('Язык интерфейса', 'Interface language'),
      color: kCard,
      surfaceTintColor: Colors.transparent,
      elevation: 12,
      offset: const Offset(0, 32),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: kLine),
      ),
      padding: EdgeInsets.zero,
      onSelected: onChanged,
      itemBuilder: (context) => [
        for (final option in InstallerLanguage.values)
          PopupMenuItem<InstallerLanguage>(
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
                    color: option == language ? kWhite : const Color(0xFFEDEDED),
                    fontFamily: kFontFamily,
                    fontSize: 12,
                    fontWeight: option == language
                        ? FontWeight.w700
                        : FontWeight.w500,
                  ),
                ),
                if (option == language) ...[
                  const SizedBox(width: 12),
                  const Icon(Icons.check_rounded, size: 15, color: kWhite),
                ],
              ],
            ),
          ),
      ],
      child: Container(
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: kCard,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: kLine),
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
              style: const TextStyle(
                color: kWhite,
                fontFamily: kFontFamily,
                fontSize: 10,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.4,
              ),
            ),
            const SizedBox(width: 3),
            const Icon(Icons.keyboard_arrow_down_rounded, size: 15, color: kMuted),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Форма установки
// ---------------------------------------------------------------------------
class _SettingsView extends StatelessWidget {
  const _SettingsView({
    required this.installDir,
    required this.desktopShortcut,
    required this.defenderExclusion,
    required this.onDesktopChanged,
    required this.onDefenderChanged,
    required this.onBrowse,
    required this.onInstall,
    required this.busy,
    this.formError,
    this.formNote,
  });

  final String installDir;
  final bool desktopShortcut;
  final bool defenderExclusion;
  final ValueChanged<bool> onDesktopChanged;
  final ValueChanged<bool> onDefenderChanged;
  final VoidCallback onBrowse;
  final VoidCallback onInstall;
  final bool busy;
  final String? formError;
  final String? formNote;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 480,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 480,
            height: 56,
            padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
            decoration: BoxDecoration(
              color: kCard,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: kLine),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    installDir,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFFE8E8E8),
                      fontFamily: kFontFamily,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      letterSpacing: 0.1,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SpringButton(
                  onTap: busy ? null : onBrowse,
                  width: 92,
                  height: 34,
                  radius: 10,
                  hoverRadius: 10,
                  background: const Color(0xFF1C1C1C),
                  hoverBackground: const Color(0xFF242424),
                  borderColor: const Color(0xFF2C2C2C),
                  hoverBorderColor: const Color(0xFF3A3A3A),
                  hoverScale: 1.02,
                  tapScale: 0.95,
                  iconBuilder: (color) =>
                      AppSvgIcon('folder', size: 14, color: color),
                  iconGap: 7,
                  label: tr('Обзор', 'Browse'),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  textStyle: const TextStyle(
                    color: Color(0xFFE5E5E5),
                    fontFamily: kFontFamily,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.2,
                  ),
                  hoverTextColor: kWhite,
                ),
              ],
            ),
          ),
          const SizedBox(height: 13),
          SizedBox(
            width: 480,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ToggleRow(
                    label: tr('Ярлык на рабочем столе', 'Desktop shortcut'),
                    value: desktopShortcut,
                    onChanged: onDesktopChanged,
                    enabled: !busy,
                  ),
                  const SizedBox(width: 24),
                  ToggleRow(
                    label: tr(
                      'Исключение Windows Defender',
                      'Windows Defender exclusion',
                    ),
                    value: defenderExclusion,
                    onChanged: onDefenderChanged,
                    enabled: !busy,
                  ),
                ],
              ),
            ),
          ),
          if (formError != null) ...[
            const SizedBox(height: 9),
            SizedBox(
              width: 460,
              child: Text(
                formError!,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Color(0xFFC8C8C8),
                  fontFamily: kFontFamily,
                  fontSize: 10.5,
                  height: 1.35,
                ),
              ),
            ),
          ] else if (formNote != null) ...[
            const SizedBox(height: 9),
            SizedBox(
              width: 460,
              child: Text(
                formNote!,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: kMuted,
                  fontFamily: kFontFamily,
                  fontSize: 10.5,
                  height: 1.35,
                ),
              ),
            ),
          ],
          const SizedBox(height: 17),
          SpringButton(
            onTap: busy ? null : onInstall,
            width: 240,
            height: 58,
            radius: 24,
            hoverRadius: 24,
            background: kWhite,
            hoverBackground: const Color(0xFFEDEDED),
            borderColor: kWhite,
            hoverBorderColor: kWhite,
            hoverScale: 1.035,
            tapScale: 0.94,
            iconBuilder: (color) => AppSvgIcon('play', size: 15, color: color),
            iconGap: 9,
            label: tr('УСТАНОВИТЬ', 'INSTALL'),
            textStyle: const TextStyle(
              color: kBg,
              fontFamily: kFontFamily,
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Прогресс / завершение / ошибка
// ---------------------------------------------------------------------------
class _ProgressView extends StatelessWidget {
  const _ProgressView({
    required this.progress,
    required this.status,
    required this.done,
    required this.failed,
    required this.error,
    required this.warning,
    required this.launchLabel,
    required this.onLaunch,
    required this.onRetry,
    required this.onOpenFolder,
  });

  final double progress;
  final String status;
  final bool done;
  final bool failed;
  final String? error;
  final String? warning;
  final String launchLabel;
  final VoidCallback? onLaunch;
  final VoidCallback? onRetry;
  final VoidCallback? onOpenFolder;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 480,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 260),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, animation) {
          return FadeTransition(
            opacity: animation,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.985, end: 1).animate(animation),
              child: child,
            ),
          );
        },
        child: done
            ? _DoneView(
                key: const ValueKey('done'),
                label: launchLabel,
                warning: warning,
                onLaunch: onLaunch,
              )
            : failed
            ? _ErrorView(
                key: const ValueKey('error'),
                error: error,
                onRetry: onRetry,
                onOpenFolder: onOpenFolder,
              )
            : _RunningView(
                key: const ValueKey('running'),
                progress: progress,
                status: status,
              ),
      ),
    );
  }
}

class _RunningView extends StatelessWidget {
  const _RunningView({super.key, required this.progress, required this.status});

  final double progress;
  final String status;

  @override
  Widget build(BuildContext context) {
    final target = progress.clamp(0.0, 1.0).toDouble();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 280,
          height: 4,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: ColoredBox(
              color: kTrack,
              child: Align(
                alignment: Alignment.centerLeft,
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: 0, end: target),
                  duration: const Duration(milliseconds: 340),
                  curve: Curves.easeOutCubic,
                  builder: (context, value, child) {
                    return Container(
                      width: 280 * value.clamp(0.0, 1.0),
                      height: 4,
                      decoration: BoxDecoration(
                        color: kWhite,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: 430,
          height: 34,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            child: Text(
              status,
              key: ValueKey(status),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: kStatusGrey,
                fontFamily: kFontFamily,
                fontSize: 12,
                height: 1.35,
                letterSpacing: 0.25,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _DoneView extends StatelessWidget {
  const _DoneView({
    super.key,
    required this.label,
    required this.warning,
    required this.onLaunch,
  });

  final String label;
  final String? warning;
  final VoidCallback? onLaunch;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          tr('Установка завершена', 'Installation complete'),
          style: const TextStyle(
            color: Color(0xFFE8E8E8),
            fontFamily: kFontFamily,
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
            letterSpacing: 0.3,
          ),
        ),
        if (warning != null) ...[
          const SizedBox(height: 7),
          SizedBox(
            width: 430,
            child: Text(
              warning!,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: kMuted,
                fontFamily: kFontFamily,
                fontSize: 10,
                height: 1.35,
              ),
            ),
          ),
        ],
        const SizedBox(height: 20),
        SpringButton(
          onTap: onLaunch,
          width: 280,
          height: 56,
          radius: 24,
          hoverRadius: 24,
          background: kWhite,
          hoverBackground: const Color(0xFFEDEDED),
          borderColor: kWhite,
          hoverBorderColor: kWhite,
          hoverScale: 1.035,
          tapScale: 0.94,
          iconBuilder: (color) => AppSvgIcon('play', size: 15, color: color),
          iconGap: 9,
          label: label,
          textStyle: const TextStyle(
            color: kBg,
            fontFamily: kFontFamily,
            fontSize: 12,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.1,
          ),
        ),
      ],
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({
    super.key,
    required this.error,
    required this.onRetry,
    required this.onOpenFolder,
  });

  final String? error;
  final VoidCallback? onRetry;
  final VoidCallback? onOpenFolder;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          tr('Ошибка установки', 'Installation failed'),
          style: const TextStyle(
            color: kWhite,
            fontFamily: kFontFamily,
            fontSize: 13,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.3,
          ),
        ),
        const SizedBox(height: 9),
        SizedBox(
          width: 420,
          child: Text(
            error ??
                tr(
                  'Не удалось установить obhodfot',
                  'Could not install obhodfot',
                ),
            textAlign: TextAlign.center,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: kMuted,
              fontFamily: kFontFamily,
              fontSize: 11,
              height: 1.4,
            ),
          ),
        ),
        const SizedBox(height: 18),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SpringButton(
              onTap: onRetry,
              width: 190,
              height: 48,
              radius: 21,
              hoverRadius: 21,
              background: kWhite,
              hoverBackground: const Color(0xFFEDEDED),
              borderColor: kWhite,
              hoverBorderColor: kWhite,
              hoverScale: 1.035,
              tapScale: 0.94,
              label: tr('ПОВТОРИТЬ', 'RETRY'),
              textStyle: const TextStyle(
                color: kBg,
                fontFamily: kFontFamily,
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.1,
              ),
            ),
            if (onOpenFolder != null) ...[
              const SizedBox(width: 10),
              SpringButton(
                onTap: onOpenFolder,
                width: 150,
                height: 48,
                radius: 18,
                hoverRadius: 20,
                background: Colors.transparent,
                hoverBackground: kCard,
                borderColor: kLine,
                hoverBorderColor: kLineHover,
                hoverScale: 1.02,
                tapScale: 0.95,
                label: tr('ОТКРЫТЬ ПАПКУ', 'OPEN FOLDER'),
                textStyle: const TextStyle(
                  color: kMuted,
                  fontFamily: kFontFamily,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.5,
                ),
                hoverTextColor: kWhite,
              ),
            ],
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Нижняя панель
// ---------------------------------------------------------------------------
class _Footer extends StatelessWidget {
  const _Footer({required this.onGithub});

  final VoidCallback onGithub;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 36,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 0, 16, 2),
        child: Row(
          children: [
            const Text(
              'hlepnik',
              style: TextStyle(
                color: kFooterName,
                fontFamily: kFontFamily,
                fontSize: 12,
                fontWeight: FontWeight.w500,
                letterSpacing: 0.2,
              ),
            ),
            const Spacer(),
            GithubBadge(onTap: onGithub),
          ],
        ),
      ),
    );
  }
}
