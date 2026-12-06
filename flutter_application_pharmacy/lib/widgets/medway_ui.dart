import 'dart:async';
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Geometric flat pulse mark + Outfit wordmark, inspired by Surge's Brand component.
class MedWayBrandMark extends StatelessWidget {
  final bool darkSurface;
  final bool compact;

  const MedWayBrandMark({
    super.key,
    this.darkSurface = false,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final boxBg = darkSurface ? AppColors.creamSoft : AppColors.ink;
    final lineStroke = darkSurface ? AppColors.ink : AppColors.creamSoft;
    final wordColor = darkSurface ? AppColors.inkForeground : AppColors.ink;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: compact ? 30 : 34,
          height: compact ? 30 : 34,
          decoration: BoxDecoration(
            color: boxBg,
            borderRadius: BorderRadius.circular(10),
          ),
          child: CustomPaint(
            painter: _PulseMarkPainter(
              strokeColor: lineStroke,
              dotColor: AppColors.accent,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Text(
          'MedWay',
          style: AppTypography.heading(
            size: compact ? 17 : 19,
            weight: FontWeight.w600,
            color: wordColor,
            letterSpacing: -0.5,
          ),
        ),
      ],
    );
  }
}

class _PulseMarkPainter extends CustomPainter {
  final Color strokeColor;
  final Color dotColor;

  const _PulseMarkPainter({
    required this.strokeColor,
    required this.dotColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final paint = Paint()
      ..color = strokeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.1
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final path = Path()
      ..moveTo(w * 0.16, h * 0.54)
      ..lineTo(w * 0.34, h * 0.54)
      ..lineTo(w * 0.44, h * 0.28)
      ..lineTo(w * 0.56, h * 0.72)
      ..lineTo(w * 0.67, h * 0.44)
      ..lineTo(w * 0.84, h * 0.44);

    canvas.drawPath(path, paint);

    final dotPaint = Paint()
      ..color = dotColor
      ..style = PaintingStyle.fill;
    canvas.drawCircle(Offset(w * 0.84, h * 0.44), 2.4, dotPaint);
  }

  @override
  bool shouldRepaint(covariant _PulseMarkPainter oldDelegate) {
    return oldDelegate.strokeColor != strokeColor || oldDelegate.dotColor != dotColor;
  }
}

/// Top-right account pill that opens a crisp white popover on hover or click with Sign Out.
class _AccountMenuButton extends StatefulWidget {
  final String userName;
  final String? userEmail;
  final VoidCallback? onSignOut;
  final bool compact;

  const _AccountMenuButton({
    required this.userName,
    this.userEmail,
    this.onSignOut,
    this.compact = false,
  });

  @override
  State<_AccountMenuButton> createState() => _AccountMenuButtonState();
}

class _AccountMenuButtonState extends State<_AccountMenuButton> {
  final OverlayPortalController _portalController = OverlayPortalController();
  final LayerLink _layerLink = LayerLink();
  Timer? _closeTimer;
  bool _triggerHovered = false;
  bool _menuHovered = false;
  bool _signOutHovered = false;

  @override
  void dispose() {
    _closeTimer?.cancel();
    super.dispose();
  }

  String _initialFor(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return 'M';
    return trimmed[0].toUpperCase();
  }

  void _openMenu() {
    _closeTimer?.cancel();
    if (!_portalController.isShowing) {
      _portalController.show();
    }
  }

  void _closeMenuNow() {
    _closeTimer?.cancel();
    if (_portalController.isShowing) {
      _portalController.hide();
    }
  }

  void _scheduleCloseIfUnfocused() {
    _closeTimer?.cancel();
    _closeTimer = Timer(const Duration(milliseconds: 180), () {
      if (!mounted) return;
      if (!_triggerHovered && !_menuHovered) {
        _portalController.hide();
      }
    });
  }

  void _toggleMenu() {
    if (_portalController.isShowing) {
      _closeMenuNow();
    } else {
      _openMenu();
    }
  }

