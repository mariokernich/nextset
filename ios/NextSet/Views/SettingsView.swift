import ActivityKit
import SwiftUI

struct SettingsView: View {
    @Environment(TimerStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    /// Notifications are turned off for NextSet in the iOS settings.
    @State private var notificationsDenied = false
    /// Live Activities are turned off for NextSet in the iOS settings.
    @State private var liveActivitiesDisabled = false
    @State private var statusTask: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            Form {
                timersOverviewSection
                countdownSection
                duringRestSection
                AccentSection()
                aboutSection
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark", role: .confirm) {
                        dismiss()
                    }
                    .tint(Theme.controlTint)
                }
            }
            // Again after a visit to the iOS settings. Not `.task(id:)`: with
            // the iOS 27.2 SDK it needs a SwiftUI symbol iOS 27.2 betas lack.
            .onChange(of: scenePhase, initial: true) { _, phase in
                statusTask?.cancel()
                guard phase == .active else { return }
                liveActivitiesDisabled = !ActivityAuthorizationInfo().areActivitiesEnabled
                statusTask = Task {
                    notificationsDenied = await RestNotifications.isDenied()
                }
            }
            .onDisappear {
                statusTask?.cancel()
                statusTask = nil
            }
        }
    }

    // MARK: Sections

    /// Progressive Disclosure: keeps Countdown & During a rest immediately above the fold.
    private var timersOverviewSection: some View {
        Section {
            NavigationLink {
                ManageTimersView()
            } label: {
                LabeledContent {
                    Text(verbatim: "\(store.library.visibleQuickTimers.count) + \(store.library.presets.count)")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                } label: {
                    Label("Manage timers", systemImage: "bolt.fill")
                }
            }
        } header: {
            Text("Timers")
        } footer: {
            Text("Edit quick timers, reorder presets, or add new rest times. Changes sync with your Apple Watch.")
        }
    }

    private var countdownSection: some View {
        Section {
            Picker("Signal during the last", systemImage: "timer", selection: setting(\.countdownSeconds)) {
                Text("Off").tag(0)
                ForEach(FeedbackSettings.countdownOptions.filter { $0 > 0 }, id: \.self) { value in
                    Text("\(value) seconds").monospacedDigit().tag(value)
                }
            }
            Group {
                Toggle("Haptics", systemImage: "iphone.radiowaves.left.and.right", isOn: setting(\.hapticsEnabled))
                    .onChange(of: store.settings.hapticsEnabled) { _, isOn in
                        if isOn { store.feedback.previewHaptics() }
                    }
                Toggle("Sounds", systemImage: "speaker.wave.2", isOn: setting(\.soundEnabled))
            }
            .tint(Theme.controlTint)
            if store.settings.soundEnabled {
                HStack(spacing: 10) {
                    Picker("Sound", systemImage: "music.note", selection: setting(\.soundStyle)) {
                        ForEach(SoundStyle.allCases) { style in
                            Text(style.title).tag(style)
                        }
                    }
                    .onChange(of: store.settings.soundStyle) { _, style in
                        store.feedback.preview(style)
                    }
                    Button {
                        store.feedback.preview(store.settings.soundStyle)
                    } label: {
                        Image(systemName: "play.circle.fill")
                            .font(.title)
                            .foregroundStyle(Theme.accent)
                            .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Play sound")
                }
            }
        } header: {
            Text("Countdown")
        } footer: {
            Text(countdownFooter)
        }
    }

    private var countdownFooter: LocalizedStringKey {
        if store.settings.countdownSeconds == 0 {
            return "Countdown signals are off. You will still be alerted when your rest ends."
        }
        if store.settings.soundEnabled {
            return "The last seconds of every rest are marked with a tap and a beep. Sounds play over your music and even in silent mode."
        }
        return "The last seconds of every rest are marked with haptics. Sounds are currently off."
    }

    private var duringRestSection: some View {
        Section {
            Group {
                Toggle("Keep display on", systemImage: "sun.max", isOn: setting(\.keepScreenOn))
                Toggle("Notify when rest is over", systemImage: "bell.badge", isOn: setting(\.notificationsEnabled))
                    .onChange(of: store.settings.notificationsEnabled) { _, isOn in
                        guard isOn else { return }
                        Task {
                            await RestNotifications.requestPermission()
                            notificationsDenied = await RestNotifications.isDenied()
                        }
                    }
                if store.settings.notificationsEnabled && notificationsDenied {
                    Button("Allow notifications in Settings", systemImage: "exclamationmark.triangle") {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                            openURL(url)
                        }
                    }
                    .foregroundStyle(Theme.brandText)
                }
                Toggle("Live Activity", systemImage: "lock.iphone", isOn: setting(\.liveActivityEnabled))
                if store.settings.liveActivityEnabled && liveActivitiesDisabled {
                    Button("Allow Live Activities in Settings", systemImage: "exclamationmark.triangle") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            openURL(url)
                        }
                    }
                    .foregroundStyle(Theme.brandText)
                }
            }
            .tint(Theme.controlTint)
        } header: {
            Text("During a rest")
        } footer: {
            Text("With the phone locked, the Lock Screen and the Dynamic Island show the countdown and a notification signals the end of the rest.")
        }
    }

    private var aboutSection: some View {
        Section {
            HStack(spacing: 14) {
                KettlebellMark()
                    .frame(width: 34, height: 42)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "NextSet \(Bundle.main.shortVersion)")
                        .font(.headline)
                    Text(verbatim: "Rest. Set. Go.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.accentText)
                }
            }
            .padding(.vertical, 4)

            Button {
                // Whoever goes there by themselves is not asked again for this version.
                ReviewPrompt.didAsk()
                openURL(ReviewPrompt.writeReviewURL)
            } label: {
                Label {
                    Text("Rate NextSet")
                        .foregroundStyle(Color.primary)
                } icon: {
                    Image(systemName: "star")
                }
            }
            .accessibilityHint("Opens the App Store")
        } footer: {
            Text("A rating helps others find NextSet.")
        }
    }

    // MARK: Bindings

    private func setting<Value>(_ keyPath: WritableKeyPath<FeedbackSettings, Value>) -> Binding<Value> {
        Binding(
            get: { store.settings[keyPath: keyPath] },
            set: { value in store.updateSettings { $0[keyPath: keyPath] = value } }
        )
    }
}

