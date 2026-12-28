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
    /// Half open with an upright fold.
    @State private var isBook = false

    private static let topPadding: CGFloat = 12
    /// Short screens such as the outer display of the iPhone Duo: everything
    /// moves closer together, so the usual timers fit without scrolling.
    private static func isShort(_ size: CGSize) -> Bool {
        size.height < 640
    }
    private static func sectionSpacing(for size: CGSize) -> CGFloat {
        isShort(size) ? 12 : 26
    }
    private static func bottomPadding(for size: CGSize) -> CGFloat {
        isShort(size) ? 10 : 32
    }

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                let layout = HomeLayout(size: proxy.size, fold: proxy.activeFold)
                Group {
                    switch layout {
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
                .onChange(of: layout, initial: true) { isBook = layout.isBook }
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
                    // The system centres it, which is on the fold of an open book.
                    if !isBook {
                        HStack(spacing: 8) {
                            KettlebellMark()
                                .frame(width: 18, height: 22)
                            Text(verbatim: "NextSet")
                                .font(.headline.weight(.heavy))
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(.isHeader)
                    }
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
            // The other good moment: "GO!" was dismissed, no next rest started.
            if oldPhase == .finished, newPhase == .idle, scenePhase == .active {
                askForReview(after: .seconds(1))
            } else {
                reviewTask?.cancel()
            }
        }
        // A moment after opening the app, not while a rest or an editor is open.
        // Not `.task(id:)`: with the iOS 27.2 SDK it needs a SwiftUI symbol
        // that iOS 27.2 betas lack.
        .onChange(of: scenePhase, initial: true) { _, phase in
            reviewTask?.cancel()
            guard phase == .active else { return }
            askForReview(after: .seconds(2))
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
                Spacer(minLength: Self.topPadding)
                TimerDial(diameter: portraitDialSize(for: size))
                Spacer(minLength: Self.sectionSpacing(for: size))
                VStack(spacing: Self.sectionSpacing(for: size)) {
                    ControlBar()
                    QuickTimersSection(editor: $editor)
                    PresetsSection(editor: $editor)
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { timersHeight = $0 }
                Spacer(minLength: Self.bottomPadding(for: size))
            }
            .padding(.horizontal, 20)
            .padding(.bottom, store.undoAction != nil ? 44 : 0)
            .frame(maxWidth: size.width < 600 ? 520 : 640, minHeight: size.height)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .environment(\.isCompactTimerList, Self.isShort(size))
    }

    private func landscapeLayout(in size: CGSize) -> some View {
        let columnWidth = max(240, (size.width - 64) * 0.48)
        let dialDiameter = max(168, min(columnWidth - 44, size.height - 120, 400))
        return HStack(alignment: .center, spacing: 24) {
            VStack(spacing: 18) {
                TimerDial(diameter: dialDiameter)
                // Keeps +15 clear of the timers in a narrow window.
                ControlBar(isCompact: size.width < 640)
            }
            .frame(maxWidth: columnWidth)

            timerList(centered: true)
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

            timerList(centered: true)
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
            TimerDial(diameter: dialDiameter, showsEndButton: false)
                .frame(maxWidth: .infinity)
                .frame(height: fold.minY)

            VStack(spacing: 14) {
                ControlBar()
                    .frame(maxWidth: .infinity)
                    .overlay(alignment: .trailing) {
                        // Next to the dial it would sit above the fold, where
                        // a tap makes the standing phone wobble.
                        if store.timer.phase != .idle {
                            EndRestButton()
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                    .animation(.snappy, value: store.timer.phase)
                timerList(centered: false)
            }
            .padding(.horizontal, 20)
            .padding(.top, fold.height + 18)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    /// The timers in a column of their own. Centred, they stand level with the
    /// dial beside them; with more than fit, they scroll from the top.
    private func timerList(centered: Bool) -> some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 22) {
                    QuickTimersSection(editor: $editor)
                    PresetsSection(editor: $editor)
                }
                .padding(.vertical, 12)
                .padding(.bottom, store.undoAction != nil ? 52 : 0)
                .frame(minHeight: proxy.size.height, alignment: centered ? .center : .top)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    /// Asks for a rating if one is due and nothing else is on the screen by then.
    private func askForReview(after delay: Duration) {
        reviewTask?.cancel()
        reviewTask = Task {
            try? await Task.sleep(for: delay)
            #if DEBUG
            if DemoMode.value != nil { return }
            #endif
            guard !Task.isCancelled, !showsSettings, editor == nil,
                  ReviewPrompt.isDue(timer: store.timer) else { return }
            ReviewPrompt.didAsk()
            requestReview()
        }
    }

    private func portraitDialSize(for size: CGSize) -> CGFloat {
        let minDiameter: CGFloat = size.height < 420 ? 156 : (Self.isShort(size) ? 184 : 200)
        let base = max(minDiameter, min(size.width - 80, size.height * 0.40, 340))
        guard timersHeight > 0 else { return base }
        let room = size.height - timersHeight - Self.topPadding - Self.sectionSpacing(for: size) - Self.bottomPadding(for: size)
        // Too many timers for one screen: it scrolls anyway, so keep the dial large.
        guard room >= minDiameter else { return base }
        // The iPad has room for a dial that reads across the gym.
        return min(room, size.width - 72, size.width < 600 ? 440 : 580)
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
                .foregroundStyle(Theme.onBrand)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Theme.brandText, in: .capsule)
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
                .foregroundStyle(Theme.brandOnAccentStrong)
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
