import SwiftUI

struct ContentView: View {
    @EnvironmentObject var store: DriveStore

    var body: some View {
        VStack(spacing: 0) {
            DriveTabs()
            Divider()
            if let d = store.selected {
                ScrollView {
                    DriveDetail(drive: d)
                        .padding(20)
                        .id(d.id)
                }
            } else {
                Spacer()
                if store.loading {
                    ProgressView("Laufwerke werden gelesen …")
                } else {
                    Text("Keine Laufwerke gefunden").foregroundStyle(.secondary)
                }
                Spacer()
            }
            Divider()
            FooterBar()
        }
        .toolbar {
            ToolbarItemGroup {
                if store.loading { ProgressView().controlSize(.small) }
                Button { store.refresh() } label: {
                    Label("Aktualisieren", systemImage: "arrow.clockwise")
                }
                .help("Alle Laufwerke neu einlesen (⌘R)")
            }
        }
    }
}

// MARK: Reiter

struct DriveTabs: View {
    @EnvironmentObject var store: DriveStore

    var body: some View {
        HStack(spacing: 8) {
            ForEach(store.drives) { d in
                let on = d.id == store.selected?.id
                Button {
                    store.select(d.id)
                } label: {
                    HStack(spacing: 10) {
                        Circle().fill(d.health.color).frame(width: 12, height: 12)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(d.model).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                            Text(subtitle(d)).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .frame(minWidth: 150, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
                    .overlay(RoundedRectangle(cornerRadius: 8)
                        .stroke(on ? Color.accentColor : Color.secondary.opacity(0.25), lineWidth: on ? 2 : 1))
                    .contentShape(RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(TabButtonStyle())
                .help("\(d.model) anzeigen")
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    func subtitle(_ d: Drive) -> String {
        var parts = [d.health.label]
        if let t = d.temperature { parts.append("\(t) °C") }
        parts.append(d.connection)
        return parts.joined(separator: " · ")
    }
}

struct TabButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.7 : 1)
    }
}

// MARK: Detail

struct DriveDetail: View {
    @EnvironmentObject var store: DriveStore
    let drive: Drive
    @State private var showSerial = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(drive.model).font(.system(size: 22, weight: .semibold))
                Text("\(drive.capacityText) · \(drive.protocolName) · \(drive.id)")
                    .foregroundStyle(.secondary)
            }

            HStack(alignment: .top, spacing: 18) {
                VStack(spacing: 12) {
                    Badge(title: "Zustand", value: drive.health.label,
                          sub: lifeText, color: drive.health.color)
                    Badge(title: "Temperatur",
                          value: drive.temperature.map { "\($0) °C" } ?? "—",
                          sub: store.maxToday(drive).map { "max. heute \($0) °C" } ?? " ",
                          color: drive.tempColor)
                }
                .frame(width: 210)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 24), GridItem(.flexible())],
                          alignment: .leading, spacing: 0) {
                    ForEach(infoRows) { r in
                        VStack(spacing: 0) {
                            HStack {
                                Text(r.key).foregroundStyle(.secondary)
                                Spacer()
                                if r.key == "Seriennummer" {
                                    Text(showSerial ? r.value : masked(r.value))
                                        .onTapGesture { showSerial.toggle() }
                                        .help("Klicken zum Ein-/Ausblenden")
                                } else {
                                    Text(r.value)
                                }
                            }
                            .font(.system(size: 12.5).monospacedDigit())
                            .padding(.vertical, 7)
                            Divider()
                        }
                    }
                }
            }

