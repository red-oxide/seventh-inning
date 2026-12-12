// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import Foundation

private let secondsPerDay = 86_400.0

public enum DailyValues {
  /// One reading per calendar day: the earliest that has the metric, which is usually the
  /// morning weigh-in. Smooths out the duplicates a smart scale tends to produce.
  public static func earliestPerDay(
    _ samples: [WeightSample], metric: BodyMetric = .weight, calendar: Calendar = .current
  ) -> [DataPoint] {
    var byDay: [Date: DataPoint] = [:]
    for sample in samples {
      guard let value = metric.value(of: sample) else { continue }
      let day = calendar.startOfDay(for: sample.date)
      if let existing = byDay[day], existing.date <= sample.date { continue }
      byDay[day] = DataPoint(date: sample.date, value: value)
    }
    return byDay.values.sorted { $0.date < $1.date }
  }
}

public enum Trend {
  /// Exponentially smoothed moving average (the "Hacker's Diet" trend line), adjusted for
  /// gaps between weigh-ins: a reading after a 3-day gap moves the trend more than one a day later.
  public static func smoothed(_ points: [DataPoint], dailySmoothing: Double = 0.1) -> [DataPoint] {
    guard let first = points.first else { return [] }
    var value = first.value
    var lastDate = first.date
    var result = [DataPoint(date: first.date, value: value)]
    result.reserveCapacity(points.count)
    for point in points.dropFirst() {
      let days = max(point.date.timeIntervalSince(lastDate) / secondsPerDay, 0)
      let alpha = 1 - pow(1 - dailySmoothing, days)
      value += alpha * (point.value - value)
      lastDate = point.date
      result.append(DataPoint(date: point.date, value: value))
    }
    return result
  }
}

/// A straight-line fit of recent weigh-ins, used to forecast when a weight will be reached.
public struct Projection: Equatable, Sendable {
  /// Date of the latest reading in the fit.
  public let anchorDate: Date
  /// Fitted weight on `anchorDate`.
  public let anchorKilograms: Double
  public let kilogramsPerDay: Double

  public init(anchorDate: Date, anchorKilograms: Double, kilogramsPerDay: Double) {
    self.anchorDate = anchorDate
    self.anchorKilograms = anchorKilograms
    self.kilogramsPerDay = kilogramsPerDay
  }

  public var kilogramsPerWeek: Double { kilogramsPerDay * 7 }

  public func weight(at date: Date) -> Double {
    anchorKilograms + kilogramsPerDay * date.timeIntervalSince(anchorDate) / secondsPerDay
  }

  /// When the line reaches `kilograms`, or nil if it is flat or heading the other way.
  /// Forecasts beyond `horizonDays` are treated as "not in sight".
  public func date(reaching kilograms: Double, horizonDays: Double = 3 * 365) -> Date? {
    let delta = kilograms - anchorKilograms
    if abs(delta) < 1e-9 { return anchorDate }
    guard abs(kilogramsPerDay) > 1e-6 else { return nil }
    let days = delta / kilogramsPerDay
    guard days > 0, days <= horizonDays else { return nil }
    return anchorDate.addingTimeInterval(days * secondsPerDay)
  }

  /// When a trend smoothed like `Trend.smoothed`, starting at `start`, reaches
  /// `kilograms` if weigh-ins follow this line from then on. The trend lags the
  /// weigh-ins, so this comes later than `date(reaching:)`, and it still gives a
  /// date when the line has already passed `kilograms` but the trend hasn't.
  public func trendDate(
    reaching kilograms: Double, from start: DataPoint, isLoss: Bool,
    dailySmoothing: Double = 0.1, horizonDays: Int = 3 * 365
  ) -> Date? {
    var value = start.value
    var date = start.date
    for _ in 0..<horizonDays {
      date = date.addingTimeInterval(secondsPerDay)
      value += dailySmoothing * (weight(at: date) - value)
      if isLoss ? value <= kilograms : value >= kilograms { return date }
    }
    return nil
  }

  /// When a weigh-in should reach `kilograms`: where the line crosses it, or the
  /// day after the latest reading when the line has already passed it while
  /// heading toward the goal (the next weigh-in should get there).
  public func readingDate(reaching kilograms: Double, isLoss: Bool) -> Date? {
    if let date = date(reaching: kilograms) { return date }
    let headingThere = isLoss ? kilogramsPerDay < 0 : kilogramsPerDay > 0
    let alreadyPast = isLoss ? anchorKilograms <= kilograms : anchorKilograms >= kilograms
    return headingThere && alreadyPast ? anchorDate.addingTimeInterval(secondsPerDay) : nil
  }

