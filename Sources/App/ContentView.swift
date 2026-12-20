import SwiftUI
import AppKit

enum MainTab: String, CaseIterable, Identifiable {
    case color = "Color"
    case effects = "Effects"
    case settings = "Settings"

    var id: String { rawValue }
}

struct ContentView: View {
    @ObservedObject var manager: BleLedManager
    @State private var selectedTab: MainTab = .color
    @State private var hexInput: String = "#FFB45F"
    @State private var selectedFavSlot: Int = 0

    var body: some View {
        VStack(spacing: 0) {
            headerView
            if manager.connectionState == .unauthorized {
                bluetoothPermissionBanner
            }
            Picker("", selection: $selectedTab) {
                ForEach(MainTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 14)
            .padding(.bottom, 10)

            Divider()

            Group {
                switch selectedTab {
                case .color:
                    colorTab
                case .effects:
                    effectsTab
                case .settings:
                    settingsTab
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            Divider()
            footerView
        }
        .frame(width: 320, height: 500)
        .background(Color(NSColor.windowBackgroundColor))
        .onAppear {
            hexInput = manager.currentColor.hexString
        }
        .onReceive(manager.$currentColor) { newColor in
            let formatted = newColor.hexString
            if hexInput.uppercased() != formatted {
                hexInput = formatted
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .openSettingsRequested)) { _ in
            selectedTab = .settings
        }
    }

    // MARK: - Header

    private var headerView: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(statusDotColor)
                .frame(width: 9, height: 9)

            VStack(alignment: .leading, spacing: 1) {
                Text(manager.connectedDeviceName ?? "MELK-OA21")
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)

                Text(statusSubtitle)
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            Button(action: {
                if manager.connectionState == .connected {
                    manager.disconnect()
                } else {
                    manager.reconnect()
                }
            }) {
                Image(systemName: manager.connectionState == .connected ? "eject.circle" : "arrow.clockwise")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.secondary)
            }
            .buttonStyle(.plain)
            .help(manager.connectionState == .connected ? "Disconnect" : "Reconnect")

            Button(action: {
                manager.togglePower()
            }) {
                HStack(spacing: 5) {
                    Image(systemName: "power")
                        .font(.system(size: 11.5, weight: .bold))
                    Text(manager.isPowerOn ? "On" : "Off")
                        .font(.system(size: 12, weight: .semibold))
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(
                    Capsule()
                        .fill(manager.isPowerOn ? manager.currentColor.swiftUIColor.opacity(0.24) : Color.secondary.opacity(0.15))
                )
                .overlay(
                    Capsule()
                        .stroke(manager.isPowerOn ? manager.currentColor.swiftUIColor.opacity(0.85) : Color.secondary.opacity(0.35), lineWidth: 1)
                )
                .foregroundColor(manager.isPowerOn ? .primary : .secondary)
            }
            .buttonStyle(.plain)
            .shadow(color: manager.isPowerOn ? manager.currentColor.swiftUIColor.opacity(0.35) : .clear, radius: 6, x: 0, y: 0)
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 10)
    }

    private var bluetoothPermissionBanner: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(.orange)
                .font(.system(size: 13))
            VStack(alignment: .leading, spacing: 4) {
                Text("Bluetooth access is required. Enable RemoteLED in System Settings > Privacy & Security > Bluetooth.")
                    .font(.system(size: 10.5))
                    .fixedSize(horizontal: false, vertical: true)
                Button("Open System Settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .font(.system(size: 10.5, weight: .medium))
            }
        }
        .padding(8)
        .background(Color.orange.opacity(0.12))
        .cornerRadius(8)
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
    }

    private var statusDotColor: Color {
        switch manager.connectionState {
        case .connected: return .green
        case .scanning, .connecting: return .orange
        case .bluetoothOff, .unauthorized: return .red
        case .disconnected: return .gray
        }
    }

    private var statusSubtitle: String {
        if manager.connectionState == .connected {
            if let effId = manager.activeEffectId,
               let eff = LedEffect.catalog.first(where: { $0.id == effId }) {
                return "Connected · \(eff.name)"
            }
            if let hw = manager.activeHardwareMode {
                return "Connected · HW Mode #\(hw)"
            }
            return "Connected · \(manager.currentColor.hexString)"
        }
        return manager.connectionState.label
    }

