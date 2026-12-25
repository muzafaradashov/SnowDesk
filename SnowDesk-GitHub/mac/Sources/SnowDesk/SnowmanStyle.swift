import AppKit
import SpriteKit

// MARK: - Кастомизируемые элементы снеговика

enum NoseStyle: Int, Codable, CaseIterable {
    case none = 0
    case classicCarrot
    case longCrooked
    case stubbyCarrot
    case berryNose

    var title: String {
        switch self {
        case .none: return "None"
        case .classicCarrot: return "Carrot"
        case .longCrooked: return "Long Carrot"
        case .stubbyCarrot: return "Stubby"
        case .berryNose: return "Berry"
        }
    }
}

enum EyeStyle: Int, Codable, CaseIterable {
    case none = 0
    case classicCoal
    case happyWink
    case buttonEyes
    case cozyGlasses

    var title: String {
        switch self {
        case .none: return "None"
        case .classicCoal: return "Coal"
        case .happyWink: return "Wink"
        case .buttonEyes: return "Buttons"
        case .cozyGlasses: return "Glasses"
        }
    }
}

enum ButtonStyle: Int, Codable, CaseIterable {
    case none = 0
    case classicCoal
    case colorfulWood
    case goldButtons
    case candyButtons

    var title: String {
        switch self {
        case .none: return "None"
        case .classicCoal: return "Coal"
        case .colorfulWood: return "Colorful"
        case .goldButtons: return "Gold"
        case .candyButtons: return "Candy"
        }
    }
}

enum ArmStyle: Int, Codable, CaseIterable {
    case none = 0
    case classicTwigs
    case berryTwigs
    case mittenArms

    var title: String {
        switch self {
        case .none: return "None"
        case .classicTwigs: return "Twigs"
        case .berryTwigs: return "Berry Twigs"
        case .mittenArms: return "Mittens"
        }
    }
}

enum HatStyle: Int, Codable, CaseIterable {
    case none = 0
    case topHat
    case pomBeanie
    case bucket
    case santaHat
    case ushanka

    var title: String {
        switch self {
        case .none: return "None"
        case .topHat: return "Top Hat"
        case .pomBeanie: return "Beanie"
        case .bucket: return "Bucket"
        case .santaHat: return "Santa Hat"
        case .ushanka: return "Ushanka"
        }
    }
}

enum ScarfStyle: Int, Codable, CaseIterable {
    case none = 0
    case classicStriped
    case cozySolid
    case polkaDot
    case bowtie

    var title: String {
        switch self {
        case .none: return "None"
        case .classicStriped: return "Striped"
        case .cozySolid: return "Knit"
        case .polkaDot: return "Polka Dot"
        case .bowtie: return "Bowtie"
        }
    }
}

enum AccessoryPalette {
    static let colors: [NSColor] = [
        NSColor(calibratedRed: 0.86, green: 0.16, blue: 0.22, alpha: 1), // Алый
        NSColor(calibratedRed: 0.15, green: 0.56, blue: 0.32, alpha: 1), // Еловый
        NSColor(calibratedRed: 0.20, green: 0.44, blue: 0.88, alpha: 1), // Зимний синий
        NSColor(calibratedRed: 0.94, green: 0.58, blue: 0.12, alpha: 1), // Янтарный
        NSColor(calibratedRed: 0.56, green: 0.28, blue: 0.78, alpha: 1), // Сливовый
        NSColor(calibratedRed: 0.92, green: 0.38, blue: 0.62, alpha: 1), // Ягодный
    ]

    static func color(at index: Int) -> NSColor {
        let safe = ((index % colors.count) + colors.count) % colors.count
        return colors[safe]
    }
}

struct SnowmanCustomization: Codable, Equatable {
    var nose: NoseStyle = .none
    var noseDir: CGFloat = 1
    var eyes: EyeStyle = .none
    var buttons: ButtonStyle = .none
    var arms: ArmStyle = .none
    var hat: HatStyle = .none
    var hatColorIndex: Int = 0
    var scarf: ScarfStyle = .none
    var scarfColorIndex: Int = 0