  @override
  Widget build(BuildContext context) {
    final pill = widget.compact
        ? Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: AppColors.ink,
              shape: BoxShape.circle,
            ),
            child: Text(
              _initialFor(widget.userName),
              style: AppTypography.heading(
                size: 13,
                weight: FontWeight.w600,
                color: AppColors.inkForeground,
                letterSpacing: 0,
              ),
            ),
          )
        : AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: AppCurves.glide,
            height: 36,
            padding: const EdgeInsets.only(left: 5, right: 12),
            decoration: BoxDecoration(
              color: _triggerHovered || _portalController.isShowing
                  ? AppColors.stoneCard
                  : AppColors.cream,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: _triggerHovered || _portalController.isShowing
                    ? AppColors.stoneStrong
                    : AppColors.stone,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: AppColors.ink,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    _initialFor(widget.userName),
                    style: AppTypography.heading(
                      size: 12,
                      weight: FontWeight.w600,
                      color: AppColors.inkForeground,
                      letterSpacing: 0,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 150),
                  child: Text(
                    widget.userName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.body(
                      size: 12.5,
                      weight: FontWeight.w600,
                      color: AppColors.ink,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 16,
                  color: AppColors.muted,
                ),
              ],
            ),
          );

    if (widget.onSignOut == null) {
      return pill;
    }

    final emailText = (widget.userEmail != null && widget.userEmail!.trim().isNotEmpty)
        ? widget.userEmail!.trim()
        : 'Preview / Local Session';

    return OverlayPortal(
      controller: _portalController,
      overlayChildBuilder: (overlayContext) {
        return Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: _closeMenuNow,
              ),
            ),
            CompositedTransformFollower(
              link: _layerLink,
              targetAnchor: Alignment.bottomRight,
              followerAnchor: Alignment.topRight,
              offset: const Offset(0, 8),
              child: MouseRegion(
                onEnter: (_) {
                  _menuHovered = true;
                  _closeTimer?.cancel();
                },
                onExit: (_) {
                  _menuHovered = false;
                  _scheduleCloseIfUnfocused();
                },
                child: Material(
                  color: Colors.transparent,
                  child: Container(
                    width: 236,
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: AppColors.stone, width: 1),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x161C1917),
                          blurRadius: 24,
                          offset: Offset(0, 10),
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.userName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.heading(
                                  size: 15,
                                  weight: FontWeight.w600,
                                  color: AppColors.ink,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                emailText,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.mono(
                                  size: 11,
                                  color: AppColors.subtle,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Divider(),
                        const SizedBox(height: 6),
                        MouseRegion(
                          cursor: SystemMouseCursors.click,
                          onEnter: (_) => setState(() => _signOutHovered = true),
                          onExit: (_) => setState(() => _signOutHovered = false),
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              _closeMenuNow();
                              widget.onSignOut?.call();
                            },
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 150),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 9,
                              ),
                              decoration: BoxDecoration(
                                color: _signOutHovered
                                    ? AppColors.destructiveSoft
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.logout_rounded,
                                    size: 16,
                                    color: AppColors.destructive,
                                  ),
                                  const SizedBox(width: 9),
                                  Text(
                                    'Sign Out',
                                    style: AppTypography.body(
                                      size: 13,
                                      weight: FontWeight.w600,
                                      color: AppColors.destructive,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
      child: CompositedTransformTarget(
        link: _layerLink,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) {
            setState(() => _triggerHovered = true);
            _openMenu();
          },
          onExit: (_) {
            setState(() => _triggerHovered = false);
            _scheduleCloseIfUnfocused();
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _toggleMenu,
            child: pill,
          ),
        ),
      ),
    );
  }
}

/// Fixed top header shared across all 4 main tabs:
/// Brand on the left, centered navigation pill, and patient account menu on the right.
class MedWayMainHeader extends StatelessWidget {
  final Widget navPill;
  final String userName;
  final String? userEmail;
  final VoidCallback? onSignOut;

