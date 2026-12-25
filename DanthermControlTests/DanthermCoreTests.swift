import XCTest
@testable import DanthermControl

final class DanthermCoreTests: XCTestCase {
    func testURLNormalization() {
        XCTAssertEqual(URLNormalization.normalize("192.168.1.50:8080"), "http://192.168.1.50:8080")
        XCTAssertEqual(URLNormalization.normalize("dantherm.example.ts.net/", defaultHTTPS: true), "https://dantherm.example.ts.net")
        XCTAssertEqual(URLNormalization.normalize("http://dantherm.local:8080///"), "http://dantherm.local:8080")
        XCTAssertNil(URLNormalization.normalize("   "))
        XCTAssertNil(URLNormalization.normalize("ftp://example.com"))
    }

    func testDeepLinkParsing() {
        XCTAssertEqual(URLNormalization.deepLinkSection(from: URL(string: "dantherm://tab/history")!), "history")
        XCTAssertEqual(URLNormalization.deepLinkSection(from: URL(string: "dantherm://settings")!), "settings")
        XCTAssertEqual(URLNormalization.deepLinkSection(from: URL(string: "dantherm://comfort")!), "comfort")
        XCTAssertNil(URLNormalization.deepLinkSection(from: URL(string: "https://example.com")!))
    }

    func testSnapshotParsingAndFrostLock() throws {
        let json = """
        {
          "available": true,
          "bus_traffic": true,
          "mode": "smart_auto",
          "smart_inputs_online": true,
          "fan_step_count": 6,
          "effective_level": 2,
          "effective_reason": "Normal drift",
          "outdoor_temperature": 1.5,
          "supply_temperature": 19.2,
          "supply_after_heater_temperature": 22.1,
          "extract_temperature": 21.4,
          "exhaust_temperature": 5.8,
          "supply_recovery_percent": 85.4,
          "max_room_co2": 710,
          "afterheat_enabled": true,
          "afterheat_target_c": 22.0,
          "afterheat_frost_lock": true,
          "quick_boost_remaining_seconds": 0,
          "diagnostics_alarms": []
        }
        """.data(using: .utf8)!

        let snap = try DanthermSnapshot.parse(jsonData: json, sourceLabel: "Hjemme")
        XCTAssertTrue(snap.available)
        XCTAssertEqual(snap.effectiveLevel, 2)
        XCTAssertEqual(snap.displayedSupplyTemp, 22.1)
        XCTAssertEqual(snap.primaryBadgeText, "Frostlås")
        XCTAssertTrue(snap.frostLockActive)
        XCTAssertTrue(snap.siriSummary.contains("frostlås er aktiv"))
        XCTAssertEqual(DanthermSnapshot.fmtTemp(snap.outdoorTemp), "1,5°")
    }

    /// Samme nøgler og typer som gatewayens `/api/controller/state?compact=1`; alle tal og rumnavne er opdigtede.
    private static let controllerStateJSON = """
    {
      "mode": "smart_auto", "manual_level": 3, "fan_step_count": 6, "max_level": 6,
      "effective_level": 3, "effective_source": "ha_smart",
      "effective_reason": "Luften er fin · normal ventilation; Upshift delay",
      "fireplace": false, "actual_fireplace": false, "fireplace_remaining_seconds": 0,
      "quick_boost_active": false, "quick_boost_remaining_seconds": 0,
      "cool_boost_active": false, "cool_boost_remaining_seconds": 0,
      "bonfire_active": false, "bonfire_remaining_seconds": 0,
      "standby_active": false, "standby_remaining_seconds": null,
      "vacation_enabled": true, "vacation_active": false, "vacation_pending": true,
      "rs485_healthy": true, "smart_inputs_online": true,
      "measurements": {"rh": null, "co2": null, "outdoor": 5.0, "room": 21.0},
      "recovery_outdoor_temperature": 5.12, "recovery_outdoor_source": "t1",
      "recovery_exhaust_temperature": 7.4, "recovery_exhaust_source": "t4",
      "extract_air_temperature": 21.3, "extract_air_temperature_source": "t3", "extract_temp_raw": 20.9,
      "actual_supply_before_heater_temperature": 18.8,
      "actual_supply_air_temperature": 21.9, "actual_supply_air_temperature_source": "onewire",
      "hac1_t2ah_temperature": 21.7,
      "supply_recovery_percent": 84.6,
      "smart_max_co2": 700.0, "smart_max_co2_room": "Rum A", "smart_max_rh": 45.0, "smart_max_rh_room": "Rum B",
      "co2_measured": null, "co2_raw": null,
      "actual_fan_supply_percent": 40, "actual_fan_extract_percent": 50,
      "house_pressure_pa": null,
      "afterheat_enabled": true, "afterheat_setpoint": 21, "afterheat_target": 21.5,
      "afterheat_valve_percent": 12.0, "actual_afterheat_valve_percent": 12.0,
      "afterheat_frost_lock": false, "afterheat_frost_lock_floor": 18.0,
      "diagnostics_status": "ok", "diagnostics_alarm_count": 1, "diagnostics_alarm_text": "Til orientering",
      "diagnostics_alarms": [{"code": "x", "severity": "info", "text": "Til orientering", "since": 1}]
    }
    """

