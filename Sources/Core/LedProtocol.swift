import Foundation

enum PinOrder: String, CaseIterable, Codable, Identifiable {
    case rgb
    case rbg
    case grb
    case gbr
    case brg
    case bgr

    var id: String { rawValue }

    var label: String {
        rawValue.uppercased()
    }

    func reorder(r: UInt8, g: UInt8, b: UInt8) -> (UInt8, UInt8, UInt8) {
        switch self {
        case .rgb: return (r, g, b)
        case .rbg: return (r, b, g)
        case .grb: return (g, r, b)
        case .gbr: return (g, b, r)
        case .brg: return (b, r, g)
        case .bgr: return (b, g, r)
        }
    }
}

enum PowerProtocol: String, CaseIterable, Codable, Identifiable {
    case auto
    case melk
    case elk
    case melkAlt

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .auto: return "Auto (MELK + ELK)"
        case .melk: return "MELK-OA21 (0x01)"
        case .elk: return "ELK-BLEDOM (0xF0)"
        case .melkAlt: return "MELK Alt (0x07)"
        }
    }
}

struct RGBColor: Equatable, Hashable, Codable {
    var r: UInt8
    var g: UInt8
    var b: UInt8

    init(r: UInt8, g: UInt8, b: UInt8) {
        self.r = r
        self.g = g
        self.b = b
    }

    init?(hex: String) {
        var cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("#") {
            cleaned.removeFirst()
        } else if cleaned.lowercased().hasPrefix("0x") {
            cleaned.removeFirst(2)
        }
        guard cleaned.count == 6, let value = UInt32(cleaned, radix: 16) else {
            return nil
        }
        self.r = UInt8((value >> 16) & 0xFF)
        self.g = UInt8((value >> 8) & 0xFF)
        self.b = UInt8(value & 0xFF)
    }

    var hexString: String {
        String(format: "#%02X%02X%02X", r, g, b)
    }

    func scaled(by percent: Int) -> RGBColor {
        let clamped = max(0, min(100, percent))
        return scaled(byFraction: Double(clamped) / 100.0)
    }

    func scaled(byFraction factor: Double) -> RGBColor {
        let f = max(0.0, min(1.0, factor))
        return RGBColor(
            r: UInt8(max(0, min(255, Int((Double(r) * f).rounded())))),
            g: UInt8(max(0, min(255, Int((Double(g) * f).rounded())))),
            b: UInt8(max(0, min(255, Int((Double(b) * f).rounded()))))
        )
    }

    func interpolated(to other: RGBColor, t: Double) -> RGBColor {
        let clamped = max(0.0, min(1.0, t))
        let rf = Double(r) + (Double(other.r) - Double(r)) * clamped
        let gf = Double(g) + (Double(other.g) - Double(g)) * clamped
        let bf = Double(b) + (Double(other.b) - Double(b)) * clamped
        return RGBColor(
            r: UInt8(max(0, min(255, Int(rf.rounded())))),
            g: UInt8(max(0, min(255, Int(gf.rounded())))),
            b: UInt8(max(0, min(255, Int(bf.rounded()))))
        )
    }

    func toHSB() -> (h: Double, s: Double, b: Double) {
        let rf = Double(r) / 255.0
        let gf = Double(g) / 255.0
        let bf = Double(b) / 255.0

        let maxC = max(rf, gf, bf)
        let minC = min(rf, gf, bf)
        let delta = maxC - minC

        let brightness = maxC
        let saturation = maxC == 0 ? 0 : delta / maxC

        var hue: Double = 0
        if delta > 0.00001 {
            if maxC == rf {
                hue = ((gf - bf) / delta).truncatingRemainder(dividingBy: 6.0)
            } else if maxC == gf {
                hue = ((bf - rf) / delta) + 2.0
            } else {
                hue = ((rf - gf) / delta) + 4.0
            }
            hue /= 6.0
            if hue < 0 { hue += 1.0 }
        }

        return (hue, saturation, brightness)
    }

