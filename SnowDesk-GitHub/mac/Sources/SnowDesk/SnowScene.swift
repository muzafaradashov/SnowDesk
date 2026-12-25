import AppKit
import SpriteKit
import QuartzCore

/// A window edge, a patch of snow on a page, or the bottom of the screen.
final class Surface {
    let key: SurfaceKey
    var frame: CGRect          // в координатах сцены (экрана)
    let drift: Drift
    let shape = SKShapeNode()
    var order = Int.max        // 0 — самое переднее окно
    var velocity = CGVector.zero
    var spillLeft: CGFloat = 0
    var spillRight: CGFloat = 0
    /// Сколько времени снег ссыпается с окна, ушедшего в полосу Stage Manager.
    var collapseT: CGFloat = 0

    init(key: SurfaceKey, frame: CGRect, drift: Drift) {
        self.key = key
        self.frame = frame
        self.drift = drift
        shape.fillColor = NSColor(calibratedRed: 0.97, green: 0.985, blue: 1.0, alpha: 1)
        shape.strokeColor = NSColor(calibratedRed: 0.7, green: 0.8, blue: 0.95, alpha: 0.9)
        shape.lineWidth = 1
        shape.isAntialiased = true
    }

    var top: CGFloat { frame.maxY }
    var isGround: Bool { key == .ground }

    func column(atX x: CGFloat) -> Int? { drift.index(forLocalX: x - frame.minX) }

    func rebuildPath() {
        shape.path = drift.makePath()
        drift.dirty = false
    }
}

struct Flake {
    let node: SKSpriteNode
    var p: CGPoint
    var vx: CGFloat
    var speed: CGFloat
    var size: CGFloat
    var phase: CGFloat
    var freq: CGFloat
    var sway: CGFloat
    var active: Bool
}

struct Clump {
    let node: SKSpriteNode
    var p: CGPoint
    var v: CGVector
    var amount: CGFloat
    var origin: SurfaceKey?
}

struct Projectile {
    let node: SKSpriteNode
    let from: CGPoint
    let ctrl: CGPoint
    let to: CGPoint
    var t: CGFloat
    /// Снежок от обычного клика: только облачко, без следа на экране.
    var gentle = false
}

final class SnowScene: SKScene {
    let displayID: UInt32
    private let screenFrame: CGRect
    private let topInset: CGFloat
    private(set) var bottomInset: CGFloat
    /// Положение Dock: высота нижней полосы и ширина боковых (из NSScreen.frame и visibleFrame).
    private var dockBottom: CGFloat = 0
    private var dockLeft: CGFloat = 0
    private var dockRight: CGFloat = 0
    private var dockAutohide = false
    /// Dock с автоскрытием сейчас выехал (курсор у края экрана): снег внизу на это время прячем.
    private var dockPeek = false
    private var dockCheckTime: CFTimeInterval = -100
    private var groundMaxH: CGFloat = 36
    private var collapsing: [Surface] = []
    private var settings: Settings { Settings.shared }

    var onMouseCaptureChanged: ((Bool) -> Void)?
    private var capturesMouse = false
    private var isTrackingMouse: Bool {
        !rollingInBackground && (held != nil || snowPress != nil)
    }

    var surfaces: [SurfaceKey: Surface] = [:]
    /// Поверхности от переднего окна к заднему; земля последняя.
    var active: [Surface] = []
    private var ghosts: [Int: (drift: Drift, time: CFTimeInterval)] = [:]
    private var occluders: [(id: Int, order: Int, rect: CGRect)] = []
    private var pageAnchors: [Int: CGPoint] = [:]
    private var flakes: [Flake] = []
    private var clumps: [Clump] = []
    private var projectiles: [Projectile] = []
    var bodies: [SnowBody] = []
    var crew: GnomeCrew?
    var lastVisitWasHoliday = false
    private var christmasTree: ChristmasTree?
    let garden: TreeGarden
    var treePosition: CGPoint? { christmasTree?.node.position }
    private var groundPlow: GroundSnowplow?
    private var plowStartTime: CGFloat?

    // Настройки, прочитанные один раз (UserDefaults не читаем каждый кадр).
    private var snowingOn = true
    private var windMode = 3
    private var windMul: CGFloat = 1
    private var speedMul: CGFloat = 1
    private var sizeMul: CGFloat = 0
    var driftsOn = true
    private var cursorWindOn = true
    private var cursorDriftsOn = true
    private var clickSnowballsOn = true
    private var windowMaxH: CGFloat = 30
    private var knocked: CGFloat = 0

    private var held: SnowBody?
    private var snowPress: CGPoint?
    private var backgroundPress: (point: CGPoint, timestamp: TimeInterval, onSnow: Bool)?
    private var rollingInBackground = false
    private var holdOffset = CGPoint.zero
    private var heldVel = CGVector.zero
    private var lastDragPoint = CGPoint.zero
    private var lastDragTime: CFTimeInterval = 0
    private var mouse = CGPoint(x: -9999, y: -9999)
    private var mouseVel = CGVector.zero
    private var lastTime: TimeInterval = 0
    private var time: CGFloat = 0
    private var trackerVersion = -1
    private var lastWindowsTime: CFTimeInterval = 0
    private var frameNo = 0
    private var melting: CGFloat = 0
    var topologyDirty = false
    private var saveDirty = false

    private let driftLayer = SKNode()
    private let flakeLayer = SKNode()
    let bodyLayer = SKNode()
    let fxLayer = SKNode()
    private let shatterLayer = SKNode()
    private var garland: Garland?
    private var garlandScheme = -1

    private static let phrases = [
        "Hello! ☃️", "Brrr, it's chilly…", "Happy Winter!", "Where's my carrot?",
        "Don't touch my scarf!", "I love blizzards", "Roll me a friend!", "You melt my heart 💙",
        "Keep working, I'll watch", "Snowball? Seriously?", "Could go for hot cocoa",
    ]

    init(screen: NSScreen) {
        displayID = SnowmanStore.displayID(for: screen)
        screenFrame = screen.frame
        let usable = screen.visibleFrame.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
        garden = TreeGarden(displayID: displayID, area: usable)
        topInset = screen.frame.maxY - screen.visibleFrame.maxY
        bottomInset = screen.visibleFrame.minY - screen.frame.minY
        super.init(size: screen.frame.size)
        backgroundColor = .clear
        scaleMode = .resizeFill
        anchorPoint = .zero

        driftLayer.zPosition = 10
        flakeLayer.zPosition = 20
        bodyLayer.zPosition = 30
        fxLayer.zPosition = 40
        for l in [driftLayer, flakeLayer, bodyLayer, fxLayer] { addChild(l) }
        bodyLayer.addChild(garden.node)
        fxLayer.addChild(shatterLayer)

        let ground = Surface(key: .ground,
                             frame: CGRect(x: 0, y: -2000, width: size.width, height: 2000),
                             drift: Drift(width: size.width, maxHeight: 70, taper: false))
        ground.drift.spans = [Drift.Span(x0: 0, x1: size.width, limit: .greatestFiniteMagnitude)]
        ground.order = Int.max
        ground.shape.zPosition = 0
        surfaces[.ground] = ground
        active = [ground]
        driftLayer.addChild(ground.shape)

        applySettings()
        let now = CACurrentMediaTime()
        WindowTracker.shared.refreshIfNeeded(now: now)
        trackerVersion = WindowTracker.shared.version
        syncWindows(now: now)
        restoreSavedSnowmen()
    }

    required init?(coder aDecoder: NSCoder) { fatalError("not supported") }

    // MARK: - Настройки

    func applySettings() {
        let st = settings
        snowingOn = st.snowing
        windMode = st.wind
        windMul = Settings.windStrengths[st.windStrength]
        speedMul = Settings.fallSpeeds[st.fallSpeed]
        driftsOn = st.drifts
        cursorWindOn = st.cursorWind
        cursorDriftsOn = st.cursorDrifts
        clickSnowballsOn = st.clickSnowballs
        windowMaxH = Settings.driftHeights[st.driftHeight]
        groundMaxH = Settings.groundHeights[st.groundHeight]
        for s in surfaces.values {
            s.drift.maxHeight = s.isGround ? groundMaxH : windowMaxH
            s.drift.dirty = true
        }

        let newSize = Settings.flakeSizes[st.flakeSize]
        if newSize != sizeMul {
            sizeMul = newSize
            for f in flakes { f.node.removeFromParent() }
            flakes.removeAll()
        }
        let density = Settings.densities[st.intensity]
        let target = Int(density * size.width * size.height / (1440 * 900))
        while flakes.count < target { flakes.append(makeFlake(randomY: true)) }
        while flakes.count > target { flakes.removeLast().node.removeFromParent() }
        if !snowingOn {
            for i in flakes.indices where flakes[i].p.y > size.height {
                flakes[i].active = false
                flakes[i].node.isHidden = true
            }
        }
        for s in active where !s.isGround && !s.key.isPage { s.shape.isHidden = !driftsOn }
        if st.christmasTree, christmasTree == nil {
            let tree = ChristmasTree()
            bodyLayer.addChild(tree.node)
            christmasTree = tree
        } else if !st.christmasTree {
            christmasTree?.node.removeFromParent()
            christmasTree = nil
        }
        updateChristmasTree()

        if !st.garland {
            garland?.node.removeFromParent()
            garland = nil
        } else {
            if garland == nil || garlandScheme != st.garlandScheme {
                garland?.node.removeFromParent()
                let g = Garland(width: size.width, y0: size.height - topInset - 1, scheme: st.garlandScheme)
                fxLayer.addChild(g.node)
                garland = g
                garlandScheme = st.garlandScheme
            }
            garland?.configure(mode: st.garlandMode,
                               speed: Settings.garlandSpeeds[st.garlandSpeed],
                               brightness: Settings.garlandBrightness[st.garlandBrightness])
        }
    }

    private func makeFlake(randomY: Bool) -> Flake {
        let size = CGFloat.random(in: 1.6...6.5) * sizeMul
        let big = size > 4.6 && Bool.random()
        let node = SKSpriteNode(texture: big ? Tex.crystal : Tex.soft)
        let s = size * (big ? 2.6 : 2.2)
        node.size = CGSize(width: s, height: s)
        node.alpha = CGFloat.random(in: 0.65...1)
        if big {
            node.run(.repeatForever(.rotate(byAngle: Bool.random() ? .pi : -.pi,
                                            duration: Double.random(in: 3...7))))
        }
        let p = CGPoint(x: CGFloat.random(in: -100...(self.size.width + 100)),
                        y: randomY ? CGFloat.random(in: 0...self.size.height) : self.size.height + 20)
        node.position = p
        flakeLayer.addChild(node)
        return Flake(node: node, p: p, vx: 0, speed: 28 + min(size, 9) * 13 + CGFloat.random(in: -6...6),
                     size: size, phase: CGFloat.random(in: 0...(2 * .pi)),
                     freq: CGFloat.random(in: 0.4...1.4), sway: CGFloat.random(in: 8...26),
                     active: true)
    }

