//
//  SettingsView.swift
//  ParakeetEOU
//

import SwiftUI

struct SettingsView: View {
    @Bindable var viewModel: TranscriptionViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var selectedVariant: ModelVariant
    @State private var selectedDebounceMs: Double

    init(viewModel: TranscriptionViewModel) {
        self.viewModel = viewModel
        _selectedVariant = State(initialValue: viewModel.variant)
        _selectedDebounceMs = State(initialValue: Double(viewModel.eouDebounceMs))
    }

    private var hasChanges: Bool {
        selectedVariant != viewModel.variant
            || Int(selectedDebounceMs) != viewModel.eouDebounceMs
    }

    var body: some View {
        NavigationStack {
            Form {
                variantSection
                debounceSection
                aboutSection
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .fontWeight(.semibold)
                        .disabled(!hasChanges)
                }
            }
        }
    }

    // MARK: - Sections

    private var variantSection: some View {
        Section {
            ForEach(ModelVariant.allCases) { variant in
                Button {
                    selectedVariant = variant
                } label: {
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(variant.title)
                                .font(.body.weight(.medium))
                                .foregroundStyle(.primary)
                            Text(variant.summary)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if variant == selectedVariant {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.tint)
                                .font(.title3)
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        } header: {
            Label("Model Variant", systemImage: "square.stack.3d.up")
        } footer: {
            Text(
                "Switching variants downloads a separate CoreML encoder. Smaller chunk sizes feel snappier, larger chunks generally transcribe more accurately."
            )
        }
    }

    private var debounceSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Silence before turn")
                        .font(.body.weight(.medium))
                    Spacer()
                    Text("\(Int(selectedDebounceMs)) ms")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                Slider(
                    value: $selectedDebounceMs,
                    in: Double(TranscriptionViewModel.debounceRange.lowerBound)
                        ... Double(TranscriptionViewModel.debounceRange.upperBound),
                    step: Double(TranscriptionViewModel.debounceStep)
                )

                HStack {
                    Text("Snappy")
                    Spacer()
                    Text("Patient")
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
        } header: {
            Label("End-of-Utterance", systemImage: "waveform.badge.mic")
        } footer: {
            Text(
                "How long the model must hear silence before finalizing the current utterance and disabling the mic."
            )
        }
    }

    private var aboutSection: some View {
        Section {
            LabeledContent("Model", value: "Parakeet EOU 120M")
            LabeledContent("Framework", value: "FluidAudio")
        } header: {
            Label("About", systemImage: "info.circle")
        }
    }

    // MARK: - Actions

    private func save() {
        viewModel.variant = selectedVariant
        viewModel.eouDebounceMs = Int(selectedDebounceMs)
        Task { await viewModel.reloadModelsIfNeeded() }
        dismiss()
    }
}

#Preview {
    SettingsView(viewModel: TranscriptionViewModel())
}
