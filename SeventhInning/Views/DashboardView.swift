// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import SeventhInningCore
import SwiftUI

struct DashboardView: View {
  @Environment(AppModel.self) private var model
  @State private var showingAdd = false

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(spacing: 16) {
          if let goal = model.goal, let current = model.analysis.currentKilograms {
            CurrentCard(goal: goal, current: current)
            if let next = model.analysis.nextMilestone {
              NextMilestoneCard(goal: goal, milestone: next)
            }
            ProjectionCard(goal: goal)
            CompositionCard(goal: goal)
            Card("Trends") {
              WeightChart(
                samples: model.samples, analysis: model.analysis, goal: goal, unit: model.unit)
            }
          } else {
            ContentUnavailableView {
              Label("No weigh-ins yet", systemImage: "scalemass")
            } description: {
              Text(
                "Step on your Eufy P1 with EufyLife syncing to Apple Health, or add a weight by hand."
              )
            }
          }
        }
        .padding()
      }
      .navigationTitle("7th Inning")
      .refreshable { await model.refresh() }
      .toolbar {
        Button("Add weight", systemImage: "plus") { showingAdd = true }
      }
      .sheet(isPresented: $showingAdd) { AddEntryView() }
    }
  }
}

private struct CurrentCard: View {
  @Environment(AppModel.self) private var model
  @State private var showingTrendInfo = false
  let goal: Goal
  /// Trend weight: what progress, milestones and the forecast go by.
  let current: Double

  var body: some View {
    let unit = model.unit
    let progress = goal.progress(at: current)
    let remaining = goal.targetKilograms - current
    let latest = model.samples.last

    Card {
      HStack(alignment: .firstTextBaseline) {
        VStack(alignment: .leading, spacing: 2) {
          Text(latest.map { "Weigh-in · \($0.date.formatted(.relative(presentation: .named)))" } ?? "Weigh-in")
            .font(.subheadline)
            .foregroundStyle(.secondary)
          HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(unit.number(latest?.kilograms ?? current))
              .font(.system(size: 48, weight: .bold, design: .rounded))
            Text(unit.symbol).font(.title3).foregroundStyle(.secondary)
          }
        }
        Spacer()
        VStack(alignment: .trailing, spacing: 2) {
          Text("Since start").font(.subheadline).foregroundStyle(.secondary)
          Text(unit.formatDelta((latest?.kilograms ?? current) - goal.startKilograms))
            .font(.title3.weight(.semibold))
        }
      }

      HStack(spacing: 6) {
        Text("Trend \(unit.format(current))")
        if let fat = latest?.bodyFatPercent {
          Text("· \(fat.formatted(.number.precision(.fractionLength(1))))% fat")
        }
        Button("About trend weight", systemImage: "info.circle") {
          showingTrendInfo = true
        }
        .labelStyle(.iconOnly)
        .popover(isPresented: $showingTrendInfo) {
          TrendInfo(unit: unit, trend: current, latest: latest?.kilograms)
            .presentationCompactAdaptation(.popover)
        }
      }
      .font(.footnote)
      .foregroundStyle(.secondary)

      ProgressView(value: min(max(progress, 0), 1)) {
        HStack {
          Text("\(Int((min(max(progress, 0), 1) * 100).rounded()))% of the way")
          Spacer()
          if goal.hasReached(goal.targetKilograms, at: current) {
            Text("Goal reached")
          } else {
            Text("\(unit.format(abs(remaining))) to go")
          }
        }
        .font(.subheadline)
      }
      .tint(.green)
    }
  }
}

/// What trend weight is, shown from the ⓘ next to it.
private struct TrendInfo: View {
  let unit: WeightUnit
  let trend: Double
  let latest: Double?

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("Trend weight").font(.headline)
      Text(
        "Your weight evened out over recent weigh-ins. Day-to-day readings swing with water, salt and food; each new one moves the trend about 10% of the way toward it, so a single heavy or light morning barely shifts it."
      )
      Text("Progress, milestones and forecasts all go by the trend, so one lucky weigh-in won't mark a milestone early.")
      if let latest {
        Text("Right now it's \(unit.format(trend)), and your last weigh-in was \(unit.format(latest)).")
          .foregroundStyle(.secondary)
      }
    }
    .font(.subheadline)
    .fixedSize(horizontal: false, vertical: true)
    .padding()
    .frame(width: 300)
  }
}

private struct NextMilestoneCard: View {
  @Environment(AppModel.self) private var model
  let goal: Goal
  let milestone: Milestone