    private func respawn(_ f: inout Flake, spread: Bool = false) {
        let w = currentWind()
        f.p = CGPoint(x: CGFloat.random(in: -100...(size.width + 100)) - w * 3,
                      y: size.height + (spread ? CGFloat.random(in: 0...size.height) : CGFloat.random(in: 5...60)))
        f.vx = w
    }

    private func currentWind() -> CGFloat {
        switch windMode {
        case 1: return -30 * windMul
        case 2: return 30 * windMul
        case 3: return (38 * sin(time * 0.23) + 18 * sin(time * 0.9 + 1.3)) * windMul
        default: return 0
        }
    }

    // MARK: - Главный цикл

    override func update(_ currentTime: TimeInterval) {
        let dt = CGFloat(lastTime == 0 ? 1.0 / 60.0 : min(1.0 / 20.0, currentTime - lastTime))
        lastTime = currentTime
        time += dt
        frameNo += 1

        let now = CACurrentMediaTime()
        WindowTracker.shared.refreshIfNeeded(now: now)
        if WindowTracker.shared.version != trackerVersion {
            trackerVersion = WindowTracker.shared.version
            syncWindows(now: now)
        }

        let pointer = updateMouse(dt)
        if !garden.isEditing { updateCursorDrifts() }
        updateFlakes(dt)
        updateClumps(dt)
        updateDock(now: now)
        updateChristmasTree()
        updateSnowplow(dt)
        updateBodies(dt)
        updateCollapsing(dt)
        updateGnomes(dt)
        updateProjectiles(dt)
        updateMelt(dt)
        garland?.update(dt: dt)
        if topologyDirty { refreshRoles() }
        if saveDirty { flushSavedState(immediate: false) }
        if frameNo % 3 == 0 {
            for s in active { s.drift.settle(rate: 0.06) }
        }
        if frameNo % 2 == 0 {
            for s in active where s.drift.dirty { s.rebuildPath() }
        }
        let buttons = NSEvent.pressedMouseButtons
        let leftPressed = (buttons & 1) != 0
        if garden.isEditing {
            if !leftPressed { garden.endDrag() }
            garden.updatePreview(at: pointer)
            return
        }
        let timestamp = ProcessInfo.processInfo.systemUptime
        // Only a mouse-down event starts a gesture. Frame polling can continue
        // or release that gesture, but must never synthesize a second press.
        if leftPressed {
            if backgroundPress != nil || rollingInBackground {
                advanceBackgroundRoll(to: pointer, timestamp: timestamp)
            } else if isTrackingMouse {
                handleMouseDragged(to: pointer, timestamp: timestamp)
            }
        } else if isTrackingMouse || rollingInBackground || backgroundPress != nil {
            // A display or Space change can interrupt delivery of the mouse-up.
            handleMouseUp(at: pointer, timestamp: timestamp)
        }
        refreshMouseCapture(at: pointer, buttonsPressed: buttons != 0)
    }

    private func updateMouse(_ dt: CGFloat) -> CGPoint {
        let g = NSEvent.mouseLocation
        let local = CGPoint(x: g.x - screenFrame.minX, y: g.y - screenFrame.minY)
        let inside = local.x >= 0 && local.y >= 0 && local.x <= size.width && local.y <= size.height
        if inside && mouse.x > -9000 {
            let v = CGVector(dx: (local.x - mouse.x) / dt, dy: (local.y - mouse.y) / dt)
            mouseVel = CGVector(dx: mouseVel.dx * 0.6 + v.dx * 0.4, dy: mouseVel.dy * 0.6 + v.dy * 0.4)
        } else {
            mouseVel = .zero
        }
        mouse = inside ? local : CGPoint(x: -9999, y: -9999)
        return local
    }

    private func refreshMouseCapture(at point: CGPoint, buttonsPressed: Bool) {
        let tracking = isTrackingMouse
        let hoverAllowed = !buttonsPressed || capturesMouse
        let capture = !rollingInBackground && (tracking || (hoverAllowed && snowInteractionHit(point)))
        if capture != capturesMouse {
            capturesMouse = capture
            onMouseCaptureChanged?(capture)
        }
    }

    private func snowInteractionHit(_ point: CGPoint) -> Bool {
        guard point.x >= 0, point.x < size.width, point.y >= 0, point.y < size.height - topInset else { return false }
        return bodyHit(point, precise: true) != nil || snowDriftHit(point) != nil
    }

    private func snowDriftHit(_ point: CGPoint) -> (Surface, Int)? {
        for surface in active {
            let y = point.y - surface.top
            // A narrow band above an exposed edge also works with fresh or thin snow.
            guard y >= 0, y <= surface.drift.maxHeight + 7, !surface.shape.isHidden, surface.shape.alpha > 0.5 else { continue }
            if surface.isGround && dockPeek { continue }
            let x = point.x - surface.frame.minX
            guard let index = surface.column(atX: point.x), surface.drift.visible[index],
                  let span = surface.drift.span(containing: x),
                  y <= min(span.limit, surface.drift.height(atLocalX: x) + 7) else { continue }
            return (surface, index)
        }
        return nil
    }

    // MARK: - Окна

    private func syncWindows(now: CFTimeInterval) {
        let wins = WindowTracker.shared.windows
        let dtWin = CGFloat(max(1.0 / 60.0, now - lastWindowsTime))
        lastWindowsTime = now
        var seen = Set<Int>()
        var seenPages = Set<Int>()
        occluders.removeAll(keepingCapacity: true)

        for (order, w) in wins.enumerated() {
            let r = w.frame.offsetBy(dx: -screenFrame.minX, dy: -screenFrame.minY)
            if w.inStrip {
                if let s = surfaces.removeValue(forKey: .window(w.id)) { startCollapse(s) }
                ghosts[w.id] = nil
                continue
            }
            occluders.append((w.id, order, r))
            if let page = surfaces[.page(w.id)], let anchor = pageAnchors[w.id], r.intersects(CGRect(origin: .zero, size: size)) {
                let frame = pageSnowFrame(in: r, anchor: anchor)
                if frame.maxY >= 0 && frame.maxY < size.height {
                    if abs(page.frame.width - frame.width) > 0.5 { page.drift.resize(width: frame.width) }
                    page.frame = frame
                    page.order = order
                    seenPages.insert(w.id)
                }
            }
            guard driftsOn else { continue }
            guard r.maxX > 0, r.minX < size.width, r.maxY > 0, r.maxY <= size.height + 2 else { continue }
            seen.insert(w.id)
            let key = SurfaceKey.window(w.id)
            if let s = surfaces[key] {
                let dx = r.minX - s.frame.minX
                let dy = r.maxY - s.frame.maxY
                s.velocity = CGVector(dx: dx / dtWin, dy: dy / dtWin)
                let speed = hypot(s.velocity.dx, s.velocity.dy)
                if speed > 1100 {
                    shed(s, fraction: min(0.7, (speed - 1100) / 2500 + 0.15))
                    dropBodies(on: key, velocity: CGVector(dx: s.velocity.dx * 0.3, dy: max(0, s.velocity.dy * 0.3)))
                }
                if abs(r.width - s.frame.width) > 0.5 {
                    let fromLeft = abs(r.maxX - s.frame.maxX) < 0.5 && abs(r.minX - s.frame.minX) > 0.5
                    s.drift.resize(width: r.width, fromLeft: fromLeft)
                }
                s.frame = r
                s.order = order
            } else {
                let drift: Drift
                if let g = ghosts.removeValue(forKey: w.id) {
                    drift = g.drift
                    drift.resize(width: r.width)
                } else {
                    drift = Drift(width: r.width, maxHeight: windowMaxH, taper: true)
                }
                drift.maxHeight = windowMaxH
                let s = Surface(key: key, frame: r, drift: drift)
                s.order = order
                surfaces[key] = s
                driftLayer.addChild(s.shape)
            }
        }

        for (key, s) in Array(surfaces) {
            switch key {
            case .window(let id) where !seen.contains(id):
                ghosts[id] = (s.drift, now)
            case .page(let id) where !seenPages.contains(id):
                pageAnchors[id] = nil
            default:
                continue
            }
            s.shape.removeFromParent()
            surfaces[key] = nil
            dropBodies(on: key, velocity: .zero)
        }
        for (id, g) in Array(ghosts) where now - g.time > 300 { ghosts[id] = nil }

        active = surfaces.values.sorted { $0.order < $1.order }
        for s in active {
            computeVisibility(s)
            s.shape.position = CGPoint(x: s.frame.minX, y: s.top)
            if !s.isGround { s.shape.zPosition = 1 + CGFloat(1000 - min(s.order, 999)) * 0.001 }
        }
    }

    private func pageWindow(at point: CGPoint) -> (id: Int, order: Int, rect: CGRect)? {
        guard let window = occluders.first(where: { $0.rect.contains(point) }),
              point.x >= window.rect.minX + 12, point.x <= window.rect.maxX - 12,
              point.y >= max(bottomInset, window.rect.minY + 12),
              point.y < min(size.height - topInset, window.rect.maxY - 42) else { return nil }
        return window
    }

    private func pageSnowFrame(in window: CGRect, anchor: CGPoint) -> CGRect {
        let width = min(340, window.width - 24)
        let x = max(12, min(window.width - width - 12, anchor.x - width / 2))
        let y = max(10, min(window.height - 42, anchor.y))
        return CGRect(x: window.minX + x, y: window.minY + y - 1, width: width, height: 1)
    }

    private func pageSnow(at point: CGPoint) -> Surface? {
        guard let window = pageWindow(at: point) else { return nil }
        let key = SurfaceKey.page(window.id)
        if let existing = surfaces[key] { return existing }
        let anchor = CGPoint(x: point.x - window.rect.minX, y: point.y - window.rect.minY - 5)
        let frame = pageSnowFrame(in: window.rect, anchor: anchor)
        let drift = Drift(width: frame.width, maxHeight: windowMaxH, taper: true)
        let surface = Surface(key: key, frame: frame, drift: drift)
        surface.order = window.order
        surface.shape.position = CGPoint(x: frame.minX, y: surface.top)
        surface.shape.zPosition = 2.1
        pageAnchors[window.id] = anchor
        surfaces[key] = surface
        active.append(surface)
        active.sort { $0.order < $1.order }
        computeVisibility(surface)
        if let column = surface.column(atX: point.x) {
            drift.addSpread(center: column, amount: 46)
        }
        surface.rebuildPath()
        driftLayer.addChild(surface.shape)
        return surface
    }

