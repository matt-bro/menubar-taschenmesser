import AppKit

enum MenuBarIcon {
    static let folded = image(isOpen: false)
    static let open = image(isOpen: true)

    private static func image(isOpen: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            draw(isOpen: isOpen)
            return true
        }
        image.isTemplate = true
        return image
    }

    private nonisolated static func draw(isOpen: Bool) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let radius: CGFloat = 2.9, length: CGFloat = 9.8, gap: CGFloat = 0.9, hole: CGFloat = 1
        context.translateBy(x: 4.3, y: 13.7)
        context.rotate(by: -25 * .pi / 180)
        context.setFillColor(.black)

        let width: CGFloat = 1.7, reach: CGFloat = 12
        let blade = CGMutablePath()
        blade.move(to: CGPoint(x: 0, y: -width))
        blade.addLine(to: CGPoint(x: reach - 4, y: -width))
        blade.addCurve(to: CGPoint(x: reach, y: width), control1: CGPoint(x: reach - 2, y: -width),
                       control2: CGPoint(x: reach - 0.6, y: -width * 0.3))
        blade.addLine(to: CGPoint(x: 0, y: width))
        blade.closeSubpath()
        context.saveGState()
        if isOpen { context.rotate(by: -55 * .pi / 180) } else { context.translateBy(x: 0, y: -(radius + gap) + 0.1) }
        context.addPath(blade)
        context.fillPath()
        context.restoreGState()

        let handle = CGPath(roundedRect: CGRect(x: -radius, y: -radius, width: length + 2 * radius, height: 2 * radius),
                            cornerWidth: radius, cornerHeight: radius, transform: nil)
        context.setBlendMode(.clear)
        context.setLineWidth(2 * gap)
        context.addPath(handle)
        context.drawPath(using: .fillStroke)
        context.setBlendMode(.normal)
        context.addPath(handle)
        context.addEllipse(in: CGRect(x: -hole, y: -hole, width: 2 * hole, height: 2 * hole))
        context.fillPath(using: .evenOdd)
    }
}
