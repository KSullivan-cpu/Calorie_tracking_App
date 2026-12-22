import 'package:flutter/material.dart';

import 'day_totals.dart';
import 'metric_change.dart';

/// Dual-semantic progress bar (Decision 6). Build-up fills toward target (green);
/// stay-under fills toward limit, going amber as it nears and red once over. The
/// precise number sits inline. Shared by the dashboard and the entry impact panel.
class MetricBar extends StatelessWidget {
  final MetricRow row;

  /// Optional small line under the bar (Slice 4 R4: "7-day avg …" on the
  /// Today calorie / water tiles). The entry impact panel passes none.
  final String? caption;

  /// Addendum C5: the metric's old total. Set by the impact panel only; adds
  /// the old-total line, the lighter new part and the signed change.
  final double? before;

  const MetricBar(this.row, {super.key, this.caption, this.before});

  static String _fmt(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final target = row.target!;
    final consumed = row.consumed;
    final frac = target > 0 ? (consumed / target).clamp(0.0, 1.0) : 0.0;

    final Color color;
    if (row.kind == MetricKind.buildUp) {
      color = consumed >= target ? Colors.green.shade600 : Colors.green.shade400;
    } else if (consumed > target) {
      color = scheme.error;
    } else if (consumed > target * 0.85) {
      color = Colors.amber.shade700;
    } else {
      color = Colors.green.shade400;
    }

    final change = before == null ? null : metricChange(row, before!);

    final unit = row.unit == '% of cals' ? '%' : row.unit;

    final bar = Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 80,
            child: Text(row.label,
                style: Theme.of(context).textTheme.bodySmall,
                overflow: TextOverflow.ellipsis),
          ),
          Expanded(
            child: change != null
                ? _ChangeBar(change: change, color: color)
                : ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: frac,
                      minHeight: 8,
                      backgroundColor: Colors.black12,
                      valueColor: AlwaysStoppedAnimation<Color>(color),
                    ),
                  ),
          ),
          const SizedBox(width: 8),
          if (change != null)
            SizedBox(
              width: 144,
              // Shrinks a long value rather than cutting off the change.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  change.text,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            )
          else
            SizedBox(
              width: 96,
              child: Text(
                '${_fmt(consumed)} / ${_fmt(target)} $unit',
                textAlign: TextAlign.right,
                style: Theme.of(context).textTheme.bodySmall,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
      ),
    );
    if (caption == null) return bar;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        bar,
        Padding(
          padding: const EdgeInsets.only(left: 80, bottom: 4),
          child: Text(
            caption!,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}

/// C5 bar: solid = kept, lighter = new, line = old total. The line is taller
/// than the bar and follows the theme (black in light, white in dark).
class _ChangeBar extends StatelessWidget {
  final MetricChange change;
  final Color color;
  const _ChangeBar({required this.change, required this.color});

  static const _height = 14.0;
  static const _barHeight = 8.0;
  static const _lineWidth = 3.0;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox(
      height: _height,
      child: LayoutBuilder(
        builder: (context, box) {
          final w = box.maxWidth;
          return Stack(
            children: [
              Positioned(
                left: 0,
                right: 0,
                top: (_height - _barHeight) / 2,
                height: _barHeight,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: ColoredBox(
                          color: dark ? Colors.white12 : Colors.black12,
                        ),
                      ),
                      Positioned(
                        left: 0,
                        top: 0,
                        bottom: 0,
                        width: w * change.solid,
                        child: ColoredBox(color: color),
                      ),
                      if (change.filled > change.solid)
                        Positioned(
                          left: w * change.solid,
                          top: 0,
                          bottom: 0,
                          width: w * (change.filled - change.solid),
                          child: ColoredBox(color: color.withAlpha(115)),
                        ),
                    ],
                  ),
                ),
              ),
              if (change.changed)
                Positioned(
                  left: (w * change.line - _lineWidth / 2).clamp(
                    0.0,
                    w - _lineWidth,
                  ),
                  top: 0,
                  bottom: 0,
                  width: _lineWidth,
                  child: ColoredBox(color: dark ? Colors.white : Colors.black),
                ),
            ],
          );
        },
      ),
    );
  }
}
