import SwiftUI

/// Full-screen ring while resting.
///
/// Deliberately free of a `TimelineView`: the digits are system-rendered timer
/// text and the ring runs one linear animation per rest. That keeps the view
/// idle between state changes, which is good for the battery and Always On.
struct WatchTimerView: View {
    @Environment(TimerStore.self) private var store
    @Environment(WorkoutController.self) private var workout
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    @State private var crownValue: Double = 0
    @State private var lastCrownStep: Int = 0

    var body: some View {
        let timer = store.timer
        WatchDial(
            timer: timer,
            countdownSecondsLeft: store.countdownSecondsLeft,
            isDimmed: isLuminanceReduced,
            isTraining: workout.isActive
        )
        // "GO!" itself repeats the rest, like the button below it.
        .contentShape(.rect)
        .onTapGesture {
            if store.timer.phase == .finished {
                store.primaryAction()
            }
        }
        .accessibilityAddTraits(timer.phase == .finished ? .isButton : [])
        .accessibilityAction(named: Text("Repeat rest")) {
            if store.timer.phase == .finished {
                store.primaryAction()
            }
        }
        .focusable(timer.isActive)
        .digitalCrownRotation(
            $crownValue,
            from: -240,
            through: 240,
            by: 1,
            sensitivity: .low,
            isContinuous: false,
            isHapticFeedbackEnabled: true
        )
        .onChange(of: Int(crownValue.rounded())) { _, step in
            guard timer.isActive, step != lastCrownStep else { return }
            let delta = (step - lastCrownStep) * TimerStore.adjustStep
            lastCrownStep = step
            store.adjust(by: delta)
        }
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button {
                    store.stop()
                } label: {
                    Image(systemName: "xmark")
                        .foregroundStyle(.white)
                }
                .tint(Theme.watchNeutral)
                .accessibilityLabel(Text("End rest"))
            }
            ToolbarItemGroup(placement: .bottomBar) {
                if timer.phase == .finished {
                    Spacer()
                    Button {
                        store.primaryAction()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .foregroundStyle(Theme.onAccentStrong)
                    }
                    .tint(Theme.accentStrong)
                    .accessibilityLabel(Text("Repeat rest"))
                    Spacer()
                } else {
                    Button {
                        store.adjust(by: -TimerStore.adjustStep)
                    } label: {
                        Text(verbatim: "−15")
                            .font(.system(.body, design: .rounded).weight(.semibold))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .foregroundStyle(.white)
                    }
                    .tint(Theme.watchNeutral)
                    .accessibilityLabel(Text("Remove 15 seconds"))

                    Button {
                        store.primaryAction()
                    } label: {
                        Image(systemName: timer.phase == .running ? "pause.fill" : "play.fill")
                            .foregroundStyle(Theme.onAccentStrong)
                    }
                    .tint(Theme.accentStrong)
                    .accessibilityLabel(timer.phase == .running ? Text("Pause") : Text("Resume"))

                    let canAdd = timer.remaining(at: .now) < TimeInterval(RestPreset.allowedRange.upperBound)
                    Button {
                        store.adjust(by: TimerStore.adjustStep)
                    } label: {
                        Text(verbatim: "+15")
                            .font(.system(.body, design: .rounded).weight(.semibold))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .foregroundStyle(.white)
                    }
                    .tint(Theme.watchNeutral)
                    .disabled(!canAdd)
                    .opacity(canAdd ? 1 : 0.38)
                    .accessibilityLabel(Text("Add 15 seconds"))
                }
            }
        }
    }
}

private struct WatchDial: View {
    let timer: RestTimerState
    let countdownSecondsLeft: Int?
    let isDimmed: Bool
    let isTraining: Bool

    /// Ring position; animated linearly to zero while a rest runs.
    @State private var progress: Double = 1

    /// How far the ring sits above the middle of the screen.
    private static let lift: CGFloat = 12

