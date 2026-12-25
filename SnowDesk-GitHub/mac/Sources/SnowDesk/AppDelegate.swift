import AppKit
import ServiceManagement

/// Menu item that executes a closure directly.
final class ActionItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, state on: Bool? = nil, key: String = "", _ handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: key)
        target = self
        if let on = on { state = on ? .on : .off }
    }

    required init(coder: NSCoder) { fatalError("not supported") }

    @objc private func fire() { handler() }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var overlays: [Overlay] = []
    private weak var backgroundPointerScene: SnowScene?
    private var pendingClick: CGPoint?
    private var plantingTrees = false
    private var pointerMonitor: Any?
    private var visitTimer: Timer?
    private var visibilityTimer: Timer?
    private var effectsPaused = false
    private var nextVisit = Date().addingTimeInterval(.random(in: 60...150))
    private let settings = Settings.shared
    #if STORE_BUILD
    @MainActor private lazy var license = LicenseController()
    #endif

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if STORE_BUILD
        license.start { [weak self] in self?.startDesktop() }
        #else
        startDesktop()
        #endif
    }

    private func startDesktop() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            if let img = NSImage(systemSymbolName: "snowflake", accessibilityDescription: "SnowDesk") {
                img.isTemplate = true
                button.image = img
            } else {
                button.title = "❄︎"
            }
        }
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        buildOverlays()
        let visibilityTimer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            self?.updateOverlayVisibility()
        }
        self.visibilityTimer = visibilityTimer
        RunLoop.main.add(visibilityTimer, forMode: .common)
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification,
                                               object: nil)
        pointerMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
            self?.observePagePointer(event)
        }
        scheduleNextVisit(first: true)
        visitTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            self?.visitTick()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        visibilityTimer?.invalidate()
        if let pointerMonitor { NSEvent.removeMonitor(pointerMonitor) }
        for overlay in overlays {
            overlay.scene.garden.endDrag()
            overlay.scene.flushSavedState(immediate: true)
        }
        SnowmanStore.shared.flush()
    }

    private func buildOverlays() {
        backgroundPointerScene = nil
        pendingClick = nil
        plantingTrees = false
        overlays.forEach { $0.close() }
        overlays = NSScreen.screens.map { Overlay(screen: $0) }
        updateOverlayVisibility()
    }

    private func updateOverlayVisibility() {
        let tracker = WindowTracker.shared
        if !effectsPaused { tracker.refreshIfNeeded(now: CACurrentMediaTime()) }
        for overlay in overlays {
            let suspended = effectsPaused || tracker.fullScreenDisplays.contains(overlay.window.frame)
            if suspended && backgroundPointerScene === overlay.scene {
                backgroundPointerScene = nil
                pendingClick = nil
            }
            overlay.setSuspended(suspended)
        }
        if plantingTrees && overlays.allSatisfy(\.isSuspended) { setPlanting(false) }
    }

    private func setPlanting(_ enabled: Bool) {
        pendingClick = nil
        backgroundPointerScene = nil
        plantingTrees = enabled
        for overlay in overlays {
            overlay.setPlanting(enabled) { [weak self] in self?.setPlanting(false) }
        }
    }

    private func observePagePointer(_ event: NSEvent) {
        guard !plantingTrees else { return }
        let point = NSEvent.mouseLocation
        switch event.type {
        case .leftMouseDown:
            backgroundPointerScene?.endBackgroundPress(at: point, timestamp: event.timestamp)
            backgroundPointerScene = nil
            pendingClick = nil
            guard let scene = overlays.first(where: { !$0.isSuspended && $0.window.frame.contains(point) })?.scene else { return }
            backgroundPointerScene = scene
            pendingClick = point
            let modifiers: NSEvent.ModifierFlags = [.shift, .command, .option, .control]
            if event.clickCount <= 1, event.modifierFlags.intersection(modifiers).isEmpty {
                scene.beginBackgroundPress(at: point, timestamp: event.timestamp)
            }
        case .leftMouseDragged:
            if let start = pendingClick, hypot(point.x - start.x, point.y - start.y) >= 4 {
                pendingClick = nil
            }
            backgroundPointerScene?.dragBackgroundPress(to: point, timestamp: event.timestamp)
        case .leftMouseUp:
            backgroundPointerScene?.endBackgroundPress(at: point, timestamp: event.timestamp)
            if let start = pendingClick, hypot(point.x - start.x, point.y - start.y) < 4 {
                backgroundPointerScene?.handleGlobalClick(start)
            }
            pendingClick = nil
            backgroundPointerScene = nil
        default:
            break
        }
    }

    @objc private func screensChanged() { buildOverlays() }

    private func overlayUnderMouse() -> Overlay? {
        let m = NSEvent.mouseLocation
        return overlays.first { $0.window.frame.contains(m) } ?? overlays.first
    }

    // MARK: - Gnomes

    private func scheduleNextVisit(first: Bool = false) {
        if first && settings.christmasTree {
            nextVisit = Date().addingTimeInterval(.random(in: 9...15))
            return
        }
        let range = Settings.gnomeIntervals[settings.gnomeFrequency]
        let k = first ? Double.random(in: 0.3...0.6) : 1
        nextVisit = Date().addingTimeInterval(Double.random(in: range) * k)
    }

    private func visitTick() {
        guard settings.gnomes, Date() >= nextVisit else { return }
        scheduleNextVisit()
        summonGnomes()
    }

    @discardableResult
    private func summonGnomes(preferHoliday: Bool = false) -> Bool {
        guard !overlays.contains(where: { $0.scene.hasCrew }) else { return false }
        let visible = overlays.filter { !$0.isSuspended }
        let withSnowmen = visible.filter { $0.scene.hasSnowmen }
        let pool = (withSnowmen.isEmpty || Bool.random() ? visible : withSnowmen).shuffled()
        return pool.contains { $0.scene.summonGnomes(preferHoliday: preferHoliday) }
    }

    // MARK: - Menu

    private func radio(_ title: String, _ names: [String], _ current: Int, _ set: @escaping (Int) -> Void) -> NSMenuItem {
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for (i, name) in names.enumerated() {
            sub.addItem(ActionItem(name, state: current == i) { [weak self] in set(i); self?.apply() })
        }
        parent.submenu = sub
        return parent
    }

    private func check(_ title: String, _ on: Bool, _ set: @escaping (Bool) -> Void) -> NSMenuItem {
        ActionItem(title, state: on) { [weak self] in set(!on); self?.apply() }
    }

    private func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let sub = NSMenu()
        items.forEach { sub.addItem($0) }
        parent.submenu = sub
        return parent
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let st = settings
        menu.removeAllItems()
        menu.addItem(ActionItem(effectsPaused ? "Resume Effects" : "Pause Effects") { [weak self] in
            guard let self else { return }
            self.effectsPaused.toggle()
            self.updateOverlayVisibility()
        })
        menu.addItem(.separator())
        menu.addItem(check(st.snowing ? "Stop Snowfall" : "Let It Snow", st.snowing) { st.snowing = $0 })
        menu.items.last?.state = .off

        menu.addItem(submenu("Snow", [
            radio("Intensity", Settings.intensityNames, st.intensity) { st.intensity = $0 },
            radio("Flake Size", Settings.flakeSizeNames, st.flakeSize) { st.flakeSize = $0 },
            radio("Fall Speed", Settings.fallSpeedNames, st.fallSpeed) { st.fallSpeed = $0 },
            radio("Wind", Settings.windNames, st.wind) { st.wind = $0 },
            radio("Wind Strength", Settings.windStrengthNames, st.windStrength) { st.windStrength = $0 },
            radio("Window Drifts", Settings.driftHeightNames, st.driftHeight) { st.driftHeight = $0 },
            .separator(),
            check("Snow on Windows", st.drifts) { st.drifts = $0 },
            check("Cursor Scatters Snow", st.cursorWind) { st.cursorWind = $0 },
            radio("Bottom Drifts (above Dock)", Settings.groundHeightNames, st.groundHeight) { st.groundHeight = $0 },
            check("Cursor Leaves Trails in Drifts", st.cursorDrifts) { st.cursorDrifts = $0 },
            check("Snowballs on Click", st.clickSnowballs) { st.clickSnowballs = $0 },
            .separator(),
            ActionItem("Clear Snow") { [weak self] in self?.overlays.forEach { $0.scene.clearSnow() } },
        ]))

        menu.addItem(submenu("Garland", [
            check("Enabled", st.garland) { st.garland = $0 },
            .separator(),
            radio("Colors", Settings.garlandSchemeNames, st.garlandScheme) { st.garlandScheme = $0 },
            radio("Animation", Settings.garlandModeNames, st.garlandMode) { st.garlandMode = $0 },
            radio("Speed", Settings.garlandSpeedNames, st.garlandSpeed) { st.garlandSpeed = $0 },
            radio("Brightness", Settings.garlandBrightnessNames, st.garlandBrightness) { st.garlandBrightness = $0 },
        ]))

        menu.addItem(submenu("Snow Gnomes", [
            ActionItem("Visit Desktop", state: st.gnomes) { [weak self] in
                st.gnomes.toggle()
                if st.gnomes { self?.scheduleNextVisit(first: true) } else { self?.overlays.forEach { $0.scene.dismissGnomes() } }
            },
            radio("Frequency", Settings.gnomeFrequencyNames, st.gnomeFrequency) { [weak self] in
                st.gnomeFrequency = $0
                self?.scheduleNextVisit(first: true)
            },
            .separator(),
            ActionItem("Summon Now") { [weak self] in
                if self?.summonGnomes(preferHoliday: true) == false { NSSound.beep() }
            },
        ]))

        menu.addItem(.separator())
        let plant = ActionItem(plantingTrees ? "Finish Planting" : "Plant or Move Trees…") { [weak self] in
            guard let self, self.overlays.contains(where: { !$0.isSuspended }) else { return }
            self.setPlanting(!self.plantingTrees)
        }
        plant.isEnabled = overlays.contains(where: { !$0.isSuspended })
        let trees = submenu("Christmas Trees", [
            check("Show Main Tree", st.christmasTree) { [weak self] enabled in
                st.christmasTree = enabled
                self?.scheduleNextVisit(first: enabled)
            },
            plant,
        ])
        trees.submenu?.autoenablesItems = false
        menu.addItem(trees)
        menu.addItem(submenu("Snowmen", [
            ActionItem("Run Snowplow") { [weak self] in self?.overlayUnderMouse()?.scene.startSnowplow() },
            ActionItem("Remove Last Snowman") { [weak self] in self?.overlayUnderMouse()?.scene.removeLastSnowman() },
            ActionItem("Remove All Snowmen") { [weak self] in self?.overlays.forEach { $0.scene.removeAllSnowmen() } },
        ]))
        menu.addItem(ActionItem("Shake Snow off Windows") { [weak self] in self?.overlays.forEach { $0.scene.shakeAll() } })
        menu.addItem(ActionItem("Melt Everything") { [weak self] in self?.overlays.forEach { $0.scene.meltAll() } })

        menu.addItem(.separator())
        if #available(macOS 13.0, *) {
            menu.addItem(ActionItem("Launch at Login", state: SMAppService.mainApp.status == .enabled) {
                do {
                    if SMAppService.mainApp.status == .enabled {
                        try SMAppService.mainApp.unregister()
                    } else {
                        try SMAppService.mainApp.register()
                    }
                } catch {
                    NSSound.beep()
                }
            })
        }
        #if STORE_BUILD
        menu.addItem(ActionItem("Deactivate This Mac…") { [weak self] in self?.license.releaseMac() })
        #endif
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    private func apply() { overlays.forEach { $0.scene.applySettings() } }
}