    func testControllerStateFindsEveryShownValue() throws {
        let snap = try DanthermSnapshot.parse(jsonData: Data(Self.controllerStateJSON.utf8), sourceLabel: "Hjemme")
        XCTAssertEqual(snap.effectiveLevel, 3)
        XCTAssertEqual(snap.outdoorTemp, 5.12)
        XCTAssertEqual(snap.displayedSupplyTemp, 21.9)
        XCTAssertEqual(snap.supplyTemp, 18.8)
        XCTAssertEqual(snap.extractTemp, 21.3)
        XCTAssertEqual(snap.exhaustTemp, 7.4)
        XCTAssertEqual(snap.recoveryPercent, 84.6)
        XCTAssertEqual(snap.maxRoomCO2, 700)
        XCTAssertEqual(snap.maxRoomCO2Room, "Rum A")
        XCTAssertEqual(snap.humidity, 45)
        XCTAssertEqual(snap.supplyFanPercent, 40)
        XCTAssertEqual(snap.extractFanPercent, 50)
        XCTAssertEqual(snap.afterheatTargetC, 21.5)
        XCTAssertEqual(snap.afterheatValvePercent, 12)
        XCTAssertNil(snap.housePressurePa)
        XCTAssertTrue(snap.busTraffic)
        XCTAssertFalse(snap.vacationActive)
        XCTAssertFalse(snap.hasAlarm)
        XCTAssertEqual(snap.primaryBadgeText, "Auto")
        XCTAssertEqual(snap.statusText, "Luften er fin · normal ventilation · skruer snart op")
    }

