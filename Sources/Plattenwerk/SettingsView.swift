import SwiftUI
import ServiceManagement

struct SettingsView: View {
    @EnvironmentObject var store: DriveStore
    @AppStorage("showMenuBar") private var showMenuBar = true
    @AppStorage("rawHex") private var rawHex = true
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Form {
            Picker("Prüfen alle", selection: $store.intervalMinutes) {
                Text("5 Minuten").tag(5)
                Text("10 Minuten").tag(10)
                Text("30 Minuten").tag(30)
                Text("60 Minuten").tag(60)
            }
            Toggle("Mitteilung, wenn ein Laufwerk schlechter wird", isOn: $store.notify)
            Toggle("Symbol in der Menüleiste", isOn: $showMenuBar)
            Toggle("Rohwerte hexadezimal (wie CrystalDiskInfo)", isOn: $rawHex)
            Toggle("Beim Anmelden starten", isOn: $launchAtLogin)
                .onChange(of: launchAtLogin) { on in
                    do {
                        if on { try SMAppService.mainApp.register() }
                        else { try SMAppService.mainApp.unregister() }
                    } catch {
                        launchAtLogin = SMAppService.mainApp.status == .enabled
                    }
                }
            LabeledContent("smartctl", value: SmartReader.smartctlPath ?? "nicht gefunden")
        }
        .padding(20)
        .frame(width: 460)
    }
}
