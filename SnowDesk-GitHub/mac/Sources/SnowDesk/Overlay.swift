import AppKit
import SpriteKit

/// Transparent fullscreen overlay window above regular windows.
final class OverlayWindow: NSPanel {
    init(screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        setFrame(screen.frame, display: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class TreeTools: NSVisualEffectView {
    private let garden: TreeGarden
    private let finish: () -> Void

    init(garden: TreeGarden, finish: @escaping () -> Void) {
        self.garden = garden
        self.finish = finish
        super.init(frame: .zero)
        material = .hudWindow
        state = .active
        blendingMode = .withinWindow
        appearance = NSAppearance(named: .darkAqua)
        wantsLayer = true
        layer?.cornerRadius = 13
        layer?.masksToBounds = true
        let help = NSTextField(labelWithString: "Click to plant  ·  Drag to move  ·  Right-click to remove")
        help.font = .systemFont(ofSize: 12, weight: .medium)
        help.textColor = .white
        let sizes = NSSegmentedControl(labels: ["Tiny", "Small", "Medium"], trackingMode: .selectOne,
                                       target: self, action: #selector(chooseSize(_:)))
        sizes.selectedSegment = garden.sizeIndex
        let done = NSButton(title: "Done", target: self, action: #selector(donePlanting))
        done.bezelStyle = .rounded
        done.bezelColor = .systemGreen
        let stack = NSStackView(views: [help, sizes, done])
        stack.spacing = 12
        stack.alignment = .centerY
        let contentSize = stack.fittingSize
        stack.frame = CGRect(origin: CGPoint(x: 14, y: 8), size: contentSize)
        addSubview(stack)
        setFrameSize(CGSize(width: contentSize.width + 28, height: contentSize.height + 16))
    }

    required init?(coder: NSCoder) { fatalError("not supported") }
    @objc private func chooseSize(_ sender: NSSegmentedControl) { garden.sizeIndex = sender.selectedSegment }
    @objc private func donePlanting() { finish() }
}

final class OverlayView: SKView {
    private var snow: SnowScene? { scene as? SnowScene }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard let snow else { return }
        if snow.garden.isEditing {
            let point = event.location(in: snow)
            if event.modifierFlags.contains(.control) {
                snow.garden.remove(at: point)
            } else {
                snow.garden.beginDrag(at: point)
            }
            return
        }
        snow.handleMouseDown(at: event.location(in: snow), modifiers: event.modifierFlags,
                             clickCount: event.clickCount, timestamp: event.timestamp)
    }
    override func mouseDragged(with event: NSEvent) {
        guard let snow else { return }
        if snow.garden.isEditing { snow.garden.drag(to: event.location(in: snow)); return }
        snow.handleMouseDragged(to: event.location(in: snow), timestamp: event.timestamp)
    }
    override func mouseUp(with event: NSEvent) {
        guard let snow else { return }
        if snow.garden.isEditing { snow.garden.endDrag(); return }
        snow.handleMouseUp(at: event.location(in: snow), timestamp: event.timestamp)
    }
    override func rightMouseDown(with event: NSEvent) {
        guard let snow else { return }
        if snow.garden.isEditing { snow.garden.remove(at: event.location(in: snow)); return }
        snow.handleRightMouseDown(at: event.location(in: snow))
    }
}

final class Overlay {
    let window: OverlayWindow
    let view: OverlayView
    let scene: SnowScene
    private(set) var isSuspended = true
    private var tools: TreeTools?

    init(screen: NSScreen) {
        window = OverlayWindow(screen: screen)
        view = OverlayView(frame: CGRect(origin: .zero, size: screen.frame.size))
        view.allowsTransparency = true
        view.preferredFramesPerSecond = 60
        view.ignoresSiblingOrder = false
        scene = SnowScene(screen: screen)
        scene.onMouseCaptureChanged = { [weak window = window] capture in
            window?.ignoresMouseEvents = !capture
        }
        window.contentView = view
        view.presentScene(scene)
        view.isPaused = true
    }

    func setPlanting(_ enabled: Bool, finish: @escaping () -> Void) {
        scene.cancelPointerInteraction()
        scene.garden.setEditing(enabled)
        tools?.removeFromSuperview()
        tools = nil
        guard enabled else { return }
        let bar = TreeTools(garden: scene.garden, finish: finish)
        let origin = CGPoint(x: (view.bounds.width - bar.frame.width) / 2,
                             y: view.bounds.height - (window.screen?.safeAreaInsets.top ?? 0) - 54 - bar.frame.height)
        let corner = CGPoint(x: origin.x, y: view.isFlipped ? origin.y + bar.frame.height : origin.y)
        bar.setFrameOrigin(view.convert(corner, from: scene))
        scene.garden.toolsFrame = CGRect(origin: origin, size: bar.frame.size)
        view.addSubview(bar)
        tools = bar
        window.ignoresMouseEvents = false
    }

    func setSuspended(_ suspended: Bool) {
        guard suspended != isSuspended else { return }
        isSuspended = suspended
        view.isPaused = suspended
        if suspended {
            scene.garden.endDrag()
            scene.cancelPointerInteraction()
            window.orderOut(nil)
        } else {
            if scene.garden.isEditing { window.ignoresMouseEvents = false }
            window.orderFrontRegardless()
        }
    }

    func close() {
        scene.garden.endDrag()
        scene.flushSavedState(immediate: true)
        view.presentScene(nil)
        window.orderOut(nil)
        window.close()
    }
}