    static let bare = SnowmanCustomization()
    static let classic = SnowmanCustomization(
        nose: .classicCarrot, eyes: .classicCoal, buttons: .classicCoal,
        arms: .classicTwigs, scarf: .classicStriped
    )

    static func random() -> SnowmanCustomization {
        let hatChoices: [HatStyle] = [.topHat, .pomBeanie, .bucket, .santaHat, .ushanka]
        let scarfChoices: [ScarfStyle] = [.classicStriped, .cozySolid, .polkaDot, .bowtie]
        let noseChoices: [NoseStyle] = [.classicCarrot, .longCrooked, .stubbyCarrot, .berryNose]
        let eyeChoices: [EyeStyle] = [.classicCoal, .happyWink, .buttonEyes, .cozyGlasses]
        let buttonChoices: [ButtonStyle] = [.classicCoal, .colorfulWood, .goldButtons, .candyButtons]
        let armChoices: [ArmStyle] = [.classicTwigs, .berryTwigs, .mittenArms]
        let c = Int.random(in: 0..<AccessoryPalette.colors.count)
        return SnowmanCustomization(
            nose: noseChoices.randomElement()!,
            noseDir: Bool.random() ? 1 : -1,
            eyes: eyeChoices.randomElement()!,
            buttons: buttonChoices.randomElement()!,
            arms: armChoices.randomElement()!,
            hat: Bool.random() ? hatChoices.randomElement()! : hatChoices.randomElement()!,
            hatColorIndex: Bool.random() ? c : Int.random(in: 0..<AccessoryPalette.colors.count),
            scarf: scarfChoices.randomElement()!,
            scarfColorIndex: c
        )
    }

    var isEmpty: Bool {
        nose == .none && eyes == .none && buttons == .none && arms == .none && hat == .none && scarf == .none
    }

    var hatColor: NSColor { AccessoryPalette.color(at: hatColorIndex) }
    var scarfColor: NSColor { AccessoryPalette.color(at: scarfColorIndex) }
}

// MARK: - Единый рендерер украшений (используется и на снеговике, и в палитре)

enum SnowmanArt {
    static let coalColor = NSColor(calibratedWhite: 0.11, alpha: 1)
    static let stickColor = NSColor(calibratedRed: 0.40, green: 0.25, blue: 0.14, alpha: 1)
    static let stickHighlight = NSColor(calibratedRed: 0.55, green: 0.37, blue: 0.22, alpha: 1)

    static func circle(_ x: CGFloat, _ y: CGFloat, _ rad: CGFloat, _ color: NSColor, stroke: NSColor = .clear, width: CGFloat = 0) -> SKShapeNode {
        let n = SKShapeNode(circleOfRadius: max(0.8, rad))
        n.position = CGPoint(x: x, y: y)
        n.fillColor = color
        n.strokeColor = stroke
        n.lineWidth = width
        return n
    }

    static func shape(_ path: CGPath, fill: NSColor, stroke: NSColor = .clear, width: CGFloat = 0) -> SKShapeNode {
        let n = SKShapeNode(path: path)
        n.fillColor = fill
        n.strokeColor = stroke
        n.lineWidth = width
        return n
    }

    // MARK: Глаза и улыбка

