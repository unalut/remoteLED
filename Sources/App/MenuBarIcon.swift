import AppKit

enum MenuBarIcon {
    private static let start = CGPoint(x: 3.0, y: 5.5)
    private static let cp1 = CGPoint(x: 9.5, y: 15.0)
    private static let cp2 = CGPoint(x: 14.5, y: 3.0)
    private static let end = CGPoint(x: 21.0, y: 12.5)

    private static let diodeParameters: [CGFloat] = [0.15, 0.383, 0.617, 0.85]

    private static let rainbowColors: [NSColor] = [
        NSColor(srgbRed: 1.00, green: 0.23, blue: 0.19, alpha: 1.0), // #FF3B30
        NSColor(srgbRed: 1.00, green: 0.80, blue: 0.00, alpha: 1.0), // #FFCC00
        NSColor(srgbRed: 0.00, green: 0.90, blue: 0.61, alpha: 1.0), // #00E59B
        NSColor(srgbRed: 0.37, green: 0.55, blue: 1.00, alpha: 1.0)  // #5E8BFF
    ]

    static func make(state: BleConnectionState, powerOn: Bool, color: RGBColor, hasEffect: Bool) -> NSImage {
        let size = NSSize(width: 24, height: 18)

        if state != .connected || !powerOn {
            let isDisconnected = (state != .connected)
            let img = NSImage(size: size, flipped: false) { _ in
                guard let ctx = NSGraphicsContext.current?.cgContext else { return false }

                ctx.saveGState()
                ctx.beginTransparencyLayer(auxiliaryInfo: nil)

                let ribbon = makeRibbonPath()
                ribbon.lineWidth = 5.0
                ribbon.lineCapStyle = .round
                NSColor.black.withAlphaComponent(isDisconnected ? 0.55 : 1.0).setStroke()
                ribbon.stroke()

                // Punch out hollow SMD LED diode squares along the curved ribbon
                ctx.setBlendMode(.destinationOut)
                for t in diodeParameters {
                    let pt = bezierPoint(at: t)
                    let angle = bezierAngle(at: t)
                    ctx.saveGState()
                    ctx.translateBy(x: pt.x, y: pt.y)
                    ctx.rotate(by: angle)
                    let diodeRect = CGRect(x: -1.2, y: -1.2, width: 2.4, height: 2.4)
                    let diodePath = CGPath(roundedRect: diodeRect, cornerWidth: 0.55, cornerHeight: 0.55, transform: nil)
                    ctx.addPath(diodePath)
                    ctx.setFillColor(NSColor.black.cgColor)
                    ctx.fillPath()
                    ctx.restoreGState()
                }

                if isDisconnected {
                    let slashStart = CGPoint(x: 4.5, y: 15.0)
                    let slashEnd = CGPoint(x: 19.5, y: 3.0)

                    // Punch clean gap around slash
                    let gapPath = NSBezierPath()
                    gapPath.move(to: slashStart)
                    gapPath.line(to: slashEnd)
                    gapPath.lineWidth = 2.6
                    gapPath.lineCapStyle = .round
                    NSColor.black.setStroke()
                    gapPath.stroke()

                    // Stroke solid diagonal slash
                    ctx.setBlendMode(.normal)
                    let slashPath = NSBezierPath()
                    slashPath.move(to: slashStart)
                    slashPath.line(to: slashEnd)
                    slashPath.lineWidth = 1.4
                    slashPath.lineCapStyle = .round
                    NSColor.black.withAlphaComponent(0.9).setStroke()
                    slashPath.stroke()
                }

                ctx.endTransparencyLayer()
                ctx.restoreGState()
                return true
            }
            img.isTemplate = true
            return img
        }

        // Connected & ON: full-color glowing LED strip
        let img = NSImage(size: size, flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }

            // Subtle outer light rim for contrast on dark menu bars
            let outerRim = makeRibbonPath()
            outerRim.lineWidth = 6.2
            outerRim.lineCapStyle = .round
            NSColor(white: 1.0, alpha: 0.38).setStroke()
            outerRim.stroke()

            // Charcoal flexible PCB strip body
            let body = makeRibbonPath()
            body.lineWidth = 5.0
            body.lineCapStyle = .round
            NSColor(white: 0.16, alpha: 0.94).setStroke()
            body.stroke()

            // Glowing SMD LED diodes
            for (index, t) in diodeParameters.enumerated() {
                let pt = bezierPoint(at: t)
                let angle = bezierAngle(at: t)
                let diodeColor = hasEffect ? rainbowColors[index % rainbowColors.count] : color.nsColor

                // Soft radial halo
                let haloRect = CGRect(x: pt.x - 2.8, y: pt.y - 2.8, width: 5.6, height: 5.6)
                ctx.setFillColor(diodeColor.withAlphaComponent(0.45).cgColor)
                ctx.fillEllipse(in: haloRect)

                ctx.saveGState()
                ctx.translateBy(x: pt.x, y: pt.y)
                ctx.rotate(by: angle)

                // Vivid SMD 5050 diode body
                let diodeRect = CGRect(x: -1.45, y: -1.45, width: 2.9, height: 2.9)
                let diodePath = CGPath(roundedRect: diodeRect, cornerWidth: 0.6, cornerHeight: 0.6, transform: nil)
                ctx.addPath(diodePath)
                ctx.setFillColor(diodeColor.cgColor)
                ctx.fillPath()

                // Bright specular center
                let hotRect = CGRect(x: -0.55, y: -0.55, width: 1.1, height: 1.1)
                let hotPath = CGPath(roundedRect: hotRect, cornerWidth: 0.3, cornerHeight: 0.3, transform: nil)
                ctx.addPath(hotPath)
                ctx.setFillColor(NSColor.white.withAlphaComponent(0.85).cgColor)
                ctx.fillPath()

                ctx.restoreGState()
            }

            return true
        }
        img.isTemplate = false
        return img
    }

    private static func makeRibbonPath() -> NSBezierPath {
        let path = NSBezierPath()
        path.move(to: start)
        path.curve(to: end, controlPoint1: cp1, controlPoint2: cp2)
        return path
    }

    private static func bezierPoint(at t: CGFloat) -> CGPoint {
        let u = 1.0 - t
        let tt = t * t
        let uu = u * u
        let uuu = uu * u
        let ttt = tt * t

        let x = uuu * start.x
            + 3.0 * uu * t * cp1.x
            + 3.0 * u * tt * cp2.x
            + ttt * end.x
        let y = uuu * start.y
            + 3.0 * uu * t * cp1.y
            + 3.0 * u * tt * cp2.y
            + ttt * end.y
        return CGPoint(x: x, y: y)
    }

    private static func bezierAngle(at t: CGFloat) -> CGFloat {
        let u = 1.0 - t
        let dx = 3.0 * u * u * (cp1.x - start.x)
            + 6.0 * u * t * (cp2.x - cp1.x)
            + 3.0 * t * t * (end.x - cp2.x)
        let dy = 3.0 * u * u * (cp1.y - start.y)
            + 6.0 * u * t * (cp2.y - cp1.y)
            + 3.0 * t * t * (end.y - cp2.y)
        return atan2(dy, dx)
    }
}