    func testAlarmTextAndDisabledAfterheat() throws {
        let json = Data(#"{"effective_level": 2, "afterheat_enabled": false, "afterheat_target": 20.0, "diagnostics_alarms": [{"code": "a", "severity": "warning", "text": "Filteret bør skiftes", "since": 1}]}"#.utf8)
        let snap = try DanthermSnapshot.parse(jsonData: json, sourceLabel: "Hjemme")
        XCTAssertFalse(snap.afterheatEnabled)
        XCTAssertEqual(snap.alarms, ["Filteret bør skiftes"])
        XCTAssertEqual(snap.statusText, "Filteret bør skiftes")
    }

    func testLiveFormatStillParses() throws {
        let json = Data(#"{"controller": {"effective_level": 2}, "unit": {"outdoor_temp": 3.5, "extract_temp": 21.0, "exhaust_temp": 6.0}}"#.utf8)
        let snap = try DanthermSnapshot.parse(jsonData: json, sourceLabel: "Hjemme")
        XCTAssertEqual(snap.outdoorTemp, 3.5)
        XCTAssertEqual(snap.extractTemp, 21.0)
        XCTAssertEqual(snap.exhaustTemp, 6.0)
    }

    func testReasonsAreDanish() {
        let cases: [(String, String?)] = [
            ("RH/CO2 normal", "Luften er fin"),
            ("HA offline; RH 61.2% > 55.0%, CO2 900 ppm > 800 ppm, Downshift delay",
             "Kører på egne følere · Høj luftfugtighed (61 %) · Højt CO₂ (900 ppm) · skruer snart ned"),
            ("CO2 Rum 2 1043 (grænse 900) (auto)", "CO₂ i Rum 2: 1043 ppm"),
            ("CO2 Rum A 910 (high)", "CO₂ i Rum A: 910 ppm"),
            ("RH Rum A 62.3% / 55% (auto)", "Fugt i Rum A: 62 %"),
            ("RH rise Bad +8.0%/10m (auto)", "Fugten stiger i Bad"),
            ("Badeværelse RH Bad 70.1% · udtørring (top 75%, slut 60%)", "Badeværelset tørres ud"),
            ("Frostsikring: mindst 18 °C, mens det fryser", "Frostsikring: mindst 18 °C, mens det fryser"),
            ("Some unknown delay", nil),
            ("", nil),
        ]
        for (raw, expected) in cases {
            XCTAssertEqual(DanthermSnapshot.danishReason(raw), expected, raw)
        }
    }

    func testCommandPayloads() {
        let qb = DanthermCommand.quickBoost(minutes: 15).payload
        XCTAssertEqual(qb["quick_boost_minutes"] as? Int, 15)

        let fp = DanthermCommand.fireplace(active: true, minutes: 30).payload
        XCTAssertEqual(fp["fireplace"] as? Bool, true)
        XCTAssertEqual(fp["fireplace_minutes"] as? Int, 30)

        let lvl = DanthermCommand.setManualLevel(4).payload
        XCTAssertEqual(lvl["mode"] as? String, "manual")
        XCTAssertEqual(lvl["manual_level"] as? Int, 4)
        XCTAssertEqual(lvl["standby_minutes"] as? Int, 0)
    }

    func testLockMachineLifecycle() {
        var m = LockMachine(enabled: true, hideInSwitcher: true, lockAfter: 60)
        m.launch()
        XCTAssertTrue(m.locked)
        XCTAssertTrue(m.shouldPrompt)

        m.beginAuth()
        m.scene(.inactive)
        XCTAssertFalse(m.covered)
        m.endAuth(success: true)
        XCTAssertFalse(m.locked)
        XCTAssertFalse(m.showsWindow)

        let t0 = Date(timeIntervalSince1970: 1000)
        m.scene(.inactive, at: t0)
        XCTAssertTrue(m.covered)
        m.scene(.background, at: t0)
        // Under 60 s: forbliver ulåst
        m.scene(.active, at: t0.addingTimeInterval(30))
        XCTAssertFalse(m.locked)

        // Over 60 s: låser ved retur
        m.scene(.background, at: t0)
        m.scene(.active, at: t0.addingTimeInterval(65))
        XCTAssertTrue(m.locked)
        XCTAssertTrue(m.shouldPrompt)
    }

    func testSharedSettingsIgnoresEmptyAndClearsCleanly() {
        let prevHome = SharedSettings.homeURL
        let prevOutside = SharedSettings.outsideURL
        defer {
            SharedSettings.homeURL = prevHome
            SharedSettings.outsideURL = prevOutside
        }

        SharedSettings.homeURL = ""
        XCTAssertNil(DTShared.defaults.object(forKey: "dt.homeURL"))
        XCTAssertNil(UserDefaults.standard.object(forKey: "dt.homeURL"))
        XCTAssertEqual(SharedSettings.homeURL, "")

        // En tom streng i App Group må ikke skygge for en gyldig værdi i standard-store
        DTShared.defaults.set("", forKey: "dt.homeURL")
        UserDefaults.standard.set("http://192.0.2.10:8080", forKey: "dt.homeURL")
        XCTAssertEqual(SharedSettings.homeURL, "http://192.0.2.10:8080")

        // Ved sletning med tom streng skal begge stores ryddes
        SharedSettings.homeURL = "   "
        XCTAssertNil(DTShared.defaults.object(forKey: "dt.homeURL"))
        XCTAssertNil(UserDefaults.standard.object(forKey: "dt.homeURL"))
        XCTAssertEqual(SharedSettings.homeURL, "")

        SharedSettings.outsideURL = "  https://dantherm.example.ts.net  "
        XCTAssertEqual(SharedSettings.outsideURL, "https://dantherm.example.ts.net")
        SharedSettings.outsideURL = ""
        XCTAssertNil(DTShared.defaults.object(forKey: "dt.outsideURL"))
        XCTAssertEqual(SharedSettings.outsideURL, "")
    }

    func testAutoAuthAndNoManualTokenCopy() throws {
        let msg = DanthermAPIError.missingAPIKey.errorDescription ?? ""
        XCTAssertTrue(msg.contains("log ind"))
        XCTAssertFalse(msg.contains("Adgang for programmer"))
        XCTAssertFalse(msg.contains("API-nøgle"))

        XCTAssertEqual(DanthermAPIClient.sanitizedKeyName(deviceName: "Min \"iPhone\""), "Dantherm iOS (Min iPhone)")
        XCTAssertEqual(DanthermAPIClient.sanitizedKeyName(deviceName: "   "), "Dantherm iOS (iPhone)")
        let longName = DanthermAPIClient.sanitizedKeyName(deviceName: String(repeating: "A", count: 60))
        XCTAssertLessThanOrEqual(longName.count, 48)

        let prevKey = KeychainStore.get(.apiKey)
        let prevCookie = KeychainStore.get(.sessionCookie)
        defer {
            KeychainStore.set(prevKey, for: .apiKey)
            KeychainStore.set(prevCookie, for: .sessionCookie)
        }
        KeychainStore.set(nil, for: .apiKey)
        KeychainStore.set(nil, for: .sessionCookie)
        XCTAssertFalse(KeychainStore.hasAnyAuthCredential)
        KeychainStore.set("sid=demo", for: .sessionCookie)
        // Et usigneret simulatorbyg (CI) har ingen nøglering-rettighed, så her kan intet gemmes.
        try XCTSkipIf(KeychainStore.get(.sessionCookie) == nil, "Nøgleringen er ikke tilgængelig i et usigneret byg")
        XCTAssertTrue(KeychainStore.hasAnyAuthCredential)
    }
}
