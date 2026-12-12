// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import Charts
import SeventhInningCore
import SwiftUI

/// Weight with trend, forecast and milestones, plus body fat, lean mass and BMI from the scale.
struct WeightChart: View {
  enum ChartRange: String, CaseIterable, Identifiable {
    case month = "1M"
    case quarter = "3M"
    case half = "6M"
    case year = "1Y"
    case all = "All"
    var id: String { rawValue }

    func start(from end: Date) -> Date? {
      let cal = Calendar.current
      switch self {
      case .month: return cal.date(byAdding: .month, value: -1, to: end)
      case .quarter: return cal.date(byAdding: .month, value: -3, to: end)
      case .half: return cal.date(byAdding: .month, value: -6, to: end)
      case .year: return cal.date(byAdding: .year, value: -1, to: end)
      case .all: return nil
      }
    }
  }

  let samples: [WeightSample]
  let analysis: WeightAnalysis
  let goal: Goal
  let unit: WeightUnit

  @State private var metric: BodyMetric = .weight
  @State private var range: ChartRange = .quarter
  @State private var showForecast = true

  /// Metrics the scale has actually recorded, so a weight-only scale shows no empty tabs.
  private var availableMetrics: [BodyMetric] {
    BodyMetric.allCases.filter { m in m == .weight || samples.contains { m.value(of: $0) != nil } }
  }

  private var daily: [DataPoint] {
    metric == .weight ? analysis.daily : DailyValues.earliestPerDay(samples, metric: metric)
  }

  private var trend: [DataPoint] {
    metric == .weight ? analysis.trend : Trend.smoothed(daily, smoothing: analysis.smoothing)
  }

  private var lastDate: Date { daily.last?.date ?? .now }
  private var startDate: Date { range.start(from: lastDate) ?? daily.first?.date ?? lastDate }

  private func display(_ value: Double) -> Double {
    metric.isMass ? unit.fromKilograms(value) : value
  }

  private var axisLabel: String {
    switch metric {
    case .weight, .leanMass: unit.symbol
    case .bodyFat: "%"
    case .bmi: "BMI"
    }
  }

  private var showsGoal: Bool { metric == .weight }

  /// Projection drawn from the latest reading to the goal, capped so a slow pace doesn't
  /// squash the history into a sliver.
  private var forecastLine: [DataPoint] {
    guard showsGoal, showForecast, let projection = analysis.projection,
      !analysis.isTrendingAway(from: goal)
    else { return [] }
    let span = max(lastDate.timeIntervalSince(startDate), 30 * 86_400)
    let cap = lastDate.addingTimeInterval(span)
    let end = min(analysis.milestones.last?.projectedOn ?? cap, cap)
    guard end > projection.anchorDate else { return [] }
    // Enough points that a slowing or curved forecast draws smoothly.
    let steps = 24
    let length = end.timeIntervalSince(projection.anchorDate)
    return (0...steps).map { step in
      let date = projection.anchorDate.addingTimeInterval(length * Double(step) / Double(steps))
      return DataPoint(date: date, value: projection.weight(at: date))
    }
  }

  var body: some View {
    let visibleDaily = daily.filter { $0.date >= startDate }
    let visibleTrend = trend.filter { $0.date >= startDate }

    VStack(alignment: .leading, spacing: 12) {
      if availableMetrics.count > 1 {
        Picker("Metric", selection: $metric) {
          ForEach(availableMetrics) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
      }

      Picker("Range", selection: $range) {
        ForEach(ChartRange.allCases) { Text($0.rawValue).tag($0) }
      }
      .pickerStyle(.segmented)

      Chart {
        ForEach(visibleDaily, id: \.date) { point in
          PointMark(
            x: .value("Date", point.date),
            y: .value(metric.title, display(point.value))
          )
          .symbolSize(18)
          .foregroundStyle(.gray.opacity(0.6))
        }

        ForEach(visibleTrend, id: \.date) { point in
          LineMark(
            x: .value("Date", point.date),
            y: .value(metric.title, display(point.value)),
            series: .value("Series", "Trend")
          )
          .interpolationMethod(.monotone)
          .lineStyle(StrokeStyle(lineWidth: 3))
          .foregroundStyle(.blue)
        }

        ForEach(forecastLine, id: \.date) { point in
          LineMark(
            x: .value("Date", point.date),
            y: .value(metric.title, display(point.value)),
            series: .value("Series", "Forecast")
          )
          .lineStyle(StrokeStyle(lineWidth: 2, dash: [6, 4]))
          .foregroundStyle(.blue.opacity(0.6))
        }

        if showsGoal, let next = analysis.nextMilestone, next.kind != .goal {
          RuleMark(y: .value("Milestone", unit.fromKilograms(next.targetKilograms)))
            .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
            .foregroundStyle(.orange)
            .annotation(position: .top, alignment: .leading) {
              Text("Next milestone").font(.caption2).foregroundStyle(.orange)
            }
        }

        if showsGoal, showForecast || analysis.milestones.last?.isReached == true {
          RuleMark(y: .value("Goal", unit.fromKilograms(goal.targetKilograms)))
            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            .foregroundStyle(.green)
            .annotation(position: .top, alignment: .leading) {
              Text("Goal").font(.caption2).foregroundStyle(.green)
            }
        }
      }
      .chartYScale(domain: .automatic(includesZero: false))
      .chartYAxisLabel(axisLabel)
      .frame(height: 260)
      .overlay {
        if visibleDaily.isEmpty {
          Text("No \(metric.title.lowercased()) readings in this range")
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
      }

      if showsGoal {
        Toggle("Show forecast to goal", isOn: $showForecast)
          .font(.footnote)
      } else {
        Text(
          "Line shows the smoothed trend. Body composition comes from the scale's bioimpedance estimate, so watch the trend more than single readings."
        )
        .font(.footnote)
        .foregroundStyle(.secondary)
      }
    }
  }
}
