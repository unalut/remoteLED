import Foundation
import CoreBluetooth
import AppKit

struct CLIError: Error {
    let message: String
    init(_ message: String) { self.message = message }
}

struct CLIOptions {
    var command: String = "help"
    var arguments: [String] = []
    var deviceFilter: String?
    var pinOrder: PinOrder = .rgb
    var pinOrderSpecified = false
    var powerProtocol: PowerProtocol = .auto
    var protocolSpecified = false
    var speed: Int?
    var direct = false
    var verbose = false
}

func printUsage() {
    let usage = """
    RemoteLED — Bluetooth RGB LED Strip Controller (LotusLantern / MELK-OA21)

    Usage:
      remoteled <command> [arguments] [options]

    Commands:
      scan                         Scan for nearby supported BLE LED devices
      on                           Turn the LED strip on
      off                          Turn the LED strip off
      toggle                       Toggle power state
      color <hex|name>             Set static color (e.g. ff0088, #00ffaa, warm, red, blue)
      brightness <0-100>           Set brightness percentage
      effect <slug|0xHH|0-233>     Start a color-accurate theme or raw IC mode (e.g. fade-rgb, ocean, 0x8a)
      effects                      List all supported effect slugs and hex IDs
      speed <0-100>                Set active effect speed
      raw <hex-bytes>              Send raw BLE packet bytes (e.g. 7e0004f00001ff00ef)
      demo                         Cycle Red -> Green -> Blue -> Warm White to verify order
      autostart <on|off|status>    Manage LaunchAgent auto-start at login
      about                        Open the About RemoteLED window
      help                         Show this help message

    Options:
      --device <name-or-uuid>      Target a specific device (e.g. MELK-OA21)
      --order <rgb|grb|...>        Color channel pin order (rgb, rbg, grb, gbr, brg, bgr)
      --protocol <auto|melk|elk|melkAlt>  Power command protocol variant
      --speed <0-100>              Effect speed used with the effect command
      --direct                     Connect via BLE directly instead of forwarding to the app
      --verbose                    Print detailed BLE and packet logs
    """
    print(usage)
}

func printEffects() {
    print("Supported Effects:")
    for eff in LedEffect.catalog {
        let hex = String(format: "0x%02X", eff.id)
        let slugPadded = eff.slug.padding(toLength: 14, withPad: " ", startingAt: 0)
        print("  \(slugPadded) \(hex)  \(eff.name)")
    }
}

func parseOptions(_ args: [String]) -> Result<CLIOptions, CLIError> {
    var opts = CLIOptions()
    var positional: [String] = []
    var i = 1
    while i < args.count {
        let arg = args[i]
        switch arg {
        case "--direct":
            opts.direct = true
        case "--verbose", "-v":
            opts.verbose = true
        case "--help", "-h":
            opts.command = "help"
            return .success(opts)
        case "--device":
            i += 1
            guard i < args.count else { return .failure(CLIError("--device requires a value")) }
            opts.deviceFilter = args[i]
        case "--order":
            i += 1
            guard i < args.count else { return .failure(CLIError("--order requires a value")) }
            guard let order = PinOrder(rawValue: args[i].lowercased()) else {
                return .failure(CLIError("Invalid --order value: \(args[i]) (rgb, rbg, grb, gbr, brg, bgr)"))
            }
            opts.pinOrder = order
            opts.pinOrderSpecified = true
        case "--protocol":
            i += 1
            guard i < args.count else { return .failure(CLIError("--protocol requires a value")) }
            let rawProto = args[i]
            if let proto = PowerProtocol.allCases.first(where: { $0.rawValue.lowercased() == rawProto.lowercased() }) {
                opts.powerProtocol = proto
                opts.protocolSpecified = true
            } else {
                return .failure(CLIError("Invalid --protocol value: \(rawProto) (auto, melk, elk, melkAlt)"))
            }
        case "--speed":
            i += 1
            guard i < args.count, let val = Int(args[i]) else {
                return .failure(CLIError("--speed requires an integer between 0 and 100"))
            }
            opts.speed = max(0, min(100, val))
        default:
            if arg.hasPrefix("-") {
                return .failure(CLIError("Unknown option: \(arg)"))
            }
            positional.append(arg)
        }
        i += 1
    }

    if let first = positional.first {
        opts.command = first.lowercased()
        opts.arguments = Array(positional.dropFirst())
    }
    return .success(opts)
}