    static func fromHSB(h: Double, s: Double, b: Double) -> RGBColor {
        let hue = ((h.truncatingRemainder(dividingBy: 1.0)) + 1.0).truncatingRemainder(dividingBy: 1.0)
        let sat = max(0.0, min(1.0, s))
        let bri = max(0.0, min(1.0, b))

        if sat <= 0.0001 {
            let v = UInt8((bri * 255.0).rounded())
            return RGBColor(r: v, g: v, b: v)
        }

        let sector = hue * 6.0
        let i = Int(floor(sector)) % 6
        let f = sector - floor(sector)
        let p = bri * (1.0 - sat)
        let q = bri * (1.0 - sat * f)
        let t = bri * (1.0 - sat * (1.0 - f))

        let rf, gf, bf: Double
        switch i {
        case 0: (rf, gf, bf) = (bri, t, p)
        case 1: (rf, gf, bf) = (q, bri, p)
        case 2: (rf, gf, bf) = (p, bri, t)
        case 3: (rf, gf, bf) = (p, q, bri)
        case 4: (rf, gf, bf) = (t, p, bri)
        default: (rf, gf, bf) = (bri, p, q)
        }

        return RGBColor(
            r: UInt8(max(0, min(255, Int((rf * 255.0).rounded())))),
            g: UInt8(max(0, min(255, Int((gf * 255.0).rounded())))),
            b: UInt8(max(0, min(255, Int((bf * 255.0).rounded()))))
        )
    }
}

enum EffectKind: Equatable, Hashable {
    case fade([RGBColor])
    case jump([RGBColor])
    case pulse(RGBColor)
    case strobe([RGBColor])
}

struct LedEffect: Identifiable, Hashable {
    let id: UInt8
    let slug: String
    let name: String
    let kind: EffectKind
    let previewHexes: [String]

    private static let red = RGBColor(r: 0xFF, g: 0x00, b: 0x00)
    private static let green = RGBColor(r: 0x00, g: 0xFF, b: 0x00)
    private static let blue = RGBColor(r: 0x00, g: 0x44, b: 0xFF)

    private static let paletteRGB: [RGBColor] = [red, green, blue]

    static let catalog: [LedEffect] = [
        LedEffect(id: 0x89, slug: "fade-rgb", name: "RGB Fade", kind: .fade(paletteRGB), previewHexes: ["#FF3B30", "#34C759", "#007AFF"]),
        LedEffect(id: 0x87, slug: "jump-rgb", name: "RGB Jump", kind: .jump(paletteRGB), previewHexes: ["#FF3B30", "#34C759", "#007AFF"]),
        LedEffect(id: 0x93, slug: "fade-rb", name: "Red–Blue Fade", kind: .fade([red, blue]), previewHexes: ["#FF3B30", "#AF52DE", "#007AFF"]),
        LedEffect(id: 0x94, slug: "fade-gb", name: "Green–Blue Fade", kind: .fade([green, blue]), previewHexes: ["#34C759", "#00C7BE", "#007AFF"]),
        LedEffect(
            id: 0xa1,
            slug: "ocean",
            name: "Ocean Wave",
            kind: .fade([RGBColor(r: 0x00, g: 0x38, b: 0xFF), RGBColor(r: 0x00, g: 0xB8, b: 0xFF), RGBColor(r: 0x00, g: 0xFF, b: 0xB3), RGBColor(r: 0x00, g: 0x77, b: 0xFF)]),
            previewHexes: ["#0038FF", "#00B8FF", "#00FFB3", "#0077FF"]
        ),
        LedEffect(id: 0x8b, slug: "pulse-red", name: "Red Pulse", kind: .pulse(red), previewHexes: ["#3A0000", "#FF3B30", "#3A0000"]),
        LedEffect(id: 0x8c, slug: "pulse-green", name: "Green Pulse", kind: .pulse(green), previewHexes: ["#003A10", "#34C759", "#003A10"]),
        LedEffect(id: 0x8d, slug: "pulse-blue", name: "Blue Pulse", kind: .pulse(blue), previewHexes: ["#00153A", "#007AFF", "#00153A"]),
        LedEffect(id: 0x96, slug: "strobe-red", name: "Red Strobe", kind: .strobe([red]), previewHexes: ["#111111", "#FF3B30", "#111111"]),
        LedEffect(id: 0x97, slug: "strobe-green", name: "Green Strobe", kind: .strobe([green]), previewHexes: ["#111111", "#34C759", "#111111"])
    ]

