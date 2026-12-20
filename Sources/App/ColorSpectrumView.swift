import SwiftUI
import AppKit

extension RGBColor {
    var swiftUIColor: Color {
        Color(
            .sRGB,
            red: Double(r) / 255.0,
            green: Double(g) / 255.0,
            blue: Double(b) / 255.0,
            opacity: 1.0
        )
    }

    var nsColor: NSColor {
        NSColor(
            srgbRed: CGFloat(r) / 255.0,
            green: CGFloat(g) / 255.0,
            blue: CGFloat(b) / 255.0,
            alpha: 1.0
        )
    }
}

struct ColorSpectrumPad: View {
    @Binding var selectedColor: RGBColor
    var onLiveChange: (RGBColor) -> Void
    var onCommit: (RGBColor) -> Void

    private static let hueStops: [Color] = [
        Color(hue: 0.0 / 6.0, saturation: 1, brightness: 1),
        Color(hue: 1.0 / 6.0, saturation: 1, brightness: 1),
        Color(hue: 2.0 / 6.0, saturation: 1, brightness: 1),
        Color(hue: 3.0 / 6.0, saturation: 1, brightness: 1),
        Color(hue: 4.0 / 6.0, saturation: 1, brightness: 1),
        Color(hue: 5.0 / 6.0, saturation: 1, brightness: 1),
        Color(hue: 1.0, saturation: 1, brightness: 1)
    ]

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let hsb = selectedColor.toHSB()
            let knobX = max(8, min(size.width - 8, CGFloat(hsb.h) * size.width))
            let knobY = max(8, min(size.height - 8, CGFloat(1.0 - hsb.s) * size.height))

            ZStack {
                LinearGradient(
                    colors: Self.hueStops,
                    startPoint: .leading,
                    endPoint: .trailing
                )

                LinearGradient(
                    colors: [Color.clear, Color.white],
                    startPoint: .top,
                    endPoint: .bottom
                )

                Circle()
                    .fill(selectedColor.swiftUIColor)
                    .frame(width: 16, height: 16)
                    .overlay(
                        Circle()
                            .stroke(Color.white, lineWidth: 2.5)
                    )
                    .overlay(
                        Circle()
                            .stroke(Color.black.opacity(0.35), lineWidth: 0.8)
                    )
                    .shadow(color: Color.black.opacity(0.35), radius: 2, x: 0, y: 1)
                    .position(x: knobX, y: knobY)
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Color.primary.opacity(0.14), lineWidth: 1)
            )
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let picked = color(at: value.location, in: size)
                        selectedColor = picked
                        onLiveChange(picked)
                    }
                    .onEnded { value in
                        let picked = color(at: value.location, in: size)
                        selectedColor = picked
                        onCommit(picked)
                    }
            )
        }
        .frame(height: 132)
    }

    private func color(at point: CGPoint, in size: CGSize) -> RGBColor {
        let clampedX = max(0, min(size.width, point.x))
        let clampedY = max(0, min(size.height, point.y))
        let hue = size.width > 0 ? Double(clampedX / size.width) : 0
        let saturation = size.height > 0 ? 1.0 - Double(clampedY / size.height) : 1.0
        return RGBColor.fromHSB(h: min(0.999, hue), s: saturation, b: 1.0)
    }
}