  var body: some View {
    Card("Next milestone") {
      HStack {
        Image(systemName: milestone.kind == .goal ? "flag.checkered" : "flag")
          .font(.title2)
          .foregroundStyle(.orange)
        VStack(alignment: .leading) {
          Text(milestone.title(mode: goal.milestoneMode, isLoss: goal.isLoss)).font(.headline)
          Text(model.unit.format(milestone.targetKilograms)).foregroundStyle(.secondary)
        }
        Spacer()
        VStack(alignment: .trailing) {
          if let date = milestone.projectedOn {
            Text(date, format: .dateTime.month(.abbreviated).day())
              .font(.headline)
            Text(date.relativeFromNow).font(.caption).foregroundStyle(.secondary)
          } else {
            Text("No forecast yet").font(.subheadline).foregroundStyle(.secondary)
          }
        }
      }
    }
  }
}

private struct ProjectionCard: View {
  @Environment(AppModel.self) private var model
  let goal: Goal

  var body: some View {
    let analysis = model.analysis
    let unit = model.unit

    Card("Forecast") {
      if let projection = analysis.projection {
        LabeledContent("Pace (last \(model.projectionWindowDays) days)") {
          Text("\(unit.formatDelta(projection.kilogramsPerWeek)) / week")
        }

        if analysis.isTrendingAway(from: goal) {
          Label(
            "Your recent trend is moving away from your goal.",
            systemImage: "exclamationmark.triangle"
          )
          .foregroundStyle(.orange)
        } else if let goalDate = analysis.milestones.last?.projectedOn {
          LabeledContent("Goal on pace for") {
            Text(goalDate, format: .dateTime.month(.abbreviated).day().year())
          }
        } else if analysis.milestones.last?.isReached == true {
          Label("Goal reached", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
        } else {
          Text("At this pace the goal is more than 3 years out.").foregroundStyle(.secondary)
        }

        if let schedule = analysis.schedule {
          Divider()
          LabeledContent("Target date") {
            Text(schedule.targetDate, format: .dateTime.month(.abbreviated).day().year())
          }
          LabeledContent("Pace needed") {
            Text("\(unit.formatDelta(schedule.requiredKilogramsPerWeek)) / week")
          }
          if let days = schedule.daysAhead {
            let whole = Int(abs(days).rounded())
            Label(
              days >= 0 ? "\(whole) days ahead of schedule" : "\(whole) days behind schedule",
              systemImage: days >= 0 ? "hare" : "tortoise"
            )
            .foregroundStyle(days >= 0 ? .green : .orange)
          }
        }
      } else {
        Text("Weigh in on at least 3 days across a week to see a forecast.")
          .foregroundStyle(.secondary)
      }
    }
  }
}

/// Latest body fat, lean mass and BMI, and how the change since the goal's start splits
/// between fat and lean mass. Hidden when the scale only reports weight.
private struct CompositionCard: View {
  @Environment(AppModel.self) private var model
  let goal: Goal

  var body: some View {
    let unit = model.unit
    let latestFat = model.samples.last { $0.bodyFatPercent != nil }?.bodyFatPercent
    let latestLean = model.samples.last { $0.leanKilograms != nil }?.leanKilograms
    let latestBMI = model.samples.last { $0.bmi != nil }?.bmi
    let change = CompositionChange.since(goal.startDate, in: model.samples)

    if latestFat != nil || latestLean != nil || latestBMI != nil {
      Card("Body composition") {
        HStack {
          if let latestFat {
            stat("Body fat", "\(latestFat.formatted(.number.precision(.fractionLength(1))))%")
          }
          if let latestLean {
            stat("Lean mass", unit.format(latestLean))
          }
          if let latestBMI {
            stat("BMI", latestBMI.formatted(.number.precision(.fractionLength(1))))
          }
        }
        if let change {
          Divider()
          LabeledContent("Since \(change.from.formatted(.dateTime.month(.abbreviated).day()))") {
            VStack(alignment: .trailing, spacing: 2) {
              Text("\(unit.formatDelta(change.fatKilograms)) fat")
              Text("\(unit.formatDelta(change.leanKilograms)) lean")
                .foregroundStyle(.secondary)
            }
          }
          .font(.subheadline)
        }
      }
    }
  }

  private func stat(_ title: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(title).font(.caption).foregroundStyle(.secondary)
      Text(value).font(.title3.weight(.semibold))
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}
