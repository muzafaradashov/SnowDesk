import AppKit
import SpriteKit

/// Все текстуры рисуются кодом с высоким разрешением для Retina.
enum Tex {
    static let soft: SKTexture = make(64) { ctx, s in
        let c = CGPoint(x: s / 2, y: s / 2)
        let colors = [CGColor(red: 1, green: 1, blue: 1, alpha: 1),
                      CGColor(red: 1, green: 1, blue: 1, alpha: 0.6),
                      CGColor(red: 1, green: 1, blue: 1, alpha: 0)] as CFArray
        let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.35, 1])!
        ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: s / 2, options: [])
    }

    static let crystal: SKTexture = make(64) { ctx, s in
        let c = CGPoint(x: s / 2, y: s / 2)
        ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.setLineWidth(s * 0.055)
        ctx.setLineCap(.round)
        let arm = s * 0.44
        for k in 0..<6 {
            let a = CGFloat(k) * .pi / 3
            let dir = CGPoint(x: cos(a), y: sin(a))
            ctx.move(to: c)
            ctx.addLine(to: CGPoint(x: c.x + dir.x * arm, y: c.y + dir.y * arm))
            for f: CGFloat in [0.45, 0.7] {
                let base = CGPoint(x: c.x + dir.x * arm * f, y: c.y + dir.y * arm * f)
                for side: CGFloat in [-1, 1] {
                    let b = a + side * .pi / 4
                    let len = arm * (f == 0.45 ? 0.32 : 0.22)
                    ctx.move(to: base)
                    ctx.addLine(to: CGPoint(x: base.x + cos(b) * len, y: base.y + sin(b) * len))
                }
            }
        }
        ctx.strokePath()
    }

    /// Реалистичная текстура снежного кома с 3D-светотенью и мелкими кристалликами снега.
    static let ball: SKTexture = make(256) { ctx, s in
        let rect = CGRect(x: 4, y: 4, width: s - 8, height: s - 8)
        let c = CGPoint(x: s / 2, y: s / 2)
        let radius = (s - 8) / 2
        ctx.saveGState()
        ctx.addEllipse(in: rect)
        ctx.clip()

        // Основной объёмный градиент (тёплый белый блик сверху слева, ледяной голубой в тени)
        let colors = [
            CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1),
            CGColor(red: 0.96, green: 0.98, blue: 1.0, alpha: 1),
            CGColor(red: 0.87, green: 0.92, blue: 0.98, alpha: 1),
            CGColor(red: 0.72, green: 0.81, blue: 0.93, alpha: 1),
        ] as CFArray
        let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.36, 0.74, 1])!
        ctx.drawRadialGradient(g, startCenter: CGPoint(x: s * 0.36, y: s * 0.66), startRadius: 0,
                               endCenter: c, endRadius: radius * 1.04,
                               options: [.drawsAfterEndLocation])

        // Мягкий отражённый свет снизу (rebound light от сугроба)
        let bounceColors = [
            CGColor(red: 0.96, green: 0.99, blue: 1.0, alpha: 0.45),
            CGColor(red: 0.96, green: 0.99, blue: 1.0, alpha: 0.0),
        ] as CFArray
        let bounce = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: bounceColors, locations: [0, 1])!
        ctx.drawRadialGradient(bounce, startCenter: CGPoint(x: s * 0.52, y: s * 0.14), startRadius: 0,
                               endCenter: CGPoint(x: s * 0.52, y: s * 0.14), endRadius: radius * 0.45,
                               options: [])

        // Детерминированная зернистость утрамбованного снега и редкие искры
        var seed: UInt64 = 0x5EED1234
        func nextRand() -> CGFloat {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return CGFloat((seed >> 33) & 0xFFFF) / 65535.0
        }
        for _ in 0..<180 {
            let angle = nextRand() * 2 * .pi
            let dist = sqrt(nextRand()) * radius * 0.92
            let px = c.x + cos(angle) * dist
            let py = c.y + sin(angle) * dist
            let pr = 1.6 + nextRand() * 5.2
            let bright = nextRand() > 0.45
            ctx.setFillColor(bright
                ? CGColor(red: 1, green: 1, blue: 1, alpha: 0.28 + nextRand() * 0.22)
                : CGColor(red: 0.75, green: 0.84, blue: 0.96, alpha: 0.16 + nextRand() * 0.14))
            ctx.fillEllipse(in: CGRect(x: px - pr, y: py - pr, width: pr * 2, height: pr * 2))
        }
        // Крошечные ледяные блики
        for _ in 0..<26 {
            let angle = nextRand() * 2 * .pi
            let dist = sqrt(nextRand()) * radius * 0.78
            let px = c.x + cos(angle) * dist
            let py = c.y + sin(angle) * dist
            let pr = 1.1 + nextRand() * 1.4
            ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.75))
            ctx.fillEllipse(in: CGRect(x: px - pr, y: py - pr, width: pr * 2, height: pr * 2))
        }

        ctx.restoreGState()
        ctx.setStrokeColor(CGColor(red: 0.66, green: 0.77, blue: 0.91, alpha: 0.78))
        ctx.setLineWidth(2.4)
        ctx.strokeEllipse(in: rect)
    }

    /// Мягкая эллиптическая тень под комом и между частями снеговика.
    static let shadow: SKTexture = make(128) { ctx, s in
        ctx.saveGState()
        ctx.translateBy(x: s / 2, y: s / 2)
        ctx.scaleBy(x: 1.0, y: 0.42)
        let colors = [
            CGColor(red: 0.06, green: 0.14, blue: 0.28, alpha: 0.38),
            CGColor(red: 0.08, green: 0.17, blue: 0.32, alpha: 0.16),
            CGColor(red: 0.10, green: 0.20, blue: 0.35, alpha: 0.0),
        ] as CFArray
        let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.55, 1])!
        ctx.drawRadialGradient(g, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: s * 0.48, options: [])
        ctx.restoreGState()
    }

    /// Четырёхлучевая снежная искорка для эффектов.
    static let sparkle: SKTexture = make(64) { ctx, s in
        let c = s / 2
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.95))
        let path = CGMutablePath()
        let outer = s * 0.46
        let inner = s * 0.09
        path.move(to: CGPoint(x: c, y: c + outer))
        path.addQuadCurve(to: CGPoint(x: c + outer, y: c), control: CGPoint(x: c + inner, y: c + inner))
        path.addQuadCurve(to: CGPoint(x: c, y: c - outer), control: CGPoint(x: c + inner, y: c - inner))
        path.addQuadCurve(to: CGPoint(x: c - outer, y: c), control: CGPoint(x: c - inner, y: c - inner))
        path.addQuadCurve(to: CGPoint(x: c, y: c + outer), control: CGPoint(x: c - inner, y: c + inner))
        path.closeSubpath()
        ctx.addPath(path)
        ctx.fillPath()
    }

    /// Лёгкая шапочка свежего снега от снегопада на голове/плечах.
    static let dustCap: SKTexture = make(128) { ctx, s in
        let path = CGMutablePath()
        path.addArc(center: CGPoint(x: s / 2, y: s / 2), radius: s * 0.45, startAngle: 0.18 * .pi, endAngle: 0.82 * .pi, clockwise: false)
        path.addQuadCurve(to: CGPoint(x: s / 2 + cos(0.18 * .pi) * s * 0.45, y: s / 2 + sin(0.18 * .pi) * s * 0.45),
                          control: CGPoint(x: s / 2, y: s * 0.62))
        path.closeSubpath()
        ctx.addPath(path)
        ctx.clip()
        let colors = [
            CGColor(red: 1, green: 1, blue: 1, alpha: 0.95),
            CGColor(red: 0.95, green: 0.98, blue: 1, alpha: 0.0),
        ] as CFArray
        let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!
        ctx.drawLinearGradient(g, start: CGPoint(x: s / 2, y: s * 0.95), end: CGPoint(x: s / 2, y: s * 0.58), options: [])
    }

    static let splat: SKTexture = make(128) { ctx, s in
        ctx.setFillColor(CGColor(red: 0.98, green: 0.99, blue: 1, alpha: 0.95))
        let c = CGPoint(x: s / 2, y: s / 2)
        ctx.fillEllipse(in: CGRect(x: c.x - s * 0.22, y: c.y - s * 0.2, width: s * 0.44, height: s * 0.4))
        for k in 0..<9 {
            let a = CGFloat(k) / 9 * 2 * .pi + CGFloat(k % 3) * 0.3
            let dist = s * (0.2 + CGFloat((k * 7) % 5) * 0.045)
            let r = s * (0.05 + CGFloat((k * 3) % 4) * 0.025)
            let p = CGPoint(x: c.x + cos(a) * dist, y: c.y + sin(a) * dist)
            ctx.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
        }
    }

    private static func make(_ size: CGFloat, _ draw: @escaping (CGContext, CGFloat) -> Void) -> SKTexture {
        let px = Int(size)
        guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            let img = NSImage(size: NSSize(width: size, height: size), flipped: false) { _ in
                guard let c = NSGraphicsContext.current?.cgContext else { return false }
                draw(c, size)
                return true
            }
            return SKTexture(image: img)
        }
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        draw(ctx, size)
        if let cg = ctx.makeImage() {
            let tex = SKTexture(cgImage: cg)
            tex.filteringMode = .linear
            return tex
        }
        return SKTexture()
    }
}