func buildIPCCommand(from opts: CLIOptions) -> Result<IPCCommand, CLIError> {
    let po: PinOrder? = opts.pinOrderSpecified ? opts.pinOrder : nil
    let pp: PowerProtocol? = opts.protocolSpecified ? opts.powerProtocol : nil

    switch opts.command {
    case "on":
        return .success(IPCCommand(action: .on, pinOrder: po, powerProtocol: pp))
    case "off":
        return .success(IPCCommand(action: .off, pinOrder: po, powerProtocol: pp))
    case "toggle":
        return .success(IPCCommand(action: .toggle, pinOrder: po, powerProtocol: pp))
    case "color":
        guard let colorArg = opts.arguments.first else {
            return .failure(CLIError("Usage: remoteled color <hex|name>"))
        }
        guard let parsed = LedProtocol.namedColor(colorArg) else {
            return .failure(CLIError("Invalid color: \(colorArg)"))
        }
        return .success(IPCCommand(action: .color, colorHex: parsed.hexString, pinOrder: po, powerProtocol: pp))
    case "brightness":
        guard let valStr = opts.arguments.first, let val = Int(valStr) else {
            return .failure(CLIError("Usage: remoteled brightness <0-100>"))
        }
        return .success(IPCCommand(action: .brightness, brightness: max(0, min(100, val)), pinOrder: po, powerProtocol: pp))
    case "effect":
        guard let effArg = opts.arguments.first else {
            return .failure(CLIError("Usage: remoteled effect <slug|0xHH|0-233>"))
        }
        if let eff = LedEffect.find(effArg) {
            return .success(IPCCommand(action: .effect, effect: eff.slug, speed: opts.speed, pinOrder: po, powerProtocol: pp))
        } else if let rawByte = LedProtocol.parseRawEffectByte(effArg) {
            return .success(IPCCommand(action: .effect, effect: String(format: "0x%02x", rawByte), speed: opts.speed, pinOrder: po, powerProtocol: pp))
        } else {
            return .failure(CLIError("Unknown effect: \(effArg) (run 'remoteled effects' to list all)"))
        }
    case "speed":
        guard let valStr = opts.arguments.first, let val = Int(valStr) else {
            return .failure(CLIError("Usage: remoteled speed <0-100>"))
        }
        return .success(IPCCommand(action: .speed, speed: max(0, min(100, val)), pinOrder: po, powerProtocol: pp))
    case "raw":
        guard let rawArg = opts.arguments.first, LedProtocol.parseHexBytes(rawArg) != nil else {
            return .failure(CLIError("Usage: remoteled raw <hex-bytes> (e.g. 7e0004f00001ff00ef)"))
        }
        return .success(IPCCommand(action: .raw, rawHex: rawArg, pinOrder: po, powerProtocol: pp))
    case "about":
        return .success(IPCCommand(action: .about, pinOrder: po, powerProtocol: pp))
    default:
        return .failure(CLIError("Unsupported IPC command: \(opts.command)"))
    }
}

func isMenuBarAppRunning() -> Bool {
    !NSRunningApplication.runningApplications(withBundleIdentifier: LedProtocol.bundleIdentifier).isEmpty
}

func forwardToRunningApp(_ cmd: IPCCommand, verbose: Bool) -> Bool {
    guard let data = try? JSONEncoder().encode(cmd),
          let json = String(data: data, encoding: .utf8) else {
        return false
    }
    DistributedNotificationCenter.default().postNotificationName(
        LedProtocol.ipcNotificationName,
        object: json,
        userInfo: nil,
        deliverImmediately: true
    )
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.06))
    if verbose {
        print("[IPC] Forwarded to running RemoteLED app: \(json)")
    }
    return true
}

