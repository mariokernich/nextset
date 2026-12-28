import SwiftUI

/// Big quick timers first, further presets below.
struct WatchHomeView: View {
    @Environment(TimerStore.self) private var store
    @Environment(WorkoutController.self) private var workout

    private static let spacing: CGFloat = 6
    /// Space below the third row, where the corners round off.
    private static let bottomMargin: CGFloat = 14
    /// Height below the title, measured: it differs with every watch size.
    @State private var visibleHeight: CGFloat = 0
    /// What two quick timers and one row of presets share.
    private var rowsHeight: CGFloat { visibleHeight - 2 * Self.spacing - Self.bottomMargin }
    private var quickHeight: CGFloat { max(44, min(rowsHeight * 0.355, 64)) }
    private var presetHeight: CGFloat { max(44, min(rowsHeight * 0.29, 54)) }
    private let columns = [GridItem(.flexible(), spacing: spacing), GridItem(.flexible(), spacing: spacing)]

    var body: some View {
        ScrollView {
            VStack(spacing: Self.spacing) {
                if workout.isActive {
                    TrainingStatusPill()
                } else if let problem = workout.problem {
                    Text(problem)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 4)
                }

                ForEach(store.library.visibleQuickTimers) { preset in
                    QuickTimerButton(preset: preset, height: quickHeight)
                }

                if !store.library.presets.isEmpty {
                    LazyVGrid(columns: columns, spacing: Self.spacing) {
                        ForEach(store.library.presets) { preset in
                            PresetButton(preset: preset, height: presetHeight)
                        }
                    }
                }

                if workout.isAvailable && !workout.isActive {
                    Button("Start training", systemImage: "figure.strengthtraining.traditional") {
                        Task { await workout.start(manual: true) }
                    }
                    .disabled(workout.isStarting)
                    .padding(.top, 6)
                }
            }
            // Clear of the round corners of the display.
            .padding(.horizontal, 8)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height + $0.safeAreaInsets.bottom } action: { visibleHeight = $0 }
        .navigationTitle(Text(verbatim: "NextSet"))
        .toolbar {
            // Leading, like the close button of the timer: the clock stays put.
            ToolbarItem(placement: .topBarLeading) {
                NavigationLink {
                    WatchSettingsView()
                } label: {
                    Image(systemName: "gearshape.fill")
                        .foregroundStyle(.white)
                        .accessibilityLabel(Text("Settings"))
                }
                .tint(Theme.watchNeutral)
            }
        }
    }
}

/// Starts a rest with one tap: the time on the left, what the tap does on the right.
private struct QuickTimerButton: View {
    @Environment(TimerStore.self) private var store
    let preset: RestPreset
    let height: CGFloat

    var body: some View {
        Button {
            store.start(preset)
        } label: {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: -2) {
                    Text(verbatim: DurationFormat.clock(preset.seconds))
                        .font(.system(size: min(height * 0.64, 38), weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                    if !preset.trimmedName.isEmpty {
                        Text(verbatim: preset.trimmedName)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "play.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.brand)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 2)
            .frame(maxWidth: .infinity, minHeight: height)
            .contentShape(.rect(cornerRadius: 24))
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.tint(Theme.accent.opacity(0.2)).interactive(), in: .rect(cornerRadius: 24))
        .fadesAtScreenEdge()
        .accessibilityLabel(Text(verbatim: preset.startLabel))
    }
}

private struct PresetButton: View {
    @Environment(TimerStore.self) private var store
    let preset: RestPreset
    let height: CGFloat

    var body: some View {
        Button {
            store.start(preset)
        } label: {
            VStack(spacing: -1) {
                Text(verbatim: DurationFormat.clock(preset.seconds))
                    .font(.system(.title3, design: .rounded).weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                if !preset.trimmedName.isEmpty {
                    Text(verbatim: preset.trimmedName)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .frame(maxWidth: .infinity, minHeight: height)
            .contentShape(.rect(cornerRadius: 22))
        }
        // Neutral glass: the glass button style would take on the coral tint.
        .buttonStyle(.plain)
        .glassEffect(.regular.tint(Theme.accent.opacity(0.1)).interactive(), in: .rect(cornerRadius: 22))
        .fadesAtScreenEdge()
        .accessibilityLabel(Text(verbatim: preset.startLabel))
    }
}

private extension View {
    /// A row that is only partly on the screen shrinks and fades like in the
    /// system's own lists, instead of being cut by the round corners.
    func fadesAtScreenEdge() -> some View {
        // The bottom inset counts as outside, so a row resting there is only
        // about three quarters "visible" and must not look disabled.
        scrollTransition(.interactive.threshold(.visible(0.6))) { content, phase in
            content
                .scaleEffect(1 - 0.12 * abs(phase.value))
                .opacity(1 - 0.5 * abs(phase.value))
        }
    }
}

/// Compact status pill shown at the top of WatchHomeView while training mode is active.
private struct TrainingStatusPill: View {
    @Environment(WorkoutController.self) private var workout

    var body: some View {
        Button {
            workout.end(manual: true)
        } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(Theme.brand)
                    .frame(width: 7, height: 7)
                    .accessibilityHidden(true)
                Text("Training active")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.brand)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 4)
                Text("End")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.white.opacity(0.16), in: .capsule)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Theme.brand.opacity(0.16), in: .capsule)
            .overlay(Capsule().strokeBorder(Theme.brand.opacity(0.4), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("End training"))
    }
}
