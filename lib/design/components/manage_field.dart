import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_tokens.dart';
import '../app_type.dart';
import '../motion.dart';

/// The v2 text field: raised fill, 12 dp corners, and a border that eases to
/// the accent while focused. Replaces the default Material outline.
class ManageField extends StatefulWidget {
  const ManageField({
    super.key,
    this.controller,
    this.focusNode,
    this.label,
    this.hint,
    this.prefixText,
    this.suffixText,
    this.prefixIcon,
    this.accent,
    this.mono = false,
    this.enabled = true,
    this.autofocus = false,
    this.keyboardType,
    this.inputFormatters,
    this.onChanged,
    this.onSubmitted,
    this.obscureText = false,
    this.suffix,
    this.errorText,
    this.textInputAction,
    this.autofillHints,
    this.textCapitalization = TextCapitalization.none,
  });

  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String? label;
  final String? hint;
  final String? prefixText;
  final String? suffixText;
  final IconData? prefixIcon;

  /// Focus colour. Defaults to the brand colour.
  final Color? accent;

  /// Digits and amounts use the mono face.
  final bool mono;
  final bool enabled;
  final bool autofocus;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  /// Hides the text (passwords).
  final bool obscureText;

  /// A trailing widget, such as a show/hide button.
  final Widget? suffix;

  /// Shown under the field in the danger colour; the border turns danger too.
  final String? errorText;
  final TextInputAction? textInputAction;
  final Iterable<String>? autofillHints;
  final TextCapitalization textCapitalization;

  @override
  State<ManageField> createState() => _ManageFieldState();
}

class _ManageFieldState extends State<ManageField> {
  FocusNode? _own;
  FocusNode get _node => widget.focusNode ?? (_own ??= FocusNode());
  bool _focused = false;

  void _onFocus() {
    if (mounted && _focused != _node.hasFocus) setState(() => _focused = _node.hasFocus);
  }

  @override
  void initState() {
    super.initState();
    _node.addListener(_onFocus);
  }

  @override
  void didUpdateWidget(ManageField old) {
    super.didUpdateWidget(old);
    if (old.focusNode != widget.focusNode) {
      (old.focusNode ?? _own)?.removeListener(_onFocus);
      _node.addListener(_onFocus);
    }
  }

  @override
  void dispose() {
    _node.removeListener(_onFocus);
    _own?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final ring = widget.accent ?? t.brand;
    final text = widget.mono ? AppType.mono(size: 14, color: t.ink) : AppType.sans(size: 15, color: t.ink);
    final hasError = widget.errorText != null && widget.errorText!.isNotEmpty;
    final box = AnimatedContainer(
      duration: Motion.scaled(context, Motion.press),
      curve: Motion.smooth,
      decoration: BoxDecoration(
        color: t.raised,
        borderRadius: BorderRadius.circular(AppTokens.rControl),
        border: Border.all(color: hasError ? t.danger : (_focused ? ring : t.line), width: (_focused || hasError) ? 1.6 : 1),
      ),
      child: TextField(
        controller: widget.controller,
        focusNode: _node,
        enabled: widget.enabled,
        autofocus: widget.autofocus,
        keyboardType: widget.keyboardType,
        inputFormatters: widget.inputFormatters,
        onChanged: widget.onChanged,
        onSubmitted: widget.onSubmitted,
        obscureText: widget.obscureText,
        textInputAction: widget.textInputAction,
        autofillHints: widget.autofillHints,
        textCapitalization: widget.textCapitalization,
        style: text,
        cursorColor: ring,
        decoration: InputDecoration(
          isDense: true,
          labelText: widget.label,
          labelStyle: AppType.sans(size: 13, color: _focused ? ring : t.inkMuted),
          floatingLabelStyle: AppType.sans(size: 12, weight: FontWeight.w700, color: _focused ? ring : t.inkMuted),
          hintText: widget.hint,
          hintStyle: AppType.sans(size: 14, color: t.inkFaint),
          prefixText: widget.prefixText,
          prefixStyle: text,
          suffixText: widget.suffixText,
          suffixStyle: text,
          suffixIcon: widget.suffix,
          prefixIcon: widget.prefixIcon == null ? null : Icon(widget.prefixIcon, color: t.inkMuted),
          contentPadding: const EdgeInsets.symmetric(horizontal: AppTokens.s16, vertical: 14),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          disabledBorder: InputBorder.none,
        ),
      ),
    );
    if (!hasError) return box;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        box,
        Padding(
          padding: const EdgeInsets.only(left: AppTokens.s4, top: AppTokens.s4),
          child: Text(widget.errorText!, style: AppType.sans(size: 12, weight: FontWeight.w600, color: t.danger)),
        ),
      ],
    );
  }
}
