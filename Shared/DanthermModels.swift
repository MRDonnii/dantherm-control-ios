import Foundation

/// Live-tilstand fra Dantherm Control (`/api/controller/state?compact=1`).
/// Dekoder tolerant, så nye eller manglende felter i gatewayen aldrig giver fejl i widgets eller Siri.
struct DanthermSnapshot: Codable, Equatable, Sendable {
    var fetchedAt: Date
    var sourceLabel: String

    var available: Bool
    var busTraffic: Bool
    var mode: String
    var smartInputsOnline: Bool
    var fanStepCount: Int
    var effectiveLevel: Int?
    var manualLevel: Int?
    var effectiveReason: String

    var outdoorTemp: Double?
    var supplyTemp: Double?
    var extractTemp: Double?
    var exhaustTemp: Double?
    var supplyAfterHeaterTemp: Double?

    var recoveryPercent: Double?
    var maxRoomCO2: Double?
    var maxRoomCO2Room: String?
    var humidity: Double?
    var supplyFanPercent: Double?
    var extractFanPercent: Double?
    var housePressurePa: Double?

    var afterheatEnabled: Bool
    var afterheatTargetC: Double?
    var afterheatValvePercent: Double?
    var frostLockActive: Bool
    var frostLockFloorC: Double?

    var quickBoostActive: Bool
    var quickBoostRemainingSec: Int
    var fireplaceActive: Bool
    var fireplaceRemainingSec: Int
    var coolBoostActive: Bool
    var coolBoostRemainingSec: Int
    var bonfireActive: Bool
    var bonfireRemainingSec: Int
    var standbyActive: Bool
    var standbyRemainingSec: Int
    var vacationActive: Bool

    var alarms: [String]

    /// Den vigtigste temperatur til indblæsning (efter varmeflade hvis tilgængelig).
    var displayedSupplyTemp: Double? {
        supplyAfterHeaterTemp ?? supplyTemp
    }

    var isAutoMode: Bool {
        mode != "manual"
    }

    var hasAlarm: Bool {
        !alarms.isEmpty
    }

    var primaryBadgeText: String {
        if hasAlarm { return "Alarm (\(alarms.count))" }
        if frostLockActive { return "Frostlås" }
        if standbyActive { return "Standby" }
        if bonfireActive { return "Bål i haven" }
        if fireplaceActive { return "Pejs" }
        if quickBoostActive { return "Quick Boost" }
        if coolBoostActive { return "Køl" }
        if vacationActive { return "Ferie" }
        return isAutoMode ? "Auto" : "Manuel"
    }

    var levelHeadline: String {
        if standbyActive { return "Standby" }
        if bonfireActive { return "Stoppet" }
        if let lvl = effectiveLevel { return "Trin \(lvl)" }
        return available ? "Aktiv" : "Offline"
    }

    var activeCountdownSeconds: Int? {
        if quickBoostActive && quickBoostRemainingSec > 0 { return quickBoostRemainingSec }
        if fireplaceActive && fireplaceRemainingSec > 0 { return fireplaceRemainingSec }
        if bonfireActive && bonfireRemainingSec > 0 { return bonfireRemainingSec }
        if coolBoostActive && coolBoostRemainingSec > 0 { return coolBoostRemainingSec }
        if standbyActive && standbyRemainingSec > 0 { return standbyRemainingSec }
        return nil
    }

    /// Kort dansk statuslinje: første alarm eller en oversat driftsårsag.
    var statusText: String {
        if let alarm = alarms.first { return alarm }
        return Self.danishReason(effectiveReason) ?? (isAutoMode ? "Automatisk styring" : "Manuelt valgt trin")
    }

    /// Gatewayens årsag blander dansk og interne engelske tekster ("…; Upshift delay").
    /// Kendte led oversættes, ukendte engelske led udelades. `nil`, hvis intet er tilbage.
    static func danishReason(_ raw: String) -> String? {
        var parts: [String] = []
        for piece in raw.components(separatedBy: "; ") {
            // Kun anlæggets egne RH/CO2-årsager er kommaseparerede; danske sætninger må ikke deles.
            let isList = piece.hasPrefix("RH ") || piece.hasPrefix("CO2 ")
            for item in isList ? piece.components(separatedBy: ", ") : [piece] {
                if let text = translateReason(item.trimmingCharacters(in: .whitespacesAndNewlines)), !parts.contains(text) {
                    parts.append(text)
                }
            }
        }
        let joined = parts.joined(separator: " · ")
        guard let first = joined.first else { return nil }
        return first.uppercased() + String(joined.dropFirst())
    }

