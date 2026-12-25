import AppKit
import SpriteKit

enum SurfaceKey: Hashable {
    case ground
    case window(Int)
    case page(Int)

    var isPage: Bool {
        if case .page = self { return true }
        return false
    }
}

enum BodyRole: Equatable {
    case plain
    case head
    case torso
    case base
}

/// На чём лежит ком: ни на чём (летит), на поверхности (окно/земля) или на другом коме.
enum Support {
    case none
    case placed  // Resting at a freely chosen point on the screen.
    case surface(SurfaceKey, CGFloat)   // смещение по x от левого края поверхности
    case body(SnowBody, CGFloat)        // смещение по x от центра нижнего кома
}

/// Снежный ком. Три кома друг на друге образуют снеговика.
final class SnowBody {
    let node = SKNode()
    private let appearance = SKNode()
    let shadowNode = SKSpriteNode(texture: Tex.shadow)
    let contactShadow = SKSpriteNode(texture: Tex.shadow)
    let ball = SKSpriteNode(texture: Tex.ball)
    let dustNode = SKSpriteNode(texture: Tex.dustCap)
    let deco = SKNode()
    var hatNode: SKNode?
    var p: CGPoint
    var v = CGVector.zero
    var r: CGFloat {
        didSet {
            updateSizes()
            if role != .plain && abs(r - oldValue) > 0.5 { rebuildDeco() }
        }
    }
    var support: Support = .none
    var held = false {
        didSet {
            if held {
                appearance.removeAction(forKey: "stackLanding")
                appearance.position = .zero
            }
            updateShadowAppearance()
        }
    }
    private(set) var role: BodyRole = .plain
    var customization = SnowmanCustomization.bare
    /// Накопленный от снегопада лёгкий снежок сверху (0...1).
    var snowDusting: CGFloat = 0 {
        didSet { updateDustAppearance() }
    }
    /// Фаза для плавного дыхания/покачивания готового снеговика.
    let idlePhase = CGFloat.random(in: 0...(2 * .pi))
    /// Флаг: уже отпраздновал превращение в 3-комного снеговика.
    var celebrated = false

    init(position: CGPoint, radius: CGFloat, customization: SnowmanCustomization = .bare) {
        p = position
        r = radius
        self.customization = customization

        shadowNode.zPosition = -4
        contactShadow.zPosition = -1
        contactShadow.alpha = 0
        ball.zPosition = 0
        dustNode.zPosition = 0.8
        dustNode.alpha = 0
        deco.zPosition = 1

        node.addChild(shadowNode)
        node.addChild(contactShadow)
        node.addChild(appearance)
        appearance.addChild(ball)
        appearance.addChild(dustNode)
        appearance.addChild(deco)
        node.position = position
        updateSizes()
        updateShadowAppearance()
    }

    private func updateSizes() {
        ball.size = CGSize(width: r * 2.1, height: r * 2.1)
        shadowNode.size = CGSize(width: r * 2.35, height: r * 0.95)
        shadowNode.position = CGPoint(x: 0, y: -r * 0.82)
        contactShadow.size = CGSize(width: r * 1.85, height: r * 0.72)
        contactShadow.position = CGPoint(x: 0, y: -r * 0.78)
        dustNode.size = CGSize(width: r * 2.02, height: r * 2.02)
        dustNode.position = .zero
    }

    func updateShadowAppearance() {
        if held {
            shadowNode.isHidden = false
            shadowNode.alpha = 0.35
            shadowNode.position = CGPoint(x: 4, y: -r * 1.05)
            shadowNode.setScale(0.92)
            contactShadow.alpha = 0
        } else if !isFree && below == nil {
            shadowNode.isHidden = false
            shadowNode.alpha = 0.82
            shadowNode.position = CGPoint(x: 0, y: -r * 0.82)
            shadowNode.setScale(1.0)
            contactShadow.alpha = 0
        } else if case .body = support {
            shadowNode.isHidden = true
            contactShadow.alpha = 0.55
        } else {
            shadowNode.isHidden = true
            contactShadow.alpha = 0
        }
    }

    private func updateDustAppearance() {
        let show = snowDusting > 0.02 && (role != .head || customization.hat == .none)
        dustNode.isHidden = !show
        dustNode.alpha = show ? min(0.85, snowDusting) : 0
    }

    var isFree: Bool {
        if case .none = support { return true }
        return false
    }

    var isPlaced: Bool {
        if case .placed = support { return true }
        return false
    }

    var below: SnowBody? {
        if case .body(let b, _) = support { return b }
        return nil
    }

    func setRole(_ newRole: BodyRole) {
        guard newRole != role else { return }
        role = newRole
        if newRole == .plain { celebrated = false }
        rebuildDeco()
        updateDustAppearance()
    }

