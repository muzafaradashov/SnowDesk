import AppKit
import CoreGraphics

struct SavedBall: Codable {
    var radius: CGFloat
    var xOffset: CGFloat
    var customization: SnowmanCustomization
    var snowDusting: CGFloat
}

struct SavedStack: Codable {
    var displayID: UInt32
    var xRatio: CGFloat
    var y: CGFloat
    var onWindow: Bool
    var balls: [SavedBall]
    var onPage: Bool? = nil
    var placedYRatio: CGFloat? = nil
}

/// Сохраняет слепленных снеговиков и снежные комы между перезапусками приложения.
final class SnowmanStore {
    static let shared = SnowmanStore()

    private var stacksByDisplay: [UInt32: [SavedStack]] = [:]
    private var pendingSave: DispatchWorkItem?
    private let fileURL: URL

    private init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = appSupport.appendingPathComponent("SnowDesk", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("snowmen.json")
        loadFromDisk()
    }

    static func displayID(for screen: NSScreen) -> UInt32 {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    func stacks(for displayID: UInt32) -> [SavedStack] {
        if let exact = stacksByDisplay[displayID] { return exact }
        // Если экран один и сохранён другой displayID (например, после переподключения), можно ничего не терять
        if NSScreen.screens.count == 1, stacksByDisplay.count == 1, let only = stacksByDisplay.values.first {
            return only
        }
        return []
    }

    func update(displayID: UInt32, stacks: [SavedStack], immediate: Bool = false) {
        if stacks.isEmpty {
            stacksByDisplay.removeValue(forKey: displayID)
        } else {
            stacksByDisplay[displayID] = stacks
        }
        if immediate {
            pendingSave?.cancel()
            pendingSave = nil
            writeToDisk()
        } else {
            scheduleSave()
        }
    }

    func flush() {
        pendingSave?.cancel()
        pendingSave = nil
        writeToDisk()
    }

    private func scheduleSave() {
        pendingSave?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.writeToDisk() }
        pendingSave = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: item)
    }

    private func loadFromDisk() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([SavedStack].self, from: data) else { return }
        var grouped: [UInt32: [SavedStack]] = [:]
        for s in decoded {
            grouped[s.displayID, default: []].append(s)
        }
        stacksByDisplay = grouped
    }

    private func writeToDisk() {
        let all = stacksByDisplay.values.flatMap { $0 }
        guard let data = try? JSONEncoder().encode(all) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