    private static let knownReasons: [String: String] = [
        "Upshift delay": "skruer snart op",
        "Downshift delay": "skruer snart ned",
        "Hysteresis": "holder trinnet lidt endnu",
        "Boost hold": "holder trinnet lidt endnu",
        "RH/CO2 normal": "Luften er fin",
        "HA offline": "Kører på egne følere",
        "Controller starting": "Starter op",
        "No enabled control measurements": "Normal ventilation",
        "No Home Assistant room data": "Kører på egne følere",
        "HA room data stale": "Kører på egne følere",
        "Local Auto fallback": "Kører på egne følere",
        "venter på nye data fra HA": "venter på nye rumdata",
    ]

    private static func translateReason(_ text: String) -> String? {
        guard !text.isEmpty else { return nil }
        if let known = knownReasons[text] { return known }
        if text.hasPrefix("Badeværelse RH") { return "Badeværelset tørres ud" }
        if let m = captures("^RH rise (.+) \\+", in: text) { return "Fugten stiger i \(m[0])" }
        if let m = captures("^RH ([0-9]+)[0-9.]*% >", in: text) { return "Høj luftfugtighed (\(m[0]) %)" }
        if text.hasPrefix("RH "), text.contains("ignoreret") { return "Udeluften kan ikke tørre luften" }
        if let m = captures("^RH (.+) ([0-9]+)[0-9.]*% /", in: text) { return "Fugt i \(m[0]): \(m[1]) %" }
        if let m = captures("^CO2 ([0-9]+) ppm", in: text) { return "Højt CO₂ (\(m[0]) ppm)" }
        if let m = captures("^CO2 (.+?) ([0-9]+)(?: \\(grænse [0-9]+\\))? \\([^)]*\\)$", in: text) {
            return "CO₂ i \(m[0]): \(m[1]) ppm"
        }
        if let m = captures("^PM2\\.5 (.+) ([0-9]+) µg", in: text) { return "Partikler i \(m[0]): \(m[1]) µg/m³" }
        if text.hasPrefix("Ferie mode") { return text.replacingOccurrences(of: "Ferie mode", with: "Ferie") }
        let english = "(?i)\\b(delay|hysteresis|fallback|stale|demand|enabled|disabled|measurements|starting|rise|unknown|waiting|the|with)\\b"
        return text.range(of: english, options: .regularExpression) == nil ? text : nil
    }

    private static func captures(_ pattern: String, in text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (1..<match.numberOfRanges).compactMap { index in
            Range(match.range(at: index), in: text).map { String(text[$0]) }
        }
    }

    var siriSummary: String {
        var parts: [String] = []
        if standbyActive {
            parts.append("Dantherm er i standby")
        } else if bonfireActive {
            parts.append("Dantherm er sat på pause med Bål i haven")
        } else if let lvl = effectiveLevel {
            parts.append("Dantherm kører på trin \(lvl)")
        } else {
            parts.append("Dantherm er forbundet")
        }
        if quickBoostActive { parts.append("Quick Boost er aktiv") }
        else if fireplaceActive { parts.append("pejsefunktion er aktiv") }
        else if coolBoostActive { parts.append("køling er aktiv") }

        if let out = outdoorTemp, let sup = displayedSupplyTemp {
            parts.append("udeluft er \(Self.fmtTemp(out)) og indblæsning er \(Self.fmtTemp(sup))")
        }
        if let rec = recoveryPercent {
            parts.append("varmegenvinding \(Int(rec.rounded())) procent")
        }
        if frostLockActive {
            parts.append("frostlås er aktiv")
        }
        if let firstAlarm = alarms.first {
            parts.append("advarsel: \(firstAlarm)")
        }
        return parts.joined(separator: ", ") + "."
    }

    static func fmtTemp(_ v: Double?, decimals: Int = 1) -> String {
        guard let v, v.isFinite else { return "—" }
        let formatted = String(format: "%.\(decimals)f", v).replacingOccurrences(of: ".", with: ",")
        return "\(formatted)°"
    }

    static func fmtRemaining(_ seconds: Int) -> String? {
        guard seconds > 0 else { return nil }
        let mins = max(1, Int((Double(seconds) / 60.0).rounded(.up)))
        if mins >= 60 {
            let h = mins / 60
            let m = mins % 60
            return m == 0 ? "\(h) t" : "\(h) t \(m) m"
        }
        return "\(mins) min"
    }

