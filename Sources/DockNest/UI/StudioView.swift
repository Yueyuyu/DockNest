import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum StudioActiveSection: Equatable {
    case folder(String)
    case settings
}

enum StudioSettingsTab: String, CaseIterable, Identifiable {
    case appearance
    case behavior
    case notifications
    case system

    var id: String { rawValue }
}

@MainActor
final class StudioUIState: ObservableObject {
    @Published var isShowingSettings: Bool = false
    @Published var settingsTab: StudioSettingsTab = .appearance
    @Published var isAddingApp: Bool = false
    @Published var searchText: String = ""
    @Published var selectedCategory: AppCategoryFilter = .all
    @Published var installedApps: [InstalledAppInfo] = []
    @Published var hoveredAppID: String? = nil
    @Published var hoveredFolderTabID: String? = nil
    @Published var hoveredTipID: String? = nil
    @Published var draggingBundleID: String? = nil
    @Published var isConfirmingFactoryReset: Bool = false
    @Published var pendingDeleteFolder: FolderGroupConfig? = nil
    @Published var editingProfileID: String? = nil
    @Published var notificationsFolderFilterID: String? = nil
    let languageMenuState = LiquidPopoverToggleState()

    func refreshInstalledApps() {
        installedApps = AppCatalog.scanInstalledApps()
    }

    var filteredInstalledApps: [InstalledAppInfo] {
        installedApps.filter { app in
            let matchCategory = selectedCategory == .all || app.category == selectedCategory
            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            let matchQuery = q.isEmpty
                || app.name.localizedCaseInsensitiveContains(q)
                || app.rawFileName.localizedCaseInsensitiveContains(q)
            return matchCategory && matchQuery
        }
    }
}

