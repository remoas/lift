import Foundation
import AVFoundation
import Observation
import FoodCore
#if compiler(>=6.2)
import Speech
#endif

/// Voice gating (AC 125): iOS 26's on-device SpeechTranscriber in en-US, or no mic.
enum VoiceSupport {
    static var override: VoiceGate.Override? {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-LiftVoice"), i + 1 < args.count { return VoiceGate.Override(rawValue: args[i + 1]) }
        #endif
        return nil
    }

    static func decide() async -> VoiceGate.Decision {
        let os = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        var locales: [String] = []
        #if compiler(>=6.2)
        if #available(iOS 26, *) {
            locales = await SpeechTranscriber.supportedLocales.map { $0.identifier(.bcp47) }
        }
        #endif
        return VoiceGate.decide(osMajor: os, transcriberLocales: locales,
                                preferredLanguage: Locale.preferredLanguages.first ?? "en-US", override: override)
    }

    enum Permission { case granted, denied, undetermined }

    static var permission: Permission {
        switch AVAudioApplication.shared.recordPermission {
        case .granted: return .granted
        case .denied: return .denied
        default: return .undetermined
        }
    }

    /// Asked only when the mic is tapped (AC 125 / §3).
    static func requestPermission() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }
}

/// What the Listening sheet shows while a capture runs.
@Observable
@MainActor
final class VoiceCapture {
    enum Phase: Equatable {
        case idle
        /// One-time speech asset download (AssetInventory), 0...1 (AC 127).
        case preparing(Double)
        case listening
        case finished
        case failed(Failure)
    }
    enum Failure: Equatable { case permission, download, heard, unavailable }

    private(set) var phase: Phase = .idle
    /// Final text so far plus the live (volatile) tail.
    private(set) var finalized = ""
    private(set) var volatile = ""
    var transcript: String { (finalized + volatile).trimmingCharacters(in: .whitespacesAndNewlines) }

    private var engine: AnyObject?

    #if DEBUG
    /// Fixtures: show a state without touching the mic.
    func debugSet(_ phase: Phase, transcript: String = "") {
        self.phase = phase
        finalized = transcript
        volatile = ""
    }
    #endif

    func start() async {
        finalized = ""; volatile = ""
        switch VoiceSupport.permission {
        case .denied: phase = .failed(.permission); return
        case .undetermined:
            guard await VoiceSupport.requestPermission() else { phase = .failed(.permission); return }
        case .granted: break
        }
        #if compiler(>=6.2)
        if #available(iOS 26, *) {
            let e = AnalyzerEngine()
            engine = e
            await e.run(
                onProgress: { [weak self] p in self?.phase = .preparing(p) },
                onListening: { [weak self] in self?.phase = .listening },
                onText: { [weak self] text, isFinal in
                    guard let self else { return }
                    if isFinal { self.finalized += text; self.volatile = "" } else { self.volatile = text }
                },
                onFailure: { [weak self] f in self?.phase = .failed(f) })
            return
        }
        #endif
        phase = .failed(.unavailable)
    }

    /// Stop: finishes the audio and waits for the last final result.
    func stop() async {
        #if compiler(>=6.2)
        if #available(iOS 26, *), let e = engine as? AnalyzerEngine { await e.stop() }
        #endif
        engine = nil
        if case .failed = phase { return }
        phase = transcript.isEmpty ? .failed(.heard) : .finished
    }

    func cancel() {
        #if compiler(>=6.2)
        if #available(iOS 26, *), let e = engine as? AnalyzerEngine { Task { await e.stop() } }
        #endif
        engine = nil
        phase = .idle
    }
}

#if compiler(>=6.2)
/// SpeechAnalyzer + SpeechTranscriber (iOS 26), en-US, on device. Audio never leaves the iPhone.
@available(iOS 26, *)
@MainActor
final class AnalyzerEngine {
    private var analyzer: SpeechAnalyzer?
    private var transcriber: SpeechTranscriber?
    private var input: AsyncStream<AnalyzerInput>.Continuation?
    private var results: Task<Void, Never>?
    private let audio = AVAudioEngine()
    private var converter: AVAudioConverter?

    func run(onProgress: @escaping (Double) -> Void, onListening: @escaping () -> Void,
             onText: @escaping (String, Bool) -> Void, onFailure: @escaping (VoiceCapture.Failure) -> Void) async {
        let locale = Locale(identifier: VoiceGate.locale)
        let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults], attributeOptions: [])
        self.transcriber = transcriber

        // First use: the en-US speech asset (not Apple Intelligence).
        do {
            if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
                onProgress(0)
                let progress = request.progress
                let poll = Task { @MainActor in
                    while !Task.isCancelled {
                        onProgress(progress.fractionCompleted)
                        try? await Task.sleep(for: .milliseconds(150))
                    }
                }
                defer { poll.cancel() }
                try await request.downloadAndInstall()
                onProgress(1)
            }
        } catch {
            onFailure(.download)
            return
        }

        let analyzer = SpeechAnalyzer(modules: [transcriber])
        self.analyzer = analyzer
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            onFailure(.unavailable); return
        }
        let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()
        input = continuation

        results = Task { @MainActor in
            do {
                for try await result in transcriber.results {
                    onText(String(result.text.characters), result.isFinal)
                }
            } catch {
                onFailure(.heard)
            }
        }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            try await analyzer.start(inputSequence: stream)
            let node = audio.inputNode
            let hw = node.outputFormat(forBus: 0)
            converter = AVAudioConverter(from: hw, to: format)
            if let converter { Self.tap(node, format: hw, converter: converter, to: format, into: continuation) }
            audio.prepare()
            try audio.start()
            onListening()
        } catch {
            onFailure(.unavailable)
        }
    }

    func stop() async {
        audio.inputNode.removeTap(onBus: 0)
        audio.stop()
        input?.finish()
        input = nil
        try? await analyzer?.finalizeAndFinishThroughEndOfInput()
        await results?.value
        results = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Nonisolated so the tap block (called on the audio thread) is not main-actor bound.
    nonisolated private static func tap(_ node: AVAudioInputNode, format hw: AVAudioFormat, converter: AVAudioConverter,
                                        to format: AVAudioFormat, into continuation: AsyncStream<AnalyzerInput>.Continuation) {
        node.installTap(onBus: 0, bufferSize: 4096, format: hw) { buffer, _ in
            guard let out = convert(buffer, with: converter, to: format) else { return }
            continuation.yield(AnalyzerInput(buffer: out))
        }
    }

    nonisolated private static func convert(_ buffer: AVAudioPCMBuffer, with converter: AVAudioConverter, to format: AVAudioFormat) -> AVAudioPCMBuffer? {
        if buffer.format == format { return buffer }
        let ratio = format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 16
        guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
        var fed = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if fed { status.pointee = .noDataNow; return nil }
            fed = true
            status.pointee = .haveData
            return buffer
        }
        return error == nil ? out : nil
    }
}
#endif
