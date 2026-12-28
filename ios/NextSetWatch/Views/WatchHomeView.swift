import SwiftUI

/// Big quick timers first, further presets below.
struct WatchHomeView: View {
    @Environment(TimerStore.self) private var store
    @Environment(WorkoutController.self) private var workout

    private let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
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
                    Button {
                        store.start(preset)
                    } label: {
                        VStack(spacing: 0) {
                            Text(verbatim: DurationFormat.clock(preset.seconds))
                                .font(.system(size: 36, weight: .semibold, design: .rounded))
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
                        .padding(.horizontal, 10)
                        .frame(maxWidth: .infinity, minHeight: 58)
                        .contentShape(.rect(cornerRadius: 22))
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.tint(Theme.accent.opacity(0.24)).interactive(), in: .rect(cornerRadius: 22))
                    .accessibilityLabel(Text(verbatim: preset.startLabel))
                }

                if !store.library.presets.isEmpty {
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(store.library.presets) { preset in
                            Button {
                                store.start(preset)
                            } label: {
                                VStack(spacing: 0) {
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
                                .padding(.horizontal, 6)
                                .padding(.vertical, 4)
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .contentShape(.capsule)
                            }
                            // Neutral glass: the glass button style would take on the coral tint.
                            .buttonStyle(.plain)
                            .glassEffect(.regular.tint(Theme.accent.opacity(0.12)).interactive(), in: .capsule)
                            .accessibilityLabel(Text(verbatim: preset.startLabel))
                        }
                    }
                    .padding(.top, 4)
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
            .padding(.horizontal, 4)
        }
        .navigationTitle(Text(verbatim: "NextSet"))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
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

/// Compact status pill shown at the top of WatchHomeView while training mode is active.
private struct TrainingStatusPill: View {
    @Environment(WorkoutController.self) private var workout

    var body: some View {
        Button {
            workout.end(manual: true)
        } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(Theme.coral)
                    .frame(width: 7, height: 7)
                    .accessibilityHidden(true)
                Text("Training active")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.coral)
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
            .background(Theme.coral.opacity(0.16), in: .capsule)
            .overlay(Capsule().strokeBorder(Theme.coral.opacity(0.4), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("End training"))
    }
}
