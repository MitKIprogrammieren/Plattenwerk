import Foundation

/// Liest Laufwerke über `diskutil` und SMART-Werte über `smartctl` aus.
enum SmartReader {

    // MARK: smartctl finden

    static var smartctlPath: String? {
        if let bundled = Bundle.main.url(forResource: "smartctl", withExtension: nil)?.path,
           FileManager.default.isExecutableFile(atPath: bundled) {
            return bundled
        }
        for p in ["/opt/homebrew/sbin/smartctl", "/opt/homebrew/bin/smartctl",
                  "/usr/local/sbin/smartctl", "/usr/local/bin/smartctl"]
        where FileManager.default.isExecutableFile(atPath: p) {
            return p
        }
        return nil
    }

    static var smartctlVersion: String {
        guard let path = smartctlPath,
              let out = run(path, ["--version"]),
              let line = String(data: out, encoding: .utf8)?.split(separator: "\n").first
        else { return "smartctl nicht gefunden" }
        // "smartctl 7.4 2023-08-01 r5530 [...]"
        let parts = line.split(separator: " ")
        return parts.count >= 2 ? "smartctl \(parts[1])" : String(line)
    }

    // MARK: Prozesse

    @discardableResult
    static func run(_ tool: String, _ args: [String]) -> Data? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = Pipe()
        do { try p.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return data
    }

    static func plist(_ args: [String]) -> [String: Any]? {
        guard let d = run("/usr/sbin/diskutil", args) else { return nil }
        return (try? PropertyListSerialization.propertyList(from: d, format: nil)) as? [String: Any]
    }

    static func json(_ args: [String]) -> [String: Any]? {
        guard let path = smartctlPath, let d = run(path, args) else { return nil }
        return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
    }

    // MARK: Laufwerke

    static func readAll() -> [Drive] {
        let list = plist(["list", "-plist", "physical"])
        let disks = (list?["WholeDisks"] as? [String]) ?? []
        return disks.compactMap(readDrive)
    }

    static func readDrive(_ disk: String) -> Drive? {
        let info = plist(["info", "-plist", disk]) ?? [:]

        // Virtuelle Laufwerke (Disk-Images u. ä.) überspringen
        if (info["VirtualOrPhysical"] as? String) == "Virtual" { return nil }

        let bus = (info["BusProtocol"] as? String) ?? ""
        let internalDisk = (info["Internal"] as? Bool) ?? false
        let ssd = (info["SolidState"] as? Bool) ?? false
        let size = (info["TotalSize"] as? Int64) ?? (info["Size"] as? Int64) ?? 0
        let media = (info["MediaName"] as? String) ?? disk

        var connection: String
        if internalDisk && bus != "USB" && bus != "Thunderbolt" { connection = "intern" }
        else if bus.isEmpty { connection = "extern" }
        else { connection = bus }
        if connection == "Disk Image" { return nil }

        var j = json(["-x", "-j", "/dev/\(disk)"])
        if !hasSmart(j) && bus == "USB" {
            // USB-Gehäuse brauchen oft SAT-Durchreichung
            if let alt = json(["-x", "-j", "-d", "sat", "/dev/\(disk)"]), hasSmart(alt) { j = alt }
        }

        var drive = Drive(
            id: disk, model: media, serial: "", firmware: "", capacityBytes: size,
            connection: connection, protocolName: bus, isSolidState: ssd,
            health: .unknown, lifePercent: nil, temperature: nil, powerOnHours: nil,
            powerCycles: nil, readTB: nil, writtenTB: nil, extraRows: [], attributes: [],
            smartAvailable: false, message: nil)

        guard let j = j else {
            drive.message = smartctlPath == nil
                ? "smartctl wurde nicht gefunden."
                : "smartctl hat keine Antwort geliefert."
            return drive
        }

        fill(&drive, from: j)
        return drive
    }

    static func hasSmart(_ j: [String: Any]?) -> Bool {
        guard let j else { return false }
        return j["smart_status"] != nil
            || j["nvme_smart_health_information_log"] != nil
            || j["ata_smart_attributes"] != nil
    }

    // MARK: Auswertung