    static func find(_ input: String) -> LedEffect? {
        let key = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return catalog.first(where: { $0.slug == key || $0.name.lowercased() == key })
    }
}

struct ColorPreset: Identifiable, Hashable {
    let id: String
    let name: String
    let color: RGBColor

    static let defaults: [ColorPreset] = [
        ColorPreset(id: "red", name: "Red", color: RGBColor(r: 0xFF, g: 0x00, b: 0x00)),
        ColorPreset(id: "green", name: "Green", color: RGBColor(r: 0x00, g: 0xFF, b: 0x00)),
        ColorPreset(id: "cyan", name: "Cyan", color: RGBColor(r: 0x08, g: 0xFF, b: 0xF9)),
        ColorPreset(id: "blue", name: "Blue", color: RGBColor(r: 0x00, g: 0x44, b: 0xFF)),
        ColorPreset(id: "magenta", name: "Magenta", color: RGBColor(r: 0xFF, g: 0x12, b: 0xFB))
    ]
}

struct IPCCommand: Codable {
    enum Action: String, Codable {
        case on
        case off
        case toggle
        case color
        case brightness
        case effect
        case speed
        case raw
        case reconnect
        case disconnect
        case about
    }

    var action: Action
    var colorHex: String?
    var brightness: Int?
    var effect: String?
    var speed: Int?
    var rawHex: String?
    var pinOrder: PinOrder?
    var powerProtocol: PowerProtocol?
}

enum LedProtocol {
    static let serviceUUID = "FFF0"
    static let writeCharUUID = "FFF3"
    static let notifyCharUUID = "FFF4"

    static let bundleIdentifier = "de.sumaberlin.remoteled"
    static let ipcNotificationName = Notification.Name("de.sumaberlin.remoteled.command")

    private static let supportedNameTokens = ["MELK", "ELK-BLEDOM", "ELK-BLE", "LEDBLE", "BLEDOM", "LOTUS"]

    static func isSupportedDeviceName(_ name: String) -> Bool {
        let upper = name.uppercased()
        return supportedNameTokens.contains(where: { upper.contains($0) })
    }

    static func cleanDeviceName(_ raw: String) -> String {
        let parts = raw.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
        return parts.isEmpty ? "Unknown LED" : parts.joined(separator: " ")
    }

    static func powerCommands(on: Bool, mode: PowerProtocol) -> [Data] {
        switch mode {
        case .auto:
            if on {
                return [
                    Data([0x7e, 0x00, 0x04, 0xf0, 0x00, 0x01, 0xff, 0x00, 0xef]),
                    Data([0x7e, 0x00, 0x04, 0x01, 0x00, 0x00, 0x00, 0x00, 0xef])
                ]
            } else {
                return [
                    Data([0x7e, 0x00, 0x04, 0x00, 0x00, 0x00, 0xff, 0x00, 0xef]),
                    Data([0x7e, 0x04, 0x04, 0x00, 0x00, 0x00, 0xff, 0x00, 0xef])
                ]
            }
        case .melk:
            if on {
                return [Data([0x7e, 0x00, 0x04, 0x01, 0x00, 0x00, 0x00, 0x00, 0xef])]
            } else {
                return [Data([0x7e, 0x00, 0x04, 0x00, 0x00, 0x00, 0xff, 0x00, 0xef])]
            }
        case .elk:
            if on {
                return [Data([0x7e, 0x00, 0x04, 0xf0, 0x00, 0x01, 0xff, 0x00, 0xef])]
            } else {
                return [Data([0x7e, 0x00, 0x04, 0x00, 0x00, 0x00, 0xff, 0x00, 0xef])]
            }
        case .melkAlt:
            if on {
                return [Data([0x7e, 0x07, 0x04, 0xff, 0x00, 0x01, 0x02, 0x01, 0xef])]
            } else {
                return [Data([0x7e, 0x07, 0x04, 0x00, 0x00, 0x00, 0x02, 0x00, 0xef])]
            }
        }
    }

