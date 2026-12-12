import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/tv_mode_service.dart';
import 'app_tokens.dart';

/// Scrolls [context] (the currently-watching episode/part item) into view inside
/// its enclosing [Scrollable] on the next frame.
///
/// Used to auto-scroll episode lists to the resume / currently-playing item on
/// open and when switching source groups. [alignment] 0.25 keeps the item near
/// the top once revealed.
void scrollItemIntoView(
  BuildContext context, {
  double alignment = 0.25,
  Duration duration = const Duration(milliseconds: 350),
}) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!context.mounted) return;
    if (Scrollable.maybeOf(context) == null) return;
    Scrollable.ensureVisible(
      context,
      alignment: alignment,
      duration: duration,
      curve: Curves.easeOutCubic,
    );
  });
}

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
  final bool enabled;
  final Color? focusColor;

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
    this.enabled = true,
    this.focusColor,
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
    final isFocusVisualActive = DeviceProfile().isTvDevice ||
        FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
    final showRing =
        widget.enabled && widget.showFocusBorder && _isFocused && isFocusVisualActive;
    final ringColor = widget.focusColor ?? AppColors.accent;

    return Focus(
      focusNode: widget.focusNode,
      autofocus: widget.enabled && widget.autofocus,
      canRequestFocus: widget.enabled,
      onFocusChange: _handleFocusChanged,
      onKeyEvent: (node, event) {
        if (!widget.enabled) return KeyEventResult.ignored;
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
        onTap: widget.enabled ? widget.onPressed : null,
        onLongPress: widget.enabled ? widget.onLongPress : null,
        child: AnimatedContainer(
          duration: AppDurations.focus,
          foregroundDecoration: showRing
              ? BoxDecoration(
                  borderRadius: effectiveRadius,
                  border: Border.all(color: ringColor, width: 2.2),
                  boxShadow: [
                    BoxShadow(
                      color: ringColor.withValues(alpha: 0.38),
                      blurRadius: 10,
                      spreadRadius: 1.5,
                    ),
                  ],
                )
              : null,
          transformAlignment: Alignment.center,
          transform: widget.enabled &&
                  _isFocused &&
                  isFocusVisualActive &&
                  widget.focusScale != 1.0
              ? Matrix4.diagonal3Values(widget.focusScale, widget.focusScale, 1.0)
              : Matrix4.identity(),
          child: widget.child,
        ),
      ),
    );
  }
}

/// Single-focus-stop icon button for TV remotes & touch.
/// Avoids nesting Material `IconButton` inside `TvFocusableButton`.
class TvFocusableIconButton extends StatelessWidget {
  final Widget icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final double size;
  final double focusScale;
  final BorderRadius? borderRadius;
  final BoxDecoration? decoration;
  final Color? focusColor;
  final bool autofocus;
  final FocusNode? focusNode;

  const TvFocusableIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.size = 40,
    this.focusScale = 1.06,
    this.borderRadius,
    this.decoration,
    this.focusColor,
    this.autofocus = false,
    this.focusNode,
  });

  @override
  Widget build(BuildContext context) {
    final radius = borderRadius ?? BorderRadius.circular(size / 2);
    final body = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: decoration,
      child: icon,
    );

    final focusable = TvFocusableButton(
      focusNode: focusNode,
      autofocus: autofocus,
      enabled: onPressed != null,
      focusScale: focusScale,
      borderRadius: radius,
      focusColor: focusColor,
      onPressed: onPressed ?? () {},
      child: body,
    );

    if (tooltip != null && tooltip!.isNotEmpty) {
      return Semantics(
        button: true,
        enabled: onPressed != null,
        label: tooltip,
        child: Tooltip(
          message: tooltip!,
          child: focusable,
        ),
      );
    }

    return Semantics(
      button: true,
      enabled: onPressed != null,
      child: focusable,
    );
  }
}

/// Search `TextField` guarded on Android TV so D-pad navigation focuses the
/// search bar without immediately popping up the on-screen keyboard until
/// the user explicitly presses Select / Enter / taps.
class TvFocusableSearchField extends StatefulWidget {
  final TextEditingController controller;
  final FocusNode? focusNode;
  final InputDecoration decoration;
  final TextStyle? style;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final TextInputAction textInputAction;
  final BorderRadius? borderRadius;

  const TvFocusableSearchField({
    super.key,
    required this.controller,
    required this.decoration,
    this.focusNode,
    this.style,
    this.onChanged,
    this.onSubmitted,
    this.textInputAction = TextInputAction.search,
    this.borderRadius,
  });

  @override
  State<TvFocusableSearchField> createState() => _TvFocusableSearchFieldState();
}

class _TvFocusableSearchFieldState extends State<TvFocusableSearchField> {
  final FocusNode _wrapperFocusNode = FocusNode();
  FocusNode? _ownedTextFocusNode;
  bool _isEditing = false;

  FocusNode get _textFocusNode =>
      widget.focusNode ?? (_ownedTextFocusNode ??= FocusNode());

  @override
  void initState() {
    super.initState();
    _textFocusNode.addListener(_onTextFocusChanged);
  }

  @override
  void didUpdateWidget(covariant TvFocusableSearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      (oldWidget.focusNode ?? _ownedTextFocusNode)?.removeListener(_onTextFocusChanged);
      _textFocusNode.addListener(_onTextFocusChanged);
    }
  }

  void _onTextFocusChanged() {
    if (!_textFocusNode.hasFocus && _isEditing && mounted) {
      setState(() => _isEditing = false);
    }
  }

  void _enterEditMode() {
    if (!DeviceProfile().isTvDevice) return;
    if (!_isEditing) {
      setState(() => _isEditing = true);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _textFocusNode.requestFocus();
      }
    });
  }

  void _exitEditMode() {
    if (!_isEditing) return;
    setState(() => _isEditing = false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _wrapperFocusNode.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    _textFocusNode.removeListener(_onTextFocusChanged);
    _wrapperFocusNode.dispose();
    _ownedTextFocusNode?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isTv = DeviceProfile().isTvDevice;
    if (!isTv) {
      return TextField(
        controller: widget.controller,
        focusNode: widget.focusNode,
        style: widget.style,
        textInputAction: widget.textInputAction,
        decoration: widget.decoration,
        onChanged: widget.onChanged,
        onSubmitted: widget.onSubmitted,
      );
    }

    final textField = Focus(
      onKeyEvent: (node, event) {
        if (_isEditing &&
            event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.escape ||
                event.logicalKey == LogicalKeyboardKey.goBack)) {
          _exitEditMode();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: TextField(
        controller: widget.controller,
        focusNode: _textFocusNode,
        readOnly: !_isEditing,
        canRequestFocus: _isEditing,
        style: widget.style,
        textInputAction: widget.textInputAction,
        decoration: widget.decoration,
        onChanged: widget.onChanged,
        onSubmitted: (val) {
          widget.onSubmitted?.call(val);
          _exitEditMode();
        },
        onTap: _enterEditMode,
      ),
    );

    if (_isEditing) {
      return textField;
    }

    return TvFocusableButton(
      focusNode: _wrapperFocusNode,
      focusScale: 1.01,
      borderRadius: widget.borderRadius ?? BorderRadius.circular(AppRadius.control),
      onPressed: _enterEditMode,
      child: ExcludeFocus(
        child: IgnorePointer(
          child: textField,
        ),
      ),
    );
  }
}
