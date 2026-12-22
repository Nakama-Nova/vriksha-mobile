import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vriksha_capture/charts.dart';
import 'package:vriksha_capture/theme.dart';

void main() {
  testWidgets('BarChartCard renders items and empty state', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: brandTheme(),
        home: const Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                BarChartCard(
                  title: 'Top earners',
                  items: [
                    BarDatum(label: 'Teak Door', value: 12000, displayValue: '₹12,000'),
                    BarDatum(label: 'Sal Frame', value: 6000, displayValue: '₹6,000'),
                  ],
                ),
                BarChartCard(title: 'Empty bars', items: []),
              ],
            ),
          ),
        ),
      ),
    );

    expect(find.text('Top earners'), findsOneWidget);
    expect(find.text('Teak Door'), findsOneWidget);
    expect(find.text('₹12,000'), findsOneWidget);
    expect(find.text('Empty bars'), findsOneWidget);
    expect(find.text('No chart data for this period.'), findsOneWidget);
  });

  testWidgets('GroupedBarChartCard, DonutChartCard, and TrendChartCard render', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: brandTheme(),
        home: const Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                GroupedBarChartCard(
                  title: 'Period comparison',
                  groups: [
                    GroupedBarDatum(
                      label: 'Sales',
                      aValue: 50000,
                      bValue: 40000,
                      aText: '₹50,000',
                      bText: '₹40,000',
                    ),
                  ],
                ),
                DonutChartCard(
                  title: 'GST split',
                  slices: [
                    DonutSlice(label: 'CGST', value: 900, displayValue: '₹900'),
                    DonutSlice(label: 'SGST', value: 900, displayValue: '₹900'),
                  ],
                ),
                TrendChartCard(
                  title: 'Monthly trend',
                  labels: ['Jan', 'Feb', 'Mar'],
                  series: [
                    TrendSeries(label: 'Sales', values: [10000, 15000, 12000], color: brandGold),
                    TrendSeries(label: 'Profit', values: [2000, 4500, -500], color: okGreen),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );

    expect(find.text('Period comparison'), findsOneWidget);
    expect(find.text('GST split'), findsOneWidget);
    expect(find.text('2 items'), findsOneWidget);
    expect(find.text('Monthly trend'), findsOneWidget);
    expect(find.text('Jan'), findsOneWidget);
    expect(find.text('Mar'), findsOneWidget);
  });
}
