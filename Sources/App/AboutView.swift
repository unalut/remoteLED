import SwiftUI
import AppKit

extension Notification.Name {
    static let openSettingsRequested = Notification.Name("openSettingsRequested")
    static let openAboutRequested = Notification.Name("openAboutRequested")
}

struct AboutView: View {
    var isStandalone: Bool = true
    var onClose: (() -> Void)? = nil

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    private var buildNumber: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                // MARK: - Header
                VStack(spacing: 10) {
                    appIconView
                        .frame(width: 96, height: 96)
                        .padding(.top, isStandalone ? 4 : 0)

                    VStack(spacing: 4) {
                        Text("RemoteLED")
                            .font(.system(size: 22, weight: .bold, design: .rounded))

                        Text("Version \(appVersion) (\(buildNumber))")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 3)
                            .background(Color.secondary.opacity(0.12))
                            .clipShape(Capsule())
                    }

                    Text("A native macOS menu bar controller for Bluetooth RGB LED strips")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)
                }

                Divider()
                    .padding(.horizontal, 12)

                // MARK: - Key Features
                VStack(alignment: .leading, spacing: 12) {
                    Text("KEY FEATURES")
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundColor(.secondary)

                    featureRow(
                        icon: "antenna.radiowaves.left.and.right",
                        color: .blue,
                        title: "Wireless BLE Control",
                        description: "Connects directly to MELK-OA21, LotusLantern, and ELK-BLEDOM RGB LED strips over Bluetooth Low Energy."
                    )

                    featureRow(
                        icon: "paintpalette.fill",
                        color: .pink,
                        title: "Live Spectrum & Dynamic Effects",
                        description: "Pick any color in real time, save favorites, adjust brightness, or run 10 color-accurate themes and IC modes."
                    )

                    featureRow(
                        icon: "menubar.rectangle",
                        color: .purple,
                        title: "Live Menu Bar Icon",
                        description: "A custom LED strip icon in your menu bar reflects your active color and lets you toggle lighting in one click."
                    )

                    featureRow(
                        icon: "sparkles",
                        color: .orange,
                        title: "Launch at Login & Auto-Reconnect",
                        description: "Starts automatically with macOS and reconnects seamlessly after sleep while using almost no resources."
                    )

                    featureRow(
                        icon: "terminal.fill",
                        color: .green,
                        title: "Companion CLI & Automation",
                        description: "Control colors, effects, and sleep timers from Terminal or scripts without interrupting the menu bar app."
                    )
                }
                .padding(14)
                .background(Color.secondary.opacity(0.06))
                .cornerRadius(12)

                // MARK: - Info & Developer
                VStack(alignment: .leading, spacing: 10) {
                    Text("INFO & DEVELOPER")
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundColor(.secondary)

                    HStack {
                        Text("Developer:")
                            .foregroundColor(.secondary)
                        Spacer()
                        Text("Utku Ünal")
                            .fontWeight(.medium)
                    }
                    .font(.footnote)

                    Divider()

                    HStack {
                        Text("Company:")
                            .foregroundColor(.secondary)
                        Spacer()
                        HStack(spacing: 6) {
                            if let logo = sumaLogoImage {
                                Image(nsImage: logo)
                                    .renderingMode(.template)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(height: 13)
                                    .foregroundColor(.primary)
                            }
                            Text("SUMA Berlin")
                                .fontWeight(.medium)
                        }
                    }
                    .font(.footnote)

                    Divider()

                    HStack {
                        Text("Website:")
                            .foregroundColor(.secondary)
                        Spacer()
                        Link(destination: URL(string: "https://www.sumaberlin.de")!) {
                            HStack(spacing: 4) {
                                Text("www.sumaberlin.de")
                                    .fontWeight(.medium)
                                Image(systemName: "arrow.up.right.square")
                                    .font(.caption2)
                            }
                        }
                    }
                    .font(.footnote)

                    Divider()

                    HStack {
                        Text("Platform:")
                            .foregroundColor(.secondary)
                        Spacer()
                        Text("macOS 13.0+ (Native Swift & SwiftUI)")
                            .fontWeight(.medium)
                    }
                    .font(.footnote)
                }
                .padding(14)
                .background(Color.secondary.opacity(0.06))
                .cornerRadius(12)

                // MARK: - Footer Actions
                if isStandalone {
                    HStack(spacing: 12) {
                        Button("Open Settings…") {
                            NotificationCenter.default.post(name: .openSettingsRequested, object: nil)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.regular)

                        Button("Close") {
                            onClose?()
                        }
                        .controlSize(.regular)
                        .keyboardShortcut(.cancelAction)
                    }
                    .padding(.top, 4)
                }

                Text("© 2026 SUMA Berlin • Utku Ünal · Licensed under GPL-3.0")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .padding(.bottom, 8)
            }
            .padding(20)
        }
        .frame(minWidth: isStandalone ? 400 : nil, minHeight: isStandalone ? 460 : nil)
    }

    // MARK: - Helper Views

    private var sumaLogoImage: NSImage? {
        if let path = Bundle.main.path(forResource: "suma_berlin_logo", ofType: "png"),
           let img = NSImage(contentsOfFile: path) {
            img.isTemplate = true
            return img
        }
        return nil
    }

    private var appIconView: some View {
        Group {
            if let icon = NSApp.applicationIconImage {
                Image(nsImage: icon)
                    .resizable()
                    .scaledToFit()
            } else if let path = Bundle.main.path(forResource: "AppIcon", ofType: "icns"),
                      let icon = NSImage(contentsOfFile: path) {
                Image(nsImage: icon)
                    .resizable()
                    .scaledToFit()
            } else {
                Image(systemName: "lightbulb.led.fill")
                    .resizable()
                    .scaledToFit()
                    .foregroundColor(.accentColor)
            }
        }
    }

    private func featureRow(icon: String, color: Color, title: String, description: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(color)
                .frame(width: 24, height: 24)
                .background(color.opacity(0.15))
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline)
                    .fontWeight(.medium)

                Text(description)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