/// The highlight colour, shown as the app icon it brings along.
private struct AccentSection: View {
    @Environment(TimerStore.self) private var store
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: 3)

    var body: some View {
        Section {
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(AccentStyle.allCases) { style in
                    button(for: style)
                }
            }
            .padding(.vertical, 6)
        } header: {
            Text("Color")
        } footer: {
            Text("Also changes the app icon and the color on your Apple Watch. The icon on the watch stays the same.")
        }
    }

    private func button(for style: AccentStyle) -> some View {
        let isSelected = store.accent == style
        let shape = RoundedRectangle(cornerRadius: 14)
        return Button {
            guard !isSelected else { return }
            store.updateLibrary { $0.accent = style }
            AppIcon.apply(style)
        } label: {
            VStack(spacing: 6) {
                // The icon itself, so the same in light and dark mode.
                KettlebellMark(bell: Color(hex: 0x1E1D1B), ring: Color(hex: style.base.light))
                    .padding(9)
                    .frame(width: 58, height: 58)
                    .background(Color(hex: 0xEDECE9), in: shape)
                    .overlay(shape.strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
                    .padding(4)
                    .overlay {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 18)
                                .strokeBorder(style.base.color, lineWidth: 2.5)
                        }
                    }
                HStack(spacing: 3) {
                    if isSelected {
                        Image(systemName: "checkmark")
                            .imageScale(.small)
                    }
                    Text(style.title)
                }
                .font(.footnote.weight(isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? Color.primary : Theme.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(style.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Dedicated sub-screen for managing quick timers and presets.
struct ManageTimersView: View {
    @Environment(TimerStore.self) private var store
    @ScaledMetric(relativeTo: .body) private var pickerWidth: CGFloat = 110
    @State private var editor: TimerEditorTarget?

    var body: some View {
        let isAtLimit = store.library.presets.count >= TimerLibrary.maxPresets
        Form {
            Section {
                LabeledContent("Number of quick timers") {
                    Picker("Number of quick timers", selection: librarySetting(\.quickTimerCount)) {
                        Text(verbatim: "1").monospacedDigit().tag(1)
                        Text(verbatim: "2").monospacedDigit().tag(2)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: min(pickerWidth, 160))
                }

                ForEach(Array(store.library.visibleQuickTimers.enumerated()), id: \.element.id) { index, preset in
                    Button {
                        editor = .quick(index)
                    } label: {
                        TimerRow(preset: preset, quickIndex: index)
                    }
                }
            } header: {
                Text("Quick timers")
            } footer: {
                Text("Quick timers are the big buttons on the start screen.")
            }

            Section {
                if store.library.presets.isEmpty {
                    Text("Add your usual rest times with +.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(store.library.presets) { preset in
                        Button {
                            editor = .preset(preset.id)
                        } label: {
                            TimerRow(preset: preset, quickIndex: nil)
                        }
                    }
                    .onDelete { offsets in
                        store.deletePresets(at: offsets)
                    }
                    .onMove { source, destination in
                        store.updateLibrary { $0.presets.move(fromOffsets: source, toOffset: destination) }
                    }
                }

                Button("Add timer", systemImage: "plus.circle.fill") {
                    editor = .newPreset
                }
                .disabled(isAtLimit)
            } header: {
                HStack {
                    Text("More timers")
                    Spacer()
                    if !store.library.presets.isEmpty {
                        EditButton()
                            .font(.subheadline.weight(.semibold))
                            .textCase(nil)
                            .frame(minHeight: 44)
                    }
                }
            } footer: {
                if isAtLimit {
                    Text("Maximum of 12 timers reached.")
                } else {
                    Text("Timers you edit here also appear on your Apple Watch.")
                }
            }
        }
        .navigationTitle("Manage timers")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editor) { target in
            TimerEditorSheet(target: target)
        }
    }

    private func librarySetting<Value>(_ keyPath: WritableKeyPath<TimerLibrary, Value>) -> Binding<Value> {
        Binding(
            get: { store.library[keyPath: keyPath] },
            set: { value in store.updateLibrary { $0[keyPath: keyPath] = value } }
        )
    }
}

private struct TimerRow: View {
    let preset: RestPreset
    /// Set for quick timers, which are labelled "Quick timer 1/2".
    let quickIndex: Int?

    var body: some View {
        HStack(spacing: 12) {
            if let quickIndex {
                Image(systemName: "bolt.fill")
                    .font(.footnote)
                    .foregroundStyle(Theme.accent)
                    .accessibilityHidden(true)
                Group {
                    if preset.trimmedName.isEmpty {
                        Text("Quick timer \(quickIndex + 1)")
                    } else {
                        Text(verbatim: preset.trimmedName)
                    }
                }
                .foregroundStyle(Color.primary)
                .lineLimit(1)
                Spacer()
                Text(verbatim: DurationFormat.clock(preset.seconds))
                    .font(.body.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Theme.accentText)
            } else {
                Text(verbatim: DurationFormat.clock(preset.seconds))
                    .font(.body.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Theme.accentText)
                Spacer()
            }
            if !preset.trimmedName.isEmpty && quickIndex == nil {
                Text(verbatim: preset.trimmedName)
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
            }
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.secondary.opacity(0.6))
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenLabel)
    }

    private var spokenLabel: String {
        let time = DurationFormat.spoken(preset.seconds)
        if let quickIndex {
            let title = preset.trimmedName.isEmpty
                ? String(localized: "Quick timer \(quickIndex + 1)")
                : preset.trimmedName
            return "\(title), \(time)"
        }
        return preset.trimmedName.isEmpty ? time : "\(time), \(preset.trimmedName)"
    }
}
