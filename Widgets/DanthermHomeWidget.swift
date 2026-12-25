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
        .description("Blæsertrin, temperaturer, varmegenvinding og luftkvalitet fra dit ventilationsanlæg.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

/// Rolig palet: farve bruges kun til at skelne luftstrømmene og til advarsler.
private enum Palette {
    static let outdoor = Color(red: 0.50, green: 0.76, blue: 0.96)
    static let supply = Color(red: 0.96, green: 0.74, blue: 0.47)
    static let extract = Color(red: 0.91, green: 0.82, blue: 0.63)
    static let exhaust = Color(red: 0.66, green: 0.75, blue: 0.85)
    static let good = Color(red: 0.52, green: 0.84, blue: 0.68)
    static let active = Color(red: 0.98, green: 0.70, blue: 0.40)
    static let alarm = Color(red: 1.00, green: 0.50, blue: 0.47)
    static let secondary = Color.white.opacity(0.68)
    static let tertiary = Color.white.opacity(0.52)
    static let card = Color.white.opacity(0.07)
}

struct DanthermWidgetBackdrop: View {
    var body: some View {
        LinearGradient(
            colors: [
                Color(red: 0.106, green: 0.188, blue: 0.267),
                Color(red: 0.059, green: 0.106, blue: 0.161),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

private struct WidgetMetric: Identifiable {
    let id: String
    let value: String
}

private struct DanthermHomeWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: DanthermEntry

    var body: some View {
        if let snap = entry.snapshot {
            Group {
                switch family {
                case .systemSmall:
                    smallView(snap)
                case .systemMedium:
                    mediumView(snap)
                default:
                    largeView(snap)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .widgetURL(URL(string: "dantherm://tab/overview"))
        } else {
            unconfiguredView
        }
    }

    // MARK: Størrelser

    private func smallView(_ s: DanthermSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                badge(s)
                Spacer(minLength: 2)
                refreshButton
            }
            Spacer(minLength: 4)
            headline(s, size: 30)
            if let recovery = s.recoveryPercent {
                Text("\(percent(recovery)) genvinding")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Palette.good)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 4)
            HStack(alignment: .bottom, spacing: 8) {
                if let outdoor = s.outdoorTemp {
                    temperature("Ude", outdoor, Palette.outdoor, size: 18)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if let supply = s.displayedSupplyTemp {
                    temperature("Indblæst", supply, Palette.supply, size: 18)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func mediumView(_ s: DanthermSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            header(s, headlineSize: 24, ringSize: 42, statusLines: 1)
            Spacer(minLength: 4)
            HStack(spacing: 8) {
                airflow(nil, from: ("Ude", s.outdoorTemp, Palette.outdoor),
                        to: ("Indblæst", s.displayedSupplyTemp, Palette.supply))
                airflow(nil, from: ("Udsug", s.extractTemp, Palette.extract),
                        to: ("Afkast", s.exhaustTemp, Palette.exhaust))
            }
            Spacer(minLength: 4)
            HStack(spacing: 12) {
                ForEach(compactMetrics(s)) { metric in
                    HStack(spacing: 4) {
                        Text(metric.id).foregroundStyle(Palette.tertiary)
                        Text(metric.value).foregroundStyle(.white.opacity(0.88))
                    }
                }
                Spacer(minLength: 0)
                Text(entry.updatedText(s)).foregroundStyle(Palette.tertiary)
            }
            .font(.system(size: 11, weight: .medium).monospacedDigit())
            .lineLimit(1)
            .minimumScaleFactor(0.75)
        }
    }

    private func largeView(_ s: DanthermSnapshot) -> some View {
        let metrics = fullMetrics(s)
        return VStack(alignment: .leading, spacing: 8) {
            header(s, headlineSize: 30, ringSize: 52, statusLines: 2)
            Spacer(minLength: 0)
            airflow("Frisk luft ind", from: ("Ude", s.outdoorTemp, Palette.outdoor),
                    to: ("Indblæst", s.displayedSupplyTemp, Palette.supply))
            airflow("Brugt luft ud", from: ("Udsug", s.extractTemp, Palette.extract),
                    to: ("Afkast", s.exhaustTemp, Palette.exhaust))
            if !metrics.isEmpty {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    ForEach(metrics) { metric in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(metric.id)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(Palette.tertiary)
                            Text(metric.value)
                                .font(.system(size: 15, weight: .semibold, design: .rounded).monospacedDigit())
                                .foregroundStyle(.white.opacity(0.92))
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Palette.card, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                }
            }
            Spacer(minLength: 0)
            Text(entry.updatedText(s, long: true))
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundStyle(Palette.tertiary)
                .lineLimit(1)
        }
    }

    private var unconfiguredView: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: "wind")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Palette.outdoor)
            Text("Dantherm Control")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
            Text(entry.errorMessage ?? "Åbn appen og log ind for at se dit anlæg.")
                .font(.system(size: 12))
                .foregroundStyle(Palette.secondary)
                .lineLimit(4)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL(URL(string: "dantherm://settings"))
    }

    // MARK: Byggesten

    private func header(_ s: DanthermSnapshot, headlineSize: CGFloat, ringSize: CGFloat, statusLines: Int) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    headline(s, size: headlineSize)
                    badge(s)
                }
                Text(s.statusText)
                    .font(.system(size: 12))
                    .foregroundStyle(s.hasAlarm ? Palette.alarm : Palette.secondary)
                    .lineLimit(statusLines)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
            if let recovery = s.recoveryPercent {
                recoveryRing(recovery, size: ringSize)
            }
            refreshButton
        }
    }

    private func headline(_ s: DanthermSnapshot, size: CGFloat) -> some View {
        Text(s.levelHeadline)
            .font(.system(size: size, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .widgetAccentable()
    }

    private func badge(_ s: DanthermSnapshot) -> some View {
        let color: Color = {
            if s.hasAlarm { return Palette.alarm }
            if s.frostLockActive || s.coolBoostActive { return Palette.outdoor }
            if s.quickBoostActive || s.fireplaceActive || s.bonfireActive || s.standbyActive { return Palette.active }
            return s.isAutoMode ? Palette.good : Palette.extract
        }()
        // Resttiden hører kun til de midlertidige funktioner, ikke til en alarm eller frostlåsen.
        let remaining = s.hasAlarm || s.frostLockActive ? nil : s.activeCountdownSeconds.flatMap(DanthermSnapshot.fmtRemaining)
        return Text([s.primaryBadgeText, remaining].compactMap { $0 }.joined(separator: " · "))
            .font(.system(size: 11, weight: .semibold).monospacedDigit())
            .foregroundStyle(color)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.16), in: Capsule())
    }

    private var refreshButton: some View {
        Button(intent: RefreshDanthermWidgetIntent()) {
            Image(systemName: "arrow.clockwise")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Palette.tertiary)
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Opdatér")
    }

    private func recoveryRing(_ value: Double, size: CGFloat) -> some View {
        ZStack {
            Circle()
                .stroke(.white.opacity(0.12), lineWidth: 4)
            Circle()
                .trim(from: 0, to: CGFloat(max(0.0, min(1.0, value / 100.0))))
                .stroke(Palette.good, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: -1) {
                Text(percent(value))
                    .font(.system(size: size * 0.27, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white)
                Text("genv.")
                    .font(.system(size: size * 0.17, weight: .medium))
                    .foregroundStyle(Palette.secondary)
            }
        }
        .padding(2)
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Varmegenvinding \(percent(value))")
    }

    private typealias AirPoint = (label: String, value: Double?, color: Color)

    /// Én luftstrøm fra → til. Et punkt uden måling udelades; mangler begge, vises feltet slet ikke.
    @ViewBuilder
    private func airflow(_ title: String?, from: AirPoint, to: AirPoint) -> some View {
        if from.value != nil || to.value != nil {
            HStack(spacing: 6) {
                if let title {
                    Text(title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Palette.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 4)
                }
                if let value = from.value {
                    temperature(from.label, value, from.color, size: title == nil ? 18 : 20)
                        .frame(width: title == nil ? nil : 62, alignment: .leading)
                }
                if from.value != nil, to.value != nil {
                    if title == nil { Spacer(minLength: 0) }
                    Image(systemName: "arrow.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.35))
                        .padding(.horizontal, title == nil ? 0 : 6)
                    if title == nil { Spacer(minLength: 0) }
                }
                if let value = to.value {
                    temperature(to.label, value, to.color, size: title == nil ? 18 : 20)
                        .frame(width: title == nil ? nil : 62, alignment: .leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    private func temperature(_ label: String, _ value: Double, _ color: Color, size: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Palette.tertiary)
            Text(DanthermSnapshot.fmtTemp(value))
                .font(.system(size: size, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(color)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    // MARK: Nøgletal (kun dem, der findes)

    private func percent(_ value: Double) -> String {
        "\(Int(value.rounded())) %"
    }

    private func compactMetrics(_ s: DanthermSnapshot) -> [WidgetMetric] {
        var list: [WidgetMetric] = []
        if let co2 = s.maxRoomCO2 { list.append(WidgetMetric(id: "CO₂", value: "\(Int(co2.rounded()))")) }
        if let humidity = s.humidity { list.append(WidgetMetric(id: "Fugt", value: percent(humidity))) }
        if s.afterheatEnabled, let target = s.afterheatTargetC {
            list.append(WidgetMetric(id: "Mål", value: DanthermSnapshot.fmtTemp(target)))
        }
        return list
    }

    private func fullMetrics(_ s: DanthermSnapshot) -> [WidgetMetric] {
        var list: [WidgetMetric] = []
        if let co2 = s.maxRoomCO2 { list.append(WidgetMetric(id: "Højeste CO₂", value: "\(Int(co2.rounded())) ppm")) }
        if let humidity = s.humidity { list.append(WidgetMetric(id: "Højeste fugt", value: percent(humidity))) }
        if s.afterheatEnabled, let target = s.afterheatTargetC {
            list.append(WidgetMetric(id: "Varmemål", value: DanthermSnapshot.fmtTemp(target)))
        }
        if let fan = s.supplyFanPercent { list.append(WidgetMetric(id: "Blæser ind", value: percent(fan))) }
        if let fan = s.extractFanPercent { list.append(WidgetMetric(id: "Blæser ud", value: percent(fan))) }
        if s.afterheatEnabled, let valve = s.afterheatValvePercent {
            list.append(WidgetMetric(id: "Varmeventil", value: percent(valve)))
        }
        return list
    }
}

private extension DanthermEntry {
    /// Klokkeslættet for selve målingen. Kunne anlægget ikke nås, siges det tydeligt.
    func updatedText(_ s: DanthermSnapshot, long: Bool = false) -> String {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: s.fetchedAt)
        let clock = String(format: "%02d.%02d", parts.hour ?? 0, parts.minute ?? 0)
        if errorMessage != nil { return long ? "Ingen kontakt · senest set \(clock)" : "Senest \(clock)" }
        return long ? "Opdateret \(clock)" : clock
    }
}
