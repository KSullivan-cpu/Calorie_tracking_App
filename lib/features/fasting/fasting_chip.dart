import 'dart:async';

import 'package:flutter/material.dart';

import 'package:calorie_tracking_app/features/fasting/fast_format.dart';

/// Today's fasting chip (Slice 4 FSD §3.3 F4): "Fasting · 1 day 14 h" while
/// a fast is running. Ticks on its own so the elapsed time stays current.
class FastingChip extends StatefulWidget {
  final DateTime start;
  const FastingChip({super.key, required this.start});

  @override
  State<FastingChip> createState() => _FastingChipState();
}

class _FastingChipState extends State<FastingChip> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(
        const Duration(seconds: 30), (_) => mounted ? setState(() {}) : null);
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.centerLeft,
        child: Chip(
          avatar: const Icon(Icons.timer_outlined, size: 18),
          label: Text(fastingChipText(widget.start, DateTime.now())),
        ),
      );
}
