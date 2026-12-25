import SwiftUI
import WidgetKit

struct DanthermLockWidget: Widget {
    let kind = DTShared.lockWidgetKind

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: DanthermTimelineProvider()) { entry in
            DanthermLockWidgetView(entry: entry)
                .containerBackground(for: .widget) { Color.clear }
                .privacySensitive(!SharedSettings.showOnLockScreen)
        }
        .configurationDisplayName("Dantherm Låseskærm")
        .description("Viser blæsertrin, indblæsningstemperatur, varmegenvinding og frostlås på låseskærmen og i StandBy.")
        .supportedFamilies([.accessoryInline, .accessoryCircular, .accessoryRectangular])
    }
}

private struct DanthermLockWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: DanthermEntry

    var body: some View {
        let s = entry.snapshot
        switch family {
        case .accessoryInline:
            if let s {
                if s.hasAlarm {
                    Label("Dantherm: \(s.primaryBadgeText)", systemImage: "exclamationmark.triangle.fill")
                } else {
                    Label(
                        join([
                            s.frostLockActive ? "Frostlås" : s.levelHeadline,
                            s.displayedSupplyTemp.map { DanthermSnapshot.fmtTemp($0) },
                            s.recoveryPercent.map(percent),
                        ]),
                        systemImage: s.frostLockActive ? "snowflake" : "wind"
                    )
                }
            } else {
                Label("Åbn Dantherm Control", systemImage: "wind")
            }

        case .accessoryCircular:
            if let s, let recovery = s.recoveryPercent {
                Gauge(value: max(0, min(100, recovery)), in: 0...100) {
                    Image(systemName: symbol(s))
                } currentValueLabel: {
                    circularValue(s)
                }
                .gaugeStyle(.accessoryCircular)
                .accessibilityLabel("\(s.levelHeadline), varmegenvinding \(percent(recovery))")
            } else {
                ZStack {
                    AccessoryWidgetBackground()
                    if let s {
                        circularValue(s)
                    } else {
                        Image(systemName: "wind")
                            .font(.title3.weight(.semibold))
                    }
                }
            }

        default:
            if let s {
                VStack(alignment: .leading, spacing: 1) {
                    Label(join([s.levelHeadline, s.primaryBadgeText == s.levelHeadline ? nil : s.primaryBadgeText]),
                          systemImage: symbol(s))
                        .font(.headline)
                        .widgetAccentable()
                    if s.hasAlarm {
                        Text(s.statusText)
                            .font(.caption)
                            .lineLimit(2)
                    } else {
                        let temperatures = [
                            s.outdoorTemp.map { "Ude \(DanthermSnapshot.fmtTemp($0))" },
                            s.displayedSupplyTemp.map { "Ind \(DanthermSnapshot.fmtTemp($0))" },
                        ].compactMap { $0 }
                        if !temperatures.isEmpty {
                            Text(temperatures.joined(separator: " → "))
                                .font(.subheadline.monospacedDigit())
                        }
                        if let recovery = s.recoveryPercent {
                            Text("Genvinding \(percent(recovery))")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Label("Dantherm Control", systemImage: "wind")
                        .font(.headline)
                    Text("Åbn appen og log ind")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    @ViewBuilder
    private func circularValue(_ s: DanthermSnapshot) -> some View {
        if let level = s.effectiveLevel, !s.standbyActive, !s.bonfireActive {
            Text("\(level)")
                .font(.system(.title2, design: .rounded).bold().monospacedDigit())
        } else {
            Image(systemName: s.standbyActive || s.bonfireActive ? "pause.fill" : symbol(s))
                .font(.title3.weight(.semibold))
        }
    }

    private func symbol(_ s: DanthermSnapshot) -> String {
        if s.hasAlarm { return "exclamationmark.triangle.fill" }
        return s.frostLockActive ? "snowflake" : "wind"
    }

    private func percent(_ value: Double) -> String {
        "\(Int(value.rounded())) %"
    }

    private func join(_ parts: [String?]) -> String {
        parts.compactMap { $0 }.joined(separator: " · ")
    }
}
