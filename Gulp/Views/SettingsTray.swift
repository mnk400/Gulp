//
//  SettingsTray.swift
//  Gulp
//
//  The gear in the window's bottom corner, and the glass tray it grows into.
//  The tray shows one page at a time: settings, or About.
//

import SwiftUI

enum TrayPage {
    case settings, about
}

/// Laid over the whole window. While the tray is open a click anywhere outside it
/// closes it, and does only that.
struct SettingsTray: View {
    @Environment(UIState.self) private var uiState
    @Environment(\.appearsActive) private var appearsActive
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var windowHeight: CGFloat = 0
    /// What the tray goes on showing while it closes.
    @State private var lastPage = TrayPage.settings

    private let gearSize: CGFloat = 30
    private let width: CGFloat = 320
    private let margin: CGFloat = 8
    /// The tray stops short of the input bar, however much it holds.
    private let topInset: CGFloat = 64

    private var isOpen: Bool { uiState.tray != nil }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: gearSize / 2, style: .continuous) }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { uiState.tray = nil }
                .allowsHitTesting(isOpen)
                .accessibilityHidden(true)

            ZStack(alignment: .bottomTrailing) {
                glass
                gear
            }
            .padding(margin)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { windowHeight = $0 }
        .animation(reduceMotion ? nil : .spring(duration: 0.34, bounce: 0.14), value: uiState.tray)
        .background {
            // Escape goes back a level: About, settings, closed.
            if isOpen {
                Button("Back") { uiState.tray = uiState.tray == .about ? .settings : nil }
                    .keyboardShortcut(.cancelAction)
                    .hidden()
            }
        }
        .onChange(of: appearsActive) { _, isActive in
            if !isActive { uiState.tray = nil }
        }
        // Closing the window puts the tray away too, so it doesn't reopen with it.
        .onDisappear { uiState.tray = nil }
    }

    /// One glass shape, the circle or the tray: the circle is a rounded rectangle
    /// too, so animating its frame stretches one into the other, and the content
    /// scales with it. The content stays in place while the tray is closed: added as
    /// it opens, it would be laid out against a frame that is still moving.
    private var glass: some View {
        TrayContent(page: uiState.tray ?? lastPage)
            .frame(width: width)
            .frame(maxHeight: max(gearSize, windowHeight - topInset - margin))
            .fixedSize(horizontal: false, vertical: true)
            .scaleEffect(isOpen ? 1 : gearSize / width, anchor: .bottomTrailing)
            .opacity(isOpen ? 1 : 0)
            .frame(width: isOpen ? width : gearSize, height: isOpen ? nil : gearSize, alignment: .bottomTrailing)
            .clipShape(shape)
            .glassEffect(.regular, in: shape)
            .disabled(!isOpen)
            .allowsHitTesting(isOpen)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
            .accessibilityHidden(!isOpen)
            .onChange(of: uiState.tray) { _, page in
                if let page { lastPage = page }
            }
    }

    private var gear: some View {
        Button { uiState.tray = .settings } label: {
            Image(systemName: "gearshape")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .frame(width: gearSize, height: gearSize)
                .contentShape(Circle())
        }
        .buttonStyle(PressableButtonStyle())
        .help("Settings")
        .accessibilityLabel("Settings")
        .opacity(isOpen ? 0 : 1)
        .disabled(isOpen)
        .allowsHitTesting(!isOpen)
        .accessibilityHidden(isOpen)
    }
}

/// The About row is always the tray's last row of settings. Opening it takes the
/// settings away from above it and puts About below, so the row rides up to become
/// the page's header.
private struct TrayContent: View {
    let page: TrayPage
    @Environment(UIState.self) private var uiState

