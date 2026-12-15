import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'theme.dart';

// ---------------------------------------------------------------------------
// SVG-иконки из assets/icons (и несколько встроенных)
// ---------------------------------------------------------------------------
class AppSvgIcon extends StatelessWidget {
  const AppSvgIcon(
    this.name, {
    super.key,
    this.size = 16,
    this.color = Colors.white,
  });

  static const Map<String, String> _inline = {
    'github': kGithubMark,
    'stop':
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">'
        '<rect x="5.5" y="5.5" width="13" height="13" rx="3.5" fill="#FFFFFF"/>'
        '</svg>',
  };

  final String name;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final colorFilter = ColorFilter.mode(color, BlendMode.srcIn);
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

class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = 44});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SvgPicture.asset(
      'assets/icon_openapp.svg',
      width: size,
      height: size,
      fit: BoxFit.contain,
    );
  }
}

// ---------------------------------------------------------------------------
// Пружинная кнопка (та же физика, что в основном obhodfot)
// ---------------------------------------------------------------------------
class SpringButton extends StatefulWidget {
  const SpringButton({
    super.key,
    this.label,
    this.child,
    required this.onTap,
    this.width,
    this.height = 48,
    this.radius = 16,
    this.hoverRadius = 20,
    this.background = kCard,
    this.hoverBackground = const Color(0xFF1C1C1C),
    this.borderColor = kLine,
    this.hoverBorderColor = kLineHover,
    this.borderWidth = 1,
    this.hoverScale = 1.03,
    this.tapScale = 0.94,
    this.hoverTextColor,
    this.iconBuilder,
    this.iconGap = 8,
    this.textStyle = const TextStyle(
      color: kWhite,
      fontSize: 12,
      fontWeight: FontWeight.w600,
      letterSpacing: 1.2,
    ),
    this.padding = EdgeInsets.zero,
    this.alignment = Alignment.center,
    this.decorationDuration = const Duration(milliseconds: 220),
    this.decorationCurve = Curves.easeOutCubic,
  });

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
    final enabled = widget.onTap != null;
    final hovered = _hover && enabled;
    final pressed = _pressed && enabled;
    final scale = pressed
        ? widget.tapScale
        : (hovered ? widget.hoverScale : 1.0);
    final baseTextColor = widget.textStyle.color ?? kWhite;
    final textColor = !enabled
        ? kMutedDim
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
                    ? kLine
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

// ---------------------------------------------------------------------------
// Кнопки заголовка окна
// ---------------------------------------------------------------------------
class WindowButton extends StatelessWidget {
  const WindowButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.isClose = false,
    this.tooltip,
  });

  final String icon;
  final VoidCallback onTap;
  final bool isClose;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final button = SpringButton(
      onTap: onTap,
      width: 34,
      height: 34,
      radius: 10,
      hoverRadius: 10,
      background: Colors.transparent,
      hoverBackground: isClose
          ? const Color(0xFF3A2020)
          : const Color(0xFF1F1F1F),
      borderColor: Colors.transparent,
      hoverBorderColor: Colors.transparent,
      hoverScale: 1.04,
      tapScale: 0.92,
      iconBuilder: (color) => AppSvgIcon(icon, size: 17, color: color),
      textStyle: const TextStyle(color: kWhite),
    );

    if (tooltip == null) {
      return button;
    }
    return Tooltip(
      message: tooltip!,
      waitDuration: const Duration(milliseconds: 500),
      child: button,
    );
  }
}

// ---------------------------------------------------------------------------
// Переключатель
// ---------------------------------------------------------------------------
class ToggleSwitch extends StatelessWidget {
  const ToggleSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.enabled = true,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final active = value && enabled;
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled && onChanged != null ? () => onChanged!(!value) : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          width: 38,
          height: 21,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: active ? kWhite : const Color(0xFF1B1B1B),
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: active ? kWhite : const Color(0xFF303030),
            ),
          ),
          child: AnimatedAlign(
            duration: const Duration(milliseconds: 190),
            curve: Curves.easeOutBack,
            alignment: active ? Alignment.centerRight : Alignment.centerLeft,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              width: 15,
              height: 15,
              decoration: BoxDecoration(
                color: active
                    ? kBg
                    : (enabled ? const Color(0xFF777777) : kMutedDim),
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class ToggleRow extends StatelessWidget {
  const ToggleRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.enabled = true,
  });

  final String label;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled && onChanged != null ? () => onChanged!(!value) : null,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ToggleSwitch(value: value, onChanged: onChanged, enabled: enabled),
            const SizedBox(width: 9),
            AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              style: TextStyle(
                color: value && enabled ? const Color(0xFFD2D2D2) : kMuted,
                fontFamily: kFontFamily,
                fontSize: 10.5,
                fontWeight: FontWeight.w500,
                letterSpacing: 0.1,
              ),
              child: Text(label, maxLines: 1),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// GitHub-бейдж в футере
// ---------------------------------------------------------------------------
class GithubBadge extends StatefulWidget {
  const GithubBadge({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  State<GithubBadge> createState() => _GithubBadgeState();
}

class _GithubBadgeState extends State<GithubBadge> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final color = _hover ? kWhite : kGhost;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: SpringButton(
        onTap: widget.onTap,
        height: 30,
        radius: 9,
        hoverRadius: 10,
        background: Colors.transparent,
        hoverBackground: kCard,
        borderColor: Colors.transparent,
        hoverBorderColor: Colors.transparent,
        hoverScale: 1.03,
        tapScale: 0.95,
        padding: const EdgeInsets.symmetric(horizontal: 9),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            TweenAnimationBuilder<Color?>(
              duration: const Duration(milliseconds: 170),
              curve: Curves.easeOutCubic,
              tween: ColorTween(end: color),
              builder: (context, value, child) {
                return SvgPicture.string(
                  kGithubMark,
                  width: 14,
                  height: 14,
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
              duration: const Duration(milliseconds: 170),
              curve: Curves.easeOutCubic,
              style: TextStyle(
                color: color,
                fontFamily: kFontFamily,
                fontSize: 11.5,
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