enum CLIStep {
    case packet(Data, description: String, waitAfter: TimeInterval)
}

final class DirectBleRunner: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    private let options: CLIOptions
    private let steps: [CLIStep]
    private let scanOnly: Bool

    private var central: CBCentralManager!
    private var foundDevices: [(peripheral: CBPeripheral, rawName: String, displayName: String, rssi: Int)] = []
    private var targetPeripheral: CBPeripheral?
    private var writeChar: CBCharacteristic?
    private var notifyChar: CBCharacteristic?
    private var connectionStarted = false
    private var timeoutWorkItem: DispatchWorkItem?
    private var pickWorkItem: DispatchWorkItem?

    init(options: CLIOptions, steps: [CLIStep], scanOnly: Bool) {
        self.options = options
        self.steps = steps
        self.scanOnly = scanOnly
        super.init()
        self.central = CBCentralManager(delegate: self, queue: .main)
    }

    func run() {
        let globalTimeout: TimeInterval = scanOnly ? 6.0 : (steps.reduce(10.0) { partial, step in
            switch step {
            case .packet(_, _, let waitAfter): return partial + waitAfter + 0.2
            }
        })
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            if self.scanOnly {
                self.finishScan()
            } else {
                fputs("Error: BLE operation timed out.\n", stderr)
                self.cleanupAndExit(code: 1)
            }
        }
        timeoutWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + globalTimeout, execute: work)
        RunLoop.main.run()
    }

    private func log(_ msg: String) {
        if options.verbose {
            print("[BLE] \(msg)")
        }
    }

    private func cleanupAndExit(code: Int32) {
        timeoutWorkItem?.cancel()
        pickWorkItem?.cancel()
        central.stopScan()
        if let p = targetPeripheral {
            central.cancelPeripheralConnection(p)
        }
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
        exit(code)
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            log("Bluetooth powered on, scanning…")
            if !scanOnly, let filter = options.deviceFilter, let uuid = UUID(uuidString: filter) {
                let retrieved = central.retrievePeripherals(withIdentifiers: [uuid])
                if let p = retrieved.first {
                    log("Found cached peripheral by UUID: \(p.identifier.uuidString)")
                    connect(to: p)
                    return
                }
            }
            central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
            if scanOnly {
                DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) { [weak self] in
                    self?.finishScan()
                }
            }
        case .unauthorized:
            fputs("Error: Bluetooth permission denied for Terminal/RemoteLED.\n", stderr)
            cleanupAndExit(code: 1)
        case .poweredOff:
            fputs("Error: Mac Bluetooth is turned off.\n", stderr)
            cleanupAndExit(code: 1)
        default:
            fputs("Error: Bluetooth unavailable (state: \(central.state.rawValue)).\n", stderr)
            cleanupAndExit(code: 1)
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let rawName = peripheral.name ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? ""
        let services = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? []
        let hasFFF0 = services.contains(where: { $0.uuidString.uppercased() == LedProtocol.serviceUUID })
        guard LedProtocol.isSupportedDeviceName(rawName) || hasFFF0 else { return }

        let rssiVal = RSSI.intValue == 127 ? -99 : RSSI.intValue
        let display = rawName.isEmpty ? "LED" : LedProtocol.cleanDeviceName(rawName)

        if let idx = foundDevices.firstIndex(where: { $0.peripheral.identifier == peripheral.identifier }) {
            foundDevices[idx].rssi = rssiVal
        } else {
            foundDevices.append((peripheral, rawName, display, rssiVal))
            log("Discovered: \(display) (\(peripheral.identifier.uuidString)) RSSI=\(rssiVal)")
        }

        if scanOnly || connectionStarted {
            return
        }

        if let filter = options.deviceFilter {
            let needle = filter.lowercased()
            let matchesUUID = peripheral.identifier.uuidString.lowercased() == needle
            let matchesName = rawName.lowercased().contains(needle) || display.lowercased().contains(needle)
            if matchesUUID || matchesName {
                connect(to: peripheral)
            }
        } else if pickWorkItem == nil {
            let pick = DispatchWorkItem { [weak self] in
                guard let self = self, !self.connectionStarted else { return }
                let sorted = self.foundDevices.sorted { $0.rssi > $1.rssi }
                if let best = sorted.first {
                    self.connect(to: best.peripheral)
                }
            }
            pickWorkItem = pick
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.55, execute: pick)
        }
    }

    private func finishScan() {
        central.stopScan()
        let sorted = foundDevices.sorted { $0.rssi > $1.rssi }
        if sorted.isEmpty {
            print("No supported BLE RGB LED devices found.")
        } else {
            print("Discovered LED Devices (\(sorted.count)):")
            for item in sorted {
                print("  • \(item.displayName)  |  UUID: \(item.peripheral.identifier.uuidString)  |  RSSI: \(item.rssi) dBm")
            }
        }
        cleanupAndExit(code: 0)
    }

    private func connect(to peripheral: CBPeripheral) {
        guard !connectionStarted else { return }
        connectionStarted = true
        pickWorkItem?.cancel()
        central.stopScan()
        targetPeripheral = peripheral
        peripheral.delegate = self
        log("Connecting to: \(peripheral.name ?? peripheral.identifier.uuidString)")
        central.connect(peripheral, options: nil)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        log("Connected: \(LedProtocol.cleanDeviceName(peripheral.name ?? peripheral.identifier.uuidString))")
        peripheral.discoverServices([CBUUID(string: LedProtocol.serviceUUID)])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        fputs("Error: Failed to connect: \(error?.localizedDescription ?? "unknown")\n", stderr)
        cleanupAndExit(code: 1)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard error == nil, let services = peripheral.services else {
            fputs("Error: Failed to discover GATT services: \(error?.localizedDescription ?? "")\n", stderr)
            cleanupAndExit(code: 1)
            return
        }
        guard let fff0 = services.first(where: { $0.uuid.uuidString.uppercased() == LedProtocol.serviceUUID }) else {
            fputs("Error: Service FFF0 not found.\n", stderr)
            cleanupAndExit(code: 1)
            return
        }
        log("Discovered service: FFF0")
        peripheral.discoverCharacteristics([
            CBUUID(string: LedProtocol.writeCharUUID),
            CBUUID(string: LedProtocol.notifyCharUUID)
        ], for: fff0)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard error == nil else {
            fputs("Error: Characteristic discovery failed: \(error!.localizedDescription)\n", stderr)
            cleanupAndExit(code: 1)
            return
        }
        for char in service.characteristics ?? [] {
            let uuid = char.uuid.uuidString.uppercased()
            if uuid == LedProtocol.writeCharUUID {
                writeChar = char
                log("Write characteristic ready: FFF3")
            } else if uuid == LedProtocol.notifyCharUUID {
                notifyChar = char
                if char.properties.contains(.notify) {
                    peripheral.setNotifyValue(true, for: char)
                }
            }
        }
        guard writeChar != nil else {
            fputs("Error: Write characteristic FFF3 not found.\n", stderr)
            cleanupAndExit(code: 1)
            return
        }
        executeSteps(index: 0)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        if let value = characteristic.value, !value.isEmpty {
            log("Notify (\(characteristic.uuid.uuidString)): \(LedProtocol.formatHex(value))")
        }
    }

    private func executeSteps(index: Int) {
        guard index < steps.count else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.30) { [weak self] in
                self?.cleanupAndExit(code: 0)
            }
            return
        }

        guard let peripheral = targetPeripheral, let char = writeChar else {
            cleanupAndExit(code: 1)
            return
        }

        switch steps[index] {
        case .packet(let data, let description, let waitAfter):
            let writeType: CBCharacteristicWriteType = char.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
            log("Sending [\(description)]: \(LedProtocol.formatHex(data)) (writeWithoutResponse=\(writeType == .withoutResponse))")
            if options.command == "demo" {
                print("  -> \(description)")
            }
            peripheral.writeValue(data, for: char, type: writeType)
            DispatchQueue.main.asyncAfter(deadline: .now() + waitAfter) { [weak self] in
                self?.executeSteps(index: index + 1)
            }
        }
    }
}

