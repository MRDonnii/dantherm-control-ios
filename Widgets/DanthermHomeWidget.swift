import AppIntents
import SwiftUI
import WidgetKit

struct DanthermHomeWidget: Widget {
    let kind = DTShared.homeWidgetKind

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: DanthermTimelineProvider()) { entry in
            DanthermHomeWidgetView(entry: entry)
                .containerBackground(for: .widget) {
                    DanthermWidgetBackdrop()
                }
        }
        .configurationDisplayName("Dantherm Control")
        .description("Live temperaturer, varmegenvinding, frostlås og hurtige knapper til dit ventilationsanlæg.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct DanthermWidgetBackdrop: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.086, green: 0.196, blue: 0.290),
                    Color(red: 0.047, green: 0.110, blue: 0.180),
                    Color(red: 0.027, green: 0.059, blue: 0.106),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RadialGradient(
                colors: [Color(red: 0.133, green: 0.722, blue: 1.0).opacity(0.28), .clear],
                center: .topLeading,
                startRadius: 4,
                endRadius: 210
            )
            RadialGradient(
                colors: [Color(red: 1.0, green: 0.541, blue: 0.169).opacity(0.22), .clear],
                center: .bottomTrailing,
                startRadius: 4,
                endRadius: 190
            )
        }
    }
}

