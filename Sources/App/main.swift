import AppKit
import SwiftUI
import Combine

private struct StatusIconKey: Equatable {
    let state: BleConnectionState
    let powerOn: Bool
    let hasEffect: Bool
    let color: RGBColor?
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var aboutWindow: NSWindow?
    private let manager = BleLedManager()
    private var cancellables = Set<AnyCancellable>()
    private var ipcObserver: NSObjectProtocol?
    private var localObservers: [NSObjectProtocol] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        LaunchAtLoginManager.syncPathIfEnabled()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(handleStatusBarClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = "RemoteLED — Bluetooth RGB LED Controller"
        }

        popover = NSPopover()
        popover.contentSize = NSSize(width: 320, height: 500)
        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = NSHostingController(rootView: ContentView(manager: manager))

        Publishers.CombineLatest4(
            manager.$connectionState,
            manager.$isPowerOn,
            manager.$currentColor,
            Publishers.CombineLatest(manager.$activeEffectId, manager.$activeHardwareMode)
        )
        .map { state, powerOn, color, effectState in
            let hasEffect = effectState.0 != nil || effectState.1 != nil
            return StatusIconKey(
                state: state,
                powerOn: powerOn,
                hasEffect: hasEffect,
                color: hasEffect ? nil : color
            )
        }
        .removeDuplicates()
        .receive(on: DispatchQueue.main)
        .sink { [weak self] key in
            self?.updateStatusIcon(
                state: key.state,
                powerOn: key.powerOn,
                color: key.color ?? RGBColor(r: 0, g: 0, b: 0),
                hasEffect: key.hasEffect
            )
        }
        .store(in: &cancellables)

        ipcObserver = DistributedNotificationCenter.default().addObserver(
            forName: LedProtocol.ipcNotificationName,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self = self,
                  let json = notification.object as? String,
                  let data = json.data(using: .utf8),
                  let cmd = try? JSONDecoder().decode(IPCCommand.self, from: data) else {
                return
            }
            if cmd.action == .about {
                self.openAboutWindow()
            } else {
                self.manager.handleIPCCommand(cmd)
            }
        }

        let aboutObs = NotificationCenter.default.addObserver(
            forName: .openAboutRequested,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.openAboutWindow()
        }
        localObservers.append(aboutObs)

        let settingsObs = NotificationCenter.default.addObserver(
            forName: .openSettingsRequested,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.openPopoverSettings()
        }
        localObservers.append(settingsObs)
    }

    func applicationWillTerminate(_ notification: Notification) {
        manager.flushPendingSaves()
        if let observer = ipcObserver {
            DistributedNotificationCenter.default().removeObserver(observer)
        }
        for observer in localObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        localObservers.removeAll()
    }

    private func updateStatusIcon(state: BleConnectionState, powerOn: Bool, color: RGBColor, hasEffect: Bool) {
        guard let button = statusItem.button else { return }

        let image = MenuBarIcon.make(state: state, powerOn: powerOn, color: color, hasEffect: hasEffect)
        if state != .connected {
            image.accessibilityDescription = "RemoteLED Disconnected"
        } else if !powerOn {
            image.accessibilityDescription = "RemoteLED Off"
        } else {
            image.accessibilityDescription = "RemoteLED On"
        }
        button.image = image
    }

    @objc private func handleStatusBarClick(_ sender: NSStatusBarButton) {
        if let event = NSApp.currentEvent,
           event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            if popover.isShown {
                popover.performClose(sender)
            }
            NSMenu.popUpContextMenu(buildQuickMenu(), with: event, for: sender)
            return
        }
        togglePopover(sender)
    }

    private func togglePopover(_ sender: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(sender)
        } else {
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    private func buildQuickMenu() -> NSMenu {
        let menu = NSMenu()

        let powerTitle = manager.isPowerOn ? "Turn LED Off" : "Turn LED On"
        let powerItem = NSMenuItem(title: powerTitle, action: #selector(menuTogglePower), keyEquivalent: "")
        powerItem.target = self
        menu.addItem(powerItem)

        menu.addItem(.separator())

        for preset in ColorPreset.defaults {
            let item = NSMenuItem(title: preset.name, action: #selector(menuSelectColor(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = preset.color.hexString
            item.image = Self.colorSwatchImage(color: preset.color.nsColor)
            menu.addItem(item)
        }

        menu.addItem(.separator())

        let reconnectItem = NSMenuItem(title: "Reconnect", action: #selector(menuReconnect), keyEquivalent: "")
        reconnectItem.target = self
        menu.addItem(reconnectItem)

        menu.addItem(.separator())

        let aboutItem = NSMenuItem(title: "About RemoteLED", action: #selector(openAboutWindow), keyEquivalent: "")
        aboutItem.target = self
        menu.addItem(aboutItem)

        let quitItem = NSMenuItem(title: "Quit", action: #selector(menuQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        return menu
    }

    private static func colorSwatchImage(color: NSColor) -> NSImage {
        let image = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
            let path = NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5))
            color.setFill()
            path.fill()
            NSColor.black.withAlphaComponent(0.15).setStroke()
            path.lineWidth = 0.5
            path.stroke()
            return true
        }
        image.isTemplate = false
        return image
    }

    @objc private func openAboutWindow() {
        if popover.isShown {
            popover.performClose(nil)
        }
        if aboutWindow == nil {
            let hostingController = NSHostingController(rootView: AboutView(isStandalone: true, onClose: { [weak self] in
                self?.aboutWindow?.close()
            }))
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 420, height: 600),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            window.title = "About RemoteLED"
            window.contentViewController = hostingController
            window.center()
            window.isReleasedWhenClosed = false
            aboutWindow = window
        }

        NSApp.activate(ignoringOtherApps: true)
        aboutWindow?.makeKeyAndOrderFront(nil)
        aboutWindow?.orderFrontRegardless()
    }

    private func openPopoverSettings() {
        aboutWindow?.close()
        guard let button = statusItem.button else { return }
        NSApp.activate(ignoringOtherApps: true)
        if !popover.isShown {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
        popover.contentViewController?.view.window?.makeKey()
    }

    @objc private func menuTogglePower() {
        manager.togglePower()
    }

    @objc private func menuSelectColor(_ sender: NSMenuItem) {
        guard let hex = sender.representedObject as? String,
              let color = RGBColor(hex: hex) else { return }
        manager.setColor(color)
    }

    @objc private func menuReconnect() {
        manager.reconnect()
    }

    @objc private func menuQuit() {
        NSApplication.shared.terminate(nil)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
