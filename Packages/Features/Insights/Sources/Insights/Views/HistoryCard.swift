import SwiftUI
import Charts
import Accessibility
import DesignSystem
import Domain
import Utilities

/// Recorded months: a chart of where income went, and the months as a list.
struct HistoryCard: View {
    let trend: HistoryTrend
    let currency: Currency

    /// A year fits the card width with readable bars; older months stay in the list.
    static let chartMonths = 12

    var body: some View {
        InsightCard(
            title: Text("History", bundle: .module, comment: "Insights card title: past months"),
            systemImage: "chart.bar.xaxis"
        ) {
            if trend.hasTrend {
                HistoryAverages(
                    averageSavings: trend.averageSavings ?? 0,
                    savingsRate: trend.savingsRate,
                    currency: currency
                )
                HistoryChart(points: trend.recent(Self.chartMonths), currency: currency)
            } else {
                CardEmptyState(
                    systemImage: "chart.bar.xaxis",
                    title: Text("History builds up each New Month", bundle: .module, comment: "Insights history empty state title"),
                    message: Text("Run New Month at the start of every month. From the second month you'll see how your savings change.", bundle: .module, comment: "Insights history empty state explanation")
                )
            }

            if !trend.points.isEmpty {
                HistoryList(points: Array(trend.points.reversed()), currency: currency)
            }
        }
    }
}

// MARK: - Averages

private struct HistoryAverages: View {
    let averageSavings: Decimal
    let savingsRate: Double?
    let currency: Currency

    var body: some View {
        let amount = InsightsFormat.amount(averageSavings, currency)
        Group {
            if let savingsRate {
                Text("You save \(amount) a month on average, \(InsightsFormat.percent(savingsRate)) of your income.", bundle: .module, comment: "Insights history summary; arguments: an amount, then a percentage")
            } else {
                Text("You save \(amount) a month on average.", bundle: .module, comment: "Insights history summary without income; the argument is an amount")
            }
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Chart

/// Stacked bars of savings and left-over money per month, with income as a line on the same
/// axis: the gap between the bars and the line is what expenses took.
private struct HistoryChart: View {
    let points: [HistoryTrend.Point]
    let currency: Currency

    @State private var selectedMonth: Date?

    @ScaledMetric(relativeTo: .body) private var chartHeight: CGFloat = ChartMetrics.height

    private var savedLabel: String { String(localized: "Saved", bundle: .module, comment: "Insights chart series: money allocated to savings") }
    private var leftOverLabel: String { String(localized: "Left over", bundle: .module, comment: "Insights chart series: money left after expenses and savings") }
    private var incomeLabel: String { String(localized: "Income", bundle: .module, comment: "Insights chart series: monthly income") }
    private var monthLabel: String { String(localized: "Month", bundle: .module, comment: "Insights chart axis") }
    private var amountLabel: String { String(localized: "Amount", bundle: .module, comment: "Insights chart axis") }
    private var seriesLabel: String { String(localized: "Series", bundle: .module, comment: "Insights chart: name of the dimension that tells saved, left over and income apart") }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            SelectedMonthLine(point: selectedPoint, currency: currency)

            Chart {
                ForEach(points) { point in
                    BarMark(
                        x: .value(monthLabel, point.month, unit: .month),
                        y: .value(amountLabel, point.savings.chartValue)
                    )
                    .foregroundStyle(by: .value(seriesLabel, savedLabel))

                    BarMark(
                        x: .value(monthLabel, point.month, unit: .month),
                        y: .value(amountLabel, point.remainingMoney.chartValue)
                    )
                    .foregroundStyle(by: .value(seriesLabel, leftOverLabel))

                    LineMark(
                        x: .value(monthLabel, point.month, unit: .month),
                        y: .value(amountLabel, point.income.chartValue)
                    )
                    .foregroundStyle(by: .value(seriesLabel, incomeLabel))
                    .lineStyle(StrokeStyle(lineWidth: ChartMetrics.lineWidth))
                    .symbol(.circle)
                }

                if let selectedPoint {
                    RuleMark(x: .value(monthLabel, selectedPoint.month, unit: .month))
                        .foregroundStyle(.secondary.opacity(Opacity.subtle))
                }
            }
            .chartForegroundStyleScale([
                savedLabel: DiamerisColors.accentSecondary,
                leftOverLabel: Color.gray,
                incomeLabel: Color.primary,
            ])
            .chartXAxis {
                AxisMarks(values: .stride(by: .month)) { _ in
                    AxisValueLabel(format: .dateTime.month(.narrow), centered: true)
                }
            }
            .chartYAxis {
                AxisMarks { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let amount = value.as(Double.self) {
                            Text(amount, format: .number.notation(.compactName))
                        }
                    }
                }
            }
            .chartLegend(position: .bottom, alignment: .leading)
            .chartXSelection(value: $selectedMonth)
            .frame(height: chartHeight)
            .accessibilityChartDescriptor(HistoryChartDescriptor(
                points: points,
                currency: currency,
                title: String(localized: "Income, savings and money left over by month", bundle: .module, comment: "VoiceOver chart title"),
                savedLabel: savedLabel,
                leftOverLabel: leftOverLabel,
                incomeLabel: incomeLabel,
                monthLabel: monthLabel,
                amountLabel: amountLabel
            ))
        }
    }