private struct DanthermHomeWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: DanthermEntry

    var body: some View {
        if let snap = entry.snapshot {
            switch family {
            case .systemSmall:
                smallView(snap)
            case .systemMedium:
                mediumView(snap)
            default:
                largeView(snap)
            }
        } else {
            unconfiguredView
        }
    }

    private func smallView(_ s: DanthermSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: "wind")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color(red: 0.24, green: 0.75, blue: 1.0))
                Text("Dantherm")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.82))
                Spacer(minLength: 2)
                Button(intent: RefreshDanthermWidgetIntent()) {
                    Image(systemName: "arrow.clockwise")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.65))
                }
                .buttonStyle(.plain)
            }

            Spacer(minLength: 0)

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(s.levelHeadline)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.white)
                    .minimumScaleFactor(0.75)
                    .lineLimit(1)
                if let rec = s.recoveryPercent {
                    Text("\(Int(rec.rounded()))%")
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(Color(red: 0.42, green: 0.90, blue: 0.65))
                }
            }

            badgePill(s)

            Spacer(minLength: 0)

            HStack(spacing: 4) {
                Text(DanthermSnapshot.fmtTemp(s.outdoorTemp))
                    .foregroundStyle(Color(red: 0.35, green: 0.78, blue: 1.0))
                Image(systemName: "arrow.right")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white.opacity(0.5))
                Text(DanthermSnapshot.fmtTemp(s.displayedSupplyTemp))
                    .foregroundStyle(Color(red: 1.0, green: 0.70, blue: 0.34))
            }
            .font(.subheadline.weight(.semibold).monospacedDigit())
            .lineLimit(1)
        }
        .widgetURL(URL(string: "dantherm://tab/overview"))
    }

    private func mediumView(_ s: DanthermSnapshot) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    Image(systemName: "wind")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color(red: 0.24, green: 0.75, blue: 1.0))
                    Text("Dantherm")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.82))
                    Spacer(minLength: 2)
                    Button(intent: RefreshDanthermWidgetIntent()) {
                        Image(systemName: "arrow.clockwise")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    .buttonStyle(.plain)
                }

                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(s.levelHeadline)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.white)
                    badgePill(s)
                }

                HStack(spacing: 10) {
                    tempCol("Ude", s.outdoorTemp, Color(red: 0.35, green: 0.78, blue: 1.0))
                    tempCol("Ind", s.displayedSupplyTemp, Color(red: 1.0, green: 0.70, blue: 0.34))
                    tempCol("Genv.", s.recoveryPercent, Color(red: 0.42, green: 0.90, blue: 0.65), isPercent: true)
                }

                Spacer(minLength: 0)

                HStack(spacing: 8) {
                    if let co2 = s.maxRoomCO2 {
                        Text("CO₂ \(Int(co2.rounded()))")
                    }
                    if let rh = s.humidity {
                        Text("Fugt \(Int(rh.rounded()))%")
                    }
                    if let target = s.afterheatTargetC, s.afterheatEnabled {
                        Text("Mål \(DanthermSnapshot.fmtTemp(target, decimals: 0))")
                    }
                }
                .font(.caption2.weight(.medium).monospacedDigit())
                .foregroundStyle(.white.opacity(0.65))
                .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    quickButton(
                        title: "Boost",
                        symbol: "bolt.fill",
                        active: s.quickBoostActive,
                        tint: .orange,
                        intent: ToggleQuickBoostIntent(minutes: 15)
                    )
                    quickButton(
                        title: "Pejs",
                        symbol: "flame.fill",
                        active: s.fireplaceActive,
                        tint: Color(red: 1.0, green: 0.48, blue: 0.24),
                        intent: ToggleFireplaceIntent(minutes: 30)
                    )
                }
                HStack(spacing: 6) {
                    quickButton(
                        title: "Bål",
                        symbol: "smoke.fill",
                        active: s.bonfireActive,
                        tint: Color(red: 0.95, green: 0.65, blue: 0.25),
                        intent: ToggleBonfireIntent(minutes: 60)
                    )
                    quickButton(
                        title: "Auto",
                        symbol: "sparkles",
                        active: s.isAutoMode && !s.standbyActive && !s.quickBoostActive && !s.fireplaceActive && !s.bonfireActive,
                        tint: Color(red: 0.24, green: 0.75, blue: 1.0),
                        intent: SetAutoModeIntent()
                    )
                }
            }
            .frame(width: 132)
        }
        .widgetURL(URL(string: "dantherm://tab/overview"))
    }

    private func largeView(_ s: DanthermSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "wind")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Color(red: 0.24, green: 0.75, blue: 1.0))
                    Text("Dantherm Control")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                }
                Spacer()
                badgePill(s)
                Button(intent: RefreshDanthermWidgetIntent()) {
                    Image(systemName: "arrow.clockwise")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.65))
                }
                .buttonStyle(.plain)
            }

            HStack(alignment: .firstTextBaseline) {
                Text(s.levelHeadline)
                    .font(.largeTitle.weight(.bold))
                    .foregroundStyle(.white)
                if let rem = s.activeCountdownSeconds.flatMap(DanthermSnapshot.fmtRemaining) {
                    Text("· \(rem)")
                        .font(.headline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Color(red: 1.0, green: 0.72, blue: 0.34))
                }
                Spacer()
                if let rec = s.recoveryPercent {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text("\(Int(rec.rounded())) %")
                            .font(.title3.weight(.bold).monospacedDigit())
                            .foregroundStyle(Color(red: 0.42, green: 0.90, blue: 0.65))
                        Text("Genvinding")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
            }

            Text(s.effectiveReason)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.76))
                .lineLimit(2)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                metricTile("Udeluft", DanthermSnapshot.fmtTemp(s.outdoorTemp), Color(red: 0.35, green: 0.78, blue: 1.0))
                metricTile("Indblæsning", DanthermSnapshot.fmtTemp(s.displayedSupplyTemp), Color(red: 1.0, green: 0.70, blue: 0.34))
                metricTile("Udsugning", DanthermSnapshot.fmtTemp(s.extractTemp), Color(red: 0.98, green: 0.84, blue: 0.48))
                metricTile("Afkast", DanthermSnapshot.fmtTemp(s.exhaustTemp), Color(red: 0.56, green: 0.78, blue: 0.96))
            }

            HStack(spacing: 10) {
                if let co2 = s.maxRoomCO2 {
                    Label("\(Int(co2.rounded())) ppm", systemImage: "aqi.medium")
                }
                if let rh = s.humidity {
                    Label("\(Int(rh.rounded())) %", systemImage: "drop.fill")
                }
                if s.afterheatEnabled, let target = s.afterheatTargetC {
                    Label("Mål \(DanthermSnapshot.fmtTemp(target, decimals: 0))", systemImage: "flame")
                }
                Spacer()
            }
            .font(.caption.weight(.medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.75))

            Spacer(minLength: 0)

            HStack(spacing: 8) {
                quickButton(title: "Boost", symbol: "bolt.fill", active: s.quickBoostActive, tint: .orange, intent: ToggleQuickBoostIntent(minutes: 15))
                quickButton(title: "Pejs", symbol: "flame.fill", active: s.fireplaceActive, tint: Color(red: 1.0, green: 0.48, blue: 0.24), intent: ToggleFireplaceIntent(minutes: 30))
                quickButton(title: "Bål", symbol: "smoke.fill", active: s.bonfireActive, tint: Color(red: 0.95, green: 0.65, blue: 0.25), intent: ToggleBonfireIntent(minutes: 60))
                quickButton(title: "Auto", symbol: "sparkles", active: s.isAutoMode && !s.standbyActive, tint: Color(red: 0.24, green: 0.75, blue: 1.0), intent: SetAutoModeIntent())
            }
            .frame(height: 50)
        }
        .widgetURL(URL(string: "dantherm://tab/overview"))
    }

    private var unconfiguredView: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Dantherm Control", systemImage: "wind")
                .font(.caption.weight(.bold))
                .foregroundStyle(Color(red: 0.24, green: 0.75, blue: 1.0))
            Text(entry.errorMessage ?? "Åbn appen og tilføj adresse + API-nøgle for at vise live-data.")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.8))
                .lineLimit(4)
            Spacer(minLength: 0)
            Text("Tryk for at åbne appen")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Color(red: 1.0, green: 0.70, blue: 0.34))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .widgetURL(URL(string: "dantherm://settings"))
    }

    private func badgePill(_ s: DanthermSnapshot) -> some View {
        let color: Color = {
            if s.hasAlarm { return .red }
            if s.frostLockActive { return Color(red: 0.30, green: 0.76, blue: 1.0) }
            if s.quickBoostActive || s.fireplaceActive || s.bonfireActive { return .orange }
            return Color(red: 0.36, green: 0.84, blue: 0.64)
        }()
        return Text(s.primaryBadgeText)
            .font(.caption2.weight(.bold))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(color.opacity(0.18), in: Capsule())
            .lineLimit(1)
    }

    private func tempCol(_ label: String, _ value: Double?, _ color: Color, isPercent: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.58))
            Text(isPercent ? (value.map { "\(Int($0.rounded()))%" } ?? "—") : DanthermSnapshot.fmtTemp(value))
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(color)
                .lineLimit(1)
        }
    }

    private func metricTile(_ title: String, _ value: String, _ color: Color) -> some View {
        HStack {
            Text(title)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.68))
            Spacer()
            Text(value)
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(color)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func quickButton<I: AppIntent>(
        title: String,
        symbol: String,
        active: Bool,
        tint: Color,
        intent: I
    ) -> some View {
        Button(intent: intent) {
            VStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.caption.weight(.bold))
                Text(title)
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(active ? .white : .white.opacity(0.84))
            .background(
                active ? tint.opacity(0.85) : Color.white.opacity(0.10),
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(active ? tint : Color.white.opacity(0.12), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}
