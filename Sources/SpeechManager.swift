import AVFoundation
import SwiftUI

/// Wraps `AVSpeechSynthesizer` to read the sutra aloud in Mandarin, publishing
/// playback state and the currently-spoken character range for live highlighting.
final class SpeechManager: NSObject, ObservableObject {
    static let shared = SpeechManager()

    private let synthesizer = AVSpeechSynthesizer()

    /// The utterance we most recently queued; delegate callbacks for any other
    /// (stale) utterance are ignored so a cancel from a previous reading can't
    /// wipe the state of a newly started one.
    private var currentUtterance: AVSpeechUtterance?

    /// Identifier of the passage currently loaded (e.g. "ch-1", "full") so a view
    /// only highlights / toggles when it owns the active utterance.
    @Published private(set) var activeID: String?
    @Published private(set) var isSpeaking = false
    @Published private(set) var isPaused = false
    @Published private(set) var spokenRange: NSRange?

    /// Speech rate, persisted. Default a touch slower than system for chanting.
    @AppStorage("speechRate") var rate: Double = 0.42

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func isActive(_ id: String) -> Bool { activeID == id && isSpeaking }

    /// Start reading `text`, tagging the utterance with `id`.
    func speak(_ text: String, id: String) {
        stop()
        configureSession()
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = SpeechManager.chineseVoice
        utterance.rate = Float(rate)
        utterance.postUtteranceDelay = 0.0
        currentUtterance = utterance
        // Publish "speaking" immediately (not in didStart) so the stop button
        // is available even while a long utterance is still being prepared.
        activeID = id
        isSpeaking = true
        isPaused = false
        spokenRange = nil
        synthesizer.speak(utterance)
    }

    /// Toggle play / pause / resume for a given passage.
    func toggle(_ text: String, id: String) {
        if activeID == id, isSpeaking {
            if isPaused { synthesizer.continueSpeaking() }
            else { synthesizer.pauseSpeaking(at: .word) }
        } else {
            speak(text, id: id)
        }
    }

    func stop() {
        currentUtterance = nil
        synthesizer.stopSpeaking(at: .immediate)
        // Clear synchronously — an async clear here races with speak() setting
        // the next passage's state and leaves the UI stuck on "play".
        isSpeaking = false
        isPaused = false
        spokenRange = nil
        activeID = nil
    }

    private func configureSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [])
        try? session.setActive(true)
    }

    /// Prefer a high-quality Mandarin voice when present, else any zh-CN voice.
    private static let chineseVoice: AVSpeechSynthesisVoice? = {
        let zh = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("zh") }
        if let enhanced = zh.first(where: { $0.quality != .default && $0.language == "zh-CN" }) {
            return enhanced
        }
        return AVSpeechSynthesisVoice(language: "zh-CN") ?? zh.first
    }()
}

extension SpeechManager: AVSpeechSynthesizerDelegate {
    func speechSynthesizer(_ s: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        DispatchQueue.main.async {
            guard utterance === self.currentUtterance else { return }
            self.isSpeaking = true; self.isPaused = false
        }
    }

    func speechSynthesizer(_ s: AVSpeechSynthesizer,
                           willSpeakRangeOfSpeechString characterRange: NSRange,
                           utterance: AVSpeechUtterance) {
        DispatchQueue.main.async {
            guard utterance === self.currentUtterance else { return }
            self.spokenRange = characterRange
        }
    }

    func speechSynthesizer(_ s: AVSpeechSynthesizer, didPause utterance: AVSpeechUtterance) {
        DispatchQueue.main.async {
            guard utterance === self.currentUtterance else { return }
            self.isPaused = true
        }
    }

    func speechSynthesizer(_ s: AVSpeechSynthesizer, didContinue utterance: AVSpeechUtterance) {
        DispatchQueue.main.async {
            guard utterance === self.currentUtterance else { return }
            self.isPaused = false
        }
    }

    func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        DispatchQueue.main.async {
            guard utterance === self.currentUtterance else { return }
            self.currentUtterance = nil
            self.isSpeaking = false; self.isPaused = false
            self.spokenRange = nil; self.activeID = nil
        }
    }

    func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        DispatchQueue.main.async {
            guard utterance === self.currentUtterance else { return }
            self.currentUtterance = nil
            self.isSpeaking = false; self.isPaused = false
            self.spokenRange = nil; self.activeID = nil
        }
    }
}
