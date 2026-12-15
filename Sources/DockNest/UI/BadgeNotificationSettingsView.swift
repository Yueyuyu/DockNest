import AppKit
import SwiftUI

/// Unified per-app badge control, live multi-source diagnostics, and macOS Notification deep-link center.
struct BadgeNotificationSettingsView: View {
    @ObservedObject var store: DockNestStore
    @ObservedObject var state: StudioUIState
    let studioPalette: AdaptiveStudioPalette

    private var t: L10n { store.l10n }
    private var badgeInk: Color {
        studioPalette.isDark ? Color(red: 1.0, green: 0.50, blue: 0.46) : DockRGBColor.defaultBadgeRed.swiftUIColor
    }
    private var blueActionInk: Color {
        studioPalette.isDark ? Color(red: 0.56, green: 0.79, blue: 1.0) : .accentColor
    }

    private var filteredDiagnostics: [AppBadgeDiagnostic] {
        guard let filterID = state.notificationsFolderFilterID else {
            return store.appBadgeDiagnostics
        }
        return store.appBadgeDiagnostics.filter { $0.folderIDs.contains(filterID) }
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
            .fill(studioPalette.cardFillRGB.swiftUIColor.opacity(studioPalette.cardFillAlpha))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(
                        studioPalette.isDark ? Color.white.opacity(0.14) : Color.white.opacity(0.72),
                        lineWidth: 1
                    )
            )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            headerCard
            appListCard
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Header & Quick Diagnostics Card

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "bell.badge.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(badgeInk)
                    .frame(width: 28, height: 28)
                    .background(
                        Circle().fill(badgeInk.opacity(studioPalette.isDark ? 0.20 : 0.14))
                    )

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 7) {
                        Text(t.badgeCenterTitle)
                            .font(.system(size: 13.5, weight: .bold))
                            .lineLimit(1)
                        statusPill
                        if store.isAccessibilityGranted && store.appsNeedingRelaunchSyncCount > 0 {
                            staleCountPill(store.appsNeedingRelaunchSyncCount)
                        }
                    }
                }

                Spacer(minLength: 8)

                HStack(spacing: 6) {
                    if !store.isAccessibilityGranted {
                        Button {
                            store.requestAccessibilityPermission()
                        } label: {
                            Text(t.openSettings)
                                .font(.system(size: 11, weight: .semibold))
                                .lineLimit(1)
                                .fixedSize()
                                .foregroundColor(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5.5)
                                .background(Capsule().fill(Color.orange))
                        }
                        .buttonStyle(.liquidPlain)
                    }

                    Button {
                        store.refreshNow()
                        store.lastActionMessage = t.toastBadgeDiagnosticsRefreshed
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 10.5, weight: .semibold))
                            Text(t.badgeCenterRefreshBtn)
                                .font(.system(size: 11, weight: .medium))
                                .lineLimit(1)
                                .fixedSize()
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5.5)
                        .background(
                            Capsule()
                                .fill(Color.primary.opacity(0.06))
                                .overlay(Capsule().strokeBorder(Color.white.opacity(studioPalette.isDark ? 0.16 : 0.45), lineWidth: 1))
                        )
                    }
                    .buttonStyle(.liquidPlain)
                    .accessibilityIdentifier("badgeCenterRefreshBtn")

                    Button {
                        store.openSystemNotificationSettings(bundleIdentifier: nil)
                    } label: {
                        HStack(spacing: 4) {
                            Text(t.badgeCenterOpenAllSystemBtn)
                                .font(.system(size: 11, weight: .semibold))
                                .lineLimit(1)
                                .fixedSize()
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 9.5, weight: .bold))
                        }
                        .foregroundColor(blueActionInk)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5.5)
                        .background(
                            Capsule()
                                .fill(blueActionInk.opacity(studioPalette.isDark ? 0.18 : 0.12))
                                .overlay(Capsule().strokeBorder(blueActionInk.opacity(0.30), lineWidth: 1))
                        )
                    }
                    .buttonStyle(.liquidPlain)
                    .accessibilityIdentifier("badgeCenterSystemOverviewBtn")

                    if store.hasCustomAppBadgePreferences {
                        Button {
                            store.resetAppBadgePreferences()
                        } label: {
                            Text(t.badgeCenterResetBtn)
                                .font(.system(size: 11, weight: .medium))
                                .lineLimit(1)
                                .fixedSize()
                                .foregroundColor(.secondary)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5.5)
                                .background(Capsule().fill(Color.primary.opacity(0.05)))
                        }
                        .buttonStyle(.liquidPlain)
                        .accessibilityIdentifier("badgeCenterResetBtn")
                    }
                }
            }

            HStack(alignment: .top, spacing: 7) {
                Image(systemName: "info.circle.fill")
                    .font(.system(size: 11.5))
                    .foregroundColor(.accentColor.opacity(0.85))
                    .padding(.top, 1)
                Text(t.badgeCenterGuideBanner)
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Color.accentColor.opacity(studioPalette.isDark ? 0.12 : 0.07))
            )
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground)
    }

    private var statusPill: some View {
        let color: Color = {
            if !store.isAccessibilityGranted { return .orange }
            if store.isBadgeReadDegraded { return .orange }
            return .green
        }()
        let text: String = {
            if !store.isAccessibilityGranted { return t.accessMissing }
            if store.isBadgeReadDegraded { return t.badgeCenterDegradedPill }
            return t.badgeCenterReadyPill
        }()

        return HStack(spacing: 4.5) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(text)
                .font(.system(size: 10.5, weight: .semibold))
                .lineLimit(1)
                .fixedSize()
        }
        .foregroundColor(color)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Capsule().fill(color.opacity(0.14)))
    }

    private func staleCountPill(_ count: Int) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 9.5))
            Text(t.badgeCenterNeedSyncPill(count))
                .font(.system(size: 10.5, weight: .semibold))
                .lineLimit(1)
                .fixedSize()
        }
        .foregroundColor(.orange)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Capsule().fill(Color.orange.opacity(0.14)))
    }

    // MARK: - Grouped Apps Control List Card

    private var appListCard: some View {
        let items = filteredDiagnostics
        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Text(t.badgeCenterGroupedAppsHeader(items.count))
                    .font(.system(size: 12.5, weight: .bold))
                    .lineLimit(1)

                if store.config.folders.count > 1 {
                    folderFilterBar
                }

                Spacer(minLength: 8)
            }

            if items.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "app.badge")
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                    Text(t.badgeCenterEmptyState)
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .center)
            } else {
                VStack(spacing: 6) {
                    ForEach(items) { diag in
                        AppBadgeDiagnosticRow(
                            diagnostic: diag,
                            isAccessibilityGranted: store.isAccessibilityGranted,
                            isDark: studioPalette.isDark,
                            t: t,
                            onUpdatePreference: { updated in
                                store.setAppBadgePreference(updated, for: diag.bundleIdentifier)
                            },
                            onOpenSystemSettings: {
                                store.openSystemNotificationSettings(bundleIdentifier: diag.bundleIdentifier)
                            },
                            onRelaunchSync: {
                                store.relaunchApp(bundleIdentifier: diag.bundleIdentifier, appPath: diag.appPath)
                            }
                        )
                    }
                }
            }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground)
    }

    private var folderFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                let allSelected = state.notificationsFolderFilterID == nil
                Button {
                    state.notificationsFolderFilterID = nil
                } label: {
                    Text(t.badgeCenterFilterAll)
                        .font(.system(size: 10.5, weight: allSelected ? .semibold : .medium))
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 8.5)
                        .padding(.vertical, 3.5)
                        .background(Capsule().fill(allSelected ? Color.accentColor : Color.primary.opacity(0.06)))
                        .foregroundColor(allSelected ? .white : .secondary)
                }
                .buttonStyle(.liquidPlain)

                ForEach(store.config.folders) { folder in
                    let selected = state.notificationsFolderFilterID == folder.id
                    Button {
                        state.notificationsFolderFilterID = folder.id
                    } label: {
                        Text(folder.name)
                            .font(.system(size: 10.5, weight: selected ? .semibold : .medium))
                            .lineLimit(1)
                            .fixedSize()
                            .padding(.horizontal, 8.5)
                            .padding(.vertical, 3.5)
                            .background(Capsule().fill(selected ? Color.accentColor : Color.primary.opacity(0.06)))
                            .foregroundColor(selected ? .white : .secondary)
                    }
                    .buttonStyle(.liquidPlain)
                }
            }
        }
    }
}

