import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/theme.dart';

/// Faint diagonal name/phone watermark laid over content screens, so any
/// photo of the screen can be traced to the subscriber.
class Watermark extends StatelessWidget {
  final String text;
  final Widget child;
  const Watermark({super.key, required this.text, required this.child});

  @override
  Widget build(BuildContext context) {
    final line = List.filled(4, text).join('     ');
    return Stack(children: [
      child,
      Positioned.fill(
        child: IgnorePointer(
          child: ClipRect(
            child: Transform.rotate(
              angle: -24 * math.pi / 180,
              child: OverflowBox(
                maxWidth: 1400,
                maxHeight: 1600,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: List.generate(
                    14,
                    (_) => Text(line,
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: C.deep.withValues(alpha: 0.06))),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ]);
  }
}
