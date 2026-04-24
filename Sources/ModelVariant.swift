//
//  ModelVariant.swift
//  ParakeetEOU
//
//  User-selectable Parakeet EOU variants. Each variant maps to a
//  `StreamingChunkSize` and its corresponding HuggingFace `Repo`.
//

import FluidAudio
import Foundation

enum ModelVariant: String, CaseIterable, Identifiable {
    case ms160
    case ms320
    case ms1280

    var id: String { rawValue }

    var chunkSize: StreamingChunkSize {
        switch self {
        case .ms160: return .ms160
        case .ms320: return .ms320
        case .ms1280: return .ms1280
        }
    }

    var repo: Repo {
        switch self {
        case .ms160: return .parakeetEou160
        case .ms320: return .parakeetEou320
        case .ms1280: return .parakeetEou1280
        }
    }

    var title: String {
        switch self {
        case .ms160: return "160 ms"
        case .ms320: return "320 ms"
        case .ms1280: return "1280 ms"
        }
    }

    var summary: String {
        switch self {
        case .ms160: return "Lowest latency — best for responsive real-time UX"
        case .ms320: return "Balanced — good accuracy with modest latency"
        case .ms1280: return "Highest throughput — best accuracy, 1.28 s cadence"
        }
    }
}