    // MARK: - Color Tab

    private var colorTab: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 12) {
                ColorSpectrumPad(
                    selectedColor: $manager.currentColor,
                    onLiveChange: { manager.setColorLive($0) },
                    onCommit: { manager.setColor($0) }
                )

                brightnessControl

                VStack(alignment: .leading, spacing: 6) {
                    Text("Presets")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.secondary)

                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
                        ForEach(ColorPreset.defaults) { preset in
                            Button(action: {
                                manager.setColor(preset.color)
                            }) {
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(preset.color.swiftUIColor)
                                    .frame(height: 26)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .stroke(
                                                manager.activeEffectId == nil && manager.currentColor == preset.color
                                                    ? Color.primary
                                                    : Color.primary.opacity(0.15),
                                                lineWidth: manager.activeEffectId == nil && manager.currentColor == preset.color ? 2 : 0.8
                                            )
                                    )
                            }
                            .buttonStyle(.plain)
                            .help(preset.name)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(manager.currentColor.swiftUIColor)
                            .frame(width: 24, height: 24)
                            .overlay(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .stroke(Color.primary.opacity(0.18), lineWidth: 1)
                            )

                        TextField("#RRGGBB", text: $hexInput)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12, design: .monospaced))
                            .onSubmit {
                                applyHexInput()
                            }

                        Button("Apply") {
                            applyHexInput()
                        }
                        .controlSize(.small)
                    }

                    HStack(spacing: 8) {
                        Text("Favorites")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(.secondary)

                        Spacer()

                        ForEach(0..<manager.favorites.count, id: \.self) { idx in
                            let fav = manager.favorites[idx]
                            Circle()
                                .fill(fav.swiftUIColor)
                                .frame(width: 20, height: 20)
                                .overlay(
                                    Circle()
                                        .stroke(selectedFavSlot == idx ? Color.primary : Color.primary.opacity(0.2), lineWidth: selectedFavSlot == idx ? 1.8 : 0.8)
                                )
                                .onTapGesture {
                                    selectedFavSlot = idx
                                    manager.setColor(fav)
                                }
                                .onLongPressGesture(minimumDuration: 0.45) {
                                    selectedFavSlot = idx
                                    manager.saveFavorite(at: idx)
                                }
                                .contextMenu {
                                    Button("Save Current Color Here") {
                                        selectedFavSlot = idx
                                        manager.saveFavorite(at: idx)
                                    }
                                }
                                .help("Click: Apply · Long-press / Right-click: Save Current Color")
                        }

                        Button(action: {
                            manager.saveFavorite(at: selectedFavSlot)
                            selectedFavSlot = (selectedFavSlot + 1) % max(1, manager.favorites.count)
                        }) {
                            Image(systemName: "plus.circle")
                                .font(.system(size: 14))
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Save current color to selected favorite slot")
                    }
                }
            }
            .padding(14)
        }
    }

    private func applyHexInput() {
        if let parsed = RGBColor(hex: hexInput) {
            manager.setColor(parsed)
        } else {
            hexInput = manager.currentColor.hexString
        }
    }

    // MARK: - Effects Tab

    private var effectsTab: some View {
        VStack(spacing: 10) {
            ScrollView(.vertical, showsIndicators: true) {
                VStack(spacing: 10) {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                        ForEach(LedEffect.catalog) { effect in
                            let isActive = manager.activeEffectId == effect.id
                            Button(action: {
                                manager.setEffect(effect)
                            }) {
                                VStack(alignment: .leading, spacing: 5) {
                                    LinearGradient(
                                        colors: effect.previewHexes.compactMap { RGBColor(hex: $0)?.swiftUIColor },
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                    .frame(height: 10)
                                    .clipShape(Capsule())

                                    Text(effect.name)
                                        .font(.system(size: 11, weight: isActive ? .semibold : .medium))
                                        .foregroundColor(.primary)
                                        .lineLimit(1)
                                }
                                .padding(8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(isActive ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.04))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .stroke(isActive ? Color.accentColor : Color.primary.opacity(0.1), lineWidth: isActive ? 1.5 : 0.8)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    // Hardware IC Mode Explorer (0-233)
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Hardware IC Mode (0–233)")
                                .font(.system(size: 10.5, weight: .semibold))
                            Text(String(format: "#%d (0x%02X)", manager.hardwareModeIndex, manager.hardwareModeIndex))
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundColor(manager.activeHardwareMode != nil ? .accentColor : .secondary)
                        }

                        Spacer()

                        Button("-") {
                            let next = max(0, manager.hardwareModeIndex - 1)
                            manager.setHardwareMode(next)
                        }
                        .controlSize(.small)

                        Button("+") {
                            let next = min(233, manager.hardwareModeIndex + 1)
                            manager.setHardwareMode(next)
                        }
                        .controlSize(.small)

                        Button("Apply") {
                            manager.setHardwareMode(manager.hardwareModeIndex)
                        }
                        .controlSize(.small)
                    }
                    .padding(9)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(manager.activeHardwareMode != nil ? Color.accentColor.opacity(0.10) : Color.primary.opacity(0.04))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(manager.activeHardwareMode != nil ? Color.accentColor : Color.primary.opacity(0.1), lineWidth: manager.activeHardwareMode != nil ? 1.2 : 0.8)
                    )
                }
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 4)
            }

            VStack(spacing: 8) {
                speedControl
                brightnessControl
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 12)
        }
    }

    // MARK: - Settings Tab

    private var settingsTab: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 12) {
                // Devices section
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Bluetooth Devices")
                            .font(.system(size: 11.5, weight: .semibold))
                        Spacer()
                        if manager.isScanning {
                            ProgressView()
                                .controlSize(.small)
                        }
                        Button(manager.isScanning ? "Scanning" : "Scan") {
                            manager.startScan(autoConnect: false, duration: 8.0)
                        }
                        .controlSize(.small)
                        .disabled(manager.isScanning)
                    }

                    if manager.discoveredDevices.isEmpty {
                        Text(manager.connectionState == .connected ? "Connected to current device. Click Scan to find other LEDs." : "No devices found yet. Click Scan.")
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(manager.discoveredDevices) { device in
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(device.displayName)
                                        .font(.system(size: 11.5, weight: .medium))
                                    Text("\(device.rssi) dBm")
                                        .font(.system(size: 10))
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                if manager.connectionState == .connected && manager.connectedDeviceID == device.id {
                                    Text("Connected")
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .foregroundColor(.green)
                                } else {
                                    Button("Connect") {
                                        manager.connect(to: device)
                                    }
                                    .controlSize(.small)
                                }
                            }
                            .padding(.vertical, 3)
                        }
                    }
                }
                .padding(10)
                .background(Color.primary.opacity(0.04))
                .cornerRadius(9)

                // Pin Order & Test
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Color Channel Order")
                            .font(.system(size: 11.5, weight: .semibold))
                        Spacer()
                        Picker("", selection: $manager.pinOrder) {
                            ForEach(PinOrder.allCases) { order in
                                Text(order.label).tag(order)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 95)
                    }

                    Text("If colors appear swapped, test below and choose the matching order (e.g. GRB):")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)

                    HStack(spacing: 6) {
                        Button("Test Red") {
                            manager.setColor(RGBColor(r: 255, g: 0, b: 0))
                        }
                        .controlSize(.small)
                        Button("Test Green") {
                            manager.setColor(RGBColor(r: 0, g: 255, b: 0))
                        }
                        .controlSize(.small)
                        Button("Test Blue") {
                            manager.setColor(RGBColor(r: 0, g: 0, b: 255))
                        }
                        .controlSize(.small)
                    }
                }
                .padding(10)
                .background(Color.primary.opacity(0.04))
                .cornerRadius(9)

                // Protocol & Options
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Power Protocol")
                            .font(.system(size: 11.5, weight: .semibold))
                        Spacer()
                        Picker("", selection: $manager.powerProtocol) {
                            ForEach(PowerProtocol.allCases) { proto in
                                Text(proto.displayName).tag(proto)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 155)
                    }

                    Toggle("Software Dimming (Soft Dim)", isOn: $manager.useSoftwareDimming)
                        .font(.system(size: 11.5))

                    Toggle("Auto-Reconnect", isOn: $manager.autoReconnect)
                        .font(.system(size: 11.5))

                    Toggle("Launch at Login", isOn: Binding(
                        get: { manager.launchAtLogin },
                        set: { manager.setLaunchAtLogin($0) }
                    ))
                    .font(.system(size: 11.5))
                }
                .padding(10)
                .background(Color.primary.opacity(0.04))
                .cornerRadius(9)

                // Sleep Timer
                VStack(alignment: .leading, spacing: 8) {
                    Text("Sleep Timer")
                        .font(.system(size: 11.5, weight: .semibold))

                    HStack(spacing: 6) {
                        sleepButton("Off", minutes: nil)
                        sleepButton("15m", minutes: 15)
                        sleepButton("30m", minutes: 30)
                        sleepButton("60m", minutes: 60)
                    }
                }
                .padding(10)
                .background(Color.primary.opacity(0.04))
                .cornerRadius(9)

                Button("About RemoteLED…") {
                    NotificationCenter.default.post(name: .openAboutRequested, object: nil)
                }
                .controlSize(.small)
                .frame(maxWidth: .infinity)
            }
            .padding(14)
        }
    }

    private func sleepButton(_ title: String, minutes: Int?) -> some View {
        let isSelected = manager.sleepTimerMinutes == minutes
        return Group {
            if isSelected {
                Button(title) {
                    manager.setSleepTimer(minutes: minutes)
                }
                .buttonStyle(.borderedProminent)
            } else {
                Button(title) {
                    manager.setSleepTimer(minutes: minutes)
                }
                .buttonStyle(.bordered)
            }
        }
        .controlSize(.small)
        .frame(maxWidth: .infinity)
    }

    // MARK: - Shared Sliders

    private var brightnessControl: some View {
        HStack(spacing: 8) {
            Image(systemName: "sun.min")
                .font(.system(size: 11))
                .foregroundColor(.secondary)

            Slider(
                value: Binding(
                    get: { Double(manager.brightness) },
                    set: { manager.setBrightnessLive(Int($0.rounded())) }
                ),
                in: 1...100,
                step: 1,
                onEditingChanged: { editing in
                    if !editing {
                        manager.setBrightness(manager.brightness)
                    }
                }
            )

            Image(systemName: "sun.max.fill")
                .font(.system(size: 12))
                .foregroundColor(.secondary)

            Text("\(manager.brightness)%")
                .font(.system(size: 11, design: .monospaced))
                .frame(width: 36, alignment: .trailing)
        }
    }

    private var speedControl: some View {
        HStack(spacing: 8) {
            Image(systemName: "tortoise.fill")
                .font(.system(size: 10.5))
                .foregroundColor(.secondary)

            Slider(
                value: Binding(
                    get: { Double(manager.effectSpeed) },
                    set: { manager.setSpeedLive(Int($0.rounded())) }
                ),
                in: 0...100,
                step: 1,
                onEditingChanged: { editing in
                    if !editing {
                        manager.setSpeed(manager.effectSpeed)
                    }
                }
            )

            Image(systemName: "hare.fill")
                .font(.system(size: 10.5))
                .foregroundColor(.secondary)

            Text("\(manager.effectSpeed)%")
                .font(.system(size: 11, design: .monospaced))
                .frame(width: 36, alignment: .trailing)
        }
    }

    // MARK: - Footer

    private var footerView: some View {
        HStack(spacing: 8) {
            if let remaining = manager.sleepTimerRemaining {
                Label(formatDuration(remaining), systemImage: "moon.zzz.fill")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundColor(.orange)
            } else {
                Text(footerStatusText)
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            Button("About") {
                NotificationCenter.default.post(name: .openAboutRequested, object: nil)
            }
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .medium))
            .foregroundColor(.secondary)

            Text("·")
                .font(.system(size: 11))
                .foregroundColor(.secondary.opacity(0.6))

            Button("Quit") {
                NSApplication.shared.terminate(nil)
            }
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .medium))
            .foregroundColor(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private var footerStatusText: String {
        if let rssi = manager.connectedDeviceRSSI, manager.connectionState == .connected {
            return "\(manager.lastLogMessage) · \(rssi) dBm"
        }
        return manager.lastLogMessage
    }

    private func formatDuration(_ seconds: Int) -> String {
        let mins = seconds / 60
        let secs = seconds % 60
        return String(format: "%02d:%02d", mins, secs)
    }
}
