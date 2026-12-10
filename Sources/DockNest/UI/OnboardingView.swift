import AppKit
import SwiftUI

@MainActor
final class OnboardingUIState: ObservableObject {
    @Published var folderName: String = ""
    @Published var selectedTheme: FolderGlassTheme = .frost
    @Published var selectedCategory: AppCategoryFilter = .messaging
    @Published var searchText: String = ""
    @Published var installedApps: [InstalledAppInfo] = []
    @Published var selectedBundleIDs: Set<String> = []
    @Published var unpinSelectedFromDock: Bool = false
    @Published var pinFolderToDock: Bool = true
    let languageMenuState = LiquidPopoverToggleState()

    func loadInstalledApps(l10n: L10n) {
        if folderName.isEmpty {
            folderName = l10n.defaultMessagingFolder
        }
        let apps = AppCatalog.scanInstalledApps()
        self.installedApps = apps
        if selectedBundleIDs.isEmpty {
            let defaultMessengers = apps.filter { $0.category == .messaging }.prefix(6)
            self.selectedBundleIDs = Set(defaultMessengers.map { $0.bundleIdentifier })
        }
    }

    var filteredApps: [InstalledAppInfo] {
        installedApps.filter { app in
            let matchCategory = selectedCategory == .all || app.category == selectedCategory
            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            let matchQuery = q.isEmpty
                || app.name.localizedCaseInsensitiveContains(q)
                || app.rawFileName.localizedCaseInsensitiveContains(q)
            return matchCategory && matchQuery
        }
    }

    var selectedAppsList: [InstalledAppInfo] {
        installedApps.filter { selectedBundleIDs.contains($0.bundleIdentifier) }
    }
}

