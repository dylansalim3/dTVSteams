import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'app_tokens.dart';

/// Unified D-pad / Remote / Keyboard + Touch focusable wrapper.
///
/// On touch phones (Android Phone & iPhone) this renders transparently with
/// normal tap behavior and zero visual clutter. When navigated via an Android TV
/// remote / D-pad / hardware keyboard, it:
/// - Draws a high-contrast accent focus ring + subtle scale lift
/// - Smoothly scrolls the enclosing scrollable into view
/// - Activates [onPressed] on Select / Enter / Space / Gamepad A
/// - Optionally activates [onLongPress] via long-press or ContextMenu key
class TvFocusableButton extends StatefulWidget {
  final Widget child;
  final VoidCallback onPressed;
  final VoidCallback? onLongPress;
  final bool autofocus;
  final double focusScale;
  final BorderRadius? borderRadius;
  final bool showFocusBorder;
  final FocusNode? focusNode;
  final bool handleSpaceKey;

  const TvFocusableButton({
    super.key,
    required this.child,
    required this.onPressed,
    this.onLongPress,
    this.autofocus = false,
    this.focusScale = 1.04,
    this.borderRadius,
    this.showFocusBorder = true,
    this.focusNode,
    this.handleSpaceKey = true,
  });

  @override
  State<TvFocusableButton> createState() => _TvFocusableButtonState();
}

class _TvFocusableButtonState extends State<TvFocusableButton> {
  bool _isFocused = false;

  void _handleFocusChanged(bool focused) {
    if (_isFocused != focused) {
      setState(() => _isFocused = focused);
    }
    if (focused) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_isFocused) return;
        if (Scrollable.maybeOf(context) != null) {
          Scrollable.ensureVisible(
            context,
            alignment: 0.35,
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOut,
          );
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    AppColors.watch(context);
    final effectiveRadius = widget.borderRadius ?? BorderRadius.circular(AppRadius.card);
    final showRing = widget.showFocusBorder && _isFocused;

    return Focus(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      onFocusChange: _handleFocusChanged,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent) {
          final key = event.logicalKey;
          final isSelect = key == LogicalKeyboardKey.select ||
              key == LogicalKeyboardKey.enter ||
              key == LogicalKeyboardKey.numpadEnter ||
              key == LogicalKeyboardKey.gameButtonA ||
              (widget.handleSpaceKey && key == LogicalKeyboardKey.space);
          if (isSelect) {
            widget.onPressed();
            return KeyEventResult.handled;
          }
          if (widget.onLongPress != null &&
              (key == LogicalKeyboardKey.contextMenu ||
                  key == LogicalKeyboardKey.info ||
                  key == LogicalKeyboardKey.gameButtonX)) {
            widget.onLongPress!();
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onPressed,
        onLongPress: widget.onLongPress,
        child: AnimatedContainer(
          duration: AppDurations.focus,
          foregroundDecoration: showRing
              ? BoxDecoration(
                  borderRadius: effectiveRadius,
                  border: Border.all(color: AppColors.accent, width: 2.2),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.accent.withValues(alpha: 0.38),
                      blurRadius: 10,
                      spreadRadius: 1.5,
                    ),
                  ],
                )
              : null,
          transformAlignment: Alignment.center,
          transform: _isFocused && widget.focusScale != 1.0
              ? Matrix4.diagonal3Values(widget.focusScale, widget.focusScale, 1.0)
              : Matrix4.identity(),
          child: widget.child,
        ),
      ),
    );
  }
}
