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

    func testGatewayTemperatureKeys() throws {
        let json = Data(#"{"outdoor_temp": 3.5, "extract_temp": 21.0, "exhaust_temp": 6.0}"#.utf8)
        let snap = try DanthermSnapshot.parse(jsonData: json, sourceLabel: "Hjemme")
        XCTAssertEqual(snap.outdoorTemp, 3.5)
        XCTAssertEqual(snap.extractTemp, 21.0)
        XCTAssertEqual(snap.exhaustTemp, 6.0)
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

    func testAutoAuthAndNoManualTokenCopy() {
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
        XCTAssertTrue(KeychainStore.hasAnyAuthCredential)
    }
}
