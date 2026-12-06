import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Top header pill navigation bar with a sliding dark `#1C1917` blob,
/// matching SunMac Solar's NavPillMenu and Surge's NavPill (text-only full labels).
class CustomBottomNavBar extends StatefulWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;

  const CustomBottomNavBar({
    super.key,
    required this.currentIndex,
    required this.onTap,
  });

  @override
  State<CustomBottomNavBar> createState() => _CustomBottomNavBarState();
}

class _CustomBottomNavBarState extends State<CustomBottomNavBar> {
  static const List<String> _labels = [
    'Dashboard',
    'AI Assistant',
    'Reports',
    'Profile',
  ];

  final GlobalKey _stackKey = GlobalKey();
  late final List<GlobalKey> _itemKeys =
      List.generate(_labels.length, (_) => GlobalKey());

  int? _hoveredIndex;
  Rect? _blobRect;
  bool _hasMeasured = false;
  bool _animateNext = false;

  int get _targetIndex => _hoveredIndex ?? widget.currentIndex;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _measureTarget(animate: false));
  }

  @override
  void didUpdateWidget(covariant CustomBottomNavBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentIndex != widget.currentIndex) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _measureTarget(animate: true));
    }
  }

  void _measureTarget({required bool animate}) {
    if (!mounted) return;
    final stackBox = _stackKey.currentContext?.findRenderObject() as RenderBox?;
    final itemBox =
        _itemKeys[_targetIndex].currentContext?.findRenderObject() as RenderBox?;
    if (stackBox == null || itemBox == null || !stackBox.hasSize || !itemBox.hasSize) {
      return;
    }

    final offset = itemBox.localToGlobal(Offset.zero, ancestor: stackBox);
    final nextRect = offset & itemBox.size;

    if (_blobRect != nextRect || !_hasMeasured) {
      setState(() {
        _animateNext = animate && _hasMeasured;
        _blobRect = nextRect;
        _hasMeasured = true;
      });
    }
  }

  void _onHoverChange(int? index) {
    if (_hoveredIndex == index) return;
    setState(() {
      _hoveredIndex = index;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _measureTarget(animate: true));
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppColors.stone, width: 1),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A1C1917),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: MouseRegion(
        onExit: (_) => _onHoverChange(null),
        child: Stack(
          key: _stackKey,
          alignment: Alignment.centerLeft,
          children: [
            if (_blobRect != null)
              AnimatedPositioned(
                duration: _animateNext
                    ? const Duration(milliseconds: 340)
                    : Duration.zero,
                curve: AppCurves.glide,
                left: _blobRect!.left,
                top: _blobRect!.top,
                width: _blobRect!.width,
                height: _blobRect!.height,
                child: IgnorePointer(
                  child: Container(
                    decoration: BoxDecoration(
                      color: AppColors.ink,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
              ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: List.generate(_labels.length, (index) {
                final label = _labels[index];
                final isCurrent = index == widget.currentIndex;
                final isTarget = _targetIndex == index;
                final showFallbackBg = !_hasMeasured && isCurrent;

                return MouseRegion(
                  cursor: SystemMouseCursors.click,
                  onEnter: (_) => _onHoverChange(index),
                  child: GestureDetector(
                    key: _itemKeys[index],
                    behavior: HitTestBehavior.opaque,
                    onTap: () => widget.onTap(index),
                    child: Container(
                      decoration: showFallbackBg
                          ? BoxDecoration(
                              color: AppColors.ink,
                              borderRadius: BorderRadius.circular(999),
                            )
                          : null,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      child: AnimatedDefaultTextStyle(
                        duration: const Duration(milliseconds: 140),
                        style: AppTypography.body(
                          size: 13.5,
                          weight: FontWeight.w600,
                          color: isTarget
                              ? AppColors.inkForeground
                              : AppColors.muted,
                        ),
                        child: Text(label),
                      ),
                    ),
                  ),
                );
              }),
            ),
          ],
        ),
      ),
    );
  }
}
