import SwiftUI

/// The big countdown ring.
///
/// The `End rest` (`×`) button sits cleanly outside the ring perimeter so the
/// 360° progress arc is never obscured. Ring motion updates at 30 Hz while text
/// and VoiceOver labels update only once per second.
struct TimerDial: View {
    @Environment(TimerStore.self) private var store
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    let diameter: CGFloat
    /// Off where another view offers the `×`.
    var showsEndButton = true

    var body: some View {
        let timer = store.timer
        ZStack(alignment: .topTrailing) {
            ZStack {
                DialRingLayer(
                    timer: timer,
                    countdownSeconds: store.settings.countdownSeconds,
                    diameter: diameter
                )
                DialTextLayer(
                    timer: timer,
                    idleSeconds: store.idleSeconds,
                    countdownSeconds: store.settings.countdownSeconds,
                    diameter: diameter
                )
            }
            .frame(width: diameter, height: diameter)
            .background {
                if reduceTransparency || contrast == .increased {
                    Circle()
                        .fill(Theme.opaqueCard)
                        .overlay(Circle().strokeBorder(Theme.activeBorder, lineWidth: 1))
                } else {
                    Circle()
                        .fill(.clear)
                        .glassEffect(.regular, in: .circle)
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)

            if showsEndButton, timer.phase != .idle {
                EndRestButton()
                    .offset(x: 6, y: -6)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        // Slightly wider wrapper lets `×` sit outside the ring without clipping.
        .frame(width: diameter + 28, height: diameter)
        .animation(.snappy, value: timer.phase)
    }
}

/// The `×` that ends the rest.
struct EndRestButton: View {
    @Environment(TimerStore.self) private var store

    var body: some View {
        Button {
            withAnimation(.snappy) { store.stop() }
        } label: {
            // Sized in the label: a frame around the button adds no touch area.
            Image(systemName: "xmark")
                .font(.system(size: 17, weight: .semibold))
                .frame(width: 44, height: 44)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel("End rest")
    }
}

/// High-frequency (30 Hz) ring sweep + subtle countdown beat — isolated from text/VoiceOver.
private struct DialRingLayer: View {
    let timer: RestTimerState
    let countdownSeconds: Int
    let diameter: CGFloat

    var body: some View {
        let paused = timer.phase == .idle || timer.phase == .paused || timer.phase == .finished
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: paused)) { context in
            let now = context.date
            let seconds = timer.displayedSeconds(at: now)
            let inCountdown = timer.phase == .running && seconds > 0 && seconds <= countdownSeconds
            let tint = inCountdown ? Theme.countdown : Theme.accent
            let baseLine = max(10, diameter * 0.05)
            // Slightly thicker ring in the final countdown gives a non-color cue as well.
            let lineWidth = inCountdown ? baseLine * 1.15 : baseLine

            TimerRing(
                progress: timer.phase == .finished ? 1 : timer.fractionRemaining(at: now),
                tint: tint,
                lineWidth: lineWidth
            )
            .padding(baseLine * 0.6)
            .opacity(ringOpacity)
        }
    }

    private var ringOpacity: Double {
        switch timer.phase {
        case .idle: 0.6
        case .paused: 0.45
        case .running, .finished: 1
        }
    }
}

/// Low-frequency (1 Hz) labels, digits and VoiceOver semantics.
private struct DialTextLayer: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let timer: RestTimerState
    let idleSeconds: Int
    let countdownSeconds: Int
    let diameter: CGFloat

    var body: some View {
        let paused = timer.phase == .idle || timer.phase == .paused
        // When Reduce Motion is off and in final countdown, tick faster only for the beat pulse.
        let interval: TimeInterval = (timer.phase == .running && !reduceMotion) ? 1.0 / 15.0 : 1.0
        TimelineView(.animation(minimumInterval: interval, paused: paused)) { context in
            let now = context.date
            let remaining = timer.remaining(at: now)
            let seconds = timer.displayedSeconds(at: now)
            let inCountdown = timer.phase == .running && seconds > 0 && seconds <= countdownSeconds
            let beat: Double = (inCountdown && !reduceMotion)
                ? 1 + 0.07 * pow(remaining - remaining.rounded(.down), 4)
                : 1

            DialFaceContent(
                timer: timer,
                idleSeconds: idleSeconds,
                seconds: seconds,
                overtimeSeconds: Int(timer.overtime(at: now)),
                inCountdown: inCountdown,
                beat: beat,
                diameter: diameter
            )
        }
    }
}

private struct DialFaceContent: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let timer: RestTimerState
    let idleSeconds: Int
    let seconds: Int
    let overtimeSeconds: Int
    let inCountdown: Bool
    let beat: Double
    let diameter: CGFloat