    static func makeEyes(_ style: EyeStyle, radius R: CGFloat) -> SKNode? {
        guard style != .none else { return nil }
        let g = SKNode()

        // Лёгкий румянец
        let blushColor = NSColor(calibratedRed: 1, green: 0.52, blue: 0.62, alpha: 0.34)
        g.addChild(circle(-0.50 * R, -0.06 * R, 0.13 * R, blushColor))
        g.addChild(circle(0.50 * R, -0.06 * R, 0.13 * R, blushColor))

        switch style {
        case .none:
            break
        case .classicCoal:
            for side: CGFloat in [-1, 1] {
                g.addChild(circle(side * 0.30 * R, 0.22 * R, 0.105 * R, coalColor))
                g.addChild(circle(side * 0.30 * R + 0.03 * R, 0.255 * R, 0.032 * R, .white))
            }
            addSmile(to: g, radius: R)

        case .happyWink:
            // Левый глаз — озорная дуга, правый — блестящий уголёк
            let wink = CGMutablePath()
            wink.addArc(center: CGPoint(x: -0.30 * R, y: 0.18 * R), radius: 0.12 * R,
                        startAngle: 0.15 * .pi, endAngle: 0.85 * .pi, clockwise: false)
            let wn = shape(wink, fill: .clear, stroke: coalColor, width: max(1.5, 0.065 * R))
            wn.lineCap = .round
            g.addChild(wn)
            g.addChild(circle(0.30 * R, 0.22 * R, 0.11 * R, coalColor))
            g.addChild(circle(0.33 * R, 0.26 * R, 0.035 * R, .white))
            addSmile(to: g, radius: R)

        case .buttonEyes:
            let rim = NSColor(calibratedRed: 0.15, green: 0.25, blue: 0.45, alpha: 1)
            let fill = NSColor(calibratedRed: 0.25, green: 0.45, blue: 0.78, alpha: 1)
            for side: CGFloat in [-1, 1] {
                let cx = side * 0.31 * R, cy = 0.22 * R
                g.addChild(circle(cx, cy, 0.13 * R, fill, stroke: rim, width: max(1, 0.03 * R)))
                g.addChild(circle(cx - 0.04 * R, cy + 0.02 * R, 0.024 * R, .white))
                g.addChild(circle(cx + 0.04 * R, cy - 0.02 * R, 0.024 * R, .white))
            }
            addSmile(to: g, radius: R)

        case .cozyGlasses:
            for side: CGFloat in [-1, 1] {
                g.addChild(circle(side * 0.30 * R, 0.22 * R, 0.085 * R, coalColor))
                g.addChild(circle(side * 0.30 * R + 0.025 * R, 0.245 * R, 0.025 * R, .white))
                let frame = circle(side * 0.30 * R, 0.22 * R, 0.175 * R,
                                   NSColor(calibratedRed: 0.75, green: 0.90, blue: 1, alpha: 0.25),
                                   stroke: NSColor(calibratedRed: 0.25, green: 0.18, blue: 0.12, alpha: 1),
                                   width: max(1.4, 0.045 * R))
                g.addChild(frame)
            }
            let bridge = CGMutablePath()
            bridge.move(to: CGPoint(x: -0.12 * R, y: 0.23 * R))
            bridge.addLine(to: CGPoint(x: 0.12 * R, y: 0.23 * R))
            g.addChild(shape(bridge, fill: .clear,
                             stroke: NSColor(calibratedRed: 0.25, green: 0.18, blue: 0.12, alpha: 1),
                             width: max(1.4, 0.045 * R)))
            addSmile(to: g, radius: R)
        }
        return g
    }

    private static func addSmile(to node: SKNode, radius R: CGFloat) {
        for k in 0..<5 {
            let a = CGFloat.pi * (1.22 + 0.14 * CGFloat(k))
            node.addChild(circle(0.44 * R * cos(a), -0.03 * R + 0.44 * R * sin(a), 0.048 * R, coalColor))
        }
    }

    // MARK: Нос-морковка

