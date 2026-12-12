import AppKit
import SwiftUI

struct VisualEffectBackdrop: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    var alpha: CGFloat = 1.0

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        view.alphaValue = alpha
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        if nsView.material != material {
            nsView.material = material
        }
        if nsView.blendingMode != blendingMode {
            nsView.blendingMode = blendingMode
        }
        if nsView.state != .active {
            nsView.state = .active
        }
        if abs(nsView.alphaValue - alpha) > 0.005 {
            nsView.alphaValue = alpha
        }
    }
}

@MainActor
final class StudioWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let store: DockNestStore
    private let studioState = StudioUIState()
    private let onboardingState = OnboardingUIState()
    private let onPreviewFolder: () -> Void
    private let onQuitDockNest: () -> Void

    init(store: DockNestStore, onPreviewFolder: @escaping () -> Void, onQuitDockNest: @escaping () -> Void) {
        self.store = store
        self.onPreviewFolder = onPreviewFolder
        self.onQuitDockNest = onQuitDockNest
        super.init()
    }

    func showStudioOrOnboarding() {
        if store.corruptedConfigURL != nil {
            showStudio()
        } else if !store.config.hasCompletedOnboarding {
            showOnboarding()
        } else {
            showStudio()
        }
    }

    func toggleStudio() {
        if let existing = window, existing.isVisible && NSApp.isActive {
            existing.orderOut(nil)
        } else {
            showStudioOrOnboarding()
        }
    }

    func applyThemeAppearance() {
        guard let win = window else { return }
        let sysDark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let studioPal = store.studioAdaptivePalette(systemIsDark: sysDark)
        if let name = studioPal.nsAppearanceName {
            win.appearance = NSAppearance(named: name)
        } else {
            win.appearance = nil
        }
    }

    func showOnboarding() {
        onboardingState.loadInstalledApps(l10n: store.l10n)
        let view = OnboardingView(
            store: store,
            state: onboardingState,
            onFinished: { [weak self] in
                self?.showStudio()
            }
        )
        presentWindow(size: NSSize(width: 760, height: 590), rootView: AnyView(view))
    }

    func showStudio() {
        studioState.refreshInstalledApps()
        let view = StudioView(
            store: store,
            state: studioState,
            onPreviewFolder: onPreviewFolder,
            onQuitDockNest: onQuitDockNest,
            onFactoryResetDone: { [weak self] in
                self?.showOnboarding()
            }
        )
        presentWindow(size: NSSize(width: 840, height: 650), rootView: AnyView(view))
    }

    private func presentWindow(size: NSSize, rootView: AnyView) {
        // Keep master app in .accessory mode so it NEVER takes an extra Dock slot!
        if let existing = window {
            let hosting = NSHostingController(rootView: rootView)
            hosting.sizingOptions = []
            hosting.view.wantsLayer = true
            hosting.view.layer?.backgroundColor = NSColor.clear.cgColor
            existing.contentViewController = hosting
            existing.setContentSize(size)
            existing.center()
            applyThemeAppearance()
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let win = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.title = "DockNest"
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.isMovableByWindowBackground = true
        win.isOpaque = false
        win.backgroundColor = .clear
        win.minSize = NSSize(width: 780, height: 620)
        win.isReleasedWhenClosed = false
        win.delegate = self

        let hosting = NSHostingController(rootView: rootView)
        hosting.sizingOptions = []
        hosting.view.wantsLayer = true
        hosting.view.layer?.backgroundColor = NSColor.clear.cgColor
        win.contentViewController = hosting
        win.center()

        self.window = win
        applyThemeAppearance()
        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
    }
}
