import SwiftUI

extension EnvironmentValues {
    /// Lower cards and chips for a short screen.
    @Entry var isCompactTimerList = false
}

/// The one or two big buttons that start a rest with a single tap.
struct QuickTimersSection: View {
    @Environment(TimerStore.self) private var store
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Binding var editor: TimerEditorTarget?

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 12))
            : AnyLayout(HStackLayout(spacing: 14))

        GlassEffectContainer(spacing: 14) {
            layout {
                ForEach(Array(store.library.visibleQuickTimers.enumerated()), id: \.element.id) { index, preset in
                    let isCurrent = store.timer.isActive && store.timer.presetID == preset.id
                    quickTimerButton(preset: preset, index: index, isCurrent: isCurrent)
                }
            }
        }
    }

    @ViewBuilder
    private func quickTimerButton(preset: RestPreset, index: Int, isCurrent: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 28)
        Button {
            store.start(preset)
        } label: {
            QuickTimerLabel(preset: preset, index: index, isCurrent: isCurrent)
        }
        .buttonStyle(.plain)
        .background {
            if reduceTransparency {
                shape.fill(Theme.opaqueCard)
            }
        }
        .glassEffect(
            .regular.tint(Theme.accent.opacity(isCurrent ? 0.22 : 0.1)).interactive(),
            in: shape
        )
        .overlay {
            if isCurrent {
                shape.strokeBorder(Theme.activeBorder, lineWidth: 1.5)
            }
        }
        .contextMenu {
            Button("Edit", systemImage: "pencil") {
                editor = .quick(index)
            }
        }
        .accessibilityLabel(Text(verbatim: preset.startLabel))
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}

private struct QuickTimerLabel: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isCompactTimerList) private var isCompact
    @ScaledMetric(relativeTo: .largeTitle) private var digitsSize: CGFloat = 42

    let preset: RestPreset
    let index: Int
    let isCurrent: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                Image(systemName: isCurrent ? "timer" : "bolt.fill")
                    .foregroundStyle(Theme.accent)
                    .symbolEffect(.pulse, isActive: isCurrent && !reduceMotion)
                Group {
                    if preset.trimmedName.isEmpty {
                        Text("Quick timer \(index + 1)")
                    } else {
                        Text(verbatim: preset.trimmedName)
                    }
                }
                .foregroundStyle(isCurrent ? Color.primary : Theme.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            }
            .font(.footnote.weight(.semibold))

            Text(verbatim: DurationFormat.clock(preset.seconds))
                .font(.system(size: min(digitsSize, 56), weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.primary)
                .minimumScaleFactor(0.55)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, isCompact ? 10 : 16)
        .padding(.horizontal, 14)
        .contentShape(.rect(cornerRadius: 28))
    }
}

/// Further presets, one tap away.
struct PresetsSection: View {
    @Environment(TimerStore.self) private var store
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.isCompactTimerList) private var isCompact
    @ScaledMetric(relativeTo: .body) private var minCellWidth: CGFloat = 76
    @ScaledMetric(relativeTo: .body) private var chipFontSize: CGFloat = 19
    @Binding var editor: TimerEditorTarget?

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: min(minCellWidth, 132)), spacing: 10)]
    }

    var body: some View {
        let isAtLimit = store.library.presets.count >= TimerLibrary.maxPresets
        VStack(alignment: .leading, spacing: isCompact ? 8 : 12) {
            HStack {
                Text("More timers")
                    .font(.title3.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button {
                    editor = .newPreset
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 34, height: 34)
                        // 44 points to touch without a taller header.
                        .contentShape(Circle().inset(by: -5))
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel("Add timer")
                .disabled(isAtLimit)
                .opacity(isAtLimit ? 0.38 : 1)
            }

            if store.library.presets.isEmpty {
                Text("Add your usual rest times with +.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                GlassEffectContainer(spacing: 10) {
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(store.library.presets) { preset in
                            presetButton(preset)
                        }
                    }
                }
                if isAtLimit {
                    Text("Maximum of 12 timers reached.")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                }
            }
        }
    }

    private func presetButton(_ preset: RestPreset) -> some View {
        let isCurrent = store.timer.isActive && store.timer.presetID == preset.id
        let shape = RoundedRectangle(cornerRadius: 18)
        return Button {
            store.start(preset)
        } label: {
            VStack(spacing: 1) {
                Text(verbatim: DurationFormat.clock(preset.seconds))
                    .font(.system(size: min(chipFontSize, 26), weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .foregroundStyle(isCurrent ? Theme.accentText : .primary)
                if !preset.trimmedName.isEmpty {
                    Text(verbatim: preset.trimmedName)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(isCurrent ? Color.primary : Theme.secondaryText)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: isCompact ? 44 : 48)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .background {
            if reduceTransparency {
                shape.fill(Theme.opaqueCard)
            }
        }
        .glassEffect(
            isCurrent ? .regular.tint(Theme.accent.opacity(0.2)).interactive() : .regular.interactive(),
            in: shape
        )
        .overlay {
            if isCurrent {
                shape.strokeBorder(Theme.activeBorder, lineWidth: 1.5)
            }
        }
        .contextMenu {
            Button("Edit", systemImage: "pencil") {
                editor = .preset(preset.id)
            }
            Button("Delete", systemImage: "trash", role: .destructive) {
                store.deletePreset(id: preset.id)
            }
        }
        .accessibilityLabel(Text(verbatim: preset.startLabel))
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}