    private func computeVisibility(_ s: Surface) {
        let d = s.drift
        let top = s.top
        let minX = s.frame.minX
        var spans: [Drift.Span]
        if s.isGround {
            let x0 = dockAutohide ? 0 : dockLeft
            let x1 = s.frame.width - (dockAutohide ? 0 : dockRight)
            spans = x1 > x0 ? [Drift.Span(x0: x0, x1: x1, limit: .greatestFiniteMagnitude)] : []
        } else {
            let x0 = max(0, -minX), x1 = min(s.frame.width, size.width - minX)
            let limit = size.height - top
            spans = x1 > x0 && limit > 0.5 ? [Drift.Span(x0: x0, x1: x1, limit: limit)] : []
        }
        let reach = d.maxHeight + 4
        for f in occluders where f.order < s.order && !spans.isEmpty {
            let r = f.rect
            guard r.maxX > minX, r.minX < s.frame.maxX else { continue }
            guard r.maxY > top - 1 else { continue }
            let limit: CGFloat = r.minY <= top + 0.5 ? 0 : r.minY - top
            guard limit < reach else { continue }
            spans = Drift.clip(spans, a: r.minX - minX, b: r.maxX - minX, limit: limit)
        }
        d.setSpans(spans)
    }

    func surfaceHit(x: CGFloat, from y0: CGFloat, to y1: CGFloat,
                    excluding ex: SurfaceKey? = nil,
                    includeOccludedGround: Bool = false) -> (Surface, Int)? {
        var best: (Surface, Int)?
        var bestY = -CGFloat.greatestFiniteMagnitude
        for s in active {
            if let ex = ex, s.key == ex { continue }
            if !driftsOn && !s.isGround && !s.key.isPage { continue }
            guard let i = s.column(atX: x), (s.drift.visible[i] || (includeOccludedGround && s.isGround)) else { continue }
            let sy = s.top + (s.drift.visible[i] ? s.drift.heights[i] : 0)
            if y0 >= sy - 0.5 && y1 < sy && sy > bestY {
                best = (s, i)
                bestY = sy
            }
        }
        return best
    }

    private func surfaceBelow(x: CGFloat, y: CGFloat) -> (Surface, Int, CGFloat)? {
        var best: (Surface, Int, CGFloat)?
        for s in active {
            if !driftsOn && !s.isGround && !s.key.isPage { continue }
            guard let i = s.column(atX: x), (s.isGround || s.drift.visible[i]) else { continue }
            let sy = s.top + (s.drift.visible[i] ? s.drift.heights[i] : 0)
            if sy <= y + 14 && (best == nil || sy > best!.2) { best = (s, i, sy) }
        }
        return best
    }

    private func shed(_ s: Surface, fraction: CGFloat) {
        let d = s.drift
        var acc: CGFloat = 0
        for i in 0..<d.count {
            let take = d.heights[i] * fraction
            d.heights[i] -= take
            if d.visible[i] { acc += take }
            if acc > 14 || (i == d.count - 1 && acc > 1) {
                spawnClump(at: CGPoint(x: s.frame.minX + CGFloat(i) * Drift.cell, y: s.top + d.heights[i] + 3),
                           amount: acc,
                           v: CGVector(dx: s.velocity.dx * 0.25 + CGFloat.random(in: -40...40),
                                       dy: max(0, s.velocity.dy * 0.2) + CGFloat.random(in: 0...60)),
                           origin: s.key)
                acc = 0
            }
        }
        d.dirty = true
    }

    private func driftUnder(_ p: CGPoint, above: CGFloat, below: CGFloat) -> (Surface, Int)? {
        for s in active {
            if !driftsOn && !s.isGround && !s.key.isPage { continue }
            guard let i = s.column(atX: p.x), s.drift.visible[i] else { continue }
            let ly = p.y - s.top
            if ly > -below && ly < s.drift.heights[i] + above { return (s, i) }
        }
        return nil
    }

    @discardableResult
    func spawnClump(at p: CGPoint, amount: CGFloat, v: CGVector, origin: SurfaceKey?, small: Bool = false) -> SKSpriteNode? {
        guard clumps.count < 420 else { return nil }
        let node = SKSpriteNode(texture: Tex.soft)
        let s = small ? 3 + sqrt(amount) * 1.8 : 7 + sqrt(amount) * 3
        node.size = CGSize(width: s, height: s)
        node.position = p
        flakeLayer.addChild(node)
        clumps.append(Clump(node: node, p: p, v: v, amount: amount, origin: origin))
        return node
    }

    // MARK: - Снежинки

    private func updateFlakes(_ dt: CGFloat) {
        let wind = currentWind()
        let snowing = snowingOn
        let cursor = cursorWindOn && mouse.x > -9000
        let mouseR: CGFloat = 110
        let rate: CGFloat = 0.32
        let checkBodies = !bodies.isEmpty

        for i in flakes.indices {
            var f = flakes[i]
            if !f.active {
                guard snowing else { continue }
                f.active = true
                f.node.isHidden = false
                respawn(&f, spread: true)
            }
            let prevY = f.p.y
            let target = wind + sin(time * f.freq + f.phase) * f.sway
            f.vx += (target - f.vx) * min(1, dt * 1.5)
            if cursor {
                let dx = f.p.x - mouse.x, dy = f.p.y - mouse.y
                let d2 = dx * dx + dy * dy
                if d2 < mouseR * mouseR {
                    let d = sqrt(d2) + 0.01
                    let k = 1 - d / mouseR
                    f.vx += (dx / d * 900 * k + mouseVel.dx * 0.9 * k) * dt
                    f.p.y += (dy / d * 160 * k + mouseVel.dy * 0.25 * k) * dt
                }
            }
            f.vx = max(-600, min(600, f.vx))
            f.p.x += f.vx * dt
            f.p.y -= f.speed * speedMul * dt

            var recycle = false

            // Естественное взаимодействие снежинок со снеговиками и комами
            if checkBodies {
                for b in bodies where !b.node.isHidden {
                    let dx = f.p.x - b.p.x
                    let dy = f.p.y - b.p.y
                    if abs(dx) < b.r && dy > 0 && dy < b.r * 1.05 && (dx * dx + dy * dy) < b.r * b.r {
                        if Int.random(in: 0..<3) == 0 {
                            // Часть снежинок оседает лёгкой присыпкой
                            if b.snowDusting < 1 {
                                b.snowDusting = min(1.0, b.snowDusting + 0.008)
                            }
                            recycle = true
                        } else {
                            // Остальные мягко огибают округлый силуэт
                            let side: CGFloat = dx >= 0 ? 1 : -1
                            f.vx += side * 55
                            f.p.x += side * 2.5
                        }
                        break
                    }
                }
            }

            if !recycle, let (s, idx) = surfaceHit(x: f.p.x, from: prevY, to: f.p.y) {
                if melting <= 0 { deposit(s, idx, amount: f.size * rate / max(0.6, sqrt(sizeMul))) }
                recycle = true
            } else if f.p.y < -12 || f.p.x < -150 || f.p.x > size.width + 150 {
                recycle = true
            }
            if recycle {
                if snowing { respawn(&f) } else { f.active = false; f.node.isHidden = true }
            }
            f.node.position = f.p
            flakes[i] = f
        }
    }

    private func deposit(_ s: Surface, _ idx: Int, amount: CGFloat) {
        let d = s.drift
        var spill: CGFloat = 0
        var at = idx
        for (k, w) in [(-1, CGFloat(0.25)), (0, 0.5), (1, 0.25)] {
            var j = idx + k
            if j < 0 || j >= d.count || !d.visible[j] { j = idx }
            let res = d.add(at: j, amount: amount * w)
            if res.spill > 0 { spill += res.spill; at = res.at }
        }
        guard spill > 0, !s.isGround else { return }
        let res = (spill: spill, at: at)
        if res.at < s.drift.count / 2 {
            s.spillLeft += res.spill
            if s.spillLeft > 5 {
                spawnClump(at: CGPoint(x: s.frame.minX - 4, y: s.top + 3), amount: s.spillLeft,
                           v: CGVector(dx: -25, dy: 0), origin: s.key)
                s.spillLeft = 0
            }
        } else {
            s.spillRight += res.spill
            if s.spillRight > 5 {
                spawnClump(at: CGPoint(x: s.frame.maxX + 4, y: s.top + 3), amount: s.spillRight,
                           v: CGVector(dx: 25, dy: 0), origin: s.key)
                s.spillRight = 0
            }
        }
    }

    private func updateClumps(_ dt: CGFloat) {
        var i = 0
        while i < clumps.count {
            var c = clumps[i]
            let prevY = c.p.y
            c.v.dy -= 900 * dt
            c.v.dx *= (1 - 0.5 * dt)
            c.p.x += c.v.dx * dt
            c.p.y += c.v.dy * dt
            if let (s, idx) = surfaceHit(x: c.p.x, from: prevY, to: c.p.y, excluding: c.origin) {
                s.drift.addSpread(center: idx, amount: c.amount)
                puff(at: CGPoint(x: c.p.x, y: s.top + s.drift.heights[idx]), count: 3)
                c.node.removeFromParent()
                clumps.remove(at: i)
                continue
            }
            if c.p.y < -40 || c.p.x < -150 || c.p.x > size.width + 150 {
                c.node.removeFromParent()
                clumps.remove(at: i)
                continue
            }
            c.node.position = c.p
            clumps[i] = c
            i += 1
        }
    }

    private func updateMelt(_ dt: CGFloat) {
        var k: CGFloat = 0, lin: CGFloat = 0
        if melting > 0 {
            melting -= dt
            k = 0.9; lin = 6
        } else if !snowingOn {
            lin = 0.4
            for b in bodies where b.snowDusting > 0 {
                b.snowDusting = max(0, b.snowDusting - 0.03 * dt)
            }
        }
        guard lin > 0 else { return }
        for s in active {
            let d = s.drift
            var any = false
            for i in 0..<d.count where d.heights[i] > 0 {
                d.heights[i] = max(0, d.heights[i] * (1 - k * dt) - lin * dt)
                any = true
            }
            if any { d.dirty = true }
        }
    }

    // MARK: - Снежные комы, столкновения и снеговики

    private func depth(_ b: SnowBody) -> Int {
        var d = 0
        var cur = b
        while let below = cur.below, d < 30 { d += 1; cur = below }
        return d
    }