            if let msg = drive.message {
                Label(msg, systemImage: "info.circle")
                    .foregroundStyle(.secondary)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.08)))
            }

            if !drive.attributes.isEmpty {
                AttributeTable(drive: drive)
            }
        }
        .textSelection(.enabled)
    }

    var lifeText: String {
        if let l = drive.lifePercent { return "\(l) % Lebensdauer" }
        return drive.smartAvailable ? "SMART geprüft" : "keine SMART-Daten"
    }

    func masked(_ s: String) -> String {
        guard s.count > 4 else { return s }
        return String(repeating: "•", count: min(8, s.count - 4)) + s.suffix(4)
    }

    var infoRows: [InfoRow] {
        var rows: [InfoRow] = []
        if !drive.firmware.isEmpty { rows.append(.init(key: "Firmware", value: drive.firmware)) }
        if !drive.serial.isEmpty { rows.append(.init(key: "Seriennummer", value: drive.serial)) }
        rows.append(.init(key: "Anschluss", value: drive.connection))
        if let t = drive.transferMode, !t.isEmpty { rows.append(.init(key: "Übertragungsmodus", value: t)) }
        if let s = drive.standard { rows.append(.init(key: "Standard", value: s)) }
        if let f = drive.features { rows.append(.init(key: "Eigenschaften", value: f)) }
        rows.append(.init(key: "Typ", value: drive.isSolidState ? "SSD" : "Festplatte (HDD)"))
        if let h = drive.powerOnHours { rows.append(.init(key: "Betriebsstunden", value: "\(SmartReader.fmt(h)) h")) }
        if let c = drive.powerCycles { rows.append(.init(key: "Einschaltvorgänge", value: SmartReader.fmt(c))) }
        if let r = drive.readTB { rows.append(.init(key: "Lesevorgänge (gesamt)", value: gb(r))) }
        if let w = drive.writtenTB { rows.append(.init(key: "Schreibvorgänge (gesamt)", value: gb(w))) }
        rows.append(contentsOf: drive.extraRows)
        return rows
    }

    /// Wie CrystalDiskInfo: Bytes / 1024³, ohne Nachkommastellen
    func gb(_ tb: Double) -> String {
        let g = Int((tb * 1e12 / 1_073_741_824).rounded())
        return "\(SmartReader.fmt(g)) GB"
    }
}

struct Badge: View {
    let title: String
    let value: String
    let sub: String
    let color: Color

    var body: some View {
        VStack(spacing: 2) {
            Text(title.uppercased()).font(.system(size: 11)).opacity(0.9).tracking(0.5)
            Text(value).font(.system(size: 28, weight: .bold))
            Text(sub).font(.system(size: 13)).opacity(0.95)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(LinearGradient(colors: [color.opacity(0.92), color], startPoint: .top, endPoint: .bottom))
        )
    }
}

// MARK: SMART-Tabelle

struct AttributeTable: View {
    let drive: Drive
    @AppStorage("rawHex") private var rawHex = true

    var body: some View {
        Group {
            if drive.attributes.contains(where: { $0.current != nil }) {
                Table(drive.attributes) {
                    TableColumn("ID") { (a: SmartAttribute) in Text(a.id).monospacedDigit() }.width(40)
                    TableColumn("Attribut") { (a: SmartAttribute) in Text(a.name) }
                    TableColumn("Aktuell") { (a: SmartAttribute) in Text(num(a.current)).monospacedDigit() }.width(60)
                    TableColumn("Schlechtester") { (a: SmartAttribute) in Text(num(a.worst)).monospacedDigit() }.width(90)
                    TableColumn("Schwelle") { (a: SmartAttribute) in Text(num(a.threshold)).monospacedDigit() }.width(65)
                    TableColumn("Rohwert") { (a: SmartAttribute) in rawCell(a) }.width(min: 110, ideal: 140)
                    TableColumn("Status") { (a: SmartAttribute) in StatusPill(status: a.status) }.width(80)
                }
            } else {
                Table(drive.attributes) {
                    TableColumn("ID") { (a: SmartAttribute) in Text(a.id).monospacedDigit() }.width(40)
                    TableColumn("Attribut") { (a: SmartAttribute) in Text(a.name) }
                    TableColumn("Rohwert") { (a: SmartAttribute) in rawCell(a) }.width(min: 110, ideal: 160)
                    TableColumn("Status") { (a: SmartAttribute) in StatusPill(status: a.status) }.width(80)
                }
            }
        }
        .frame(minHeight: CGFloat(min(drive.attributes.count, 18)) * 26 + 34)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.25)))
    }

    func num(_ v: Int?) -> String { v.map { String($0) } ?? "" }

    func rawCell(_ a: SmartAttribute) -> some View {
        let text = (rawHex && a.rawValue != nil) ? String(format: "%012llX", Int64(a.rawValue!)) : a.raw
        return Text(text).monospacedDigit().frame(maxWidth: .infinity, alignment: .trailing)
    }
}

struct StatusPill: View {
    let status: Health
    var body: some View {
        Text(status == .good ? "OK" : status.label)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 8).padding(.vertical, 2)
            .background(Capsule().fill(status.color))
    }
}

// MARK: Fußzeile

struct FooterBar: View {
    @EnvironmentObject var store: DriveStore

    var body: some View {
        HStack {
            Text("Daten: \(store.toolVersion)" + (store.lastRead.map { " · zuletzt gelesen \($0.formatted(date: .omitted, time: .shortened))" } ?? ""))
            Spacer()
            Text("Prüfung alle \(store.intervalMinutes) Min" + (store.notify ? " · Meldung bei „Vorsicht“" : ""))
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 20).padding(.vertical, 8)
    }
}
