import SwiftUI

@main
struct PlattenwerkApp: App {
    @StateObject private var store = DriveStore()
    @AppStorage("showMenuBar") private var showMenuBar = true

    var body: some Scene {
        Window("Plattenwerk", id: "main") {
            ContentView()
                .environmentObject(store)
                .frame(minWidth: 900, minHeight: 640)
        }
        .defaultSize(width: 1000, height: 760)
        .commands {
            CommandGroup(after: .toolbar) {
                Button("Aktualisieren") { store.refresh() }
                    .keyboardShortcut("r")
            }
        }

        MenuBarExtra(isInserted: $showMenuBar) {
            MenuBarView().environmentObject(store)
        } label: {
            Image(systemName: store.worst.symbol)
            if let t = store.menuTemperature { Text("\(t)°") }
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView().environmentObject(store)
        }
    }
}