  const MedWayMainHeader({
    super.key,
    required this.navPill,
    required this.userName,
    this.userEmail,
    this.onSignOut,
  });

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final horizontal = width >= 900 ? 32.0 : 16.0;
    final isWide = width >= 680;

    return Container(
      decoration: const BoxDecoration(
        color: AppColors.background,
        border: Border(bottom: BorderSide(color: AppColors.stone, width: 1)),
      ),
      child: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1320),
            child: SizedBox(
              width: double.infinity,
              height: 68,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: horizontal),
                child: isWide
                    ? Stack(
                        alignment: Alignment.center,
                        children: [
                          const Align(
                            alignment: Alignment.centerLeft,
                            child: MedWayBrandMark(),
                          ),
                          Align(
                            alignment: Alignment.center,
                            child: navPill,
                          ),
                          if (userName.trim().isNotEmpty)
                            Align(
                              alignment: Alignment.centerRight,
                              child: _AccountMenuButton(
                                userName: userName,
                                userEmail: userEmail,
                                onSignOut: onSignOut,
                              ),
                            ),
                        ],
                      )
                    : Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const MedWayBrandMark(compact: true),
                          Flexible(child: Center(child: navPill)),
                          if (userName.trim().isNotEmpty)
                            _AccountMenuButton(
                              userName: userName,
                              userEmail: userEmail,
                              onSignOut: onSignOut,
                              compact: true,
                            ),
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Clean 64px top bar for pushed detail sub-screens (e.g. Report Detail, Clinical Documents).
class MedWayTopBar extends StatelessWidget {
  final String? screenLabel;
  final String? userName;
  final List<Widget> actions;
  final bool showBack;
  final VoidCallback? onBack;

  const MedWayTopBar({
    super.key,
    this.screenLabel,
    this.userName,
    this.actions = const [],
    this.showBack = false,
    this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final horizontal = width >= 900 ? 32.0 : 16.0;

    return Container(
      decoration: const BoxDecoration(
        color: AppColors.background,
        border: Border(bottom: BorderSide(color: AppColors.stone, width: 1)),
      ),
      child: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1320),
            child: SizedBox(
              width: double.infinity,
              height: 64,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: horizontal),
                child: Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          if (showBack) ...[
                            PillButton(
                              label: 'Back',
                              icon: Icons.arrow_back_rounded,
                              variant: PillButtonVariant.outline,
                              compact: true,
                              onPressed: onBack ?? () => Navigator.of(context).maybePop(),
                            ),
                            const SizedBox(width: 14),
                          ],
                          const MedWayBrandMark(),
                        ],
                      ),
                    ),
                    const SizedBox(width: 16),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (int i = 0; i < actions.length; i++) ...[
                          if (i > 0) const SizedBox(width: 8),
                          actions[i],
                        ],
                        if (userName != null && userName!.trim().isNotEmpty) ...[
                          if (actions.isNotEmpty) const SizedBox(width: 12),
                          _AccountMenuButton(userName: userName!),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Laptop-friendly centered container with generous horizontal rhythm.
class PageContainer extends StatelessWidget {
  final Widget child;
  final double maxWidth;
  final double bottomPadding;
  final double topPadding;
  final bool expandHeight;

  const PageContainer({
    super.key,
    required this.child,
    this.maxWidth = 1320,
    this.bottomPadding = 36,
    this.topPadding = 28,
    this.expandHeight = false,
  });

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final horizontal = width >= 900 ? 32.0 : 16.0;

    final padded = Padding(
      padding: EdgeInsets.fromLTRB(horizontal, topPadding, horizontal, bottomPadding),
      child: child,
    );

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: expandHeight ? SizedBox.expand(child: padded) : padded,
      ),
    );
  }
}

/// SunMac / Surge page intro: amber overline + rule above a light/semibold Outfit display lead.
class PageHeader extends StatelessWidget {
  final String overline;
  final String titlePrefix;
  final String titleEmphasis;
  final String? subtitle;
  final Widget? trailing;

