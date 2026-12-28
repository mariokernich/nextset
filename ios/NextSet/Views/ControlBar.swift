import SwiftUI

/// −15 s · start/pause · +15 s
struct ControlBar: View {
    @Environment(TimerStore.self) private var store
    @ScaledMetric(relativeTo: .body) private var adjustFontSize: CGFloat = 19
    var isCompact = false

    var body: some View {
        GlassEffectContainer(spacing: isCompact ? 14 : 24) {
            HStack(spacing: isCompact ? 14 : 24) {
                adjustButton(by: -TimerStore.adjustStep)

                Button {
                    store.primaryAction()
                } label: {
                    Image(systemName: primarySymbol)
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(Theme.onAccentStrong)
                        .frame(width: isCompact ? 64 : 76, height: isCompact ? 64 : 76)
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.circle)
                .tint(Theme.accentStrong)
                .accessibilityLabel(primaryLabel)

                adjustButton(by: TimerStore.adjustStep)
            }
        }
    }

    private func adjustButton(by delta: Int) -> some View {
        let disabled = isAdjustDisabled(delta: delta)
        return Button {
            store.adjust(by: delta)
        } label: {
            Text(verbatim: delta > 0 ? "+\(delta)" : "−\(-delta)")
                .font(.system(size: min(adjustFontSize, 24), weight: .medium, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(width: isCompact ? 48 : 58, height: isCompact ? 48 : 58)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .disabled(disabled)
        .opacity(disabled ? 0.38 : 1)
        .accessibilityLabel(delta > 0 ? Text("Add 15 seconds") : Text("Remove 15 seconds"))
    }

    private func isAdjustDisabled(delta: Int) -> Bool {
        switch store.timer.phase {
        case .idle:
            if delta < 0 { return store.idleSeconds <= RestPreset.allowedRange.lowerBound }
            return store.idleSeconds >= RestPreset.allowedRange.upperBound
        case .running, .paused:
            guard delta > 0 else { return false }
            return store.timer.remaining(at: .now) >= TimeInterval(RestPreset.allowedRange.upperBound)
        case .finished:
            if delta < 0 { return store.idleSeconds <= RestPreset.allowedRange.lowerBound }
            return store.idleSeconds >= RestPreset.allowedRange.upperBound
        }
    }

    private var primarySymbol: String {
        switch store.timer.phase {
        case .running: "pause.fill"
        case .paused: "play.fill"
        case .idle: "play.fill"
        case .finished: "arrow.clockwise"
        }
    }

    private var primaryLabel: LocalizedStringKey {
        switch store.timer.phase {
        case .running: "Pause"
        case .paused: "Resume"
        case .idle: "Start rest"
        case .finished: "Repeat rest"
        }
    }
}
