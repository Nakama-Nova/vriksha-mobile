import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'theme.dart';

const List<Color> chartPalette = [
  brandGold,
  brandBrown,
  okGreen,
  Color(0xFF0E7490),
  Color(0xFF6D28D9),
  Color(0xFFD97706),
  badRed,
];

class BarDatum {
  const BarDatum({
    required this.label,
    required this.value,
    required this.displayValue,
    this.color,
  });

  final String label;
  final double value;
  final String displayValue;
  final Color? color;
}

class GroupedBarDatum {
  const GroupedBarDatum({
    required this.label,
    required this.aValue,
    required this.bValue,
    required this.aText,
    required this.bText,
  });

  final String label;
  final double aValue;
  final double bValue;
  final String aText;
  final String bText;
}

class DonutSlice {
  const DonutSlice({
    required this.label,
    required this.value,
    required this.displayValue,
    this.color,
  });

  final String label;
  final double value;
  final String displayValue;
  final Color? color;
}

class TrendSeries {
  const TrendSeries({
    required this.label,
    required this.values,
    required this.color,
  });

  final String label;
  final List<double> values;
  final Color color;
}

class _ChartCardShell extends StatelessWidget {
  const _ChartCardShell({
    required this.title,
    this.subtitle,
    required this.child,
  });

  final String title;
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: lineColor),
        boxShadow: softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: serif(16)),
          if (subtitle != null && subtitle!.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(subtitle!, style: const TextStyle(fontSize: 12, color: textMuted)),
          ],
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class _EmptyChart extends StatelessWidget {
  const _EmptyChart();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 16),
      child: Center(
        child: Text('No chart data for this period.', style: TextStyle(color: textMuted, fontSize: 12)),
      ),
    );
  }
}

class BarChartCard extends StatelessWidget {
  const BarChartCard({
    super.key,
    required this.title,
    this.subtitle,
    required this.items,
  });

  final String title;
  final String? subtitle;
  final List<BarDatum> items;

  @override
  Widget build(BuildContext context) {
    final maxVal = items.fold<double>(0, (m, e) => math.max(m, e.value.abs()));
    return _ChartCardShell(
      title: title,
      subtitle: subtitle,
      child: items.isEmpty
          ? const _EmptyChart()
          : Column(
              children: [
                for (var i = 0; i < items.length; i++) ...[
                  _BarRow(
                    item: items[i],
                    ratio: maxVal > 0 ? (items[i].value.abs() / maxVal).clamp(0.0, 1.0) : 0.0,
                    color: items[i].color ?? chartPalette[i % chartPalette.length],
                  ),
                  if (i < items.length - 1) const SizedBox(height: 10),
                ],
              ],
            ),
    );
  }
}

class _BarRow extends StatelessWidget {
  const _BarRow({
    required this.item,
    required this.ratio,
    required this.color,
  });

  final BarDatum item;
  final double ratio;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                item.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: textBrown),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              item.displayValue,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: textBrown),
            ),
          ],
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: 10,
          width: double.infinity,
          child: CustomPaint(
            painter: _HorizontalBarPainter(ratio: ratio, color: color),
          ),
        ),
      ],
    );
  }
}

class _HorizontalBarPainter extends CustomPainter {
  const _HorizontalBarPainter({required this.ratio, required this.color});

  final double ratio;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final trackPaint = Paint()..color = surfaceWarm;
    final trackRect = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(5));
    canvas.drawRRect(trackRect, trackPaint);

    if (ratio > 0) {
      final fillWidth = math.max(8.0, size.width * ratio);
      final fillRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(0, 0, math.min(fillWidth, size.width), size.height),
        const Radius.circular(5),
      );
      canvas.drawRRect(fillRect, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_HorizontalBarPainter oldDelegate) =>
      oldDelegate.ratio != ratio || oldDelegate.color != color;
}

class GroupedBarChartCard extends StatelessWidget {
  const GroupedBarChartCard({
    super.key,
    required this.title,
    this.subtitle,
    required this.groups,
    this.legendA = 'This period',
    this.legendB = 'Before',
    this.colorA = brandBrown,
    this.colorB = brandGold,
  });

  final String title;
  final String? subtitle;
  final List<GroupedBarDatum> groups;
  final String legendA;
  final String legendB;
  final Color colorA;
  final Color colorB;