    static func makeNose(_ style: NoseStyle, dir: CGFloat, radius R: CGFloat) -> SKNode? {
        guard style != .none else { return nil }
        let g = SKNode()
        let orange = NSColor(calibratedRed: 1, green: 0.54, blue: 0.10, alpha: 1)
        let stroke = NSColor(calibratedRed: 0.82, green: 0.36, blue: 0.04, alpha: 1)

        switch style {
        case .none:
            break
        case .classicCarrot:
            let p = CGMutablePath()
            p.move(to: CGPoint(x: 0, y: 0.11 * R))
            p.addLine(to: CGPoint(x: 0, y: -0.09 * R))
            p.addLine(to: CGPoint(x: dir * 0.82 * R, y: -0.02 * R))
            p.closeSubpath()
            g.addChild(shape(p, fill: orange, stroke: stroke, width: 1))
            // лёгкие полоски на морковке
            let ridge = CGMutablePath()
            ridge.move(to: CGPoint(x: dir * 0.25 * R, y: 0.05 * R))
            ridge.addLine(to: CGPoint(x: dir * 0.24 * R, y: -0.03 * R))
            ridge.move(to: CGPoint(x: dir * 0.48 * R, y: 0.02 * R))
            ridge.addLine(to: CGPoint(x: dir * 0.47 * R, y: -0.02 * R))
            g.addChild(shape(ridge, fill: .clear, stroke: stroke, width: max(0.8, 0.025 * R)))

        case .longCrooked:
            let p = CGMutablePath()
            p.move(to: CGPoint(x: 0, y: 0.12 * R))
            p.addQuadCurve(to: CGPoint(x: dir * 1.05 * R, y: 0.07 * R),
                           control: CGPoint(x: dir * 0.55 * R, y: 0.16 * R))
            p.addQuadCurve(to: CGPoint(x: 0, y: -0.09 * R),
                           control: CGPoint(x: dir * 0.50 * R, y: -0.05 * R))
            p.closeSubpath()
            g.addChild(shape(p, fill: NSColor(calibratedRed: 0.98, green: 0.48, blue: 0.08, alpha: 1), stroke: stroke, width: 1))

        case .stubbyCarrot:
            let p = CGMutablePath()
            p.move(to: CGPoint(x: 0, y: 0.13 * R))
            p.addQuadCurve(to: CGPoint(x: dir * 0.54 * R, y: 0.0),
                           control: CGPoint(x: dir * 0.46 * R, y: 0.14 * R))
            p.addQuadCurve(to: CGPoint(x: 0, y: -0.12 * R),
                           control: CGPoint(x: dir * 0.44 * R, y: -0.13 * R))
            p.closeSubpath()
            g.addChild(shape(p, fill: NSColor(calibratedRed: 1, green: 0.62, blue: 0.16, alpha: 1), stroke: stroke, width: 1))

        case .berryNose:
            let red = NSColor(calibratedRed: 0.88, green: 0.16, blue: 0.24, alpha: 1)
            let dark = NSColor(calibratedRed: 0.65, green: 0.08, blue: 0.14, alpha: 1)
            g.addChild(circle(dir * 0.05 * R, 0.01 * R, 0.17 * R, red, stroke: dark, width: 1))
            g.addChild(circle(dir * 0.01 * R, 0.06 * R, 0.05 * R, NSColor(calibratedWhite: 1, alpha: 0.75)))
        }
        return g
    }

    // MARK: Пуговицы

    static func makeButtons(_ style: ButtonStyle, ys: [CGFloat], radius R: CGFloat, accent: NSColor) -> SKNode? {
        guard style != .none else { return nil }
        let g = SKNode()
        for (idx, yFrac) in ys.enumerated() {
            let y = yFrac * R
            let rad = 0.092 * R
            switch style {
            case .none:
                break
            case .classicCoal:
                g.addChild(circle(0, y, rad, coalColor))
                g.addChild(circle(-0.025 * R, y + 0.025 * R, 0.024 * R, NSColor(calibratedWhite: 0.5, alpha: 0.55)))
            case .colorfulWood:
                let c = AccessoryPalette.color(at: idx)
                let rim = c.blended(withFraction: 0.35, of: .black) ?? c
                g.addChild(circle(0, y, rad * 1.1, c, stroke: rim, width: max(1, 0.03 * R)))
                g.addChild(circle(-0.03 * R, y, 0.022 * R, .white))
                g.addChild(circle(0.03 * R, y, 0.022 * R, .white))
            case .goldButtons:
                let gold = NSColor(calibratedRed: 0.96, green: 0.78, blue: 0.22, alpha: 1)
                let rim = NSColor(calibratedRed: 0.72, green: 0.52, blue: 0.08, alpha: 1)
                g.addChild(circle(0, y, rad * 1.1, gold, stroke: rim, width: max(1, 0.03 * R)))
                g.addChild(circle(-0.03 * R, y + 0.03 * R, 0.03 * R, NSColor(calibratedWhite: 1, alpha: 0.8)))
            case .candyButtons:
                let baseColor = idx % 2 == 0 ? accent : NSColor(calibratedRed: 0.92, green: 0.2, blue: 0.26, alpha: 1)
                g.addChild(circle(0, y, rad * 1.15, .white, stroke: baseColor, width: max(1.4, 0.05 * R)))
                g.addChild(circle(0, y, rad * 0.55, baseColor))
            }
        }
        return g
    }

