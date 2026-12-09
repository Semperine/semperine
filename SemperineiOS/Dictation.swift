// Licensed under GPL-3.0. See LICENSE.
//
//  Dictation.swift
//  NookiOS
//
//  Speaking an address or a search instead of typing it. The words are recognized on
//  the phone and nowhere else: a request that could not be served on the device is
//  refused rather than sent to a server, so nothing said here leaves the phone.
//

import AVFoundation
import AudioToolbox
import UIKit
import Observation
import Speech

@MainActor
@Observable
final class Dictation {
    private(set) var isListening = false

    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var task: SFSpeechRecognitionTask?

    /// Starts listening, or stops if it already is. `onText` gets everything heard so far,
    /// each time it grows; `onProblem` gets a sentence to show when listening cannot start.
    func toggle(onText: @escaping @MainActor (String) -> Void, onProblem: @escaping @MainActor (String) -> Void) {
        if isListening {
            stop()
        } else {
            Task { await start(onText: onText, onProblem: onProblem) }
        }
    }

    func stop() {
        guard isListening else { return }
        isListening = false
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.finish()
        request = nil
        task = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        // The system's own end-of-recording tone and a tap, so stopping is felt and heard.
        AudioServicesPlaySystemSound(1114)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func start(onText: @escaping @MainActor (String) -> Void, onProblem: @escaping @MainActor (String) -> Void) async {
        guard await Self.speechAllowed(), await AVAudioApplication.requestRecordPermission() else {
            return onProblem("Allow Microphone and Speech Recognition in Settings to dictate.")
        }
        guard let recognizer = SFSpeechRecognizer(), recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else {
            return onProblem("Dictation on the phone itself is not available in this language.")
        }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.taskHint = .search
        // The begin tone plays before the audio session turns to recording, which mutes it.
        AudioServicesPlaySystemSound(1113)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            Self.tap(engine.inputNode, into: request)
            engine.prepare()
            try engine.start()
        } catch {
            engine.inputNode.removeTap(onBus: 0)
            return onProblem("The microphone could not be started.")
        }
        self.request = request
        isListening = true
        task = Self.recognize(request, with: recognizer) { [weak self] text, isDone in
            if let text { onText(text) }
            if isDone { self?.stop() }
        }
    }

    // These callbacks arrive on queues of the system's choosing, so the closures are made
    // outside the main actor and hop to it themselves.

    private nonisolated static func speechAllowed() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
        }
    }

    private nonisolated static func tap(_ input: AVAudioInputNode, into request: SFSpeechAudioBufferRecognitionRequest) {
        input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { buffer, _ in
            request.append(buffer)
        }
    }

    private nonisolated static func recognize(
        _ request: SFSpeechAudioBufferRecognitionRequest, with recognizer: SFSpeechRecognizer,
        report: @escaping @MainActor (String?, Bool) -> Void
    ) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            let text = result?.bestTranscription.formattedString
            let isDone = result?.isFinal == true || error != nil
            Task { @MainActor in report(text, isDone) }
        }
    }
}
