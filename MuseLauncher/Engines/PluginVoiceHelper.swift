import Foundation
import AVFoundation
import Speech

/// Native iOS TTS + STT voice bridge for plugins matching upstream `PluginVoiceHelper.java`.
public final class PluginVoiceHelper: NSObject, AVSpeechSynthesizerDelegate {
    public typealias EventCallback = (_ channel: String, _ eventName: String, _ payload: [String: Any]) -> Void

    private let synthesizer = AVSpeechSynthesizer()
    private var speechRecognizer: SFSpeechRecognizer?
    private var audioEngine: AVAudioEngine?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private let callback: EventCallback
    private var utteranceMap: [ObjectIdentifier: String] = [:]

    public init(callback: @escaping EventCallback) {
        self.callback = callback
        super.init()
        synthesizer.delegate = self
    }

    public func isTtsAvailable() -> Bool { true }

    public func listVoicesJSON() -> String {
        let voices = AVSpeechSynthesisVoice.speechVoices().map { v -> [String: Any] in
            [
                "name": v.identifier,
                "label": v.name,
                "lang": v.language,
                "quality": v.quality == .enhanced ? 2 : 1
            ]
        }
        guard let data = try? JSONSerialization.data(withJSONObject: voices, options: []),
              let json = String(data: data, encoding: .utf8) else {
            return "[]"
        }
        return json
    }

    @discardableResult
    public func speak(utteranceId: String, text: String, optsJSON: String?) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let utterance = AVSpeechUtterance(string: trimmed)
        if let optsJSON,
           let data = optsJSON.data(using: .utf8),
           let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            if let lang = o["lang"] as? String, !lang.isEmpty,
               let voice = AVSpeechSynthesisVoice(language: lang) {
                utterance.voice = voice
            }
            if let voiceName = o["voice"] as? String, !voiceName.isEmpty,
               let voice = AVSpeechSynthesisVoice(identifier: voiceName) {
                utterance.voice = voice
            }
            if let rate = o["rate"] as? Double {
                utterance.rate = Float(min(max(rate * 0.5, 0.1), 0.7))
            }
            if let pitch = o["pitch"] as? Double {
                utterance.pitchMultiplier = Float(min(max(pitch, 0.5), 2.0))
            }
        }
        utteranceMap[ObjectIdentifier(utterance)] = utteranceId
        synthesizer.speak(utterance)
        return true
    }

    public func stopTts() {
        synthesizer.stopSpeaking(at: .immediate)
        utteranceMap.removeAll()
    }

    public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        let id = utteranceMap[ObjectIdentifier(utterance)] ?? ""
        callback("tts", "start", ["utteranceId": id])
    }

    public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = utteranceMap.removeValue(forKey: ObjectIdentifier(utterance)) ?? ""
        callback("tts", "done", ["utteranceId": id])
    }

    public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let id = utteranceMap.removeValue(forKey: ObjectIdentifier(utterance)) ?? ""
        callback("tts", "cancel", ["utteranceId": id])
    }

    // MARK: - STT

    public func isSttAvailable() -> Bool {
        SFSpeechRecognizer(locale: Locale.current)?.isAvailable ?? true
    }

    public func startStt(langTag: String?) {
        stopStt()
        let locale = (langTag?.isEmpty == false) ? Locale(identifier: langTag!) : Locale.current
        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.isAvailable else {
            callback("stt", "error", ["code": "UNAVAILABLE"])
            return
        }
        speechRecognizer = recognizer

        SFSpeechRecognizer.requestAuthorization { [weak self] authStatus in
            guard let self else { return }
            guard authStatus == .authorized else {
                self.callback("stt", "error", ["code": "PERMISSION_DENIED"])
                return
            }
            AVAudioApplication.requestRecordPermission { granted in
                guard granted else {
                    self.callback("stt", "error", ["code": "MIC_DENIED"])
                    return
                }
                DispatchQueue.main.async {
                    self.beginRecognition(recognizer: recognizer)
                }
            }
        }
    }

    private func beginRecognition(recognizer: SFSpeechRecognizer) {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker])
        try? session.setActive(true, options: .notifyOthersOnDeactivation)

        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        recognitionRequest = req

        let engine = AVAudioEngine()
        audioEngine = engine
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            req.append(buffer)
        }
        engine.prepare()
        do {
            try engine.start()
            callback("stt", "ready", [:])
        } catch {
            callback("stt", "error", ["code": "AUDIO_ENGINE_FAILED"])
            stopStt()
            return
        }

        recognitionTask = recognizer.recognitionTask(with: req) { [weak self] result, error in
            guard let self else { return }
            if let result {
                let text = result.bestTranscription.formattedString
                if result.isFinal {
                    self.callback("stt", "result", ["text": text])
                    self.stopStt()
                } else {
                    self.callback("stt", "partial", ["text": text])
                }
            } else if error != nil {
                self.callback("stt", "error", ["code": "RECOGNITION_ERROR"])
                self.stopStt()
            }
        }
    }

    public func stopStt() {
        recognitionTask?.cancel()
        recognitionTask = nil
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        if let engine = audioEngine {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
            audioEngine = nil
        }
    }

    public func releaseAll() {
        stopTts()
        stopStt()
    }
}