    // MARK: Руки-веточки

    static func makeArms(_ style: ArmStyle, radius R: CGFloat, accent: NSColor) -> SKNode? {
        guard style != .none else { return nil }
        let g = SKNode()
        g.zPosition = -2
        for side: CGFloat in [-1, 1] {
            let arm = CGMutablePath()
            arm.move(to: CGPoint(x: side * 0.76 * R, y: 0.14 * R))
            arm.addLine(to: CGPoint(x: side * 1.72 * R, y: 0.78 * R))
            arm.move(to: CGPoint(x: side * 1.32 * R, y: 0.50 * R))
            arm.addLine(to: CGPoint(x: side * 1.44 * R, y: 0.94 * R))
            arm.move(to: CGPoint(x: side * 1.52 * R, y: 0.64 * R))
            arm.addLine(to: CGPoint(x: side * 1.88 * R, y: 0.68 * R))
            let n = shape(arm, fill: .clear, stroke: stickColor, width: max(2, 0.082 * R))
            n.lineCap = .round
            g.addChild(n)

            if style == .berryTwigs {
                let leaf = NSColor(calibratedRed: 0.18, green: 0.55, blue: 0.28, alpha: 1)
                let berry = NSColor(calibratedRed: 0.88, green: 0.14, blue: 0.2, alpha: 1)
                g.addChild(circle(side * 1.42 * R, 0.92 * R, 0.08 * R, leaf))
                g.addChild(circle(side * 1.70 * R, 0.81 * R, 0.065 * R, berry))
                g.addChild(circle(side * 1.82 * R, 0.73 * R, 0.055 * R, berry))
            } else if style == .mittenArms {
                let rim = accent.blended(withFraction: 0.3, of: .black) ?? accent
                let mitt = SKShapeNode(ellipseOf: CGSize(width: 0.38 * R, height: 0.30 * R))
                mitt.position = CGPoint(x: side * 1.76 * R, y: 0.80 * R)
                mitt.zRotation = side * 0.45
                mitt.fillColor = accent
                mitt.strokeColor = rim
                mitt.lineWidth = max(1, 0.03 * R)
                g.addChild(mitt)
                let thumb = circle(side * 1.58 * R, 0.91 * R, 0.095 * R, accent, stroke: rim, width: max(0.8, 0.025 * R))
                g.addChild(thumb)
                let cuff = SKShapeNode(rect: CGRect(x: -0.14 * R, y: -0.06 * R, width: 0.28 * R, height: 0.12 * R), cornerRadius: 0.04 * R)
                cuff.position = CGPoint(x: side * 1.62 * R, y: 0.71 * R)
                cuff.zRotation = side * 0.45
                cuff.fillColor = NSColor(calibratedWhite: 0.97, alpha: 1)
                cuff.strokeColor = .clear
                g.addChild(cuff)
            }
        }
        return g
    }

    // MARK: Шарфы