    /// Eksempeldata til Widget-galleri og forhåndsvisning (indeholder ingen rigtige husdata).
    static var sample: DanthermSnapshot {
        DanthermSnapshot(
            fetchedAt: Date(),
            sourceLabel: "Hjemme",
            available: true,
            busTraffic: true,
            mode: "smart_auto",
            smartInputsOnline: true,
            fanStepCount: 6,
            effectiveLevel: 2,
            manualLevel: 2,
            effectiveReason: "Luften er fin · normal ventilation",
            outdoorTemp: 4.2,
            supplyTemp: 19.6,
            extractTemp: 21.4,
            exhaustTemp: 6.8,
            supplyAfterHeaterTemp: 21.8,
            recoveryPercent: 84,
            maxRoomCO2: 640,
            maxRoomCO2Room: "Stue",
            humidity: 44,
            supplyFanPercent: 38,
            extractFanPercent: 42,
            housePressurePa: -0.4,
            afterheatEnabled: true,
            afterheatTargetC: 22.0,
            afterheatValvePercent: 18,
            frostLockActive: false,
            frostLockFloorC: 18,
            quickBoostActive: false,
            quickBoostRemainingSec: 0,
            fireplaceActive: false,
            fireplaceRemainingSec: 0,
            coolBoostActive: false,
            coolBoostRemainingSec: 0,
            bonfireActive: false,
            bonfireRemainingSec: 0,
            standbyActive: false,
            standbyRemainingSec: 0,
            vacationActive: false,
            alarms: []
        )
    }
}

extension DanthermSnapshot {
    /// Parser rå JSON fra `/api/controller/state?compact=1` (eller `/api/live`).
    static func parse(jsonData: Data, sourceLabel: String, now: Date = Date()) throws -> DanthermSnapshot {
        guard let root = try JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
            throw DanthermAPIError.invalidResponse("Svaret var ikke et gyldigt JSON-objekt")
        }
        // En API-nøgle giver kun adgang til `/api/controller/state`. Dér ligger luftens temperaturer IKKE under
        // enhedens egne navne (`outdoor_temp` m.fl. findes kun i `unit` i `/api/live`), men som `recovery_*`,
        // `extract_air_temperature` og `actual_supply_air_temperature`.
        // `/api/live` pakker tilstanden ind i `controller` + `unit`, mens `/api/controller/state` er flad (evt. med `unit`).
        let ctrl = (root["controller"] as? [String: Any]) ?? root
        let unit = (root["unit"] as? [String: Any]) ?? (ctrl["unit"] as? [String: Any]) ?? [:]

        func dbl(_ keys: String...) -> Double? {
            for dict in [ctrl, unit, root] {
                for k in keys {
                    if let n = dict[k] as? Double, n.isFinite { return n }
                    if let n = dict[k] as? Int { return Double(n) }
                    if let s = dict[k] as? String, let n = Double(s.replacingOccurrences(of: ",", with: ".")), n.isFinite {
                        return n
                    }
                }
            }
            return nil
        }

        func intVal(_ keys: String...) -> Int? {
            if let v = dbl(keys.first ?? "") { return Int(v.rounded()) }
            for k in keys.dropFirst() {
                if let v = dbl(k) { return Int(v.rounded()) }
            }
            return nil
        }

        func boolVal(_ keys: String...) -> Bool {
            for dict in [ctrl, unit, root] {
                for k in keys {
                    if let b = dict[k] as? Bool { return b }
                    if let n = dict[k] as? Int { return n != 0 }
                }
            }
            return false
        }