    static func fill(_ d: inout Drive, from j: [String: Any]) {
        if let m = j["model_name"] as? String { d.model = m }
        d.serial = (j["serial_number"] as? String) ?? ""
        d.firmware = (j["firmware_version"] as? String) ?? ""
        if let cap = (j["user_capacity"] as? [String: Any])?["bytes"] as? Int64, cap > 0 {
            d.capacityBytes = cap
        } else if let nvmeCap = j["nvme_total_capacity"] as? Int64, nvmeCap > 0 {
            d.capacityBytes = nvmeCap
        }
        if let dev = j["device"] as? [String: Any], let proto = dev["protocol"] as? String {
            d.protocolName = proto
        }
        if let rr = j["rotation_rate"] as? Int { d.isSolidState = (rr == 0) }
        if d.protocolName == "NVMe" { d.isSolidState = true }

        if let speed = j["interface_speed"] as? [String: Any] {
            let cur = (speed["current"] as? [String: Any])?["string"] as? String
            let mx = (speed["max"] as? [String: Any])?["string"] as? String
            d.transferMode = [cur, mx].compactMap { $0 }.map(sataName).joined(separator: " | ")
        }
        let ata = (j["ata_version"] as? [String: Any])?["string"] as? String
        let nvme = (j["nvme_version"] as? [String: Any])?["string"] as? String
        d.standard = ata.map(shortStandard) ?? nvme.map { "NVM Express \($0)" }
        var feats: [String] = []
        if j["ata_smart_data"] != nil || j["nvme_smart_health_information_log"] != nil { feats.append("S.M.A.R.T.") }
        if (j["trim"] as? [String: Any])?["supported"] as? Bool == true { feats.append("TRIM") }
        if (j["ata_security"] as? [String: Any])?["enabled"] != nil { feats.append("Security") }
        if !feats.isEmpty { d.features = feats.joined(separator: ", ") }

        d.temperature = (j["temperature"] as? [String: Any])?["current"] as? Int
        d.powerOnHours = (j["power_on_time"] as? [String: Any])?["hours"] as? Int
        d.powerCycles = j["power_cycle_count"] as? Int

        d.smartAvailable = hasSmart(j)
        if !d.smartAvailable {
            let msgs = (((j["smartctl"] as? [String: Any])?["messages"]) as? [[String: Any]]) ?? []
            d.message = msgs.compactMap { $0["string"] as? String }.first
                ?? "Dieses Laufwerk gibt keine SMART-Daten an macOS weiter."
            return
        }

        var health: Health = .good
        if let passed = (j["smart_status"] as? [String: Any])?["passed"] as? Bool, !passed {
            health = .bad
        }

        if let log = j["nvme_smart_health_information_log"] as? [String: Any] {
            evaluateNVMe(&d, log: log, health: &health)
        } else if let ata = j["ata_smart_attributes"] as? [String: Any],
                  let table = ata["table"] as? [[String: Any]] {
            evaluateATA(&d, table: table, health: &health)
        }

        if let life = d.lifePercent, life <= 10 { health = max(health, .caution) }
        d.health = health
    }

    static func int(_ v: Any?) -> Int? {
        if let i = v as? Int { return i }
        if let n = v as? NSNumber { return n.intValue }
        return nil
    }

