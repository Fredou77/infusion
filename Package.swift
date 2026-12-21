// swift-tools-version:5.9
// Only for the unit tests of the schedule logic (`swift test`). The app itself is built with Infusion.xcodeproj.
import PackageDescription

let package = Package(
    name: "InfusionSchedule",
    platforms: [.macOS(.v13)],
    targets: [
        .target(
            name: "InfusionSchedule",
            path: "Infusion",
            exclude: ["Assets.xcassets", "Infusion.entitlements", "Localizable.xcstrings", "PrivacyInfo.xcprivacy"],
            sources: ["Schedule.swift", "ScheduleTracker.swift"]
        ),
        .testTarget(name: "InfusionScheduleTests", dependencies: ["InfusionSchedule"], path: "Tests"),
    ]
)