  @override
  Widget build(BuildContext context) {
    return _ChartCardShell(
      title: title,
      subtitle: subtitle,
      child: groups.isEmpty
          ? const _EmptyChart()
          : Column(
              children: [
                Row(
                  children: [
                    _LegendDot(color: colorA, label: legendA),
                    const SizedBox(width: 14),
                    _LegendDot(color: colorB, label: legendB),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 150,
                  width: double.infinity,
                  child: CustomPaint(
                    painter: _GroupedBarPainter(
                      groups: groups,
                      colorA: colorA,
                      colorB: colorB,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    for (final g in groups)
                      Expanded(
                        child: Column(
                          children: [
                            Text(
                              g.label,
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: textBrown),
                            ),
                            Text(
                              g.aText,
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 10, color: colorA, fontWeight: FontWeight.w700),
                            ),
                            Text(
                              g.bText,
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 10, color: textMuted),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
    );
  }
}

class _GroupedBarPainter extends CustomPainter {
  const _GroupedBarPainter({
    required this.groups,
    required this.colorA,
    required this.colorB,
  });

  final List<GroupedBarDatum> groups;
  final Color colorA;
  final Color colorB;

  @override
  void paint(Canvas canvas, Size size) {
    final maxVal = groups.fold<double>(
      0,
      (m, g) => math.max(m, math.max(g.aValue.abs(), g.bValue.abs())),
    );
    final gridPaint = Paint()
      ..color = lineColor
      ..strokeWidth = 1;
    for (var i = 0; i <= 3; i++) {
      final y = size.height * (i / 3);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    if (groups.isEmpty || maxVal <= 0) return;

    final slotWidth = size.width / groups.length;
    final barWidth = math.min(20.0, slotWidth * 0.28);
    final gap = math.min(6.0, slotWidth * 0.08);
    final paintA = Paint()..color = colorA;
    final paintB = Paint()..color = colorB;

    for (var i = 0; i < groups.length; i++) {
      final g = groups[i];
      final cx = slotWidth * (i + 0.5);
      final hA = (g.aValue.abs() / maxVal) * (size.height - 8);
      final hB = (g.bValue.abs() / maxVal) * (size.height - 8);

      final rectA = RRect.fromRectAndCorners(
        Rect.fromLTWH(cx - barWidth - gap / 2, size.height - hA, barWidth, hA),
        topLeft: const Radius.circular(4),
        topRight: const Radius.circular(4),
      );
      final rectB = RRect.fromRectAndCorners(
        Rect.fromLTWH(cx + gap / 2, size.height - hB, barWidth, hB),
        topLeft: const Radius.circular(4),
        topRight: const Radius.circular(4),
      );
      canvas.drawRRect(rectA, paintA);
      canvas.drawRRect(rectB, paintB);
    }
  }

  @override
  bool shouldRepaint(_GroupedBarPainter oldDelegate) =>
      oldDelegate.groups != groups || oldDelegate.colorA != colorA || oldDelegate.colorB != colorB;
}

class DonutChartCard extends StatelessWidget {
  const DonutChartCard({
    super.key,
    required this.title,
    this.subtitle,
    required this.slices,
    this.centerLabel = 'Total',
  });

  final String title;
  final String? subtitle;
  final List<DonutSlice> slices;
  final String centerLabel;

  @override
  Widget build(BuildContext context) {
    final positive = slices.where((s) => s.value > 0).toList();
    final total = positive.fold<double>(0, (sum, s) => sum + s.value);

    return _ChartCardShell(
      title: title,
      subtitle: subtitle,
      child: positive.isEmpty || total <= 0
          ? const _EmptyChart()
          : Row(
              children: [
                SizedBox(
                  width: 124,
                  height: 124,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      CustomPaint(
                        size: const Size(124, 124),
                        painter: _DonutPainter(slices: positive, total: total),
                      ),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            centerLabel,
                            style: const TextStyle(fontSize: 10, color: textMuted),
                          ),
                          Text(
                            '${positive.length} items',
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: textBrown),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var i = 0; i < positive.length; i++) ...[
                        _DonutLegendRow(
                          color: positive[i].color ?? chartPalette[i % chartPalette.length],
                          label: positive[i].label,
                          value: positive[i].displayValue,
                          pct: (positive[i].value / total) * 100,
                        ),
                        if (i < positive.length - 1) const SizedBox(height: 6),
                      ],
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

class _DonutLegendRow extends StatelessWidget {
  const _DonutLegendRow({
    required this.color,
    required this.label,
    required this.value,
    required this.pct,
  });

  final Color color;
  final String label;
  final String value;
  final double pct;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12, color: textBrown, fontWeight: FontWeight.w500),
          ),
        ),
        const SizedBox(width: 4),
        Text(
          '${pct.toStringAsFixed(0)}% · $value',
          style: const TextStyle(fontSize: 11, color: textMuted, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
}

class _DonutPainter extends CustomPainter {
  const _DonutPainter({required this.slices, required this.total});

  final List<DonutSlice> slices;
  final double total;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - 22) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    var startAngle = -math.pi / 2;
    const gap = 0.03;

    for (var i = 0; i < slices.length; i++) {
      final sweep = (slices[i].value / total) * (2 * math.pi);
      final paint = Paint()
        ..color = slices[i].color ?? chartPalette[i % chartPalette.length]
        ..style = PaintingStyle.stroke
        ..strokeWidth = 20
        ..strokeCap = StrokeCap.butt;
      final drawSweep = slices.length > 1 ? math.max(0.02, sweep - gap) : sweep;
      canvas.drawArc(rect, startAngle, drawSweep, false, paint);
      startAngle += sweep;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter oldDelegate) =>
      oldDelegate.slices != slices || oldDelegate.total != total;
}

class TrendChartCard extends StatelessWidget {
  const TrendChartCard({
    super.key,
    required this.title,
    this.subtitle,
    required this.labels,
    required this.series,
  });

  final String title;
  final String? subtitle;
  final List<String> labels;
  final List<TrendSeries> series;

  @override
  Widget build(BuildContext context) {
    return _ChartCardShell(
      title: title,
      subtitle: subtitle,
      child: labels.isEmpty || series.isEmpty
          ? const _EmptyChart()
          : Column(
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 6,
                  children: [
                    for (final s in series) _LegendDot(color: s.color, label: s.label),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 155,
                  width: double.infinity,
                  child: CustomPaint(
                    painter: _TrendPainter(labels: labels, series: series),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (var i = 0; i < labels.length; i++)
                      if (labels.length <= 6 || i == 0 || i == labels.length - 1 || i % 2 == 0)
                        Flexible(
                          child: Text(
                            labels[i],
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 10, color: textMuted),
                          ),
                        ),
                  ],
                ),
              ],
            ),
    );
  }
}

class _TrendPainter extends CustomPainter {
  const _TrendPainter({required this.labels, required this.series});

  final List<String> labels;
  final List<TrendSeries> series;

  @override
  void paint(Canvas canvas, Size size) {
    final allVals = [for (final s in series) ...s.values];
    if (allVals.isEmpty) return;

    var minVal = math.min(0.0, allVals.reduce(math.min));
    var maxVal = math.max(0.0, allVals.reduce(math.max));
    if (maxVal == minVal) maxVal = minVal + 1;
    final span = maxVal - minVal;

    double yFor(double v) => size.height - 8 - ((v - minVal) / span) * (size.height - 16);

    final gridPaint = Paint()
      ..color = lineColor
      ..strokeWidth = 1;
    for (var i = 0; i <= 3; i++) {
      final y = 8 + (size.height - 16) * (i / 3);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    if (minVal < 0) {
      final zeroY = yFor(0);
      canvas.drawLine(
        Offset(0, zeroY),
        Offset(size.width, zeroY),
        Paint()
          ..color = textMuted.withAlpha(110)
          ..strokeWidth = 1,
      );
    }

    for (final s in series) {
      if (s.values.isEmpty) continue;
      final points = <Offset>[];
      final count = s.values.length;
      for (var i = 0; i < count; i++) {
        final x = count == 1 ? size.width / 2 : (i / (count - 1)) * size.width;
        points.add(Offset(x, yFor(s.values[i])));
      }

      if (points.length > 1) {
        final path = Path()..moveTo(points.first.dx, points.first.dy);
        for (var i = 1; i < points.length; i++) {
          path.lineTo(points[i].dx, points[i].dy);
        }
        canvas.drawPath(
          path,
          Paint()
            ..color = s.color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.4
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );
      }

      final dotPaint = Paint()..color = s.color;
      final ringPaint = Paint()..color = Colors.white;
      for (final p in points) {
        canvas.drawCircle(p, 4, ringPaint);
        canvas.drawCircle(p, 2.8, dotPaint);
      }
    }
  }

  @override
  bool shouldRepaint(_TrendPainter oldDelegate) =>
      oldDelegate.labels != labels || oldDelegate.series != series;
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(label, style: const TextStyle(fontSize: 11, color: textMuted, fontWeight: FontWeight.w600)),
      ],
    );
  }
}
