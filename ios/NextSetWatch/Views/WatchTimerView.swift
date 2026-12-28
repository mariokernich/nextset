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
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.clockwise")
                            Text(verbatim: DurationFormat.clock(store.idleSeconds))
                                .monospacedDigit()
                        }
                        .font(.system(.title3, design: .rounded).weight(.semibold))
                        .foregroundStyle(Theme.onBrand)
                        .padding(.horizontal, 14)
                    }
                    .tint(Theme.brand)
                    .controlSize(.large)
                    // Double Tap: the next rest without the other hand.
                    .handGestureShortcut(.primaryAction)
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
                    .controlSize(.large)
                    .accessibilityLabel(Text("Remove 15 seconds"))

                    Button {
                        store.primaryAction()
                    } label: {
                        Image(systemName: timer.phase == .running ? "pause.fill" : "play.fill")
                            .foregroundStyle(timer.phase == .running ? Theme.onAccentStrong : Theme.onBrand)
                    }
                    // "Play" has the brand colour everywhere: paused is
                    // told from running at arm's length.
                    .tint(timer.phase == .running ? Theme.accentStrong : Theme.brand)
                    .controlSize(.large)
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
                    .controlSize(.large)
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

    /// The ring is larger than the area between the bars: its top fits between
    /// the close button and the clock.
    private static let scale: CGFloat = 1.13
    /// How far the ring sits above the middle of the screen.
    private static let lift: CGFloat = 14

    var body: some View {
        let inCountdown = timer.phase == .running && countdownSecondsLeft != nil
        let isFinished = timer.phase == .finished
        // Coral all around says "go" from the corner of the eye.
        let tint = inCountdown || isFinished ? Theme.countdown : Theme.accent
        // Keep AOD coral ring opacity >= 0.6 so contrast stays above 3:1 against black.
        let ringOpacity: Double = {
            if isDimmed { return inCountdown || isFinished ? 0.6 : 0.5 }
            return timer.phase == .paused ? 0.5 : 1
        }()

        GeometryReader { proxy in
            let base = min(proxy.size.width, proxy.size.height)
            // On the small watches the close button is closer to the ring.
            let diameter = min(proxy.size.width, base * (base < 120 ? 1.09 : Self.scale))
            let slotHeight = max(15, diameter * 0.12)
            ZStack {
                TimerRing(
                    progress: timer.phase == .finished ? 1 : progress,
                    tint: tint,
                    lineWidth: max(8, diameter * (inCountdown ? 0.09 : 0.08)),
                    glow: !isDimmed
                )
                .opacity(ringOpacity)
                .frame(width: diameter, height: diameter)

                // Both slots have the same height, so the digits stay in the
                // middle of the ring whatever stands above and below.
                VStack(spacing: -diameter * 0.025) {
                    HStack(spacing: 3) {
                        // Not in the countdown: "Get ready" needs the width.
                        if isTraining && !inCountdown {
                            Circle()
                                .fill(Theme.accent.opacity(0.7))
                                .frame(width: 5, height: 5)
                                .accessibilityHidden(true)
                        }
                        Text(caption(inCountdown: inCountdown))
                    }
                    // Not in capitals: they are wider and would have to shrink,
                    // "Bereit machen" even more than "Get ready".
                    .font(.system(size: max(10.5, diameter * 0.085), weight: .semibold))
                    .foregroundStyle(inCountdown || isFinished ? Theme.brand : (timer.phase == .paused ? Theme.accent : .secondary))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    // The ring is narrower up here than at the digits.
                    .padding(.horizontal, diameter * 0.065)
                    // A running rest needs no label; VoiceOver still says it.
                    .opacity(timer.phase == .running && !inCountdown && !isTraining ? 0 : 1)
                    .frame(height: slotHeight)

                    time(inCountdown: inCountdown)
                        .font(.system(size: diameter * 0.3, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)

                    Group {
                        if timer.phase == .finished, let finishedAt = timer.finishedAt {
                            HStack(spacing: 0) {
                                Text(verbatim: "+")
                                Text(timerInterval: finishedAt...Date.distantFuture, countsDown: false)
                            }
                            .font(.system(size: max(11, diameter * 0.105), weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .foregroundStyle(Theme.countdown)
                        } else {
                            Color.clear
                        }
                    }
                    .frame(height: slotHeight)
                }
                .padding(.horizontal, diameter * 0.13)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            // Clear of the bottom bar; the middle of the top bar between the
            // close button and the clock has room for the top of the ring.
            .offset(y: -Self.lift - (diameter - base) / 2)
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
        // Shorter in German than on the iPhone: the ring leaves no room.
        if inCountdown { return "watch.getReady" }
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
