// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import Foundation

extension WeightUnit {
  /// "182.4 lb"
  public func format(_ kilograms: Double) -> String {
    "\(number(kilograms)) \(symbol)"
  }

  /// "−3.2 lb" / "+1.0 lb"
  public func formatDelta(_ kilograms: Double) -> String {
    let value = fromKilograms(kilograms)
    return
      "\(value.formatted(.number.precision(.fractionLength(1)).sign(strategy: .always()))) \(symbol)"
  }

  /// "182.4"
  public func number(_ kilograms: Double) -> String {
    fromKilograms(kilograms).formatted(.number.precision(.fractionLength(1)))
  }
}

extension Date {
  /// "in 6 weeks" / "in 3 days"
  public var relativeFromNow: String {
    formatted(.relative(presentation: .numeric, unitsStyle: .wide))
  }
}