    static func evaluateNVMe(_ d: inout Drive, log: [String: Any], health: inout Health) {
        let warn = int(log["critical_warning"]) ?? 0
        let spare = int(log["available_spare"])
        let spareTh = int(log["available_spare_threshold"])
        let used = int(log["percentage_used"])
        let media = int(log["media_errors"]) ?? 0
        let errLog = int(log["num_err_log_entries"]) ?? 0
        let unsafe = int(log["unsafe_shutdowns"])

        // Bits 0 (Ersatz), 2 (Zuverlässigkeit), 3 (nur lesbar) = kritisch; Bit 1 = Temperatur
        if warn & 0b1101 != 0 { health = .bad }
        else if warn & 0b0010 != 0 { health = max(health, .caution) }
        if let s = spare, let t = spareTh, t > 0, s <= t { health = .bad }
        if media > 0 { health = max(health, .caution) }

        if let u = used { d.lifePercent = max(0, 100 - u) }
        let unit = 512_000.0 / 1e12
        if let r = int(log["data_units_read"]) { d.readTB = Double(r) * unit }
        if let w = int(log["data_units_written"]) { d.writtenTB = Double(w) * unit }
        if d.powerOnHours == nil { d.powerOnHours = int(log["power_on_hours"]) }
        if d.powerCycles == nil { d.powerCycles = int(log["power_cycles"]) }

        if let s = spare {
            d.extraRows.append(InfoRow(key: "Ersatzblöcke",
                value: spareTh.map { "\(s) % (Schwelle \($0) %)" } ?? "\(s) %"))
        }
        if let u = unsafe { d.extraRows.append(InfoRow(key: "Unsichere Abschaltungen", value: fmt(u))) }

        func st(_ bad: Bool, _ caution: Bool = false) -> Health { bad ? .bad : (caution ? .caution : .good) }
        let rows: [(String, String, String?, Health)] = [
            ("01", "Kritische Warnung", String(format: "0x%02X", warn), st(warn & 0b1101 != 0, warn & 0b0010 != 0)),
            ("02", "Temperatur", int(log["temperature"]).map { "\($0) °C" }, .good),
            ("03", "Verfügbare Ersatzblöcke", spare.map { "\($0) %" }, st(spare != nil && spareTh != nil && spare! <= spareTh!)),
            ("04", "Ersatzblock-Schwelle", spareTh.map { "\($0) %" }, .good),
            ("05", "Verbrauchte Lebensdauer", used.map { "\($0) %" }, st(false, (used ?? 0) >= 90)),
            ("06", "Gelesene Dateneinheiten", int(log["data_units_read"]).map(fmt), .good),
            ("07", "Geschriebene Dateneinheiten", int(log["data_units_written"]).map(fmt), .good),
            ("08", "Lesebefehle (Host)", int(log["host_reads"]).map(fmt), .good),
            ("09", "Schreibbefehle (Host)", int(log["host_writes"]).map(fmt), .good),
            ("0A", "Controller-Belegzeit (Min.)", int(log["controller_busy_time"]).map(fmt), .good),
            ("0B", "Einschaltvorgänge", int(log["power_cycles"]).map(fmt), .good),
            ("0C", "Betriebsstunden", int(log["power_on_hours"]).map(fmt), .good),
            ("0D", "Unsichere Abschaltungen", unsafe.map(fmt), .good),
            ("0E", "Medien- und Datenintegritätsfehler", fmt(media), st(false, media > 0)),
            ("0F", "Fehlerprotokoll-Einträge", fmt(errLog), .good),
        ]
        d.attributes = rows.compactMap { id, name, raw, status in
            guard let raw = raw else { return nil }
            return SmartAttribute(id: id, name: name, current: nil, worst: nil, threshold: nil, raw: raw, status: status)
        }
    }