    static func makeScarf(_ style: ScarfStyle, color: NSColor, dir: CGFloat, radius R: CGFloat) -> SKNode? {
        guard style != .none else { return nil }
        let g = SKNode()
        g.zPosition = 0.5
        let darker = color.blended(withFraction: 0.3, of: .black) ?? color

        if style == .bowtie {
            for side: CGFloat in [-1, 1] {
                let wing = CGMutablePath()
                wing.move(to: CGPoint(x: 0, y: -0.84 * R))
                wing.addLine(to: CGPoint(x: side * 0.45 * R, y: -0.66 * R))
                wing.addLine(to: CGPoint(x: side * 0.45 * R, y: -1.02 * R))
                wing.closeSubpath()
                g.addChild(shape(wing, fill: color, stroke: darker, width: 1))
            }
            g.addChild(circle(0, -0.84 * R, 0.12 * R, darker))
            return g
        }

        let bandRect = CGRect(x: -0.78 * R, y: -0.98 * R, width: 1.56 * R, height: 0.28 * R)
        let band = SKShapeNode(rect: bandRect, cornerRadius: 0.11 * R)
        band.fillColor = color
        band.strokeColor = darker
        band.lineWidth = max(0.8, 0.025 * R)
        g.addChild(band)

        let tail = SKShapeNode(rect: CGRect(x: 0, y: -0.65 * R, width: 0.26 * R, height: 0.65 * R), cornerRadius: 0.08 * R)
        tail.fillColor = color
        tail.strokeColor = darker
        tail.lineWidth = max(0.8, 0.025 * R)
        tail.position = CGPoint(x: -dir * 0.36 * R, y: -0.84 * R)
        tail.zRotation = dir * 0.26
        g.addChild(tail)

        // Бахрома на конце шарфа
        for f in 0..<3 {
            let fx = (0.04 + CGFloat(f) * 0.085) * R
            let fringe = SKShapeNode(rect: CGRect(x: fx, y: -0.75 * R, width: 0.04 * R, height: 0.11 * R), cornerRadius: 0.015 * R)
            fringe.fillColor = NSColor(calibratedWhite: 0.96, alpha: 0.9)
            fringe.strokeColor = .clear
            tail.addChild(fringe)
        }

        if style == .classicStriped {
            let stripeColor = NSColor(calibratedWhite: 0.97, alpha: 0.85)
            for sx in stride(from: -0.52, through: 0.52, by: 0.34) {
                let st = SKShapeNode(rect: CGRect(x: sx * R, y: -0.98 * R, width: 0.11 * R, height: 0.28 * R), cornerRadius: 0.03 * R)
                st.fillColor = stripeColor; st.strokeColor = .clear
                g.addChild(st)
            }
            for sy in [-0.24, -0.46] as [CGFloat] {
                let st = SKShapeNode(rect: CGRect(x: 0, y: sy * R, width: 0.26 * R, height: 0.09 * R), cornerRadius: 0.02 * R)
                st.fillColor = stripeColor; st.strokeColor = .clear
                tail.addChild(st)
            }
        } else if style == .polkaDot {
            let dotColor = NSColor(calibratedWhite: 0.98, alpha: 0.88)
            for sx in stride(from: -0.55, through: 0.55, by: 0.28) {
                g.addChild(circle(sx * R, -0.84 * R, 0.055 * R, dotColor))
            }
            tail.addChild(circle(0.13 * R, -0.22 * R, 0.05 * R, dotColor))
            tail.addChild(circle(0.13 * R, -0.44 * R, 0.05 * R, dotColor))
        }
        return g
    }

    // MARK: Шапки

