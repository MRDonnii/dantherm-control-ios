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
                    Label("Dantherm · Alarm (\(s.alarms.count))", systemImage: "exclamationmark.triangle.fill")
                } else if s.frostLockActive {
                    Label("Frostlås · \(DanthermSnapshot.fmtTemp(s.displayedSupplyTemp))", systemImage: "snowflake")
                } else {
                    Label(
                        "\(s.levelHeadline) · \(DanthermSnapshot.fmtTemp(s.displayedSupplyTemp)) · \(s.recoveryPercent.map { "\(Int($0.rounded()))%" } ?? "—")",
                        systemImage: "wind"
                    )
                }
            } else {
                Label("Dantherm · Åbn app", systemImage: "wind")
            }

        case .accessoryCircular:
            if let s {
                let pct = max(0, min(100, s.recoveryPercent ?? 0)) / 100.0
                Gauge(value: pct) {
                    Image(systemName: s.frostLockActive ? "snowflake" : "wind")
                } currentValueLabel: {
                    Text(s.effectiveLevel.map { "T\($0)" } ?? "—")
                        .font(.system(.headline, design: .rounded).bold().monospacedDigit())
                }
                .gaugeStyle(.accessoryCircular)
            } else {
                ZStack {
                    AccessoryWidgetBackground()
                    Image(systemName: "wind")
                        .font(.title3.weight(.semibold))
                }
            }

        default:
            if let s {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Image(systemName: s.hasAlarm ? "exclamationmark.triangle.fill" : (s.frostLockActive ? "snowflake" : "wind"))
                        Text("Dantherm · \(s.levelHeadline)")
                            .fontWeight(.semibold)
                    }
                    .font(.caption)
                    .lineLimit(1)

                    Text("Ude \(DanthermSnapshot.fmtTemp(s.outdoorTemp)) → Ind \(DanthermSnapshot.fmtTemp(s.displayedSupplyTemp))")
                        .font(.caption.monospacedDigit())
                        .lineLimit(1)

                    Text("\(s.primaryBadgeText) · Genv. \(s.recoveryPercent.map { "\(Int($0.rounded()))%" } ?? "—")")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Label("Dantherm Control", systemImage: "wind")
                        .font(.caption.weight(.semibold))
                    Text("Åbn appen for opsætning")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}
