import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_constants.dart';
import '../../domain/progress_models.dart';

/// Score trend line chart powered by `fl_chart`, matching the Stitch Progress
/// card styling.
class ScoreTrendCard extends StatelessWidget {
  const ScoreTrendCard({
    super.key,
    required this.points,
    required this.range,
  });

  final List<ScoreTrendPoint> points;
  final ProgressRange range;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final rangeSubtitle =
        range == ProgressRange.week ? 'Last 8 weeks' : 'Last 6 months';

    final spots = <FlSpot>[
      for (var i = 0; i < points.length; i++)
        FlSpot(i.toDouble(), points[i].score),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              'Score trend',
              style: textTheme.titleLarge?.copyWith(
                color: AppColors.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
            Text(
              rangeSubtitle,
              key: const Key('score_trend_range_label'),
              style: textTheme.labelMedium?.copyWith(
                color: AppColors.tealText,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 20, 20, 16),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(AppConstants.cardRadius),
            boxShadow: [
              BoxShadow(
                color: AppColors.primary.withValues(alpha: 0.06),
                blurRadius: 16,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: SizedBox(
            height: 164,
            child: points.isEmpty
                ? const Center(child: Text('No score history yet'))
                : LineChart(
                    LineChartData(
                      minY: 0,
                      maxY: 100,
                      clipData: const FlClipData.none(),
                      gridData: FlGridData(
                        show: true,
                        drawVerticalLine: false,
                        horizontalInterval: 25,
                        getDrawingHorizontalLine: (_) => const FlLine(
                          color: AppColors.surfaceVariant,
                          strokeWidth: 1,
                        ),
                      ),
                      borderData: FlBorderData(show: false),
                      titlesData: FlTitlesData(
                        topTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        rightTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        leftTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 30,
                            interval: 25,
                            getTitlesWidget: (value, meta) {
                              final rounded = value.round();
                              if (rounded != 25 &&
                                  rounded != 50 &&
                                  rounded != 75 &&
                                  rounded != 100) {
                                return const SizedBox.shrink();
                              }
                              return Text(
                                '$rounded',
                                style: textTheme.labelSmall?.copyWith(
                                  color: AppColors.textSecondary,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 40,
                            interval: 1,
                            getTitlesWidget: (value, meta) {
                              final idx = value.round();
                              if (idx < 0 ||
                                  idx >= points.length ||
                                  (value - idx).abs() > 0.01) {
                                return const SizedBox.shrink();
                              }
                              final isLast = idx == points.length - 1;
                              return Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(
                                  points[idx].label,
                                  textAlign: TextAlign.center,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.labelSmall?.copyWith(
                                    color: isLast
                                        ? AppColors.primary
                                        : AppColors.textSecondary,
                                    fontWeight: isLast
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      lineBarsData: [
                        LineChartBarData(
                          spots: spots,
                          isCurved: false,
                          color: AppColors.accentTeal,
                          barWidth: 3,
                          isStrokeCapRound: true,
                          dotData: FlDotData(
                            show: true,
                            getDotPainter: (spot, percent, barData, index) {
                              final isLast = index == points.length - 1;
                              return FlDotCirclePainter(
                                radius: isLast ? 5 : 4,
                                color: isLast
                                    ? AppColors.accentTeal
                                    : Colors.white,
                                strokeWidth: isLast ? 2 : 2.5,
                                strokeColor: isLast
                                    ? Colors.white
                                    : AppColors.accentTeal,
                              );
                            },
                          ),
                          belowBarData: BarAreaData(
                            show: true,
                            color: AppColors.tealContainer.withValues(
                              alpha: 0.7,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ),
      ],
    );
  }
}
