//
//  MicrophoneCaptureManager.swift
//  ParakeetEOU
//
//  Drives AVAudioEngine → StreamingEouAsrManager. Publishes partial transcript,
//  audio level, and completed utterances, and signals end-of-utterance via a
//  closure so the caller can react (e.g. stop recording).
//

import AVFoundation
import FluidAudio
import Foundation
import Observation

@MainActor
@Observable
final class MicrophoneCaptureManager {
    // MARK: - Observable state

    private(set) var isRunning = false
    private(set) var liveTranscript: String = ""
    private(set) var audioLevel: Float = 0.0
    private(set) var completedUtterances: [Utterance] = []

    // MARK: - Callbacks (not observed)

    @ObservationIgnored var onEndOfUtterance: (@MainActor () -> Void)?
    @ObservationIgnored var onError: (@MainActor (Error) -> Void)?

    // MARK: - Private state

    @ObservationIgnored private let audioEngine = AVAudioEngine()
    @ObservationIgnored private var asrManager: StreamingEouAsrManager?
    @ObservationIgnored private var inputSampleRate: Double = 48_000
    @ObservationIgnored private var audioStreamContinuation: AsyncStream<[Float]>.Continuation?
    @ObservationIgnored private var processingTask: Task<Void, Never>?

    // MARK: - Types

    struct Utterance: Identifiable, Hashable, Sendable {
        let id = UUID()
        let text: String
        let date: Date
    }

    // MARK: - Configuration

    func configure(asrManager: StreamingEouAsrManager) {
        self.asrManager = asrManager
    }

    func unconfigure() {
        self.asrManager = nil
    }

    func clearTranscripts() {
        completedUtterances.removeAll()
        liveTranscript = ""
    }

    // MARK: - Start

    func start() async throws {
        guard !isRunning else { return }
        guard let asrManager else { throw CaptureError.notConfigured }
        guard await AVAudioApplication.requestRecordPermission() else {
            throw CaptureError.permissionDenied
        }

        try configureAudioSession()

        await asrManager.setEouCallback { [weak self] transcript in
            Task { @MainActor in
                self?.handleEouTranscript(transcript)
            }
        }
        await asrManager.setPartialCallback { [weak self] transcript in
            Task { @MainActor in
                self?.liveTranscript = transcript
            }
        }

        let inputNode = audioEngine.inputNode
        let inputFormat = inputNode.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0 else { throw CaptureError.noInputDevice }
        inputSampleRate = inputFormat.sampleRate

        let (stream, continuation) = AsyncStream<[Float]>.makeStream(
            bufferingPolicy: .bufferingNewest(10))
        audioStreamContinuation = continuation

        processingTask = Task { [weak self] in
            for await samples in stream {
                if Task.isCancelled { break }
                await self?.processSamples(samples)
            }
        }

        installTap(on: inputNode, format: inputFormat)
        try audioEngine.start()
        isRunning = true
    }

    // MARK: - Stop

    @discardableResult
    func stop() async throws -> String {
        guard isRunning else { return liveTranscript }

        audioEngine.inputNode.removeTap(onBus: 0)
        audioEngine.stop()
        isRunning = false
        audioLevel = 0

        audioStreamContinuation?.finish()
        audioStreamContinuation = nil
        processingTask?.cancel()
        processingTask = nil

        guard let asrManager else { return "" }

        let finalTranscript: String
        do {
            finalTranscript = try await asrManager.finish()
        } catch is CancellationError {
            finalTranscript = ""
        }

        appendIfNew(finalTranscript)
        liveTranscript = ""

        try? AVAudioSession.sharedInstance()
            .setActive(false, options: .notifyOthersOnDeactivation)
        return finalTranscript
    }

    // MARK: - Tap & processing

    private func installTap(on node: AVAudioInputNode, format: AVAudioFormat) {
        let bufferSize = AVAudioFrameCount(format.sampleRate * 0.1)
        let channelCount = Int(format.channelCount)

        node.installTap(onBus: 0, bufferSize: bufferSize, format: format) {
            [weak self] buffer, _ in
            guard let self,
                  let channelData = buffer.floatChannelData,
                  buffer.frameLength > 0 else { return }

            let frameLength = Int(buffer.frameLength)
            let samples = Self.mix(
                channels: channelData, count: channelCount, frames: frameLength)
            let level = Self.rms(of: samples)

            Task { @MainActor in
                self.audioLevel = min(1, level * 10)
            }
            self.audioStreamContinuation?.yield(samples)
        }
    }

    private func processSamples(_ samples: [Float]) async {
        guard let asrManager else { return }
        guard let format = AVAudioFormat(
            standardFormatWithSampleRate: inputSampleRate, channels: 1),
              let buffer = AVAudioPCMBuffer(
                pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count))
        else { return }

        buffer.frameLength = AVAudioFrameCount(samples.count)
        if let channelData = buffer.floatChannelData?[0] {
            samples.withUnsafeBufferPointer { src in
                guard let base = src.baseAddress else { return }
                channelData.update(from: base, count: samples.count)
            }
        }

        do {
            _ = try await asrManager.process(audioBuffer: buffer)
            if await asrManager.eouDetected {
                await asrManager.reset()
            }
        } catch is CancellationError {
            return  // expected when tearing down after EOU
        } catch {
            onError?(error)
        }
    }

    private func handleEouTranscript(_ transcript: String) {
        appendIfNew(transcript)
        liveTranscript = ""
        onEndOfUtterance?()
    }

    private func appendIfNew(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, completedUtterances.last?.text != trimmed else { return }
        completedUtterances.append(Utterance(text: trimmed, date: .now))
    }

    private func configureAudioSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(
            .playAndRecord, mode: .default,
            options: [.defaultToSpeaker, .allowBluetoothHFP])
        try session.setActive(true)
    }

    // MARK: - Audio helpers

    private static func mix(
        channels: UnsafePointer<UnsafeMutablePointer<Float>>,
        count channelCount: Int,
        frames: Int
    ) -> [Float] {
        if channelCount == 1 {
            return Array(UnsafeBufferPointer(start: channels[0], count: frames))
        }
        let left = channels[0]
        let right = channels[1]
        return (0..<frames).map { (left[$0] + right[$0]) * 0.5 }
    }

    private static func rms(of samples: [Float]) -> Float {
        guard !samples.isEmpty else { return 0 }
        let sumSquares = samples.reduce(into: Float(0)) { $0 += $1 * $1 }
        return (sumSquares / Float(samples.count)).squareRoot()
    }
}

// MARK: - Errors

enum CaptureError: LocalizedError {
    case permissionDenied
    case noInputDevice
    case notConfigured

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            "Microphone access denied. Enable it in Settings > Privacy > Microphone."
        case .noInputDevice:
            "No audio input device found."
        case .notConfigured:
            "Speech models have not finished loading yet."
        }
    }
}