    private var selectedPoint: HistoryTrend.Point? {
        guard let selectedMonth else { return nil }
        return points.first { Calendar.current.isDate($0.month, equalTo: selectedMonth, toGranularity: .month) }
    }
}

private enum ChartMetrics {
    /// Tall enough for a year of bars at the default text size; scales with Dynamic Type.
    static let height: CGFloat = 200
    static let lineWidth: CGFloat = 2
}

/// The month under the finger while scrubbing the chart, or a hint to scrub.
private struct SelectedMonthLine: View {
    let point: HistoryTrend.Point?
    let currency: Currency

    var body: some View {
        Group {
            if let point {
                Text("\(InsightsFormat.monthYear(point.month)): saved \(InsightsFormat.amount(point.savings, currency)), \(InsightsFormat.amount(point.remainingMoney, currency)) left over, income \(InsightsFormat.amount(point.income, currency))", bundle: .module, comment: "Insights chart selection; arguments: month and year, saved amount, left-over amount, income")
            } else {
                Text("Touch the chart to see a month.", bundle: .module, comment: "Insights chart hint")
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityHidden(true)
    }
}

// MARK: - Chart Accessibility

private struct HistoryChartDescriptor: AXChartDescriptorRepresentable {
    let points: [HistoryTrend.Point]
    let currency: Currency
    let title: String
    let savedLabel: String
    let leftOverLabel: String
    let incomeLabel: String
    let monthLabel: String
    let amountLabel: String

    func makeChartDescriptor() -> AXChartDescriptor {
        let months = points.map { $0.month.formatted(.dateTime.month(.wide).year()) }
        let maxAmount = points.map { max($0.income, $0.savings + $0.remainingMoney).chartValue }.max() ?? 0
        let currencyCode = currency.rawValue

        let xAxis = AXCategoricalDataAxisDescriptor(title: monthLabel, categoryOrder: months)
        let yAxis = AXNumericDataAxisDescriptor(
            title: amountLabel,
            range: 0...max(maxAmount, 1),
            gridlinePositions: []
        ) { value in
            AmountFormatter.formatForDisplay(Decimal(value), currency: currencyCode)
        }

        func series(_ name: String, _ value: (HistoryTrend.Point) -> Decimal) -> AXDataSeriesDescriptor {
            AXDataSeriesDescriptor(
                name: name,
                isContinuous: false,
                dataPoints: zip(months, points).map { AXDataPoint(x: $0, y: value($1).chartValue) }
            )
        }

        return AXChartDescriptor(
            title: title,
            summary: nil,
            xAxis: xAxis,
            yAxis: yAxis,
            additionalAxes: [],
            series: [
                series(savedLabel, \.savings),
                series(leftOverLabel, \.remainingMoney),
                series(incomeLabel, \.income),
            ]
        )
    }
}

// MARK: - List

private struct HistoryList: View {
    let points: [HistoryTrend.Point]
    let currency: Currency

    var body: some View {
        VStack(spacing: Spacing.sm) {
            ForEach(points) { point in
                HistoryRow(point: point, currency: currency)
                if point.id != points.last?.id {
                    Divider()
                }
            }
        }
    }
}

private struct HistoryRow: View {
    let point: HistoryTrend.Point
    let currency: Currency

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    monthTitle
                    Spacer(minLength: Spacing.xs)
                    TransferStatus(executed: point.transfersExecuted)
                }
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    monthTitle
                    TransferStatus(executed: point.transfersExecuted)
                }
            }
            Text("Income \(InsightsFormat.amount(point.income, currency)) · saved \(InsightsFormat.amount(point.savings, currency))", bundle: .module, comment: "Insights history row; arguments: income amount, saved amount")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var monthTitle: some View {
        Text(InsightsFormat.monthYear(point.month))
            .font(.body)
            .bold()
    }
}

private struct TransferStatus: View {
    let executed: Bool

    var body: some View {
        if executed {
            Label {
                Text("Transfers done", bundle: .module, comment: "Insights history: every transfer of the month was made")
            } icon: {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(DiamerisColors.accentSecondary)
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        } else {
            Label {
                Text("Transfers pending", bundle: .module, comment: "Insights history: the month was saved with transfers still to make")
            } icon: {
                Image(systemName: "clock")
                    .foregroundStyle(DiamerisColors.warningForeground)
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
    }
}

private extension Decimal {
    /// Charts plot `Double`; precision doesn't matter at chart scale.
    var chartValue: Double {
        NSDecimalNumber(decimal: self).doubleValue
    }
}

// MARK: - Previews

#Preview("History") {
    let calendar = Calendar.current
    let start = MonthlyHistory.monthStart(of: .now)
    let records = (0..<8).map { offset -> MonthlyPlanRecord in
        let month = calendar.date(byAdding: .month, value: -offset, to: start) ?? start
        let income = Decimal(14000 + (offset % 3) * 500)
        let savings = Decimal(2500 + offset * 120)
        return MonthlyPlanRecord(
            month: month, income: income, totalExpenses: 7000, totalSavings: savings,
            remainingMoney: income - 7000 - savings, remainingDestination: .personal,
            transfersExecuted: offset != 0, plannedAt: month, accounts: []
        )
    }
    ScrollView {
        HistoryCard(trend: HistoryTrend(history: MonthlyHistory(records)), currency: .ron)
            .padding()
    }
}

#Preview("History – empty") {
    ScrollView {
        HistoryCard(trend: HistoryTrend(history: MonthlyHistory()), currency: .ron)
            .padding()
    }
}
