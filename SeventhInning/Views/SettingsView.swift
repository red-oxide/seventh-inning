// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import SeventhInningCore
import SwiftUI

struct SettingsView: View {
  @Environment(AppModel.self) private var model
  @State private var confirmingReset = false

  var body: some View {
    @Bindable var model = model
    NavigationStack {
      Form {
        Section("Units") {
          Picker("Weight", selection: $model.unit) {
            Text("Pounds").tag(WeightUnit.pounds)
            Text("Kilograms").tag(WeightUnit.kilograms)
          }
          .pickerStyle(.segmented)
        }

        Section {
          Picker("Track progress by", selection: $model.progressBasis) {
            Text("Trend weight").tag(ProgressBasis.trend)
            Text("Scale reading").tag(ProgressBasis.scale)
          }
        } header: {
          Text("Progress")
        } footer: {
          Text(
            "Sets the big number on Today, your progress toward the goal, when milestones count as reached, and the widgets. Trend weight smooths out day-to-day swings; scale reading uses each weigh-in as it is. Forecasts use your weigh-ins either way."
          )
        }

        if let goal = model.goal {
          Section("Goal") {
            LabeledContent(
              "Start",
              value:
                "\(model.unit.format(goal.startKilograms)) on \(goal.startDate.formatted(date: .abbreviated, time: .omitted))"
            )
            LabeledContent("Goal", value: model.unit.format(goal.targetKilograms))
            if let target = goal.targetDate {
              LabeledContent("By", value: target.formatted(date: .abbreviated, time: .omitted))
            }
            NavigationLink("Edit goal & milestones") {
              GoalEditorView(existing: goal, unit: model.unit, suggestedStartKilograms: nil)
            }
          }
        }

        Section {
          Picker("Forecast window", selection: $model.projectionWindowDays) {
            Text("2 weeks").tag(14)
            Text("4 weeks").tag(28)
            Text("8 weeks").tag(56)
            Text("12 weeks").tag(90)
          }
        } header: {
          Text("Forecast")
        } footer: {
          Text(
            "Forecasts fit a straight line through your weigh-ins over this window. Shorter reacts faster; longer is steadier."
          )
        }

        Section {
          LabeledContent(
            "Apple Health", value: model.healthConnected ? "Connected" : "Not connected")
          if !model.healthConnected {
            Button("Connect Apple Health") { Task { await model.connectHealth() } }
          }
          Button("Sync now") { Task { await model.refresh() } }
            .disabled(model.isLoading)
          EufySetupSteps()
        } header: {
          Text("Eufy P1 & Apple Health")
        } footer: {
          Text(
            "To change what this app can read, open the Health app → your profile → Apps → 7th Inning."
          )
        }

        Section {
          Button("Clear goal", role: .destructive) { confirmingReset = true }
        }
      }
      .navigationTitle("Settings")
      .confirmationDialog(
        "Clear your goal and milestones?", isPresented: $confirmingReset, titleVisibility: .visible
      ) {
        Button("Clear goal", role: .destructive) { model.updateGoal(nil) }
      } message: {
        Text("Your weigh-ins stay in Apple Health.")
      }
    }
  }
}