    var body: some View {
        VStack(spacing: diameter * 0.015) {
            HStack(spacing: 4) {
                if inCountdown {
                    Circle()
                        .fill(Theme.brandText)
                        .frame(width: 6, height: 6)
                        .accessibilityHidden(true)
                }
                Text(caption)
            }
            .font(.system(size: max(11, diameter * 0.045), weight: .bold))
            .tracking(1.6)
            .textCase(.uppercase)
            .foregroundStyle(inCountdown ? Theme.brandText : (timer.phase == .finished ? Theme.accentText : Theme.secondaryText))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            // The circle is narrower up here than at the digits.
            .padding(.horizontal, diameter * 0.06)

            mainText
                .foregroundStyle(timer.phase == .finished ? Theme.accent : (inCountdown ? Theme.countdown : .primary))
                .scaleEffect(beat)

            detail
                .font(.system(size: max(11, diameter * 0.05), weight: .medium, design: .rounded))
                .foregroundStyle(Theme.secondaryText)
                .monospacedDigit()
                .multilineTextAlignment(.center)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, diameter * 0.07)
                .frame(minHeight: max(18, diameter * 0.08))
        }
        .padding(.horizontal, diameter * 0.12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(caption)
        .accessibilityValue(spokenValue)
    }

    @ViewBuilder
    private var mainText: some View {
        let font = Font.system(size: diameter * 0.24, weight: .semibold, design: .rounded)
        switch timer.phase {
        case .finished:
            Text("GO!")
                .font(font)
                .minimumScaleFactor(0.5)
                .lineLimit(1)
        case .idle:
            Text(verbatim: DurationFormat.clock(idleSeconds))
                .font(font)
                .monospacedDigit()
                .minimumScaleFactor(0.6)
                .lineLimit(1)
                .contentTransition(reduceMotion ? .identity : .numericText())
                .animation(reduceMotion ? nil : .snappy, value: idleSeconds)
        case .running, .paused:
            Text(verbatim: DurationFormat.clock(seconds))
                .font(font)
                .monospacedDigit()
                .minimumScaleFactor(0.6)
                .lineLimit(1)
                .contentTransition(reduceMotion ? .identity : .numericText(countsDown: true))
                .animation(reduceMotion ? nil : .snappy, value: seconds)
        }
    }

    private var caption: LocalizedStringKey {
        if inCountdown { return "Get ready" }
        switch timer.phase {
        case .idle: return "Ready"
        case .running: return "Rest"
        case .paused: return "Paused"
        case .finished: return "Next set"
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch timer.phase {
        case .idle:
            Text("Tap a timer to start")
        case .running:
            if let end = timer.endDate {
                Text("Next set at \(end, style: .time)")
            }
        case .paused:
            Text("of \(DurationFormat.clock(Int(timer.duration)))")
        case .finished:
            Text(verbatim: "+" + DurationFormat.clock(overtimeSeconds))
                .foregroundStyle(Theme.brandText)
                .fontWeight(.semibold)
        }
    }

    private var spokenValue: String {
        switch timer.phase {
        case .idle:
            return DurationFormat.spoken(idleSeconds)
        case .running:
            let base = DurationFormat.spoken(seconds)
            if let end = timer.endDate {
                let endText = end.formatted(date: .omitted, time: .shortened)
                return "\(base), \(String(localized: "Next set at \(endText)"))"
            }
            return base
        case .paused:
            return DurationFormat.spoken(seconds)
        case .finished:
            let over = DurationFormat.spoken(overtimeSeconds)
            return "\(String(localized: "Rest is over")), +\(over)"
        }
    }
}