    /// The page leaving is gone before the other arrives, so they never overlap.
    private static let swap = AnyTransition.asymmetric(
        insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.1)),
        removal: .opacity.animation(.easeOut(duration: 0.1))
    )

    var body: some View {
        VStack(spacing: 0) {
            if page == .settings {
                VStack(spacing: 0) {
                    SettingsPage()
                    Divider()
                }
                .transition(Self.swap)
            }
            aboutRow
            if page == .about {
                AboutPage()
                    .transition(Self.swap.combined(with: .offset(y: 36)))
            }
        }
        .font(.system(size: 12.5))
    }

    private var aboutRow: some View {
        Button { uiState.tray = page == .about ? .settings : .about } label: {
            HStack(spacing: 8) {
                Text("About Gulp")
                    .fontWeight(page == .about ? .semibold : .regular)
                Spacer(minLength: 0)
                if page == .settings {
                    Text(AboutPage.version)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .transition(.opacity)
                }
                Image(systemName: "chevron.up")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(page == .about ? 180 : 0))
            }
            .padding(.horizontal, 16)
            .frame(height: 42)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityValue(page == .about ? "Expanded" : "Collapsed")
    }
}

/// Three preferences and gallery-dl's status. The destination lives in the footer,
/// so it isn't repeated here. Grows with its rows until the tray is full, then scrolls.
private struct SettingsPage: View {
    @Environment(UserSettings.self) private var settings
    @Environment(UIState.self) private var uiState
    @State private var isInstalled = true

    var body: some View {
        @Bindable var settings = settings

        VStack(alignment: .leading, spacing: 0) {
            Text("Settings")
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 16)
                .frame(height: 40)

            ScrollView {
                VStack(spacing: 0) {
                    toggle("Skip existing files", $settings.skipExisting)
                    toggle("Save metadata", $settings.saveMetadata)
                    toggle("Notify when finished", $settings.showNotifications)
                    Divider()
                        .padding(.vertical, 6)
                    galleryDL
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 6)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        // Looked up each time the tray opens: it may have been installed since.
        .onChange(of: uiState.tray, initial: true) {
            isInstalled = GalleryDLRunner.findExecutable() != nil
        }
    }

    /// Switch-style toggles right-align their own label outside a Form, so the row
    /// is laid out explicitly instead.
    private func toggle(_ title: String, _ isOn: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            Text(title)
            Spacer(minLength: 0)
            Toggle(title, isOn: isOn).labelsHidden()
        }
        .frame(height: 32)
    }

    @ViewBuilder
    private var galleryDL: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(isInstalled ? Color.green : .red)
                .frame(width: 7, height: 7)
            Text(isInstalled ? "gallery-dl installed" : "gallery-dl not found")
            Spacer(minLength: 8)
            if isInstalled {
                Button("Edit Config…") { ConfigManager.openInEditor() }
                    .buttonStyle(HoverHighlightButtonStyle())
                    .foregroundStyle(Color.accentColor)
                    .padding(.trailing, -7)
            }
        }
        .frame(height: 32)

        if !isInstalled {
            Text("Install it with `brew install gallery-dl`")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 6)
        }
    }
}

private struct AboutPage: View {
    @Environment(\.openURL) private var openURL

    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    private static let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"

    var body: some View {
        VStack(spacing: 10) {
            VStack(spacing: 2) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 84, height: 84)
                    .padding(.bottom, 4)
                Text("Gulp")
                    .font(.system(size: 17, weight: .semibold))
                Text("Version \(Self.version) (\(Self.build))")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Text("A macOS GUI for gallery-dl")
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)

            HStack(spacing: 4) {
                link("Built by Manik", to: "https://manik.cc")
                link("GitHub", to: "https://github.com/mnk400/Gulp")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 16)
    }

    /// Links styled like the tray's other inline actions, so they answer hover.
    private func link(_ title: String, to url: String) -> some View {
        Button(title) { openURL(URL(string: url)!) }
            .buttonStyle(HoverHighlightButtonStyle())
            .foregroundStyle(Color.accentColor)
            .help(url)
    }
}
