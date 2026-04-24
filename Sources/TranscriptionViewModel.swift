//
//  TranscriptionViewModel.swift
//  ParakeetEOU
//

import CoreML
import FluidAudio
import Foundation
import Observation

@MainActor
@Observable
final class TranscriptionViewModel {
    // MARK: - Loading

    var isLoading = false
    var loadingMessage = "Preparing…"
    var loadProgress: Double = 0
    var errorMessage: String?

    // MARK: - Recording

    var isRecording = false

    // MARK: - User settings (persisted to UserDefaults)

    static let debounceRange: ClosedRange<Int> = 400...2000
    static let debounceStep: Int = 100

    var variant: ModelVariant {
        didSet {
            guard variant != oldValue else { return }
            Defaults.variant = variant
            needsReload = true
        }
    }

    var eouDebounceMs: Int {
        didSet {
            guard eouDebounceMs != oldValue else { return }
            Defaults.debounceMs = eouDebounceMs
            needsReload = true
        }
    }

    // MARK: - Dependencies (not observed)

    let micCapture = MicrophoneCaptureManager()

    @ObservationIgnored private var asrManager: StreamingEouAsrManager?
    @ObservationIgnored private var needsReload = false

    // MARK: - Init

    init() {
        self.variant = Defaults.variant
        self.eouDebounceMs = Defaults.debounceMs

        micCapture.onEndOfUtterance = { [weak self] in
            Task { await self?.stopRecording() }
        }
        micCapture.onError = { [weak self] error in
            self?.errorMessage = error.localizedDescription
        }
    }

    var isModelLoaded: Bool { asrManager != nil }

    // MARK: - Model lifecycle

    func loadModels() async {
        guard !isLoading, asrManager == nil else { return }

        isLoading = true
        loadProgress = 0.1
        loadingMessage = "Preparing model…"
        errorMessage = nil
        defer { isLoading = false }

        do {
            let modelsDir = Self.modelsDirectory()
            try await downloadModelsIfNeeded(to: modelsDir)
            loadProgress = 0.6
            loadingMessage = "Loading neural networks…"

            let config = MLModelConfiguration()
            config.computeUnits = .all

            let manager = StreamingEouAsrManager(
                configuration: config,
                chunkSize: variant.chunkSize,
                eouDebounceMs: eouDebounceMs
            )

            let modelPath = modelsDir.appendingPathComponent(variant.repo.folderName)
            try await manager.loadModels(from: modelPath)

            loadProgress = 1.0
            loadingMessage = "Ready"

            asrManager = manager
            micCapture.configure(asrManager: manager)
            needsReload = false
        } catch {
            errorMessage = "Failed to load model: \(error.localizedDescription)"
        }
    }

    func reloadModelsIfNeeded() async {
        guard needsReload else { return }
        await teardownModel()
        await loadModels()
    }

    func unloadModels() async {
        await teardownModel()
        loadProgress = 0
        loadingMessage = "Preparing…"
    }

    // MARK: - Recording

    func toggleRecording() async {
        isRecording ? await stopRecording() : await startRecording()
    }

    func startRecording() async {
        guard let asrManager else {
            errorMessage = "Model not loaded yet."
            return
        }
        await asrManager.reset()
        do {
            try await micCapture.start()
            isRecording = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func stopRecording() async {
        guard isRecording else { return }
        isRecording = false
        do {
            try await micCapture.stop()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func clearTranscripts() {
        micCapture.clearTranscripts()
    }

    // MARK: - Private

    private func teardownModel() async {
        if isRecording { await stopRecording() }
        await asrManager?.cleanup()
        micCapture.unconfigure()
        asrManager = nil
    }

    private func downloadModelsIfNeeded(to destination: URL) async throws {
        let modelPath = destination.appendingPathComponent(variant.repo.folderName)
        let encoderPath = modelPath.appendingPathComponent("streaming_encoder.mlmodelc")
        guard !FileManager.default.fileExists(atPath: encoderPath.path) else { return }

        loadingMessage = "Downloading model…"
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)

        try await DownloadUtils.downloadRepo(variant.repo, to: destination) { [weak self] progress in
            Task { @MainActor in
                self?.loadProgress = 0.1 + progress.fractionCompleted * 0.5
            }
        }
    }

    private static func modelsDirectory() -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ParakeetEOU", isDirectory: true)
            .appendingPathComponent("Models", isDirectory: true)
    }
}

// MARK: - Persistence

private enum Defaults {
    private static let defaults = UserDefaults.standard
    private enum Key {
        static let variant = "selectedVariant"
        static let debounceMs = "eouDebounceMs"
    }

    static var variant: ModelVariant {
        get {
            defaults.string(forKey: Key.variant)
                .flatMap(ModelVariant.init(rawValue:)) ?? .ms160
        }
        set { defaults.set(newValue.rawValue, forKey: Key.variant) }
    }

    static var debounceMs: Int {
        get {
            let raw = defaults.integer(forKey: Key.debounceMs)
            return raw == 0 ? 1280 : raw
        }
        set { defaults.set(newValue, forKey: Key.debounceMs) }
    }
}