func buildDirectSteps(from opts: CLIOptions) -> Result<[CLIStep], CLIError> {
    var steps: [CLIStep] = []

    switch opts.command {
    case "on":
        for (idx, pkt) in LedProtocol.powerCommands(on: true, mode: opts.powerProtocol).enumerated() {
            steps.append(.packet(pkt, description: "Power On #\(idx + 1)", waitAfter: 0.065))
        }
    case "off":
        for (idx, pkt) in LedProtocol.powerCommands(on: false, mode: opts.powerProtocol).enumerated() {
            steps.append(.packet(pkt, description: "Power Off #\(idx + 1)", waitAfter: 0.065))
        }
    case "toggle":
        for (idx, pkt) in LedProtocol.powerCommands(on: true, mode: opts.powerProtocol).enumerated() {
            steps.append(.packet(pkt, description: "Power On #\(idx + 1)", waitAfter: 0.065))
        }
    case "color":
        guard let colorArg = opts.arguments.first, let rgb = LedProtocol.namedColor(colorArg) else {
            return .failure(CLIError("Usage: remoteled color <hex|name>"))
        }
        steps.append(.packet(LedProtocol.colorCommand(rgb, order: opts.pinOrder), description: "Color \(rgb.hexString) (\(opts.pinOrder.label))", waitAfter: 0.065))
    case "brightness":
        guard let valStr = opts.arguments.first, let val = Int(valStr) else {
            return .failure(CLIError("Usage: remoteled brightness <0-100>"))
        }
        let clamped = max(0, min(100, val))
        steps.append(.packet(LedProtocol.brightnessCommand(clamped), description: "Brightness \(clamped)%", waitAfter: 0.065))
    case "effect":
        guard let effArg = opts.arguments.first else {
            return .failure(CLIError("Usage: remoteled effect <slug|0xHH|0-233>"))
        }
        if let eff = LedEffect.find(effArg) {
            steps.append(.packet(LedProtocol.effectCommand(effectId: eff.id), description: "Effect \(eff.name)", waitAfter: 0.065))
        } else if let rawByte = LedProtocol.parseRawEffectByte(effArg) {
            steps.append(.packet(LedProtocol.effectCommand(effectId: rawByte), description: String(format: "Hardware Mode #%d (0x%02X)", rawByte, rawByte), waitAfter: 0.065))
        } else {
            return .failure(CLIError("Unknown effect: \(effArg) (run 'remoteled effects' to list all)"))
        }
        if let spd = opts.speed {
            steps.append(.packet(LedProtocol.speedCommand(spd), description: "Speed \(spd)%", waitAfter: 0.065))
        }
    case "speed":
        guard let valStr = opts.arguments.first, let val = Int(valStr) else {
            return .failure(CLIError("Usage: remoteled speed <0-100>"))
        }
        let clamped = max(0, min(100, val))
        steps.append(.packet(LedProtocol.speedCommand(clamped), description: "Effect Speed \(clamped)%", waitAfter: 0.065))
    case "raw":
        guard let rawArg = opts.arguments.first, let data = LedProtocol.parseHexBytes(rawArg) else {
            return .failure(CLIError("Usage: remoteled raw <hex-bytes>"))
        }
        steps.append(.packet(data, description: "Raw packet", waitAfter: 0.065))
    case "demo":
        for (idx, pkt) in LedProtocol.powerCommands(on: true, mode: opts.powerProtocol).enumerated() {
            steps.append(.packet(pkt, description: "Powering On #\(idx + 1)", waitAfter: 0.08))
        }
        steps.append(.packet(LedProtocol.brightnessCommand(100), description: "Brightness 100%", waitAfter: 0.15))
        steps.append(.packet(LedProtocol.colorCommand(RGBColor(r: 255, g: 0, b: 0), order: opts.pinOrder), description: "Red (#FF0000)", waitAfter: 1.0))
        steps.append(.packet(LedProtocol.colorCommand(RGBColor(r: 0, g: 255, b: 0), order: opts.pinOrder), description: "Green (#00FF00)", waitAfter: 1.0))
        steps.append(.packet(LedProtocol.colorCommand(RGBColor(r: 0, g: 0, b: 255), order: opts.pinOrder), description: "Blue (#0000FF)", waitAfter: 1.0))
        steps.append(.packet(LedProtocol.colorCommand(RGBColor(r: 255, g: 180, b: 95), order: opts.pinOrder), description: "Warm White (#FFB45F)", waitAfter: 0.4))
    default:
        return .failure(CLIError("Unknown command: \(opts.command)"))
    }

    return .success(steps)
}