  const PageHeader({
    super.key,
    required this.overline,
    required this.titlePrefix,
    required this.titleEmphasis,
    this.subtitle,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.sizeOf(context).width >= 760;

    final leftContent = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 28,
          height: 1.5,
          color: AppColors.accent,
        ),
        const SizedBox(height: 6),
        Text(
          overline.toUpperCase(),
          style: AppTypography.heading(
            size: 11,
            weight: FontWeight.w600,
            color: AppColors.accent,
            letterSpacing: 2.2,
          ),
        ),
        const SizedBox(height: 8),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: titlePrefix,
                style: AppTypography.heading(
                  size: isWide ? 34 : 26,
                  weight: FontWeight.w300,
                  color: AppColors.ink,
                  letterSpacing: -0.8,
                  height: 1.15,
                ),
              ),
              TextSpan(
                text: titleEmphasis,
                style: AppTypography.heading(
                  size: isWide ? 34 : 26,
                  weight: FontWeight.w600,
                  color: AppColors.ink,
                  letterSpacing: -0.8,
                  height: 1.15,
                ),
              ),
            ],
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 6),
          Text(
            subtitle!,
            style: AppTypography.body(
              size: 14,
              color: AppColors.muted,
            ),
          ),
        ],
      ],
    );

    if (trailing == null) return leftContent;

    if (!isWide) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          leftContent,
          const SizedBox(height: 16),
          trailing!,
        ],
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(child: leftContent),
        const SizedBox(width: 24),
        trailing!,
      ],
    );
  }
}

/// Crisp white editorial card with optional Surge `.card-lift` hover elevation.
class HoverCard extends StatefulWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final bool liftOnHover;
  final VoidCallback? onTap;
  final Color? backgroundColor;
  final Color? borderColor;
  final double borderRadius;

  const HoverCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(24),
    this.liftOnHover = false,
    this.onTap,
    this.backgroundColor,
    this.borderColor,
    this.borderRadius = 20,
  });

  @override
  State<HoverCard> createState() => _HoverCardState();
}

class _HoverCardState extends State<HoverCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final activeLift = (widget.liftOnHover || widget.onTap != null) && _hovered;
    final bg = widget.backgroundColor ?? AppColors.surface;
    final border = activeLift
        ? Colors.transparent
        : (widget.borderColor ?? AppColors.stone);

    final box = AnimatedContainer(
      duration: const Duration(milliseconds: 280),
      curve: AppCurves.glide,
      transform: activeLift
          ? Matrix4.translationValues(0, -4, 0)
          : Matrix4.identity(),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(widget.borderRadius),
        border: Border.all(color: border, width: 1),
        boxShadow: activeLift
            ? const [
                BoxShadow(
                  color: Color(0x141C1917),
                  blurRadius: 28,
                  offset: Offset(0, 14),
                ),
              ]
            : const [
                BoxShadow(
                  color: Color(0x061C1917),
                  blurRadius: 8,
                  offset: Offset(0, 2),
                ),
              ],
      ),
      child: Padding(
        padding: widget.padding,
        child: widget.child,
      ),
    );

    if (widget.onTap == null && !widget.liftOnHover) {
      return box;
    }

    return MouseRegion(
      cursor: widget.onTap != null ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: widget.onTap != null
          ? GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onTap,
              child: box,
            )
          : box,
    );
  }
}

enum BentoTone { black, cream, stone, white }

/// Bento summary card matching SunMac's TrustHighlightsBento & Surge's BentoRow.
class BentoStatCard extends StatefulWidget {
  final BentoTone tone;
  final String label;
  final String value;
  final String? suffix;
  final IconData icon;
  final Widget? footer;
  final Widget? topRightBadge;
  final VoidCallback? onTap;

  const BentoStatCard({
    super.key,
    required this.tone,
    required this.label,
    required this.value,
    this.suffix,
    required this.icon,
    this.footer,
    this.topRightBadge,
    this.onTap,
  });

  @override
  State<BentoStatCard> createState() => _BentoStatCardState();
}

