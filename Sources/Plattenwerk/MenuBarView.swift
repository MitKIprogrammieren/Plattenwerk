import SwiftUI

struct MenuBarView: View {
    @EnvironmentObject var store: DriveStore
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(store.drives) { d in
                Button {
                    store.selectedID = d.id
                    openMain()
                } label: {
                    HStack(spacing: 8) {
                        Circle().fill(d.health.color).frame(width: 10, height: 10)
                        Text(d.model).lineLimit(1)
                        Spacer(minLength: 12)
                        Text([d.temperature.map { "\($0) °C" }, d.health.label]
                                .compactMap { $0 }.joined(separator: " · "))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 5).padding(.horizontal, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if store.drives.isEmpty {
                Text(store.loading ? "Wird gelesen …" : "Keine Laufwerke").foregroundStyle(.secondary)
            }
            Divider().padding(.vertical, 4)
            HStack {
                Button("Fenster öffnen") { openMain() }
                Spacer()
                Button { store.refresh() } label: { Image(systemName: "arrow.clockwise") }
                    .help("Aktualisieren")
                Button("Beenden") { NSApp.terminate(nil) }
            }
        }
        .font(.system(size: 12))
        .padding(12)
        .frame(width: 300)
    }

    func openMain() {
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }
}
