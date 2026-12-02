import SwiftUI
import UserNotifications

@MainActor
final class DriveStore: ObservableObject {
    @Published var drives: [Drive] = []
    @Published var selectedID: String?
    @Published var loading = false
    @Published var lastRead: Date?
    @Published var toolVersion = ""

    @Published var intervalMinutes: Int =
        (UserDefaults.standard.object(forKey: "intervalMinutes") as? Int) ?? 10 {
        didSet { UserDefaults.standard.set(intervalMinutes, forKey: "intervalMinutes"); scheduleTimer() }
    }
    @Published var notify: Bool =
        (UserDefaults.standard.object(forKey: "notify") as? Bool) ?? true {
        didSet {
            UserDefaults.standard.set(notify, forKey: "notify")
            if notify { UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in } }
        }
    }

    private var timer: Timer?
    private let defaults = UserDefaults.standard

    init() {
        if notify {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
        refresh()
        scheduleTimer()
    }

    func select(_ id: String) {
        selectedID = id
        objectWillChange.send()
    }

    func selectIndex(_ i: Int) {
        guard drives.indices.contains(i) else { return }
        select(drives[i].id)
    }

    func step(_ delta: Int) {
        guard !drives.isEmpty else { return }
        let cur = drives.firstIndex { $0.id == selected?.id } ?? 0
        selectIndex((cur + delta + drives.count) % drives.count)
    }

    var selected: Drive? {
        drives.first { $0.id == selectedID } ?? drives.first
    }

    var worst: Health { drives.map(\.health).max() ?? .unknown }

    /// Temperatur für die Menüleiste: interne Platte, sonst die wärmste.
    var menuTemperature: Int? {
        drives.first(where: { $0.connection == "intern" })?.temperature
            ?? drives.compactMap(\.temperature).max()
    }

    func scheduleTimer() {
        timer?.invalidate()
        let secs = TimeInterval(max(1, intervalMinutes) * 60)
        timer = Timer.scheduledTimer(withTimeInterval: secs, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func refresh() {
        guard !loading else { return }
        loading = true
        Task.detached(priority: .userInitiated) {
            let result = SmartReader.readAll()
            let version = SmartReader.smartctlVersion
            await MainActor.run {
                self.apply(result)
                self.toolVersion = version
                self.lastRead = Date()
                self.loading = false
            }
        }
    }

    private func apply(_ new: [Drive]) {
        for d in new { track(d) }
        drives = new
        if selectedID == nil || !new.contains(where: { $0.id == selectedID }) {
            selectedID = new.first?.id
        }
    }

    // MARK: Tageshöchstwert & Meldungen

    private var today: String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    private func key(_ d: Drive) -> String { d.serial.isEmpty ? d.model : d.serial }

    func maxToday(_ d: Drive) -> Int? {
        let v = defaults.integer(forKey: "max.\(key(d)).\(today)")
        return v > 0 ? v : nil
    }

    private func track(_ d: Drive) {
        if let t = d.temperature {
            let k = "max.\(key(d)).\(today)"
            if t > defaults.integer(forKey: k) { defaults.set(t, forKey: k) }
        }

        let hk = "health.\(key(d))"
        let before = Health(rawValue: defaults.integer(forKey: hk)) ?? .unknown
        defaults.set(d.health.rawValue, forKey: hk)
        if notify, d.health >= .caution, d.health > before, before != .unknown {
            send(title: "\(d.model): \(d.health.label)",
                 body: "Der Zustand ist von „\(before.label)“ auf „\(d.health.label)“ gesunken.")
        }
    }

    private func send(title: String, body: String) {
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        c.sound = .default
        let r = UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil)
        UNUserNotificationCenter.current().add(r)
    }
}