class _BentoStatCardState extends State<BentoStatCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final Color bg;
    final Color fg;
    final Color labelColor;
    final Color border;

    switch (widget.tone) {
      case BentoTone.black:
        bg = AppColors.pureBlack;
        fg = AppColors.inkForeground;
        labelColor = const Color(0xFFA8A29E);
        border = AppColors.pureBlack;
        break;
      case BentoTone.cream:
        bg = AppColors.cream;
        fg = AppColors.ink;
        labelColor = AppColors.muted;
        border = AppColors.stone;
        break;
      case BentoTone.stone:
        bg = AppColors.stoneCard;
        fg = AppColors.ink;
        labelColor = AppColors.muted;
        border = AppColors.stone;
        break;
      case BentoTone.white:
        bg = AppColors.surface;
        fg = AppColors.ink;
        labelColor = AppColors.muted;
        border = AppColors.stone;
        break;
    }

    final card = AnimatedContainer(
      duration: const Duration(milliseconds: 280),
      curve: AppCurves.glide,
      transform: _hovered
          ? Matrix4.translationValues(0, -4, 0)
          : Matrix4.identity(),
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(
          color: _hovered && widget.tone != BentoTone.black ? Colors.transparent : border,
          width: 1,
        ),
        boxShadow: _hovered
            ? const [
                BoxShadow(
                  color: Color(0x181C1917),
                  blurRadius: 28,
                  offset: Offset(0, 14),
                ),
              ]
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  widget.label.toUpperCase(),
                  style: AppTypography.body(
                    size: 11,
                    weight: FontWeight.w700,
                    color: labelColor,
                    letterSpacing: 1.5,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              widget.topRightBadge ??
                  Icon(
                    widget.icon,
                    size: 20,
                    color: AppColors.accent,
                  ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Flexible(
                child: Text(
                  widget.value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.heading(
                    size: 40,
                    weight: FontWeight.w700,
                    color: fg,
                    letterSpacing: -1.2,
                    height: 1.0,
                    tabular: true,
                  ),
                ),
              ),
              if (widget.suffix != null && widget.suffix!.isNotEmpty) ...[
                const SizedBox(width: 4),
                Text(
                  widget.suffix!,
                  style: AppTypography.heading(
                    size: 18,
                    weight: FontWeight.w600,
                    color: AppColors.accent,
                    letterSpacing: -0.3,
                  ),
                ),
              ],
            ],
          ),
          if (widget.footer != null) ...[
            const SizedBox(height: 12),
            widget.footer!,
          ],
        ],
      ),
    );

    return MouseRegion(
      cursor: widget.onTap != null ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: widget.onTap != null
          ? GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onTap,
              child: card,
            )
          : card,
    );
  }
}

enum PillButtonVariant { ink, primary, outline, destructive }

/// Full-pill button with SunMac/Surge hover transitions (ink turns amber on hover).
class PillButton extends StatefulWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final PillButtonVariant variant;
  final bool compact;
  final bool fullWidth;
  final bool loading;

  const PillButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.variant = PillButtonVariant.ink,
    this.compact = false,
    this.fullWidth = false,
    this.loading = false,
  });

  @override
  State<PillButton> createState() => _PillButtonState();
}

