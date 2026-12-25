#if STORE_BUILD
import AppKit

@MainActor
final class LicenseController {
    private var receipt: LicenseReceipt?
    private var busy = false
    private var timer: Timer?
    private var product: String { Bundle.main.object(forInfoDictionaryKey: "StoreProduct") as? String ?? "" }
    private var testing: Bool { Bundle.main.object(forInfoDictionaryKey: "StoreMode") as? String == "test" }
    private var org: String? { Bundle.main.object(forInfoDictionaryKey: "PolarOrganization") as? String }
    private var transferOrigin: URL? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "TransferOrigin") as? String,
              let components = URLComponents(string: raw), components.scheme == "https",
              components.host != nil, components.path.isEmpty, components.user == nil,
              components.password == nil, components.query == nil, components.fragment == nil
        else { return nil }
        return components.url
    }
    private lazy var api = LicenseAPI(product: product, test: testing, polarOrganization: org,
                                     transferOrigin: transferOrigin)

    func start(_ ready: @escaping () -> Void) {
        // Accessory apps have no automatic Edit menu. Enable Cmd+V in the key field.
        let main = NSMenu()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        main.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = edit
        NSApp.mainMenu = main
        Task { await self.check(ready) }
    }

    private func prompt(_ message: String, _ details: String, _ action: String, input: NSSecureTextField? = nil) -> Bool {
        let alert = NSAlert()
        alert.messageText = message + (testing ? " (Test mode)" : "")
        alert.informativeText = details
        alert.addButton(withTitle: action)
        alert.addButton(withTitle: input == nil && receipt != nil ? "Cancel" : "Quit")
        if let input {
            alert.accessoryView = input
            alert.window.initialFirstResponder = input
        }
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func check(_ ready: (() -> Void)? = nil) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        let source: String
        if product == "snowdesk-mac-gumroad" { source = "Gumroad receipt" }
        else if transferOrigin != nil { source = "SnowDesk checkout" }
        else if org != nil { source = "Polar customer portal" }
        else { source = "Dodo Payments email" }
        var hint = "Paste the license key from your \(source). One license activates one Mac at a time."
        while true {
            do {
                let store = try LicenseStore(product: product, test: testing)
                if let saved = try store.read() {
                    do {
                        let verified = try await api.verify(saved)
                        if verified != saved { try store.save(verified) }
                        receipt = verified
                    } catch LicenseError.rejected {
                        try store.remove()
                        receipt = nil
                        throw LicenseError.rejected
                    }
                } else {
                    let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 310, height: 25))
                    field.placeholderString = "License key"
                    guard prompt("Activate SnowDesk", hint, "Activate", input: field) else {
                        NSApp.terminate(nil)
                        return
                    }
                    let key = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !key.isEmpty else { continue }
                    let newReceipt = try await api.activate(key)
                    do { try store.save(newReceipt) }
                    catch {
                        try await api.deactivate(newReceipt)
                        throw LicenseError.storage
                    }
                    receipt = newReceipt
                }
                if let ready {
                    ready()
                    timer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
                        Task { @MainActor in await self?.check() }
                    }
                }
                return
            } catch LicenseError.rejected {
                if ready == nil { endSession("This SnowDesk license is no longer valid."); return }
                hint = LicenseError.rejected.localizedDescription
            } catch {
                if ready == nil { endSession(error.localizedDescription); return }
                guard prompt("Couldn’t activate SnowDesk", error.localizedDescription, "Try Again") else {
                    NSApp.terminate(nil)
                    return
                }
            }
        }
    }

    private func endSession(_ details: String) {
        let alert = NSAlert()
        alert.messageText = "Open SnowDesk again to verify your license"
        alert.informativeText = details
        alert.addButton(withTitle: "Quit")
        alert.runModal()
        NSApp.terminate(nil)
    }

    func releaseMac() {
        guard let receipt, !busy else { return }
        busy = true
        guard prompt("Deactivate this Mac?", "SnowDesk will quit. Use the same key to activate another Mac.", "Deactivate") else {
            busy = false
            return
        }
        Task {
            defer { self.busy = false }
            do {
                let store = try LicenseStore(product: self.product, test: self.testing)
                try await self.api.deactivate(receipt)
                try store.remove()
                NSApp.terminate(nil)
            } catch {
                let alert = NSAlert()
                alert.messageText = "SnowDesk license"
                alert.informativeText = error.localizedDescription
                alert.runModal()
            }
        }
    }
}
#endif