    /// Deutsche Namen nach smartctl-Attributnamen (kennt herstellerspezifische Bedeutungen),
    /// Bezeichnungen wie in der deutschen CrystalDiskInfo.
    static let ataNamesByName: [String: String] = [
        "Raw_Read_Error_Rate": "Lesefehlerrate", "Throughput_Performance": "Durchsatzleistung",
        "Spin_Up_Time": "Anlaufzeit", "Start_Stop_Count": "Start/Stopp-Zähler",
        "Reallocated_Sector_Ct": "Wiederzugewiesene Sektoren", "Seek_Error_Rate": "Suchfehlerrate",
        "Seek_Time_Performance": "Suchzeitleistung", "Power_On_Hours": "Betriebsstunden",
        "Spin_Retry_Count": "Anlauf-Wiederholungen", "Calibration_Retry_Count": "Kalibrierungs-Wiederholungen",
        "Power_Cycle_Count": "Geräte-Einschaltvorgänge", "Wear_Leveling_Count": "Verschleißregulierung",
        "Used_Rsvd_Blk_Cnt_Tot": "Benutzte reservierte Blöcke (gesamt)",
        "Used_Rsvd_Blk_Cnt_Chip": "Benutzte reservierte Blöcke (Chip)",
        "Unused_Rsvd_Blk_Cnt_Tot": "Unbenutzte reservierte Blöcke (gesamt)",
        "Program_Fail_Cnt_Total": "Programmfehler (gesamt)", "Program_Fail_Count_Chip": "Programmfehler (Chip)",
        "Erase_Fail_Count_Total": "Löschfehler (gesamt)", "Erase_Fail_Count_Chip": "Löschfehler (Chip)",
        "Runtime_Bad_Block": "Laufzeit schlechter Blöcke (gesamt)",
        "Uncorrectable_Error_Cnt": "Nicht korrigierbare Fehler", "Reported_Uncorrect": "Gemeldete unkorrigierbare Fehler",
        "Command_Timeout": "Befehls-Zeitüberschreitungen", "High_Fly_Writes": "Hohe Schreibvorgänge",
        "Airflow_Temperature_Cel": "Luftstromtemperatur", "Temperature_Celsius": "Temperatur",
        "G-Sense_Error_Rate": "Erschütterungsfehler", "Power-Off_Retract_Count": "Notabschaltungen",
        "Load_Cycle_Count": "Lade-/Entladezyklen", "Hardware_ECC_Recovered": "Korrigierte Fehler (ECC)",
        "ECC_Error_Rate": "ECC-Fehlerrate", "Reallocated_Event_Count": "Neuzuweisungs-Ereignisse",
        "Current_Pending_Sector": "Schwebende Sektoren", "Offline_Uncorrectable": "Nicht korrigierbare Sektoren",
        "UDMA_CRC_Error_Count": "UltraDMA-CRC-Fehler", "CRC_Error_Count": "CRC-Fehler",
        "Multi_Zone_Error_Rate": "Schreibfehlerrate", "POR_Recovery_Count": "POR-Wiederherstellungszähler",
        "Total_LBAs_Written": "LBA geschrieben (gesamt)", "Total_LBAs_Read": "LBA gelesen (gesamt)",
        "Head_Flying_Hours": "Kopfflugstunden", "SSD_Life_Left": "SSD-Restlebensdauer",
        "Percent_Lifetime_Remain": "Restlebensdauer", "Media_Wearout_Indicator": "Medienverschleiß",
        "Unexpect_Power_Loss_Ct": "Unerwartete Stromausfälle", "Unsafe_Shutdown_Count": "Unsichere Abschaltungen",
        "Ave_Block-Erase_Count": "Durchschnittliche Löschvorgänge", "Available_Reservd_Space": "Verfügbare Reserve",
        "End-to-End_Error": "End-to-End-Fehler", "Host_Writes_32MiB": "Host-Schreibvorgänge (32 MiB)",
        "Host_Reads_32MiB": "Host-Lesevorgänge (32 MiB)", "NAND_Writes_1GiB": "NAND-Schreibvorgänge (GiB)",
        "Host_Reads_MiB": "Host-Lesevorgänge (MiB)", "Host_Writes_MiB": "Host-Schreibvorgänge (MiB)",
        "Reallocate_NAND_Blk_Cnt": "Neu zugewiesene NAND-Blöcke", "Program_Fail_Count": "Programmfehler",
        "Erase_Fail_Count": "Löschfehler", "Unused_Reserve_NAND_Blk": "Unbenutzte Reserve-NAND-Blöcke",
        "SATA_Interfac_Downshift": "SATA-Herabstufungen", "Error_Correction_Count": "Fehlerkorrekturen",
        "Current_Pending_ECC_Cnt": "Schwebende ECC-Fehler", "Unknown_Attribute": "Unbekanntes Attribut",
        "Unknown_SSD_Attribute": "Unbekanntes Attribut", "Total_Host_Sector_Write": "Geschriebene Sektoren (Host)",
        "Total_NAND_Writes": "NAND-Schreibvorgänge", "Program_Fail_Cnt": "Programmfehler",
    ]

    static let ataNames: [Int: String] = [
        1: "Lesefehlerrate", 2: "Durchsatzleistung", 3: "Anlaufzeit", 4: "Start/Stopp-Zähler",
        5: "Wiederzugewiesene Sektoren", 7: "Suchfehlerrate", 8: "Suchzeitleistung",
        9: "Betriebsstunden", 10: "Anlauf-Wiederholungen", 11: "Kalibrierungs-Wiederholungen",
        12: "Einschaltvorgänge", 160: "Nicht korrigierbare Sektoren", 161: "Gültige Ersatzblöcke",
        163: "Defekte Blöcke (Werk)", 164: "Gesamte Löschvorgänge", 165: "Maximale Löschvorgänge",
        166: "Minimale Löschvorgänge", 167: "Durchschnittliche Löschvorgänge",
        168: "Max. Löschzyklen (Spezifikation)", 169: "Restlebensdauer",
        170: "Verfügbare Reserveblöcke", 171: "Programmierfehler", 172: "Löschfehler",
        173: "Verschleißausgleich", 174: "Unerwartete Stromausfälle", 175: "Programmierfehler (Chip)",
        177: "Verschleißausgleich", 179: "Benutzte Reserveblöcke", 180: "Unbenutzte Reserveblöcke",
        181: "Programmierfehler gesamt", 182: "Löschfehler gesamt", 183: "SATA-Herabstufungen",
        184: "End-to-End-Fehler", 187: "Gemeldete unkorrigierbare Fehler", 188: "Befehls-Zeitüberschreitungen",
        189: "Hohe Schreibvorgänge", 190: "Luftstromtemperatur", 191: "Erschütterungsfehler",
        192: "Notabschaltungen", 193: "Lade-/Entladezyklen", 194: "Temperatur",
        195: "Korrigierte Fehler (ECC)", 196: "Neuzuweisungs-Ereignisse", 197: "Schwebende Sektoren",
        198: "Nicht korrigierbare Sektoren", 199: "UltraDMA-CRC-Fehler", 200: "Schreibfehlerrate",
        202: "Restlebensdauer", 206: "Flughöhe", 210: "RAID-Wiederherstellungen",
        218: "CRC-Fehler", 230: "Lebensdauer (Status)", 231: "SSD-Restlebensdauer",
        232: "Reserve verfügbar", 233: "Medienverschleiß", 234: "Gelesen (Herstellerwert)",
        235: "Gute Blockanzahl", 240: "Kopfflugstunden", 241: "Geschriebene LBAs",
        242: "Gelesene LBAs", 246: "Geschriebene Sektoren gesamt", 247: "Host-Programmierseiten",
        248: "FTL-Programmierseiten", 249: "NAND-Schreibvorgänge (GiB)",
    ]