/// Edition 1: Adaptive Liquid Glass Studio
/// Fixed top nav + flexible scrolling workspace (Folders OR Settings/Appearance/Reset) + pinned bottom bar.
struct StudioView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var store: DockNestStore
    @ObservedObject var state: StudioUIState
    var onPreviewFolder: () -> Void
    var onQuitDockNest: () -> Void
    var onFactoryResetDone: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var detailInk: Color { Color.primary.opacity(0.78) }
    private var actionInk: Color {
        colorScheme == .dark ? Color(red: 0.66, green: 0.83, blue: 1) : Color(red: 0.03, green: 0.29, blue: 0.62)
    }

    private var studioPalette: AdaptiveStudioPalette {
        let sysDark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        return store.studioAdaptivePalette(systemIsDark: sysDark)
    }

    var body: some View {
        let t = store.l10n
        let studioPal = studioPalette
        let isDark = studioPal.isDark

        ZStack {
            // Stable 4-way Adaptive Liquid Glass base: followSystem / light / dark / followDock
            VisualEffectBackdrop(material: isDark ? .hudWindow : .popover, blendingMode: .behindWindow)
                .ignoresSafeArea()

            studioPal.backdropRGB.swiftUIColor
                .opacity(studioPal.backdropAlpha)
                .ignoresSafeArea()

            LinearGradient(
                colors: [Color.white.opacity(isDark ? 0.08 : 0.42), Color.white.opacity(isDark ? 0.01 : 0.08), Color.clear],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)

            // Main layout stays strictly inside window bounds so bottom bar is NEVER clipped
            VStack(spacing: 0) {
                topFloatingNavBar(t: t)
                    .padding(.top, 8)
                    .padding(.bottom, 8)
                    .zIndex(50)

                ZStack {
                    VStack(spacing: 0) {
                        ScrollView(showsIndicators: false) {
                            VStack(spacing: 10) {
                                if store.corruptedConfigURL != nil {
                                    corruptedConfigBanner(t: t)
                                }

                                if state.isShowingSettings {
                                    settingsWorkspace(t: t)
                                } else if let folder = store.activeFolder {
                                    heroCoverStage(folder: folder, t: t)
                                        .zIndex(30)

                                    glassAppShelf(folder: folder, t: t)
                                        .zIndex(state.hoveredTipID == "popoverStyle" ? 40 : 10)

                                    if state.isAddingApp {
                                        addAppGlassDrawer(folder: folder, t: t)
                                    } else {
                                        livePopoverPreviewStage(folder: folder, t: t)
                                            .zIndex(5)
                                    }
                                }
                            }
                            .padding(.horizontal, 24)
                            .padding(.top, 2)
                            .padding(.bottom, 10)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .overlay(alignment: .bottom) {
                            if let failure = store.launchFailure {
                                Label(failure, systemImage: "exclamationmark.circle")
                                    .font(.callout.weight(.medium)).padding(.horizontal, 14).padding(.vertical, 9)
                                    .background(.regularMaterial, in: Capsule())
                                    .shadow(color: Color.black.opacity(0.16), radius: 12, y: 4)
                                    .padding(.bottom, 10)
                                    .allowsHitTesting(false)
                            } else if let msg = store.lastActionMessage {
                                toastGlassBanner(message: msg, t: t)
                                    .padding(.horizontal, 24)
                                    .padding(.bottom, 10)
                                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                            }
                        }

                        bottomStatusBar(t: t)
                    }

                    if state.languageMenuState.isOpen {
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture {
                                withAnimation(.easeOut(duration: 0.14)) {
                                    state.languageMenuState.isOpen = false
                                }
                            }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Liquid Glass Delete Folder Confirmation Overlay
            if let folderToDelete = state.pendingDeleteFolder {
                deleteConfirmationOverlay(folder: folderToDelete, t: t)
                    .zIndex(200)
                    .transition(.opacity)
            }
        }
        .transaction { if reduceMotion { $0.animation = nil; $0.disablesAnimations = true } }
        .preferredColorScheme(studioPal.mode == .followSystem ? nil : (studioPal.isDark ? .dark : .light))
    }

    // MARK: - Top Floating Glass Pill Bar

    private func topFloatingNavBar(t: L10n) -> some View {
        HStack(spacing: 10) {
            Spacer().frame(width: 68)
            Spacer(minLength: 4)

            // Centered Floating Pill Switcher: Folders + Add + Settings Tab
            HStack(spacing: 4) {
                ForEach(store.config.folders) { folder in
                    let isSelected = !state.isShowingSettings && store.selectedFolderID == folder.id
                    let isHovered = state.hoveredFolderTabID == folder.id
                    let canDelete = store.config.folders.count > 1
                    let showClose = canDelete && (isSelected || isHovered)
                    let badge = store.dockBadgeSummary(for: folder.id)

                    HStack(spacing: 5) {
                        Button {
                            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                                state.isShowingSettings = false
                                store.selectedFolderID = folder.id
                                store.refreshNow()
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Text(folder.name)
                                    .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                                    .lineLimit(1)
                                    .fixedSize()
                                if let badge = badge {
                                    Text(badge)
                                        .font(.system(size: 10, weight: .bold, design: .rounded))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(Capsule().fill(DockRGBColor.defaultBadgeRed.swiftUIColor))
                                }
                            }
                        }
                        .buttonStyle(.liquidPlain)

                        if showClose {
                            Button {
                                withAnimation(.easeOut(duration: 0.16)) {
                                    state.pendingDeleteFolder = folder
                                }
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .foregroundColor(.secondary)
                                    .frame(width: 16, height: 16)
                                    .background(Circle().fill(Color.primary.opacity(0.09)))
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.liquidPlain)
                            .onHover { hovering in
                                state.hoveredTipID = hovering ? "del:\(folder.id)" : (state.hoveredTipID == "del:\(folder.id)" ? nil : state.hoveredTipID)
                            }
                            .overlay(alignment: .bottom) {
                                if state.hoveredTipID == "del:\(folder.id)" {
                                    LiquidTooltipBubble(text: t.deleteFolder)
                                        .offset(y: 28)
                                        .zIndex(300)
                                }
                            }
                        }
                    }
                    .padding(.leading, 13)
                    .padding(.trailing, showClose ? 8 : 13)
                    .padding(.vertical, 6)
                    .background(
                        Capsule()
                            .fill(isSelected ? Color.white.opacity(0.90) : (isHovered ? Color.white.opacity(0.35) : Color.clear))
                            .shadow(color: isSelected ? Color.black.opacity(0.08) : Color.clear, radius: 4, y: 1)
                    )
                    .foregroundColor(isSelected ? Color(red: 0.08, green: 0.11, blue: 0.18) : .primary.opacity(0.74))
                    .onHover { hovering in
                        state.hoveredFolderTabID = hovering ? folder.id : (state.hoveredFolderTabID == folder.id ? nil : state.hoveredFolderTabID)
                    }
                    .contextMenu {
                        if canDelete {
                            Button(t.deleteFolder, role: .destructive) {
                                state.pendingDeleteFolder = folder
                            }
                        }
                    }
                }

                Button {
                    let count = store.config.folders.count + 1
                    let presets: [(String, FolderGlassTheme, String)] = [
                        (t.presetDevFolder, .obsidian, "hammer.fill"),
                        (t.presetAIFolder, .violet, "sparkles"),
                        (t.presetWorkFolder, .emerald, "briefcase.fill"),
                        ("\(t.presetCommonFolder) \(count)", .frost, "folder.fill")
                    ]
                    let picked = presets[min(max(0, count - 2), presets.count - 1)]
                    state.isShowingSettings = false
                    _ = store.createFolder(name: picked.0, theme: picked.1, symbol: picked.2)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .bold))
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(Color.primary.opacity(0.07)))
                }
                .buttonStyle(.liquidPlain)
                .onHover { hovering in
                    state.hoveredTipID = hovering ? "newFolder" : (state.hoveredTipID == "newFolder" ? nil : state.hoveredTipID)
                }
                .overlay(alignment: .bottom) {
                    if state.hoveredTipID == "newFolder" {
                        LiquidTooltipBubble(text: t.newFolder)
                            .offset(y: 30)
                            .zIndex(300)
                    }
                }

                Rectangle()
                    .fill(Color.primary.opacity(0.14))
                    .frame(width: 1, height: 15)
                    .padding(.horizontal, 4)

                Button { store.onWorkspace?(.search) } label: {
                    Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .semibold))
                        .frame(width: 26, height: 26)
                }.buttonStyle(.liquidPlain).help(t.workspaceTitle).accessibilityLabel(t.workspaceTitle)

                // Dedicated Appearance & Settings Tab (prevents banner layout jumps!)
                Button {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                        state.isShowingSettings = true
                        state.isConfirmingFactoryReset = false
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 11, weight: .semibold))
                        Text(t.settingsTabTitle)
                            .font(.system(size: 12, weight: state.isShowingSettings ? .semibold : .medium))
                            .lineLimit(1)
                            .fixedSize()
                        if !store.isAccessibilityGranted {
                            Circle()
                                .fill(Color.orange)
                                .frame(width: 6, height: 6)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(
                        Capsule()
                            .fill(state.isShowingSettings ? Color.white.opacity(0.90) : Color.clear)
                            .shadow(color: state.isShowingSettings ? Color.black.opacity(0.08) : Color.clear, radius: 4, y: 1)
                    )
                    .foregroundColor(state.isShowingSettings ? Color(red: 0.08, green: 0.11, blue: 0.18) : .primary.opacity(0.74))
                }
                .buttonStyle(.liquidPlain)
            }
            .padding(4)
            .background(
                Capsule()
                    .fill(Color.primary.opacity(0.07))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.45), lineWidth: 1))
            )

            Spacer(minLength: 4)

            LiquidLanguagePicker(store: store, state: state.languageMenuState)
        }
        .padding(.horizontal, 20)
    }

    // MARK: - Settings & Appearance & Reset Workspace (3 Single-Screen Sub-Tabs)

    private func settingsWorkspace(t: L10n) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            // Compact 3-Sub-Tab Switcher so every settings group fits comfortably in one screen
            HStack(spacing: 4) {
                ForEach(StudioSettingsTab.allCases) { tab in
                    let selected = state.settingsTab == tab
                    let tabTitle: String = {
                        switch tab {
                        case .appearance: return t.settingsTabAppearance
                        case .behavior: return t.settingsTabBehavior
                        case .notifications: return t.settingsTabNotifications
                        case .system: return t.settingsTabSystem
                        }
                    }()
                    let tabIcon: String = {
                        switch tab {
                        case .appearance: return "paintpalette.fill"
                        case .behavior: return "macwindow.on.rectangle"
                        case .notifications: return "bell.badge.fill"
                        case .system: return "gearshape.2.fill"
                        }
                    }()
                    let showAttentionDot = (tab == .system && !store.isAccessibilityGranted)
                        || (tab == .notifications && (!store.isAccessibilityGranted || store.appsNeedingRelaunchSyncCount > 0))
                    Button {
                        withAnimation(.easeOut(duration: 0.16)) {
                            state.settingsTab = tab
                            state.isConfirmingFactoryReset = false
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: tabIcon)
                                .font(.system(size: 10.5, weight: .semibold))
                            Text(tabTitle)
                                .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                                .lineLimit(1)
                                .fixedSize()
                            if showAttentionDot {
                                Circle()
                                    .fill(Color.orange)
                                    .frame(width: 6, height: 6)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            Capsule()
                                .fill(selected ? Color.white.opacity(0.92) : Color.clear)
                                .shadow(color: selected ? Color.black.opacity(0.08) : Color.clear, radius: 3, y: 1)
                        )
                        .foregroundColor(selected ? Color(red: 0.08, green: 0.11, blue: 0.18) : detailInk)
                    }
                    .buttonStyle(.liquidPlain)
                }
            }
            .padding(3.5)
            .background(
                Capsule()
                    .fill(Color.primary.opacity(0.06))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.32), lineWidth: 1))
            )

            switch state.settingsTab {
            case .appearance:
                appearanceSettingsTab(t: t)
            case .behavior:
                behaviorSettingsTab(t: t)
            case .notifications:
                BadgeNotificationSettingsView(
                    store: store,
                    state: state,
                    studioPalette: studioPalette
                )
            case .system:
                systemSettingsTab(t: t)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Sub-Tab 1: Appearance & Adaptive Colors

    private func appearanceSettingsTab(t: L10n) -> some View {
        let dockPalette = store.dockAdaptivePalette
        let sysDark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let popoverPalette = store.popoverAdaptivePalette(systemIsDark: sysDark)

        let dockColorBinding = Binding<Color>(
            get: { dockPalette.baseSurface.swiftUIColor },
            set: { newColor in
                if let hex = DockRGBColor.hexFromSwiftUIColor(newColor) {
                    store.setDockCustomHex(hex)
                }
            }
        )
        let popoverColorBinding = Binding<Color>(
            get: { popoverPalette.baseSurface.swiftUIColor },
            set: { newColor in
                if let hex = DockRGBColor.hexFromSwiftUIColor(newColor) {
                    store.setPopoverCustomHex(hex)
                }
            }
        )

        return VStack(alignment: .leading, spacing: 10) {
            // Card A: 4-Way Studio Theme Switcher
            HStack(spacing: 10) {
                Text(t.studioThemeLabel)
                    .font(.system(size: 13, weight: .bold))
                    .lineLimit(1)

                Spacer(minLength: 8)

                HStack(spacing: 3) {
                    ForEach(StudioThemeMode.allCases) { mode in
                        let selected = store.config.studioThemeMode == mode
                        Button {
                            store.setStudioThemeMode(mode)
                        } label: {
                            Text(t.studioThemeName(mode))
                                .font(.system(size: 11, weight: selected ? .semibold : .medium))
                                .lineLimit(1)
                                .fixedSize()
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(selected ? Color.white.opacity(0.92) : Color.clear))
                                .foregroundColor(selected ? Color(red: 0.08, green: 0.11, blue: 0.18) : detailInk)
                        }
                        .buttonStyle(.liquidPlain)
                    }
                }
                .padding(3)
                .background(Capsule().fill(Color.primary.opacity(0.06)))
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(glassCardBackground)

            // Card B: Dock Surface Presets + Custom Color + WCAG Guard + Opacity/Size/Spacing
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text(t.dockAppearanceTitle)
                        .font(.system(size: 13, weight: .bold))

                    Spacer(minLength: 6)

                    adaptiveStatusPills(palette: dockPalette, t: t)
                }

                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 8),
                        GridItem(.flexible(), spacing: 8),
                        GridItem(.flexible(), spacing: 8)
                    ],
                    spacing: 7
                ) {
                    ForEach(DockSurfaceTint.allCases) { tint in
                        let selected = store.config.dockCustomHex == nil && store.config.dockSurfaceTint == tint
                        Button {
                            store.setDockSurfaceTint(tint)
                        } label: {
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(Color(tint.baseColor))
                                    .frame(width: 19, height: 19)
                                    .overlay(
                                        Circle().strokeBorder(Color.primary.opacity(0.48), lineWidth: 1)
                                    )
                                Text(t.dockTintName(tint))
                                    .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                                if selected {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 9.5, weight: .bold))
                                        .foregroundColor(.accentColor)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6.5)
                            .background(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .fill(selected ? Color.white.opacity(0.88) : Color.primary.opacity(0.04))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                                            .strokeBorder(selected ? Color.accentColor : Color.white.opacity(0.28), lineWidth: selected ? 1.5 : 1)
                                    )
                            )
                            .foregroundColor(selected ? Color(red: 0.08, green: 0.11, blue: 0.18) : .primary)
                        }
                        .buttonStyle(.liquidPlain)
                        .accessibilityLabel(t.dockTintName(tint))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }

                Divider().opacity(0.24)

                // Custom Color + Opacity + Size on one compact row
                HStack(spacing: 10) {
                    HStack(spacing: 7) {
                        ColorPicker(t.customColorLabel, selection: dockColorBinding, supportsOpacity: false)
                            .labelsHidden()
                            .accessibilityValue(dockPalette.baseSurface.hexString)
                            .frame(width: 44, height: 22)

                        Text(t.customColorLabel + (store.config.dockCustomHex == nil ? "" : " ✓"))
                            .font(.system(size: 11.5, weight: store.config.dockCustomHex != nil ? .semibold : .medium))
                            .foregroundColor(store.config.dockCustomHex != nil ? .primary : detailInk)
                            .lineLimit(1)
                            .fixedSize()

                        Text(dockPalette.baseSurface.hexString)
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundColor(detailInk)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Color.primary.opacity(0.07)))

                        if store.config.dockCustomHex != nil {
                            Button(t.customColorClearBtn) {
                                store.clearDockCustomHex()
                            }
                            .buttonStyle(.liquidPlain)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(Color(red: 0.08, green: 0.11, blue: 0.18))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Color.white.opacity(0.88)))
                        }
                    }

                    Spacer(minLength: 6)

                    LiquidSizeStepper(
                        label: t.opacityLabel,
                        value: round(store.config.dockBackgroundOpacity * 100),
                        minVal: 5,
                        maxVal: 100,
                        step: 5,
                        unit: "%",
                        onChange: { store.setDockBackgroundOpacity($0 / 100.0) }
                    )

                    LiquidSizeStepper(
                        label: t.iconSizeLabel,
                        value: store.config.dockIconSize,
                        minVal: 32,
                        maxVal: 68,
                        step: 2,
                        unit: "px",
                        onChange: { store.setDockIconSize($0) }
                    )
                }

                // Icon Spacing Row
                HStack(spacing: 10) {
                    Text(t.iconSpacingLabel)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(detailInk)
                        .lineLimit(1)
                        .fixedSize()

                    LiquidSmoothSlider(
                        value: store.config.dockIconSpacing,
                        minVal: 0,
                        maxVal: 16,
                        step: 1,
                        onChange: { store.setDockIconSpacing($0) }
                    )

                    Text("\(Int(round(store.config.dockIconSpacing)))px")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .frame(width: 32, alignment: .trailing)

                    Button(t.nativeDefaultLabel) {
                        store.setDockIconSpacing(0)
                    }
                    .buttonStyle(.liquidPlain)
                    .font(.system(size: 10.5, weight: abs(store.config.dockIconSpacing) < 0.5 ? .semibold : .medium))
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(
                        Capsule().fill(
                            abs(store.config.dockIconSpacing) < 0.5
                                ? Color.white.opacity(0.88)
                                : Color.primary.opacity(0.06)
                        )
                    )
                    .foregroundColor(abs(store.config.dockIconSpacing) < 0.5 ? Color(red: 0.08, green: 0.11, blue: 0.18) : detailInk)
                }
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(glassCardBackground)

            // Card C: Folder Popover Appearance + Custom Color + WCAG Guard + Live Preview
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text(t.popoverAppearanceTitle)
                        .font(.system(size: 13, weight: .bold))

                    Spacer(minLength: 6)

                    adaptiveStatusPills(palette: popoverPalette, t: t)

                    Button {
                        onPreviewFolder()
                    } label: {
                        Text(t.previewPopover)
                            .font(.system(size: 10.5, weight: .semibold))
                            .lineLimit(1)
                            .fixedSize()
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(
                                Capsule()
                                    .fill(Color.white.opacity(0.86))
                                    .overlay(Capsule().strokeBorder(Color.white, lineWidth: 1))
                            )
                            .foregroundColor(Color(red: 0.08, green: 0.11, blue: 0.18))
                    }
                    .buttonStyle(.liquidPlain)
                }

                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 8),
                        GridItem(.flexible(), spacing: 8),
                        GridItem(.flexible(), spacing: 8)
                    ],
                    spacing: 7
                ) {
                    ForEach(PopoverSurfaceTint.allCases) { tint in
                        let selected = store.config.popoverCustomHex == nil && store.config.popoverSurfaceTint == tint
                        Button {
                            store.setPopoverSurfaceTint(tint)
                        } label: {
                            HStack(spacing: 8) {
                                if tint == .followSystem {
                                    Circle()
                                        .fill(
                                            LinearGradient(
                                                colors: [Color.white, Color(red: 0.10, green: 0.13, blue: 0.20)],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                        .frame(width: 19, height: 19)
                                        .overlay(Circle().strokeBorder(Color.primary.opacity(0.48), lineWidth: 1))
                                } else {
                                    Circle()
                                        .fill(Color(tint.resolvedBaseColor(systemIsDark: false)))
                                        .frame(width: 19, height: 19)
                                        .overlay(Circle().strokeBorder(Color.primary.opacity(0.48), lineWidth: 1))
                                }

                                Text(t.popoverTintName(tint))
                                    .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                                if selected {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 9.5, weight: .bold))
                                        .foregroundColor(.accentColor)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6.5)
                            .background(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .fill(selected ? Color.white.opacity(0.88) : Color.primary.opacity(0.04))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                                            .strokeBorder(selected ? Color.accentColor : Color.white.opacity(0.28), lineWidth: selected ? 1.5 : 1)
                                    )
                            )
                            .foregroundColor(selected ? Color(red: 0.08, green: 0.11, blue: 0.18) : .primary)
                        }
                        .buttonStyle(.liquidPlain)
                        .accessibilityLabel(t.popoverTintName(tint))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }

                Divider().opacity(0.24)

                HStack(spacing: 8) {
                    HStack(spacing: 7) {
                        ColorPicker(t.customColorLabel, selection: popoverColorBinding, supportsOpacity: false)
                            .labelsHidden()
                            .accessibilityValue(popoverPalette.baseSurface.hexString)
                            .frame(width: 44, height: 22)

                        Text(t.customColorLabel + (store.config.popoverCustomHex == nil ? "" : " ✓"))
                            .font(.system(size: 11.5, weight: store.config.popoverCustomHex != nil ? .semibold : .medium))
                            .foregroundColor(store.config.popoverCustomHex != nil ? .primary : detailInk)
                            .lineLimit(1)
                            .fixedSize()

                        Text(popoverPalette.baseSurface.hexString)
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundColor(detailInk)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Color.primary.opacity(0.07)))

                        if store.config.popoverCustomHex != nil {
                            Button(t.customColorClearBtn) {
                                store.clearPopoverCustomHex()
                            }
                            .buttonStyle(.liquidPlain)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(Color(red: 0.08, green: 0.11, blue: 0.18))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Color.white.opacity(0.88)))
                        }
                    }

                    Spacer(minLength: 6)

                    LiquidSizeStepper(
                        label: t.opacityLabel,
                        value: round(store.config.popoverBackgroundOpacity * 100),
                        minVal: 15,
                        maxVal: 100,
                        step: 5,
                        unit: "%",
                        onChange: { store.setPopoverBackgroundOpacity($0 / 100.0) }
                    )

                    HStack(spacing: 4) {
                        ForEach([45, 70, 88, 100], id: \.self) { pct in
                            let active = abs(Int(round(store.config.popoverBackgroundOpacity * 100)) - pct) <= 2
                            Button("\(pct)%") {
                                store.setPopoverBackgroundOpacity(Double(pct) / 100.0)
                            }
                            .buttonStyle(.liquidPlain)
                            .font(.system(size: 10, weight: active ? .semibold : .medium))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3.5)
                            .background(
                                Capsule().fill(active ? Color.white.opacity(0.88) : Color.primary.opacity(0.06))
                            )
                            .foregroundColor(active ? Color(red: 0.08, green: 0.11, blue: 0.18) : detailInk)
                        }
                    }
                }
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(glassCardBackground)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func adaptiveStatusPills(palette: AdaptiveSurfacePalette, t: L10n) -> some View {
        HStack(spacing: 5) {
            Text(palette.isLight ? t.adaptiveLightInkTag : t.adaptiveDarkInkTag)
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(detailInk)
                .padding(.horizontal, 7.5)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.primary.opacity(0.06)))

            if palette.badgeCollisionShifted {
                HStack(spacing: 4) {
                    Circle()
                        .fill(palette.badgeFill.swiftUIColor)
                        .frame(width: 7, height: 7)
                    Text(t.badgeCollisionGuardTag)
                        .font(.system(size: 10, weight: .semibold))
                }
                .foregroundColor(.orange)
                .padding(.horizontal, 7.5)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.orange.opacity(0.14)))
            }
        }
    }

    // MARK: - Sub-Tab 2: Dock Behavior, Display & Hotkeys

    private func behaviorSettingsTab(t: L10n) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            // Card A: Takeover + Display + Visibility + Hover/Preview
            behaviorAndDisplaySettingsCard(t: t)

            // Card B: 3 Global Hotkeys (⌥M / ⌥F / ⌥S) & Focus Profiles
            hotkeysAndProfilesSettingsCard(t: t)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Sub-Tab 3: Startup, Entry Closure, Backup & Reset

    private func systemSettingsTab(t: L10n) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            // Card A: Accessibility, Login Startup, Menu Bar Quick Entry & Bounce
            VStack(alignment: .leading, spacing: 11) {
                Text(t.dockBehaviorTitle)
                    .font(.system(size: 13.5, weight: .bold))

                HStack(spacing: 12) {
                    Image(systemName: store.isAccessibilityGranted ? "checkmark.shield.fill" : "hand.raised.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(store.isAccessibilityGranted ? .green : .orange)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill((store.isAccessibilityGranted ? Color.green : Color.orange).opacity(0.14)))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.isAccessibilityGranted ? t.accessGranted : t.accessMissing)
                            .font(.system(size: 12.5, weight: .semibold))
                        if !store.isAccessibilityGranted {
                            Text(t.accessUpdateHint)
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    Spacer(minLength: 10)

                    if !store.isAccessibilityGranted {
                        Button {
                            store.requestAccessibilityPermission()
                        } label: {
                            Text(t.openSettings)
                                .font(.system(size: 11.5, weight: .semibold))
                                .lineLimit(1)
                                .fixedSize()
                                .foregroundColor(.white)
                                .padding(.horizontal, 13)
                                .padding(.vertical, 6.5)
                                .background(Capsule().fill(Color.orange))
                        }
                        .buttonStyle(.liquidPlain)
                    }
                }

                Divider().opacity(0.28)

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        LiquidTogglePill(
                            title: t.launchAtLoginLabel,
                            isOn: store.launchAtLogin,
                            onToggle: { store.setLaunchAtLogin($0) }
                        )

                        if store.launchAtLoginStatus == .requiresApproval {
                            Button(t.openLoginItemsBtn) {
                                LaunchAtLoginManager.openLoginItemsSettings()
                            }
                            .buttonStyle(.liquidPlain)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(.orange)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(Color.orange.opacity(0.14)))
                        }

                        LiquidTogglePill(
                            title: t.silentLaunchLabel,
                            isOn: store.config.silentLaunchOnStartup,
                            onToggle: { store.setSilentLaunchOnStartup($0) }
                        )

                        LiquidTogglePill(
                            title: t.showMenuBarIconLabel,
                            isOn: store.config.showMenuBarIcon,
                            onToggle: { store.setShowMenuBarIcon($0) }
                        )

                        Spacer(minLength: 0)
                    }

                    HStack(spacing: 10) {
                        if let folder = store.activeFolder {
                            LiquidTogglePill(
                                title: t.bounceToggle,
                                isOn: folder.bounceOnNewBadge,
                                onToggle: { newVal in
                                    var updated = folder
                                    updated.bounceOnNewBadge = newVal
                                    store.updateFolder(updated)
                                }
                            )
                        }

                        Text(t.silentLaunchDetailHint)
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        Spacer(minLength: 0)
                    }
                }
            }
            .padding(15)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(glassCardBackground)

            // Card B: Config Backup / Import & Native GitHub Releases Update Checker
            backupAndUpdateSettingsCard(t: t)

            // Card C: Reset & Recovery Center
            HStack(spacing: 10) {
                Text(t.resetSectionTitle)
                    .font(.system(size: 13, weight: .bold))
                    .padding(.trailing, 6)

                Button {
                    store.resetAppearanceDefaults()
                } label: {
                    Text(t.resetAppearanceBtn)
                        .font(.system(size: 11.5, weight: .medium))
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6.5)
                        .background(
                            Capsule()
                                .fill(Color.primary.opacity(0.06))
                                .overlay(Capsule().strokeBorder(Color.white.opacity(0.35), lineWidth: 1))
                        )
                }
                .buttonStyle(.liquidPlain)

                Spacer()

                if state.isConfirmingFactoryReset {
                    HStack(spacing: 8) {
                        Button(t.cancelBtn) {
                            state.isConfirmingFactoryReset = false
                        }
                        .buttonStyle(.liquidPlain)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary)

                        Button {
                            state.isConfirmingFactoryReset = false
                            state.isShowingSettings = false
                            store.factoryResetAll()
                            onFactoryResetDone()
                        } label: {
                            Text(t.factoryResetConfirmBtn)
                                .font(.system(size: 11.5, weight: .semibold))
                                .lineLimit(1)
                                .fixedSize()
                                .foregroundColor(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6.5)
                                .background(Capsule().fill(Color.red))
                        }
                        .buttonStyle(.liquidPlain)
                    }
                } else {
                    Button {
                        state.isConfirmingFactoryReset = true
                    } label: {
                        Text(t.factoryResetBtn)
                            .font(.system(size: 11.5, weight: .medium))
                            .lineLimit(1)
                            .fixedSize()
                            .foregroundColor(.red)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6.5)
                            .background(
                                Capsule()
                                    .fill(Color.red.opacity(0.10))
                                    .overlay(Capsule().strokeBorder(Color.red.opacity(0.25), lineWidth: 1))
                            )
                    }
                    .buttonStyle(.liquidPlain)
                }
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(glassCardBackground)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - v0.5.0 Settings Cards (Display/Behavior, Hotkeys/Profiles, Backup/Updates)

    private func behaviorAndDisplaySettingsCard(t: L10n) -> some View {
        let displays = CustomDockController.connectedDisplays()

        return VStack(alignment: .leading, spacing: 10) {
            // 0. Native Dock Takeover Quick Toggle
            HStack(spacing: 10) {
                Image(systemName: store.config.takeoverNativeDock ? "dock.rectangle" : "shield.lefthalf.filled")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(store.config.takeoverNativeDock ? .accentColor : .green)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill((store.config.takeoverNativeDock ? Color.accentColor : Color.green).opacity(0.14)))

                VStack(alignment: .leading, spacing: 1.5) {
                    Text(store.config.takeoverNativeDock ? t.dockTakeoverModeTitle : t.dockPreviewModeTitle)
                        .font(.system(size: 12.5, weight: .semibold))
                    Text(store.config.takeoverNativeDock ? t.takeoverActiveHint : t.previewSafetyHint)
                        .font(.system(size: 10.5))
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                }

                Spacer(minLength: 8)

                Button {
                    store.setTakeoverNativeDock(!store.config.takeoverNativeDock)
                } label: {
                    Text(store.isTransitioningTakeover ? t.switchingDockBtn : (store.config.takeoverNativeDock ? t.restoreNativeDockBtn : t.enableTakeoverBtn))
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                        .fixedSize()
                        .foregroundColor(store.config.takeoverNativeDock ? Color(red: 0.08, green: 0.11, blue: 0.18) : .white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(store.config.takeoverNativeDock ? Color.white.opacity(0.88) : Color.accentColor))
                }
                .buttonStyle(.liquidPlain)
                .disabled(store.isTransitioningTakeover)
                .opacity(store.isTransitioningTakeover ? 0.65 : 1.0)
            }

            Divider().opacity(0.24)

            // 1. Visibility & Fullscreen Auto-Hide
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    Text(t.dockVisibilityLabel)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.primary)

                    Spacer(minLength: 8)

                    HStack(spacing: 3) {
                        ForEach(DockVisibilityMode.allCases) { mode in
                            let selected = store.config.dockVisibilityMode == mode
                            Button {
                                store.setDockVisibilityMode(mode)
                            } label: {
                                Text(t.dockVisibilityName(mode))
                                    .font(.system(size: 11, weight: selected ? .semibold : .medium))
                                    .lineLimit(1)
                                    .fixedSize()
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Capsule().fill(selected ? Color.white.opacity(0.90) : Color.clear))
                                    .foregroundColor(selected ? Color(red: 0.08, green: 0.11, blue: 0.18) : detailInk)
                            }
                            .buttonStyle(.liquidPlain)
                        }
                    }
                    .padding(3)
                    .background(Capsule().fill(Color.primary.opacity(0.06)))
                }

                Text(t.dockVisibilityHint)
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider().opacity(0.28)

            // 2. Multi-Display Strategy
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Text(t.multiDisplayLabel)
                        .font(.system(size: 12, weight: .semibold))

                    Spacer(minLength: 8)

                    HStack(spacing: 3) {
                        ForEach(DockDisplayMode.allCases) { mode in
                            let selected = store.config.dockDisplayMode == mode
                            Button {
                                store.setDockDisplayMode(mode)
                                if mode == .specificScreen && store.config.preferredDisplayID == nil {
                                    store.setPreferredDisplayID(displays.first?.id)
                                }
                            } label: {
                                Text(t.dockDisplayModeName(mode))
                                    .font(.system(size: 11, weight: selected ? .semibold : .medium))
                                    .lineLimit(1)
                                    .fixedSize()
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Capsule().fill(selected ? Color.white.opacity(0.90) : Color.clear))
                                    .foregroundColor(selected ? Color(red: 0.08, green: 0.11, blue: 0.18) : detailInk)
                            }
                            .buttonStyle(.liquidPlain)
                        }
                    }
                    .padding(3)
                    .background(Capsule().fill(Color.primary.opacity(0.06)))
                }

                if store.config.dockDisplayMode == .specificScreen {
                    HStack(spacing: 8) {
                        Text(t.targetDisplayPickerLabel)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.secondary)

                        ForEach(displays) { disp in
                            let selected = store.config.preferredDisplayID == disp.id
                                || (store.config.preferredDisplayID == nil && disp.isPrimary)
                            Button {
                                store.setPreferredDisplayID(disp.id)
                            } label: {
                                Text(disp.name)
                                    .font(.system(size: 11, weight: selected ? .semibold : .medium))
                                    .lineLimit(1)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4.5)
                                    .background(
                                        Capsule().fill(selected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.05))
                                            .overlay(Capsule().strokeBorder(selected ? Color.accentColor : Color.clear, lineWidth: 1))
                                    )
                                    .foregroundColor(selected ? .accentColor : .primary)
                            }
                            .buttonStyle(.liquidPlain)
                        }
                        Spacer()
                    }
                }
            }

            Divider().opacity(0.28)

            // 3. Hover-to-Open Folder & Opt-in Hover Window Previews (compact)
            HStack(spacing: 10) {
                LiquidTogglePill(
                    title: t.hoverToOpenLabel,
                    isOn: store.config.hoverToOpenFolder,
                    onToggle: { store.setHoverToOpenFolder($0) }
                )

                if store.config.hoverToOpenFolder {
                    LiquidSizeStepper(
                        label: t.hoverDelayLabel,
                        value: Double(store.config.hoverOpenDelayMs),
                        minVal: 100,
                        maxVal: 600,
                        step: 40,
                        unit: "ms",
                        onChange: { store.setHoverOpenDelayMs(Int(round($0))) }
                    )
                }

                LiquidTogglePill(
                    title: t.windowPreviewLabel,
                    isOn: store.config.enableWindowPreview,
                    onToggle: { store.setEnableWindowPreview($0) }
                )

                if store.config.enableWindowPreview {
                    let granted = WindowPreviewService.hasScreenRecordingPermission
                    HStack(spacing: 5) {
                        Circle()
                            .fill(granted ? Color.green : Color.orange)
                            .frame(width: 6.5, height: 6.5)
                        Text(granted ? t.screenRecordingGranted : t.screenRecordingMissing)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                        if !granted {
                            Button(t.grantScreenRecordingBtn) {
                                WindowPreviewService.requestScreenRecordingPermission()
                            }
                            .buttonStyle(.liquidPlain)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(Capsule().fill(Color.orange))
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(glassCardBackground)
    }

    private func hotkeysAndProfilesSettingsCard(t: L10n) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(t.hotkeysProfilesSection)
                .font(.system(size: 13.5, weight: .bold))

            HStack {
                Button(t.workspaceTitle) { store.onWorkspace?(.scenes) }
                Button(WorkspaceTab.unread.label(t)) { store.onWorkspace?(.unread) }
                Text(store.registrationStatus).font(.caption).lineLimit(3)
            }
            Text(t.pick("按住未读快捷键打开速览。场景静音会同时暂停跳动与轮切。", "Hold the unread shortcut for the list. Muted profiles skip alerts and cycling.", "長押しで未読一覧。ミュート時は通知と切替を停止。", "길게 눌러 목록 보기. 음소거 시 알림과 순환 중단.")).font(.caption)
            // 1. Jump to Latest Unread App Hotkey
            HStack(spacing: 10) {
                LiquidTogglePill(
                    title: t.hotkeyJumpUnreadLabel,
                    isOn: store.config.jumpUnreadHotKey.enabled,
                    onToggle: { enabled in
                        var updated = store.config.jumpUnreadHotKey
                        updated.enabled = enabled
                        store.setJumpUnreadHotKey(updated)
                    }
                )

                Spacer(minLength: 8)

                HStack(spacing: 4) {
                    ForEach(GlobalHotKeyShortcut.jumpUnreadPresets, id: \.displayString) { preset in
                        let selected = store.config.jumpUnreadHotKey.keyCode == preset.keyCode
                            && store.config.jumpUnreadHotKey.modifiers == preset.modifiers
                        Button(preset.displayString) {
                            var updated = preset
                            updated.enabled = store.config.jumpUnreadHotKey.enabled
                            store.setJumpUnreadHotKey(updated)
                        }
                        .buttonStyle(.liquidPlain)
                        .font(.system(size: 11, weight: selected ? .semibold : .medium, design: .rounded))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4.5)
                        .background(
                            Capsule().fill(selected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.05))
                                .overlay(Capsule().strokeBorder(selected ? Color.accentColor : Color.clear, lineWidth: 1))
                        )
                        .foregroundColor(selected ? .accentColor : .secondary)
                    }
                }
            }

            // 2. Toggle Primary Folder Hotkey
            HStack(spacing: 10) {
                LiquidTogglePill(
                    title: t.hotkeyToggleFolderLabel,
                    isOn: store.config.toggleFolderHotKey.enabled,
                    onToggle: { enabled in
                        var updated = store.config.toggleFolderHotKey
                        updated.enabled = enabled
                        store.setToggleFolderHotKey(updated)
                    }
                )

                Spacer(minLength: 8)

                HStack(spacing: 4) {
                    ForEach(GlobalHotKeyShortcut.toggleFolderPresets, id: \.displayString) { preset in
                        let selected = store.config.toggleFolderHotKey.keyCode == preset.keyCode
                            && store.config.toggleFolderHotKey.modifiers == preset.modifiers
                        Button(preset.displayString) {
                            var updated = preset
                            updated.enabled = store.config.toggleFolderHotKey.enabled
                            store.setToggleFolderHotKey(updated)
                        }
                        .buttonStyle(.liquidPlain)
                        .font(.system(size: 11, weight: selected ? .semibold : .medium, design: .rounded))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4.5)
                        .background(
                            Capsule().fill(selected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.05))
                                .overlay(Capsule().strokeBorder(selected ? Color.accentColor : Color.clear, lineWidth: 1))
                        )
                        .foregroundColor(selected ? .accentColor : .secondary)
                    }
                }
            }

            // 3. Toggle Studio Hotkey (⌥S default — zero extra permissions)
            HStack(spacing: 10) {
                LiquidTogglePill(
                    title: t.hotkeyToggleStudioLabel,
                    isOn: store.config.toggleStudioHotKey.enabled,
                    onToggle: { enabled in
                        var updated = store.config.toggleStudioHotKey
                        updated.enabled = enabled
                        store.setToggleStudioHotKey(updated)
                    }
                )

                Spacer(minLength: 8)

                HStack(spacing: 4) {
                    ForEach(GlobalHotKeyShortcut.toggleStudioPresets, id: \.displayString) { preset in
                        let selected = store.config.toggleStudioHotKey.keyCode == preset.keyCode
                            && store.config.toggleStudioHotKey.modifiers == preset.modifiers
                        Button(preset.displayString) {
                            var updated = preset
                            updated.enabled = store.config.toggleStudioHotKey.enabled
                            store.setToggleStudioHotKey(updated)
                        }
                        .buttonStyle(.liquidPlain)
                        .font(.system(size: 11, weight: selected ? .semibold : .medium, design: .rounded))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4.5)
                        .background(
                            Capsule().fill(selected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.05))
                                .overlay(Capsule().strokeBorder(selected ? Color.accentColor : Color.clear, lineWidth: 1))
                        )
                        .foregroundColor(selected ? .accentColor : .secondary)
                    }
                }
            }

            Divider().opacity(0.24)

            // 3. Focus Profiles
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 8) {
                    Text(t.focusProfileLabel)
                        .font(.system(size: 12, weight: .semibold))

                    Spacer()

                    Button(t.addProfileBtn) {
                        if store.config.focusProfiles.isEmpty {
                            store.seedPresetFocusProfilesIfEmpty()
                            state.editingProfileID = store.config.focusProfiles.last?.id
                        } else {
                            let created = store.createFocusProfile(
                                name: "\(t.focusProfileWorkDefault) \(store.config.focusProfiles.count + 1)"
                            )
                            state.editingProfileID = created.id
                        }
                    }
                    .buttonStyle(.liquidPlain)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.accentColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4.5)
                    .background(Capsule().fill(Color.accentColor.opacity(0.12)))
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        let isAllActive = store.config.activeProfileID == nil
                        Button {
                            store.setActiveProfile(nil)
                        } label: {
                            Text(t.focusProfileAll)
                                .font(.system(size: 11.5, weight: isAllActive ? .semibold : .medium))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 5.5)
                                .background(
                                    Capsule().fill(isAllActive ? Color.accentColor : Color.primary.opacity(0.06))
                                )
                                .foregroundColor(isAllActive ? .white : .primary)
                        }
                        .buttonStyle(.liquidPlain)

                        ForEach(store.config.focusProfiles) { profile in
                            let isActive = store.config.activeProfileID == profile.id
                            Button {
                                store.setActiveProfile(profile.id)
                                state.editingProfileID = profile.id
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: profile.symbolName)
                                        .font(.system(size: 10.5))
                                    Text(profile.name)
                                        .font(.system(size: 11.5, weight: isActive ? .semibold : .medium))
                                }
                                .padding(.horizontal, 11)
                                .padding(.vertical, 5.5)
                                .background(
                                    Capsule().fill(isActive ? Color.accentColor : Color.primary.opacity(0.06))
                                )
                                .foregroundColor(isActive ? .white : .primary)
                            }
                            .buttonStyle(.liquidPlain)
                        }
                    }
                }

                if let editID = state.editingProfileID ?? store.config.activeProfileID,
                   let profile = store.config.focusProfiles.first(where: { $0.id == editID }) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            TextField(t.focusProfileWorkDefault, text: Binding(
                                get: { profile.name },
                                set: { newName in
                                    var updated = profile
                                    updated.name = newName
                                    store.updateFocusProfile(updated)
                                }
                            ))
                            .textFieldStyle(.plain)
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4.5)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.05)))
                            .frame(maxWidth: 180)

                            Spacer()

                            Button(t.deleteProfileBtn) {
                                state.editingProfileID = nil
                                store.deleteFocusProfile(id: profile.id)
                            }
                            .buttonStyle(.liquidPlain)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.red)
                        }

                        ForEach(store.config.folders) { folder in
                            let isHidden = profile.hiddenFolderIDs.contains(folder.id)
                            let isMuted = profile.mutedFolderIDs.contains(folder.id)
                            HStack(spacing: 8) {
                                Text(folder.name)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .lineLimit(1)
                                Spacer()
                                Button {
                                    var updated = profile
                                    if isHidden {
                                        updated.hiddenFolderIDs.removeAll { $0 == folder.id }
                                    } else {
                                        updated.hiddenFolderIDs.append(folder.id)
                                    }
                                    store.updateFocusProfile(updated)
                                } label: {
                                    Text(t.profileHideFolderTag)
                                        .font(.system(size: 10.5, weight: isHidden ? .semibold : .medium))
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 3.5)
                                        .background(Capsule().fill(isHidden ? Color.orange.opacity(0.22) : Color.primary.opacity(0.05)))
                                        .foregroundColor(isHidden ? .orange : .secondary)
                                }
                                .buttonStyle(.liquidPlain)

                                Button {
                                    var updated = profile
                                    if isMuted {
                                        updated.mutedFolderIDs.removeAll { $0 == folder.id }
                                    } else {
                                        updated.mutedFolderIDs.append(folder.id)
                                    }
                                    store.updateFocusProfile(updated)
                                } label: {
                                    Text(t.profileMuteFolderTag)
                                        .font(.system(size: 10.5, weight: isMuted ? .semibold : .medium))
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 3.5)
                                        .background(Capsule().fill(isMuted ? Color.purple.opacity(0.22) : Color.primary.opacity(0.05)))
                                        .foregroundColor(isMuted ? .purple : .secondary)
                                }
                                .buttonStyle(.liquidPlain)
                            }
                        }
                    }
                    .padding(11)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.primary.opacity(0.035))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
                            )
                    )
                }

                Text(t.profileHint)
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .background(glassCardBackground)
    }

    private func backupAndUpdateSettingsCard(t: L10n) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 10) {
                Text(t.configBackupSection)
                    .font(.system(size: 13, weight: .bold))

                Spacer()

                Button {
                    store.presentExportConfigPanel()
                } label: {
                    Text(t.exportConfigBtn)
                        .font(.system(size: 11.5, weight: .medium))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5.5)
                        .background(
                            Capsule()
                                .fill(Color.primary.opacity(0.06))
                                .overlay(Capsule().strokeBorder(Color.white.opacity(0.32), lineWidth: 1))
                        )
                }
                .buttonStyle(.liquidPlain)

                Button {
                    store.presentImportConfigPanel()
                } label: {
                    Text(t.importConfigBtn)
                        .font(.system(size: 11.5, weight: .medium))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5.5)
                        .background(
                            Capsule()
                                .fill(Color.primary.opacity(0.06))
                                .overlay(Capsule().strokeBorder(Color.white.opacity(0.32), lineWidth: 1))
                        )
                }
                .buttonStyle(.liquidPlain)
            }

            Divider().opacity(0.28)

            HStack(spacing: 10) {
                Text("DockNest v\(UpdateCheckerService.currentAppVersion) · \(Bundle.main.object(forInfoDictionaryKey: "BuildRevision") as? String ?? "local")")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))

                updateStatusView(t: t)

                Spacer()

                updateActionButtons(t: t)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .background(glassCardBackground)
    }

    @ViewBuilder
    private func updateStatusView(t: L10n) -> some View {
        switch store.updateOutcome {
        case .idle:
            EmptyView()
        case .checking:
            Text(t.checkingUpdatesLabel)
                .font(.system(size: 11))
                .foregroundColor(.secondary)
        case .upToDate(let current):
            Text(t.upToDateLabel(current))
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.green)
        case .available(let info):
            Text(t.updateAvailableLabel(info.version))
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundColor(.accentColor)
        case .downloading(_, _):
            Text(t.downloadingUpdateLabel)
                .font(.system(size: 11))
                .foregroundColor(.accentColor)
        case .downloadedAndVerified(_, let version):
            Text(t.updateDownloadedLabel(version))
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.green)
        case .failed(let reason):
            Text(reason)
                .font(.system(size: 11))
                .foregroundColor(.orange)
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private func updateActionButtons(t: L10n) -> some View {
        switch store.updateOutcome {
        case .available(let info):
            HStack(spacing: 6) {
                Button(t.openReleasePageBtn) {
                    NSWorkspace.shared.open(info.releasePageURL)
                }
                .buttonStyle(.liquidPlain)
                .font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color.primary.opacity(0.06)))

                Button(t.downloadVerifiedDmgBtn) {
                    store.downloadVerifiedUpdate()
                }
                .buttonStyle(.liquidPlain)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.white)
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color.accentColor))
            }
        case .downloadedAndVerified:
            Button(t.openDownloadedDmgBtn) {
                store.openDownloadedUpdate()
            }
            .buttonStyle(.liquidPlain)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundColor(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 5.5)
            .background(Capsule().fill(Color.green))
        case .checking, .downloading:
            ProgressView()
                .controlSize(.small)
        default:
            Button(t.checkForUpdatesBtn) {
                store.checkForUpdates()
            }
            .buttonStyle(.liquidPlain)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundColor(.accentColor)
            .padding(.horizontal, 11)
            .padding(.vertical, 5.5)
            .background(Capsule().fill(Color.accentColor.opacity(0.13)))
        }
    }

    // MARK: - Hero Cover Stage (Stable Layout, Zero Jitter)

    private func heroCoverStage(folder: FolderGroupConfig, t: L10n) -> some View {
        let apps = store.trackedApps(for: folder.id)

        return HStack(alignment: .center, spacing: 16) {
            ZStack(alignment: .topTrailing) {
                Image(nsImage: DockTileRenderer.renderFolderIcon(folder: folder, apps: Array(apps.prefix(4))))
                    .resizable()
                    .frame(width: 68, height: 68)
                    .contentTransition(.opacity)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: folder.glassTheme)
                    .shadow(color: .black.opacity(0.18), radius: 10, y: 5)

                if let badge = store.dockBadgeSummary(for: folder.id) {
                    Text(badge)
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                        .padding(.horizontal, 6)
                        .frame(minWidth: 20, minHeight: 20)
                        .background(Capsule().fill(DockRGBColor.defaultBadgeRed.swiftUIColor))
                        .shadow(color: .red.opacity(0.4), radius: 4, y: 2)
                        .offset(x: 4, y: -4)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    TextField(t.folderNamePlaceholder, text: binding(for: folder, keyPath: \.name))
                        .textFieldStyle(.plain)
                        .font(.system(size: 18, weight: .bold))
                        .frame(minWidth: 90, maxWidth: 158)

                    HStack(spacing: 2) {
                        ForEach(FolderCoverStyle.allCases) { style in
                            let active = folder.coverStyle == style
                            Button {
                                var updated = folder
                                updated.coverStyle = style
                                store.updateFolder(updated)
                            } label: {
                                Text(t.coverStyle(style))
                                    .font(.system(size: 11, weight: active ? .semibold : .medium))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(active ? Color.white.opacity(0.88) : Color.clear))
                                    .foregroundColor(active ? Color(red: 0.08, green: 0.11, blue: 0.18) : detailInk)
                            }
                            .buttonStyle(.liquidPlain)
                            .accessibilityAddTraits(active ? .isSelected : [])
                        }
                    }
                    .padding(2.5)
                    .background(Capsule().fill(Color.primary.opacity(0.07)))
                    .fixedSize()
                    Spacer(minLength: 4)
                    if store.isDemoMode {
                        Button { store.exitDemoMode() } label: {
                            Label(t.pick("结束模拟", "End test", "テスト終了", "테스트 종료"), systemImage: "arrow.uturn.backward")
                        }
                        .buttonStyle(.liquidPlain)
                        .help(t.exitDemoStudioCaption)
                    }
                    Button { store.simulateIncomingMessage(forFolderID: folder.id) } label: {
                        Label(t.simulateMsg, systemImage: "bell.badge")
                            .font(.system(size: 12, weight: .medium))
                            .padding(.horizontal, 11).padding(.vertical, 6)
                            .background(Color.primary.opacity(0.065), in: Capsule())
                    }
                    .buttonStyle(.liquidPlain)
                    .disabled(apps.isEmpty)
                    .help(t.simulateMsgTooltip)
                }

                HStack(spacing: 8) {
                    coverSwatches(folder: folder, t: t)
                    Text(t.coverColor + " · " + t.glassTheme(folder.glassTheme))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(detailInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.9)
                    Spacer(minLength: 0)
                    if folder.coverStyle == .symbol {
                        HStack(spacing: 3) {
                            ForEach(DockTileRenderer.suggestedSymbols, id: \.name) { item in
                                let selected = folder.symbolName == item.name
                                Button {
                                    var updated = folder
                                    updated.symbolName = item.name
                                    store.updateFolder(updated)
                                } label: {
                                    Image(systemName: item.name)
                                        .font(.system(size: 12, weight: selected ? .semibold : .regular))
                                        .frame(width: 26, height: 26)
                                        .background(Circle().fill(Color.primary.opacity(selected ? 0.13 : 0.04)))
                                        .overlay(Circle().strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 1.5))
                                }
                                .buttonStyle(.liquidPlain)
                                .accessibilityLabel(item.label)
                                .accessibilityAddTraits(selected ? .isSelected : [])
                            }
                        }
                    }
                }
                .frame(height: 32, alignment: .leading)
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 11)
        .background(glassCardBackground)
    }

    private func coverSwatches(folder: FolderGroupConfig, t: L10n) -> some View {
        HStack(spacing: 2) {
            ForEach(FolderGlassTheme.allCases) { theme in
                let selected = folder.glassTheme == theme
                let colors = theme.gradientColors
                Button {
                    guard !selected else { return }
                    var updated = folder
                    updated.glassTheme = theme
                    store.updateFolder(updated)
                } label: {
                    ZStack {
                        Circle()
                            .fill(LinearGradient(colors: [Color(colors.top), Color(colors.bottom)],
                                                 startPoint: .top, endPoint: .bottom))
                            .frame(width: 24, height: 24)
                            .overlay(Circle().strokeBorder(Color.primary.opacity(0.48), lineWidth: 1))
                        if selected {
                            Circle().strokeBorder(Color.accentColor, lineWidth: 2).frame(width: 31, height: 31)
                            Image(systemName: "checkmark")
                                .font(.system(size: 13, weight: .heavy))
                                .foregroundColor(Color(colors.symbolColor))
                        }
                    }
                    .frame(width: 32, height: 32)
                }
                .buttonStyle(.liquidPlain)
                .help(t.glassTheme(theme))
                .accessibilityLabel(t.coverColor + " · " + t.glassTheme(theme))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .fixedSize()
    }

    // MARK: - Airy Glass App Shelf

    private func glassAppShelf(folder: FolderGroupConfig, t: L10n) -> some View {
        let apps = store.trackedApps(for: folder.id)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(t.appsSectionTitle(apps.count))
                        .font(.system(size: 13, weight: .semibold)).monospacedDigit()
                    if apps.count > 1 {
                        Text(folder.coverStyle == .grid2x2 ? t.coverHint : t.reorderHint)
                            .font(.system(size: 11)).foregroundColor(detailInk).lineLimit(2)
                    }
                }

                Spacer()

                HStack(spacing: 6) {
                    Text(t.popoverStyleLabel)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(detailInk)
                        .lineLimit(1)
                        .fixedSize()

                    HStack(spacing: 2) {
                        ForEach(FolderPopoverStyle.allCases) { style in
                            let active = folder.popoverStyle == style
                            Button {
                                var updated = folder
                                updated.popoverStyle = style
                                store.updateFolder(updated)
                            } label: {
                                Text(t.popoverStyle(style))
                                    .font(.system(size: 11, weight: active ? .semibold : .medium))
                                    .lineLimit(1)
                                    .fixedSize()
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(active ? Color.white.opacity(0.88) : Color.clear))
                                    .foregroundColor(active ? Color(red: 0.08, green: 0.11, blue: 0.18) : detailInk)
                            }
                            .buttonStyle(.liquidPlain)
                            .accessibilityAddTraits(active ? .isSelected : [])
                        }
                    }
                    .padding(2)
                    .background(Capsule().fill(Color.primary.opacity(0.07)))
                    .onHover { hovering in
                        state.hoveredTipID = hovering ? "popoverStyle" : (state.hoveredTipID == "popoverStyle" ? nil : state.hoveredTipID)
                    }
                    .overlay(alignment: .topTrailing) {
                        if state.hoveredTipID == "popoverStyle" {
                            LiquidTooltipBubble(text: t.popoverStyleTooltip)
                                .offset(y: -32)
                        }
                    }
                    .zIndex(state.hoveredTipID == "popoverStyle" ? 200 : 1)
                }

                Button {
                    if !state.isAddingApp {
                        state.refreshInstalledApps()
                        state.searchText = ""
                    }
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.82)) {
                        state.isAddingApp.toggle()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: state.isAddingApp ? "checkmark" : "plus")
                            .font(.system(size: 11, weight: .bold))
                        Text(state.isAddingApp ? t.doneAdding : t.addApp)
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color.accentColor.opacity(0.14)))
                    .foregroundColor(actionInk)
                }
                .buttonStyle(.liquidPlain)
            }

            if apps.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "square.grid.2x2")
                        .font(.system(size: 26))
                        .foregroundColor(detailInk)
                    Text(t.emptyFolderTitle)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(detailInk)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 26)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 10)], spacing: 10) {
                    ForEach(Array(apps.enumerated()), id: \.element.id) { index, app in
                        let hovered = state.hoveredAppID == app.bundleIdentifier
                        VStack(spacing: 4) {
                            ZStack(alignment: .topTrailing) {
                                Image(nsImage: AppCatalog.icon(forAppPath: app.appPath))
                                    .resizable()
                                    .interpolation(.high)
                                    .frame(width: 40, height: 40)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
                                    .scaleEffect(hovered ? 1.06 : 1.0)
                                    .animation(.spring(response: 0.2, dampingFraction: 0.72), value: hovered)

                                if hovered {
                                    Button {
                                        store.removeApp(bundleIdentifier: app.bundleIdentifier, fromFolderID: folder.id)
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.system(size: 15))
                                            .foregroundColor(detailInk)
                                            .background(Circle().fill(Color.white).padding(2))
                                    }
                                    .buttonStyle(.liquidPlain)
                                    .offset(x: 6, y: -6)
                                } else if let badge = app.displayBadgeText {
                                    Text(badge)
                                        .font(.system(size: 10, weight: .bold, design: .rounded))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, badge.count > 1 ? 5 : 0)
                                        .frame(minWidth: 18, minHeight: 18)
                                        .background(Capsule().fill(DockRGBColor.defaultBadgeRed.swiftUIColor))
                                        .offset(x: 6, y: -5)
                                }
                            }

                            HStack(spacing: 4) {
                                if app.isRunning {
                                    Circle().fill(Color.green).frame(width: 6, height: 6)
                                        .help(t.runningLabel).accessibilityLabel(t.runningLabel)
                                }
                                Text(app.name)
                                    .font(.system(size: 12, weight: .medium))
                                    .lineLimit(1)
                            }

                            if folder.coverStyle == .grid2x2 {
                                Text(index < 4 ? t.coverSlot(index + 1) : t.gridSlot)
                                    .font(.system(size: 11, weight: .medium)).monospacedDigit()
                                    .foregroundColor(detailInk).lineLimit(1)
                            }
                        }
                        .frame(minHeight: 76)
                        .padding(.vertical, 8)
                        .padding(.horizontal, 6)
                        .frame(maxWidth: .infinity)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(hovered ? Color.white.opacity(0.28) : Color.primary.opacity(0.035))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .strokeBorder(hovered ? Color.white.opacity(0.55) : Color.clear, lineWidth: 1)
                                )
                        )
                        .help(app.isRunning ? app.name + " · " + t.runningLabel : app.name)
                        .onHover { isIn in
                            state.hoveredAppID = isIn ? app.bundleIdentifier : nil
                        }
                        .contextMenu {
                            Button(t.locateApp) { store.locateApp(app) }
                        }
                        .onDrag {
                            state.draggingBundleID = app.bundleIdentifier
                            return NSItemProvider(object: app.bundleIdentifier as NSString)
                        }
                        .onDrop(
                            of: [UTType.plainText],
                            delegate: StudioAppDropDelegate(
                                targetBundleID: app.bundleIdentifier,
                                state: state,
                                onReorder: { src, dst in
                                    withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                                        store.reorderApp(sourceBundleID: src, targetBundleID: dst, inFolderID: folder.id)
                                    }
                                }
                            )
                        )
                    }
                }
            }
        }
        .padding(13)
        .background(glassCardBackground)
    }

    // MARK: - Live Inline Popover Style Preview Stage

    private func livePopoverPreviewStage(folder: FolderGroupConfig, t: L10n) -> some View {
        let apps = store.trackedApps(for: folder.id)
        let metrics = FolderPopoverMetrics.compute(
            style: folder.popoverStyle,
            appCount: apps.count,
            showPermissionBanner: false,
            showDemoBanner: false
        )
        let systemIsDark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let popPalette = store.popoverAdaptivePalette(systemIsDark: systemIsDark)
        let popIsDark = !popPalette.isLight
        let popColor = popPalette.baseSurface.swiftUIColor
        let popOpacity = max(0.15, min(store.config.popoverBackgroundOpacity, 1.0))
        let primaryInk = popPalette.inkPrimary.swiftUIColor
        let secondaryInk = popPalette.inkSecondary.swiftUIColor
        let isSingleRowCapsule = folder.popoverStyle == .horizontalCapsule && !apps.isEmpty && metrics.rows == 1
        let bubbleShape = PopoverBubbleShape(
            cornerRadius: isSingleRowCapsule ? 18 : 20,
            pointerWidth: 14,
            pointerHeight: 8,
            pointerOffsetX: 0
        )

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(t.livePopoverPreviewTitle)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)

                Text(t.livePopoverPreviewBadge(style: folder.popoverStyle, cols: metrics.columns, rows: metrics.rows, count: apps.count))
                    .font(.system(size: 10.5, weight: .semibold))
                    .lineLimit(1)
                    .foregroundColor(actionInk)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3.5)
                    .background(Capsule().fill(Color.accentColor.opacity(0.13)))

                Spacer(minLength: 6)

                Label(t.livePopoverClickHint, systemImage: "cursorarrow.click")
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .foregroundColor(detailInk)
            }
            .frame(height: 22)

            Button {
                onPreviewFolder()
            } label: {
                ZStack(alignment: .bottom) {
                    livePreviewSplitWallpaper
                    VStack(spacing: 6) {
                        Spacer(minLength: 0)
                        livePreviewBubbleContent(
                            folder: folder,
                            apps: apps,
                            metrics: metrics,
                            isSingleRowCapsule: isSingleRowCapsule,
                            popIsDark: popIsDark,
                            primaryInk: primaryInk,
                            secondaryInk: secondaryInk,
                            t: t
                        )
                        .background(
                            ZStack {
                                popColor.opacity(popOpacity)
                                LinearGradient(
                                    colors: [Color.white.opacity(popIsDark ? 0.10 : 0.45), Color.clear],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            }
                        )
                        .clipShape(bubbleShape)
                        .overlay(
                            bubbleShape.strokeBorder(
                                popIsDark ? Color.white.opacity(0.24) : Color.white.opacity(0.92),
                                lineWidth: 1
                            )
                        )
                        .shadow(color: Color.black.opacity(0.22), radius: 14, y: 6)
                        .animation(.easeOut(duration: 0.18), value: folder.popoverStyle)

                        liveMiniDockAnchor(folder: folder, apps: apps)
                    }
                    .padding(.vertical, 8)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 162)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.14 : 0.65), lineWidth: 1)
                )
            }
            .buttonStyle(.liquidPlain)
            .accessibilityLabel(t.previewPopover)
            .help(t.previewPopoverTooltip)
        }
        .padding(12)
        .background(glassCardBackground)
    }

    private var livePreviewSplitWallpaper: some View {
        let isDark = colorScheme == .dark
        return VStack(spacing: 0) {
            LinearGradient(
                colors: [
                    Color(red: 0.94, green: 0.96, blue: 0.99).opacity(isDark ? 0.16 : 0.92),
                    Color(red: 0.89, green: 0.92, blue: 0.97).opacity(isDark ? 0.12 : 0.85)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            LinearGradient(
                colors: [
                    Color(red: 0.07, green: 0.25, blue: 0.46),
                    Color(red: 0.05, green: 0.14, blue: 0.28)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .frame(height: 38)
        }
    }

    @ViewBuilder
    private func livePreviewBubbleContent(
        folder: FolderGroupConfig,
        apps: [TrackedApp],
        metrics: FolderPopoverMetrics,
        isSingleRowCapsule: Bool,
        popIsDark: Bool,
        primaryInk: Color,
        secondaryInk: Color,
        t: L10n
    ) -> some View {
        let iconPillFill = popIsDark ? Color.white.opacity(0.14) : Color.black.opacity(0.07)
        if isSingleRowCapsule {
            HStack(spacing: 6) {
                ForEach(Array(apps.prefix(6))) { app in
                    VStack(spacing: 3) {
                        Image(nsImage: AppCatalog.icon(forAppPath: app.appPath))
                            .resizable()
                            .interpolation(.high)
                            .frame(width: 30, height: 30)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(alignment: .topTrailing) {
                                if let badge = app.displayBadgeText {
                                    AppUnreadBadge(badge: badge, palette: store.popoverAdaptivePalette(systemIsDark: popIsDark), compact: true)
                                }
                            }
                        Text(app.name)
                            .font(.system(size: 8.5, weight: .medium))
                            .foregroundColor(primaryInk)
                            .lineLimit(1)
                            .frame(width: 42)
                    }
                }

                VStack(spacing: 4) {
                    Circle()
                        .fill(iconPillFill)
                        .frame(width: 15, height: 15)
                        .overlay(FolderReorderGlyph(ink: primaryInk, size: 8))
                    Circle()
                        .fill(iconPillFill)
                        .frame(width: 15, height: 15)
                        .overlay(Image(systemName: "gearshape.fill").font(.system(size: 7)).foregroundColor(primaryInk))
                }
                .padding(.leading, 2)
            }
            .padding(.horizontal, 12)
            .padding(.top, 9)
            .padding(.bottom, 17)
        } else {
            let previewCols = max(1, min(metrics.columns, 4))
            let displayApps = Array(apps.prefix(previewCols * 2))
            let tileFill = popIsDark ? Color.white.opacity(0.07) : Color.black.opacity(0.04)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Text(folder.name)
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundColor(primaryInk)
                        .lineLimit(1)
                    if let badge = store.dockBadgeSummary(for: folder.id) {
                        Text(badge)
                            .font(.system(size: 8, weight: .bold, design: .rounded))
                            .foregroundColor(.white)
                            .padding(.horizontal, 4.5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.red))
                    }
                    Spacer(minLength: 8)
                    Circle()
                        .fill(iconPillFill)
                        .frame(width: 14, height: 14)
                        .overlay(FolderReorderGlyph(ink: primaryInk, size: 7))
                    Circle()
                        .fill(iconPillFill)
                        .frame(width: 14, height: 14)
                        .overlay(Image(systemName: "gearshape.fill").font(.system(size: 6.5)).foregroundColor(primaryInk))
                }

                if displayApps.isEmpty {
                    Text(t.emptyFolderTitle)
                        .font(.system(size: 10))
                        .foregroundColor(secondaryInk)
                        .frame(maxWidth: .infinity, minHeight: 36)
                } else {
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.fixed(48), spacing: 5), count: previewCols),
                        spacing: 4.5
                    ) {
                        ForEach(displayApps) { app in
                            VStack(spacing: 1.5) {
                                Image(nsImage: AppCatalog.icon(forAppPath: app.appPath))
                                    .resizable()
                                    .interpolation(.high)
                                    .frame(width: 19, height: 19)
                                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                            .overlay(alignment: .topTrailing) {
                                if let badge = app.displayBadgeText {
                                    AppUnreadBadge(badge: badge, palette: store.popoverAdaptivePalette(systemIsDark: popIsDark), compact: true)
                                }
                            }
                                Text(app.name)
                                    .font(.system(size: 7.5, weight: .medium))
                                    .foregroundColor(primaryInk)
                                    .lineLimit(1)
                            }
                            .frame(width: 48, height: 32)
                            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(tileFill))
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 6)
            .padding(.bottom, 13)
            .frame(width: max(144, CGFloat(previewCols) * 54 + 26))
        }
    }

    private func liveMiniDockAnchor(folder: FolderGroupConfig, apps: [TrackedApp]) -> some View {
        let dockPalette = store.dockAdaptivePalette
        let dockFill = dockPalette.baseSurface.swiftUIColor.opacity(store.config.dockBackgroundOpacity)
        return HStack(spacing: 7) {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(dockPalette.divider.swiftUIColor)
                .frame(width: 18, height: 18)
            Image(nsImage: DockTileRenderer.renderFolderIcon(folder: folder, apps: Array(apps.prefix(4))))
                .resizable()
                .frame(width: 22, height: 22)
                .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(dockPalette.divider.swiftUIColor)
                .frame(width: 18, height: 18)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(
            Capsule()
                .fill(dockFill)
                .overlay(Capsule().strokeBorder(Color.white.opacity(dockPalette.isLight ? 0.65 : 0.28), lineWidth: 0.8))
        )
    }

    // MARK: - Add App Drawer

    private func addAppGlassDrawer(folder: FolderGroupConfig, t: L10n) -> some View {
        let existingIDs = Set(folder.apps.map { $0.bundleIdentifier })

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                ForEach(AppCategoryFilter.allCases) { cat in
                    let active = state.selectedCategory == cat
                    Button {
                        state.selectedCategory = cat
                    } label: {
                        Text(t.category(cat))
                            .font(.system(size: 11, weight: active ? .semibold : .medium))
                            .lineLimit(1)
                            .fixedSize()
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(active ? Color.accentColor : Color.primary.opacity(0.06)))
                            .foregroundColor(active ? .white : .primary)
                    }
                    .buttonStyle(.liquidPlain)
                }

                Spacer()

                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                    TextField(t.searchAppsPlaceholder, text: $state.searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color.primary.opacity(0.06)))
                .frame(width: 190)
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 165), spacing: 8)], spacing: 8) {
                ForEach(state.filteredInstalledApps) { app in
                    let added = existingIDs.contains(app.bundleIdentifier)
                    HStack(spacing: 8) {
                        Image(nsImage: AppCatalog.icon(forAppPath: app.appPath))
                            .resizable()
                            .frame(width: 24, height: 24)
                        Text(app.name)
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(1)
                        Spacer()
                        Button {
                            if added {
                                store.removeApp(bundleIdentifier: app.bundleIdentifier, fromFolderID: folder.id)
                            } else {
                                store.addApp(app, toFolderID: folder.id)
                            }
                        } label: {
                            Text(added ? t.removeBtn : t.addBtn)
                                .font(.system(size: 11, weight: .semibold))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(added ? Color.red.opacity(0.14) : Color.accentColor.opacity(0.14)))
                                .foregroundColor(added ? .red : .accentColor)
                        }
                        .buttonStyle(.liquidPlain)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.04)))
                }
            }
        }
        .padding(16)
        .background(glassCardBackground)
    }

    // MARK: - Pinned Compact Bottom Bar (Always Fully Visible)

    private func bottomStatusBar(t: L10n) -> some View {
        let active = store.config.takeoverNativeDock

        return HStack(spacing: 10) {
            HStack(spacing: 6) {
                Circle()
                    .fill(active ? Color.accentColor : Color.green)
                    .frame(width: 7, height: 7)
                Text(active ? t.dockTakeoverModeTitle : t.dockPreviewModeTitle)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(detailInk)
                    .lineLimit(1)
            }

            if !store.isAccessibilityGranted {
                Button {
                    state.isShowingSettings = true
                    state.settingsTab = .system
                } label: {
                    HStack(spacing: 4) {
                        Circle().fill(Color.orange).frame(width: 6, height: 6)
                        Text(t.openSettings)
                            .font(.system(size: 11, weight: .semibold))
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .foregroundColor(.orange)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4.5)
                    .background(Capsule().fill(Color.orange.opacity(0.14)))
                }
                .buttonStyle(.liquidPlain)
            }

            Spacer()

            // Grouped action cluster on the right
            HStack(spacing: 8) {
                Button {
                    store.setTakeoverNativeDock(!active)
                } label: {
                    Text(store.isTransitioningTakeover ? t.switchingDockBtn : (active ? t.restoreNativeDockBtn : t.enableTakeoverBtn))
                        .font(.system(size: 11.5, weight: .semibold))
                        .lineLimit(1)
                        .fixedSize()
                        .foregroundColor(active ? Color(red: 0.08, green: 0.11, blue: 0.18) : .white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(active ? Color.white.opacity(0.86) : Color.accentColor)
                                .overlay(Capsule().strokeBorder(active ? Color.white : Color.clear, lineWidth: 1))
                        )
                }
                .buttonStyle(.liquidPlain)
                .disabled(store.isTransitioningTakeover)
                .opacity(store.isTransitioningTakeover ? 0.65 : 1.0)

                Button {
                    onQuitDockNest()
                } label: {
                    Text(t.quitDockNest)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(Color.primary.opacity(0.05))
                                .overlay(Capsule().strokeBorder(Color.white.opacity(0.32), lineWidth: 1))
                        )
                }
                .buttonStyle(.liquidPlain)
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 10)
        .background(Color.primary.opacity(0.035))
        .overlay(Rectangle().fill(Color.white.opacity(0.30)).frame(height: 1), alignment: .top)
    }

    // MARK: - Helpers

    private var glassCardBackground: some View {
        let pal = studioPalette
        return RoundedRectangle(cornerRadius: 20, style: .continuous)
            .fill(pal.cardFillRGB.swiftUIColor.opacity(pal.cardFillAlpha))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(
                        pal.isDark ? Color.white.opacity(0.14) : Color.white.opacity(0.72),
                        lineWidth: 1
                    )
            )
    }

    private func corruptedConfigBanner(t: L10n) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(.orange)
                .frame(width: 30, height: 30)
                .background(Circle().fill(Color.orange.opacity(0.16)))

            VStack(alignment: .leading, spacing: 3) {
                Text(t.corruptedConfigTitle)
                    .font(.system(size: 12.5, weight: .bold))
                Text(t.corruptedConfigMessage)
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            HStack(spacing: 8) {
                Button {
                    store.revealCorruptedConfigInFinder()
                } label: {
                    Text(t.revealConfigInFinder)
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color.primary.opacity(0.08)))
                }
                .buttonStyle(.liquidPlain)

                Button {
                    _ = store.recoverFromCorruptedConfig()
                } label: {
                    Text(t.backupAndResetConfig)
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                        .fixedSize()
                        .foregroundColor(.white)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color.orange))
                }
                .buttonStyle(.liquidPlain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.orange.opacity(0.12))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.orange.opacity(0.38), lineWidth: 1)
                )
        )
    }

    private func toastGlassBanner(message: String, t: L10n) -> some View {
        let isDark = studioPalette.isDark
        return HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.accentColor)
            Text(message)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(isDark ? .white.opacity(0.95) : Color(red: 0.10, green: 0.13, blue: 0.20))
                .lineLimit(1)
            Button(t.closeBtn) {
                store.lastActionMessage = nil
            }
            .buttonStyle(.liquidPlain)
            .font(.system(size: 11, weight: .semibold))
            .foregroundColor(.secondary)
            .padding(.leading, 4)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8.5)
        .background(
            Capsule()
                .fill(isDark ? Color(red: 0.14, green: 0.17, blue: 0.24).opacity(0.96) : Color.white.opacity(0.96))
                .overlay(
                    Capsule().strokeBorder(
                        Color.accentColor.opacity(isDark ? 0.36 : 0.28),
                        lineWidth: 1
                    )
                )
                .shadow(color: Color.black.opacity(isDark ? 0.36 : 0.16), radius: 14, y: 5)
        )
    }

    private func deleteConfirmationOverlay(folder: FolderGroupConfig, t: L10n) -> some View {
        ZStack {
            Color.black.opacity(0.24)
                .ignoresSafeArea()
                .onTapGesture {
                    withAnimation(.easeOut(duration: 0.14)) {
                        state.pendingDeleteFolder = nil
                    }
                }

            VStack(spacing: 14) {
                Image(systemName: "trash.circle.fill")
                    .font(.system(size: 36))
                    .foregroundColor(.red)

                Text(t.deleteFolderConfirmTitle(folder.name))
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(Color(red: 0.08, green: 0.11, blue: 0.18))

                Text(t.deleteFolderConfirmMessage)
                    .font(.system(size: 12.5))
                    .foregroundColor(Color(red: 0.30, green: 0.35, blue: 0.43))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 10) {
                    Button {
                        withAnimation(.easeOut(duration: 0.14)) {
                            state.pendingDeleteFolder = nil
                        }
                    } label: {
                        Text(t.cancelBtn)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundColor(Color(red: 0.15, green: 0.19, blue: 0.26))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8.5)
                            .background(Capsule().fill(Color.black.opacity(0.07)))
                    }
                    .buttonStyle(.liquidPlain)

                    Button {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                            store.deleteFolder(id: folder.id)
                            state.pendingDeleteFolder = nil
                        }
                    } label: {
                        Text(t.confirmDeleteBtn)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8.5)
                            .background(Capsule().fill(Color.red))
                    }
                    .buttonStyle(.liquidPlain)
                }
                .padding(.top, 4)
            }
            .padding(22)
            .frame(width: 320)
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(Color.white.opacity(0.94))
                    .shadow(color: Color.black.opacity(0.22), radius: 28, y: 12)
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(Color.white, lineWidth: 1.2)
                    )
            )
        }
    }

    private func binding<T>(for folder: FolderGroupConfig, keyPath: WritableKeyPath<FolderGroupConfig, T>) -> Binding<T> {
        Binding(
            get: { folder[keyPath: keyPath] },
            set: { newValue in
                var updated = folder
                updated[keyPath: keyPath] = newValue
                store.updateFolder(updated)
            }
        )
    }
}

private struct StudioAppDropDelegate: DropDelegate {
    let targetBundleID: String
    let state: StudioUIState
    let onReorder: (String, String) -> Void

    func dropEntered(info: DropInfo) {
        guard let src = state.draggingBundleID, src != targetBundleID else { return }
        onReorder(src, targetBundleID)
    }

    func performDrop(info: DropInfo) -> Bool {
        state.draggingBundleID = nil
        return true
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }
}
