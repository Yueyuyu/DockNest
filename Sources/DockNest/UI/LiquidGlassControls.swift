import SwiftUI

/// 替代系统 plain 按钮样式：整个标签区域（含内边距、透明背景、Spacer）都可点击。
/// 原生 `.plain` 只响应标签里「不透明像素」，未选中分段按钮（背景为 Color.clear）、
/// 下拉菜单行右侧空白等位置会出现点不动的现象。
struct LiquidHitPlainButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.72 : 1)
    }
}

extension ButtonStyle where Self == LiquidHitPlainButtonStyle {
    static var liquidPlain: LiquidHitPlainButtonStyle { LiquidHitPlainButtonStyle() }
}

/// Instant zero-delay macOS-style floating hover tooltip (avoids sluggish/swallowed native .help on borderless glass windows).
struct LiquidTooltipBubble: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .foregroundColor(.white)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                Capsule()
                    .fill(Color(red: 0.10, green: 0.12, blue: 0.17).opacity(0.97))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.20), lineWidth: 0.8))
                    .shadow(color: Color.black.opacity(0.24), radius: 8, y: 3)
            )
            .allowsHitTesting(false)
    }
}

@MainActor
final class LiquidPopoverToggleState: ObservableObject {
    @Published var isOpen: Bool = false
    @Published var hoveredID: String? = nil
}

/// Custom Liquid Glass language switcher (replaces clunky native macOS Menu popover).
struct LiquidLanguagePicker: View {
    @ObservedObject var store: DockNestStore
    @ObservedObject var state: LiquidPopoverToggleState

    private let options: [(lang: AppLanguage, title: String, code: String)] = [
        (.zh, "简体中文", "中"),
        (.en, "English", "EN"),
        (.ja, "日本語", "日"),
        (.ko, "한국어", "한")
    ]

    private var currentTitle: String {
        switch store.config.language.resolved {
        case .zh: return "中文"
        case .en: return "EN"
        case .ja: return "日本語"
        case .ko: return "한국어"
        }
    }

    var body: some View {
        Button {
            withAnimation(.spring(response: 0.22, dampingFraction: 0.82)) {
                state.isOpen.toggle()
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "globe")
                    .font(.system(size: 11, weight: .medium))
                Text(currentTitle)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize()
            }
            .foregroundColor(.primary.opacity(0.85))
            .padding(.horizontal, 11)
            .padding(.vertical, 5.5)
            .background(
                Capsule()
                    .fill(state.isOpen ? Color.white.opacity(0.85) : Color.primary.opacity(0.07))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.45), lineWidth: 1))
            )
        }
        .buttonStyle(.liquidPlain)
        .overlay(alignment: .topTrailing) {
            if state.isOpen {
                VStack(spacing: 2) {
                    ForEach(options, id: \.lang.id) { item in
                        let isSelected = store.config.language.resolved == item.lang.resolved
                        let isHovered = state.hoveredID == item.lang.rawValue

                        Button {
                            store.setLanguage(item.lang)
                            withAnimation(.easeOut(duration: 0.14)) {
                                state.isOpen = false
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Text(item.code)
                                    .font(.system(size: 10, weight: .bold))
                                    .frame(width: 20, height: 18)
                                    .background(
                                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                                            .fill(isSelected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.07))
                                    )
                                    .foregroundColor(isSelected ? .accentColor : .secondary)

                                Text(item.title)
                                    .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                                    .foregroundColor(isSelected ? Color(red: 0.06, green: 0.09, blue: 0.16) : Color(red: 0.15, green: 0.19, blue: 0.26))
                                    .lineLimit(1)
                                    .fixedSize()

                                Spacer(minLength: 6)

                                if isSelected {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundColor(.accentColor)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(isSelected ? Color.accentColor.opacity(0.11) : (isHovered ? Color.black.opacity(0.05) : Color.clear))
                            )
                        }
                        .buttonStyle(.liquidPlain)
                        .onHover { hovering in
                            state.hoveredID = hovering ? item.lang.rawValue : nil
                        }
                    }
                }
                .padding(6)
                .frame(width: 136)
                .background(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(Color.white.opacity(0.92))
                        .shadow(color: Color.black.opacity(0.16), radius: 16, y: 8)
                        .overlay(
                            RoundedRectangle(cornerRadius: 15, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.95), lineWidth: 1)
                        )
                )
                .offset(y: 34)
                .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .topTrailing)))
                .zIndex(999)
            }
        }
    }
}

struct LiquidMoreActionItem: Identifiable {
    let id: String
    let title: String
    let icon: String
    let isDestructive: Bool
    let action: () -> Void
}

/// Custom Liquid Glass compact action dropdown (no system arrow, crisp glass styling).
struct LiquidMoreMenu: View {
    @ObservedObject var state: LiquidPopoverToggleState
    let items: [LiquidMoreActionItem]