// MARK: - Entry Point

switch parseOptions(CommandLine.arguments) {
case .failure(let err):
    fputs("Error: \(err.message)\n", stderr)
    exit(1)

case .success(let opts):
    switch opts.command {
    case "help":
        printUsage()
        exit(0)
    case "effects":
        printEffects()
        exit(0)
    case "about":
        guard isMenuBarAppRunning() else {
            fputs("RemoteLED menu bar app is not running. Launch it with: open RemoteLED.app\n", stderr)
            exit(1)
        }
        if forwardToRunningApp(IPCCommand(action: .about), verbose: opts.verbose) {
            print("Opened About RemoteLED window.")
            exit(0)
        } else {
            fputs("Error: Failed to open About window.\n", stderr)
            exit(1)
        }
    case "autostart":
        let sub = opts.arguments.first?.lowercased() ?? "status"
        switch sub {
        case "status":
            let state = LaunchAtLoginManager.isEnabled ? "ENABLED" : "DISABLED"
            print("Launch at login: \(state)")
            print("Plist path: \(LaunchAtLoginManager.plistURL.path)")
            exit(0)
        case "on":
            do {
                try LaunchAtLoginManager.setEnabled(true)
                print("Launch at login enabled.")
                print("Plist path: \(LaunchAtLoginManager.plistURL.path)")
                exit(0)
            } catch {
                fputs("Error: Could not enable launch at login: \(error.localizedDescription)\n", stderr)
                exit(1)
            }
        case "off":
            do {
                try LaunchAtLoginManager.setEnabled(false)
                print("Launch at login disabled.")
                exit(0)
            } catch {
                fputs("Error: Could not disable launch at login: \(error.localizedDescription)\n", stderr)
                exit(1)
            }
        default:
            fputs("Usage: remoteled autostart <on|off|status>\n", stderr)
            exit(1)
        }
    case "scan":
        let runner = DirectBleRunner(options: opts, steps: [], scanOnly: true)
        runner.run()
    default:
        let canForward = !opts.direct && opts.deviceFilter == nil && opts.command != "demo" && isMenuBarAppRunning()
        if canForward {
            switch buildIPCCommand(from: opts) {
            case .success(let cmd):
                if forwardToRunningApp(cmd, verbose: opts.verbose) {
                    print("Done: sent '\(opts.command)' command to RemoteLED app.")
                    exit(0)
                }
            case .failure(let err):
                fputs("Error: \(err.message)\n", stderr)
                exit(1)
            }
        }

        switch buildDirectSteps(from: opts) {
        case .failure(let err):
            fputs("Error: \(err.message)\n", stderr)
            exit(1)
        case .success(let steps):
            if opts.command == "demo" {
                print("Starting demo test (channel order: \(opts.pinOrder.label))…")
            }
            let runner = DirectBleRunner(options: opts, steps: steps, scanOnly: false)
            runner.run()
        }
    }
}