        func strVal(_ keys: String...) -> String? {
            for dict in [ctrl, unit, root] {
                for k in keys {
                    if let s = dict[k] as? String, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        return s
                    }
                }
            }
            return nil
        }

        let qbSec = intVal("quick_boost_remaining_seconds") ?? 0
        let fpSec = intVal("fireplace_remaining_seconds") ?? 0
        let coolSec = intVal("cool_boost_remaining_seconds") ?? 0
        let bonSec = intVal("bonfire_remaining_seconds") ?? 0
        let sbSec = intVal("standby_remaining_seconds") ?? 0

        let rawAlarms: [String] = {
            if let list = ctrl["diagnostics_alarms"] as? [[String: Any]] {
                // Gatewayen sender {code, severity, text, since}. "info" er oplysning, ikke en alarm.
                return list
                    .filter { ($0["severity"] as? String) != "info" }
                    .compactMap { ($0["text"] as? String) ?? ($0["title"] as? String) ?? ($0["message"] as? String) ?? ($0["code"] as? String) }
            }
            if let list = ctrl["diagnostics_alarms"] as? [String] {
                return list
            }
            if let list = root["alarms"] as? [[String: Any]] {
                return list.compactMap { ($0["title"] as? String) ?? ($0["message"] as? String) }
            }
            return []
        }()

        let steps = (intVal("fan_step_count") == 4) ? 4 : 6
        let mode = strVal("mode") ?? "local_auto"
        let standby = boolVal("standby_active") || sbSec > 0
        let defaultReason = standby ? "Anlægget er sat i standby" : "Automatisk behovsstyring aktiv"

        return DanthermSnapshot(
            fetchedAt: now,
            sourceLabel: sourceLabel,
            available: boolVal("available", "bus_traffic") || dbl("outdoor_temp", "outdoor_temperature", "supply_temperature", "effective_level") != nil,
            busTraffic: boolVal("bus_traffic", "rs485_healthy") || dbl("bus_last_frame_age") != nil,
            mode: mode,
            smartInputsOnline: boolVal("smart_inputs_online"),
            fanStepCount: steps,
            effectiveLevel: intVal("effective_level", "fan_level"),
            manualLevel: intVal("manual_level"),
            effectiveReason: strVal("effective_reason", "controller_decision_reason") ?? defaultReason,
            outdoorTemp: dbl("recovery_outdoor_temperature", "outdoor_temp", "outdoor_temperature"),
            supplyTemp: dbl("supply_temperature", "supply_temp", "actual_supply_before_heater_temperature"),
            extractTemp: dbl("extract_air_temperature", "extract_temp", "extract_temperature"),
            exhaustTemp: dbl("recovery_exhaust_temperature", "exhaust_temp", "exhaust_temperature"),
            supplyAfterHeaterTemp: dbl("actual_supply_air_temperature", "hac1_t2ah_temperature", "supply_after_heater_temperature", "heating_coil_after_temperature"),
            recoveryPercent: dbl("supply_recovery_percent", "heat_recovery_efficiency"),
            maxRoomCO2: dbl("smart_max_co2", "max_room_co2", "co2_measured", "co2"),
            maxRoomCO2Room: strVal("smart_max_co2_room", "max_room_co2_room"),
            humidity: dbl("smart_max_rh", "max_room_rh", "humidity"),
            supplyFanPercent: dbl("actual_fan_supply_percent", "supply_fan_percent", "fan_supply_percent"),
            extractFanPercent: dbl("actual_fan_extract_percent", "extract_fan_percent", "fan_extract_percent"),
            housePressurePa: dbl("house_pressure_pa"),
            afterheatEnabled: boolVal("afterheat_enabled"),
            afterheatTargetC: dbl("afterheat_target", "afterheat_target_c", "afterheat_setpoint"),
            afterheatValvePercent: dbl("actual_afterheat_valve_percent", "afterheat_valve_percent"),
            frostLockActive: boolVal("afterheat_frost_lock", "frost_lock_active"),
            frostLockFloorC: dbl("afterheat_frost_lock_floor", "frost_lock_min_setpoint_c"),
            quickBoostActive: boolVal("quick_boost_active") || qbSec > 0,
            quickBoostRemainingSec: qbSec,
            fireplaceActive: boolVal("actual_fireplace", "fireplace") || fpSec > 0,
            fireplaceRemainingSec: fpSec,
            coolBoostActive: boolVal("cool_boost_active") || coolSec > 0,
            coolBoostRemainingSec: coolSec,
            bonfireActive: boolVal("bonfire_active") || bonSec > 0,
            bonfireRemainingSec: bonSec,
            standbyActive: standby,
            standbyRemainingSec: sbSec,
            vacationActive: boolVal("vacation_active", "vacation_enabled"),
            alarms: rawAlarms
        )
    }
}

/// Sikre hurtigkommandoer til `POST /api/controller/command`.
enum DanthermCommand: Equatable, Sendable {
    case quickBoost(minutes: Int)
    case fireplace(active: Bool, minutes: Int)
    case coolBoost(minutes: Int)
    case bonfire(minutes: Int)
    case standby(minutes: Int)
    case setAuto(smart: Bool)
    case setManualLevel(Int)
    case setVacation(Bool)

    var payload: [String: Any] {
        switch self {
        case .quickBoost(let mins):
            return ["quick_boost_minutes": max(0, mins)]
        case .fireplace(let active, let mins):
            return ["fireplace": active, "fireplace_minutes": active ? max(1, mins) : 0]
        case .coolBoost(let mins):
            return ["cool_boost_minutes": max(0, mins)]
        case .bonfire(let mins):
            return ["bonfire_minutes": max(0, mins)]
        case .standby(let mins):
            return ["standby_minutes": max(0, mins)]
        case .setAuto(let smart):
            return ["mode": smart ? "smart_auto" : "local_auto", "standby_minutes": 0]
        case .setManualLevel(let level):
            return ["mode": "manual", "manual_level": max(1, min(6, level)), "standby_minutes": 0]
        case .setVacation(let enabled):
            return ["vacation_enabled": enabled]
        }
    }
}

/// Lokal cache i App Group så widgets straks viser seneste kendte tal uden flimmer.
enum SnapshotCache {
    private static var fileURL: URL {
        DTShared.cacheDirectory.appendingPathComponent("state.json")
    }

    static func load() -> DanthermSnapshot? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(DanthermSnapshot.self, from: data)
    }

    static func save(_ snapshot: DanthermSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
