import AppKit
import SpriteKit

final class GroundSnowplow {
    let node = SKNode()
    private let mound: SKShapeNode
    private let wheels: [SKNode]
    private let speed: CGFloat
    private var carriedSnow: CGFloat = 0
    private var lastClearColumn: Int?
    private(set) var isFinished = false

    var bladeX: CGFloat { node.position.x + 28 }

    init(leftEdge: CGFloat, screenWidth: CGFloat) {
        speed = min(330, max(160, screenWidth / 9))

        let snow = CGMutablePath()
        snow.move(to: .zero)
        snow.addQuadCurve(to: CGPoint(x: 14, y: 12), control: CGPoint(x: 2, y: 14))
        snow.addQuadCurve(to: CGPoint(x: 31, y: 0), control: CGPoint(x: 24, y: 8))
        snow.closeSubpath()
        mound = SnowmanArt.shape(snow, fill: NSColor(calibratedRed: 0.93, green: 0.97, blue: 1, alpha: 1),
                                stroke: NSColor(calibratedRed: 0.70, green: 0.82, blue: 0.94, alpha: 1), width: 0.7)
        mound.position = CGPoint(x: 26, y: 0)
        mound.isHidden = true

        let steel = NSColor(calibratedRed: 0.17, green: 0.29, blue: 0.42, alpha: 1)
        let paint = NSColor(calibratedRed: 0.23, green: 0.54, blue: 0.70, alpha: 1)
        let ice = NSColor(calibratedRed: 0.67, green: 0.89, blue: 0.96, alpha: 1)
        let blade = NSColor(calibratedRed: 0.97, green: 0.62, blue: 0.20, alpha: 1)

        func rounded(_ rect: CGRect, radius: CGFloat, color: NSColor) -> SKShapeNode {
            let shape = SKShapeNode(rect: rect, cornerRadius: radius)
            shape.fillColor = color
            shape.strokeColor = .clear
            return shape
        }

        wheels = [-11.0, 8.0].map { x in
            let wheel = SKNode()
            wheel.position = CGPoint(x: x, y: 5)
            wheel.addChild(SnowmanArt.circle(0, 0, 5.4, steel))
            wheel.addChild(SnowmanArt.circle(0, 0, 2.2, ice))
            wheel.addChild(SnowmanArt.circle(0, 3.6, 0.75, ice))
            wheel.addChild(SnowmanArt.circle(0, -3.6, 0.75, ice))
            return wheel
        }
        node.addChild(rounded(CGRect(x: -19, y: 5, width: 40, height: 9), radius: 4, color: steel))
        node.addChild(rounded(CGRect(x: -17, y: 11, width: 31, height: 8), radius: 3, color: paint))
        node.addChild(rounded(CGRect(x: -14, y: 17, width: 19, height: 17), radius: 4, color: paint))
        node.addChild(rounded(CGRect(x: -10, y: 21, width: 11, height: 9), radius: 2, color: ice))
        node.addChild(rounded(CGRect(x: -5, y: 34, width: 5, height: 3), radius: 1.4, color: blade))
        for wheel in wheels { node.addChild(wheel) }
        node.addChild(rounded(CGRect(x: 15, y: 7, width: 9, height: 4), radius: 2, color: steel))
        let cuttingEdge = rounded(CGRect(x: 22, y: 0, width: 7, height: 17), radius: 2.4, color: blade)
        cuttingEdge.zRotation = 0.15
        node.addChild(cuttingEdge)
        node.addChild(mound)
        node.position.x = leftEdge - 42
        node.zPosition = -0.4
        node.isHidden = true
    }

    func advance(_ dt: CGFloat, on ground: Surface, lane: ClosedRange<CGFloat>) {
        let oldBlade = bladeX
        let dx = speed * dt
        node.position.x += dx
        node.position.y = ground.top
        for wheel in wheels { wheel.zRotation -= dx / 5.4 }

        let drift = ground.drift
        let x = node.position.x
        let sampleX = max(lane.lowerBound, min(lane.upperBound - 0.5, x))
        let visible = ground.column(atX: sampleX).map { drift.visible[$0] } ?? false
        let overLeftDock = lane.lowerBound > 0 && x < lane.lowerBound + 20
        let overRightDock = lane.upperBound < ground.frame.width && x > lane.upperBound - 30
        node.isHidden = !visible || overLeftDock || overRightDock

        let first = max(Int(floor(oldBlade / Drift.cell)) + 1, Int(ceil(lane.lowerBound / Drift.cell)))
        let last = min(Int(floor(bladeX / Drift.cell)), Int(ceil(lane.upperBound / Drift.cell)) - 1, drift.count - 1)
        if first <= last {
            for column in first...last where drift.visible[column] {
                carriedSnow += drift.scoop(around: column, radius: 0, fraction: 0.74)
                lastClearColumn = column
            }
            let spillColumn = min(drift.count - 1, last + 4)
            let spillX = CGFloat(spillColumn) * Drift.cell
            if carriedSnow > 78, spillX < lane.upperBound, drift.visible[spillColumn] {
                drift.addSpread(center: spillColumn, amount: carriedSnow - 78)
                carriedSnow = 78
            }
        }
        mound.isHidden = carriedSnow < 0.8
        mound.xScale = min(1.1, 0.24 + carriedSnow / 92)
        mound.yScale = min(1.35, 0.20 + carriedSnow / 69)

        if x > lane.upperBound + 45 {
            if let column = lastClearColumn, carriedSnow > 0 {
                drift.addSpread(center: column, amount: carriedSnow)
            }
            isFinished = true
        }
    }
}