    func root(_ b: SnowBody) -> SnowBody {
        var cur = b
        var n = 0
        while let below = cur.below, n < 30 { cur = below; n += 1 }
        return cur
    }

    private func stackChain(from rootBall: SnowBody) -> [SnowBody] {
        var chain = [rootBall]
        var cur = rootBall
        while chain.count < 10, let up = bodies.first(where: { $0.below === cur }) {
            chain.append(up)
            cur = up
        }
        return chain
    }

    private func stackCount(containing b: SnowBody) -> Int {
        stackChain(from: root(b)).count
    }

    private func isCarried(_ o: SnowBody, by b: SnowBody) -> Bool {
        var cur = o
        var n = 0
        while let below = cur.below, n < 30 {
            if below === b { return true }
            cur = below; n += 1
        }
        return false
    }

    func isResting(_ b: SnowBody) -> Bool {
        let r = root(b)
        return !r.held && !r.isFree
    }

    private func updateBodies(_ dt: CGFloat) {
        let ordered = bodies.map { ($0, depth($0)) }.sorted { $0.1 < $1.1 }
        for (b, d) in ordered {
            guard b.node.parent === bodyLayer else { continue }
            b.node.zPosition = CGFloat(d) * 0.1 + (b.held ? 5 : 0)
            if b.held {
                b.node.position = b.p
                continue
            }
            switch b.support {
            case .none:
                freeFall(b, dt)
            case .placed:
                break
            case .surface(let key, var off):
                if let s = surfaces[key] {
                    // Свободное качение по поверхности после броска
                    if abs(b.v.dx) > 6 && !bodies.contains(where: { $0.below === b }) {
                        let dx = b.v.dx * dt
                        off += dx
                        b.roll(byDx: dx)
                        b.v.dx *= max(0, 1 - 2.6 * dt)
                        if abs(b.v.dx) <= 6 { b.v.dx = 0; saveDirty = true }
                        b.support = .surface(key, off)
                        if let i = s.column(atX: s.frame.minX + off), s.drift.visible[i], b.r < SnowScene.maxBall {
                            let rad = max(1, Int(b.r * 0.45 / Drift.cell))
                            let got = s.drift.scoop(around: i, radius: rad, fraction: min(0.35, abs(dx) / 40),
                                                    limit: .pi * (SnowScene.maxBall * SnowScene.maxBall - b.r * b.r) / (Drift.cell * SnowScene.packing))
                            if got > 0 {
                                b.r = min(SnowScene.maxBall, sqrt(b.r * b.r + got * Drift.cell * SnowScene.packing / .pi))
                            }
                        }
                    } else {
                        b.v.dx = 0
                    }

                    if off >= 0, off <= s.frame.width, let i = s.column(atX: s.frame.minX + off) {
                        let x = max(b.r * 0.5, min(size.width - b.r * 0.5, s.frame.minX + off))
                        if x != s.frame.minX + off {
                            b.v.dx = -b.v.dx * 0.45
                            b.support = .surface(key, x - s.frame.minX)
                        }
                        let driftH = s.drift.visible[i] ? s.drift.heights[i] : 0
                        b.p = CGPoint(x: x, y: s.top + driftH + b.r * 0.82)
                        b.node.isHidden = s.isGround ? false : !s.drift.visible[i]
                        if !s.drift.visible[i] && !s.isGround {
                            b.support = .none
                            b.node.isHidden = false
                            topologyDirty = true
                        }
                    } else {
                        b.support = .none
                        b.node.isHidden = false
                        topologyDirty = true
                    }
                } else {
                    b.support = .none
                    b.node.isHidden = false
                    topologyDirty = true
                }
            case .body(let below, let off):
                if bodies.contains(where: { $0 === below }) {
                    b.p = CGPoint(x: below.p.x + off, y: below.p.y + below.r * 0.78 + b.r * 0.82)
                    b.node.isHidden = below.node.isHidden
                } else {
                    b.support = .none
                    topologyDirty = true
                }
            }
            b.updateIdle(time: time)
            b.node.position = b.p
        }

        resolveBodyCollisions()
    }

    private func canStack(_ topBall: SnowBody, onto target: SnowBody) -> Bool {
        guard target !== topBall, !target.held, !target.node.isHidden,
              !isCarried(target, by: topBall), isResting(target) else { return false }
        // Запрещаем класть ком, на котором уже кто-то сидит, как верхний, или превышать высоту 3
        guard !bodies.contains(where: { $0.below === target }) else { return false }
        guard stackCount(containing: target) < 3 else { return false }
        guard !bodies.contains(where: { $0.below === topBall }) else { return false }
        return true
    }

    private func freeFall(_ b: SnowBody, _ dt: CGFloat) {
        let prevBottom = b.p.y - b.r * 0.82
        b.v.dy -= 1500 * dt
        b.v.dx *= (1 - 0.3 * dt)
        b.p.x += b.v.dx * dt
        b.p.y += b.v.dy * dt
        if abs(b.v.dx) > 10 { b.roll(byDx: b.v.dx * dt * 0.6) }
        if b.p.x < b.r { b.p.x = b.r; b.v.dx = abs(b.v.dx) * 0.4 }
        if b.p.x > size.width - b.r { b.p.x = size.width - b.r; b.v.dx = -abs(b.v.dx) * 0.4 }
        let bottom = b.p.y - b.r * 0.82
        guard b.v.dy <= 0 else { return }

        var bestY = -CGFloat.greatestFiniteMagnitude
        var newSupport: Support?
        if let (s, i) = surfaceHit(x: b.p.x, from: prevBottom, to: bottom, includeOccludedGround: true) {
            bestY = s.top + (s.drift.visible[i] ? s.drift.heights[i] : 0)
            newSupport = .surface(s.key, b.p.x - s.frame.minX)
        }
        let impact = -b.v.dy
        if impact >= 620, let head = bodies.filter({ target in
            guard target.role == .head, !target.node.isHidden, isResting(target), root(target) !== b else { return false }
            let top = target.p.y + target.r * 0.78
            return abs(target.p.x - b.p.x) < (target.r + b.r) * 0.75
                && prevBottom >= top - 4 && bottom <= top && top > bestY
        }).max(by: { $0.p.y + $0.r * 0.78 < $1.p.y + $1.r * 0.78 }) {
            let direction: CGFloat = b.v.dx >= 0 ? 1 : -1
            smashStack(root(head), dir: direction, hit: head)
            b.v.dy *= 0.35
            return
        }
        for o in bodies where canStack(b, onto: o) {
            let top = o.p.y + o.r * 0.78
            if abs(b.p.x - o.p.x) < max(16, o.r * 0.85) && prevBottom >= top - 4 && bottom < top + 2 && top > bestY {
                bestY = top
                newSupport = .body(o, 0)
            }
        }
        if let ns = newSupport {
            if case .body(let below, _) = ns {
                placeBall(b, on: below, impact: impact)
                return
            }
            b.support = ns
            let breakSpeed: CGFloat = b.role == .base ? 620 : 950
            if impact >= breakSpeed {
                // Hard slam shatters the snowball/snowman back into snow clumps
                b.p.y = bestY + b.r * 0.82
                smashStack(b, dir: b.v.dx >= 0 ? 1 : -1)
                return
            } else {
                // Небольшое затухание горизонтального качения при приземлении
                b.v = CGVector(dx: b.v.dx * 0.65, dy: 0)
                if impact > 180 {
                    b.squash(intensity: min(1.3, impact / 850))
                    puff(at: CGPoint(x: b.p.x, y: bestY), count: Int(min(12, max(3, impact / 120))))
                }
            }
            b.updateShadowAppearance()
            topologyDirty = true
            saveDirty = true
        } else if b.p.y < -b.r * 2 {
            b.p.y = b.r
            b.v = .zero
            b.support = .surface(.ground, b.p.x)
            b.updateShadowAppearance()
            topologyDirty = true
            saveDirty = true
        }
    }

