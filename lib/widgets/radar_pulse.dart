import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

class RadarPulse extends StatefulWidget {
  final Widget child;
  final double size;
  final bool active;
  final Color color;

  const RadarPulse({
    super.key,
    required this.child,
    this.size = 112,
    this.active = true,
    this.color = AppColors.indigo,
  });

  @override
  State<RadarPulse> createState() => _RadarPulseState();
}

class _RadarPulseState extends State<RadarPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    );
    if (widget.active) _controller.repeat();
  }

  @override
  void didUpdateWidget(covariant RadarPulse oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.active && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          return Stack(
            alignment: Alignment.center,
            children: [
              if (widget.active) ...[
                _ring(_controller.value),
                _ring((_controller.value + 0.5) % 1.0),
              ],
              child!,
            ],
          );
        },
        child: widget.child,
      ),
    );
  }

  Widget _ring(double t) {
    final radius = widget.size * (0.42 + 0.58 * t);
    final opacity = (1.0 - t) * 0.35;
    return Container(
      width: radius,
      height: radius,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: widget.color.withValues(alpha: opacity),
          width: 1.8,
        ),
        color: widget.color.withValues(alpha: opacity * 0.16),
      ),
    );
  }
}
