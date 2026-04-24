//
//  ContentView.swift
//  ParakeetEOU
//

import SwiftUI

struct ContentView: View {
    @State private var viewModel = TranscriptionViewModel()
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            ZStack {
                backgroundGradient.ignoresSafeArea()

                if viewModel.isLoading {
                    LoadingView(
                        message: viewModel.loadingMessage,
                        progress: viewModel.loadProgress
                    )
                } else {
                    transcriptionBody
                }
            }
            .animation(.easeInOut(duration: 0.3), value: viewModel.isLoading)
            .navigationTitle("Parakeet EOU")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .sheet(isPresented: $showSettings) {
                SettingsView(viewModel: viewModel)
            }
            .alert("Error", isPresented: errorBinding) {
                Button("OK") { viewModel.errorMessage = nil }
            } message: {
                Text(viewModel.errorMessage ?? "")
            }
        }
        .task { await viewModel.loadModels() }
        .onDisappear {
            Task { await viewModel.unloadModels() }
        }
    }

    // MARK: - Sub-views

    private var transcriptionBody: some View {
        VStack(spacing: 0) {
            LiveCard(
                transcript: viewModel.micCapture.liveTranscript,
                audioLevel: viewModel.micCapture.audioLevel,
                isRecording: viewModel.isRecording
            )
            .padding(.horizontal)
            .padding(.top, 8)

            TranscriptList(utterances: viewModel.micCapture.completedUtterances)

            MicButton(
                isRecording: viewModel.isRecording,
                isEnabled: viewModel.isModelLoaded
            ) {
                Task { await viewModel.toggleRecording() }
            }
            .sensoryFeedback(.impact, trigger: viewModel.isRecording)
            .padding(.bottom, 32)
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            if !viewModel.micCapture.completedUtterances.isEmpty {
                Button("Clear", role: .destructive) {
                    viewModel.clearTranscripts()
                }
                .disabled(viewModel.isRecording)
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                showSettings = true
            } label: {
                Image(systemName: "gearshape")
            }
            .disabled(viewModel.isRecording)
        }
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { viewModel.errorMessage != nil },
            set: { if !$0 { viewModel.errorMessage = nil } }
        )
    }

    private var backgroundGradient: LinearGradient {
        LinearGradient(
            colors: [Color(.systemBackground), .accentColor.opacity(0.06)],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

// MARK: - Live Transcript Card

private struct LiveCard: View {
    let transcript: String
    let audioLevel: Float
    let isRecording: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Circle()
                    .fill(isRecording ? Color.red : .secondary.opacity(0.4))
                    .frame(width: 8, height: 8)
                    .animation(
                        isRecording
                            ? .easeInOut(duration: 0.7).repeatForever(autoreverses: true)
                            : .default,
                        value: isRecording
                    )

                Text(isRecording ? "Listening…" : "Idle")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)

                Spacer()
            }

            Waveform(level: audioLevel, isActive: isRecording)
                .frame(height: 36)

            Text(placeholderText)
                .font(.body)
                .foregroundStyle(transcript.isEmpty ? .secondary : .primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .lineLimit(4)
                .contentTransition(.opacity)
                .animation(.easeOut(duration: 0.1), value: transcript)
        }
        .padding()
        .background {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(.thinMaterial)
                .shadow(color: .black.opacity(0.08), radius: 10, y: 4)
        }
    }

    private var placeholderText: String {
        if !transcript.isEmpty { return transcript }
        return isRecording ? "Speak now…" : "Tap the microphone to start"
    }
}

// MARK: - Waveform

private struct Waveform: View {
    let level: Float
    let isActive: Bool

    private let barCount = 42
    private let maxHeight: CGFloat = 36

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<barCount, id: \.self) { index in
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(fill)
                    .frame(height: maxHeight * barHeight(for: index))
                    .animation(.easeOut(duration: 0.12), value: level)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var fill: LinearGradient {
        let colors: [Color] = isActive
            ? [.accentColor.opacity(0.65), .accentColor]
            : [.secondary.opacity(0.2), .secondary.opacity(0.2)]
        return LinearGradient(colors: colors, startPoint: .bottom, endPoint: .top)
    }

    private func barHeight(for index: Int) -> CGFloat {
        guard isActive else { return 0.12 }
        let position = Double(index) / Double(barCount)
        let wave = sin(position * .pi * 2 + Double(level) * 10)
        let normalized = CGFloat(level) * 0.8 + 0.2
        return max(0.1, min(1, (wave * 0.3 + 0.5) * normalized))
    }
}

// MARK: - Transcript List

private struct TranscriptList: View {
    let utterances: [MicrophoneCaptureManager.Utterance]

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 12) {
                    if utterances.isEmpty {
                        ContentUnavailableView(
                            "No transcriptions yet",
                            systemImage: "waveform",
                            description: Text(
                                "Tap the microphone to capture your first utterance.")
                        )
                        .padding(.top, 40)
                    } else {
                        ForEach(Array(utterances.enumerated()), id: \.element.id) { index, utterance in
                            UtteranceCard(index: index + 1, utterance: utterance)
                                .id(utterance.id)
                        }
                    }
                }
                .padding()
            }
            .onChange(of: utterances.last?.id) { _, newID in
                guard let newID else { return }
                withAnimation(.easeOut(duration: 0.3)) {
                    proxy.scrollTo(newID, anchor: .bottom)
                }
            }
        }
    }
}

private struct UtteranceCard: View {
    let index: Int
    let utterance: MicrophoneCaptureManager.Utterance

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(index)")
                .font(.caption2.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(Circle().fill(Color.accentColor))

            VStack(alignment: .leading, spacing: 4) {
                Text(utterance.text)
                    .font(.body)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Text(utterance.date, format: .dateTime.hour().minute())
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .background {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(.secondarySystemBackground))
        }
        .transition(.asymmetric(
            insertion: .opacity.combined(with: .move(edge: .bottom)),
            removal: .opacity))
    }
}

// MARK: - Mic Button

private struct MicButton: View {
    let isRecording: Bool
    let isEnabled: Bool
    let action: () -> Void

    @State private var isPressing = false

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .stroke(ringColor.opacity(0.35), lineWidth: 4)
                    .frame(width: 92, height: 92)
                    .scaleEffect(isRecording ? 1.1 : 1.0)
                    .animation(
                        isRecording
                            ? .easeInOut(duration: 0.9).repeatForever(autoreverses: true)
                            : .default,
                        value: isRecording)

                Circle()
                    .fill(buttonColor)
                    .frame(width: 74, height: 74)
                    .shadow(color: buttonColor.opacity(0.35), radius: 10, y: 4)
                    .scaleEffect(isPressing ? 0.92 : 1.0)
                    .animation(.spring(response: 0.3), value: isPressing)

                Image(systemName: iconName)
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(.white)
                    .contentTransition(.symbolEffect(.replace))
            }
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.45)
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in isPressing = true }
                .onEnded { _ in isPressing = false }
        )
        .accessibilityLabel(isRecording ? "Stop recording" : "Start recording")
    }

    private var buttonColor: Color {
        guard isEnabled else { return .gray }
        return isRecording ? .red : .accentColor
    }

    private var ringColor: Color {
        isRecording ? .red : .accentColor
    }

    private var iconName: String {
        if !isEnabled { return "mic.slash.fill" }
        return isRecording ? "stop.fill" : "mic.fill"
    }
}

#Preview {
    ContentView()
}