  /// Least-squares fit over the last `windowDays` of daily readings.
  /// Needs at least 3 readings spanning 6+ days, otherwise returns nil.
  public static func fit(_ points: [DataPoint], windowDays: Int = 28) -> Projection? {
    guard let lastDate = points.last?.date else { return nil }
    let windowStart = lastDate.addingTimeInterval(-Double(windowDays) * secondsPerDay)
    let recent = points.filter { $0.date >= windowStart }
    guard recent.count >= 3,
      let firstDate = recent.first?.date,
      lastDate.timeIntervalSince(firstDate) >= 6 * secondsPerDay
    else { return nil }

    let xs = recent.map { $0.date.timeIntervalSince(lastDate) / secondsPerDay }
    let ys = recent.map(\.value)
    let n = Double(xs.count)
    let meanX = xs.reduce(0, +) / n
    let meanY = ys.reduce(0, +) / n
    var sxy = 0.0
    var sxx = 0.0
    for (x, y) in zip(xs, ys) {
      sxy += (x - meanX) * (y - meanY)
      sxx += (x - meanX) * (x - meanX)
    }
    guard sxx > 0 else { return nil }
    let slope = sxy / sxx
    // x = 0 is lastDate, so the intercept is the fitted weight on the latest day.
    let intercept = meanY - slope * meanX
    return Projection(anchorDate: lastDate, anchorKilograms: intercept, kilogramsPerDay: slope)
  }
}

public struct Milestone: Identifiable, Hashable, Sendable {
  public enum Kind: Hashable, Sendable {
    case percent(Double)
    case goal
  }

  public let kind: Kind
  public let targetKilograms: Double
  /// First day the trend weight reached the target (since the goal's start date).
  public let reachedOn: Date?
  /// Forecast date, only for milestones not yet reached.
  public let projectedOn: Date?

  public var id: String {
    switch kind {
    case .percent(let p): "p\(Int((p * 10).rounded()))"
    case .goal: "goal"
    }
  }

  public var isReached: Bool { reachedOn != nil }

  public func title(mode: MilestoneMode, isLoss: Bool) -> String {
    switch kind {
    case .goal:
      return "Goal"
    case .percent(let p):
      let pct = p.formatted(.number.precision(.fractionLength(0...1)))
      switch mode {
      case .progressToGoal: return "\(pct)% of the way"
      case .bodyWeight: return "\(pct)% body weight \(isLoss ? "lost" : "gained")"
      }
    }
  }
}

public enum Milestones {
  public static func build(
    goal: Goal, readings: [DataPoint], projection: Projection?,
    forecast: ((Double) -> Date?)? = nil, calendar: Calendar = .current
  ) -> [Milestone] {
    // How a milestone's date is forecast: by default where the line crosses it.
    let forecast = forecast ?? { projection?.date(reaching: $0) }
    var targets: [(Milestone.Kind, Double)] = []
    let direction: Double = goal.isLoss ? -1 : 1

    for p in Set(goal.milestonePercents).sorted() where p > 0 {
      let kilograms: Double
      switch goal.milestoneMode {
      case .progressToGoal:
        guard p < 100 else { continue }
        kilograms = goal.startKilograms + goal.totalChange * p / 100
      case .bodyWeight:
        kilograms = goal.startKilograms * (1 + direction * p / 100)
        // A body-weight milestone at or past the goal is covered by the goal itself.
        if goal.hasReached(goal.targetKilograms, at: kilograms) { continue }
      }
      targets.append((.percent(p), kilograms))
    }
    targets.append((.goal, goal.targetKilograms))

    let start = calendar.startOfDay(for: goal.startDate)
    // A milestone is reached the first time one of these readings (trend values or
    // scale readings, by the chosen basis) gets to it.
    let sinceStart = readings.filter { $0.date >= start }

    return targets.map { kind, kilograms in
      let reached = sinceStart.first { goal.hasReached(kilograms, at: $0.value) }?.date
      let projected = reached == nil ? forecast(kilograms) : nil
      return Milestone(
        kind: kind, targetKilograms: kilograms, reachedOn: reached, projectedOn: projected)
    }
  }
}

/// How the current pace compares with the goal's target date.
public struct Schedule: Equatable, Sendable {
  public let targetDate: Date
  /// Pace needed from the current weight to hit the goal on time (signed, per week).
  public let requiredKilogramsPerWeek: Double
  public let projectedGoalDate: Date?