    private func placeBall(_ ball: SnowBody, on lower: SnowBody, impact: CGFloat) {
        let previousPosition = ball.p
        let seam = lower.p.y + lower.r * 0.78
        ball.support = .body(lower, 0)
        ball.p = CGPoint(x: lower.p.x, y: seam + ball.r * 0.82)
        ball.node.position = ball.p
        ball.v = .zero
        fitPlacedStack(containing: ball)
        ball.updateShadowAppearance()
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            ball.settleOnStack(from: previousPosition)
            ball.squash(intensity: min(0.95, impact / 800))
            lower.squash(intensity: min(0.55, impact / 1400))
            puff(at: CGPoint(x: lower.p.x, y: seam), count: 4)
        }
        topologyDirty = true
        saveDirty = true
    }

    /// Столкновения между свободными/катящимися комами на одном уровне.
    private func resolveBodyCollisions() {
        let count = bodies.count
        guard count > 1 else { return }
        for i in 0..<count {
            let a = bodies[i]
            if a.held || a.node.isHidden { continue }
            for j in (i + 1)..<count {
                let b = bodies[j]
                if b.held || b.node.isHidden { continue }
                if root(a) === root(b) { continue }

                let dx = b.p.x - a.p.x
                let dy = b.p.y - a.p.y
                let minD = (a.r + b.r) * 0.90
                let d2 = dx * dx + dy * dy
                guard d2 < minD * minD && d2 > 0.01 else { continue }

                // Если один ком падает сверху на допустимую цель для сборки — не расталкиваем его вбок
                if a.isFree && a.v.dy < 0 && dy < -a.r * 0.3 && canStack(a, onto: b) { continue }
                if b.isFree && b.v.dy < 0 && dy > b.r * 0.3 && canStack(b, onto: a) { continue }

                let d = sqrt(d2)
                let nx = dx / d
                let ny = dy / d
                let overlap = minD - d

                // Отталкиваем свободные или одиночные комы горизонтально
                let aRoot = root(a)
                let bRoot = root(b)
                let aFixed = stackCount(containing: aRoot) >= 3
                let bFixed = stackCount(containing: bRoot) >= 3

                if a.isFree || b.isFree {
                    let pushX = nx * overlap * 0.45
                    let pushY = max(0, ny * overlap * 0.25)
                    if a.isFree && !aFixed {
                        a.p.x -= pushX
                        a.p.y += pushY
                        a.v.dx = (a.v.dx - nx * 160) * 0.75
                        if ny < -0.35 && a.v.dy < 0 { a.v.dy = abs(a.v.dy) * 0.32 }
                    }
                    if b.isFree && !bFixed {
                        b.p.x += pushX
                        b.p.y += pushY
                        b.v.dx = (b.v.dx + nx * 160) * 0.75
                        if ny > 0.35 && b.v.dy < 0 { b.v.dy = abs(b.v.dy) * 0.32 }
                    }
                } else {
                    // Оба лежат на поверхности: расталкиваем слегка по X с покачиванием
                    let push = (dx >= 0 ? 1 : -1) * min(6, overlap * 0.5)
                    if !aFixed, case .surface(let ka, let oa) = a.support {
                        a.support = .surface(ka, max(a.r, min(size.width - a.r, oa - push)))
                        a.v.dx -= push * 18
                    }
                    if !bFixed, case .surface(let kb, let ob) = b.support {
                        b.support = .surface(kb, max(b.r, min(size.width - b.r, ob + push)))
                        b.v.dx += push * 18
                    }
                    if aFixed { a.wobble() }
                    if bFixed { b.wobble() }
                }
            }
        }
    }

    private func dropBodies(on key: SurfaceKey, velocity: CGVector) {
        for b in bodies {
            if case .surface(let k, _) = b.support, k == key {
                b.support = .none
                b.v = velocity
                b.node.isHidden = false
                b.updateShadowAppearance()
                topologyDirty = true
            }
        }
    }

    private func refreshRoles() {
        topologyDirty = false
        var roots: [SnowBody] = []
        for b in bodies where b.below == nil { roots.append(b) }

        for r in roots {
            let chain = stackChain(from: r)
            if chain.count >= 3 {
                let base = chain[0], torso = chain[1], head = chain[2]
                // Синхронизируем общую кастомизацию снеговика
                var unified = head.customization
                if unified.isEmpty {
                    unified = torso.customization.isEmpty ? base.customization : torso.customization
                }
                if !head.celebrated && unified.isEmpty {
                    unified = .classic
                }
                for b in [base, torso, head] { b.customization = unified }
                base.setRole(.base)
                torso.setRole(.torso)
                head.setRole(.head)
                for extra in chain.dropFirst(3) { extra.setRole(.plain) }

                if !head.celebrated {
                    head.celebrated = true
                    if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                        base.revealDecorations(after: 0.11)
                        torso.revealDecorations(after: 0.15)
                        head.revealDecorations(after: 0.18)
                        if case .surface(.ground, _) = base.support, groundPlow == nil {
                            plowStartTime = time + 1.2
                        }
                    }
                }
            } else {
                for b in chain { b.setRole(.plain) }
            }
            for b in chain { b.updateShadowAppearance() }
        }
        saveDirty = true
    }

    private func addBody(at p: CGPoint, radius: CGFloat, customization: SnowmanCustomization = .bare) -> SnowBody {
        let b = SnowBody(position: p, radius: radius, customization: customization)
        bodies.append(b)
        bodyLayer.addChild(b.node)
        topologyDirty = true
        saveDirty = true
        return b
    }

    private func bodyHit(_ pt: CGPoint, precise: Bool = false) -> SnowBody? {
        var best: SnowBody?
        var bestDepth = -1
        for b in bodies where !b.node.isHidden {
            let hitR = precise ? max(9, b.r) : b.r * (b.role == .head || b.role == .torso ? 1.28 : 1.12)
            if hypot(pt.x - b.p.x, pt.y - b.p.y) < hitR {
                if precise, case .surface(let key, _) = root(b).support,
                   let surface = surfaces[key], pt.y < surface.top { continue }
                let d = depth(b)
                if d > bestDepth { best = b; bestDepth = d }
            }
        }
        return best
    }

    func topOfStack(_ b: SnowBody) -> SnowBody {
        var cur = b
        var n = 0
        while let up = bodies.first(where: { $0.below === cur }), n < 30 { cur = up; n += 1 }
        return cur
    }

    func removeLastSnowman() {
        if let head = bodies.last(where: { $0.role == .head }) {
            smashStack(root(head))
        } else if let last = bodies.last {
            smashStack(root(last))
        }
    }

    func removeAllSnowmen() {
        for b in bodies {
            puff(at: b.p, count: 4)
            b.node.run(.sequence([
                .group([.scale(to: 0.2, duration: 0.22), .fadeOut(withDuration: 0.22)]),
                .removeFromParent(),
            ]))
        }
        bodies.removeAll()
        held = nil
        flushSavedState(immediate: true)
    }

    /// Разрушает выбранный ком или снеговик на разлетающиеся комья снега.
    func smashStack(_ r: SnowBody, dir: CGFloat = 0, hit: SnowBody? = nil) {
        guard bodies.contains(where: { $0 === r }) else { return }
        let chain = stackChain(from: r)
        let hitDir: CGFloat = dir == 0 ? (Bool.random() ? 1 : -1) : dir
        let hitIndex = chain.firstIndex { $0 === hit } ?? 0
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        for (index, body) in chain.enumerated() {
            let delay = reduceMotion ? 0 : Double(abs(index - hitIndex)) * 0.065
            animateShatter(body, direction: hitDir, delay: delay, reduceMotion: reduceMotion)
        }
        bodies.removeAll { b in chain.contains { $0 === b } }
        if let h = held, chain.contains(where: { $0 === h }) { held = nil }
        topologyDirty = true
        flushSavedState(immediate: true)
    }

    private func animateShatter(_ body: SnowBody, direction: CGFloat, delay: TimeInterval, reduceMotion: Bool) {
        let node = body.node
        let radius = body.r
        node.removeAllActions()
        node.position = body.p
        node.move(toParent: shatterLayer)

        var actions: [SKAction] = [.wait(forDuration: delay)]
        if !reduceMotion {
            _ = body.knockHat(into: fxLayer, direction: direction)
            let recoil = SKAction.group([
                .moveBy(x: direction * radius * 0.35, y: radius * 0.07, duration: 0.09),
                .rotate(byAngle: -direction * 0.25, duration: 0.09),
                .scaleX(to: 1.12, y: 0.86, duration: 0.09),
            ])
            recoil.timingMode = .easeOut
            actions.append(recoil)
        }
        actions.append(.run { [weak self, weak node] in
            guard let self, let node, node.parent === self.shatterLayer else { return }
            self.scatterShatteredSnow(at: node.position, radius: radius, direction: direction, reduceMotion: reduceMotion)
        })
        let collapse = SKAction.fadeOut(withDuration: 0.15)
        if reduceMotion {
            actions.append(collapse)
        } else {
            actions.append(.group([
                collapse,
                .moveBy(x: direction * radius * 0.18, y: -radius * 0.32, duration: 0.15),
                .scaleX(to: 0.72, y: 0.38, duration: 0.15),
            ]))
        }
        actions.append(.removeFromParent())
        node.run(.sequence(actions))
    }

    private func scatterShatteredSnow(at p: CGPoint, radius: CGFloat, direction: CGFloat, reduceMotion: Bool) {
        let count = max(4, min(10, Int(radius / 4)))
        let amount = CGFloat.pi * radius * radius / (Drift.cell * SnowScene.packing * CGFloat(count))
        let speedScale: CGFloat = reduceMotion ? 0.65 : 1
        for index in 0..<count {
            let spread = CGFloat(index) / CGFloat(count - 1)
            let angle = 0.28 + spread * (.pi - 0.56) + CGFloat.random(in: -0.12...0.12)
            let speed = CGFloat.random(in: 105...285) * speedScale
            let offsetX = CGFloat.random(in: -0.35...0.35) * radius
            let offsetY = CGFloat.random(in: -0.22...0.36) * radius
            let start = CGPoint(x: p.x + offsetX, y: p.y + offsetY)
            let velocity = CGVector(dx: cos(angle) * speed + direction * 72 * speedScale, dy: sin(angle) * speed)
            if let chunk = spawnClump(at: start, amount: amount, v: velocity, origin: nil) {
                chunk.texture = Tex.ball
                chunk.xScale = CGFloat.random(in: 0.60...1.05)
                chunk.yScale = CGFloat.random(in: 0.50...0.82)
                if !reduceMotion {
                    chunk.run(.rotate(byAngle: -velocity.dx / 36, duration: 1))
                }
            }
        }

        let cloud = SKSpriteNode(texture: Tex.soft)
        let width = max(22, radius * 2.1)
        cloud.size = CGSize(width: width, height: width * 0.78)
        cloud.position = p
        cloud.zPosition = 7
        cloud.alpha = 0.72
        shatterLayer.addChild(cloud)
        let fade = SKAction.fadeOut(withDuration: 0.32)
        let dissipate = reduceMotion ? fade : .group([
            fade,
            .scale(to: 1.85, duration: 0.32),
            .moveBy(x: direction * 13, y: 11, duration: 0.32),
        ])
        cloud.run(.sequence([dissipate, .removeFromParent()]))

        guard !reduceMotion else { return }
        let powder = SKEmitterNode()
        powder.position = p
        powder.zPosition = 8
        powder.particleTexture = Tex.soft
        powder.particleBirthRate = 280
        powder.numParticlesToEmit = min(32, 12 + Int(radius / 2))
        powder.particleLifetime = 0.38
        powder.particleLifetimeRange = 0.16
        powder.particlePositionRange = CGVector(dx: radius, dy: radius * 0.5)
        powder.emissionAngle = .pi / 2 - direction * 0.65
        powder.emissionAngleRange = 2.7
        powder.particleSpeed = 135
        powder.particleSpeedRange = 130
        powder.yAcceleration = -245
        powder.particleScale = 0.10
        powder.particleScaleRange = 0.09
        powder.particleAlpha = 0.66
        powder.particleAlphaSpeed = -1.4
        shatterLayer.addChild(powder)
        powder.run(.sequence([.wait(forDuration: 0.75), .removeFromParent()]))
    }

    func shakeAll() {
        for s in active where !s.isGround {
            s.velocity = CGVector(dx: CGFloat.random(in: -200...200), dy: 150)
            shed(s, fraction: 1)
            dropBodies(on: s.key, velocity: CGVector(dx: CGFloat.random(in: -150...150), dy: 250))
        }
        for b in bodies where b.snowDusting > 0 {
            b.snowDusting = 0
            puff(at: CGPoint(x: b.p.x, y: b.p.y + b.r * 0.6), count: 3)
        }
    }

    func clearSnow() {
        snowPress = nil
        backgroundPress = nil
        for s in surfaces.values {
            if s.drift.heights.contains(where: { $0 > 2 }) && s.drift.visible.contains(true) {
                for _ in 0..<6 {
                    let x = s.frame.minX + CGFloat.random(in: 0...s.frame.width)
                    if x > 0 && x < size.width { puff(at: CGPoint(x: x, y: s.top + 4), count: 2) }
                }
            }
            s.drift.clear()
            s.spillLeft = 0
            s.spillRight = 0
        }
        ghosts.removeAll()
        for c in clumps { c.node.removeFromParent() }
        clumps.removeAll()
        shatterLayer.removeAllChildren()
        stopSnowplow()
    }

    func meltAll() {
        snowPress = nil
        backgroundPress = nil
        rollingInBackground = false
        melting = 3
        for b in bodies {
            b.node.run(.sequence([.group([.scale(to: 0.25, duration: 2.5), .fadeOut(withDuration: 2.5)]),
                                  .removeFromParent()]))
        }
        bodies.removeAll()
        held = nil
        for key in Array(surfaces.keys) where key.isPage {
            surfaces.removeValue(forKey: key)?.shape.removeFromParent()
        }
        pageAnchors.removeAll()
        active.removeAll { $0.key.isPage }
        for c in clumps { c.node.removeFromParent() }
        clumps.removeAll()
        shatterLayer.removeAllChildren()
        stopSnowplow()
        flushSavedState(immediate: true)
    }

    // MARK: - Сохранение и восстановление снеговиков

    func exportSavedStacks() -> [SavedStack] {
        var out: [SavedStack] = []
        let w = max(1, size.width)
        for b in bodies where b.below == nil {
            let chain = stackChain(from: b)
            var supportKey = SurfaceKey.ground
            if case .surface(let key, _) = b.support {
                supportKey = key
            }
            let savedBalls = chain.map { item -> SavedBall in
                let xOff: CGFloat
                if case .body(_, let off) = item.support { xOff = off } else { xOff = 0 }
                return SavedBall(radius: item.r, xOffset: xOff, customization: item.customization, snowDusting: item.snowDusting)
            }
            out.append(SavedStack(displayID: displayID, xRatio: b.p.x / w, y: b.p.y,
                                  onWindow: supportKey != .ground, balls: savedBalls, onPage: supportKey.isPage ? true : nil,
                                  placedYRatio: b.isPlaced ? b.p.y / max(1, size.height) : nil))
        }
        return out
    }

    func flushSavedState(immediate: Bool) {
        saveDirty = false
        SnowmanStore.shared.update(displayID: displayID, stacks: exportSavedStacks(), immediate: immediate)
    }

    private func restoreSavedSnowmen() {
        let saved = SnowmanStore.shared.stacks(for: displayID)
        guard !saved.isEmpty else { return }
        for stack in saved where !stack.balls.isEmpty {
            let first = stack.balls[0]
            let x = max(first.radius, min(size.width - first.radius, stack.xRatio * size.width))
            var support: Support = .surface(.ground, x)
            var startY = (surfaces[.ground]?.top ?? 0) + first.radius * 0.82

            if let ratio = stack.placedYRatio {
                support = .placed
                startY = ratio * size.height
            } else if stack.onPage == true,
               let page = pageSnow(at: CGPoint(x: x, y: stack.y - first.radius * 0.82 + 5)),
               page.column(atX: x) != nil {
                support = .surface(page.key, x - page.frame.minX)
                startY = page.top + first.radius * 0.82
            } else if stack.onWindow {
                let targetTop = stack.y - first.radius * 0.82
                if let win = active.first(where: { !$0.isGround && x >= $0.frame.minX && x <= $0.frame.maxX && abs($0.top - targetTop) < 40 }) {
                    support = .surface(win.key, x - win.frame.minX)
                    startY = win.top + first.radius * 0.82
                }
            }

            var prevBall: SnowBody?
            for (idx, sb) in stack.balls.enumerated() {
                let y = idx == 0 ? startY : (prevBall!.p.y + prevBall!.r * 0.78 + sb.radius * 0.82)
                let bx = idx == 0 ? x : prevBall!.p.x + sb.xOffset
                let b = SnowBody(position: CGPoint(x: bx, y: y), radius: sb.radius, customization: sb.customization)
                b.snowDusting = sb.snowDusting
                b.support = idx == 0 ? support : .body(prevBall!, sb.xOffset)
                b.celebrated = stack.balls.count >= 3
                b.updateShadowAppearance()
                bodies.append(b)
                bodyLayer.addChild(b.node)
                prevBall = b
            }
            if let prevBall { fitPlacedStack(containing: prevBall) }
        }
        refreshRoles()
        saveDirty = false
    }

    // MARK: - Snow interaction

    func cancelPointerInteraction() {
        snowPress = nil
        backgroundPress = nil
        rollingInBackground = false
        held?.held = false
        held = nil
        capturesMouse = false
        onMouseCaptureChanged?(false)
    }

    func beginBackgroundPress(at globalPoint: CGPoint, timestamp: TimeInterval) {
        guard !garden.isEditing, !isTrackingMouse, !rollingInBackground, backgroundPress == nil else { return }
        let point = scenePoint(from: globalPoint)
        let onSnow = snowInteractionHit(point)
        guard onSnow || (point.x >= dockLeft && point.x < size.width - dockRight &&
                         point.y >= bottomInset && point.y < size.height - topInset) else { return }
        backgroundPress = (point, timestamp, onSnow)
    }

    func dragBackgroundPress(to globalPoint: CGPoint, timestamp: TimeInterval) {
        advanceBackgroundRoll(to: scenePoint(from: globalPoint), timestamp: timestamp)
    }

    private func advanceBackgroundRoll(to point: CGPoint, timestamp: TimeInterval) {
        if let press = backgroundPress {
            let distance = hypot(point.x - press.point.x, point.y - press.point.y)
            guard distance >= 5 else { return }
            if !press.onSnow && timestamp - press.timestamp < 0.24 {
                if distance > 12 { backgroundPress = nil }
                return
            }
            backgroundPress = nil
            if press.onSnow {
                // The underlying window may have received a quick click before the overlay could react.
                handleMouseDown(at: press.point, modifiers: [], clickCount: 1, timestamp: press.timestamp)
                guard isTrackingMouse else { return }
            } else {
                // Keep the existing window patch when it is under the pointer.
                // Elsewhere the user can roll and place the ball directly on the screen.
                let page = pageSnow(at: press.point)
                let nearby = page.flatMap { abs($0.top - press.point.y) < 14 ? $0 : nil }
                beginRolling(at: press.point, on: nearby)
                held?.support = .placed
                lastDragPoint = press.point
                lastDragTime = timestamp - 1.0 / 30.0
            }
            rollingInBackground = true
        }
        if rollingInBackground { handleMouseDragged(to: point, timestamp: timestamp) }
    }

    func endBackgroundPress(at globalPoint: CGPoint, timestamp: TimeInterval) {
        backgroundPress = nil
        if rollingInBackground { handleMouseUp(at: scenePoint(from: globalPoint), timestamp: timestamp) }
    }

    private func scenePoint(from global: CGPoint) -> CGPoint {
        CGPoint(x: global.x - screenFrame.minX, y: global.y - screenFrame.minY)
    }

    private func beginRolling(at point: CGPoint, on surface: Surface?) {
        guard held == nil else { return }
        var radius: CGFloat = 7
        var y = point.y - radius * 0.82
        if let surface, let column = surface.column(atX: point.x) {
            let need = CGFloat.pi * 10 * 10 / (Drift.cell * SnowScene.packing)
            let got = surface.drift.scoop(around: column, radius: 6, fraction: 0.78, limit: need)
            radius = max(radius, sqrt(got * Drift.cell * SnowScene.packing / .pi))
            y = surface.top + surface.drift.heights[column]
        }
        puff(at: CGPoint(x: point.x, y: y), count: 5)
        let ball = addBody(at: CGPoint(x: point.x, y: max(point.y, y + radius * 0.82)), radius: radius)
        ball.held = true
        heldVel = .zero
        held = ball
        holdOffset = CGPoint(x: 0, y: point.y - ball.p.y)
    }

    func handleMouseDown(at pt: CGPoint, modifiers: NSEvent.ModifierFlags, clickCount: Int, timestamp: TimeInterval) {
        guard !garden.isEditing, !isTrackingMouse, !rollingInBackground, backgroundPress == nil else { return }
        guard snowInteractionHit(pt) else { return }

        if modifiers.contains(.shift) || modifiers.contains(.option) {
            throwSnowball(at: pt)
            return
        }
        if let b = bodyHit(pt, precise: true) {
            let r = root(b)
            if clickCount >= 2 {
                speak(topOfStack(b))
            }
            // Clicking any part of a completed 3-ball snowman grabs the whole snowman to move it smoothly
            // (hold Command to detach a single ball instead).
            let grabTarget = (stackCount(containing: r) >= 3 && !modifiers.contains(.command)) ? r : b
            if !grabTarget.isPlaced { grabTarget.support = .none }
            grabTarget.held = true
            for item in stackChain(from: grabTarget) {
                item.snowDusting = max(0, item.snowDusting - 0.35)
            }
            held = grabTarget
            holdOffset = CGPoint(x: pt.x - grabTarget.p.x, y: pt.y - grabTarget.p.y)
            topologyDirty = true
        } else {
            snowPress = pt
        }
        heldVel = .zero
        lastDragPoint = pt
        lastDragTime = timestamp
    }

    func handleMouseDragged(to pt: CGPoint, timestamp: TimeInterval) {
        guard pt != lastDragPoint, timestamp >= lastDragTime else { return }
        if let start = snowPress {
            guard hypot(pt.x - start.x, pt.y - start.y) >= 4 else { return }
            snowPress = nil
            guard let (surface, _) = snowDriftHit(start) else { return }
            beginRolling(at: start, on: surface)
        }
        guard let b = held else { return }

        var target = CGPoint(x: pt.x - holdOffset.x, y: pt.y - holdOffset.y)
        let dtm = CGFloat(max(1.0 / 120.0, timestamp - lastDragTime))
        lastDragTime = timestamp
        let d = CGVector(dx: pt.x - lastDragPoint.x, dy: pt.y - lastDragPoint.y)
        lastDragPoint = pt
        heldVel = CGVector(dx: heldVel.dx * 0.5 + d.dx / dtm * 0.5, dy: heldVel.dy * 0.5 + d.dy / dtm * 0.5)

        // Roll snowball through snowdrifts and/or gather falling snow when moving the mouse
        let carriesOthers = bodies.contains { $0.below === b }
        if !carriesOthers {
            let moveDist = hypot(d.dx, d.dy)
            if moveDist > 0.1 {
                let rollDelta = abs(d.dx) > 0.2 ? d.dx : (d.dy >= 0 ? moveDist : -moveDist)
                b.roll(byDx: rollDelta)
            }

            var scoopedFromDrift = false
            if let (s, i, sy) = surfaceBelow(x: target.x, y: target.y - b.r * 0.82) {
                let bottom = target.y - b.r * 0.82
                if bottom - sy < 14 {
                    if moveDist > 0.1 && b.r < SnowScene.maxBall {
                        let rad = max(1, Int(b.r * 0.65 / Drift.cell))
                        let contact = CGFloat(2 * rad + 1) * Drift.cell
                        let frac = min(0.65, moveDist / contact * 1.45)
                        let roomArea = .pi * (SnowScene.maxBall * SnowScene.maxBall - b.r * b.r)
                        let got = s.drift.scoop(around: i, radius: rad, fraction: frac,
                                                limit: roomArea / (Drift.cell * SnowScene.packing))
                        if got > 0 {
                            scoopedFromDrift = true
                            b.r = min(SnowScene.maxBall, sqrt(b.r * b.r + got * Drift.cell * SnowScene.packing / .pi))
                            if got > 1.2 && Int.random(in: 0..<3) == 0 {
                                puff(at: CGPoint(x: target.x - (d.dx > 0 ? 1 : -1) * b.r * 0.75, y: sy + 2), count: 1)
                            }
                        }
                    }
                    let nsy = s.top + (s.drift.visible[i] ? s.drift.heights[i] : 0)
                    target.y = max(target.y, nsy + b.r * 0.82)
                }
            }

            // Collect falling snowflakes by swirling/rolling with the mouse
            if !scoopedFromDrift && (snowingOn || b.isPlaced) && moveDist > 0.8 && b.r < SnowScene.maxBall {
                let reach = b.r + 52
                let reach2 = reach * reach
                var caught: CGFloat = 0
                for idx in flakes.indices where flakes[idx].active {
                    let dx = flakes[idx].p.x - target.x
                    let dy = flakes[idx].p.y - target.y
                    if dx * dx + dy * dy < reach2 {
                        caught += flakes[idx].size
                        respawn(&flakes[idx])
                        flakes[idx].node.position = flakes[idx].p
                        if caught >= 14 { break }
                    }
                }
                let gain = moveDist * 1.15 + caught * 2.2
                b.r = min(SnowScene.maxBall, sqrt(b.r * b.r + gain))
                if Int.random(in: 0..<6) == 0 {
                    puff(at: CGPoint(x: target.x, y: target.y - b.r * 0.6), count: 1)
                }
            }
        }
        b.p = target
        b.node.position = target

        if carriesOthers {
            // Синхронно переносим все верхние комы без задержки на 1 кадр
            var cur = b
            var n = 0
            while n < 10, let up = bodies.first(where: { $0.below === cur }) {
                if case .body(_, let off) = up.support {
                    up.p = CGPoint(x: cur.p.x + off, y: cur.p.y + cur.r * 0.78 + up.r * 0.82)
                    up.node.position = up.p
                }
                cur = up
                n += 1
            }
        }
    }

    func handleMouseUp(at pt: CGPoint, timestamp: TimeInterval) {
        snowPress = nil
        backgroundPress = nil
        rollingInBackground = false
        defer { refreshMouseCapture(at: pt, buttonsPressed: NSEvent.pressedMouseButtons != 0) }
        guard let b = held else { return }
        handleMouseDragged(to: pt, timestamp: timestamp)
        held = nil
        b.held = false

        var v = heldVel
        if timestamp - lastDragTime > 0.08 { v = .zero }
        let speed = hypot(v.dx, v.dy)
        if speed > 2200 { v = CGVector(dx: v.dx / speed * 2200, dy: v.dy / speed * 2200) }

        // If the upper ball reaches the top of a stack, placement takes priority over throw speed.
        if let target = stackDropTarget(for: b) {
            placeBall(b, on: target, impact: max(190, -v.dy))
            return
        }

        let hardDrop = !b.isPlaced && v.dy < (b.role == .base ? -620 : -950)
        if !hardDrop, let (s, _, sy) = surfaceBelow(x: b.p.x, y: b.p.y - b.r * 0.82 + 12) {
            let bottom = b.p.y - b.r * 0.82
            if abs(bottom - sy) < 18 {
                b.p.y = sy + b.r * 0.82
                b.v = .zero
                b.support = .surface(s.key, b.p.x - s.frame.minX)
                b.squash(intensity: 0.5)
                b.updateShadowAppearance()
                topologyDirty = true
                saveDirty = true
                return
            }
        }

        if b.isPlaced {
            b.v = .zero
            fitPlacedStack(containing: b)
        } else {
            b.v = v
            b.support = .none
        }
        topologyDirty = true
        saveDirty = true
    }

    private func fitPlacedStack(containing ball: SnowBody) {
        let base = root(ball)
        guard base.isPlaced else { return }
        let stack = stackChain(from: base)
        var frame = CGRect.null
        for item in stack {
            frame = frame.union(CGRect(x: item.p.x - item.r, y: item.p.y - item.r,
                                       width: 2 * item.r, height: 2 * item.r))
        }
        let dx = max(dockLeft - frame.minX, min(0, size.width - dockRight - frame.maxX))
        let dy = max(bottomInset - frame.minY, min(0, size.height - topInset - frame.maxY))
        for item in stack {
            item.p.x += dx
            item.p.y += dy
            item.node.position = item.p
        }
    }

    private func stackDropTarget(for b: SnowBody) -> SnowBody? {
        var best: SnowBody?
        var bestD: CGFloat = .greatestFiniteMagnitude
        for o in bodies where canStack(b, onto: o) {
            let rise = b.p.y - o.p.y
            let riseAtContact = o.r * 0.78 + b.r * 0.82
            let dx = abs(b.p.x - o.p.x)
            let horizontalReach = max(24, min(54, (o.r + b.r) * 0.76))
            if dx <= horizontalReach, rise >= max(4, o.r * 0.2), rise <= riseAtContact + 28 {
                let distance = hypot(dx, rise - riseAtContact)
                if distance < bestD { bestD = distance; best = o }
            }
        }
        return best
    }

    func startSnowplow() {
        plowStartTime = nil
        guard groundPlow == nil, size.width > dockLeft + dockRight + 100 else { return }
        let plow = GroundSnowplow(leftEdge: dockLeft, screenWidth: size.width)
        bodyLayer.addChild(plow.node)
        groundPlow = plow
    }

    private func stopSnowplow() {
        plowStartTime = nil
        groundPlow?.node.removeFromParent()
        groundPlow = nil
    }

    private func updateSnowplow(_ dt: CGFloat) {
        if let start = plowStartTime, time >= start { startSnowplow() }
        guard let plow = groundPlow, let ground = surfaces[.ground] else { return }
        let left = dockAutohide ? 0 : dockLeft
        let right = size.width - (dockAutohide ? 0 : dockRight)
        guard right > left + 100 else {
            stopSnowplow()
            return
        }
        if dockPeek {
            plow.node.isHidden = true
            return
        }
        let oldBlade = plow.bladeX
        plow.advance(dt, on: ground, lane: left...right)
        if plow.isFinished {
            stopSnowplow()
        } else if !plow.node.isHidden && plow.bladeX > left && plow.bladeX < right {
            for b in bodies where !b.held && b.role == .base {
                guard case .surface(.ground, let x) = b.support else { continue }
                let back = x - b.r * 0.80
                guard back >= oldBlade - 1, back <= plow.bladeX else { continue }
                let destination = plow.bladeX + b.r * 0.80
                guard destination + b.r < right, let column = ground.column(atX: destination),
                      ground.drift.visible[column] else { continue }
                b.support = .surface(.ground, destination)
                b.v = .zero
                saveDirty = true
            }
        }
    }

    func handleRightMouseDown(at pt: CGPoint) {
        guard snowInteractionHit(pt) else { return }
        throwSnowball(at: pt)
    }

    // MARK: - Dock и Stage Manager

    private func updateDock(now: CFTimeInterval) {
        if now - dockCheckTime > 2 {
            dockCheckTime = now
            dockAutohide = WindowTracker.shared.dockAutohide
            if let scr = NSScreen.screens.first(where: { $0.frame == screenFrame }) {
                let f = scr.frame, vf = scr.visibleFrame
                dockBottom = max(0, vf.minY - f.minY)
                dockLeft = max(0, vf.minX - f.minX)
                dockRight = max(0, f.maxX - vf.maxX)
            }
            bottomInset = dockBottom
            let top = (!dockAutohide && dockBottom > 6) ? dockBottom : 0
            if let g = surfaces[.ground], abs(g.top - top) > 0.5 {
                g.frame = CGRect(x: 0, y: top - 2000, width: size.width, height: 2000)
                g.shape.position = CGPoint(x: 0, y: top)
                g.drift.dirty = true
            }
        }
        guard let g = surfaces[.ground] else { return }
        if dockAutohide && mouse.x > -9000 {
            let band: CGFloat = 90
            let atEdge = mouse.y < 4 || mouse.x < 4 || mouse.x > size.width - 4
            let inDock = mouse.y < band || mouse.x < band || mouse.x > size.width - band
            if atEdge { dockPeek = true } else if !inDock { dockPeek = false }
        } else {
            dockPeek = false
        }
        let target: CGFloat = dockPeek ? 0 : 1
        if abs(g.shape.alpha - target) > 0.01 {
            g.shape.alpha += (target - g.shape.alpha) * 0.25
        }
    }

    private func updateChristmasTree() {
        guard let tree = christmasTree, let ground = surfaces[.ground] else { return }
        let right = size.width - (dockAutohide ? 0 : dockRight)
        let x = max(size.width / 2, right - 101)
        tree.node.position = CGPoint(x: x, y: ground.top + max(8, ground.drift.height(atLocalX: x) * 0.68))
        tree.node.isHidden = dockPeek
    }

    func decorateSnowman(_ head: SnowBody, toRight: Bool) {
        guard head.role == .head, isResting(head), bodies.contains(where: { $0 === head }) else { return }
        let chain = stackChain(from: root(head))
        var look = head.customization.isEmpty ? SnowmanCustomization.classic : head.customization
        look.noseDir = toRight ? 1 : -1
        if look.hat == .none {
            look.hat = .pomBeanie
            look.hatColorIndex = (look.scarfColorIndex + 1) % AccessoryPalette.colors.count
        } else {
            look.scarf = .classicStriped
            look.scarfColorIndex = (look.scarfColorIndex + 1) % AccessoryPalette.colors.count
        }
        for part in chain {
            part.customization = look
            part.rebuildDeco()
        }
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            head.revealDecorations(after: 0)
            sparkleBurst(at: CGPoint(x: head.p.x, y: head.p.y + head.r * 0.55), count: 8)
        }
        saveDirty = true
    }

    private func startCollapse(_ s: Surface) {
        dropBodies(on: s.key, velocity: CGVector(dx: 0, dy: 60))
        s.collapseT = 0
        s.velocity = .zero
        collapsing.append(s)
        topologyDirty = true
    }

    private func updateCollapsing(_ dt: CGFloat) {
        guard !collapsing.isEmpty else { return }
        active.removeAll { s in collapsing.contains { $0 === s } }
        var i = 0
        while i < collapsing.count {
            let s = collapsing[i]
            let before = Int(s.collapseT / 0.12)
            s.collapseT += dt
            if Int(s.collapseT / 0.12) != before { shed(s, fraction: 0.35) }
            s.shape.alpha = max(0, 1 - s.collapseT / 0.7)
            if s.drift.dirty { s.rebuildPath() }
            if s.collapseT >= 0.7 {
                shed(s, fraction: 1)
                s.shape.removeFromParent()
                collapsing.remove(at: i)
                continue
            }
            i += 1
        }
    }

    // MARK: - Курсор и сугробы

    private func updateCursorDrifts() {
        guard cursorDriftsOn, mouse.x > -9000, held == nil else { return }
        guard hypot(mouseVel.dx, mouseVel.dy) > 25 else { return }
        guard let (s, _) = driftUnder(mouse, above: 6, below: 2) else { return }
        let removed = s.drift.dent(x: mouse.x - s.frame.minX, y: mouse.y - s.top, radius: 9)
        guard removed > 0.05 else { return }
        knocked += removed
        if knocked > 1.5 {
            let n = knocked > 8 ? 3 : 1
            for _ in 0..<n {
                spawnClump(at: CGPoint(x: mouse.x + CGFloat.random(in: -4...4), y: mouse.y + 4),
                           amount: knocked / CGFloat(n),
                           v: CGVector(dx: mouseVel.dx * 0.3 + CGFloat.random(in: -35...35),
                                       dy: CGFloat.random(in: 60...170) + max(0, mouseVel.dy * 0.15)),
                           origin: nil, small: true)
            }
            knocked = 0
        }
    }

    func handleGlobalClick(_ g: CGPoint) {
        guard !garden.isEditing, held == nil else { return }
        let p = CGPoint(x: g.x - screenFrame.minX, y: g.y - screenFrame.minY)
        guard !snowInteractionHit(p) else { return }
        if clickSnowballsOn {
            throwSnowball(at: p, gentle: true)
        } else {
            knockSnow(at: p)
        }
    }

    @discardableResult
    func knockSnow(at p: CGPoint) -> Bool {
        guard cursorDriftsOn else { return false }
        guard let (s, _) = driftUnder(p, above: 10, below: 4) else { return false }
        let lx = p.x - s.frame.minX
        let removed = s.drift.dent(x: lx, y: p.y - s.top + 5, radius: 15)
        guard removed > 0.5 else { return false }
        let surfaceY = s.top + s.drift.height(atLocalX: lx)
        let n = max(5, min(20, Int(removed / 3)))
        for _ in 0..<n {
            let a = CGFloat.random(in: 0.3...(.pi - 0.3))
            let sp = CGFloat.random(in: 150...380)
            spawnClump(at: CGPoint(x: p.x + CGFloat.random(in: -6...6), y: surfaceY + 3),
                       amount: removed / CGFloat(n),
                       v: CGVector(dx: cos(a) * sp, dy: sin(a) * sp), origin: nil, small: true)
        }
        puff(at: CGPoint(x: p.x, y: surfaceY), count: 6)
        return true
    }

    static let packing: CGFloat = 1.3
    static let maxBall: CGFloat = 78

    // MARK: - Снежки, брызги, искорки и реплики

    private func throwSnowball(at target: CGPoint, gentle: Bool = false) {
        let fromX = max(20, min(size.width - 20, target.x + CGFloat.random(in: -260...260)))
        let from = CGPoint(x: fromX, y: -30)
        let ctrl = CGPoint(x: (from.x + target.x) / 2, y: max(from.y, target.y) + 180)
        let node = SKSpriteNode(texture: Tex.ball)
        node.size = CGSize(width: 18, height: 18)
        node.position = from
        fxLayer.addChild(node)
        projectiles.append(Projectile(node: node, from: from, ctrl: ctrl, to: target, t: 0, gentle: gentle))
    }

    private func updateProjectiles(_ dt: CGFloat) {
        var i = 0
        while i < projectiles.count {
            var pr = projectiles[i]
            pr.t += dt / 0.42
            if pr.t >= 1 {
                pr.node.removeFromParent()
                projectiles.remove(at: i)
                impact(at: pr.to, from: pr.from, gentle: pr.gentle)
                continue
            }
            let t = pr.t, u = 1 - t
            pr.node.position = CGPoint(x: u * u * pr.from.x + 2 * u * t * pr.ctrl.x + t * t * pr.to.x,
                                       y: u * u * pr.from.y + 2 * u * t * pr.ctrl.y + t * t * pr.to.y)
            pr.node.setScale(1.6 - 0.6 * t)
            projectiles[i] = pr
            i += 1
        }
    }

    private func impact(at pt: CGPoint, from: CGPoint, gentle: Bool = false) {
        snowCloud(at: pt)
        if let b = bodyHit(pt) {
            let dir: CGFloat = pt.x >= from.x ? 1 : -1
            if gentle {
                b.wobble()
                b.snowDusting = max(0, b.snowDusting - 0.4)
            } else {
                smashStack(root(b), dir: dir, hit: b)
            }
            return
        }
        if knockSnow(at: pt) { return }
        if hitGnome(at: pt, from: from) { return }
        guard !gentle else { return }
        let splat = SKSpriteNode(texture: Tex.splat)
        let s = CGFloat.random(in: 34...56)
        splat.size = CGSize(width: s, height: s)
        splat.position = pt
        splat.zRotation = CGFloat.random(in: 0...(2 * .pi))
        splat.setScale(0.3)
        fxLayer.addChild(splat)
        splat.run(.sequence([
            .scale(to: 1, duration: 0.08),
            .wait(forDuration: 1.8),
            .group([.moveBy(x: 0, y: -45, duration: 3.5), .fadeOut(withDuration: 3.5),
                    .scaleY(to: 1.3, duration: 3.5)]),
            .removeFromParent(),
        ]))
    }

    func snowCloud(at p: CGPoint) {
        let ring = SKSpriteNode(texture: Tex.soft)
        ring.size = CGSize(width: 22, height: 22)
        ring.position = p
        ring.alpha = 0.9
        fxLayer.addChild(ring)
        ring.run(.sequence([.group([.scale(to: 3.4, duration: 0.45), .fadeOut(withDuration: 0.45)]), .removeFromParent()]))
        for _ in 0..<16 {
            let n = SKSpriteNode(texture: Tex.soft)
            let s = CGFloat.random(in: 3...8)
            n.size = CGSize(width: s, height: s)
            n.position = p
            fxLayer.addChild(n)
            let a = CGFloat.random(in: 0...(2 * .pi))
            let d = CGFloat.random(in: 18...55)
            n.run(.sequence([
                .group([.moveBy(x: cos(a) * d, y: sin(a) * d, duration: 0.35),
                        .fadeOut(withDuration: 0.6)]),
                .removeFromParent(),
            ]))
            n.run(.sequence([.wait(forDuration: 0.3), .moveBy(x: 0, y: -25, duration: 0.3)]))
        }
    }

    func puff(at p: CGPoint, count: Int) {
        for _ in 0..<count {
            let n = SKSpriteNode(texture: Tex.soft)
            let s = CGFloat.random(in: 4...9)
            n.size = CGSize(width: s, height: s)
            n.position = p
            fxLayer.addChild(n)
            n.run(.sequence([
                .group([.moveBy(x: CGFloat.random(in: -45...45), y: CGFloat.random(in: 8...60), duration: 0.5),
                        .fadeOut(withDuration: 0.5)]),
                .removeFromParent(),
            ]))
        }
    }

    func sparkleBurst(at p: CGPoint, count: Int) {
        for _ in 0..<count {
            let n = SKSpriteNode(texture: Tex.sparkle)
            let s = CGFloat.random(in: 7...14)
            n.size = CGSize(width: s, height: s)
            n.position = p
            n.alpha = 0.95
            fxLayer.addChild(n)
            let a = CGFloat.random(in: 0...(2 * .pi))
            let d = CGFloat.random(in: 24...68)
            n.run(.sequence([
                .group([
                    .moveBy(x: cos(a) * d, y: sin(a) * d + 12, duration: 0.55),
                    .rotate(byAngle: CGFloat.random(in: -1.5...1.5), duration: 0.55),
                    .fadeOut(withDuration: 0.55),
                ]),
                .removeFromParent(),
            ]))
        }
    }

    private func speak(_ b: SnowBody) {
        if b.role == .head {
            say(SnowScene.phrases.randomElement()!, above: b)
        } else {
            say(["I'm just a snowball", "Stack 3 snowballs together!", "Roll me in the snow!"].randomElement()!, above: b)
        }
        b.wobble()
    }

    func say(_ text: String, above b: SnowBody) {
        let hatExtra: CGFloat = b.hatNode != nil ? b.r * 0.7 : 0
        say(text, at: CGPoint(x: b.p.x, y: b.p.y + b.r + hatExtra + 26))
    }

    func say(_ text: String, at p: CGPoint) {
        let label = SKLabelNode(text: text)
        label.fontName = "HelveticaNeue-Medium"
        label.fontSize = 14
        label.fontColor = NSColor(calibratedWhite: 0.12, alpha: 1)
        label.verticalAlignmentMode = .center
        let w = label.frame.width + 22
        let bg = SKShapeNode(rect: CGRect(x: -w / 2, y: -14, width: w, height: 28), cornerRadius: 12)
        bg.fillColor = NSColor(calibratedWhite: 1, alpha: 0.95)
        bg.strokeColor = NSColor(calibratedRed: 0.6, green: 0.72, blue: 0.9, alpha: 1)
        bg.lineWidth = 1.5
        let bubble = SKNode()
        bubble.addChild(bg)
        bubble.addChild(label)
        bubble.position = CGPoint(x: max(w / 2 + 6, min(size.width - w / 2 - 6, p.x)), y: min(size.height - 30, p.y))
        bubble.setScale(0.2)
        bubble.zPosition = 10
        fxLayer.addChild(bubble)
        bubble.run(.sequence([
            .scale(to: 1, duration: 0.15),
            .wait(forDuration: 2.4),
            .fadeOut(withDuration: 0.4),
            .removeFromParent(),
        ]))
    }
}
