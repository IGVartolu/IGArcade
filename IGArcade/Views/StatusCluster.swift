import SwiftUI
import UIKit
import GameController

/// Console-style status in the top corner: controller battery, iPad battery and the time.
/// Updates every minute and whenever a controller connects or disconnects.
struct StatusCluster: View {
    struct Battery: Identifiable {
        let id: String
        let symbol: String?
        let level: Float?
        let charging: Bool
    }

    /// Same height as the icon buttons next to it.
    var height: CGFloat = 44
    var fontSize: CGFloat = 15

    var body: some View {
        TimelineView(.everyMinute) { context in
            HStack(spacing: 12) {
                Text(context.date, format: .dateTime.hour().minute())
                    .font(.system(size: fontSize + 1, weight: .semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                if let ipad = Self.deviceBattery() {
                    BatteryLabel(battery: ipad, fontSize: fontSize)
                }
                // Controllers only show while one is connected.
                ForEach(Self.controllerBatteries()) { battery in
                    BatteryLabel(battery: battery, fontSize: fontSize)
                }
            }
            .fixedSize()
            .padding(.horizontal, 14)
            .frame(height: height)
            .glassEffect(.regular, in: .capsule)
        }
        .accessibilityElement(children: .combine)
    }

    static func deviceBattery() -> Battery? {
        let device = UIDevice.current
        if !device.isBatteryMonitoringEnabled { device.isBatteryMonitoringEnabled = true }
        guard device.batteryLevel >= 0 else { return nil }
        let charging = device.batteryState == .charging || device.batteryState == .full
        return Battery(id: "ipad", symbol: nil, level: device.batteryLevel, charging: charging)
    }

    /// PlayStation, Xbox and most MFi controllers report their battery to iOS.
    static func controllerBatteries() -> [Battery] {
        GCController.controllers().enumerated().map { index, controller in
            var level: Float?
            var charging = false
            if let battery = controller.battery,
               !(battery.batteryState == .unknown && battery.batteryLevel <= 0) {
                level = battery.batteryLevel
                charging = battery.batteryState == .charging || battery.batteryState == .full
            }
            return Battery(id: "pad-\(index)-\(controller.vendorName ?? "")", symbol: "gamecontroller.fill",
                           level: level, charging: charging)
        }
    }
}

private struct BatteryLabel: View {
    let battery: StatusCluster.Battery
    var fontSize: CGFloat = 15

    private var symbol: String {
        guard let level = battery.level else { return "battery.100percent" }
        if battery.charging { return "battery.100percent.bolt" }
        switch level {
        case 0.88...: return "battery.100percent"
        case 0.63...: return "battery.75percent"
        case 0.38...: return "battery.50percent"
        case 0.13...: return "battery.25percent"
        default: return "battery.0percent"
        }
    }

    private var isLow: Bool { (battery.level ?? 1) < 0.2 && !battery.charging }

    var body: some View {
        HStack(spacing: 5) {
            if let icon = battery.symbol {
                Image(systemName: icon).font(.system(size: fontSize - 1))
            }
            if let level = battery.level {
                Image(systemName: symbol)
                    .font(.system(size: fontSize))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(isLow ? Color.red : Color.primary)
                Text("\(Int((level * 100).rounded()))%")
                    .font(.system(size: fontSize - 1, weight: .semibold))
                    .monospacedDigit()
                    .lineLimit(1)
            }
        }
    }
}