    var body: some View {
        Button {
            withAnimation(.spring(response: 0.22, dampingFraction: 0.82)) {
                state.isOpen.toggle()
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.primary.opacity(0.85))
                .frame(width: 30, height: 26)
                .background(
                    Capsule()
                        .fill(state.isOpen ? Color.white.opacity(0.88) : Color.primary.opacity(0.07))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.45), lineWidth: 1))
                )
        }
        .buttonStyle(.liquidPlain)
        .overlay(alignment: .topTrailing) {
            if state.isOpen {
                VStack(spacing: 2) {
                    ForEach(items) { item in
                        let isHovered = state.hoveredID == item.id
                        Button {
                            state.isOpen = false
                            item.action()
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: item.icon)
                                    .font(.system(size: 11, weight: .medium))
                                    .frame(width: 14)
                                Text(item.title)
                                    .font(.system(size: 12, weight: .medium))
                                    .lineLimit(1)
                                    .fixedSize()
                                Spacer(minLength: 4)
                            }
                            .foregroundColor(item.isDestructive ? .red : Color(red: 0.12, green: 0.16, blue: 0.24))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(isHovered ? (item.isDestructive ? Color.red.opacity(0.10) : Color.black.opacity(0.05)) : Color.clear)
                            )
                        }
                        .buttonStyle(.liquidPlain)
                        .onHover { hovering in
                            state.hoveredID = hovering ? item.id : nil
                        }
                    }
                }
                .padding(6)
                .frame(width: 152)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.white.opacity(0.93))
                        .shadow(color: Color.black.opacity(0.16), radius: 16, y: 8)
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.95), lineWidth: 1)
                        )
                )
                .offset(y: 32)
                .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .topTrailing)))
                .zIndex(999)
            }
        }
    }
}

/// Modern Liquid Glass capsule toggle pill (replaces dated macOS square checkboxes).
struct LiquidTogglePill: View {
    @Environment(\.colorScheme) private var colorScheme
    let title: String
    let isOn: Bool
    let onToggle: (Bool) -> Void

    var body: some View {
        let isDark = colorScheme == .dark
        let trackFill: Color = isOn ? Color.accentColor : Color.primary.opacity(isDark ? 0.22 : 0.16)
        let titleColor: Color = isOn ? .primary : .primary.opacity(0.78)
        let pillFill: Color = isOn
            ? (isDark ? Color.white.opacity(0.14) : Color.white.opacity(0.84))
            : Color.primary.opacity(0.06)
        let pillStroke: Color = isOn
            ? (isDark ? Color.white.opacity(0.26) : Color.white.opacity(0.95))
            : Color.white.opacity(isDark ? 0.12 : 0.32)

        return Button {
            withAnimation(.spring(response: 0.22, dampingFraction: 0.78)) {
                onToggle(!isOn)
            }
        } label: {
            HStack(spacing: 7) {
                ZStack(alignment: isOn ? .trailing : .leading) {
                    Capsule()
                        .fill(trackFill)
                        .frame(width: 26, height: 15)
                    Circle()
                        .fill(Color.white)
                        .frame(width: 11, height: 11)
                        .shadow(color: Color.black.opacity(0.18), radius: 2, y: 1)
                        .padding(2)
                }

                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(titleColor)
                    .lineLimit(1)
                    .fixedSize()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5.5)
            .background(
                Capsule()
                    .fill(pillFill)
                    .overlay(Capsule().strokeBorder(pillStroke, lineWidth: 1))
            )
        }
        .buttonStyle(.liquidPlain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Modern Liquid Glass compact size/percent stepper with generous hit targets.
struct LiquidSizeStepper: View {
    @Environment(\.colorScheme) private var colorScheme
    let label: String
    let value: Double
    let minVal: Double
    let maxVal: Double
    let step: Double
    var unit: String = ""
    let onChange: (Double) -> Void

    var body: some View {
        let isDark = colorScheme == .dark
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.primary.opacity(0.78))
                .lineLimit(1)
                .fixedSize()

            HStack(spacing: 2) {
                Button {
                    onChange(max(minVal, value - step))
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 10.5, weight: .bold))
                        .frame(width: 28, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.liquidPlain)
                .disabled(value <= minVal)
                .opacity(value <= minVal ? 0.30 : 0.90)

                Text("\(Int(round(value)))\(unit)")
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .frame(minWidth: unit.isEmpty ? 30 : 42)

                Button {
                    onChange(min(maxVal, value + step))
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 10.5, weight: .bold))
                        .frame(width: 28, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.liquidPlain)
                .disabled(value >= maxVal)
                .opacity(value >= maxVal ? 0.30 : 0.90)
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            .background(
                Capsule()
                    .fill(Color.primary.opacity(0.06))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(isDark ? 0.16 : 0.42), lineWidth: 1))
            )
        }
    }
}

/// Sleek tick-free Liquid Glass draggable slider (macOS Control Center aesthetic).
struct LiquidSmoothSlider: View {
    let value: Double
    let minVal: Double
    let maxVal: Double
    let step: Double
    let onChange: (Double) -> Void

    var body: some View {
        GeometryReader { geo in
            let trackWidth = max(1, geo.size.width - 16)
            let progress = max(0, min(1, (value - minVal) / max(0.001, maxVal - minVal)))
            let thumbX = progress * trackWidth

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.11))
                    .frame(height: 6)
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.32), lineWidth: 0.8))

                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: max(6, thumbX + 8), height: 6)

                Circle()
                    .fill(Color.white)
                    .frame(width: 16, height: 16)
                    .shadow(color: Color.black.opacity(0.20), radius: 4, y: 1.5)
                    .overlay(Circle().strokeBorder(Color.black.opacity(0.06), lineWidth: 0.6))
                    .offset(x: thumbX)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        let clampedX = max(0, min(trackWidth, gesture.location.x - 8))
                        let ratio = clampedX / trackWidth
                        let raw = minVal + ratio * (maxVal - minVal)
                        let snapped = (raw / step).rounded() * step
                        let finalVal = max(minVal, min(maxVal, snapped))
                        if abs(finalVal - value) >= 0.001 {
                            onChange(finalVal)
                        }
                    }
            )
        }
        .frame(height: 22)
    }
}
