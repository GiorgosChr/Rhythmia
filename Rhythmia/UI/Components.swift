import SwiftUI
#if os(macOS)
import AppKit
#endif

// MARK: - Theme

enum Theme: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: Self { self }
    var title: String { rawValue.capitalized }
}

extension View {
    /// Manual light/dark override; `.system` follows the OS.
    @ViewBuilder func themed(_ theme: Theme) -> some View {
        #if os(macOS)
        // preferredColorScheme(nil) doesn't switch back to the system look on macOS; NSApp.appearance does.
        onChange(of: theme, initial: true) {
            NSApp.appearance = switch theme {
            case .system: nil
            case .light: NSAppearance(named: .aqua)
            case .dark: NSAppearance(named: .darkAqua)
            }
        }
        #else
        preferredColorScheme(theme == .system ? nil : theme == .dark ? .dark : .light)
        #endif
    }

    /// Skeleton handoff: shimmering placeholder while loading, crossfading into the real content.
    func skeleton(_ loading: Bool) -> some View {
        ZStack {
            if loading {
                redacted(reason: .placeholder).modifier(Shimmer()).transition(.opacity)
            } else {
                transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: loading)
    }
}

private struct Shimmer: ViewModifier {
    @State private var offset: CGFloat = -1

    func body(content: Content) -> some View {
        content.overlay {
            GeometryReader { geo in
                LinearGradient(colors: [.clear, .white.opacity(0.45), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: geo.size.width)
                    .offset(x: offset * geo.size.width)
            }
            .mask(content)
            .allowsHitTesting(false)
        }
        .onAppear {
            withAnimation(.linear(duration: 1.2).repeatForever(autoreverses: false)) { offset = 1 }
        }
    }
}

// MARK: - Toggle squash

/// A switch whose knob stretches while it travels and squashes when it lands.
struct SquashToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack {
                configuration.label
                Spacer()
                Capsule()
                    .fill(configuration.isOn ? Color.accentColor : Color.secondary.opacity(0.35))
                    .frame(width: 50, height: 30)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle()
                            .fill(.white)
                            .shadow(color: .black.opacity(0.2), radius: 1, y: 1)
                            .frame(width: 26, height: 26)
                            .keyframeAnimator(initialValue: CGSize(width: 1, height: 1), trigger: configuration.isOn) { knob, scale in
                                knob.scaleEffect(x: scale.width, y: scale.height)
                            } keyframes: { _ in
                                KeyframeTrack(\.width) {
                                    SpringKeyframe(1.4, duration: 0.12)
                                    SpringKeyframe(0.85, duration: 0.12)
                                    SpringKeyframe(1, duration: 0.25)
                                }
                                KeyframeTrack(\.height) {
                                    SpringKeyframe(0.8, duration: 0.12)
                                    SpringKeyframe(1.12, duration: 0.12)
                                    SpringKeyframe(1, duration: 0.25)
                                }
                            }
                            .padding(2)
                    }
                    .animation(.spring(response: 0.3, dampingFraction: 0.7), value: configuration.isOn)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(configuration.isOn ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
    }
}

// MARK: - Tap pill glide

/// Segmented control whose selection pill glides between options.
struct PillPicker<Value: Hashable, Label: View>: View {
    @Binding var selection: Value
    let options: [Value]
    @ViewBuilder let label: (Value) -> Label
    @Namespace private var pill

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options, id: \.self) { option in
                let selected = option == selection
                Button {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) { selection = option }
                } label: {
                    label(option)
                        .padding(.vertical, 8)
                        .padding(.horizontal, 12)
                        .frame(maxWidth: .infinity)
                        .contentShape(Capsule())
                        .background {
                            if selected {
                                Capsule()
                                    .fill(.background)
                                    .shadow(color: .black.opacity(0.15), radius: 3, y: 1)
                                    .matchedGeometryEffect(id: "pill", in: pill)
                            }
                        }
                }
                .buttonStyle(.plain)
                .foregroundStyle(selected ? .primary : .secondary)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(.quaternary, in: Capsule())
    }
}
