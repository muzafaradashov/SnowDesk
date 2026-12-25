import AppKit
import SpriteKit

final class ChristmasTree {
    private static let texture: SKTexture = {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        guard let url = bundle.url(forResource: "Fir", withExtension: "png"),
              let image = NSImage(contentsOf: url) else {
            return SKTexture(imageNamed: "Fir")
        }
        let texture = SKTexture(image: image)
        texture.filteringMode = .linear
        texture.usesMipmaps = true
        return texture
    }()

    static func sprite(height: CGFloat) -> SKSpriteNode {
        let sprite = SKSpriteNode(texture: texture)
        sprite.anchorPoint = CGPoint(x: 0.5, y: 0)
        sprite.size = CGSize(width: height * 2 / 3, height: height)
        return sprite
    }

    let node = ChristmasTree.sprite(height: 156)

    init() {
        node.zPosition = 3.5
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        // Light positions in the source artwork, measured from its upper left corner.
        let lights: [CGPoint] = [
            .init(x: 511, y: 62), .init(x: 545, y: 290), .init(x: 434, y: 382),
            .init(x: 596, y: 514), .init(x: 556, y: 733), .init(x: 322, y: 914),
            .init(x: 768, y: 1060), .init(x: 296, y: 1116), .init(x: 530, y: 1321),
        ]
        for (index, light) in lights.enumerated() {
            let glow = SKSpriteNode(texture: Tex.soft)
            let diameter: CGFloat = index == 0 ? 15 : 7
            glow.size = CGSize(width: diameter, height: diameter)
            glow.position = CGPoint(x: (light.x / 1024 - 0.5) * node.size.width,
                                    y: (1 - light.y / 1536) * node.size.height)
            glow.color = NSColor(calibratedRed: 1, green: 0.78, blue: 0.34, alpha: 1)
            glow.colorBlendFactor = 1
            glow.blendMode = .add
            glow.alpha = 0.1
            glow.run(.sequence([
                .wait(forDuration: Double(index % 5) * 0.37),
                .repeatForever(.sequence([.fadeAlpha(to: 0.75, duration: 1.1),
                                          .fadeAlpha(to: 0.1, duration: 1.5)])),
            ]))
            node.addChild(glow)
        }
    }
}

/// Planted trees are editable only while the planting tools are open.
final class TreeGarden {
    private struct Placement: Codable {
        let x: CGFloat
        let y: CGFloat
        let height: CGFloat
        let mirrored: Bool
    }

    static let heights: [CGFloat] = [52, 80, 112]
    let node = SKNode()
    private let area: CGRect
    private let defaults: UserDefaults
    private let key: String
    private var trees: [SKSpriteNode] = []
    private let preview = ChristmasTree.sprite(height: heights[1])
    private var dragged: SKSpriteNode?
    private var offset = CGPoint.zero
    private(set) var isEditing = false
    var toolsFrame = CGRect.zero
    var sizeIndex = 1 {
        didSet {
            let height = Self.heights[sizeIndex]
            preview.size = CGSize(width: height * 2 / 3, height: height)
        }
    }

    init(displayID: UInt32, area: CGRect, defaults: UserDefaults = .standard) {
        self.area = area
        self.defaults = defaults
        key = "plantedTrees.\(displayID)"
        node.zPosition = -1
        preview.alpha = 0.63
        preview.zPosition = 2
        preview.isHidden = true
        node.addChild(preview)
        guard let data = defaults.data(forKey: key),
              let saved = try? JSONDecoder().decode([Placement].self, from: data) else { return }
        for item in saved where Self.heights.contains(item.height) {
            let base = CGPoint(x: area.minX + item.x * area.width, y: area.minY + item.y * area.height)
            addTree(at: base, height: item.height, mirrored: item.mirrored)
        }
    }

    private func save() {
        let placements = trees.map { tree in
            Placement(x: (tree.position.x - area.minX) / max(1, area.width),
                      y: (tree.position.y - area.minY) / max(1, area.height),
                      height: tree.size.height, mirrored: tree.xScale < 0)
        }
        if let data = try? JSONEncoder().encode(placements) { defaults.set(data, forKey: key) }
    }

    private func clampedBase(_ base: CGPoint, height: CGFloat) -> CGPoint {
        let halfWidth = height / 3
        return CGPoint(x: max(area.minX + halfWidth, min(area.maxX - halfWidth, base.x)),
                       y: max(area.minY, min(area.maxY - height, base.y)))
    }

    private func addTree(at base: CGPoint, height: CGFloat, mirrored: Bool) {
        let tree = ChristmasTree.sprite(height: height)
        if mirrored { tree.xScale = -1 }
        tree.position = clampedBase(base, height: height)
        trees.append(tree)
        node.addChild(tree)
    }

    private func tree(at point: CGPoint) -> SKSpriteNode? {
        trees.last { tree in
            let y = (point.y - tree.position.y) / tree.size.height
            guard y >= -0.04, y <= 1 else { return false }
            // Allow clicks through the transparent corners between neighboring firs.
            let reach = max(6, tree.size.width * min(0.5, 0.56 - 0.48 * y))
            return abs(point.x - tree.position.x) <= reach
        }
    }

    func setEditing(_ enabled: Bool) {
        endDrag()
        isEditing = enabled
        preview.isHidden = true
    }

    func updatePreview(at point: CGPoint) {
        guard isEditing else { return }
        preview.isHidden = dragged != nil || !area.contains(point) || toolsFrame.contains(point) || tree(at: point) != nil
        if !preview.isHidden { preview.position = clampedBase(point, height: preview.size.height) }
    }

    func beginDrag(at point: CGPoint) {
        guard isEditing, area.contains(point), !toolsFrame.contains(point) else { return }
        preview.isHidden = true
        if let existing = tree(at: point) {
            dragged = existing
            offset = CGPoint(x: point.x - existing.position.x, y: point.y - existing.position.y)
        } else {
            addTree(at: point, height: preview.size.height, mirrored: Bool.random())
            dragged = trees.last
            offset = .zero
        }
        dragged?.zPosition = 1
    }

    func drag(to point: CGPoint) {
        guard let dragged else { return }
        let base = CGPoint(x: point.x - offset.x, y: point.y - offset.y)
        dragged.position = clampedBase(base, height: dragged.size.height)
    }

    func endDrag() {
        guard let dragged else { return }
        dragged.zPosition = 0
        self.dragged = nil
        save()
    }

    func remove(at point: CGPoint) {
        guard isEditing, dragged == nil, let tree = tree(at: point) else { return }
        trees.removeAll { $0 === tree }
        tree.removeFromParent()
        save()
    }
}
