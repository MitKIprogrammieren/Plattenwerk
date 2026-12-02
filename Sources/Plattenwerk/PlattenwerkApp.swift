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
            CommandMenu("Laufwerk") {
                Button("Vorheriges Laufwerk") { store.step(-1) }
                    .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
                Button("Nächstes Laufwerk") { store.step(1) }
                    .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
                Divider()
                ForEach(Array(store.drives.prefix(9).enumerated()), id: \.element.id) { i, d in
                    Button(d.model) { store.selectIndex(i) }
                        .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: .command)
                }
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
