import SwiftUI

struct WatchSettingsView: View {
    @Environment(TimerStore.self) private var store
    @Environment(WorkoutController.self) private var workout
    @Environment(\.scenePhase) private var scenePhase
    @State private var notificationsDenied = false
    @State private var statusTask: Task<Void, Never>?

    var body: some View {
        let isAtLimit = store.library.presets.count >= TimerLibrary.maxPresets
        List {
            Section("Countdown") {
                Picker("Signal during the last", selection: setting(\.countdownSeconds)) {
                    Text("Off").tag(0)
                    ForEach(FeedbackSettings.countdownOptions.filter { $0 > 0 }, id: \.self) { value in
                        Text("\(value) seconds").monospacedDigit().tag(value)
                    }
                }
                Toggle("Haptics", isOn: setting(\.hapticsEnabled))
                Toggle("Sounds", isOn: setting(\.soundEnabled))
                if store.settings.soundEnabled {
                    Picker("Sound", selection: setting(\.soundStyle)) {
                        ForEach(SoundStyle.allCases) { style in
                            Text(style.title).tag(style)
                        }
                    }
                    .onChange(of: store.settings.soundStyle) { _, style in
                        store.feedback.preview(style)
                    }
                }
            }

            if workout.isAvailable {
                Section {
                    Toggle("Auto-start training", isOn: setting(\.autoStartTraining))
                } header: {
                    Text("Training")
                } footer: {
                    Text("Starts with your first rest and keeps NextSet running between your sets, so every countdown tap reaches your wrist.")
                }
            }

            Section {
                Toggle("Notify when rest is over", isOn: setting(\.notificationsEnabled))
                    .onChange(of: store.settings.notificationsEnabled) { _, isOn in
                        guard isOn else { return }
                        Task {
                            await RestNotifications.requestPermission()
                            notificationsDenied = await RestNotifications.isDenied()
                        }
                    }
                if store.settings.notificationsEnabled && notificationsDenied {
                    Label("Allow notifications in Settings", systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(Theme.brand)
                }
            }

            Section {
                ForEach(Array(store.library.visibleQuickTimers.enumerated()), id: \.element.id) { index, preset in
                    NavigationLink {
                        WatchTimerEditor(target: .quick(index))
                    } label: {
                        WatchTimerRow(preset: preset, isQuick: true)
                    }
                }
                ForEach(store.library.presets) { preset in
                    NavigationLink {
                        WatchTimerEditor(target: .preset(preset.id))
                    } label: {
                        WatchTimerRow(preset: preset, isQuick: false)
                    }
                }
                .onDelete { offsets in
                    store.deletePresets(at: offsets)
                }
                if !isAtLimit {
                    NavigationLink {
                        WatchTimerEditor(target: .newPreset)
                    } label: {
                        Label("Add timer", systemImage: "plus")
                    }
                }
            } header: {
                Text("Timers")
            } footer: {
                if isAtLimit {
                    Text("Maximum of 12 timers reached.")
                } else {
                    Text("Timers sync with your iPhone.")
                }
            }

            Section {
                if DiagnosticsLog.shared.isEnabled {
                    NavigationLink {
                        DiagnosticsView()
                    } label: {
                        Label(String("Diagnostics (TestFlight)"), systemImage: "waveform.path.ecg")
                    }
                }
            } footer: {
                Text(verbatim: "NextSet \(Bundle.main.shortVersion) · Rest. Set. Go.")
            }
        }
        .navigationTitle("Settings")
        // One line: large, "Einstellungen" breaks on the small watches.
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: scenePhase, initial: true) { _, phase in
            statusTask?.cancel()
            guard phase == .active else { return }
            statusTask = Task {
                notificationsDenied = await RestNotifications.isDenied()
            }
        }
        .onDisappear {
            statusTask?.cancel()
            statusTask = nil
        }
    }

    private func setting<Value>(_ keyPath: WritableKeyPath<FeedbackSettings, Value>) -> Binding<Value> {
        Binding(
            get: { store.settings[keyPath: keyPath] },
            set: { value in store.updateSettings { $0[keyPath: keyPath] = value } }
        )
    }
}

private struct WatchTimerRow: View {
    let preset: RestPreset
    let isQuick: Bool

    var body: some View {
        HStack {
            if isQuick {
                Image(systemName: "bolt.fill")
                    .foregroundStyle(Theme.accent)
                    .accessibilityHidden(true)
            }
            Text(verbatim: DurationFormat.clock(preset.seconds))
                .font(.body.weight(.semibold).monospacedDigit())
                .layoutPriority(1)
            if !preset.trimmedName.isEmpty {
                Text(verbatim: preset.trimmedName)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenLabel)
    }

    private var spokenLabel: String {
        let time = DurationFormat.spoken(preset.seconds)
        return preset.trimmedName.isEmpty ? time : "\(time), \(preset.trimmedName)"
    }
}

/// Duration wheels for one timer.
struct WatchTimerEditor: View {
    @Environment(TimerStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let target: TimerEditorTarget

    @State private var seconds = 60
    @State private var loaded = false
    @State private var showsDeleteConfirm = false

    var body: some View {
        VStack(spacing: 4) {
            DurationPicker(seconds: $seconds)
            if case .preset = target {
                Button("Delete timer", role: .destructive) {
                    showsDeleteConfirm = true
                }
                .font(.footnote)
            }
        }
        .navigationTitle(Text(verbatim: DurationFormat.clock(seconds)))
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", systemImage: "checkmark") {
                    let name = store.library.timer(for: target)?.name ?? ""
                    store.updateLibrary { $0.save(seconds: seconds, name: name, for: target) }
                    dismiss()
                }
            }
        }
        .confirmationDialog("Delete timer?", isPresented: $showsDeleteConfirm, titleVisibility: .visible) {
            Button("Delete timer", role: .destructive) {
                if case .preset(let id) = target {
                    store.deletePreset(id: id)
                }
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            seconds = store.library.timer(for: target)?.seconds ?? 60
        }
    }
}

/// TestFlight only: the countdown events of the last rests, newest first.
private struct DiagnosticsView: View {
    private let log = DiagnosticsLog.shared

    var body: some View {
        List {
            ForEach(Array(log.entries.reversed().enumerated()), id: \.offset) { _, entry in
                Text(verbatim: entry)
                    .font(.system(size: 11).monospacedDigit())
            }
            Button(role: .destructive) {
                log.clear()
            } label: {
                Text(verbatim: "Clear")
            }
        }
        .navigationTitle(Text(verbatim: "Diagnostics"))
    }
}
