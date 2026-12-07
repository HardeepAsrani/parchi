import AVFoundation
import Foundation
import Observation
import Speech

/// Turns speech into text on the Mac, for the mic button in the box.
///
/// Uses `SpeechAnalyzer` with a `SpeechTranscriber`, Apple's on-device speech
/// recognition (macOS 26): audio never leaves the Mac. The pieces:
/// - `AVAudioEngine` reads the microphone in small chunks ("buffers").
/// - Each buffer is converted to the format the analyzer wants and fed to it
///   through an `AsyncStream`.
/// - The transcriber's `results` stream sends text back: "volatile" guesses
///   while you speak, then "final" text for each phrase.
@Observable
final class VoiceRecorder {
    enum State: Equatable {
        case idle
        /// Getting ready, e.g. downloading the speech model the first time.
        case preparing(String)
        case recording
        case failed(String)
    }

    private(set) var state: State = .idle
    /// Everything heard so far, for showing live in the box.
    private(set) var transcript = ""

    private var finalized = ""
    private var engine: AVAudioEngine?
    private var analyzer: SpeechAnalyzer?
    private var input: AsyncStream<AnalyzerInput>.Continuation?
    private var resultsTask: Task<Void, Never>?

    var isRecording: Bool { state == .recording }

    func start() async {
        guard state == .idle || isFailed else { return }
        transcript = ""
        finalized = ""
        do {
            try await startRecording()
            state = .recording
        } catch let error as VoiceError {
            await tearDown()
            state = .failed(error.message)
        } catch {
            await tearDown()
            state = .failed("Couldn't start listening: \(error.localizedDescription)")
        }
    }

    /// Stops listening and returns the full text heard.
    func stop() async -> String {
        guard isRecording else { return transcript }
        await tearDown(finishing: true)
        state = .idle
        return transcript.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func reset() {
        if !isRecording { state = .idle }
    }

    // MARK: - Setup

    private var isFailed: Bool {
        if case .failed = state { return true }
        return false
    }

    private struct VoiceError: Error {
        let message: String
    }

    private func startRecording() async throws {
        state = .preparing("Starting…")

        // macOS asks the user the first time; the reason shown comes from
        // NSMicrophoneUsageDescription in the build settings.
        guard await AVCaptureDevice.requestAccess(for: .audio) else {
            throw VoiceError(message: "Microphone access is off. Turn it on in System Settings → Privacy & Security → Microphone.")
        }

        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: .current) else {
            throw VoiceError(message: "Voice capture isn't available for your Mac's language yet.")
        }
        let transcriber = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)

        // The speech model is downloaded once per language, then works offline.
        if await AssetInventory.status(forModules: [transcriber]) < .installed {
            state = .preparing("Downloading the speech model (one time)…")
            try await AssetInventory.assetInstallationRequest(supporting: [transcriber])?.downloadAndInstall()
        }

        guard let analyzerFormat = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            throw VoiceError(message: "Voice capture isn't available on this Mac.")
        }

        // Read results as they arrive.
        resultsTask = Task { [weak self] in
            do {
                for try await result in transcriber.results {
                    guard let self else { return }
                    let text = String(result.text.characters)
                    if result.isFinal {
                        self.finalized += text
                        self.transcript = self.finalized
                    } else {
                        self.transcript = self.finalized + text
                    }
                }
            } catch {
                // The stream ends with an error if analysis is cancelled; the
                // text heard so far is kept.
            }
        }

        let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        try await analyzer.start(inputSequence: stream)
        self.analyzer = analyzer
        self.input = continuation

        let engine = AVAudioEngine()
        let micFormat = engine.inputNode.outputFormat(forBus: 0)
        guard let converter = AVAudioConverter(from: micFormat, to: analyzerFormat) else {
            throw VoiceError(message: "Couldn't read the microphone's audio format.")
        }
        Self.feedMicrophone(engine.inputNode, format: micFormat, through: converter, to: continuation)
        engine.prepare()
        try engine.start()
        self.engine = engine
    }

    /// Installs the microphone "tap": a callback macOS runs on its audio
    /// thread for every chunk of sound. `nonisolated` keeps it off the main
    /// thread (this app's code runs on the main thread by default, and
    /// touching that from the audio thread would crash).
    private nonisolated static func feedMicrophone(
        _ node: AVAudioInputNode,
        format: AVAudioFormat,
        through converter: AVAudioConverter,
        to continuation: AsyncStream<AnalyzerInput>.Continuation
    ) {
        node.installTap(onBus: 0, bufferSize: 4096, format: format) { buffer, _ in
            let target = converter.outputFormat
            let ratio = target.sampleRate / buffer.format.sampleRate
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 1
            guard let converted = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return }

            var handedOver = false
            var error: NSError?
            converter.convert(to: converted, error: &error) { _, status in
                if handedOver {
                    status.pointee = .noDataNow
                    return nil
                }
                handedOver = true
                status.pointee = .haveData
                return buffer
            }
            if error == nil, converted.frameLength > 0 {
                continuation.yield(AnalyzerInput(buffer: converted))
            }
        }
    }

    /// Stops the microphone and the analyzer. With `finishing`, waits for the
    /// last words to be transcribed first.
    private func tearDown(finishing: Bool = false) async {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        input?.finish()
        input = nil
        if finishing {
            try? await analyzer?.finalizeAndFinishThroughEndOfInput()
            await resultsTask?.value
        } else {
            await analyzer?.cancelAndFinishNow()
            resultsTask?.cancel()
        }
        analyzer = nil
        resultsTask = nil
    }
}
