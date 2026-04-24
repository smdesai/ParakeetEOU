# ParakeetEOU

On-device real-time speech transcription for iOS, built with SwiftUI and [FluidAudio](https://github.com/fluidinference/fluidaudio). Each tap of the microphone captures a single utterance — when the model detects the end of speech, the mic stops automatically and the transcription is added to a scrollable history.

## Features

- **One-tap capture.** A single microphone button starts listening; the model ends the session automatically on end-of-utterance (EOU).
- **Live partial transcript.** Streaming text and an audio-level waveform while you speak.
- **Utterance history.** Each completed transcription is appended to a scrolling list with a timestamp. Use **Clear** in the toolbar to reset.
- **Selectable model variant.** Pick between 160 ms, 320 ms, and 1280 ms streaming encoders to trade latency for accuracy.
- **Tunable EOU sensitivity.** A slider in Settings controls how long silence must persist (400–2000 ms) before the current utterance is finalized.
- **Local-first.** Models are downloaded once from Hugging Face and cached on device; no audio ever leaves the phone.

## Requirements

- iOS 17.0 or later
- Xcode 15 or later
- [xcodegen](https://github.com/yonaskolb/XcodeGen) for generating the project (`brew install xcodegen`)
- First launch requires network access to download the selected CoreML model

## Getting started

```bash
# From the repo root
xcodegen generate
open ParakeetEOU.xcodeproj
```

Build and run on a physical device. On first launch the app downloads the chosen Parakeet EOU variant with subsequent launches loading from the cache.

## How it works

The app wires an `AVAudioEngine` microphone tap into FluidAudio's `StreamingEouAsrManager`, which runs the Parakeet EOU 120M model on the Neural Engine. Audio frames flow through an `AsyncStream` into the manager; the manager emits:

- a **partial** callback as each chunk decodes → drives the live transcript,
- an **EOU** callback when silence exceeds the debounce threshold → finalizes the utterance and stops the session.

The mic button disables itself at EOU so the user can explicitly re-engage for the next turn — giving a deliberate, push-to-talk feel rather than a continuous dictation loop.

## Project structure

```
ParakeetEOU/
├── project.yml                    # xcodegen spec
├── Sources/
│   ├── ParakeetEOUApp.swift       # app entry point
│   ├── ContentView.swift          # main UI (mic, live card, transcript list)
│   ├── SettingsView.swift         # variant + EOU slider
│   ├── LoadingView.swift          # model download/load progress
│   ├── TranscriptionViewModel.swift  # @Observable state + model lifecycle
│   ├── MicrophoneCaptureManager.swift # AVAudioEngine → FluidAudio pipeline
│   └── ModelVariant.swift         # chunk-size / repo mapping
└── Resources/
    ├── Info.plist
    ├── ParakeetEOU.entitlements
    └── Assets.xcassets/
```

The codebase targets modern SwiftUI: `@Observable` state, `ContentUnavailableView`, `@Bindable`, symbol effects, and sensory feedback. No Combine.

## Settings

| Setting | Range | Effect |
|---|---|---|
| Model Variant | 160 / 320 / 1280 ms | Encoder chunk size — smaller is snappier, larger is more accurate. |
| Silence before turn | 400–2000 ms | How long silence must hold before EOU fires and the mic disables. |

Changing either setting triggers a model reload on **Save**.

## Credits

- [FluidAudio](https://github.com/fluidinference/fluidaudio) — streaming ASR runtime and CoreML model distribution.
- [nvidia/parakeet_realtime_eou_120m-v1](https://huggingface.co/FluidInference/parakeet-realtime-eou-120m-coreml) — the underlying ASR + EOU model (CC-BY-4.0).