    static func colorCommand(_ color: RGBColor, order: PinOrder = .rgb) -> Data {
        let (c1, c2, c3) = order.reorder(r: color.r, g: color.g, b: color.b)
        return Data([0x7e, 0x00, 0x05, 0x03, c1, c2, c3, 0x00, 0xef])
    }

    static func brightnessCommand(_ percent: Int) -> Data {
        let clamped = UInt8(max(0, min(100, percent)))
        return Data([0x7e, 0x00, 0x01, clamped, 0x00, 0x00, 0x00, 0x00, 0xef])
    }

    static func effectCommand(effectId: UInt8) -> Data {
        Data([0x7e, 0x00, 0x03, effectId, 0x03, 0x00, 0x00, 0x00, 0xef])
    }

    static func speedCommand(_ percent: Int) -> Data {
        let clamped = UInt8(max(0, min(100, percent)))
        return Data([0x7e, 0x00, 0x02, clamped, 0x00, 0x00, 0x00, 0x00, 0xef])
    }

    static func parseRawEffectByte(_ input: String) -> UInt8? {
        let key = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if key.hasPrefix("0x") {
            return UInt8(key.dropFirst(2), radix: 16)
        }
        if let dec = Int(key), dec >= 0, dec <= 233 {
            return UInt8(dec)
        }
        if key.count == 2, let hex = UInt8(key, radix: 16) {
            return hex
        }
        return nil
    }

    static func namedColor(_ input: String) -> RGBColor? {
        let normalized = input
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()

        switch normalized {
        case "red":
            return RGBColor(r: 0xFF, g: 0x00, b: 0x00)
        case "green":
            return RGBColor(r: 0x00, g: 0xFF, b: 0x00)
        case "blue":
            return RGBColor(r: 0x00, g: 0x00, b: 0xFF)
        case "white":
            return RGBColor(r: 0xFF, g: 0xFF, b: 0xFF)
        case "warm", "warmwhite":
            return RGBColor(r: 0xFF, g: 0xB4, b: 0x5F)
        case "daylight":
            return RGBColor(r: 0xFF, g: 0xF4, b: 0xE0)
        case "cool", "coolwhite":
            return RGBColor(r: 0xDC, g: 0xEE, b: 0xFF)
        case "orange":
            return RGBColor(r: 0xFF, g: 0x6A, b: 0x00)
        case "yellow":
            return RGBColor(r: 0xFF, g: 0xD5, b: 0x00)
        case "cyan", "aqua":
            return RGBColor(r: 0x00, g: 0xE5, b: 0xFF)
        case "purple", "violet":
            return RGBColor(r: 0x9D, g: 0x00, b: 0xFF)
        case "pink", "magenta":
            return RGBColor(r: 0xFF, g: 0x00, b: 0x99)
        default:
            return RGBColor(hex: input)
        }
    }

    static func parseHexBytes(_ hexString: String) -> Data? {
        let cleaned = hexString
            .replacingOccurrences(of: "0x", with: "")
            .replacingOccurrences(of: "0X", with: "")
            .components(separatedBy: CharacterSet(charactersIn: "0123456789abcdefABCDEF").inverted)
            .joined()
        guard !cleaned.isEmpty, cleaned.count % 2 == 0 else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(cleaned.count / 2)
        var idx = cleaned.startIndex
        while idx < cleaned.endIndex {
            let nextIdx = cleaned.index(idx, offsetBy: 2)
            let chunk = cleaned[idx..<nextIdx]
            guard let byte = UInt8(chunk, radix: 16) else { return nil }
            bytes.append(byte)
            idx = nextIdx
        }
        return Data(bytes)
    }

    static func formatHex(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined(separator: " ")
    }
}
