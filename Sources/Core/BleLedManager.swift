import Foundation
import CoreBluetooth
import Combine
import AppKit

enum BleConnectionState: Equatable {
    case bluetoothOff
    case unauthorized
    case disconnected
    case scanning
    case connecting
    case connected

    var label: String {
        switch self {
        case .bluetoothOff: return "Bluetooth Off"
        case .unauthorized: return "Bluetooth Permission Required"
        case .disconnected: return "Disconnected"
        case .scanning: return "Scanning for LEDs…"
        case .connecting: return "Connecting…"
        case .connected: return "Connected"
        }
    }
}

struct DiscoveredLedDevice: Identifiable, Equatable {
    let id: UUID
    let rawName: String
    let displayName: String
    var rssi: Int
    let peripheral: CBPeripheral

    static func == (lhs: DiscoveredLedDevice, rhs: DiscoveredLedDevice) -> Bool {
        lhs.id == rhs.id && lhs.rawName == rhs.rawName && lhs.rssi == rhs.rssi
    }
}

final class BleLedManager: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    @Published var connectionState: BleConnectionState = .disconnected
    @Published var isScanning: Bool = false
    @Published var discoveredDevices: [DiscoveredLedDevice] = []
    @Published private(set) var connectedDeviceID: UUID?
    @Published var connectedDeviceName: String?
    @Published var connectedDeviceRSSI: Int?

    @Published var isPowerOn: Bool = true
    @Published var currentColor: RGBColor {
        didSet { scheduleSaveColor() }
    }
    @Published var brightness: Int {
        didSet { defaults.set(brightness, forKey: Keys.brightness) }
    }
    @Published var activeEffectId: UInt8?
    @Published var activeHardwareMode: UInt8?
    @Published var hardwareModeIndex: Int = 0
    @Published var effectSpeed: Int {
        didSet { defaults.set(effectSpeed, forKey: Keys.effectSpeed) }
    }
    @Published var pinOrder: PinOrder {
        didSet {
            defaults.set(pinOrder.rawValue, forKey: Keys.pinOrder)
            if connectionState == .connected && isPowerOn {
                if let effId = activeEffectId,
                   let eff = LedEffect.catalog.first(where: { $0.id == effId }) {
                    lastEffectFrameColor = nil
                    tickSoftwareEffect(effect: eff, dt: 0)
                } else if activeHardwareMode == nil {
                    sendCurrentColorPacket(live: false)
                }
            }
        }
    }
    @Published var powerProtocol: PowerProtocol {
        didSet { defaults.set(powerProtocol.rawValue, forKey: Keys.powerProtocol) }
    }
    @Published var useSoftwareDimming: Bool {
        didSet {
            defaults.set(useSoftwareDimming, forKey: Keys.useSoftwareDimming)
            if connectionState == .connected && isPowerOn && activeEffectId == nil {
                applyStaticColorAndBrightness(live: false)
            }
        }
    }
    @Published var autoReconnect: Bool {
        didSet { defaults.set(autoReconnect, forKey: Keys.autoReconnect) }
    }
    @Published var launchAtLogin: Bool
    @Published var favorites: [RGBColor] {
        didSet { saveFavorites() }
    }
    @Published var sleepTimerRemaining: Int?
    @Published private(set) var sleepTimerMinutes: Int?
    @Published var lastLogMessage: String = "Ready"

    private enum Keys {
        static let savedUUID = "remoteled.savedDeviceUUID"
        static let colorR = "remoteled.colorR"
        static let colorG = "remoteled.colorG"
        static let colorB = "remoteled.colorB"
        static let brightness = "remoteled.brightness"
        static let effectSpeed = "remoteled.effectSpeed"
        static let pinOrder = "remoteled.pinOrder"
        static let powerProtocol = "remoteled.powerProtocol"
        static let useSoftwareDimming = "remoteled.useSoftwareDimming"
        static let autoReconnect = "remoteled.autoReconnect"
        static let favorites = "remoteled.favorites"
    }

    private let defaults = UserDefaults.standard
    private var central: CBCentralManager!
    private var connectedPeripheral: CBPeripheral?
    private var writeCharacteristic: CBCharacteristic?
    private var notifyCharacteristic: CBCharacteristic?

    private var savedDeviceUUID: UUID? {
        get {
            guard let str = defaults.string(forKey: Keys.savedUUID) else { return nil }
            return UUID(uuidString: str)
        }
        set {
            if let uuid = newValue {
                defaults.set(uuid.uuidString, forKey: Keys.savedUUID)
            } else {
                defaults.removeObject(forKey: Keys.savedUUID)
            }
        }
    }

    private var userManuallyDisconnected = false
    private var autoConnectOnDiscovery = false
    private var ignoredDisconnects = Set<UUID>()
    private var scanStopWorkItem: DispatchWorkItem?
    private var reconnectWorkItem: DispatchWorkItem?
    private var connectTimeoutWorkItem: DispatchWorkItem?
    private var saveColorWorkItem: DispatchWorkItem?
    private var fallbackScanWorkItem: DispatchWorkItem?
    private var savedFallbackWorkItem: DispatchWorkItem?

    private var writeQueue: [Data] = []
    private var pendingLivePackets: [Data] = []
    private var lastWriteTime: Date = .distantPast
    private var flushScheduled = false
    private let minWriteInterval: TimeInterval = 0.055

    private var sleepTimer: Timer?
    private var effectTimer: Timer?
    private var effectPhase: Double = 0
    private var lastEffectFrameColor: RGBColor?
    private var wasInSoftwareEffect: Bool = false
    private var wakeObserver: NSObjectProtocol?

    override init() {
        let d = UserDefaults.standard
        if d.object(forKey: Keys.colorR) != nil {
            self.currentColor = RGBColor(
                r: UInt8(max(0, min(255, d.integer(forKey: Keys.colorR)))),
                g: UInt8(max(0, min(255, d.integer(forKey: Keys.colorG)))),
                b: UInt8(max(0, min(255, d.integer(forKey: Keys.colorB))))
            )
        } else {
            self.currentColor = RGBColor(r: 0xFF, g: 0xB4, b: 0x5F)
        }

        let storedBri = d.object(forKey: Keys.brightness) != nil ? d.integer(forKey: Keys.brightness) : 100
        self.brightness = max(1, min(100, storedBri))

        let storedSpeed = d.object(forKey: Keys.effectSpeed) != nil ? d.integer(forKey: Keys.effectSpeed) : 65
        self.effectSpeed = max(0, min(100, storedSpeed))

        if let orderRaw = d.string(forKey: Keys.pinOrder), let order = PinOrder(rawValue: orderRaw) {
            self.pinOrder = order
        } else {
            self.pinOrder = .rgb
        }

        if let protoRaw = d.string(forKey: Keys.powerProtocol), let proto = PowerProtocol(rawValue: protoRaw) {
            self.powerProtocol = proto
        } else {
            self.powerProtocol = .auto
        }

        self.useSoftwareDimming = d.object(forKey: Keys.useSoftwareDimming) != nil ? d.bool(forKey: Keys.useSoftwareDimming) : false
        self.autoReconnect = d.object(forKey: Keys.autoReconnect) != nil ? d.bool(forKey: Keys.autoReconnect) : true
        self.launchAtLogin = LaunchAtLoginManager.isEnabled

        if let favData = d.data(forKey: Keys.favorites),
           let decoded = try? JSONDecoder().decode([RGBColor].self, from: favData),
           decoded.count == 6 {
            self.favorites = decoded
        } else {
            self.favorites = [
                RGBColor(r: 0xFF, g: 0xB4, b: 0x5F),
                RGBColor(r: 0xFF, g: 0x00, b: 0x44),
                RGBColor(r: 0x00, g: 0xE5, b: 0xFF),
                RGBColor(r: 0x9D, g: 0x00, b: 0xFF),
                RGBColor(r: 0x00, g: 0xFF, b: 0x88),
                RGBColor(r: 0xFF, g: 0xF4, b: 0xE0)
            ]
        }

        super.init()

        self.central = CBCentralManager(delegate: self, queue: .main)
        self.wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self = self else { return }
            if self.autoReconnect && !self.userManuallyDisconnected && self.connectionState != .connected {
                self.lastLogMessage = "Reconnecting after sleep…"
                self.reconnect()
            }
        }
    }

    deinit {
        if let observer = wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        sleepTimer?.invalidate()
        effectTimer?.invalidate()
    }

    // MARK: - Persistence Helpers

    private func scheduleSaveColor() {
        saveColorWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.saveColorWorkItem = nil
            self?.saveColor()
        }
        saveColorWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    func flushPendingSaves() {
        saveColorWorkItem?.cancel()
        saveColorWorkItem = nil
        saveColor()
    }

    private func saveColor() {
        defaults.set(Int(currentColor.r), forKey: Keys.colorR)
        defaults.set(Int(currentColor.g), forKey: Keys.colorG)
        defaults.set(Int(currentColor.b), forKey: Keys.colorB)
    }

    private func saveFavorites() {
        if let encoded = try? JSONEncoder().encode(favorites) {
            defaults.set(encoded, forKey: Keys.favorites)
        }
    }

    // MARK: - Connection Management

    func startScan(autoConnect: Bool = false, duration: TimeInterval = 8.0) {
        guard central.state == .poweredOn else {
            updateStateForCentralState()
            return
        }

        scanStopWorkItem?.cancel()
        autoConnectOnDiscovery = autoConnect
        isScanning = true
        if connectionState != .connected && connectionState != .connecting {
            connectionState = .scanning
        }
        lastLogMessage = "Scanning for nearby RGB LEDs…"
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])

        let work = DispatchWorkItem { [weak self] in
            self?.stopScan()
        }
        scanStopWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    func stopScan() {
        scanStopWorkItem?.cancel()
        scanStopWorkItem = nil
        if isScanning {
            central.stopScan()
            isScanning = false
        }
        if connectionState == .scanning {
            connectionState = .disconnected
        }
    }

    func reconnect() {
        userManuallyDisconnected = false
        reconnectWorkItem?.cancel()
        reconnectWorkItem = nil
        connectTimeoutWorkItem?.cancel()
        connectTimeoutWorkItem = nil
        fallbackScanWorkItem?.cancel()
        savedFallbackWorkItem?.cancel()

        guard central.state == .poweredOn else {
            updateStateForCentralState()
            return
        }

        if let existing = connectedPeripheral {
            if existing.state == .connected || existing.state == .connecting {
                ignoredDisconnects.insert(existing.identifier)
            }
            central.cancelPeripheralConnection(existing)
            clearPeripheralState()
        }

        if let saved = savedDeviceUUID {
            let known = central.retrievePeripherals(withIdentifiers: [saved])
            if let p = known.first {
                lastLogMessage = "Connecting to saved device…"
                connect(to: p)
                let fallback = DispatchWorkItem { [weak self] in
                    guard let self = self, self.connectionState != .connected else { return }
                    self.startScan(autoConnect: true, duration: 10.0)
                }
                fallbackScanWorkItem = fallback
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: fallback)
                return
            }
        }

        startScan(autoConnect: true, duration: 10.0)
    }

    func connect(to device: DiscoveredLedDevice) {
        userManuallyDisconnected = false
        stopScan()
        connect(to: device.peripheral)
    }

    private func connect(to peripheral: CBPeripheral) {
        connectTimeoutWorkItem?.cancel()
        connectTimeoutWorkItem = nil
        fallbackScanWorkItem?.cancel()
        savedFallbackWorkItem?.cancel()
        if let current = connectedPeripheral, current.identifier != peripheral.identifier {
            if current.state == .connected || current.state == .connecting {
                ignoredDisconnects.insert(current.identifier)
            }
            central.cancelPeripheralConnection(current)
        }
        clearPeripheralState()
        connectedPeripheral = peripheral
        peripheral.delegate = self
        connectionState = .connecting
        let clean = LedProtocol.cleanDeviceName(peripheral.name ?? "MELK LED")
        lastLogMessage = "Connecting to \(clean)…"
        central.connect(peripheral, options: nil)

        let timeoutWork = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.connectTimeoutWorkItem = nil
            if self.connectionState == .connecting && self.connectedPeripheral?.identifier == peripheral.identifier {
                self.abortConnection("Connection timed out")
            }
        }
        connectTimeoutWorkItem = timeoutWork
        DispatchQueue.main.asyncAfter(deadline: .now() + 12.0, execute: timeoutWork)
    }

    private func abortConnection(_ reason: String) {
        connectTimeoutWorkItem?.cancel()
        connectTimeoutWorkItem = nil
        if let p = connectedPeripheral {
            ignoredDisconnects.insert(p.identifier)
            central.cancelPeripheralConnection(p)
        }
        clearPeripheralState()
        connectionState = .disconnected
        lastLogMessage = reason
        scheduleReconnectIfNeeded()
    }

    func disconnect() {
        userManuallyDisconnected = true
        reconnectWorkItem?.cancel()
        reconnectWorkItem = nil
        connectTimeoutWorkItem?.cancel()
        connectTimeoutWorkItem = nil
        fallbackScanWorkItem?.cancel()
        savedFallbackWorkItem?.cancel()
        stopScan()
        stopEffectTimer()
        if let p = connectedPeripheral {
            central.cancelPeripheralConnection(p)
        }
        clearPeripheralState()
        connectionState = .disconnected
        lastLogMessage = "Disconnected"
    }

    private func clearPeripheralState() {
        connectedPeripheral = nil
        writeCharacteristic = nil
        notifyCharacteristic = nil
        connectedDeviceID = nil
        connectedDeviceName = nil
        connectedDeviceRSSI = nil
        writeQueue.removeAll()
        pendingLivePackets.removeAll()
    }

    private func scheduleReconnectIfNeeded() {
        guard autoReconnect, !userManuallyDisconnected, central.state == .poweredOn else { return }
        reconnectWorkItem?.cancel()
        reconnectWorkItem = nil
        let work = DispatchWorkItem { [weak self] in
            self?.reconnectWorkItem = nil
            self?.reconnect()
        }
        reconnectWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: work)
    }

    // MARK: - LED Control API

    func setPower(_ on: Bool) {
        isPowerOn = on
        let packets = LedProtocol.powerCommands(on: on, mode: powerProtocol)
        enqueueDiscrete(packets)
        if on {
            if let effId = activeEffectId,
               let eff = LedEffect.catalog.first(where: { $0.id == effId }) {
                enqueueDiscrete([LedProtocol.brightnessCommand(100)])
                wasInSoftwareEffect = true
                lastEffectFrameColor = nil
                startEffectTimer(for: eff)
            } else if let hwMode = activeHardwareMode {
                var restore: [Data] = []
                if !useSoftwareDimming {
                    restore.append(LedProtocol.brightnessCommand(brightness))
                }
                restore.append(LedProtocol.effectCommand(effectId: hwMode))
                restore.append(LedProtocol.speedCommand(effectSpeed))
                enqueueDiscrete(restore)
            }
        } else {
            stopEffectTimer()
        }
        lastLogMessage = on ? "LED turned on" : "LED turned off"
    }

    func togglePower() {
        setPower(!isPowerOn)
    }

    func setColor(_ color: RGBColor, ensureOn: Bool = true) {
        let returningFromSoftware = wasInSoftwareEffect
        stopEffectTimer()
        currentColor = color
        activeEffectId = nil
        activeHardwareMode = nil
        wasInSoftwareEffect = false
        var packets: [Data] = []
        if ensureOn && !isPowerOn {
            isPowerOn = true
            packets.append(contentsOf: LedProtocol.powerCommands(on: true, mode: powerProtocol))
        }
        let targetColor = useSoftwareDimming ? color.scaled(by: brightness) : color
        packets.append(LedProtocol.colorCommand(targetColor, order: pinOrder))
        if !useSoftwareDimming || returningFromSoftware {
            if !useSoftwareDimming {
                packets.append(LedProtocol.brightnessCommand(brightness))
            }
        }
        enqueueDiscrete(packets)
        lastLogMessage = "Color: \(color.hexString)"
    }

    func setColorLive(_ color: RGBColor) {
        let returningFromSoftware = wasInSoftwareEffect
        stopEffectTimer()
        currentColor = color
        activeEffectId = nil
        activeHardwareMode = nil
        wasInSoftwareEffect = false
        var discrete: [Data] = []
        if !isPowerOn {
            isPowerOn = true
            discrete.append(contentsOf: LedProtocol.powerCommands(on: true, mode: powerProtocol))
        }
        if returningFromSoftware && !useSoftwareDimming {
            discrete.append(LedProtocol.brightnessCommand(brightness))
        }
        if !discrete.isEmpty {
            enqueueDiscrete(discrete)
        }
        let targetColor = useSoftwareDimming ? color.scaled(by: brightness) : color
        enqueueLive([LedProtocol.colorCommand(targetColor, order: pinOrder)])
    }

    func setBrightness(_ percent: Int) {
        let clamped = max(1, min(100, percent))
        brightness = clamped
        if !isPowerOn {
            isPowerOn = true
            enqueueDiscrete(LedProtocol.powerCommands(on: true, mode: powerProtocol))
        }
        if let effId = activeEffectId,
           let eff = LedEffect.catalog.first(where: { $0.id == effId }) {
            tickSoftwareEffect(effect: eff, dt: 0)
        } else if useSoftwareDimming && activeHardwareMode == nil {
            enqueueDiscrete([LedProtocol.colorCommand(currentColor.scaled(by: clamped), order: pinOrder)])
        } else {
            enqueueDiscrete([LedProtocol.brightnessCommand(clamped)])
        }
        lastLogMessage = "Brightness: \(clamped)%"
    }

    func setBrightnessLive(_ percent: Int) {
        let clamped = max(1, min(100, percent))
        brightness = clamped
        if let effId = activeEffectId,
           let eff = LedEffect.catalog.first(where: { $0.id == effId }) {
            tickSoftwareEffect(effect: eff, dt: 0)
        } else if useSoftwareDimming && activeHardwareMode == nil {
            enqueueLive([LedProtocol.colorCommand(currentColor.scaled(by: clamped), order: pinOrder)])
        } else {
            enqueueLive([LedProtocol.brightnessCommand(clamped)])
        }
    }

    func setEffect(_ effect: LedEffect) {
        stopEffectTimer()
        activeEffectId = effect.id
        activeHardwareMode = nil
        effectPhase = 0
        lastEffectFrameColor = nil

        var packets: [Data] = []
        if !isPowerOn {
            isPowerOn = true
            packets.append(contentsOf: LedProtocol.powerCommands(on: true, mode: powerProtocol))
        }
        if !wasInSoftwareEffect {
            packets.append(LedProtocol.brightnessCommand(100))
        }
        wasInSoftwareEffect = true
        if !packets.isEmpty {
            enqueueDiscrete(packets)
        }
        startEffectTimer(for: effect)
        lastLogMessage = "Effect: \(effect.name)"
    }

    func setHardwareMode(_ mode: Int) {
        let clamped = max(0, min(233, mode))
        let returningFromSoftware = wasInSoftwareEffect
        stopEffectTimer()
        hardwareModeIndex = clamped
        activeEffectId = nil
        activeHardwareMode = UInt8(clamped)
        wasInSoftwareEffect = false

        var packets: [Data] = []
        if !isPowerOn {
            isPowerOn = true
            packets.append(contentsOf: LedProtocol.powerCommands(on: true, mode: powerProtocol))
        }
        if returningFromSoftware && !useSoftwareDimming {
            packets.append(LedProtocol.brightnessCommand(brightness))
        }
        packets.append(LedProtocol.effectCommand(effectId: UInt8(clamped)))
        packets.append(LedProtocol.speedCommand(effectSpeed))
        enqueueDiscrete(packets)
        lastLogMessage = String(format: "Hardware Mode #%d (0x%02X)", clamped, clamped)
    }

    func setSpeed(_ percent: Int) {
        let clamped = max(0, min(100, percent))
        effectSpeed = clamped
        if activeHardwareMode != nil {
            enqueueDiscrete([LedProtocol.speedCommand(clamped)])
        }
        lastLogMessage = "Speed: \(clamped)%"
    }

    func setSpeedLive(_ percent: Int) {
        let clamped = max(0, min(100, percent))
        effectSpeed = clamped
        if activeHardwareMode != nil {
            enqueueLive([LedProtocol.speedCommand(clamped)])
        }
    }

    private func startEffectTimer(for effect: LedEffect) {
        stopEffectTimer()
        let interval: TimeInterval = 0.08
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            self?.tickSoftwareEffect(effect: effect, dt: interval)
        }
        RunLoop.main.add(timer, forMode: .common)
        effectTimer = timer
        tickSoftwareEffect(effect: effect, dt: 0)
    }

    private func stopEffectTimer() {
        effectTimer?.invalidate()
        effectTimer = nil
        lastEffectFrameColor = nil
    }

    private func tickSoftwareEffect(effect: LedEffect, dt: TimeInterval) {
        guard isPowerOn else { return }
        let s = Double(max(0, min(100, effectSpeed))) / 100.0
        let frameColor: RGBColor

        switch effect.kind {
        case .fade(let colors):
            guard !colors.isEmpty else { return }
            let rate = 0.12 + s * 1.4
            effectPhase += dt * rate
            if colors.count == 1 {
                frameColor = colors[0]
            } else {
                let total = floor(effectPhase)
                let idx = Int(total) % colors.count
                let nextIdx = (idx + 1) % colors.count
                let rawT = effectPhase - total
                let easedT = 0.5 - 0.5 * cos(rawT * .pi)
                frameColor = colors[idx].interpolated(to: colors[nextIdx], t: easedT)
            }

        case .jump(let colors):
            guard !colors.isEmpty else { return }
            let rate = 0.35 + s * 4.0
            effectPhase += dt * rate
            let idx = Int(floor(effectPhase)) % colors.count
            frameColor = colors[idx]

        case .pulse(let baseColor):
            let rate = 0.15 + s * 1.1
            effectPhase += dt * rate
            let wave = 0.5 - 0.5 * cos(effectPhase * 2.0 * .pi)
            let level = 0.06 + 0.94 * pow(wave, 1.4)
            frameColor = baseColor.scaled(byFraction: level)

        case .strobe(let colors):
            guard !colors.isEmpty else { return }
            let rate = 1.5 + s * 6.5
            effectPhase += dt * rate
            let step = Int(floor(effectPhase))
            if step % 2 == 0 {
                let idx = (step / 2) % colors.count
                frameColor = colors[idx]
            } else {
                frameColor = RGBColor(r: 0, g: 0, b: 0)
            }
        }

        let finalColor = frameColor.scaled(by: brightness)
        if finalColor != lastEffectFrameColor {
            lastEffectFrameColor = finalColor
            enqueueLive([LedProtocol.colorCommand(finalColor, order: pinOrder)])
        }
    }

    func sendRaw(_ data: Data) {
        enqueueDiscrete([data])
        lastLogMessage = "Raw packet: \(LedProtocol.formatHex(data))"
    }

    func saveFavorite(at index: Int) {
        guard favorites.indices.contains(index) else { return }
        favorites[index] = currentColor
        lastLogMessage = "Favorite #\(index + 1) saved"
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try LaunchAtLoginManager.setEnabled(enabled)
            launchAtLogin = LaunchAtLoginManager.isEnabled
            lastLogMessage = launchAtLogin ? "Launch at login enabled" : "Launch at login disabled"
        } catch {
            launchAtLogin = LaunchAtLoginManager.isEnabled
            lastLogMessage = "Launch at login error: \(error.localizedDescription)"
        }
    }

    // MARK: - Sleep Timer

    func setSleepTimer(minutes: Int?) {
        sleepTimer?.invalidate()
        sleepTimer = nil
        guard let minutes = minutes, minutes > 0 else {
            sleepTimerMinutes = nil
            sleepTimerRemaining = nil
            lastLogMessage = "Sleep timer off"
            return
        }
        sleepTimerMinutes = minutes
        sleepTimerRemaining = minutes * 60
        lastLogMessage = "Sleep timer set for \(minutes) min"
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] timer in
            guard let self = self else {
                timer.invalidate()
                return
            }
            guard let remaining = self.sleepTimerRemaining else {
                timer.invalidate()
                return
            }
            if remaining <= 1 {
                timer.invalidate()
                self.sleepTimer = nil
                self.sleepTimerMinutes = nil
                self.sleepTimerRemaining = nil
                self.setPower(false)
                self.lastLogMessage = "Sleep timer ended — LED turned off"
            } else {
                self.sleepTimerRemaining = remaining - 1
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        sleepTimer = timer
    }

    // MARK: - IPC Command Handling

    func handleIPCCommand(_ cmd: IPCCommand) {
        if let order = cmd.pinOrder {
            pinOrder = order
        }
        if let proto = cmd.powerProtocol {
            powerProtocol = proto
        }
        switch cmd.action {
        case .on:
            setPower(true)
        case .off:
            setPower(false)
        case .toggle:
            togglePower()
        case .color:
            if let hex = cmd.colorHex, let parsed = LedProtocol.namedColor(hex) {
                setColor(parsed)
            }
        case .brightness:
            if let b = cmd.brightness {
                setBrightness(b)
            }
        case .effect:
            if let effStr = cmd.effect {
                if let spd = cmd.speed {
                    effectSpeed = max(0, min(100, spd))
                }
                if let eff = LedEffect.find(effStr) {
                    setEffect(eff)
                } else if let rawByte = LedProtocol.parseRawEffectByte(effStr) {
                    setHardwareMode(Int(rawByte))
                }
            }
        case .speed:
            if let spd = cmd.speed {
                setSpeed(spd)
            }
        case .raw:
            if let rawStr = cmd.rawHex, let data = LedProtocol.parseHexBytes(rawStr) {
                sendRaw(data)
            }
        case .reconnect:
            reconnect()
        case .disconnect:
            disconnect()
        case .about:
            break
        }
    }

    // MARK: - Throttled Write Queue

    private func applyStaticColorAndBrightness(live: Bool) {
        let targetColor = useSoftwareDimming ? currentColor.scaled(by: brightness) : currentColor
        var packets = [LedProtocol.colorCommand(targetColor, order: pinOrder)]
        if !useSoftwareDimming {
            packets.append(LedProtocol.brightnessCommand(brightness))
        }
        if live {
            enqueueLive(packets)
        } else {
            enqueueDiscrete(packets)
        }
    }

    private func sendCurrentColorPacket(live: Bool) {
        let targetColor = useSoftwareDimming ? currentColor.scaled(by: brightness) : currentColor
        let packet = LedProtocol.colorCommand(targetColor, order: pinOrder)
        if live {
            enqueueLive([packet])
        } else {
            enqueueDiscrete([packet])
        }
    }

    private func enqueueDiscrete(_ packets: [Data]) {
        guard !packets.isEmpty else { return }
        pendingLivePackets.removeAll()
        writeQueue.append(contentsOf: packets)
        pumpWriteQueue()
    }

    private func enqueueLive(_ packets: [Data]) {
        guard !packets.isEmpty else { return }
        pendingLivePackets = packets
        pumpWriteQueue()
    }

    private func pumpWriteQueue() {
        guard !flushScheduled else { return }
        let now = Date()
        let elapsed = now.timeIntervalSince(lastWriteTime)
        if elapsed >= minWriteInterval {
            flushNextPacket()
        } else {
            flushScheduled = true
            let delay = minWriteInterval - elapsed
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self = self else { return }
                self.flushScheduled = false
                self.flushNextPacket()
            }
        }
    }

    private func flushNextPacket() {
        let packet: Data?
        if !writeQueue.isEmpty {
            packet = writeQueue.removeFirst()
        } else if !pendingLivePackets.isEmpty {
            packet = pendingLivePackets.removeFirst()
        } else {
            packet = nil
        }

        guard let data = packet else { return }
        writeToPeripheral(data)
        lastWriteTime = Date()

        if !writeQueue.isEmpty || !pendingLivePackets.isEmpty {
            flushScheduled = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.060) { [weak self] in
                guard let self = self else { return }
                self.flushScheduled = false
                self.flushNextPacket()
            }
        }
    }

    private func writeToPeripheral(_ data: Data) {
        guard let p = connectedPeripheral, let char = writeCharacteristic else {
            if connectionState == .disconnected && autoReconnect && !userManuallyDisconnected && reconnectWorkItem == nil {
                scheduleReconnectIfNeeded()
            }
            return
        }
        let writeType: CBCharacteristicWriteType = char.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
        p.writeValue(data, for: char, type: writeType)
    }

    // MARK: - CBCentralManagerDelegate

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        updateStateForCentralState()
    }

    private func updateStateForCentralState() {
        switch central.state {
        case .poweredOn:
            if autoReconnect && !userManuallyDisconnected && connectionState != .connected && connectionState != .connecting {
                reconnect()
            } else if connectionState == .bluetoothOff || connectionState == .unauthorized {
                connectionState = .disconnected
            }
        case .unauthorized:
            connectionState = .unauthorized
            isScanning = false
            lastLogMessage = "Allow Bluetooth in System Settings"
        case .poweredOff:
            clearPeripheralState()
            isScanning = false
            connectionState = .bluetoothOff
            lastLogMessage = "Mac Bluetooth is off"
        default:
            isScanning = false
            if connectionState != .connected {
                connectionState = .disconnected
            }
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let rawName = peripheral.name ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? ""
        let services = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? []
        let hasFFF0 = services.contains(where: { $0.uuidString.uppercased() == LedProtocol.serviceUUID })
        guard LedProtocol.isSupportedDeviceName(rawName) || hasFFF0 else { return }

        let rssiValue = RSSI.intValue == 127 ? -99 : RSSI.intValue
        let display = rawName.isEmpty ? "LED (\(peripheral.identifier.uuidString.prefix(6)))" : LedProtocol.cleanDeviceName(rawName)
        let entry = DiscoveredLedDevice(
            id: peripheral.identifier,
            rawName: rawName.isEmpty ? display : rawName,
            displayName: display,
            rssi: rssiValue,
            peripheral: peripheral
        )

        if let idx = discoveredDevices.firstIndex(where: { $0.id == entry.id }) {
            discoveredDevices[idx] = entry
        } else {
            discoveredDevices.append(entry)
        }
        discoveredDevices.sort { $0.rssi > $1.rssi }

        if autoConnectOnDiscovery && connectionState != .connected && connectionState != .connecting {
            if let saved = savedDeviceUUID {
                if entry.id == saved {
                    autoConnectOnDiscovery = false
                    stopScan()
                    connect(to: peripheral)
                } else if savedFallbackWorkItem == nil {
                    let fallback = DispatchWorkItem { [weak self] in
                        guard let self = self,
                              self.autoConnectOnDiscovery,
                              self.connectionState != .connected,
                              self.connectionState != .connecting,
                              let best = self.discoveredDevices.first else { return }
                        self.autoConnectOnDiscovery = false
                        self.stopScan()
                        self.connect(to: best.peripheral)
                    }
                    savedFallbackWorkItem = fallback
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: fallback)
                }
            } else {
                autoConnectOnDiscovery = false
                stopScan()
                connect(to: peripheral)
            }
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        ignoredDisconnects.remove(peripheral.identifier)
        savedDeviceUUID = peripheral.identifier
        connectedDeviceID = peripheral.identifier
        let raw = peripheral.name ?? "MELK LED"
        connectedDeviceName = LedProtocol.cleanDeviceName(raw)
        lastLogMessage = "Discovering services…"
        peripheral.delegate = self
        peripheral.discoverServices([CBUUID(string: LedProtocol.serviceUUID)])
        peripheral.readRSSI()
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        if let cur = connectedPeripheral, cur.identifier != peripheral.identifier { return }
        connectTimeoutWorkItem?.cancel()
        connectTimeoutWorkItem = nil
        clearPeripheralState()
        connectionState = .disconnected
        lastLogMessage = "Connection failed: \(error?.localizedDescription ?? "unknown error")"
        scheduleReconnectIfNeeded()
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        if ignoredDisconnects.remove(peripheral.identifier) != nil { return }
        if let cur = connectedPeripheral, cur.identifier != peripheral.identifier { return }
        connectTimeoutWorkItem?.cancel()
        connectTimeoutWorkItem = nil
        let wasManual = userManuallyDisconnected
        stopEffectTimer()
        clearPeripheralState()
        connectionState = .disconnected
        lastLogMessage = wasManual ? "Disconnected" : "Connection lost, reconnecting…"
        if !wasManual {
            scheduleReconnectIfNeeded()
        }
    }

    // MARK: - CBPeripheralDelegate

    func peripheral(_ peripheral: CBPeripheral, didReadRSSI RSSI: NSNumber, error: Error?) {
        if error == nil && RSSI.intValue != 127 {
            connectedDeviceRSSI = RSSI.intValue
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard error == nil,
              let services = peripheral.services,
              let fff0 = services.first(where: { $0.uuid.uuidString.uppercased() == LedProtocol.serviceUUID }) else {
            abortConnection("Service FFF0 not found")
            return
        }
        peripheral.discoverCharacteristics([
            CBUUID(string: LedProtocol.writeCharUUID),
            CBUUID(string: LedProtocol.notifyCharUUID)
        ], for: fff0)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard error == nil else {
            abortConnection("LED characteristic not found")
            return
        }
        for char in service.characteristics ?? [] {
            let uuid = char.uuid.uuidString.uppercased()
            if uuid == LedProtocol.writeCharUUID {
                writeCharacteristic = char
            } else if uuid == LedProtocol.notifyCharUUID {
                notifyCharacteristic = char
                if char.properties.contains(.notify) {
                    peripheral.setNotifyValue(true, for: char)
                }
            }
        }
        if writeCharacteristic != nil {
            connectTimeoutWorkItem?.cancel()
            connectTimeoutWorkItem = nil
            connectionState = .connected
            if let name = connectedDeviceName {
                lastLogMessage = "\(name) ready"
            } else {
                lastLogMessage = "Ready for LED control"
            }
            if isPowerOn,
               let effId = activeEffectId,
               let eff = LedEffect.catalog.first(where: { $0.id == effId }) {
                enqueueDiscrete([LedProtocol.brightnessCommand(100)])
                wasInSoftwareEffect = true
                lastEffectFrameColor = nil
                startEffectTimer(for: eff)
            }
        } else {
            abortConnection("LED characteristic not found")
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        // Optional telemetry/notifications from FFF4
    }
}