    static func evaluateATA(_ d: inout Drive, table: [[String: Any]], health: inout Health) {
        var attrs: [SmartAttribute] = []
        var lifeCandidate: [Int: Int] = [:]

        for a in table {
            guard let id = int(a["id"]) else { continue }
            let value = int(a["value"])
            let worst = int(a["worst"])
            let thresh = int(a["thresh"])
            let rawDict = a["raw"] as? [String: Any]
            let rawVal = int(rawDict?["value"]) ?? 0
            let rawStr = (rawDict?["string"] as? String) ?? fmt(rawVal)
            let failed = ((a["when_failed"] as? String) ?? "").isEmpty == false

            var status: Health = .good
            if failed { status = .bad }
            else if [5, 197, 198].contains(id), rawVal > 0 { status = .caution }
            health = max(health, status)

            if [169, 177, 202, 231, 233].contains(id), let v = value { lifeCandidate[id] = v }

            var raw = rawStr
            if id == 194 || id == 190 { raw = "\(rawVal & 0xFF) °C" }

            let ctlName = (a["name"] as? String) ?? ""
            let name = ataNamesByName[ctlName]
                ?? (ctlName.isEmpty || ctlName.hasPrefix("Unknown") ? ataNames[id] : nil)
                ?? (ctlName.isEmpty ? "Unbekannt" : ctlName.replacingOccurrences(of: "_", with: " "))
            attrs.append(SmartAttribute(id: String(format: "%02X", id), name: name,
                                        current: value, worst: worst, threshold: thresh,
                                        raw: raw, rawValue: rawVal, status: status))

            // Gesamte Datenmenge (Herstellerangabe in Sektoren zu 512 Byte)
            if id == 241 { d.writtenTB = Double(rawVal) * 512 / 1e12 }
            if id == 242 { d.readTB = Double(rawVal) * 512 / 1e12 }
            if id == 5 { d.extraRows.append(InfoRow(key: "Wiederzugewiesene Sektoren", value: fmt(rawVal))) }
            if id == 197 { d.extraRows.append(InfoRow(key: "Schwebende Sektoren", value: fmt(rawVal))) }
        }

        if d.isSolidState {
            for id in [231, 202, 169, 233, 177] {
                if let v = lifeCandidate[id], v <= 100 { d.lifePercent = v; break }
            }
        }
        d.attributes = attrs
    }

    /// "6.0 Gb/s" → "SATA/600" wie bei CrystalDiskInfo
    static func sataName(_ s: String) -> String {
        if s.hasPrefix("6.0") { return "SATA/600" }
        if s.hasPrefix("3.0") { return "SATA/300" }
        if s.hasPrefix("1.5") { return "SATA/150" }
        return s
    }

    /// "ACS-4 T13/BSR INCITS 529 revision 5" → "ACS-4 Revision 5"
    static func shortStandard(_ s: String) -> String {
        let parts = s.split(separator: " ")
        guard let first = parts.first else { return s }
        if let r = parts.firstIndex(where: { $0.lowercased() == "revision" }), r + 1 < parts.count {
            return "\(first) Revision \(parts[r + 1])"
        }
        return String(first)
    }

    static func fmt(_ n: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "de_DE")
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }
}
