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
    /// Height of everything below the dial in the single column.
    @State private var timersHeight: CGFloat = 0

    private static let topPadding: CGFloat = 4
    private static let sectionSpacing: CGFloat = 26
    private static let bottomPadding: CGFloat = 32

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                Group {
                    switch HomeLayout(size: proxy.size, fold: proxy.activeFold) {
                    case .stacked:
                        portraitLayout(in: proxy.size)
                    case .columns:
                        landscapeLayout(in: proxy.size)
                    case .leadingTrailing(let fold):
                        bookLayout(in: proxy.size, fold: fold)
                    case .topBottom(let fold):
                        tabletopLayout(in: proxy.size, fold: fold)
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

    /// One column that fills the height: the dial takes the room the timers
    /// leave, and what remains goes evenly between the parts. With more timers
    /// than fit, the dial falls back to its base size and the screen scrolls.
    private func portraitLayout(in size: CGSize) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                TimerDial(diameter: portraitDialSize(for: size))
                    .padding(.top, Self.topPadding)
                Spacer(minLength: Self.sectionSpacing)
                VStack(spacing: Self.sectionSpacing) {
                    ControlBar()
                    QuickTimersSection(editor: $editor)
                    PresetsSection(editor: $editor)
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { timersHeight = $0 }
                Spacer(minLength: Self.bottomPadding)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, store.undoAction != nil ? 44 : 0)
            .frame(maxWidth: 520, minHeight: size.height)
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

            timerList
            .frame(maxWidth: 520)
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// iPhone Duo half open like a book: one column on each side of the fold,
    /// so no button lies across it.
    private func bookLayout(in size: CGSize, fold: CGRect) -> some View {
        let leadingWidth = fold.minX
        let dialDiameter = max(168, min(leadingWidth - 84, size.height - 120, 340))
        return HStack(spacing: 0) {
            VStack(spacing: 18) {
                TimerDial(diameter: dialDiameter)
                ControlBar()
            }
            .frame(width: leadingWidth)
            .frame(maxHeight: .infinity)

            timerList
                .padding(.horizontal, 20)
                .padding(.leading, fold.width)
                .frame(maxWidth: .infinity)
        }
    }

    /// iPhone Duo half open on a table or bench: the dial stands upright above
    /// the fold, everything to tap lies flat below it.
    private func tabletopLayout(in size: CGSize, fold: CGRect) -> some View {
        let dialDiameter = max(156, min(size.width - 80, fold.minY - 28))
        return VStack(spacing: 0) {
            TimerDial(diameter: dialDiameter)
                .frame(maxWidth: .infinity)
                .frame(height: fold.minY)

            VStack(spacing: 14) {
                ControlBar()
                timerList
            }
            .padding(.horizontal, 20)
            .padding(.top, fold.height + 18)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    private var timerList: some View {
        ScrollView {
            VStack(spacing: 22) {
                QuickTimersSection(editor: $editor)
                PresetsSection(editor: $editor)
            }
            .padding(.vertical, 8)
            .padding(.bottom, store.undoAction != nil ? 64 : 12)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func portraitDialSize(for size: CGSize) -> CGFloat {
        let minDiameter: CGFloat = size.height < 420 ? 156 : 200
        let base = max(minDiameter, min(size.width - 80, size.height * 0.40, 340))
        guard timersHeight > 0 else { return base }
        let room = size.height - timersHeight - Self.topPadding - Self.sectionSpacing - Self.bottomPadding
        return max(base, min(room, size.width - 72, 440))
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
