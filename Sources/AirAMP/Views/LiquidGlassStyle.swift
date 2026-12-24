import SwiftUI

extension Int {
    /// Always formats TCP port numbers without locale thousands separators (e.g. "8888", never "8,888").
    var portString: String {
        String(self)
    }
}

// MARK: - Aerial Apple Liquid Glass Design Tokens
// Follows macOS 26 HIG: calm, whisper-light frosted surfaces hold content;
// true Liquid Glass (.glassEffect / .buttonStyle(.glass)) floats cleanly on
// interactive controls, pills, and floating chrome — never glass-on-glass.

extension View {
    /// Calm, airy frosted content surface with a subtle top-lit specular hairline.
    /// Zero heavy drop shadows so Liquid Glass controls float effortlessly above it.
    func aerialSurface(cornerRadius: CGFloat = 20, tint: Color? = nil) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return self
            .background {
                ZStack {
                    shape.fill(.thinMaterial.opacity(0.65))
                    if let tint {
                        shape.fill(tint.opacity(0.08))
                    }
                }
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.42),
                            Color.primary.opacity(0.06),
                            Color.white.opacity(0.14)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.75
                )
            }
    }

    /// Subtle translucent recessed well for file paths & monospace fields.
    func aerialWell(cornerRadius: CGFloat = 10) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return self
            .background(Color.primary.opacity(0.045), in: shape)
            .overlay(
                shape.strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.6)
            )
    }

    /// True floating Liquid Glass container for overlays, banners, and elevated docks.
    @ViewBuilder
    func floatingGlass(cornerRadius: CGFloat = 18, tint: Color? = nil) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if let tint {
            self.glassEffect(.regular.tint(tint), in: shape)
        } else {
            self.glassEffect(.regular, in: shape)
        }
    }
}

/// Delicate aerial ambient wash that breathes softly behind the translucent canvas.
struct AerialAtmosphereBackdrop: View {
    let isRunning: Bool

    var body: some View {
        ZStack {
            RadialGradient(
                colors: [
                    (isRunning ? Color.mint : Color.blue).opacity(0.09),
                    Color.clear
                ],
                center: UnitPoint(x: 0.85, y: 0.05),
                startRadius: 20,
                endRadius: 520
            )
            RadialGradient(
                colors: [
                    (isRunning ? Color.cyan : Color.indigo).opacity(0.06),
                    Color.clear
                ],
                center: UnitPoint(x: 0.15, y: 0.92),
                startRadius: 10,
                endRadius: 420
            )
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .animation(.easeInOut(duration: 0.8), value: isRunning)
    }
}

/// Whisper-clean status indicator dot + label (no bulky box).
struct AerialStatusIndicator: View {
    let state: ServiceState

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(state.color)
                .frame(width: 7, height: 7)
                .shadow(color: state == .running ? state.color.opacity(0.7) : .clear, radius: 4)
            Text(state.label)
                .font(.caption.weight(.medium))
                .foregroundStyle(state == .stopped ? .secondary : state.color)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 3.5)
        .background(state.color.opacity(state == .stopped ? 0.09 : 0.13), in: Capsule())
    }
}

/// Delicate pastel metadata tag (not heavy glass).
struct AerialTag: View {
    let text: String
    var tint: Color = .secondary

    var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tint.opacity(0.11), in: Capsule())
    }
}

/// Custom aerial Liquid Glass PHP version selector pill — generous, smooth, native macOS 26 feel.
struct PHPSelectorPill: View {
    let selected: InstalledPHPVersion?
    let installed: [InstalledPHPVersion]
    var placeholder: String = "Select PHP"
    var allowGlobalDefault: Bool = false
    var globalDefaultLabel: String = "Global Default"
    var onSelect: (String?) -> Void
    var onManageTapped: (() -> Void)? = nil

    var body: some View {
        Menu {
            if allowGlobalDefault {
                Button {
                    onSelect(nil)
                } label: {
                    if selected == nil {
                        Label(globalDefaultLabel, systemImage: "checkmark")
                    } else {
                        Text(globalDefaultLabel)
                    }
                }
                if !installed.isEmpty { Divider() }
            }

            ForEach(installed) { php in
                Button {
                    onSelect(php.id)
                } label: {
                    let title = "PHP \(php.version)  ·  \(php.source.rawValue)\(php.hasFPM ? " (FPM)" : " (CLI)")"
                    if selected?.id == php.id {
                        Label(title, systemImage: "checkmark")
                    } else {
                        Text(title)
                    }
                }
            }

            if let onManageTapped {
                Divider()
                Button {
                    onManageTapped()
                } label: {
                    Label("Download & Manage PHP Versions…", systemImage: "arrow.down.circle")
                }
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "chevron.left.forwardslash.chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(selected != nil ? Color.indigo : .secondary)

                if let selected {
                    Text("PHP \(selected.version)")
                        .font(.system(size: 13.5, weight: .semibold))
                    Text("· \(selected.source.rawValue)")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                } else if allowGlobalDefault {
                    Text(globalDefaultLabel)
                        .font(.system(size: 13.5, weight: .medium))
                } else {
                    Text(placeholder)
                        .font(.system(size: 13.5))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
        }
        .menuStyle(.button)
        .buttonStyle(.glass)
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        .fixedSize(horizontal: true, vertical: false)
    }
}
