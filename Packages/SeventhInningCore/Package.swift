// swift-tools-version: 6.0
// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import PackageDescription

let package = Package(
  name: "SeventhInningCore",
  platforms: [.iOS(.v18), .macOS(.v15)],
  products: [
    .library(name: "SeventhInningCore", targets: ["SeventhInningCore"])
  ],
  targets: [
    .target(name: "SeventhInningCore"),
    .testTarget(name: "SeventhInningCoreTests", dependencies: ["SeventhInningCore"]),
  ],
  // The app builds in Swift 5 mode (SWIFT_VERSION in project.yml); keep the
  // package the same until both move to Swift 6 together.
  swiftLanguageModes: [.v5]
)