struct OnboardingView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var store: DockNestStore
    @ObservedObject var state: OnboardingUIState
    var onFinished: () -> Void

    var body: some View {
        let t = store.l10n
        let isDark = colorScheme == .dark
        let previewFolder = FolderGroupConfig.makeDefault(
            name: state.folderName.isEmpty ? t.defaultMessagingFolder : state.folderName,
            theme: state.selectedTheme
        )
        let previewTracked = state.selectedAppsList.prefix(4).map {
            TrackedApp(
                bundleIdentifier: $0.bundleIdentifier,
                name: $0.name,
                appPath: $0.appPath,
                badgeLabel: nil,
                unreadCount: 0,
                hasUnreadDot: false,
                isRunning: false
            )
        }

        ZStack {
            VisualEffectBackdrop(material: isDark ? .hudWindow : .popover, blendingMode: .behindWindow)
                .ignoresSafeArea()

            Color(isDark ? NSColor(calibratedRed: 0.09, green: 0.11, blue: 0.15, alpha: 0.72) : NSColor(calibratedRed: 0.96, green: 0.97, blue: 0.99, alpha: 0.76))
                .ignoresSafeArea()

            LinearGradient(
                colors: [Color.white.opacity(isDark ? 0.08 : 0.42), Color.white.opacity(isDark ? 0.01 : 0.08), Color.clear],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)

            VStack(spacing: 18) {
                // Top language switcher aligned with traffic lights
                HStack {
                    Spacer()
                    LiquidLanguagePicker(store: store, state: state.languageMenuState)
                }
                .padding(.top, 10)
                .zIndex(50)

                // Hero Welcome Row
                HStack(spacing: 18) {
                    Image(nsImage: DockTileRenderer.renderFolderIcon(folder: previewFolder, apps: previewTracked))
                        .resizable()
                        .frame(width: 78, height: 78)
                        .shadow(color: .black.opacity(0.18), radius: 14, y: 6)

                    VStack(alignment: .leading, spacing: 6) {
                        Text(t.welcomeTitle)
                            .font(.system(size: 22, weight: .bold))
                        Text(t.welcomeSubtitle)
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                }
                .padding(.horizontal, 6)

                // Glass Name + Theme Bar
                HStack(spacing: 14) {
                    TextField(t.folderNamePlaceholder, text: $state.folderName)
                        .textFieldStyle(.plain)
                        .font(.system(size: 15, weight: .semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(
                            Capsule()
                                .fill(Color.primary.opacity(0.06))
                                .overlay(Capsule().strokeBorder(Color.white.opacity(0.45), lineWidth: 1))
                        )
                        .frame(width: 230)

                    Spacer()

                    HStack(spacing: 8) {
                        ForEach(FolderGlassTheme.allCases) { theme in
                            let colors = theme.gradientColors
                            Button {
                                state.selectedTheme = theme
                            } label: {
                                Circle()
                                    .fill(LinearGradient(colors: [Color(colors.top), Color(colors.bottom)], startPoint: .top, endPoint: .bottom))
                                    .frame(width: 22, height: 22)
                                    .overlay(
                                        Circle().strokeBorder(
                                            state.selectedTheme == theme ? Color.accentColor : Color.white.opacity(0.65),
                                            lineWidth: state.selectedTheme == theme ? 2.5 : 1.2
                                        )
                                    )
                            }
                            .buttonStyle(.liquidPlain)
                            .help(t.glassTheme(theme))
                        }
                    }
                }

                // Floating Glass App Picker Card
                VStack(spacing: 12) {
                    HStack(spacing: 6) {
                        ForEach(AppCategoryFilter.allCases) { cat in
                            let active = state.selectedCategory == cat
                            Button {
                                state.selectedCategory = cat
                            } label: {
                                Text(t.category(cat))
                                    .font(.system(size: 12, weight: active ? .semibold : .medium))
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 5)
                                    .background(
                                        Capsule().fill(active ? Color.accentColor : Color.primary.opacity(0.06))
                                    )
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

                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 152), spacing: 10)], spacing: 10) {
                            ForEach(state.filteredApps) { app in
                                let isSelected = state.selectedBundleIDs.contains(app.bundleIdentifier)
                                HStack(spacing: 8) {
                                    Image(nsImage: AppCatalog.icon(forAppPath: app.appPath))
                                        .resizable()
                                        .frame(width: 28, height: 28)

                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(app.name)
                                            .font(.system(size: 12, weight: .medium))
                                            .lineLimit(1)
                                        if app.isPinnedInDock {
                                            Text(t.pinnedInDockBadge)
                                                .font(.system(size: 10))
                                                .foregroundColor(.secondary)
                                        }
                                    }

                                    Spacer()

                                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                        .foregroundColor(isSelected ? .accentColor : .secondary.opacity(0.45))
                                        .font(.system(size: 15))
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background(
                                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                                        .fill(isSelected ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.04))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                                .strokeBorder(isSelected ? Color.accentColor.opacity(0.45) : Color.white.opacity(0.20), lineWidth: 1)
                                        )
                                )
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    if isSelected {
                                        state.selectedBundleIDs.remove(app.bundleIdentifier)
                                    } else {
                                        state.selectedBundleIDs.insert(app.bundleIdentifier)
                                    }
                                }
                            }
                        }
                    }
                    .frame(maxHeight: .infinity)
                }
                .padding(14)
                .background(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(Color.primary.opacity(0.04))
                        .overlay(
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.32), lineWidth: 1)
                        )
                )

                // Safe preview info + CTA
                VStack(spacing: 12) {
                    Text(t.previewSafetyHint)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    HStack {
                        Text(t.selectedCount(state.selectedBundleIDs.count))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.secondary)

                        Spacer()

                        if !store.isAccessibilityGranted {
                            Button(t.openSettings) {
                                store.requestAccessibilityPermission()
                            }
                            .buttonStyle(.liquidPlain)
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(Color.orange.opacity(0.18)))
                            .foregroundColor(.orange)
                        }

                        Button {
                            store.skipOnboarding()
                            onFinished()
                        } label: {
                            Text(t.skipOnboarding)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(.secondary)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(Capsule().fill(Color.primary.opacity(0.06)))
                        }
                        .buttonStyle(.liquidPlain)

                        Button {
                            let entries = state.selectedAppsList.map {
                                StoredAppEntry(bundleIdentifier: $0.bundleIdentifier, name: $0.name, appPath: $0.appPath)
                            }
                            let finalName = state.folderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                ? t.defaultMessagingFolder
                                : state.folderName
                            let firstFolder = FolderGroupConfig.makeDefault(
                                name: finalName,
                                theme: state.selectedTheme,
                                apps: entries
                            )
                            store.completeOnboarding(initialFolders: [firstFolder])
                            onFinished()
                        } label: {
                            Text(t.finishOnboarding)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 20)
                                .padding(.vertical, 9)
                                .background(Capsule().fill(Color.accentColor))
                        }
                        .buttonStyle(.liquidPlain)
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 22)
        }
        .frame(minWidth: 740, minHeight: 570)
    }
}