class _PillButtonState extends State<PillButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null && !widget.loading;

    Color bg;
    Color fg;
    Color border;

    switch (widget.variant) {
      case PillButtonVariant.ink:
        bg = _hovered && enabled ? AppColors.accent : AppColors.ink;
        fg = AppColors.inkForeground;
        border = Colors.transparent;
        break;
      case PillButtonVariant.primary:
        bg = _hovered && enabled ? AppColors.accentStrong : AppColors.accent;
        fg = AppColors.inkForeground;
        border = Colors.transparent;
        break;
      case PillButtonVariant.outline:
        bg = _hovered && enabled ? AppColors.cream : AppColors.surface;
        fg = AppColors.ink;
        border = _hovered && enabled ? AppColors.stoneStrong : AppColors.stone;
        break;
      case PillButtonVariant.destructive:
        bg = _hovered && enabled ? AppColors.destructiveSoft : AppColors.surface;
        fg = AppColors.destructive;
        border = AppColors.destructiveBorder;
        break;
    }

    if (!enabled) {
      bg = bg.withValues(alpha: 0.55);
      fg = fg.withValues(alpha: 0.7);
    }

    final content = AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: AppCurves.glide,
      height: widget.compact ? 34 : 44,
      padding: EdgeInsets.symmetric(horizontal: widget.compact ? 14 : 20),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: border, width: 1),
      ),
      child: Row(
        mainAxisSize: widget.fullWidth ? MainAxisSize.max : MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (widget.loading) ...[
            SizedBox(
              width: 15,
              height: 15,
              child: CircularProgressIndicator(strokeWidth: 2, color: fg),
            ),
            const SizedBox(width: 8),
          ] else if (widget.icon != null) ...[
            Icon(widget.icon, size: widget.compact ? 15 : 17, color: fg),
            const SizedBox(width: 7),
          ],
          Flexible(
            child: Text(
              widget.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.body(
                size: widget.compact ? 12.5 : 13.5,
                weight: FontWeight.w600,
                color: fg,
              ),
            ),
          ),
        ],
      ),
    );

    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? widget.onPressed : null,
        child: widget.fullWidth ? SizedBox(width: double.infinity, child: content) : content,
      ),
    );
  }
}

/// Filter / selector pill matching Surge's `.filter-chip` / `.filter-chip--active`.
class FilterChipPill extends StatefulWidget {
  final String label;
  final IconData? icon;
  final bool active;
  final VoidCallback onTap;

  const FilterChipPill({
    super.key,
    required this.label,
    this.icon,
    required this.active,
    required this.onTap,
  });

  @override
  State<FilterChipPill> createState() => _FilterChipPillState();
}

class _FilterChipPillState extends State<FilterChipPill> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final bg = widget.active
        ? AppColors.ink
        : (_hovered ? AppColors.cream : AppColors.surface);
    final fg = widget.active ? AppColors.inkForeground : AppColors.ink;
    final border = widget.active
        ? AppColors.ink
        : (_hovered ? AppColors.stoneStrong : AppColors.stone);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: AppCurves.glide,
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 13),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: border, width: 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.icon != null) ...[
                Icon(widget.icon, size: 14, color: fg),
                const SizedBox(width: 6),
              ],
              Text(
                widget.label,
                style: AppTypography.body(
                  size: 12.5,
                  weight: FontWeight.w600,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum StatusTone { positive, warning, destructive, info, neutral, amber }

/// Crisp 1px-bordered status pill with optional status dot.
class StatusBadge extends StatelessWidget {
  final String label;
  final StatusTone tone;
  final bool showDot;
  final IconData? icon;

  const StatusBadge({
    super.key,
    required this.label,
    this.tone = StatusTone.neutral,
    this.showDot = false,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final Color bg;
    final Color fg;
    final Color border;

    switch (tone) {
      case StatusTone.positive:
        bg = AppColors.positiveSoft;
        fg = AppColors.positive;
        border = AppColors.positiveBorder;
        break;
      case StatusTone.warning:
        bg = AppColors.warningSoft;
        fg = AppColors.warning;
        border = AppColors.warningBorder;
        break;
      case StatusTone.destructive:
        bg = AppColors.destructiveSoft;
        fg = AppColors.destructive;
        border = AppColors.destructiveBorder;
        break;
      case StatusTone.info:
        bg = AppColors.infoSoft;
        fg = AppColors.info;
        border = AppColors.infoBorder;
        break;
      case StatusTone.amber:
        bg = AppColors.accentSoft;
        fg = AppColors.accentStrong;
        border = AppColors.accentBorder;
        break;
      case StatusTone.neutral:
        bg = AppColors.cream;
        fg = AppColors.muted;
        border = AppColors.stone;
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: border, width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showDot) ...[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
          ] else if (icon != null) ...[
            Icon(icon, size: 12, color: fg),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: AppTypography.body(
              size: 11,
              weight: FontWeight.w700,
              color: fg,
              letterSpacing: 0.4,
            ),
          ),
        ],
      ),
    );
  }
}

