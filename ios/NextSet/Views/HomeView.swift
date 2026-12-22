import StoreKit
import SwiftUI

/// The main screen: dial, controls, quick timers and further presets.
/// Adapts into a 2-column layout in landscape and on iPad so dial + controls
/// stay visible together without scrolling.
struct HomeView: View {
    @Environment(TimerStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.requestReview) private var requestReview
    @State private var showsSettings = false
    @State private var editor: TimerEditorTarget?
    @State private var reviewTask: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                let isWideLandscape = proxy.size.width >= 600 && proxy.size.width > proxy.size.height
                Group {
                    if isWideLandscape {
                        landscapeLayout(in: proxy.size)
                    } else {
                        portraitLayout(in: proxy.size)
                    }
                }
            }
            .overlay(alignment: .bottom) {
                if let action = store.undoAction {
                    UndoBanner(action: action, onUndo: {
                        withAnimation(.snappy) { store.undo() }
                    }, onDismiss: {
                        withAnimation(.snappy) { store.dismissUndo() }
                    })
                    .padding(.horizontal, 20)
                    .padding(.bottom, 12)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.snappy, value: store.undoAction)
            .background { Backdrop().ignoresSafeArea() }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    SoundToggle()
                }
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 8) {
                        KettlebellMark()
                            .frame(width: 18, height: 22)
                        Text(verbatim: "NextSet")
                            .font(.headline.weight(.heavy))
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Settings", systemImage: "gearshape") {
                        showsSettings = true
                    }
                }
            }
            .sheet(isPresented: $showsSettings) {
                SettingsView()
            }
            .sheet(item: $editor) { target in
                TimerEditorSheet(target: target)
            }
        }
        // Announce major timer transitions for VoiceOver users (e.g. when muted).
        .onChange(of: store.timer.phase) { oldPhase, newPhase in
            guard oldPhase != newPhase else { return }
            switch newPhase {
            case .paused:
                AccessibilityNotification.Announcement(String(localized: "Paused")).post()
            case .finished:
                AccessibilityNotification.Announcement(String(localized: "Rest is over. Time for your next set.")).post()
            case .running where oldPhase == .paused:
                AccessibilityNotification.Announcement(String(localized: "Resumed")).post()
            default:
                break
            }
        }
        // A moment after opening the app, not while a rest or an editor is open.
        // Not `.task(id:)`: with the iOS 27.2 SDK it needs a SwiftUI symbol
        // that iOS 27.2 betas lack.
        .onChange(of: scenePhase, initial: true) { _, phase in
            reviewTask?.cancel()
            guard phase == .active else { return }
            reviewTask = Task {
                try? await Task.sleep(for: .seconds(2))
                #if DEBUG
                if DemoMode.value != nil { return }
                #endif
                guard !Task.isCancelled, !showsSettings, editor == nil,
                      ReviewPrompt.isDue(timer: store.timer) else { return }
                ReviewPrompt.didAsk()
                requestReview()
            }
        }
        .onDisappear {
            reviewTask?.cancel()
            reviewTask = nil
        }
        #if DEBUG
        .onAppear {
            if DemoMode.opensSettings { showsSettings = true }
        }
        #endif
    }

    private func portraitLayout(in size: CGSize) -> some View {
        ScrollView {
            VStack(spacing: 26) {
                TimerDial(diameter: portraitDialSize(for: size))
                    .padding(.top, 4)
                ControlBar()
                QuickTimersSection(editor: $editor)
                PresetsSection(editor: $editor)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, store.undoAction != nil ? 76 : 32)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func landscapeLayout(in size: CGSize) -> some View {
        let columnWidth = max(240, (size.width - 64) * 0.46)
        let dialDiameter = max(168, min(columnWidth - 44, size.height - 120, 320))
        return HStack(alignment: .center, spacing: 24) {
            VStack(spacing: 18) {
                TimerDial(diameter: dialDiameter)
                ControlBar()
            }
            .frame(maxWidth: columnWidth)

            ScrollView {
                VStack(spacing: 22) {
                    QuickTimersSection(editor: $editor)
                    PresetsSection(editor: $editor)
                }
                .padding(.vertical, 8)
                .padding(.bottom, store.undoAction != nil ? 64 : 12)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxWidth: 520)
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func portraitDialSize(for size: CGSize) -> CGFloat {
        let minDiameter: CGFloat = size.height < 420 ? 156 : 200
        return max(minDiameter, min(size.width - 80, size.height * 0.40, 340))
    }
}

/// Quick mute for the countdown sounds, right in the toolbar.
/// Highlights muted state with a clear coral pill so sounds are never left off by accident.
private struct SoundToggle: View {
    @Environment(TimerStore.self) private var store

    var body: some View {
        let isOn = store.settings.soundEnabled
        Button {
            store.updateSettings { $0.soundEnabled.toggle() }
            let message = store.settings.soundEnabled
                ? String(localized: "Sounds on")
                : String(localized: "Sounds off")
            AccessibilityNotification.Announcement(message).post()
        } label: {
            if isOn {
                Label("Sounds on", systemImage: "speaker.wave.2.fill")
                    .labelStyle(.iconOnly)
                    .contentTransition(.symbolEffect(.replace))
            } else {
                HStack(spacing: 4) {
                    Image(systemName: "speaker.slash.fill")
                    Text("Muted")
                        .font(.caption.weight(.bold))
                }
                .foregroundStyle(Theme.onCoral)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Theme.coralText, in: .capsule)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isOn ? Text("Sounds on") : Text("Sounds off"))
        .accessibilityHint("Turns the countdown sounds on or off.")
    }
}

/// Unobtrusive 4-second recovery banner after switching timers mid-rest or deleting a preset.
private struct UndoBanner: View {
    let action: UndoAction
    let onUndo: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text(message)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Theme.onAccentStrong)
                .lineLimit(2)
            Spacer(minLength: 8)
            Button("Undo", action: onUndo)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Theme.coral)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Theme.accentStrong, in: .rect(cornerRadius: 16))
        .shadow(color: .black.opacity(0.2), radius: 12, y: 4)
        .frame(maxWidth: 460)
        .onTapGesture(perform: onDismiss)
        .accessibilityElement(children: .contain)
    }

    private var message: LocalizedStringKey {
        switch action {
        case .timerSwitch(_, _, let label):
            "Switched to \(label)"
        case .deletedPreset(let preset, _):
            if preset.trimmedName.isEmpty {
                "Deleted \(DurationFormat.clock(preset.seconds))"
            } else {
                "Deleted \(preset.trimmedName)"
            }
        }
    }
}

/// Soft mesh gradient behind the Liquid Glass surfaces: warm greys that the
/// glass can pick up and refract, in light and dark mode. Falls back to a
/// calm solid surface when Reduce Transparency or Increase Contrast is active.
struct Backdrop: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        if reduceTransparency || contrast == .increased {
            Theme.opaqueSurface
        } else {
            MeshGradient(
                width: 3,
                height: 3,
                points: [
                    [0, 0], [0.5, 0], [1, 0],
                    [0, 0.45], [0.6, 0.4], [1, 0.5],
                    [0, 1], [0.5, 1], [1, 1],
                ],
                colors: (colorScheme == .dark ? Theme.backdropDark : Theme.backdropLight).map { Color(hex: $0) }
            )
        }
    }
}

#Preview {
    HomeView()
        .environment(TimerStore(storage: Storage(defaults: UserDefaults(suiteName: "preview")!)))
}