  /// Positive = ahead of schedule, negative = behind. Nil without a projection.
  public var daysAhead: Double? {
    projectedGoalDate.map { targetDate.timeIntervalSince($0) / secondsPerDay }
  }
}

/// Everything the UI shows, computed from the raw samples and the goal.
public struct WeightAnalysis: Sendable {
  public let daily: [DataPoint]
  public let trend: [DataPoint]
  /// Every weigh-in, oldest first, not just one per day.
  public let readings: [DataPoint]
  public let basis: ProgressBasis
  public let projection: Projection?
  public let milestones: [Milestone]
  public let schedule: Schedule?

  public init(
    samples: [WeightSample], goal: Goal?, basis: ProgressBasis = .trend,
    projectionWindowDays: Int = 28, now: Date = .now, calendar: Calendar = .current
  ) {
    self.basis = basis
    daily = DailyValues.earliestPerDay(samples, calendar: calendar)
    trend = Trend.smoothed(daily)
    readings = samples.sorted { $0.date < $1.date }.map {
      DataPoint(date: $0.date, value: $0.kilograms)
    }
    projection = Projection.fit(daily, windowDays: projectionWindowDays)

    guard let goal else {
      milestones = []
      schedule = nil
      return
    }
    // Forecast each milestone the way it will be counted as reached: by when the
    // trend should cross it, or by when a weigh-in should get to it.
    let latestTrend = trend.last
    let forecast: (Double) -> Date? = { [projection] kilograms in
      guard let projection else { return nil }
      switch basis {
      case .scale:
        return projection.readingDate(reaching: kilograms, isLoss: goal.isLoss)
      case .trend:
        guard let latestTrend else { return nil }
        return projection.trendDate(reaching: kilograms, from: latestTrend, isLoss: goal.isLoss)
      }
    }
    milestones = Milestones.build(
      goal: goal, readings: basis == .scale ? readings : trend, projection: projection,
      forecast: forecast, calendar: calendar)

    let current = basis == .scale ? readings.last?.value : trend.last?.value
    if let targetDate = goal.targetDate, targetDate > now, let current {
      let weeksLeft = targetDate.timeIntervalSince(now) / secondsPerDay / 7
      let goalDate = milestones.last?.reachedOn ?? milestones.last?.projectedOn
      schedule = Schedule(
        targetDate: targetDate,
        requiredKilogramsPerWeek: (goal.targetKilograms - current) / weeksLeft,
        projectedGoalDate: goalDate
      )
    } else {
      schedule = nil
    }
  }

  /// Where you are by the chosen basis: what progress and "to go" use.
  public var currentKilograms: Double? { basis == .scale ? scaleKilograms : trendKilograms }
  /// Trend weight: the best estimate of where you actually are today.
  public var trendKilograms: Double? { trend.last?.value }
  /// The latest weigh-in.
  public var scaleKilograms: Double? { readings.last?.value }
  public var latestReading: DataPoint? { daily.last }
  public var nextMilestone: Milestone? { milestones.first { !$0.isReached } }

  /// True when the recent trend moves away from the goal.
  public func isTrendingAway(from goal: Goal) -> Bool {
    guard let projection else { return false }
    return goal.isLoss ? projection.kilogramsPerDay > 0 : projection.kilogramsPerDay < 0
  }
}

/// How a weight change splits between fat and lean mass, from the scale's
/// lean-body-mass readings (bioimpedance estimates, so treat as a rough guide).
public struct CompositionChange: Equatable, Sendable {
  public let from: Date
  public let to: Date
  public let weightKilograms: Double
  public let leanKilograms: Double
  /// Everything that isn't lean mass.
  public var fatKilograms: Double { weightKilograms - leanKilograms }

  /// Compares the first reading on or after `start` that has lean mass with the latest one.
  public static func since(_ start: Date, in samples: [WeightSample], calendar: Calendar = .current)
    -> CompositionChange?
  {
    let from = calendar.startOfDay(for: start)
    let withLean =
      samples
      .filter { $0.date >= from && $0.leanKilograms != nil }
      .sorted { $0.date < $1.date }
    guard let first = withLean.first, let last = withLean.last, last.date > first.date,
      let firstLean = first.leanKilograms, let lastLean = last.leanKilograms
    else { return nil }
    return CompositionChange(
      from: first.date,
      to: last.date,
      weightKilograms: last.kilograms - first.kilograms,
      leanKilograms: lastLean - firstLean
    )
  }
}
