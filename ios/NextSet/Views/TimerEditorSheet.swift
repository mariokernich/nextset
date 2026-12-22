import SwiftUI

/// Sets the duration and an optional name of a timer.
struct TimerEditorSheet: View {
    @Environment(TimerStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let target: TimerEditorTarget

    @State private var seconds = 60
    @State private var name = ""
    @State private var initialSeconds = 60
    @State private var initialName = ""
    @State private var loaded = false
    @State private var showsDiscardConfirm = false
    @State private var showsDeleteConfirm = false

    private var isDirty: Bool {
        seconds != initialSeconds || RestPreset.sanitizeName(name) != RestPreset.sanitizeName(initialName)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DurationPicker(seconds: $seconds)
                        .frame(minHeight: 160, idealHeight: 180)
                } header: {
                    Text(verbatim: DurationFormat.clock(seconds))
                        .font(.system(size: 40, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Theme.accentText)
                        .frame(maxWidth: .infinity)
                        .textCase(nil)
                        .contentTransition(reduceMotion ? .identity : .numericText())
                        .animation(reduceMotion ? nil : .snappy, value: seconds)
                }

                Section {
                    TextField("Name (optional)", text: $name)
                        .textInputAutocapitalization(.words)
                        .onChange(of: name) { _, value in
                            if value.count > RestPreset.maxNameLength {
                                name = String(value.prefix(RestPreset.maxNameLength))
                            }
                        }
                } footer: {
                    Text("For example the exercise, like “Squats”.")
                }

                if case .preset = target {
                    Section {
                        Button("Delete timer", role: .destructive) {
                            showsDeleteConfirm = true
                        }
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark", role: .cancel) {
                        if isDirty {
                            showsDiscardConfirm = true
                        } else {
                            dismiss()
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", systemImage: "checkmark", role: .confirm) {
                        save()
                        dismiss()
                    }
                    .tint(Theme.controlTint)
                }
            }
            .confirmationDialog("Discard changes?", isPresented: $showsDiscardConfirm, titleVisibility: .visible) {
                Button("Discard changes", role: .destructive) {
                    dismiss()
                }
                Button("Keep editing", role: .cancel) {}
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
            .onAppear(perform: load)
        }
        .interactiveDismissDisabled(isDirty)
        .presentationDetents([.large])
    }

    private var title: LocalizedStringKey {
        switch target {
        case .quick(let index): "Quick timer \(index + 1)"
        case .preset: "Edit timer"
        case .newPreset: "New timer"
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let timer = store.library.timer(for: target) {
            seconds = timer.seconds
            name = timer.name
            initialSeconds = timer.seconds
            initialName = timer.name
        } else {
            initialSeconds = seconds
            initialName = name
        }
    }

    private func save() {
        store.updateLibrary { $0.save(seconds: seconds, name: name, for: target) }
    }
}
