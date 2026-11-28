import 'package:flutter/material.dart';

import '../motion.dart';

/// Counts up to [value] as the demo's hero figure does. On the first build it
/// counts from [startFrom] (zero by default); when [value] later changes it
/// rolls from the figure it was showing, so a cart total ticks from ₦4,000 to
/// ₦6,500 instead of restarting at zero. Shows the final value at once when
/// motion is reduced.
class OdometerText extends StatefulWidget {
  const OdometerText({
    super.key,
    required this.value,
    required this.format,
    required this.style,
    this.duration = const Duration(milliseconds: 900),
    this.startFrom = 0,
    this.textAlign,
  });

  final double value;
  final String Function(double) format;
  final TextStyle style;
  final Duration duration;
  final double startFrom;
  final TextAlign? textAlign;

  @override
  State<OdometerText> createState() => _OdometerTextState();
}

class _OdometerTextState extends State<OdometerText> {
  late double _from = widget.startFrom;
  late double _to = widget.value;

  @override
  void didUpdateWidget(OdometerText old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) {
      _from = old.value;
      _to = widget.value;
    }
  }

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      key: ValueKey<double>(_to),
      tween: Tween<double>(begin: _from, end: _to),
      duration: Motion.scaled(context, widget.duration),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => Text(
        widget.format(v),
        maxLines: 1,
        textAlign: widget.textAlign,
        style: widget.style,
        semanticsLabel: widget.format(widget.value),
      ),
    );
  }
}