// MARK: - Single App Row & Compact Policy Toggle Chip

private struct AppBadgeDiagnosticRow: View {
    let diagnostic: AppBadgeDiagnostic
    let isAccessibilityGranted: Bool
    let isDark: Bool
    let t: L10n
    let onUpdatePreference: (AppBadgePreference) -> Void
    let onOpenSystemSettings: () -> Void
    let onRelaunchSync: () -> Void

    private var badgeInk: Color {
        isDark ? Color(red: 1.0, green: 0.50, blue: 0.46) : DockRGBColor.defaultBadgeRed.swiftUIColor
    }

    private var blueActionInk: Color {
        isDark ? Color(red: 0.56, green: 0.79, blue: 1.0) : .accentColor
    }

    var body: some View {
        let pref = diagnostic.preference

        HStack(spacing: 10) {
            Image(nsImage: AppCatalog.icon(forAppPath: diagnostic.appPath))
                .resizable()
                .interpolation(.high)
                .frame(width: 28, height: 28)
                .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))

            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 6) {
                    Text(diagnostic.name)
                        .font(.system(size: 12.5, weight: .semibold))
                        .lineLimit(1)

                    Circle()
                        .fill(diagnostic.isRunning ? Color.green : Color.secondary.opacity(0.35))
                        .frame(width: 6, height: 6)

                    if let firstFolder = diagnostic.folderNames.first {
                        let folderLabel = diagnostic.folderNames.count > 1
                            ? "\(firstFolder) +\(diagnostic.folderNames.count - 1)"
                            : firstFolder
                        Text(folderLabel)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(Color.primary.opacity(0.06)))
                    }
                }

                statusSubtitleRow(pref: pref)
            }
            .frame(minWidth: 160, alignment: .leading)

            Spacer(minLength: 6)

            HStack(spacing: 5) {
                BadgePolicyToggleChip(
                    title: t.badgeToggleShow,
                    systemImage: pref.showBadge ? "app.badge.fill" : "app.badge",
                    isOn: pref.showBadge,
                    isDisabled: false,
                    isDark: isDark,
                    accentColor: badgeInk,
                    helpText: t.badgeToggleShowHelp,
                    accessibilityID: "badgeShow:\(diagnostic.id)"
                ) {
                    var next = pref
                    next.showBadge.toggle()
                    onUpdatePreference(next)
                }

                BadgePolicyToggleChip(
                    title: t.badgeToggleBounce,
                    systemImage: "arrow.up.and.down",
                    isOn: pref.showBadge && pref.bounceOnNewBadge,
                    isDisabled: !pref.showBadge,
                    isDark: isDark,
                    accentColor: blueActionInk,
                    helpText: t.badgeToggleBounceHelp,
                    accessibilityID: "badgeBounce:\(diagnostic.id)"
                ) {
                    var next = pref
                    next.bounceOnNewBadge.toggle()
                    onUpdatePreference(next)
                }

                BadgePolicyToggleChip(
                    title: t.badgeToggleJump,
                    systemImage: "bolt.fill",
                    isOn: pref.showBadge && pref.includeInUnreadJump,
                    isDisabled: !pref.showBadge,
                    isDark: isDark,
                    accentColor: blueActionInk,
                    helpText: t.badgeToggleJumpHelp,
                    accessibilityID: "badgeJump:\(diagnostic.id)"
                ) {
                    var next = pref
                    next.includeInUnreadJump.toggle()
                    onUpdatePreference(next)
                }

                Rectangle()
                    .fill(Color.primary.opacity(0.12))
                    .frame(width: 1, height: 16)
                    .padding(.horizontal, 2)

                Button {
                    onOpenSystemSettings()
                } label: {
                    HStack(spacing: 3) {
                        Text(t.badgeOpenAppSystemBtn)
                            .font(.system(size: 10.5, weight: .semibold))
                            .lineLimit(1)
                            .fixedSize()
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 8.5, weight: .bold))
                    }
                    .foregroundColor(blueActionInk)
                    .padding(.horizontal, 8.5)
                    .padding(.vertical, 5)
                    .background(
                        Capsule()
                            .fill(blueActionInk.opacity(isDark ? 0.18 : 0.11))
                            .overlay(Capsule().strokeBorder(blueActionInk.opacity(0.28), lineWidth: 1))
                    )
                }
                .buttonStyle(.liquidPlain)
                .accessibilityIdentifier("badgeSystem:\(diagnostic.id)")
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(isDark ? 0.08 : 0.04))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(
                            diagnostic.needsRelaunchSync
                                ? Color.orange.opacity(0.40)
                                : Color.white.opacity(isDark ? 0.08 : 0.42),
                            lineWidth: 1
                        )
                )
        )
    }

    @ViewBuilder
    private func statusSubtitleRow(pref: AppBadgePreference) -> some View {
        HStack(spacing: 6) {
            if diagnostic.hasRawUnread, let label = diagnostic.rawBadgeLabel {
                Text(t.badgeStatusLiveReading(label, source: diagnostic.badgeSource))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(badgeInk)
                    .lineLimit(1)

                if !pref.showBadge {
                    Text(t.badgeStatusHiddenTag)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.primary.opacity(0.07)))
                        .lineLimit(1)
                }
            } else if !isAccessibilityGranted {
                Text(t.badgeStatusNeedsAccessibility)
                    .font(.system(size: 10.5))
                    .foregroundColor(.orange)
                    .lineLimit(1)
            } else if !diagnostic.isRunning {
                Text(t.badgeStatusNotRunning)
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            } else if diagnostic.needsRelaunchSync {
                Text(t.badgeStatusStaleDock)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundColor(.orange)
                    .lineLimit(1)

                Button {
                    onRelaunchSync()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 9, weight: .semibold))
                        Text(t.badgeRelaunchSyncBtn)
                            .font(.system(size: 10, weight: .semibold))
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.orange))
                }
                .buttonStyle(.liquidPlain)
                .accessibilityIdentifier("badgeRelaunch:\(diagnostic.id)")
            } else {
                Text(t.badgeStatusNoUnread)
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
        }
    }
}

private struct BadgePolicyToggleChip: View {
    let title: String
    let systemImage: String
    let isOn: Bool
    let isDisabled: Bool
    let isDark: Bool
    let accentColor: Color
    let helpText: String
    let accessibilityID: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3.5) {
                Image(systemName: systemImage)
                    .font(.system(size: 9.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 10.5, weight: isOn ? .semibold : .medium))
                    .lineLimit(1)
                    .fixedSize()
            }
            .foregroundColor(isOn ? accentColor : .secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                Capsule()
                    .fill(isOn ? accentColor.opacity(isDark ? 0.20 : 0.14) : Color.primary.opacity(0.05))
                    .overlay(
                        Capsule().strokeBorder(
                            isOn ? accentColor.opacity(isDark ? 0.38 : 0.32) : Color.clear,
                            lineWidth: 1
                        )
                    )
            )
            .opacity(isDisabled ? 0.42 : 1.0)
        }
        .buttonStyle(.liquidPlain)
        .disabled(isDisabled)
        .help(helpText)
        .accessibilityLabel("\(title) \(isOn ? "ON" : "OFF")")
        .accessibilityIdentifier(accessibilityID)
    }
}