    var body: some View {
        let inCountdown = timer.phase == .running && countdownSecondsLeft != nil
        let tint = inCountdown ? Theme.countdown : Theme.accent
        // Keep AOD coral ring opacity >= 0.6 so contrast stays above 3:1 against black.
        let ringOpacity: Double = {
            if isDimmed { return inCountdown ? 0.6 : 0.5 }
            return timer.phase == .paused ? 0.5 : 1
        }()

        GeometryReader { proxy in
            let diameter = min(proxy.size.width, proxy.size.height)
            ZStack {
                TimerRing(
                    progress: timer.phase == .finished ? 1 : progress,
                    tint: tint,
                    lineWidth: max(8, diameter * (inCountdown ? 0.09 : 0.08)),
                    glow: !isDimmed
                )
                .opacity(ringOpacity)

                VStack(spacing: 1) {
                    HStack(spacing: 3) {
                        if inCountdown || isTraining {
                            Circle()
                                .fill(inCountdown ? Theme.coral : Theme.accent.opacity(0.7))
                                .frame(width: 5, height: 5)
                                .accessibilityHidden(true)
                        }
                        Text(caption(inCountdown: inCountdown))
                    }
                    .font(.system(size: max(10, diameter * 0.072), weight: .bold))
                    .textCase(.uppercase)
                    .foregroundStyle(inCountdown ? Theme.coral : (timer.phase == .finished ? Theme.accent : .secondary))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                    time(inCountdown: inCountdown)
                        .font(.system(size: diameter * 0.27, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)

                    // Reserve consistent slot height so "GO!" never jumps vertically.
                    Group {
                        if timer.phase == .finished, let finishedAt = timer.finishedAt {
                            HStack(spacing: 0) {
                                Text(verbatim: "+")
                                Text(timerInterval: finishedAt...Date.distantFuture, countsDown: false)
                            }
                            .font(.system(size: max(11, diameter * 0.088), weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .foregroundStyle(Theme.countdown)
                        } else {
                            Color.clear
                        }
                    }
                    .frame(height: max(13, diameter * 0.10))
                }
                .padding(.horizontal, diameter * 0.14)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            // Clear of the bottom bar; the middle of the top bar between the
            // close button and the clock has room for the top of the ring.
            .offset(y: -Self.lift)
        }
        .onAppear(perform: syncRing)
        .onChange(of: timer) { syncRing() }
        .onChange(of: isDimmed) { syncRing() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(caption(inCountdown: inCountdown))
        .accessibilityValue(spokenValue)
    }

    @ViewBuilder
    private func time(inCountdown: Bool) -> some View {
        switch timer.phase {
        case .finished:
            Text("GO!")
                .foregroundStyle(Theme.accent)
        case .running:
            if let end = timer.endDate {
                // Rendered and updated by the system, also in Always On.
                Text(timerInterval: min(Date.now, end)...end, countsDown: true)
                    .foregroundStyle(inCountdown ? Theme.countdown : .primary)
            }
        case .paused, .idle:
            Text(verbatim: DurationFormat.clock(timer.displayedSeconds(at: .now)))
                .foregroundStyle(.primary)
        }
    }

    private func caption(inCountdown: Bool) -> LocalizedStringKey {
        if inCountdown { return "Get ready" }
        switch timer.phase {
        case .idle: return "Ready"
        case .running: return "Rest"
        case .paused: return "Paused"
        case .finished: return "Next set"
        }
    }

    private var spokenValue: String {
        switch timer.phase {
        case .idle:
            DurationFormat.spoken(timer.requestedSeconds)
        case .running, .paused:
            DurationFormat.spoken(timer.displayedSeconds(at: .now))
        case .finished:
            String(localized: "Rest is over")
        }
    }

    /// Jumps the ring to the current value, then lets it run down to zero in
    /// a single linear animation that ends exactly when the rest ends.
    private func syncRing() {
        let now = Date.now
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            progress = timer.fractionRemaining(at: now)
        }
        guard timer.phase == .running, !isDimmed else { return }
        let remaining = timer.remaining(at: now)
        Task { @MainActor in
            withAnimation(.linear(duration: remaining)) {
                progress = 0
            }
        }
    }
}