    func roll(byDx dx: CGFloat) {
        guard r > 1 else { return }
        ball.zRotation -= dx / r
    }

    func settleOnStack(from previousPosition: CGPoint) {
        appearance.removeAction(forKey: "stackLanding")
        appearance.position = CGPoint(x: previousPosition.x - p.x, y: previousPosition.y - p.y)
        let contact = SKAction.move(to: .zero, duration: 0.10)
        contact.timingMode = .easeIn
        let rebound = SKAction.move(to: CGPoint(x: 0, y: min(3, r * 0.12)), duration: 0.06)
        rebound.timingMode = .easeOut
        let rest = SKAction.move(to: .zero, duration: 0.09)
        rest.timingMode = .easeInEaseOut
        appearance.run(.sequence([contact, rebound, rest]), withKey: "stackLanding")
    }

    func revealDecorations(after delay: TimeInterval) {
        deco.removeAction(forKey: "decorationReveal")
        deco.alpha = 0
        let appear = SKAction.fadeIn(withDuration: 0.13)
        appear.timingMode = .easeOut
        deco.run(.sequence([.wait(forDuration: delay), appear]), withKey: "decorationReveal")
    }

    func squash(intensity: CGFloat = 1.0) {
        let k = min(0.16, 0.06 + intensity * 0.08)
        ball.removeAction(forKey: "squash")
        ball.run(.sequence([
            .scaleX(to: 1 + k, y: 1 - k * 1.15, duration: 0.06),
            .scaleX(to: 1 - k * 0.35, y: 1 + k * 0.4, duration: 0.09),
            .scaleX(to: 1.0, y: 1.0, duration: 0.11),
        ]), withKey: "squash")
    }

    func wobble() {
        node.removeAction(forKey: "wobble")
        node.run(.sequence([
            .rotate(toAngle: 0.14, duration: 0.07),
            .rotate(toAngle: -0.10, duration: 0.10),
            .rotate(toAngle: 0.04, duration: 0.08),
            .rotate(toAngle: 0, duration: 0.08),
        ]), withKey: "wobble")
    }

    func updateIdle(time: CGFloat) {
        guard !held, role != .plain, node.action(forKey: "wobble") == nil else { return }
        let amp: CGFloat = role == .head ? 0.022 : (role == .torso ? 0.012 : 0.004)
        node.zRotation = sin(time * 1.45 + idlePhase) * amp
    }

    /// Сбивает шапку снежком. Возвращает true, если шапка была.
    func knockHat(into layer: SKNode, direction: CGFloat) -> Bool {
        guard role == .head, let h = hatNode else { return false }
        h.move(toParent: layer)
        hatNode = nil
        customization.hat = .none
        updateDustAppearance()
        h.run(.sequence([
            .group([.moveBy(x: direction * 70, y: 90, duration: 0.35),
                    .rotate(byAngle: -direction * 2.5, duration: 0.35)]),
            .group([.moveBy(x: direction * 60, y: -500, duration: 1.0),
                    .rotate(byAngle: -direction * 3, duration: 1.0),
                    .fadeOut(withDuration: 1.0)]),
            .removeFromParent(),
        ]))
        return true
    }

    // MARK: - Украшения

    func rebuildDeco() {
        deco.removeAllChildren()
        hatNode = nil

        let R = r
        let c = customization

        switch role {
        case .plain:
            break

        case .head:
            if let eyes = SnowmanArt.makeEyes(c.eyes, radius: R) {
                deco.addChild(eyes)
            }
            if let nose = SnowmanArt.makeNose(c.nose, dir: c.noseDir, radius: R) {
                nose.zPosition = 0.6
                deco.addChild(nose)
            }
            if let scarf = SnowmanArt.makeScarf(c.scarf, color: c.scarfColor, dir: c.noseDir, radius: R) {
                deco.addChild(scarf)
            }
            if let hat = SnowmanArt.makeHat(c.hat, color: c.hatColor, radius: R) {
                hat.zRotation = c.noseDir * -0.06
                deco.addChild(hat)
                hatNode = hat
            }

        case .torso:
            if let arms = SnowmanArt.makeArms(c.arms, radius: R, accent: c.scarfColor) {
                deco.addChild(arms)
            }
            if let btns = SnowmanArt.makeButtons(c.buttons, ys: [0.40, 0.04, -0.32], radius: R, accent: c.scarfColor) {
                deco.addChild(btns)
            }

        case .base:
            if let btns = SnowmanArt.makeButtons(c.buttons, ys: [0.35, -0.05], radius: R, accent: c.scarfColor) {
                deco.addChild(btns)
            }
        }

        updateDustAppearance()
    }
}