    static func makeHat(_ style: HatStyle, color: NSColor, radius R: CGFloat) -> SKNode? {
        guard style != .none else { return nil }
        let h = SKNode()
        h.zPosition = 1.5
        let darker = color.blended(withFraction: 0.32, of: .black) ?? color

        switch style {
        case .none:
            return nil
        case .topHat:
            let black = NSColor(calibratedWhite: 0.12, alpha: 1)
            let brim = SKShapeNode(rect: CGRect(x: -0.76 * R, y: 0.70 * R, width: 1.52 * R, height: 0.14 * R), cornerRadius: 0.06 * R)
            brim.fillColor = black; brim.strokeColor = .clear
            let crown = SKShapeNode(rect: CGRect(x: -0.46 * R, y: 0.78 * R, width: 0.92 * R, height: 0.82 * R), cornerRadius: 0.06 * R)
            crown.fillColor = black; crown.strokeColor = .clear
            let band = SKShapeNode(rect: CGRect(x: -0.46 * R, y: 0.84 * R, width: 0.92 * R, height: 0.15 * R))
            band.fillColor = color; band.strokeColor = .clear
            h.addChild(crown); h.addChild(brim); h.addChild(band)

        case .pomBeanie:
            let cap = CGMutablePath()
            cap.addArc(center: CGPoint(x: 0, y: 0.62 * R), radius: 0.74 * R, startAngle: 0, endAngle: .pi, clockwise: false)
            cap.closeSubpath()
            h.addChild(shape(cap, fill: color, stroke: darker, width: 1))
            let band = SKShapeNode(rect: CGRect(x: -0.80 * R, y: 0.50 * R, width: 1.60 * R, height: 0.24 * R), cornerRadius: 0.11 * R)
            band.fillColor = NSColor(calibratedWhite: 0.97, alpha: 1); band.strokeColor = .clear
            h.addChild(band)
            h.addChild(circle(0, 1.38 * R, 0.20 * R, NSColor(calibratedWhite: 0.98, alpha: 1)))

        case .bucket:
            let bucket = CGMutablePath()
            bucket.move(to: CGPoint(x: -0.64 * R, y: 0.65 * R))
            bucket.addLine(to: CGPoint(x: 0.64 * R, y: 0.65 * R))
            bucket.addLine(to: CGPoint(x: 0.46 * R, y: 1.32 * R))
            bucket.addLine(to: CGPoint(x: -0.46 * R, y: 1.32 * R))
            bucket.closeSubpath()
            h.addChild(shape(bucket,
                             fill: NSColor(calibratedRed: 0.56, green: 0.62, blue: 0.70, alpha: 1),
                             stroke: NSColor(calibratedRed: 0.38, green: 0.44, blue: 0.52, alpha: 1),
                             width: 1.5))
            let rim = SKShapeNode(rect: CGRect(x: -0.66 * R, y: 0.63 * R, width: 1.32 * R, height: 0.08 * R), cornerRadius: 0.03 * R)
            rim.fillColor = NSColor(calibratedRed: 0.44, green: 0.50, blue: 0.58, alpha: 1)
            rim.strokeColor = .clear
            h.addChild(rim)

        case .santaHat:
            let red = NSColor(calibratedRed: 0.86, green: 0.13, blue: 0.18, alpha: 1)
            let cone = CGMutablePath()
            cone.move(to: CGPoint(x: -0.75 * R, y: 0.64 * R))
            cone.addQuadCurve(to: CGPoint(x: 0.68 * R, y: 1.28 * R), control: CGPoint(x: -0.15 * R, y: 1.48 * R))
            cone.addQuadCurve(to: CGPoint(x: 0.75 * R, y: 0.64 * R), control: CGPoint(x: 0.82 * R, y: 0.95 * R))
            cone.closeSubpath()
            h.addChild(shape(cone, fill: red, stroke: NSColor(calibratedRed: 0.65, green: 0.08, blue: 0.12, alpha: 1), width: 1))
            let fur = SKShapeNode(rect: CGRect(x: -0.82 * R, y: 0.54 * R, width: 1.64 * R, height: 0.24 * R), cornerRadius: 0.12 * R)
            fur.fillColor = NSColor(calibratedWhite: 0.98, alpha: 1); fur.strokeColor = .clear
            h.addChild(fur)
            h.addChild(circle(0.72 * R, 1.26 * R, 0.19 * R, NSColor(calibratedWhite: 0.98, alpha: 1)))

        case .ushanka:
            let fur = NSColor(calibratedRed: 0.46, green: 0.34, blue: 0.25, alpha: 1)
            let furLight = NSColor(calibratedRed: 0.76, green: 0.68, blue: 0.60, alpha: 1)
            let crown = SKShapeNode(rect: CGRect(x: -0.74 * R, y: 0.62 * R, width: 1.48 * R, height: 0.62 * R), cornerRadius: 0.24 * R)
            crown.fillColor = color; crown.strokeColor = darker; crown.lineWidth = 1
            h.addChild(crown)
            let front = SKShapeNode(rect: CGRect(x: -0.68 * R, y: 0.62 * R, width: 1.36 * R, height: 0.34 * R), cornerRadius: 0.12 * R)
            front.fillColor = furLight; front.strokeColor = fur; front.lineWidth = 1
            h.addChild(front)
            for side: CGFloat in [-1, 1] {
                let flap = SKShapeNode(rect: CGRect(x: side > 0 ? 0.52 * R : -0.86 * R, y: 0.22 * R, width: 0.34 * R, height: 0.54 * R),
                                       cornerRadius: 0.14 * R)
                flap.fillColor = fur; flap.strokeColor = furLight; flap.lineWidth = 1
                h.addChild(flap)
            }
        }
        return h
    }
}