/// Smooth glide-up entrance matching Surge's `.reveal`.
class SmoothReveal extends StatelessWidget {
  final Widget child;
  final Duration duration;
  final double offsetY;

  const SmoothReveal({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 420),
    this.offsetY = 12,
  });

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: duration,
      curve: AppCurves.glide,
      builder: (context, value, child) {
        return Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, (1 - value) * offsetY),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}

/// Surge-inspired laptop split authentication shell:
/// Left pure-black editorial column on >= 900px, crisp white form column on the right.
class AuthSplitShell extends StatelessWidget {
  final Widget form;
  final VoidCallback? onBack;

  const AuthSplitShell({
    super.key,
    required this.form,
    this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.sizeOf(context).width >= 900;

    final formPane = SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (onBack != null || !isWide) ...[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      if (!isWide) const MedWayBrandMark() else const SizedBox.shrink(),
                      if (onBack != null)
                        PillButton(
                          label: 'Back',
                          icon: Icons.arrow_back_rounded,
                          variant: PillButtonVariant.outline,
                          compact: true,
                          onPressed: onBack,
                        ),
                    ],
                  ),
                  const SizedBox(height: 24),
                ],
                form,
              ],
            ),
          ),
        ),
      ),
    );

    if (!isWide) {
      return Scaffold(
        backgroundColor: AppColors.background,
        body: formPane,
      );
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Row(
        children: [
          Expanded(
            flex: 5,
            child: Container(
              color: AppColors.pureBlack,
              padding: const EdgeInsets.all(48),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const MedWayBrandMark(darkSurface: true),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'CARDIAC MONITORING PLATFORM',
                        style: AppTypography.mono(
                          size: 11,
                          weight: FontWeight.w600,
                          color: AppColors.accent,
                          letterSpacing: 1.8,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        'MedWay.',
                        style: AppTypography.heading(
                          size: 64,
                          weight: FontWeight.w600,
                          color: AppColors.inkForeground,
                          letterSpacing: -2.0,
                          height: 0.95,
                        ),
                      ),
                      const SizedBox(height: 18),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 440),
                        child: Text(
                          'Continuous optical PPG heart-rate telemetry, local RAG clinical analysis, and physician-ready PDF reporting in one quiet workspace.',
                          style: AppTypography.body(
                            size: 15,
                            color: const Color(0xFFA8A29E),
                            height: 1.6,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const Column(
                    children: [
                      _AuthFeatureLine(
                        index: '01',
                        title: 'USB Serial Telemetry',
                        detail: '30-240 BPM range validation with 30-sample noise filtering.',
                      ),
                      Divider(color: Color(0xFF262626), height: 24),
                      _AuthFeatureLine(
                        index: '02',
                        title: 'AST-Validated Clinical RAG',
                        detail: 'Local Ollama + pgvector grounded in your private records.',
                      ),
                      Divider(color: Color(0xFF262626), height: 24),
                      _AuthFeatureLine(
                        index: '03',
                        title: 'Physician PDF Reports',
                        detail: 'Structured clinical summaries exported directly via ReportLab.',
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            flex: 5,
            child: Container(
              color: AppColors.background,
              child: formPane,
            ),
          ),
        ],
      ),
    );
  }
}

class _AuthFeatureLine extends StatelessWidget {
  final String index;
  final String title;
  final String detail;

  const _AuthFeatureLine({
    required this.index,
    required this.title,
    required this.detail,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          index,
          style: AppTypography.mono(
            size: 12,
            weight: FontWeight.w600,
            color: AppColors.accent,
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: AppTypography.heading(
                  size: 15,
                  weight: FontWeight.w600,
                  color: AppColors.inkForeground,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                detail,
                style: AppTypography.body(
                  size: 12.5,
                  color: const Color(0xFFA8A29E),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
